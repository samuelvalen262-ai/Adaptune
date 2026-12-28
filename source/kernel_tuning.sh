#!/system/bin/sh
# Tuning kernel: VM, scheduler CPU, schedutil, cgroup uclamp/stune, I/O scheduler + tunables.
# Prinsip: deteksi node -> backup nilai asli sekali -> tulis relatif (persen dari nilai asli) / kontinu.
NN=0; BDEVS=""; LASTVM=""; LASTD=""; IOKEY=""; TYPE=general; SWAPV=""; IOS=""

reg() { # key path : daftarkan node jika ada & bisa ditulis
  [ -w "$2" ] || return 1
  read -r v 2>/dev/null < "$2" || return 1
  safe_write "$2" "$v" || return 1
  eval "O_$1=\$v; P_$1=\$2; HP_$1=\$2"; HY_KEYS="$HY_KEYS $1"; NN=$((NN+1))
}
sw() { # key pct : tulis nilai asli * pct / 100
  eval "o=\$O_$1; p=\$P_$1"
  [ -n "$p" ] || return 0
  case "$o" in ''|*[!0-9]*) return 0;; esac
  pctof "$o" "$2"; wz "$p" "$PCT"; hy_rec "$p"
}
wr() { eval "p=\$P_$1"; [ -n "$p" ] && { wz "$p" "$2"; hy_rec "$p"; }; return 0; }

# Perangkat block penyimpanan eksternal (kartu SD / OTG): tidak di-tuning, tempat IMG bind mount berada
ext_blk() {
  EXTB=""
  while read -r dv mp _; do
    case "$mp" in /mnt/media_rw/*|/mnt/pass_through/*) ;; *) continue;; esac
    case "$dv" in
      *public:*,*) mm=${dv##*:}; rl=$(readlink -f "${SYSDEV:-/sys/dev/block}/${mm%,*}:${mm#*,}" 2>/dev/null)
        [ -n "$rl" ] || continue
        if [ -e "$rl/partition" ]; then rl=${rl%/*}; fi
        EXTB="$EXTB ${rl##*/}";;
      /dev/block/*|/dev/*) nm=${dv##*/}; case "$nm" in mmcblk*p[0-9]*) nm=${nm%p[0-9]*};; sd[a-z][0-9]*) nm=${nm%%[0-9]*};; esac; EXTB="$EXTB $nm";;
    esac
  done < "${MOUNTS:-/proc/mounts}"
}
init_kernel() {
  ext_blk
  for n in swappiness vfs_cache_pressure dirty_ratio dirty_background_ratio dirty_expire_centisecs dirty_writeback_centisecs watermark_scale_factor stat_interval; do
    reg "vm_$n" "/proc/sys/vm/$n"
  done
  for n in sched_latency_ns sched_min_granularity_ns sched_wakeup_granularity_ns sched_migration_cost_ns; do
    reg "k_$n" "/proc/sys/kernel/$n"
  done
  for e in $POLS; do
    p=${e%%:*}; n=${p##*/}; PNAMES="$PNAMES $n"
    # governor aktif dibaca dari kebijakan: turunan schedutil vendor (mis. sugov_ext) punya direktori sendiri; bila tidak ada pakai schedutil
    gv_=""; { read -r gv_ < "$p/scaling_governor"; } 2>/dev/null; gd_=schedutil
    case "$gv_" in ''|*[!A-Za-z0-9_]*) ;; *) [ -d "$p/$gv_" ] && gd_=$gv_;; esac
    reg "up_$n" "$p/$gd_/up_rate_limit_us" || reg "up_$n" "$p/$gd_/rate_limit_us"
    reg "dn_$n" "$p/$gd_/down_rate_limit_us"
  done
  reg uclamp /dev/cpuctl/top-app/cpu.uclamp.min
  reg stune /dev/stune/top-app/schedtune.boost
  for b in /sys/block/*; do
    n=${b##*/}
    case "$n" in loop*|ram*|zram*|dm-*|sr*|md*|*boot*|*rpmb*) continue;; esac
    case " $EXTB " in *" $n "*) log "lewati penyimpanan eksternal: $n"; continue;; esac
    [ -e "$b/queue/scheduler" ] || continue
    BDEVS="$BDEVS $n"
    for f in scheduler read_ahead_kb iostats add_random; do
      [ -r "$b/queue/$f" ] && { read -r x < "$b/queue/$f"; safe_write "$b/queue/$f" "$x"; }
    done
    reg "ioexp_$n" "$b/queue/iosched/read_expire"
    reg "nrq_$n" "$b/queue/nr_requests"
  done
  log "kernel nodes terdaftar: $NN | bdev:$BDEVS"
}

# schedutil rate limit + uclamp/stune top-app: kontinu
apply_dyn() {
  UCV=$(( (UC0 + (UC1-UC0)*ES/100)/5*5 ))
  UPV=$(( (UPA + (UPB-UPA)*ES/100)/250*250 ))
  DNV=$(( (DNA + (DNB-DNA)*ES/100)/1000*1000 ))
  k="$UCV:$UPV:$DNV"; [ "$k" = "$LASTD" ] && return 0; LASTD=$k
  wr uclamp "$UCV"; wr stune "$UCV"
  for n in $PNAMES; do wr "up_$n" "$UPV"; wr "dn_$n" "$DNV"; done
}
# scheduler CPU (persen dari nilai asli) + I/O scheduler sesuai tipe aplikasi
apply_io() {
  [ "$HY_IOS" = 1 ] && return 0
  case "$TYPE" in
    game)   PREF="none mq-deadline noop";;
    camera) PREF="mq-deadline kyber none";;
    *) case "$ACT" in
         performance|fast) PREF="none mq-deadline noop";;
         battery)          PREF="mq-deadline bfq cfq deadline none";;
         *)                PREF="mq-deadline kyber deadline cfq none";;
       esac;;
  esac
  for n in $BDEVS; do
    q=/sys/block/$n/queue
    read -r av 2>/dev/null < "$q/scheduler" || continue
    av=" $av "; pick=""
    for s in $PREF; do
      case "$av" in *"[$s]"*) pick=""; break;; *" $s "*) pick=$s; break;; esac
    done
    [ -n "$pick" ] && wz "$q/scheduler" "$pick"
    # iostats sengaja dibiarkan aktif: app_prediction.sh membaca /sys/block/*/stat untuk estimasi latensi storage
    wz "$q/add_random" 0
  done
  for n in $BDEVS; do IOS=$(sed -n 's/.*\[\(.*\)\].*/\1/p' "/sys/block/$n/queue/scheduler" 2>/dev/null); break; done
}
apply_ra() { [ "$HY_RA" = 1 ] && return 0; for n in $BDEVS; do wz "/sys/block/$n/queue/read_ahead_kb" "$1"; hy_rec "/sys/block/$n/queue/read_ahead_kb"; done 2>/dev/null; }

classify_app() { # $1 = paket; tipe dipelajari dari beban sebelumnya
  case "$1" in
    *camera*|*Camera*) TYPE=camera;;
    *launcher*|*systemui*|*.home*) TYPE=general;;
    *) case "$CLSC" in
         *"|$1=g|"*) TYPE=game;;
         *"|$1=n|"*) TYPE=general;;
         *) [ "${#CLSC}" -gt 3000 ] && CLSC=""
            if grep -qxF "$1" "$DATA/learned.list" 2>/dev/null || cls_heavy "$1"; then TYPE=game; CLSC="$CLSC|$1=g|"; else TYPE=general; CLSC="$CLSC|$1=n|"; fi;;
       esac;;
  esac
}
