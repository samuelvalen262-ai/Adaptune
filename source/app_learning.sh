#!/system/bin/sh
# Pembelajaran per aplikasi: rata-rata beban efektif tiap aplikasi (EWMA 3:1) disimpan lokal di $DATA/apps.stat (paket|rata2|jumlah sesi).
# Dipakai untuk menentukan lama pre-boost saat aplikasi yang sama dibuka lagi. Tidak dikirim ke mana pun.
APPPKG=""; APPSUM=0; APPN=0; LEARNH=""
DBBIN="${MODDIR:-/data/adb/modules/adaptune}/bin/adaptune-db"; DBF="$DATA/adaptune.db"
# Bila bin/adaptune-db ada (dibuat build-full.sh), statistik disimpan di SQLite; bila tidak, di apps.stat (teks).
db_metric() { [ -x "$DBBIN" ] && "$DBBIN" "$DBF" metric "$PERR" "$PBASE" "$WH" "$WE" "$WN" >/dev/null 2>&1; return 0; }
app_commit() {
  if [ -z "$APPPKG" ] || [ "$APPN" -lt 10 ]; then APPSUM=0; APPN=0; return 0; fi
  la_avg=$((APPSUM/APPN))
  if [ -x "$DBBIN" ]; then "$DBBIN" "$DBF" commit "$APPPKG" "$la_avg" >/dev/null 2>&1; logd "app(db): $APPPKG rata-rata beban $la_avg%"; APPSUM=0; APPN=0; return 0; fi
  la_f="$DATA/apps.stat"; la_new="$la_f.tmp"; la_found=0; : > "$la_new"
  if [ -f "$la_f" ]; then
    while IFS='|' read -r la_p la_a la_n; do
      [ -n "$la_p" ] || continue
      if [ "$la_p" = "$APPPKG" ]; then la_a=$(( (la_a*3 + la_avg)/4 )); la_n=$((la_n+1)); la_found=1; fi
      echo "$la_p|$la_a|$la_n" >> "$la_new"
    done < "$la_f"
  fi
  [ "$la_found" = 1 ] || echo "$APPPKG|$la_avg|1" >> "$la_new"
  tail -n 200 "$la_new" > "$la_f"; rm -f "$la_new"
  logd "app: $APPPKG rata-rata beban $la_avg%"
  APPSUM=0; APPN=0
}
app_hint() { # $1 paket -> sesuaikan pre-boost dari riwayat
  LEARNH=""
  if [ -x "$DBBIN" ]; then LEARNH=$("$DBBIN" "$DBF" hint "$1" 2>/dev/null)
  else [ -f "$DATA/apps.stat" ] || return 0
  while IFS='|' read -r la_p la_a la_n; do
    [ "$la_p" = "$1" ] && { LEARNH=$la_a; break; }
  done < "$DATA/apps.stat"
  fi
  case "$LEARNH" in ''|*[!0-9]*) LEARNH=""; return 0;; esac
  if [ "$LEARNH" -ge 50 ]; then BOOSTN=12; elif [ "$LEARNH" -lt 20 ]; then BOOSTN=4; fi
  return 0
}

# --- Binary opsional (dibuat build-full.sh): pengklasifikasi C++ dan aturan Lua ---
CLSBIN="${MODDIR:-/data/adb/modules/adaptune}/bin/adaptune-classify"; LUABIN="${MODDIR:-/data/adb/modules/adaptune}/bin/lua"; RULES="$DATA/rules.lua"
cls_heavy() { # $1 paket -> sukses bila daftar bawaan C++ menilai "heavy"
  [ -x "$CLSBIN" ] || return 1
  [ "$(LD_LIBRARY_PATH="${MODDIR}/bin${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" "$CLSBIN" -c "$1" 2>/dev/null)" = heavy ]
}
lua_rules() { # $1 paket -> rules.lua boleh mengubah TYPE dan BOOSTN (hanya saat aplikasi dibuka)
  [ -x "$LUABIN" ] && [ -f "$RULES" ] || return 0
  if command -v timeout >/dev/null 2>&1; then lr_out=$(timeout 3 "$LUABIN" "$RULES" "$1" "$TYPE" "${LEARNH:-0}" 2>/dev/null) || return 0
  else lr_out=$("$LUABIN" "$RULES" "$1" "$TYPE" "${LEARNH:-0}" 2>/dev/null) || return 0; fi
  for lr_l in $lr_out; do
    case "$lr_l" in
      boost=[0-9]|boost=[0-9][0-9]) lr_b=${lr_l#boost=}; [ "$lr_b" -le 30 ] && BOOSTN=$lr_b;;
      type=game|type=general|type=camera) TYPE=${lr_l#type=};;
    esac
  done
  logd "lua rules: $1 -> TYPE=$TYPE BOOSTN=$BOOSTN"
  return 0
}
