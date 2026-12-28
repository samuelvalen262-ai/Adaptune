# Pemeriksaan PID daemon yang aman: PID di berkas dipercaya hanya bila /proc/<pid>/cmdline memuat adaptune dan service.sh.
# Mencegah sinyal/kill salah sasaran bila PID lama dipakai ulang proses lain (mis. setelah reboot).
daemon_pid() {
  _dd=${DATA:-${D:-/data/adb/adaptune}}; _dp=""
  [ -f "$_dd/pid" ] && { read -r _dp < "$_dd/pid"; } 2>/dev/null
  case "$_dp" in ''|*[!0-9]*) return 1;; esac
  [ -r "/proc/$_dp/cmdline" ] || return 1
  case "$(tr '\0' ' ' < "/proc/$_dp/cmdline" 2>/dev/null)" in *adaptune*service.sh*) echo "$_dp"; return 0;; esac
  return 1
}
dsig() { _ds=$(daemon_pid) || return 1; kill "$1" "$_ds" 2>/dev/null; }
# Membaca cfg/config tanpa mengeksekusinya sebagai skrip: hanya kunci yang dikenal dengan nilai aman (huruf/angka/_ . -) yang dipakai;
# baris rusak atau berisi perintah diabaikan. Menggantikan ". config" yang akan menjalankan apa pun yang tertulis di berkas itu.
cfg_load() {
  [ -f "${1:-${CFG:-${D:-/data/adb/adaptune}/cfg}/config}" ] || return 0
  while IFS='=' read -r _lk _lv; do
    case "$_lk" in SEL|NOTIFY|LAUNCH|ANIM|DEXOPT|RENDER|HARMONY|NEUTRAL|COOL|COOLLV|GUARDON|HOTC|LOWB|IDLEM|LOGLEVEL|LOGMASK|LOGEXP|LOGBASE|CHGMODE|NETMODE|NETWIFI|FOCUS|FOCUSDND|QUIET|QUIETFULL|REFCAP|SCANOFF|RESOLVER|JVMLITE|FRAMEADAPT|FRAMETOL|FRAMEFPS|CHGLIMIT|CHGHOT|CHGHOTC|CLEANAUTO|TCPCC) ;; *) continue;; esac
    case "$_lv" in *[!A-Za-z0-9_.-]*) continue;; esac
    eval "$_lk=\"\$_lv\""
  done < "${1:-${CFG:-${D:-/data/adb/adaptune}/cfg}/config}"
  return 0
}

