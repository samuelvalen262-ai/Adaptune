#!/system/bin/sh
LASTNT=0
notify() {
  [ "$NOTIFY" = 1 ] || return 0
  n=$(date +%s); [ $((n-LASTNT)) -lt 1 ] && return 0
  LASTNT=$n
  cmd notification post -S bigtext -t "$1" adaptune "$2" >/dev/null 2>&1 &
}
reason_txt() { # $1 alasan -> teks singkat bahasa perangkat
  if [ "$LOC_ID" = 1 ]; then
    case "$1" in game) echo "🎮 aplikasi berat";; camera) echo "📷 kamera";; hot) echo "🌡️ suhu tinggi";; low) echo "🪫 baterai rendah";; manual) echo "✋ dipilih manual";; *) echo "🤖 diatur otomatis oleh modul";; esac
  else
    case "$1" in game) echo "🎮 heavy app";; camera) echo "📷 camera";; hot) echo "🌡️ high temperature";; low) echo "🪫 low battery";; manual) echo "✋ chosen manually";; *) echo "🤖 managed automatically by the module";; esac
  fi
}
notify_profile() { # $1 lama $2 baru $3 alasan -> set MSG (status & notifikasi)
  pname "$1"; A=$PN; pname "$2"; B=$PN
  if [ "$1" = "$2" ] || [ "$A" = "$B" ]; then
    if [ "$LOC_ID" = 1 ]; then TXT="✅ Profil aktif: $B"; else TXT="✅ Active profile: $B"; fi
  else
    R=$(reason_txt "$3")
    if [ "$LOC_ID" = 1 ]; then TXT="🔄 Profil: $A → $B ($R)"; else TXT="🔄 Profile: $A → $B ($R)"; fi
  fi
  MSG="$TXT"; MSGTS=$(date +%s)
  notify "AdapTune" "$MSG"
}
