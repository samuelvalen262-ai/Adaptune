#!/system/bin/sh
apply_qcom() { for n in sched_upmigrate sched_downmigrate sched_group_upmigrate sched_group_downmigrate; do reg "k_$n" "/proc/sys/kernel/$n"; done; }
apply_mtk()     { :; }
apply_exynos()  { :; }
apply_unisoc()  { :; }
apply_tensor()  { :; }
apply_generic() { :; }

read_guard() {
  read -r CAP 2>/dev/null < /sys/class/power_supply/battery/capacity || CAP=""   # kosong = tidak terbaca (jangan dianggap baterai rendah)
  read -r CHG 2>/dev/null < /sys/class/power_supply/battery/status || CHG=Unknown
  read -r BTEMP 2>/dev/null < /sys/class/power_supply/battery/temp || BTEMP=0
  # Deteksi charger: CHGMODE=0 memakai perilaku lama (hanya status "Charging"); 1/2 juga mengenali "Full" dan
  # "Not charging" (mis. proteksi baterai Samsung) bila ada sumber daya aktif (usb/ac/wireless online=1).
  PLUG=0; PLUGSRC=""
  case "$CHG" in Charging) PLUG=1; PLUGSRC=battery;; Full) PLUG=1; PLUGSRC=full;; esac
  if [ "$PLUG" = 0 ]; then
    for _ps in /sys/class/power_supply/*/online; do
      [ -f "$_ps" ] || continue; read -r _o 2>/dev/null < "$_ps"
      [ "$_o" = 1 ] && { PLUG=1; _n=${_ps%/online}; PLUGSRC=${_n##*/}; break; }
    done
  fi
  if [ "${CHGMODE:-0}" -ge 1 ] 2>/dev/null; then
    [ "$PLUG" = 1 ] && UNPLUG=0 || UNPLUG=1
    if [ "$PLUG" != "$LASTPLUG" ]; then
      if [ -n "$LASTPLUG" ]; then
        if [ "$PLUG" = 1 ]; then event "⚡ Charger terhubung ($PLUGSRC)"; else event "🔌 Charger dicabut"; fi
      fi
      LASTPLUG=$PLUG
    fi
  else
    [ "$CHG" = "Charging" ] && UNPLUG=0 || UNPLUG=1
  fi
  GUARD=""
  HOTE=${HOTC:-42}
  [ "$HOTE" -lt 30 ] 2>/dev/null && HOTE=30; [ "$HOTE" -gt 50 ] 2>/dev/null && HOTE=50
  # CHGMODE=2: saat tercolok batas suhu diturunkan 2 C (panas charger + beban); tidak pernah di bawah 30 C
  [ "${CHGMODE:-0}" = 2 ] && [ "$PLUG" = 1 ] && { HOTE=$((HOTE-2)); [ "$HOTE" -lt 30 ] && HOTE=30; }
  [ "${GUARDON:-1}" = 1 ] || return 0
  [ "${HOTC:-42}" -lt 30 ] 2>/dev/null && HOTC=30; [ "${HOTC:-42}" -gt 50 ] 2>/dev/null && HOTC=50
  hot=$((HOTE*10))
  # acuan = suhu baterai; pemicu awal = suhu CPU (batas+8 C)
  if [ "$BTEMP" -ge "$hot" ] 2>/dev/null || [ "${TMAX:-0}" -ge $((HOTE+8)) ] 2>/dev/null; then GUARD=hot
  elif [ "$UNPLUG" = 1 ] && [ -n "$CAP" ] && [ "$CAP" -le "${LOWB:-15}" ] 2>/dev/null; then GUARD=low; fi
  return 0
}
