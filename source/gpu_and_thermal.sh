#!/system/bin/sh
# GPU & bus memori (devfreq) + sensor termal. Semua node dideteksi; yang tidak ada dilewati.
GPUN=""; BUSN=""; GPUBUSY=""; GPUBV=""; TZS=""; TMAX=0; THR=0
init_gpu() {
  for d in /sys/class/devfreq/*; do
    [ -w "$d/min_freq" ] && [ -w "$d/max_freq" ] || continue
    fr=$(cat "$d/available_frequencies" 2>/dev/null); [ -n "$fr" ] || continue
    dn=${d##*/}
    case "$dn" in *kgsl*|*mali*|*gpu*|*g3d*) kd=g;; *ddr*|*llcc*|*dram*|*dmc*|*cpubw*) kd=b;; *) continue;; esac
    lo=""; hi=""
    for f in $fr; do
      case "$f" in ''|*[!0-9]*) continue;; esac
      [ -z "$lo" ] && { lo=$f; hi=$f; }
      [ "$f" -lt "$lo" ] && lo=$f; [ "$f" -gt "$hi" ] && hi=$f
    done
    [ -n "$lo" ] || continue
    ky=$(echo "$dn" | tr -c 'A-Za-z0-9\n' _)
    reg "gmin_$ky" "$d/min_freq" && reg "gmax_$ky" "$d/max_freq" || continue
    case "$kd" in g) GPUN="$GPUN $d|$lo|$hi";; b) BUSN="$BUSN $d|$lo|$hi";; esac
  done
  # Beban GPU: KGSL (Qualcomm) atau /sys/kernel/gpu/gpu_busy (umum di Mali Samsung/MediaTek). Dipakai hanya bila berisi bilangan 0-100.
  for g_ in /sys/class/kgsl/kgsl-3d0/gpu_busy_percentage /sys/kernel/gpu/gpu_busy; do
    [ -r "$g_" ] || continue
    gv_=""; { read -r gv_ _ < "$g_"; } 2>/dev/null; gv_=${gv_%\%}
    case "$gv_" in ''|*[!0-9]*) continue;; esac
    [ "$gv_" -le 100 ] || continue
    GPUBUSY=$g_; break
  done
  log "gpu:$GPUN bus:$BUSN busy:$GPUBUSY"
}
apply_gpu() {
  gy_=1
  if [ "$HY_GPU" = 1 ]; then
    if hy_guarding; then HY_GPD=1
    else gy_=0; [ "$HY_GPD" = 1 ] && { hy_restore_group gpu; HY_GPD=0; }; fi
  fi
  if [ "$gy_" = 1 ]; then
    for e in $GPUN; do
      p=${e%%|*}; r=${e#*|}; lo=${r%%|*}; hi=${r#*|}
      gd_=$((hi-lo)); pctof "$gd_" "$GFL"; fmin=$((lo + PCT)); pctof "$gd_" "$GCE"; fmax=$((lo + PCT))
      read -r cm 2>/dev/null < "$p/max_freq" || cm=$hi
      if [ "$fmax" -ge "$cm" ]; then wz "$p/max_freq" "$fmax"; wz "$p/min_freq" "$fmin"
      else wz "$p/min_freq" "$fmin"; wz "$p/max_freq" "$fmax"; fi
      hy_rec "$p/max_freq"; hy_rec "$p/min_freq"
    done 2>/dev/null
  fi
  [ "$HY_BUS" = 1 ] && return 0
  for e in $BUSN; do
    p=${e%%|*}; r=${e#*|}; lo=${r%%|*}; hi=${r#*|}
    gd_=$((hi-lo)); pctof "$gd_" "$BFL"; wz "$p/min_freq" $((lo + PCT)); hy_rec "$p/min_freq"
  done
}
# Sensor suhu + batas trip passive/hot per zona (bila ada) untuk menghitung thermal headroom
TZL=""; HEADR=99
init_thermal() {
  c=0
  for z in /sys/class/thermal/thermal_zone*; do
    [ -r "$z/temp" ] || continue
    read -r ty 2>/dev/null < "$z/type"
    case "$ty" in *cpu*|*soc*|*tsens*|*gpu*|*cluster*|*skin*) ;; *) continue;; esac
    TZS="$TZS $z/temp"; c=$((c+1))
    lim=0
    for tt in "$z"/trip_point_*_type; do
      [ -r "$tt" ] || continue
      read -r ty2 < "$tt" 2>/dev/null
      case "$ty2" in passive|hot) ;; *) continue;; esac
      read -r tv2 < "${tt%_type}_temp" 2>/dev/null || continue
      case "$tv2" in ''|*[!0-9]*) continue;; esac
      [ "$tv2" -gt 1000 ] && tv2=$((tv2/1000))
      [ "$tv2" -ge 40 ] || continue
      if [ "$lim" = 0 ] || [ "$tv2" -lt "$lim" ]; then lim=$tv2; fi
    done
    TZL="$TZL $z/temp|$lim"
    [ "$c" -ge 8 ] && break
  done
  # Sensor yang ada tetapi tidak terbaca (ENODATA pada sebagian MediaTek): bila tidak satu pun terbaca, pakai sensor papan (NTC) sebagai cadangan
  ok_=0
  for e in $TZL; do
    v_=""; { read -r v_ < "${e%%|*}"; } 2>/dev/null
    case "$v_" in ''|*[!0-9]*) ;; *) ok_=1; break;; esac
  done
  if [ "$ok_" = 0 ]; then
    for z in /sys/class/thermal/thermal_zone*; do
      ty=""; { read -r ty < "$z/type"; } 2>/dev/null
      case "$ty" in *ntc*|*board*|*pcb*|*quiet*) ;; *) continue;; esac
      v_=""; { read -r v_ < "$z/temp"; } 2>/dev/null
      case "$v_" in ''|*[!0-9]*) continue;; esac
      TZL="$TZL $z/temp|0"
    done
  fi
}
read_thermal() {
  TMAX=0; HEADR=99
  for e in $TZL; do
    f=${e%%|*}; lim=${e#*|}
    read -r tv 2>/dev/null < "$f" || continue
    case "$tv" in ''|*[!0-9]*) continue;; esac
    [ "$tv" -gt 1000 ] && tv=$((tv/1000))
    [ "$tv" -gt 120 ] && continue
    [ "$tv" -gt "$TMAX" ] && TMAX=$tv
    if [ "$lim" -gt 0 ]; then hd=$((lim-tv)); [ "$hd" -lt "$HEADR" ] && HEADR=$hd; fi
  done
  return 0
}
