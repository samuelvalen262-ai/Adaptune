#!/system/bin/sh
# Deskripsi modul di manajer root (Magisk/KernelSU/APatch) mengikuti status nyata modul.
# Hanya teks; tidak ada nilai kernel yang diubah di sini.
case "$(getprop persist.sys.locale)$(getprop ro.product.locale)" in id*|*id-ID*|*in-ID*) DL=id;; *) DL=en;; esac
if [ "$DL" = id ]; then
  DESC_BASE="🚀 Tuning kernel adaptif ⚡ Profil otomatis 🎚️ Mode Harmoni 🤝 Pelindung suhu & baterai 🌡️🔋 Anti-bootloop 🛡️ WebUI kaca premium 🖤✨ By vale-AI 💙"
else
  DESC_BASE="🚀 Adaptive kernel tuning ⚡ Auto profiles 🎚️ Harmony Mode 🤝 Heat & battery guard 🌡️🔋 Anti-bootloop 🛡️ Premium glass WebUI 🖤✨ By vale-AI 💙"
fi
desc_state() { # $1 = pend|boot|run|shell|neutral|safe|stop|noroot
  if [ "$DL" = id ]; then
    case "$1" in
      pend) echo "[📦 Terpasang ✨ Belum aktif: reboot atau soft reboot dulu 🔄]";;
      boot) echo "[⏳ Memuat… menunggu perangkat selesai boot 🕐]";;
      run) echo "[✅ Terpasang & berjalan 🚀 Siap digunakan 🎉]";;
      shell) echo "[🐚 Berjalan (mode shell) ⚠️ Fitur terbatas]";;
      neutral) echo "[⏸️ Mode Netral 😌 Tuning dijeda]";;
      safe) echo "[🛡️ Mode aman 🔒 Tuning dilewati]";;
      noroot) echo "[🚫 Tanpa root ❌ Tuning dilewati]";;
      *) echo "[⏹️ Belum berjalan 😴 Reboot, soft reboot, atau jalankan ulang]";;
    esac
  else
    case "$1" in
      pend) echo "[📦 Installed ✨ Not active yet: reboot or soft reboot first 🔄]";;
      boot) echo "[⏳ Loading… waiting for boot to finish 🕐]";;
      run) echo "[✅ Installed & running 🚀 Ready to use 🎉]";;
      shell) echo "[🐚 Running (shell mode) ⚠️ Limited features]";;
      neutral) echo "[⏸️ Neutral Mode 😌 Tuning paused]";;
      safe) echo "[🛡️ Safe mode 🔒 Tuning skipped]";;
      noroot) echo "[🚫 No root ❌ Tuning skipped]";;
      *) echo "[⏹️ Not running 😴 Reboot, soft reboot, or start again]";;
    esac
  fi
}
set_desc() { # $1 = status, $2 = folder modul (opsional)
  _mp="${2:-${MODDIR:-/data/adb/modules/adaptune}}/module.prop"
  [ -f "$_mp" ] || return 0
  _new="description=$(desc_state "$1") $DESC_BASE"
  grep -qxF "$_new" "$_mp" 2>/dev/null && return 0
  _tf="${_mp}.tmp"
  while IFS= read -r _ln || [ -n "$_ln" ]; do
    case "$_ln" in description=*) printf '%s\n' "$_new";; *) printf '%s\n' "$_ln";; esac
  done < "$_mp" > "$_tf" 2>/dev/null && cat "$_tf" > "$_mp" 2>/dev/null
  rm -f "$_tf" 2>/dev/null
  return 0
}
state_notify() { # $1 judul, $2 isi (tanpa syarat NOTIFY; dipakai saat pasang/berhenti)
  cmd notification post -S bigtext -t "$1" adaptune_state "$2" >/dev/null 2>&1 &
}
