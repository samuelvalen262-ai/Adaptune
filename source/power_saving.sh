# Daya & pemindaian (opsional, default mati). Semua nilai asli disimpan di $DATA/power.orig supaya bisa dipulihkan bila daemon mati paksa.
#  REFCAP=1  : batasi refresh rate puncak ke 60 Hz selama profil Hemat Baterai dan layar menyala (Settings.System peak_refresh_rate, Android 10+).
#  SCANOFF=1 : matikan pemindaian Wi-Fi dan BLE latar (wifi_scan_always_enabled, ble_scan_always_enabled) selama modul aktif.
PW_REF=0; PW_SCN=0; PWKEY=""; PW_O_PEAK=""; PW_O_WIFI=""; PW_O_BLE=""; PWF="$DATA/power.orig"
pw_put() { # ns kunci nilai ("null" atau kosong = hapus pengaturan)
  case "$3" in ''|null) settings delete "$1" "$2" >/dev/null 2>&1;; *) settings put "$1" "$2" "$3" >/dev/null 2>&1;; esac
}
pw_note() { echo "$1=$2" >> "$PWF"; }
pw_unnote() { [ -f "$PWF" ] || return 0; grep -v "^$1=" "$PWF" > "$PWF.t" 2>/dev/null; mv "$PWF.t" "$PWF"; [ -s "$PWF" ] || rm -f "$PWF"; return 0; }
power_ref_on() {
  [ "$PW_REF" = 1 ] && return 0
  PW_O_PEAK=$(settings get system peak_refresh_rate 2>/dev/null)
  case "$PW_O_PEAK" in ''|null) ;; *) _pi=${PW_O_PEAK%%.*}; case "$_pi" in ''|*[!0-9]*) ;; *) [ "$_pi" -le 60 ] && return 0;; esac;; esac
  pw_note peak "${PW_O_PEAK:-null}"; pw_put system peak_refresh_rate 60.0; PW_REF=1
}
power_ref_off() { [ "$PW_REF" = 1 ] || return 0; pw_put system peak_refresh_rate "${PW_O_PEAK:-null}"; pw_unnote peak; PW_REF=0; PW_O_PEAK=""; }
power_scan_on() {
  [ "$PW_SCN" = 1 ] && return 0
  PW_O_WIFI=$(settings get global wifi_scan_always_enabled 2>/dev/null); PW_O_BLE=$(settings get global ble_scan_always_enabled 2>/dev/null)
  [ "$PW_O_WIFI" = 1 ] && { pw_note wifi 1; pw_put global wifi_scan_always_enabled 0; }
  [ "$PW_O_BLE" = 1 ] && { pw_note ble 1; pw_put global ble_scan_always_enabled 0; }
  PW_SCN=1
}
power_scan_off() {
  [ "$PW_SCN" = 1 ] || return 0
  [ "$PW_O_WIFI" = 1 ] && pw_put global wifi_scan_always_enabled 1
  [ "$PW_O_BLE" = 1 ] && pw_put global ble_scan_always_enabled 1
  pw_unnote wifi; pw_unnote ble; PW_SCN=0; PW_O_WIFI=""; PW_O_BLE=""
}
power_off() { power_ref_off; power_scan_off; rm -f "$PWF"; PWKEY=""; return 0; }
power_tick() {
  _pr=0; [ "${REFCAP:-0}" = 1 ] && [ "${ACT:-}" = battery ] && [ "${SCR:-1}" = 1 ] && [ "${NEU:-0}" != 1 ] && [ "${SDK:-0}" -ge 29 ] 2>/dev/null && _pr=1
  _ps=0; [ "${SCANOFF:-0}" = 1 ] && [ "${NEU:-0}" != 1 ] && _ps=1
  [ "$_pr:$_ps" = "$PWKEY" ] && return 0
  PWKEY="$_pr:$_ps"
  if [ "$_pr" = 1 ]; then power_ref_on; [ "$PW_REF" = 1 ] && event_power ref; else [ "$PW_REF" = 1 ] && { power_ref_off; event_power refoff; }; fi
  if [ "$_ps" = 1 ]; then [ "$PW_SCN" = 0 ] && { power_scan_on; event_power scan; }; else [ "$PW_SCN" = 1 ] && { power_scan_off; event_power scanoff; }; fi
  [ "$PW_REF" = 0 ] && [ "$PW_SCN" = 0 ] && rm -f "$PWF"
  return 0
}
pw_recover() { # daemon sebelumnya mati paksa: kembalikan pengaturan yang tersimpan
  [ -f "$PWF" ] || return 0
  while IFS== read -r k_ v_; do
    case "$k_" in peak) pw_put system peak_refresh_rate "$v_";; wifi) pw_put global wifi_scan_always_enabled "$v_";; ble) pw_put global ble_scan_always_enabled "$v_";; esac
  done < "$PWF"
  rm -f "$PWF"; logd "power: pengaturan dipulihkan dari sesi sebelumnya"
}
event_power() {
  if [ "$LOC_ID" = 1 ]; then
    case "$1" in ref) event "🔋 Refresh rate dibatasi 60 Hz (Hemat Baterai)";; refoff) event "🔋 Refresh rate dikembalikan";; scan) event "📡 Pemindaian Wi-Fi/BLE latar dimatikan";; scanoff) event "📡 Pemindaian Wi-Fi/BLE latar dikembalikan";; esac
  else
    case "$1" in ref) event "🔋 Refresh rate capped at 60 Hz (Battery Saver)";; refoff) event "🔋 Refresh rate restored";; scan) event "📡 Background Wi-Fi/BLE scanning off";; scanoff) event "📡 Background Wi-Fi/BLE scanning restored";; esac
  fi
}
