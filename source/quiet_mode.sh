# Mode Senyap: kurangi pencatatan dan diagnostik kernel/sistem yang tidak perlu. Dampaknya kecil tetapi nyata di perangkat yang sering mencatat (mis. saat tekanan memori).
#  QUIET=1 (ringan): console_loglevel kernel dibuat 1, oom_dump_tasks=0 (tidak menulis daftar proses saat OOM), sched_schedstats=0.
#  QUIETFULL=1 (penuh): + printk_devkmsg=off (userspace tidak menulis ke /dev/kmsg) + buffer logcat dikecilkan ke 64K.
# Semua nilai asli disimpan dan dipulihkan saat dimatikan, mode Netral, atau daemon berhenti. Log modul sendiri tidak diubah.
QUIETACT=0; QUIETKEY=""; Q_PK=""; Q_DK=""; Q_SS=""; Q_OD=""; Q_LG=""
QPK=/proc/sys/kernel/printk; QDK=/proc/sys/kernel/printk_devkmsg; QSS=/proc/sys/kernel/sched_schedstats; QOD=/proc/sys/vm/oom_dump_tasks
quiet_on() { # $1 = 1 ringan, 2 penuh
  if [ "$QUIETACT" = 0 ]; then
    { read -r Q_PK < "$QPK"; read -r Q_SS < "$QSS"; read -r Q_OD < "$QOD"; } 2>/dev/null
    set -- $Q_PK; [ "$#" -ge 4 ] && safe_write "$QPK" "1 $2 $3 $4"
    [ "$Q_SS" = 1 ] && safe_write "$QSS" 0
    [ "$Q_OD" = 1 ] && safe_write "$QOD" 0
    QUIETACT=1
  fi
}
quiet_full_on() {
  [ "$QUIETACT" = 2 ] && return 0
  { read -r Q_DK < "$QDK"; } 2>/dev/null
  [ -n "$Q_DK" ] && [ "$Q_DK" != off ] && safe_write "$QDK" off
  if command -v logcat >/dev/null 2>&1; then
    Q_LG=$(getprop persist.logd.size); [ -n "$Q_LG" ] || Q_LG=256K
    logcat -b all -G 64K >/dev/null 2>&1 &
  fi
  QUIETACT=2
}
quiet_off() {
  [ "$QUIETACT" = 0 ] && return 0
  [ -n "$Q_PK" ] && wz "$QPK" "$Q_PK"
  [ "$Q_SS" = 1 ] && wz "$QSS" 1
  [ "$Q_OD" = 1 ] && wz "$QOD" 1
  if [ "$QUIETACT" = 2 ]; then
    [ -n "$Q_DK" ] && wz "$QDK" "$Q_DK"
    [ -n "$Q_LG" ] && { logcat -b all -G "$Q_LG" >/dev/null 2>&1 & }
  fi
  QUIETACT=0; QUIETKEY=""; Q_PK=""; Q_DK=""; Q_SS=""; Q_OD=""; Q_LG=""; return 0
}
quiet_tick() {
  _qw=0
  if [ "${QUIET:-1}" = 1 ] && [ "${NEU:-0}" != 1 ]; then _qw=1; [ "${QUIETFULL:-0}" = 1 ] && _qw=2; fi
  [ "$_qw" = "$QUIETKEY" ] && return 0
  QUIETKEY=$_qw
  case "$_qw" in
    0) [ "$QUIETACT" != 0 ] && { quiet_off; QUIETKEY=0; event_quiet off; };;
    1) [ "$QUIETACT" = 2 ] && { quiet_off; QUIETKEY=1; }; quiet_on 1; [ "$QUIETACT" = 1 ] && event_quiet on;;
    2) quiet_on 2; quiet_full_on; event_quiet full;;
  esac
  return 0
}
event_quiet() {
  if [ "$LOC_ID" = 1 ]; then
    case "$1" in on) event "🔇 Mode Senyap aktif (ringan)";; full) event "🔇 Mode Senyap aktif (penuh)";; off) event "🔇 Mode Senyap dimatikan, nilai asli dikembalikan";; esac
  else
    case "$1" in on) event "🔇 Quiet Mode on (light)";; full) event "🔇 Quiet Mode on (full)";; off) event "🔇 Quiet Mode off, original values restored";; esac
  fi
}
