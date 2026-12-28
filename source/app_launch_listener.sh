#!/system/bin/sh
# Listener peluncuran aplikasi (event-driven, tanpa polling): membaca event log sistem.
# Berjalan hanya saat dibutuhkan. Mengirim USR2 ke daemon utama.
RESOLV=""; LKIND=""
start_listener() {
  [ "$LISTEN" = 1 ] && return 0
  MAINPID=$$
  # jalur Binder (opsional, butuh resolver.jar dari build-full.sh); gagal -> logcat
  RJ="$DATA/resolver.jar"
  # Resolver Binder = JVM (app_process) yang tetap hidup dan membaca tiap 1,5 dtk: boros RAM. Default mati (RESOLVER=0); logcat berbasis kejadian lebih ringan dan tidak telat.
  if [ "${RESOLVER:-0}" = 1 ] && [ -f "$RJ" ] && [ "$RESOLV" != 0 ]; then
    if [ -z "$RESOLV" ]; then
      if { command -v timeout >/dev/null 2>&1 && timeout 15 app_process -Djava.class.path="$RJ" /system/bin Resolver >/dev/null 2>&1; } || { ! command -v timeout >/dev/null 2>&1 && app_process -Djava.class.path="$RJ" /system/bin Resolver >/dev/null 2>&1; }; then
        RESOLV=1; event "🔌 Deteksi aplikasi lewat Binder aktif"
      else RESOLV=0; event "ℹ️ Resolver Binder tidak cocok di perangkat ini, memakai logcat"; logw "resolver gagal"; fi
    fi
    if [ "$RESOLV" = 1 ]; then
      app_process -Djava.class.path="$RJ" /system/bin Resolver watch "$RT/launch" "$MAINPID" >/dev/null 2>&1 &
      LPID=$!; LISTEN=1; LKIND=binder; return 0
    fi
  fi
  LKIND=logcat
  kill_stale_logcat
  (
    LASTP=""
    sh -c 'echo $$ > "$0"; exec logcat -b events -T 1 -v brief am_proc_start:I wm_set_resumed_activity:I "*:S"' "$RT/lpid" 2>/dev/null |
    while read -r l; do
      d=${l#*\[}; d=${d%\]*}
      case "$l" in
        *am_proc_start*) t=${d#*,}; t=${t#*,}; t=${t#*,}; pkg=${t%%,*}
          # kolom ke-5 = jenis proses; hanya "activity" (termasuk top-activity) yang peluncuran sungguhan, bukan service/broadcast/provider latar
          ty=${t#*,}; ty=${ty%%,*}; case "$ty" in *activity*) ;; *) pkg="";; esac;;
        *wm_set_resumed*) t=${d#*,}; pkg=${t%%/*};;
        *) continue;;
      esac
      [ -z "$pkg" ] || [ "$pkg" = "$LASTP" ] && continue
      LASTP=$pkg
      echo "$pkg" > "$RT/launch"
      kill -USR2 "$MAINPID" 2>/dev/null || break
    done
  ) &
  LPID=$!; LISTEN=1
}
# Mencegah proses logcat yatim (bocor RAM) bila listener dimulai ulang sebelum yang lama berhenti. PID dipakai hanya bila cmdline-nya memang logcat.
kill_stale_logcat() {
  _lp=""; [ -f "$RT/lpid" ] && { read -r _lp < "$RT/lpid"; } 2>/dev/null
  case "$_lp" in ''|*[!0-9]*) return 0;; esac
  case "$(tr '\0' ' ' < "/proc/$_lp/cmdline" 2>/dev/null)" in *logcat*) kill "$_lp" 2>/dev/null;; esac
  rm -f "$RT/lpid"
}
stop_listener() {
  [ "$LISTEN" = 1 ] || return 0
  kill_stale_logcat
  kill "$LPID" 2>/dev/null
  LISTEN=0
}
