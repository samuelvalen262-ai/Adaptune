#!/system/bin/sh
# Kontrol pengisian (opsional, mati secara bawaan). Dua pemicu, satu mekanisme jeda-lanjut:
#   CHGLIMIT (>=50): jeda pengisian saat baterai mencapai batas dan lanjut lagi saat turun 5 poin (menjaga umur baterai).
#   CHGHOT=1: jeda pengisian saat suhu baterai >= CHGHOTC (mis. main game sambil mengecas) dan lanjut setelah turun 3 C.
# Hanya dipakai bila ada node kernel yang benar-benar bisa ditulis DAN terbaca ulang dengan nilai yang sama; selain itu fitur
# menyatakan "tidak ada node" dan tidak melakukan apa pun. Penanda $DATA/chg.paused menjamin pengisian dilanjutkan lagi saat
# daemon berhenti, modul dihapus, atau perangkat dinyalakan ulang. Tidak pernah menjeda bila baterai < 10%.
CHG_NODE=""; CHG_NV=""; CHG_PV=""; CHG_ST=off; CHG_PAUSED=0; CHG_WHY=""; CHG_UNP=0; CHG_COOL=0; CHG_LIM=0; CHG_HOTP=0; CHG_BAD=0; CHG_NC=0
CHG_CAND="input_suspend|0|1 charging_enabled|1|0 battery_charging_enabled|1|0 batt_slate_mode|0|1"
CHG_PS=/sys/class/power_supply/battery
chg_scan() { # cari node pertama yang bisa ditulis dan nilainya sedang "normal" -> CHG_NODE, CHG_NV (normal), CHG_PV (jeda)
  CHG_NODE=""
  for chg_c in $CHG_CAND; do
    chg_n=${chg_c%%|*}; chg_r=${chg_c#*|}; chg_nv=${chg_r%%|*}; chg_pv=${chg_r#*|}
    [ -w "$CHG_PS/$chg_n" ] || continue
    chg_v=""; { read -r chg_v < "$CHG_PS/$chg_n"; } 2>/dev/null
    [ "$chg_v" = "$chg_nv" ] || continue
    CHG_NODE=$CHG_PS/$chg_n; CHG_NV=$chg_nv; CHG_PV=$chg_pv; return 0
  done
  return 1
}
chg_write() { # $1=node $2=nilai; benar bila baca-ulang sama
  echo "$2" > "$1" 2>/dev/null; chg_rb=""; { read -r chg_rb < "$1"; } 2>/dev/null; [ "$chg_rb" = "$2" ]
}
chg_pause() { # $1=alasan (limit|hot)
  [ -n "$CHG_NODE" ] || chg_scan || { CHG_ST=nonode; return 1; }
  if chg_write "$CHG_NODE" "$CHG_PV"; then
    CHG_PAUSED=1; CHG_WHY=$1; CHG_ST=paused; echo "$CHG_NODE|$CHG_NV" > "$DATA/chg.paused"
    if [ "$1" = hot ]; then if [ "$LOC_ID" = 1 ]; then event "🔋 Pengisian dijeda: suhu baterai $((BTEMP/10))°C"; else event "🔋 Charging paused: battery at $((BTEMP/10))°C"; fi
    else if [ "$LOC_ID" = 1 ]; then event "🔋 Pengisian dijeda: baterai ${CAP}% (batas ${CHGLIMIT}%)"; else event "🔋 Charging paused: battery ${CAP}% (limit ${CHGLIMIT}%)"; fi; fi
    return 0
  fi
  chg_write "$CHG_NODE" "$CHG_NV"; CHG_ST=nowrite; CHG_BAD=1; CHG_NODE=""    # tidak bisa dipastikan: kembalikan dan jangan coba lagi
  return 1
}
chg_resume() { # lanjutkan pengisian memakai node dari penanda (tahan daemon restart)
  chg_f=$CHG_NODE; chg_v=$CHG_NV
  [ -f "$DATA/chg.paused" ] && { IFS='|' read -r chg_f chg_v < "$DATA/chg.paused"; } 2>/dev/null
  [ -n "$chg_f" ] && [ -w "$chg_f" ] && echo "$chg_v" > "$chg_f" 2>/dev/null
  rm -f "$DATA/chg.paused"
  [ "$CHG_PAUSED" = 1 ] && { if [ "$LOC_ID" = 1 ]; then event "🔋 Pengisian dilanjutkan"; else event "🔋 Charging resumed"; fi; }
  CHG_PAUSED=0; CHG_WHY=""; [ "$CHG_ST" = paused ] && CHG_ST=ok
  return 0
}
chg_restore() { [ -f "$DATA/chg.paused" ] && chg_resume; return 0; }   # dipanggil saat daemon mulai/berhenti dan saat uninstall
chg_tick() { # dipanggil bersama read_guard (CAP, PLUG, BTEMP sudah segar)
  case "$CHGLIMIT" in ''|*[!0-9]*) CHGLIMIT=0;; esac
  if [ "$CHGLIMIT" -lt 50 ] && [ "${CHGHOT:-0}" != 1 ]; then
    [ "$CHG_PAUSED" = 1 ] && chg_resume
    CHG_ST=off; CHG_LIM=0; CHG_HOTP=0; return 0
  fi
  [ "$CHG_BAD" = 1 ] && return 0
  if [ "$CHG_ST" = off ]; then CHG_NC=0; if chg_scan; then CHG_ST=ok; else CHG_ST=nonode; fi     # fitur baru dinyalakan: cek node sekarang, bukan menunggu batas tercapai
  elif [ "$CHG_ST" = nonode ]; then CHG_NC=$((CHG_NC+1)); [ "$CHG_NC" -ge 30 ] && { CHG_NC=0; chg_scan && CHG_ST=ok; }; fi
  case "$CAP" in ''|*[!0-9]*) return 0;; esac
  case "$BTEMP" in ''|*[!0-9]*|??????*) return 0;; esac                     # suhu tak terbaca/negatif: jangan memutuskan apa pun
  case "$CHGLIMIT" in ''|*[!0-9]*) CHGLIMIT=0;; esac; case "$CHGHOTC" in ''|*[!0-9]*) CHGHOTC=41;; esac
  [ "$CHG_COOL" -gt 0 ] && CHG_COOL=$((CHG_COOL-1))
  if [ "$PLUG" != 1 ]; then
    # tercabut (atau kernel melaporkan offline saat dijeda): butuh 3 pembacaan berturut-turut sebelum dianggap benar-benar tercabut
    if [ "$CHG_PAUSED" = 1 ]; then CHG_UNP=$((CHG_UNP+1)); [ "$CHG_UNP" -ge 3 ] && { chg_resume; CHG_COOL=12; CHG_UNP=0; }; fi
    CHG_LIM=0; CHG_HOTP=0; [ "$CHG_PAUSED" = 1 ] || { [ "$CHG_ST" = nonode ] || CHG_ST=ok; }
    return 0
  fi
  CHG_UNP=0
  if [ "${CHGLIMIT:-0}" -ge 50 ] 2>/dev/null; then
    if [ "$CAP" -ge "$CHGLIMIT" ]; then CHG_LIM=1; elif [ "$CAP" -le $((CHGLIMIT-5)) ]; then CHG_LIM=0; fi
  else CHG_LIM=0; fi
  if [ "${CHGHOT:-0}" = 1 ]; then
    chg_hc=${CHGHOTC:-41}; [ "$chg_hc" -lt 36 ] && chg_hc=36; [ "$chg_hc" -gt 50 ] && chg_hc=50
    if [ "$BTEMP" -ge $((chg_hc*10)) ] && [ "$CAP" -ge 10 ]; then CHG_HOTP=1; elif [ "$BTEMP" -le $(((chg_hc-3)*10)) ]; then CHG_HOTP=0; fi
  else CHG_HOTP=0; fi
  chg_why=""; [ "$CHG_LIM" = 1 ] && chg_why=limit; [ "$CHG_HOTP" = 1 ] && chg_why=hot
  if [ -n "$chg_why" ]; then
    if [ "$CHG_PAUSED" != 1 ] && [ "$CHG_COOL" -eq 0 ]; then chg_pause "$chg_why"; fi
  else
    [ "$CHG_PAUSED" = 1 ] && chg_resume
    [ "$CHG_ST" = off ] && CHG_ST=ok
  fi
  [ "$CHG_PAUSED" != 1 ] && [ "$CHG_ST" = off ] && CHG_ST=ok
  return 0
}
