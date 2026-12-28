# Kompatibilitas Android 9-17 (API 28-37). Fitur diperiksa dari kemampuan nyata perangkat, bukan hanya nomor versi.
COMPAT_MIN=28; COMPAT_MAX=37
compat_sdk() { [ -n "$SDK" ] || SDK=$(getprop ro.build.version.sdk); }
compat_api() { # keluaran: ok | old | new | unknown
  compat_sdk
  case "$SDK" in ''|*[!0-9]*) echo unknown; return 0;; esac
  [ "$SDK" -lt "$COMPAT_MIN" ] && { echo old; return 0; }
  [ "$SDK" -gt "$COMPAT_MAX" ] && { echo new; return 0; }
  echo ok
}
# compat_report: baris "item|status|catatan" (status: ok, fallback, tidak ada)
compat_report() {
  compat_sdk
  echo "android|$(compat_api)|Android $(getprop ro.build.version.release) (API $SDK); didukung Android 9-17 (API 28-37)"
  for f_ in cpu memory io; do
    if [ -r "/proc/pressure/$f_" ]; then echo "psi_$f_|ok|/proc/pressure/$f_"; else echo "psi_$f_|fallback|tidak ada; memakai /proc/stat dan MemAvailable"; fi
  done
  for c_ in cmd inotifyd mkfifo timeout nsenter; do
    if command -v "$c_" >/dev/null 2>&1; then echo "$c_|ok|tersedia"; else echo "$c_|fallback|tidak ada; fitur terkait dilewati atau memakai jalur lain"; fi
  done
  if [ "${SDK:-0}" -ge 30 ] 2>/dev/null; then echo "wifi_low_latency|ok|Android 11+"; else echo "wifi_low_latency|tidak ada|butuh Android 11+; dilewati"; fi
  [ -e /dev/cpuctl/top-app/cpu.uclamp.min ] && echo "uclamp|ok|cpuctl top-app" || echo "uclamp|tidak ada|dilewati"
  [ -e /dev/stune/top-app/schedtune.boost ] && echo "schedtune|ok|stune top-app" || echo "schedtune|tidak ada|dilewati"
  if command -v getenforce >/dev/null 2>&1; then echo "selinux|ok|$(getenforce 2>/dev/null)"; else echo "selinux|fallback|getenforce tidak ada"; fi
  t_="${RT:-/tmp}/.compat_$$"; echo a > "$t_" 2>/dev/null && sed -i 's/a/b/' "$t_" 2>/dev/null && read -r s_ < "$t_" && [ "$s_" = b ] && echo "sed_i|ok|tersedia" || echo "sed_i|tidak ada|sed -i tidak berfungsi; pembaruan config bisa gagal"; rm -f "$t_"
}
