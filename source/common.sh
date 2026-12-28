#!/system/bin/sh
MODID="adaptune"
DATA="/data/adb/$MODID"
CFG="$DATA/cfg"
RT="/dev/.adaptune"
LOG="$DATA/log.txt"
BKP="$DATA/backup.list"
STATUS="$RT/status"
EVENTS="$RT/events"
mkdir -p "$DATA" "$CFG" "$RT" 2>/dev/null
# Jam mengikuti zona waktu Android: date bawaan sistem (toybox) membaca zona perangkat; date milik Termux/PATH lain bisa jatuh ke UTC.
[ -x /system/bin/date ] && date() { /system/bin/date "$@"; }
HIST="$DATA/history"
chmod 755 "$RT" 2>/dev/null

# Level log: 0 Critical, 1 Error, 2 Warning, 3 Info, 4 Debug, 5 Trace. Default 0 (hanya kejadian kritis).
# Disimpan lokal di $LOG, ukuran dibatasi, tidak pernah dikirim otomatis.
logx() {
  [ "${LOGLEVEL:-0}" -ge "$1" ] 2>/dev/null || return 0
  shift
  echo "$(date '+%m-%d %H:%M:%S') $*" >> "$LOG"
  if [ "$(wc -c < "$LOG" 2>/dev/null || echo 0)" -gt 131072 ]; then tail -c 65536 "$LOG" > "$LOG.tmp" && mv "$LOG.tmp" "$LOG"; fi
  return 0
}
logc() { logx 0 "$@"; }
loge() { logx 1 "$@"; }
logw() { logx 2 "$@"; }
log()  { logx 3 "$@"; }
logd() { logx 4 "$@"; }
logt() { logx 5 "$@"; }
# Debug/Trace bersifat sementara: kembali otomatis ke LOGBASE saat LOGEXP lewat
log_expire() {
  [ "${LOGLEVEL:-0}" -ge 4 ] 2>/dev/null || return 0
  le_n=$(date +%s)
  if [ "${LOGEXP:-0}" -le "$le_n" ]; then
    LOGLEVEL=${LOGBASE:-0}; LOGEXP=0
    sed -i -e "s/^LOGLEVEL=.*/LOGLEVEL=$LOGLEVEL/" -e "s/^LOGEXP=.*/LOGEXP=0/" "$CFG/config" 2>/dev/null
    event "📝 Level log kembali otomatis ke $LOGLEVEL"; logc "level log kembali otomatis ke $LOGLEVEL"
  fi
  return 0
}

# Format baris: "<epoch> <level> <teks>". Level: i=info, w=peringatan, c=kritis, r=rekomendasi.
# Level w/c/r juga disimpan permanen di $HIST (maks 300 baris, dipangkas ke 200) agar bisa dilihat setelah terlewat.
hist_add() {
  _hl=$(tail -n 1 "$HIST" 2>/dev/null)
  [ "${_hl#* }" = "$1 $2" ] && return 0
  echo "$(date +%s) $1 $2" >> "$HIST"
  if [ "$(wc -l < "$HIST" 2>/dev/null || echo 0)" -gt 300 ]; then tail -n 200 "$HIST" > "$HIST.tmp" && mv "$HIST.tmp" "$HIST"; fi
  return 0
}
evt() {
  _l=$1; shift; _t=$*
  echo "$(date +%s) $_l $_t" >> "$EVENTS"
  if [ "$(wc -l < "$EVENTS" 2>/dev/null || echo 0)" -gt 80 ]; then tail -n 40 "$EVENTS" > "$EVENTS.tmp" && mv "$EVENTS.tmp" "$EVENTS"; fi
  case "$_l" in w|c|r) hist_add "$_l" "$_t";; esac
  return 0
}
event() { evt i "$@"; }

# wz NODE NILAI: penulis ringan untuk jalur panas (pencadangan sudah ditangani hy_rec/init). Menulis hanya bila nilai aktif berbeda.
wz() {
  _wc=""; { read -r _wc < "$1"; } 2>/dev/null
  case "$_wc" in *\[*\]*) _wc=${_wc#*\[}; _wc=${_wc%%\]*};; esac
  [ -n "$_wc" ] && [ "$_wc" = "$2" ] && return 0
  { echo "$2" > "$1"; } 2>/dev/null
}
safe_write() {
  _p="$1"; _v="$2"
  [ -e "$_p" ] || return 1
  [ -w "$_p" ] || chmod u+w "$_p" 2>/dev/null
  [ -w "$_p" ] || { logd "SKIP tidak writable: $_p"; return 1; }
  if ! grep -qF "$_p|" "$BKP" 2>/dev/null; then
    _o=$(cat "$_p" 2>/dev/null | head -n 1)
    case "$_o" in *\[*\]*) _o=$(echo "$_o" | sed -n 's/.*\[\(.*\)\].*/\1/p');; esac
    [ -n "$_o" ] && echo "$_p|$_o" >> "$BKP"
  fi
  # Zero-change guard: bila nilai aktif sudah sama dengan target, lewati tulis (tanpa fork; cadangan nilai asli sudah tersimpan di atas)
  _c=""; read -r _c < "$_p" 2>/dev/null
  case "$_c" in *\[*\]*) _c=${_c#*\[}; _c=${_c%%\]*};; esac
  [ -n "$_c" ] && [ "$_c" = "$_v" ] && { logt "SAMA $_p = $_v"; return 0; }
  echo "$_v" > "$_p" 2>/dev/null || { logw "GAGAL tulis: $_p"; return 1; }
  logt "OK $_p = $_v"
  return 0
}

pctof() { # PCT = $1 * $2 / 100 (dibulatkan ke bawah). Perkalian dilakukan setelah pembagian sehingga tidak meluap pada shell 32-bit (arm32): hasilnya tepat sama
  PCT=$(( $1/100*$2 + $1%100*$2/100 ))
}
cfg_sanitize() { # nilai konfigurasi numerik yang rusak (berkas diedit tangan, salah ketik) dikembalikan ke bawaan agar aritmetika tidak menghentikan daemon
  for _ck in HARMONY:1 NEUTRAL:0 COOL:0 COOLLV:2 GUARDON:1 HOTC:42 LOWB:15 IDLEM:1 LOGLEVEL:0 LOGMASK:0 LOGBASE:0 CHGMODE:0 NETMODE:1 NETWIFI:1 FOCUS:1 FOCUSDND:0 QUIET:1 QUIETFULL:0 REFCAP:0 SCANOFF:0 RESOLVER:0 JVMLITE:1 FRAMEADAPT:0 FRAMETOL:3 FRAMEFPS:0 CHGLIMIT:0 CHGHOT:0 CHGHOTC:41 CLEANAUTO:0 NOTIFY:1 LAUNCH:1 ANIM:0 DEXOPT:0 RENDER:0; do
    _cn=${_ck%%:*}; eval "_cv=\$$_cn"
    case "$_cv" in ''|*[!0-9]*|??????????*) eval "$_cn=${_ck#*:}";; esac
  done
  case "$LOGEXP" in ''|*[!0-9]*) LOGEXP=0;; esac   # epoch detik (10 digit): tidak ikut batas panjang di atas
  case "$TCPCC" in *[!a-z0-9_]*) TCPCC="";; esac
}
restore_all() {
  [ -f "$BKP" ] || return 0
  while IFS='|' read -r _p _v; do
    [ -w "$_p" ] && echo "$_v" > "$_p" 2>/dev/null
  done < "$BKP"
  rm -f "$BKP"
  log "Nilai asli dipulihkan"
}

# Status ke WebUI hanya ditulis saat dibutuhkan: WebUI terbuka (menyentuh $RT/ui), profil/pesan berubah, atau tiap 5 siklus (detak).
SC=0; LASTSA=""; LASTUI=""
status_tick() {
  SC=$((SC+1)); UIV=""; read -r UIV 2>/dev/null < "$RT/ui"
  if { [ -n "$UIV" ] && [ "$UIV" != "$LASTUI" ]; } || [ "$SC" -ge 5 ] || [ "$ACT:$MSG" != "$LASTSA" ]; then LASTUI=$UIV; SC=0; LASTSA="$ACT:$MSG"; write_status; fi
}
write_status() {
  {
    echo "engine=shell"; echo "profile=$ACT"; echo "mode=$SEL"; echo "soc=$SOC"; echo "root=$ROOT"
    echo "tier=$TIER"; echo "sdk=$SDK"; echo "conflict=${CONF:-none}"
    echo "battery=$CAP"; echo "charging=$CHG"; echo "btemp=$BTEMP"; echo "since=$PSINCE"
    echo "load=$LOAD"; echo "pred=$PRED"; echo "es=$ES"; echo "lvl=$LVL"
    echo "floor=$FL"; echo "ceil=$CE"; echo "ra=$RA"; echo "swap=$SWAPV"; echo "iosched=$IOS"; echo "type=$TYPE"; echo "nodes=$NN"; echo "intv=$INTV"; echo "temp=$TMAX"; echo "thr=$THR"; echo "gfl=$GFL"; echo "gce=$GCE"; echo "bfl=$BFL"; echo "bln=$BLN"; echo "mp=$MPS"; echo "ip=$IPS"
    echo "game=$GAME"; echo "launch=$LAUNCHPKG"; echo "reason=$REASON"; echo "lkind=$LKIND"; echo "integrity=${INTEG:-1}"; echo "hotc=${HOTE:-$HOTC}"; echo "net=${NETKIND:-none}"; echo "netact=${NETACT:-0}"; echo "wifill=${WFLL:-0}"; echo "focus=${FOCUSACT:-0}"; echo "frame=${FRM_ST:-off}"; echo "frametgt=${FRM_TGT:-0}"; echo "framefps=$(( ${FRM_F10:-0}/10 ))"; echo "framebias=${FRM_BIAS:-0}"; echo "framepkg=${FRM_PKG:-}"; echo "chgctl=${CHG_ST:-off}"; echo "chgwhy=${CHG_WHY:-}"; echo "chgnode=${CHG_NODE##*/}"; echo "quiet=${QUIETACT:-0}"; echo "selfcpu=${SELFCPU:-0}"; echo "selfrss=${SELFRSS:-0}"; echo "power=${PW_REF:-0}${PW_SCN:-0}"; echo "plug=$PLUG"; echo "plugsrc=$PLUGSRC"; echo "chgmode=${CHGMODE:-0}"; echo "shellmode=${SHELLMODE:-0}"; echo "archbad=$ARCHBAD"; echo "arch=${DEVARCH:-?}"; echo "binarch=${BINARCH:-?}"; echo "natmiss=$NATMISS"; echo "wake=${WAKEPID:+1}"; echo "wakes=$WAKES"; echo "bn=$BN"; echo "pred_app=$PRED_APP"; echo "harmony=$HARMONY"; echo "neutral=$NEUTRAL"; echo "cool=$COOL"; echo "cool_on=$COOLON"; echo "idle_on=$IDLEON"; echo "bootguard=$BOOTGUARD"; echo "perr=$PERR"; echo "wh=$WH"; echo "we=$WE"; echo "wn=$WN"; echo "pbase=$PBASE"; echo "headr=$HEADR"; echo "loglevel=$LOGLEVEL"; echo "lockdown=$LOCKDOWN"; echo "hy_n=$HY_N"; echo "hy_list=${HY_WHO# }"
    echo "sensekind=${SENSEKIND:-}"; echo "sensen=${SENSEN:-0}"; echo "msg=$MSG"; echo "msgts=${MSGTS:-}"; echo "notify=$NOTIFY"; echo "lboost=$LAUNCH"; echo "anim=$ANIM"; echo "dexopt=$DEXOPT"; echo "render=$RENDER"; echo "listener=$LISTEN"; echo "ts=$(date +%s)"
  } > "$STATUS.tmp" && mv "$STATUS.tmp" "$STATUS"
}
