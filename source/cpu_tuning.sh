#!/system/bin/sh
POLS=""; PNAMES=""
init_tuning() {
  for d in /sys/devices/system/cpu/cpufreq/policy[0-9]*; do
    [ -e "$d/cpuinfo_max_freq" ] || continue
    read -r mn < "$d/cpuinfo_min_freq"; read -r mx < "$d/cpuinfo_max_freq"
    read -r a < "$d/scaling_min_freq"; read -r b < "$d/scaling_max_freq"
    # nilai bukan angka (node rusak/tak terbaca) membuat hitungan frekuensi berhenti total di shell ketat: lewati policy itu saja
    case "$mn" in ''|*[!0-9]*) continue;; esac; case "$mx" in ''|*[!0-9]*) continue;; esac
    case "$a" in ''|*[!0-9]*) continue;; esac; case "$b" in ''|*[!0-9]*) continue;; esac
    safe_write "$d/scaling_min_freq" "$a"; safe_write "$d/scaling_max_freq" "$b"
    POLS="$POLS $d:$mn:$mx"
  done
  for f in /sys/class/backlight/*/brightness /sys/class/leds/lcd-backlight/brightness; do
    [ -r "$f" ] && { BL=$f; break; }
  done
}
apply_limits() {
  if [ "$HY_CPUF" = 1 ]; then
    if hy_guarding; then HY_CPUD=1
    else
      [ "$HY_CPUD" = 1 ] && { hy_restore_group cpuf; HY_CPUD=0; }
      return 0
    fi
  fi
  for e in $POLS; do
    p=${e%%:*}; r=${e#*:}; mn=${r%%:*}; mx=${r#*:}
    fmin=$((mn + (mx-mn)*$1/100)); fmax=$((mn + (mx-mn)*$2/100))
    read -r cmax 2>/dev/null < "$p/scaling_max_freq" || cmax=$mx
    if [ "$fmax" -ge "$cmax" ]; then wz "$p/scaling_max_freq" "$fmax"; wz "$p/scaling_min_freq" "$fmin"
    else wz "$p/scaling_min_freq" "$fmin"; wz "$p/scaling_max_freq" "$fmax"; fi
  done 2>/dev/null
  for e in $POLS; do hy_rec "${e%%:*}/scaling_max_freq"; hy_rec "${e%%:*}/scaling_min_freq"; done
}
