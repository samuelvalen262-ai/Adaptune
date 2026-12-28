# Mode Fokus: saat game (aplikasi berat) di layar dan layar menyala, kurangi gangguan di latar belakang. Semua opsional dan dapat dikembalikan.
#  FOCUSDND=1 : Jangan Ganggu (prioritas saja) selama game, hanya bila DND sedang mati; dikembalikan setelah game.
#  Daftar pengguna ($DATA/focus.list, satu paket per baris): aplikasi di daftar ditandai tidak aktif (am set-inactive) selama game agar tidak bangun di latar belakang.
# Paket sistem, peluncur, keyboard, telepon, dan manajer root selalu ditolak. Tidak ada aplikasi yang dimatikan paksa atau dihapus.
FOCUSACT=0; FOCUSZ=""; FOCUSLST="$DATA/focus.list"; FOCUSDONE=""
focus_blocked() { # 0 = paket dilarang / tidak valid
  case "$1" in
    ''|*[!A-Za-z0-9._]*) return 0;;
    android|android.*|com.android.*|com.google.android.gms*|com.google.android.gsf*|*inputmethod*|*keyboard*|*launcher*|*systemui*|*dialer*|*telecom*|*phone*|*magisk*|*kernelsu*|*apatch*|*adaptune*|moe.shizuku*|me.weishu*) return 0;;
  esac
  return 1
}
focus_list() { [ -f "$FOCUSLST" ] && while read -r fp_; do focus_blocked "$fp_" || echo "$fp_"; done < "$FOCUSLST"; }
focus_on() {
  [ "$FOCUSACT" = 1 ] && return 0
  FOCUSACT=1; FOCUSDONE=""; FOCUSZ=""
  if [ "${FOCUSDND:-0}" = 1 ]; then
    FOCUSZ=$(settings get global zen_mode 2>/dev/null)
    if [ "$FOCUSZ" = 0 ]; then cmd notification set_dnd priority >/dev/null 2>&1 & : > "$DATA/focus.dnd"; else FOCUSZ=""; fi
  fi
  fl_=$(focus_list)
  if [ -n "$fl_" ]; then
    FOCUSDONE=""
    for fp_ in $fl_; do [ "$fp_" = "$APPPKG" ] || [ "$fp_" = "$FGPKG" ] && continue; FOCUSDONE="$FOCUSDONE $fp_"; done
    [ -n "$FOCUSDONE" ] && { ( for fp_ in $FOCUSDONE; do am set-inactive "$fp_" true; done ) >/dev/null 2>&1 & }
  fi
  logd "fokus: aktif dnd=${FOCUSZ:-tidak} apps=$FOCUSDONE"
  event_focus on
}
focus_off() {
  [ "$FOCUSACT" = 1 ] || return 0
  FOCUSACT=0
  [ "$FOCUSZ" = 0 ] && { cmd notification set_dnd off >/dev/null 2>&1 & rm -f "$DATA/focus.dnd"; }
  [ -n "$FOCUSDONE" ] && { ( for fp_ in $FOCUSDONE; do am set-inactive "$fp_" false; done ) >/dev/null 2>&1 & }
  FOCUSZ=""; FOCUSDONE=""; return 0
}
focus_tick() {
  if [ "${FOCUS:-1}" != 1 ] || [ "${SCR:-1}" != 1 ] || [ "${NEU:-0}" = 1 ] || [ "$TYPE" != game ]; then
    [ "$FOCUSACT" = 1 ] && { focus_off; event_focus off; }
    return 0
  fi
  [ "${FOCUSDND:-0}" = 1 ] || [ -s "$FOCUSLST" ] || return 0
  focus_on
}
event_focus() {
  if [ "$LOC_ID" = 1 ]; then
    case "$1" in on) event "🎯 Mode Fokus aktif${FOCUSZ:+ (Jangan Ganggu)}${FOCUSDONE:+ + aplikasi latar dibatasi}";; off) event "🎯 Mode Fokus selesai, pengaturan dikembalikan";; esac
  else
    case "$1" in on) event "🎯 Focus Mode on${FOCUSZ:+ (Do Not Disturb)}${FOCUSDONE:+ + background apps restricted}";; off) event "🎯 Focus Mode ended, settings restored";; esac
  fi
}
focus_recover() { # daemon sebelumnya mati paksa saat DND dinyalakan modul
  [ -f "$DATA/focus.dnd" ] || return 0
  z_=$(settings get global zen_mode 2>/dev/null); [ "$z_" = 1 ] && { cmd notification set_dnd off >/dev/null 2>&1 & }
  rm -f "$DATA/focus.dnd"
}
