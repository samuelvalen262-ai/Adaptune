#!/system/bin/sh
PT=0; PB=0; LOAD=0; PRED=0; LV10=0; TR10=0; ES=0; ESL=0; LVL=0
EF10=0; ES10=0; PH1=0; PH2=0; PH3=0; LH1=0; LH2=0; LH3=0; PERR=0; PBASE=0

read_load() {
  read -r _ u n s i io irq sirq st _ < /proc/stat
  T=$((u+n+s+i+io+irq+sirq+st)); B=$((T-i-io))
  dT=$((T-PT)); dB=$((B-PB)); PT=$T; PB=$B
  [ "$dT" -gt 0 ] && LOAD=$((dB*100/dT))
  return 0
}
# Prediksi = ensemble adaptif: Holt linear (horizon 3), EWMA cepat, dan tebakan naif "beban tidak berubah".
# Bobot tiap prediktor = 1/(galat+20)^2, galat = EWMA |prediksi 3 siklus lalu - beban sekarang| (x10). Pada simulasi, ensemble
# mengikuti prediktor terbaik tiap jenis beban (burst, acak, halus) dan tidak pernah jauh lebih buruk dari yang terbaik.
# PERR/PBASE = galat ensemble / galat naif (x10) untuk dipantau di Beranda.
EH1=0; EH2=0; EH3=0; EE1=0; EE2=0; EE3=0; EN1=0; EN2=0; EN3=0; ERH=100; ERE=100; ERN=100; WH=0; WE=0; WN=0
predict() {
  L10=$((LOAD*10))
  ah=$((LOAD-EH3)); [ "$ah" -lt 0 ] && ah=$((0-ah)); ae=$((LOAD-EE3)); [ "$ae" -lt 0 ] && ae=$((0-ae)); an=$((LOAD-EN3)); [ "$an" -lt 0 ] && an=$((0-an))
  ERH=$(( (10*ah*10 + 90*ERH) / 100 )); ERE=$(( (10*ae*10 + 90*ERE) / 100 )); ERN=$(( (10*an*10 + 90*ERN) / 100 ))
  N10=$(( (40*L10 + 60*(LV10+TR10)) / 100 ))
  TR10=$(( (30*(N10-LV10) + 70*TR10) / 100 ))
  LV10=$N10
  PH=$(( (LV10 + 3*TR10) / 10 )); [ "$PH" -lt 0 ] && PH=0; [ "$PH" -gt 100 ] && PH=100
  EF10=$(( (50*L10 + 50*EF10) / 100 )); PE=$(( EF10 / 10 ))
  WH=$(( 1000000000 / ((ERH+20)*(ERH+20)) )); WE=$(( 1000000000 / ((ERE+20)*(ERE+20)) )); WN=$(( 1000000000 / ((ERN+20)*(ERN+20)) ))
  PRED=$(( (WH*PH + WE*PE + WN*LOAD) / (WH+WE+WN) ))
  [ "$PRED" -lt 0 ] && PRED=0
  [ "$PRED" -gt 100 ] && PRED=100
  ed=$((LOAD-PH3)); [ "$ed" -lt 0 ] && ed=$((0-ed))
  eb=$((LOAD-LH3)); [ "$eb" -lt 0 ] && eb=$((0-eb))
  PERR=$(( (20*ed*10 + 80*PERR) / 100 )); PBASE=$(( (20*eb*10 + 80*PBASE) / 100 ))
  EH3=$EH2; EH2=$EH1; EH1=$PH; EE3=$EE2; EE2=$EE1; EE1=$PE; EN3=$EN2; EN2=$EN1; EN1=$LOAD
  PH3=$PH2; PH2=$PH1; PH1=$PRED; LH3=$LH2; LH2=$LH1; LH1=$LOAD
  return 0
}
# Beban efektif: naik cepat tapi bertahap (maks 45 poin per siklus), turun lewat peluruhan 30% per siklus
smooth() {
  E=$LOAD; [ "$PRED" -gt "$E" ] && E=$PRED
  [ "$SCR" = 0 ] && E=0
  ease ES "$E" 45 30
  ESL=$(( (ESL*15 + ES)/16 ))
  if [ "$ES" -ge 80 ]; then LVL=3; elif [ "$ES" -ge 55 ]; then LVL=2; elif [ "$ES" -ge 20 ]; then LVL=1; else LVL=0; fi
  return 0
}
