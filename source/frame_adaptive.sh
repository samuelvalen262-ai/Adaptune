#!/system/bin/sh
# Frame Adaptif (opsional, FRAMEADAPT=1): menyesuaikan batas CPU/GPU untuk SETIAP aplikasi yang sedang dibuka, tanpa daftar aplikasi.
# Kurva beban AdapTune tetap dasar penentu batas (FL/CE/GCE). Lapisan ini hanya menambahkan geseran kecil (bias) yang dipelajari dari
# kelancaran frame aplikasi di depan: naik cepat bila frame terlambat, turun pelan bila frame stabil, supaya tenaga tidak terbuang.
# Target FPS dipelajari sendiri untuk tiap aplikasi dari frame tertinggi yang dicapainya (dikunci ke nilai umum, tidak melebihi refresh
# layar); FRAMEFPS > 0 memaksa satu nilai untuk semua. Aplikasi pada daftar abaikan (ignore.list) dilewati.
# Tidak aktif saat ada pengaman suhu/baterai, Mode Netral, atau layar mati. Tanpa data frame modul berjalan seperti biasa.
# Tidak ada proses yang hidup terus: satu pembacaan dumpsys singkat hanya bila aplikasi sedang aktif bekerja (beban cukup atau bias belum nol).
FRM_BIAS=0; FRM_ST=off; FRM_PKG=""; FRM_MAX10=0; FRM_TGT=0; FRM_C=0; FRM_F10=0; FRM_BAD=0; FRM_OKN=0; FRM_LOW=0; FRM_HZ=0; FRM_ANN=0; FRM_N=1; FRM_SAT=0; FRM_STILL=0; FRM_UP=20; FRM_DN=-10; FRM_FGC=""
frm_reset() { FRM_SAT=0; FRM_BIAS=0; FRM_ST=off; FRM_MAX10=0; FRM_TGT=0; FRM_C=0; FRM_F10=0; FRM_BAD=0; FRM_OKN=0; FRM_LOW=0; FRM_HZ=0; FRM_ANN=0; FRM_STILL=0; }
frm_snap() { # $1 = fps teramati (bulat) -> FRM_TGT: nilai umum terkecil yang >= teramati-3, dibatasi refresh layar
  FRM_TGT=$1
  for frm_s in 24 30 45 60 72 90 120 144; do
    if [ "$frm_s" -ge $(($1-3)) ]; then FRM_TGT=$frm_s; break; fi
  done
  [ "$FRM_HZ" -gt 0 ] && [ "$FRM_TGT" -gt "$FRM_HZ" ] && FRM_TGT=$FRM_HZ
  return 0
}
frm_step() { # pembaruan dari satu sampel (FRM_F10 = fps x10, FS_GAP = selang frame terpanjang, mikrodetik)
  if [ "${FRAMEFPS:-0}" -gt 0 ] 2>/dev/null; then
    FRM_TGT=$FRAMEFPS
  else
    if [ "$FRM_F10" -gt "$FRM_MAX10" ]; then FRM_MAX10=$FRM_F10
    else FRM_MAX10=$((FRM_MAX10-2)); [ "$FRM_MAX10" -lt "$FRM_F10" ] && FRM_MAX10=$FRM_F10; fi
    # penurunan besar yang bertahan (menu, batas FPS berubah): pelajari ulang, jangan dikejar
    if [ "$FRM_F10" -lt $((FRM_MAX10*6/10)) ]; then
      FRM_LOW=$((FRM_LOW+1))
      if [ "$FRM_LOW" -ge 12 ]; then FRM_MAX10=$FRM_F10; FRM_LOW=0; FRM_BIAS=0; fi
    else FRM_LOW=0; fi
    if [ "$FRM_MAX10" -lt 150 ]; then FRM_ST=wait; FRM_BIAS=0; return 0; fi
    frm_snap $(((FRM_MAX10+5)/10))
  fi
  frm_t10=$((FRM_TGT*10))
  frm_tol=$(( ${FRAMETOL:-3}*FRM_TGT*10/60 )); [ "$frm_tol" -lt 10 ] && frm_tol=10          # toleransi (fps x10), ikut membesar untuk target tinggi
  frm_late=$((frm_t10-frm_tol)); frm_ok=$((frm_t10-frm_tol/2))
  frm_bud=$((1000000/FRM_TGT))
  if [ "$FRM_F10" -lt $((frm_t10*6/10)) ]; then
    FRM_OKN=0                                            # jauh di bawah target (menu, loading, batas FPS): bukan kekurangan CPU, tahan saja
  elif [ "$FRM_F10" -lt "$frm_late" ]; then
    frm_stp=$((4+(frm_t10-FRM_F10)/25)); [ "$frm_stp" -gt 14 ] && frm_stp=14
    FRM_BIAS=$((FRM_BIAS+frm_stp)); FRM_OKN=0
  elif [ "$FS_GAP" -gt $((frm_bud*3)) ]; then
    FRM_BIAS=$((FRM_BIAS+2)); FRM_OKN=0                  # frame tersendat walau rata-rata fps cukup
  elif [ "$FRM_F10" -ge "$frm_ok" ]; then
    FRM_OKN=$((FRM_OKN+1)); [ "$FRM_OKN" -ge 3 ] && FRM_BIAS=$((FRM_BIAS-1))
  else FRM_OKN=0; fi
  [ "$FRM_BIAS" -gt "$FRM_UP" ] && FRM_BIAS=$FRM_UP
  [ "$FRM_BIAS" -lt "$FRM_DN" ] && FRM_BIAS=$FRM_DN
  # sudah mentok di bias maksimum tetapi fps tidak membaik (terbatas GPU/aplikasi): jangan mengejar target yang tak tercapai
  if [ "$FRM_BIAS" -ge "$FRM_UP" ] && [ "$FRM_F10" -lt "$frm_late" ] && [ "${FRAMEFPS:-0}" -le 0 ] 2>/dev/null; then
    FRM_SAT=$((FRM_SAT+1))
    if [ "$FRM_SAT" -ge 20 ]; then FRM_MAX10=$FRM_F10; FRM_BIAS=$((FRM_UP/3)); FRM_SAT=0; fi
  else FRM_SAT=0; fi
  FRM_ST=on
  return 0
}
frm_sample() {
  if fs_sample "$FRM_PKG"; then
    FRM_BAD=0; FRM_HZ=0; [ "$FS_HZ10" -gt 0 ] && FRM_HZ=$(((FS_HZ10+5)/10))
    if [ "$FS_NEW" = 1 ]; then FRM_STILL=0; FRM_F10=$FS_F10; frm_step
    else                                                  # tidak ada frame baru (layar diam/jeda): bukan lambat; bias kembali ke nol pelan-pelan
      FRM_F10=0; FRM_OKN=0; FRM_STILL=$((FRM_STILL+1))
      if [ "$FRM_STILL" -ge 4 ]; then
        [ "$FRM_BIAS" -gt 0 ] && FRM_BIAS=$((FRM_BIAS-1)); [ "$FRM_BIAS" -lt 0 ] && FRM_BIAS=$((FRM_BIAS+1))
      fi
    fi
  else
    FRM_BAD=$((FRM_BAD+1))
    if [ "$FRM_BAD" -ge 4 ]; then
      if [ "$FRM_ST" != nosrc ] && [ "$FRM_ANN" != n ]; then
        FRM_ANN=n; logd "frame adaptif: data frame tidak terbaca untuk $FRM_PKG"
        [ "$TYPE" = game ] && { if [ "$LOC_ID" = 1 ]; then event "ℹ️ Frame Adaptif: data frame tidak terbaca, memakai kurva beban saja"; else event "ℹ️ Adaptive Frames: no frame data, using the load curve only"; fi; }
      fi
      FRM_ST=nosrc; FRM_BIAS=0
    fi
  fi
}
frm_modify() { # geser batas hasil kurva beban dengan bias; tidak pernah melewati batas aman
  [ "$FRM_ST" = on ] && [ "$FRM_BIAS" -ne 0 ] || return 0
  CE=$((CE+FRM_BIAS)); [ "$CE" -gt 100 ] && CE=100; [ "$CE" -lt 55 ] && CE=55
  FL=$((FL+FRM_BIAS/2)); [ "$FL" -lt 0 ] && FL=0; [ "$FL" -gt 95 ] && FL=95
  [ "$CE" -lt $((FL+5)) ] && CE=$((FL+5)); [ "$CE" -gt 100 ] && CE=100
  GCE=$((GCE+FRM_BIAS)); [ "$GCE" -gt 100 ] && GCE=100; [ "$GCE" -lt 50 ] && GCE=50
  [ "$GCE" -lt $((GFL+5)) ] && GCE=$((GFL+5)); [ "$GCE" -gt 100 ] && GCE=100
  return 0
}
frm_apply() { # dipanggil tiap siklus setelah compute_targets/apply_cool; murah bila nonaktif atau aplikasi sedang diam
  frm_pk=${GAME:-$FGPKG}
  if [ "${FRAMEADAPT:-0}" != 1 ] || [ "${SCR:-1}" != 1 ] || [ -n "$GUARD" ] || [ "${NEU:-0}" = 1 ]; then
    [ "$FRM_ST" != off ] && frm_reset
    return 0
  fi
  FRM_C=$((FRM_C+1))
  if [ -z "$frm_pk" ]; then # pendengar peluncuran mati/belum ada data: tanya sistem sesekali, dan hanya bila aplikasi sedang aktif (dumpsys activity itu berat)
    [ "${ES:-0}" -ge 12 ] && [ $((FRM_C % 5)) -eq 1 ] && { fs_fg; [ "$FS_FG" != - ] && FRM_FGC=$FS_FG; }
    frm_pk=$FRM_FGC
  else FRM_FGC=""; fi
  if [ -z "$frm_pk" ] || ignored "$frm_pk"; then [ "$FRM_ST" != off ] && frm_reset; return 0; fi
  if [ "$frm_pk" != "$FRM_PKG" ]; then frm_reset; FRM_PKG=$frm_pk; FRM_C=1; fi   # aplikasi baru dibuka: belajar dari awal untuk aplikasi itu
  if [ "$TYPE" = game ]; then FRM_UP=30; FRM_DN=-20; else FRM_UP=20; FRM_DN=-10; fi
  # aplikasi diam (beban rendah) dan tidak ada bias yang perlu dikembalikan: tidak perlu membaca frame sama sekali
  if [ "${ES:-0}" -lt 12 ] && [ "$FRM_BIAS" -eq 0 ]; then FRM_ST=idle; return 0; fi
  if [ "${ES:-0}" -lt 12 ]; then [ "$FRM_BIAS" -gt 0 ] && FRM_BIAS=$((FRM_BIAS-1)); [ "$FRM_BIAS" -lt 0 ] && FRM_BIAS=$((FRM_BIAS+1)); frm_modify; return 0; fi
  case "$INTV" in 0.3) FRM_N=3;; 0.5) FRM_N=2;; *) FRM_N=1;; esac
  [ "$FRM_ST" = on ] && [ "$FRM_OKN" -ge 6 ] && FRM_N=$((FRM_N*2))    # sudah stabil: sampel lebih jarang (hemat CPU)
  [ "$FRM_ST" = nosrc ] && FRM_N=60                                      # tanpa data: coba lagi kira-kira tiap menit
  if [ $((FRM_C % FRM_N)) -eq 0 ]; then
    frm_was=$FRM_ST; frm_sample
    if [ "$FRM_ST" = on ] && [ "$frm_was" != on ] && [ "$FRM_ANN" != y ]; then
      FRM_ANN=y; logd "frame adaptif: aktif untuk $FRM_PKG target $FRM_TGT fps"
      [ "$TYPE" = game ] && { if [ "$LOC_ID" = 1 ]; then event "🎞️ Frame Adaptif aktif: target $FRM_TGT fps"; else event "🎞️ Adaptive Frames on: target $FRM_TGT fps"; fi; }
    fi
  fi
  frm_modify
}
