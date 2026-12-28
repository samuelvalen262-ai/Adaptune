#!/system/bin/sh
# Alat tambahan: daftar abaikan aplikasi dan statistik waktu per profil.
IGNL=" "
ign_load() { IGNL=" "; [ -f "$DATA/ignore.list" ] || return 0; while read -r ip_; do [ -n "$ip_" ] && IGNL="$IGNL$ip_ "; done < "$DATA/ignore.list"; return 0; }
ignored() { case "$IGNL" in *" $1 "*) return 0;; esac; return 1; }
PTF="$DATA/ptime"; PEP=0; PTD=""; PT_performance=0; PT_fast=0; PT_balanced=0; PT_battery=0
PWS_performance=0; PWS_fast=0; PWS_balanced=0; PWS_battery=0; PWN_performance=0; PWN_fast=0; PWN_balanced=0; PWN_battery=0
PSB=/sys/class/power_supply/battery
pt_reset() { PT_performance=0; PT_fast=0; PT_balanced=0; PT_battery=0; PWS_performance=0; PWS_fast=0; PWS_balanced=0; PWS_battery=0; PWN_performance=0; PWN_fast=0; PWN_balanced=0; PWN_battery=0; }
# Rata-rata daya (mW) per profil: hanya saat layar menyala dan tidak diisi daya. Angka kasar dari arus x tegangan baterai.
pw_sample() {
  [ "$SCR" = 1 ] && [ "$CHG" = Discharging ] || return 0
  case "$ACT" in performance|fast|balanced|battery) ;; *) return 0;; esac
  ua_=""; uv_=""; read -r ua_ 2>/dev/null < "$PSB/current_now"; read -r uv_ 2>/dev/null < "$PSB/voltage_now"
  ua_=${ua_#-}; case "$ua_$uv_" in ''|*[!0-9]*) return 0;; esac
  [ "$ua_" -lt 10000 ] && ua_=$((ua_*1000))      # sebagian perangkat melaporkan mA, bukan uA
  [ "$uv_" -lt 10000 ] && uv_=$((uv_*1000))      # mV -> uV
  pm_=$(( (ua_/1000) * (uv_/1000) / 1000 ))
  [ "$pm_" -ge 50 ] && [ "$pm_" -le 20000 ] || return 0
  eval "PWS_$ACT=\$((PWS_$ACT+pm_)); PWN_$ACT=\$((PWN_$ACT+1))"
}
pt_load() {
  PTD=$(date +%j); pt_reset; [ -f "$PTF" ] || return 0
  while IFS== read -r k_ v_; do
    case "$k_" in
      DAY) [ "$v_" = "$PTD" ] || { pt_reset; return 0; };;
      performance|fast|balanced|battery) case "$v_" in ''|*[!0-9]*) ;; *) eval "PT_$k_=$v_";; esac;;
      pw_performance|pw_fast|pw_balanced|pw_battery) p_=${k_#pw_}; case "$v_" in *[!0-9:]*|'') ;; *) eval "PWS_$p_=${v_%:*}; PWN_$p_=${v_#*:}";; esac;;
    esac
  done < "$PTF"
}
pt_acc() { # profil detik
  case "$2" in ''|*[!0-9]*) return 0;; esac
  case "$1" in performance|fast|balanced|battery) eval "PT_$1=\$((PT_$1+$2))";; esac
}
pt_flush() {
  { echo "DAY=$PTD"; echo "performance=$PT_performance"; echo "fast=$PT_fast"; echo "balanced=$PT_balanced"; echo "battery=$PT_battery"
    echo "pw_performance=$PWS_performance:$PWN_performance"; echo "pw_fast=$PWS_fast:$PWN_fast"; echo "pw_balanced=$PWS_balanced:$PWN_balanced"; echo "pw_battery=$PWS_battery:$PWN_battery"
  } > "$PTF.tmp" && mv "$PTF.tmp" "$PTF"
}
pt_tick() { # dipanggil jarang: tambahkan waktu profil berjalan, ganti hari bila perlu, simpan
  set -- $(date '+%s %j'); pn_=$1
  if [ "$2" != "$PTD" ]; then pt_reset; PTD=$2; PEP=$pn_; fi
  [ "$PEP" -gt 0 ] && pt_acc "$ACT" $((pn_-PEP)); PEP=$pn_; pw_sample; pt_flush
}
