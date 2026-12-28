#!/system/bin/sh
# Mode Harmoni: mengalah otomatis pada node yang juga diatur modul lain (per node, bukan per modul).
# Bukti berlapis: (1) daftar modul tuner dikenal = petunjuk awal; (2) isi skrip modul lain ditulis ke node yang sama;
# (3) bukti runtime: nilai yang kita tulis berubah lagi oleh pihak lain berulang kali.
# Perlindungan suhu/baterai tidak pernah dimatikan oleh Mode Harmoni.
HY="$RT/hy"
MODS=${HY_MODS:-/data/adb/modules}
HARMONY=${HARMONY:-1}
HY_KEYS=""; HY_Y=" "; HY_WHO=""; HY_SIG=""; HY_N=0; HY_C=0; HY_V=0; HY_ANY=0; HY_KNOWN=0; HY_MODL=""; HY_ALL=""
HY_CPUF=0; HY_GPU=0; HY_BUS=0; HY_IOS=0; HY_RA=0; HY_CPUD=0; HY_GPD=0
HY_SKIP=" adaptune ubm ml_sdcard "
HY_WOP='>|write|sysctl|lock|setprop|resetprop|tee '
HY_ROP='^[[:space:]]*(cat|read|grep|getprop|ui_print|log)[[:space:]]'

# catat nilai efektif setelah kita menulis (dibaca ulang agar pembulatan kernel tidak dianggap tabrakan)
hy_rec() {
  [ "$HARMONY" = 1 ] || return 0
  read -r hyx 2>/dev/null < "$1" || return 0
  case "$hyx" in *\[*) return 0;; esac
  echo "$1|$hyx" >> "$HY/exp"
  return 0
}

hy_guarding() { [ "${THR:-0}" -gt 0 ] 2>/dev/null || [ -n "$GUARD" ] || [ "$COOLON" = 1 ]; }

hy_name() {
  case "$1" in
    */scaling_min_freq|*/scaling_max_freq) HN=cpuf;;
    */queue/read_ahead_kb) HN=ra;;
    */queue/scheduler|*/queue/iostats|*/queue/add_random) HN=ios;;
    */devfreq/*/min_freq|*/devfreq/*/max_freq) case "$1" in *kgsl*|*mali*|*gpu*|*g3d*) HN=gpu;; *) HN=bus;; esac;;
    *) HN=${1##*/};;
  esac
}

hy_re() {
  case "$1" in
    cpuf) HR='scaling_m(ax|in)_freq';;
    gpu)  HR='kgsl|[./]mali|g3d|gpufreq|pwrlevel';;
    bus)  HR='cpubw|llcc|bwmon|bw_hwmon|ddr_bw|dram_freq';;
    ios)  HR='queue/scheduler|iostats|add_random';;
    ra)   HR='read_ahead_kb';;
    *)    HR=$1;;
  esac
}

# baca modul lain yang aktif; hanya skrip .sh yang terbaca (biner/konfigurasi tidak dipindai)
hy_collect() {
  rm -f "$HY"/m_* 2>/dev/null
  HY_ANY=0; HY_MODL=""
  for hyd in "$MODS"/*; do
    [ -d "$hyd" ] || continue
    if [ -f "$hyd/disable" ] || [ -f "$hyd/remove" ]; then continue; fi
    hyi=${hyd##*/}
    case "$HY_SKIP" in *" $hyi "*) continue;; esac
    : > "$HY/t"
    for hyf in "$hyd"/*.sh "$hyd"/*/*.sh "$hyd"/*/*/*.sh; do
      [ -f "$hyf" ] || continue
      case "${hyf##*/}" in customize.sh|uninstall.sh|action.sh|install.sh) continue;; esac
      [ "$(wc -c < "$hyf")" -gt 200000 ] && continue
      cat "$hyf" >> "$HY/t" 2>/dev/null; echo >> "$HY/t"
    done
    [ -s "$HY/t" ] || continue
    grep -v '^[[:space:]]*#' "$HY/t" > "$HY/m_$hyi.c"
    grep -E "$HY_WOP" "$HY/m_$hyi.c" > "$HY/m_$hyi.w"
    if [ ! -s "$HY/m_$hyi.w" ]; then rm -f "$HY/m_$hyi".*; continue; fi
    grep -vE "$HY_ROP" "$HY/m_$hyi.c" > "$HY/m_$hyi.r"
    HY_ANY=1; HY_MODL="$HY_MODL $hyi"
  done
  rm -f "$HY/t"
  HY_KNOWN=0; [ -n "$(detect_conflicts)" ] && HY_KNOWN=1
}

# skor statis: 2 = ada baris penulisan ke node itu, 1 = node disebut di skrip yang menulis (mis. dalam loop), 0 = tidak ada
hy_score() {
  hy_re "$1"; HS=0; HW=""
  for hyi in $HY_MODL; do
    if grep -qE "$HR" "$HY/m_$hyi.w" 2>/dev/null; then HS=2; HW=$hyi; return 0; fi
    if [ "$HS" -lt 1 ] && grep -qE "$HR" "$HY/m_$hyi.r" 2>/dev/null; then HS=1; HW=$hyi; fi
  done
  return 0
}

# nama node/grup yang kita atur saat ini
hy_names() {
  HY_ALL=""
  [ -n "$POLS" ] && HY_ALL="$HY_ALL cpuf"
  [ -n "$GPUN" ] && HY_ALL="$HY_ALL gpu"
  [ -n "$BUSN" ] && HY_ALL="$HY_ALL bus"
  [ -n "$BDEVS" ] && HY_ALL="$HY_ALL ios ra"
  for hyk in $HY_KEYS; do
    case "$hyk" in gmin_*|gmax_*) continue;; esac
    eval "hyp=\$HP_$hyk"; hyn=${hyp##*/}
    case " $HY_ALL " in *" $hyn "*) ;; *) HY_ALL="$HY_ALL $hyn";; esac
  done
}

hy_orig() { hyl=$(grep -F "$1|" "$BKP" 2>/dev/null | head -n 1); echo "${hyl#*|}"; }
hy_put() { hyv=$(hy_orig "$1"); [ -n "$hyv" ] && [ -w "$1" ] && echo "$hyv" > "$1" 2>/dev/null; return 0; }

hy_restore_group() { # kembalikan nilai asli satu grup
  case "$1" in
    cpuf) for hye in $POLS; do hyq=${hye%%:*}; hy_put "$hyq/scaling_min_freq"; hy_put "$hyq/scaling_max_freq"; done;;
    gpu)  for hye in $GPUN; do hyq=${hye%%|*}; hy_put "$hyq/min_freq"; hy_put "$hyq/max_freq"; done;;
    bus)  for hye in $BUSN; do hyq=${hye%%|*}; hy_put "$hyq/min_freq"; hy_put "$hyq/max_freq"; done;;
    ios)  for hye in $BDEVS; do for hyf in scheduler iostats add_random; do hy_put "/sys/block/$hye/queue/$hyf"; done; done;;
    ra)   for hye in $BDEVS; do hy_put "/sys/block/$hye/queue/read_ahead_kb"; done;;
  esac
}

hy_yield() {
  case "$1" in
    cpuf|gpu|bus|ios|ra) hy_restore_group "$1";;
    *) for hyk in $HY_KEYS; do
         case "$hyk" in gmin_*|gmax_*) continue;; esac
         eval "hyp=\$HP_$hyk"; [ "${hyp##*/}" = "$1" ] || continue
         eval "hyo=\$O_$hyk"
         [ -n "$hyo" ] && [ -w "$hyp" ] && echo "$hyo" > "$hyp" 2>/dev/null
         eval "P_$hyk="
       done;;
  esac
}

hy_resume() {
  case "$1" in
    cpuf) LASTL="";; gpu|bus) LASTG="";; ios) IOPEND=1; IOW=0; LASTT="";; ra) LASTR="";;
    *) for hyk in $HY_KEYS; do
         case "$hyk" in gmin_*|gmax_*) continue;; esac
         eval "hyp=\$HP_$hyk"; [ "${hyp##*/}" = "$1" ] || continue
         eval "P_$hyk=\$hyp"
       done
       LASTQ=""; LASTD="";;
  esac
}

hy_flags() {
  HY_CPUF=0; HY_GPU=0; HY_BUS=0; HY_IOS=0; HY_RA=0
  case "$HY_Y" in *" cpuf "*) HY_CPUF=1;; esac
  case "$HY_Y" in *" gpu "*) HY_GPU=1;; esac
  case "$HY_Y" in *" bus "*) HY_BUS=1;; esac
  case "$HY_Y" in *" ios "*) HY_IOS=1;; esac
  case "$HY_Y" in *" ra "*) HY_RA=1;; esac
}

# hitung daftar yang dialihkan dari skor statis + gesekan runtime
hy_eval() {
  hy_names; HY_NEW=" "; HY_WHO=""; HY_N=0
  hyth=6; [ "$HY_KNOWN" = 1 ] && hyth=3
  for hyn in $HY_ALL; do
    hys=0; hyw=""
    [ -r "$HY/sc_$hyn" ] && read -r hys hyw < "$HY/sc_$hyn"
    hyk=0; [ -r "$HY/k_$hyn" ] && read -r hyk < "$HY/k_$hyn"
    hyy=0
    [ "$hys" = 2 ] && hyy=1
    [ "$hys" = 1 ] && [ "$hyk" -ge 2 ] && hyy=1
    if [ "$hys" = 0 ] && [ "$hyk" -ge "$hyth" ] && { [ "$HY_ANY" = 1 ] || [ "$HY_KNOWN" = 1 ]; }; then hyy=1; hyw=runtime; fi
    if [ "$hyy" = 1 ]; then
      HY_NEW="$HY_NEW$hyn "; [ -n "$hyw" ] || hyw=runtime
      hyl=k; [ "$hyk" -ge 1 ] && hyl=t
      HY_WHO="$HY_WHO $hyn@$hyw@$hyl"; HY_N=$((HY_N+1))
    fi
  done
}

hy_apply() {
  hy_names
  for hyn in $HY_ALL; do
    case "$HY_NEW" in *" $hyn "*) hyne=1;; *) hyne=0;; esac
    case "$HY_Y" in *" $hyn "*) hyo=1;; *) hyo=0;; esac
    [ "$hyne" = "$hyo" ] && continue
    if [ "$hyne" = 1 ]; then
      hy_yield "$hyn"; hyw=${HY_WHO#* $hyn@}; hyw=${hyw%% *}; hyw=${hyw%@*}
      if [ "$LOC_ID" = 1 ]; then event "🤝 Harmoni: $hyn dialihkan ke modul $hyw"; else event "🤝 Harmony: $hyn left to module $hyw"; fi
      log "harmoni: yield $hyn (sumber: $hyw)"; MSG="[$(date +%H:%M)] 🤝 $hyn ← $hyw"
    else
      hy_resume "$hyn"
      if [ "$LOC_ID" = 1 ]; then event "🤝 Harmoni: $hyn aktif kembali"; else event "🤝 Harmony: $hyn resumed"; fi
      log "harmoni: resume $hyn"
    fi
  done
  HY_Y=$HY_NEW; hy_flags
}

hy_scan_all() {
  hy_collect; hy_names
  for hyn in $HY_ALL; do hy_score "$hyn"; echo "$HS $HW" > "$HY/sc_$hyn"; done
  hy_eval; hy_apply
  HY_SIG=$(ls -d "$MODS"/* "$MODS"/*/disable "$MODS"/*/remove 2>/dev/null)
}

hy_init() {
  mkdir -p "$HY" 2>/dev/null
  rm -f "$HY"/k_* "$HY"/sc_* "$HY"/exp "$HY"/exp.p 2>/dev/null
  if [ "$HARMONY" = 1 ]; then hy_scan_all; log "harmoni: aktif, dialihkan=$HY_N modul_terbaca=${HY_MODL:-tidak ada}"; else HY_NEW=" "; HY_WHO=""; HY_N=0; fi
}

hy_reload() {
  if [ "$HARMONY" = 1 ]; then rm -f "$HY"/k_*; hy_scan_all
  else HY_NEW=" "; HY_WHO=""; HY_N=0; hy_apply; fi
}

hy_strike() { hyk=0; [ -r "$HY/k_$1" ] && read -r hyk < "$HY/k_$1"; echo $((hyk+1)) > "$HY/k_$1"; }
hy_decay() { hyk=0; [ -r "$HY/k_$1" ] && read -r hyk < "$HY/k_$1"; [ "$hyk" -gt 0 ] && echo $((hyk-1)) > "$HY/k_$1"; return 0; }

# bukti runtime: nilai yang bertahan sejak pemeriksaan lalu lalu berubah = ditimpa pihak lain
hy_verify() {
  [ -s "$HY/exp" ] || return 0
  cut -d'|' -f1 "$HY/exp" | sort -u > "$HY/exp.u"
  : > "$HY/exp.n"
  while read -r hyp; do
    [ -n "$hyp" ] || continue
    hyl=$(grep -e "^$hyp|" "$HY/exp" | tail -n 1)
    hyv=${hyl#*|}; hyfl=""
    case "$hyv" in *"|"*) hyfl=${hyv#*|}; hyv=${hyv%%|*};; esac
    read -r hyc 2>/dev/null < "$hyp" || continue
    hy_name "$hyp"
    case "$HY_Y" in *" $HN "*) continue;; esac
    if [ "$hyc" = "$hyv" ]; then
      echo "$hyl" >> "$HY/exp.n"
    elif grep -qxF "$hyl" "$HY/exp.p" 2>/dev/null; then
      hy_strike "$HN"; echo "$hyp|$hyc|x" >> "$HY/exp.n"
    else
      echo "$hyl" >> "$HY/exp.n"
    fi
  done < "$HY/exp.u"
  mv "$HY/exp.n" "$HY/exp"; cp "$HY/exp" "$HY/exp.p"
  HY_V=$((HY_V+1))
  # gesekan lama meluruh: pelanggaran tunggal tidak dihitung selamanya
  if [ $((HY_V % 10)) -eq 0 ]; then
    for hyn in $HY_ALL; do case "$HY_Y" in *" $hyn "*) ;; *) hy_decay "$hyn";; esac; done
  fi
  # nama yang dialihkan hanya karena bukti runtime diuji ulang berkala
  if [ $((HY_V % 15)) -eq 0 ]; then
    for hyn in $HY_ALL; do
      hys=0; [ -r "$HY/sc_$hyn" ] && read -r hys _ < "$HY/sc_$hyn"
      [ "$hys" = 0 ] && case "$HY_Y" in *" $hyn "*) echo 0 > "$HY/k_$hyn";; esac
    done
  fi
  hy_eval; [ "$HY_NEW" != "$HY_Y" ] && hy_apply
  return 0
}

hy_tick() {
  [ "$HARMONY" = 1 ] || return 0
  HY_C=$((HY_C+1))
  [ $((HY_C % 40)) -eq 0 ] && hy_verify
  if [ $((HY_C % 120)) -eq 60 ]; then
    hynow=$(ls -d "$MODS"/* "$MODS"/*/disable "$MODS"/*/remove 2>/dev/null)
    [ "$hynow" != "$HY_SIG" ] && { log "harmoni: daftar modul berubah, pindai ulang"; rm -f "$HY"/k_*; hy_scan_all; }
  fi
  return 0
}
