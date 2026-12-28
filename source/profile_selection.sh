#!/system/bin/sh
# Semua nilai relatif terhadap nilai ASLI perangkat (persen) atau dihitung kontinu dari beban efektif ES (0..100).
pname() {
  case "$1" in
    performance) PN="🚀 Performance";; fast) PN="⚡ Fast";; battery) PN="🔋 Battery Saver";; balanced) PN="⚖️ Balanced";; *) PN="$1";;
  esac
}
DWELL=99; COOLON=0; IDLEON=0
choose_profile() {
  REASON=""
  NACT=$SEL
  if [ "$SEL" = auto ]; then
    REASON=auto
    if [ "$TYPE" = game ]; then NACT=performance; REASON=game
    elif [ "$TYPE" = camera ]; then NACT=fast; REASON=camera
    elif [ "$ESL" -ge 45 ] || { [ "$ACT" = fast ] && [ "$ESL" -ge 30 ]; }; then NACT=fast
    elif [ "$ESL" -lt 20 ] && [ -n "$CAP" ] && [ "$CAP" -le 30 ] && [ "${UNPLUG:-1}" = 1 ]; then NACT=battery
    else NACT=balanced; fi
  fi
  # histeresis: profil otomatis bertahan minimal 8 siklus kecuali game/kamera/perlindungan
  if [ "$REASON" = auto ] && [ "$NACT" != "$ACT" ] && [ "$ACT" != init ] && [ "$DWELL" -lt 8 ]; then NACT=$ACT; fi
  case "$GUARD" in hot) NACT=battery; REASON=hot;; low) NACT=battery; REASON=low;; esac
  [ -z "$REASON" ] && REASON=manual
  return 0
}
# Semua target dihitung dari beban (ES), tekanan memori/I-O, GPU, dan suhu. Profil hanya label tampilan.
compute_targets() {
  lin 0 75 "$ES"; FL=$LR
  lin 70 100 "$ES"; CE=$LR
  if [ "$BOOSTN" -gt 0 ]; then
    [ "$FL" -lt 75 ] && FL=75
    CE=100; BOOSTN=$((BOOSTN-1))
  fi
  [ -n "$GUARD" ] && [ "$CE" -gt 70 ] && CE=70
  [ "$GUARD" = hot ] && CE=50   # batas suhu terlewati: turun ekstrem
  THR=0
  if [ "$TMAX" -ge 68 ]; then THR=$(((TMAX-68)*5)); [ "$THR" -gt 40 ] && THR=40; fi
  # thermal headroom (bila ada trip point): turunkan lebih awal saat mendekati batas passive
  if [ "$HEADR" -lt 3 ]; then hx=$(((3-HEADR)*5)); [ "$hx" -gt 25 ] && hx=25; [ "$hx" -gt "$THR" ] && THR=$hx; fi
  if [ "$THR" -gt 0 ]; then
    CE=$((CE-THR)); [ "$CE" -lt 55 ] && CE=55
    [ "$FL" -gt $((CE-5)) ] && FL=$((CE-5))
  fi
  [ "$FL" -lt 0 ] && FL=0
  # suhu hangat (55..68 C): lantai frekuensi diturunkan bertahap sebelum throttle
  if [ "$TMAX" -gt 55 ]; then W=$((TMAX-55)); [ "$W" -gt 13 ] && W=13; FL=$((FL*(100-W*2)/100)); fi
  [ "$FL" -gt 95 ] && FL=95
  [ "$CE" -lt $((FL+5)) ] && CE=$((FL+5))
  [ "$CE" -gt 100 ] && CE=100
  # batas Hemat Baterai (GUARD) dijaga paling akhir: aturan CE>=FL+5 dan Pre-Boost tidak boleh menimpanya
  [ -n "$GUARD" ] && [ "$CE" -gt 70 ] && { CE=70; [ "$FL" -gt $((CE-5)) ] && FL=$((CE-5)); }
  [ "$GUARD" = hot ] && { CE=50; FL=0; }
  RS=$ES; [ "$IPS" -gt "$RS" ] && RS=$IPS
  lin 64 768 "$RS"; RA=$((LR/32*32)); [ "$RA" -lt 32 ] && RA=32
  lin 0 55 "$ES"; UCV=$((LR/5*5))
  lin 3000 0 "$ES"; UPV=$((LR/250*250))
  lin 2000 25000 "$ES"; DNV=$((LR/1000*1000))
  GE=$ES; [ -n "$GPUBV" ] && GE=$GPUBV
  lin 0 60 "$GE"; GFL=$((LR/5*5)); [ "$GFL" -gt 90 ] && GFL=90
  lin 70 100 "$GE"; GCE=$((LR-THR)); [ "$GCE" -lt 50 ] && GCE=50
  [ -n "$GUARD" ] && [ "$GCE" -gt 70 ] && GCE=70
  [ "$GUARD" = hot ] && GCE=50
  GCE=$(((GCE+4)/5*5)); [ "$GCE" -lt $((GFL+5)) ] && GCE=$((GFL+5)); [ "$GCE" -gt 100 ] && GCE=100
  lin 0 40 "$ES"; BFL=$((LR/5*5))
  [ "$GUARD" = hot ] && { GCE=50; GFL=0; BFL=0; }
}

# Mode Sejuk: menahan batas CPU/GPU saat suhu mulai hangat (histeresis 2 C). Level 1/2/3 = ringan/sedang/kuat.
apply_cool() {
  cl_p=$COOLON; COOLON=0
  [ "$COOL" = 1 ] || return 0
  case "$COOLLV" in 1) cl_t=40; cl_c=85;; 3) cl_t=36; cl_c=65;; *) cl_t=38; cl_c=75;; esac
  [ "$cl_p" = 1 ] && cl_t=$((cl_t-2))
  [ "$TMAX" -ge "$cl_t" ] || return 0
  COOLON=1
  [ "$CE" -gt "$cl_c" ] && CE=$cl_c
  [ "$GCE" -gt "$cl_c" ] && GCE=$cl_c
  [ "$FL" -gt $((CE-5)) ] && FL=$((CE-5)); [ "$FL" -lt 0 ] && FL=0
  [ "$GFL" -gt $((GCE-5)) ] && GFL=$((GCE-5)); [ "$GFL" -lt 0 ] && GFL=0
  return 0
}
# Mode Idle: layar mati dan beban benar-benar diam -> batas diturunkan dan pemeriksaan dijarangkan
apply_idle() {
  IDLEON=0
  [ "$IDLEM" = 1 ] && [ "$SCR" = 0 ] && [ "$IDLEC" -gt 12 ] || return 0
  IDLEON=1
  [ "$CE" -gt 70 ] && CE=70; FL=0; [ "$GCE" -gt 60 ] && GCE=60; GFL=0; BFL=0
  return 0
}
