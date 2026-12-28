# Tuning jaringan (Wi-Fi dan seluler). Hanya aktif saat layar menyala dan ada beban berat (game atau profil Performance).
# NETMODE=1: sysctl TCP aman. NETWIFI=1: tambah mode latensi rendah Wi-Fi (cmd wifi force-low-latency-mode, Android 11+) saat game dan Wi-Fi tersambung.
# TCPCC (opsional, kosong = tidak diubah): algoritma congestion control (mis. bbr) dipakai hanya selama optimasi aktif dan hanya bila kernel menyediakannya.
# Semua perubahan dipulihkan saat beban turun, layar mati, mode Netral, atau daemon berhenti. Tidak menyentuh buffer atau jalur radio.
NETACT=0; WFLL=0; NETKIND=none; NETKEY=""; NET_O1=""; NET_O2=""; NET_O3=""
TCPCCP=/proc/sys/net/ipv4/tcp_congestion_control; TCPCCA=/proc/sys/net/ipv4/tcp_available_congestion_control
TCPSS=/proc/sys/net/ipv4/tcp_slow_start_after_idle; TCPMP=/proc/sys/net/ipv4/tcp_mtu_probing
net_kind() {
  NETKIND=none; _ns=""
  { read -r _ns < /sys/class/net/wlan0/operstate; } 2>/dev/null
  [ "$_ns" = up ] && { NETKIND=wifi; return 0; }
  for _ni in /sys/class/net/rmnet_data[0-9]* /sys/class/net/ccmni[0-9]* /sys/class/net/rmnet[0-9]* /sys/class/net/seth_*; do
    [ -e "$_ni/operstate" ] || continue
    _ns=""; { read -r _ns < "$_ni/operstate"; } 2>/dev/null
    [ "$_ns" = up ] && { NETKIND=cell; return 0; }
  done
  return 0
}
net_on() {
  [ "$NETACT" = 1 ] && return 0
  { read -r NET_O1 < "$TCPSS"; read -r NET_O2 < "$TCPMP"; } 2>/dev/null
  safe_write "$TCPSS" 0; safe_write "$TCPMP" 1
  net_cc_on
  NETACT=1; logd "jaringan: sysctl TCP aktif"
}
net_cc_on() { # ganti algoritma hanya bila diminta, tersedia di kernel, dan berbeda dari yang sekarang
  case "$TCPCC" in ''|*[!a-z0-9_]*) return 0;; esac
  _av=""; _cur=""; { read -r _av < "$TCPCCA"; read -r _cur < "$TCPCCP"; } 2>/dev/null
  case " $_av " in *" $TCPCC "*) ;; *) return 0;; esac
  [ "$_cur" = "$TCPCC" ] && return 0
  NET_O3=$_cur; safe_write "$TCPCCP" "$TCPCC"
}
wifi_ll() { # $1=enabled|disabled; status 0 hanya bila perintah benar-benar berhasil (dipanggil hanya saat transisi)
  command -v cmd >/dev/null 2>&1 || return 1
  if command -v timeout >/dev/null 2>&1; then _wo=$(timeout 5 cmd wifi force-low-latency-mode "$1" 2>&1); else _wo=$(cmd wifi force-low-latency-mode "$1" 2>&1); fi
  _wr=$?
  case "$_wo" in *nknown*|*xception*|*rror*|*nvalid*) return 1;; esac
  return "$_wr"
}
net_off() {
  if [ "$NETACT" = 1 ]; then
    [ -n "$NET_O1" ] && wz "$TCPSS" "$NET_O1"; [ -n "$NET_O2" ] && wz "$TCPMP" "$NET_O2"; [ -n "$NET_O3" ] && { wz "$TCPCCP" "$NET_O3"; NET_O3=""; }
    NETACT=0
  fi
  [ "$WFLL" = 1 ] && { wifi_ll disabled; WFLL=0; }
  NETKEY=""; return 0
}
net_tick() {
  if [ "${NETMODE:-1}" != 1 ] || [ "${SCR:-1}" != 1 ] || [ "${NEU:-0}" = 1 ]; then
    [ "$NETACT" = 1 ] || [ "$WFLL" = 1 ] && { net_off; event_net off; }
    NETKIND=none; return 0
  fi
  net_kind
  _nw=0; { [ "$TYPE" = game ] || [ "$ACT" = performance ]; } && _nw=1
  _nl=0; [ "$_nw" = 1 ] && [ "${SDK:-0}" -ge 30 ] 2>/dev/null && [ "${NETWIFI:-1}" = 1 ] && [ "$TYPE" = game ] && [ "$NETKIND" = wifi ] && _nl=1
  [ "$_nw:$_nl" = "$NETKEY" ] && return 0
  NETKEY="$_nw:$_nl"
  if [ "$_nw" = 1 ]; then [ "$NETACT" = 0 ] && { net_on; event_net on; }; else [ "$NETACT" = 1 ] && { net_off; NETKEY="0:0"; event_net off; }; fi
  if [ "$_nl" = 1 ] && [ "$WFLL" = 0 ]; then if wifi_ll enabled; then WFLL=1; event_net wifi; else logd "jaringan: mode latensi rendah Wi-Fi tidak didukung atau ditolak"; fi
  elif [ "$_nl" = 0 ] && [ "$WFLL" = 1 ]; then wifi_ll disabled; WFLL=0; fi
  return 0
}
event_net() {
  if [ "$LOC_ID" = 1 ]; then
    case "$1" in on) event "📶 Jaringan: optimasi TCP aktif ($NETKIND)";; wifi) event "📶 Wi-Fi: mode latensi rendah aktif";; off) event "📶 Jaringan: kembali ke bawaan";; esac
  else
    case "$1" in on) event "📶 Network: TCP optimization on ($NETKIND)";; wifi) event "📶 Wi-Fi: low-latency mode on";; off) event "📶 Network: back to defaults";; esac
  fi
}
