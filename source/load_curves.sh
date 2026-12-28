#!/system/bin/sh
# Mesin kurva beban: SEMUA nilai dihitung langsung dari sinyal beban (CPU, tekanan memori, tekanan I/O, GPU, suhu).
# Tidak ada tabel nilai per profil. Setiap setelan punya nilai "santai" dan "sibuk" (persen dari nilai asli perangkat);
# nilai sekarang = interpolasi linear sesuai sinyalnya. Perubahan diperhalus (naik cepat, turun pelan) dan hanya ditulis bila berubah.
BLN=100; MPS=0; IPS=0; MPR=0; IPR=0; LASTQ=""; LR=0
PSID=${PSID:-/proc/pressure}; MEMI=${MEMI:-/proc/meminfo}

# nama sinyal(MP|IP|ES) idle% busy% [batas]  -- persen dari nilai asli
DYN_LIST="
vm_swappiness MP 90 125 S
vm_vfs_cache_pressure MP 90 140
vm_watermark_scale_factor MP 100 160 1000
vm_min_free_kbytes MP 100 130
vm_pagecluster MP 100 0
vm_compaction_proactiveness ES 150 25 100
vm_extfrag_threshold ES 80 110
vm_dirty_ratio IP 100 120
vm_dirty_background_ratio IP 100 70
vm_dirty_expire_centisecs IP 100 70
vm_dirty_writeback_centisecs IP 100 70
vm_stat_interval ES 100 250
k_sched_cfs_bandwidth_slice_us ES 100 150
k_sched_util_clamp_min ES 70 100 1024
"
lin() { # idle busy sinyal -> LR
  ls_=$3; [ "$ls_" -lt 0 ] && ls_=0; [ "$ls_" -gt 100 ] && ls_=100
  LR=$(( $1 + ($2-$1)*ls_/100 ))
}
ease() { # NAMA TARGET NAIK TURUN% : naik terbatas per siklus, turun peluruhan persen
  eval "ec_=\$$1"; et_=$2
  if [ "$et_" -ge "$ec_" ]; then ed_=$((et_-ec_)); [ "$ed_" -gt "$3" ] && ed_=$3; ec_=$((ec_+ed_))
  else ed_=$(( (ec_-et_)*$4/100 )); [ "$ed_" -lt 1 ] && ed_=1; ec_=$((ec_-ed_)); [ "$ec_" -lt "$et_" ] && ec_=$et_; fi
  eval "$1=$ec_"
}
psi() { # berkas -> LR = avg10 (bulat)
  LR=0; [ -r "$1" ] || return 1
  read -r _ pa_ _ 2>/dev/null < "$1" || return 1
  pa_=${pa_#avg10=}; LR=${pa_%%.*}
  case "$LR" in ''|*[!0-9]*) LR=0; return 1;; esac
  return 0
}
read_press() {
  MPR=0; IPR=0
  psi "$PSID/memory" && MPR=$((LR*8))
  mt_=0; ma_=0
  while read -r mk_ mv_ _; do
    case "$mk_" in MemTotal:) mt_=$mv_;; MemAvailable:) ma_=$mv_; break;; esac
  done < "$MEMI"
  if [ "$mt_" -gt 0 ]; then
    ap_=$((ma_*100/mt_)); RAMP=$((100-ap_))
    if [ "$ap_" -lt 40 ]; then m2_=$(((40-ap_)*100/30)); [ "$m2_" -gt "$MPR" ] && MPR=$m2_; fi
  fi
  [ "$MPR" -gt 100 ] && MPR=100
  psi "$PSID/io" && IPR=$((LR*6))
  [ "$IPR" -gt 100 ] && IPR=100
  ease MPS "$MPR" 40 20; ease IPS "$IPR" 40 20
}
# tulis nilai asli * pct / 100 (dilewati bila nilai asli 0 / bukan angka)
dsw() { # kunci pct [batas]
  eval "do_=\$O_$1; dp_=\$P_$1"
  [ -n "$dp_" ] || return 0
  case "$do_" in ''|*[!0-9]*) return 0;; esac
  [ "$do_" -gt 0 ] || return 0
  pctof "$do_" "$2"; dv_=$PCT
  case "$3" in
    S) if [ "$do_" -le 100 ]; then [ "$dv_" -gt 100 ] && dv_=100; else [ "$dv_" -gt 200 ] && dv_=200; fi;;
    '') ;;
    *) [ "$dv_" -gt "$3" ] && dv_=$3;;
  esac
  wz "$dp_" "$dv_"; hy_rec "$dp_"
}
init_dyn() {
  while read -r dk_ _; do
    [ -n "$dk_" ] || continue
    case "$dk_" in vm_pagecluster) nm_=page-cluster;; vm_*) nm_=${dk_#vm_};; k_*) nm_=${dk_#k_};; esac
    case "$dk_" in vm_*) dd_=/proc/sys/vm;; *) dd_=/proc/sys/kernel;; esac
    eval "dp_=\$P_$dk_"; [ -n "$dp_" ] || reg "$dk_" "$dd_/$nm_"
  done <<EOF
$DYN_LIST
EOF
  for dk_ in sched_latency_ns sched_min_granularity_ns sched_wakeup_granularity_ns sched_migration_cost_ns; do :; done
  # dituning sekali (bukan fungsi beban): kurangi overhead log OOM dan statistik scheduler
  reg vm_oom_dump_tasks /proc/sys/vm/oom_dump_tasks && wr vm_oom_dump_tasks 0
  reg k_sched_schedstats /proc/sys/kernel/sched_schedstats && wr k_sched_schedstats 0
  log "dyn: node dinamis terdaftar, total nodes=$NN"
}
apply_vm() {
  q_="$ES:$MPS:$IPS"
  [ "$q_" = "$LASTQ" ] && return 0
  LASTQ=$q_
  while read -r dk_ dsg_ da_ db_ dc_; do
    [ -n "$dk_" ] || continue
    case "$dsg_" in MP) dsv_=$MPS;; IP) dsv_=$IPS;; *) dsv_=$ES;; esac
    lin "$da_" "$db_" "$dsv_"; dsw "$dk_" "$LR" "$dc_"
  done <<EOF
$DYN_LIST
EOF
  lin 130 60 "$ES"; SCP=$LR; lin 115 80 "$ES"; MGP=$LR
  for dk_ in sched_latency_ns sched_min_granularity_ns sched_wakeup_granularity_ns sched_migration_cost_ns; do dsw "k_$dk_" "$SCP"; done
  for dk_ in sched_upmigrate sched_downmigrate sched_group_upmigrate sched_group_downmigrate; do dsw "k_$dk_" "$MGP"; done
  lin 100 150 "$IPS"; nrq_=$LR; lin 100 60 "$IPS"; rex_=$LR
  for dn_ in $BDEVS; do dsw "nrq_$dn_" "$nrq_"; dsw "ioexp_$dn_" "$rex_"; done
  read -r SWAPV 2>/dev/null < /proc/sys/vm/swappiness
}
