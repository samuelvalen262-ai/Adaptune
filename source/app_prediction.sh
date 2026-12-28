#!/system/bin/sh
# Prediksi per aplikasi (pemantauan lengkap hanya untuk aplikasi yang ditambahkan pengguna).
# Mengukur CPU, GPU, RAM, tekanan storage, latensi storage, dan FPS saat aplikasi berjalan di depan; mencatat min/maks/rata-rata
# untuk dua keadaan: "after" (modul aktif) dan "before" (Mode Netral). Metrik yang tidak terbaca tidak dicatat -> tampil "tidak tersedia".
# Ini perkiraan dari sesi yang terukur, bukan jaminan hasil. Pemantauan ringan untuk semua aplikasi tetap lewat app_commit.
PRD="$DATA/pred"; PRED_LIST=" "; PRED_PKG=""; PRED_MODE=""; PRC=0; PRS=0; BN=none; PRED_APP=""; RAMP=0
PRFN=""; PRFT=0; PRIO=""; PRIOT=0
pred_load_list() {
  PRED_LIST=" "; mkdir -p "$PRD" 2>/dev/null
  [ -f "$PRD/apps" ] || return 0
  while IFS='|' read -r pp pf; do [ -n "$pp" ] && PRED_LIST="$PRED_LIST$pp "; done < "$PRD/apps"
}
pm_reset() { for pm in cpu gpu ram io lat fps; do eval "PM_${pm}_n=0; PM_${pm}_min=''; PM_${pm}_max=''; PM_${pm}_sum=0"; done; }
pm_add() { # metrik nilai(bilangan bulat)
  case "$2" in ''|*[!0-9]*) return 0;; esac
  eval "pn_=\$PM_$1_n; pmn_=\$PM_$1_min; pmx_=\$PM_$1_max; ps_=\$PM_$1_sum"
  if [ -z "$pmn_" ] || [ "$2" -lt "$pmn_" ]; then pmn_=$2; fi
  if [ -z "$pmx_" ] || [ "$2" -gt "$pmx_" ]; then pmx_=$2; fi
  eval "PM_$1_n=$((pn_+1)); PM_$1_min=$pmn_; PM_$1_max=$pmx_; PM_$1_sum=$((ps_+$2))"
}
pm_flush() { # tulis akumulasi ke berkas paket.mode
  [ -n "$PRED_PKG" ] || return 0
  pf_="$PRD/$PRED_PKG.$PRED_MODE"; : > "$pf_.tmp"
  for pm in cpu gpu ram io lat fps; do
    eval "pn_=\$PM_${pm}_n; pmn_=\$PM_${pm}_min; pmx_=\$PM_${pm}_max; ps_=\$PM_${pm}_sum"
    [ "$pn_" -gt 0 ] && echo "$pm $pmn_ $pmx_ $((ps_/pn_)) $pn_ $ps_" >> "$pf_.tmp"
  done
  mv "$pf_.tmp" "$pf_"
}
pm_load() { # lanjutkan akumulasi dari berkas yang ada
  pm_reset; pf_="$PRD/$PRED_PKG.$PRED_MODE"; [ -f "$pf_" ] || return 0
  while read -r pm mn mx av n sm; do
    case "$pm" in cpu|gpu|ram|io|lat|fps) ;; *) continue;; esac
    case "$n$sm$mn$mx" in *[!0-9]*|'') continue;; esac
    eval "PM_${pm}_n=$n; PM_${pm}_min=$mn; PM_${pm}_max=$mx; PM_${pm}_sum=$sm"
  done < "$pf_"
}
pred_switch() { # $1 paket atau kosong, $2 mode
  if [ "$1" != "$PRED_PKG" ] || [ "$2" != "$PRED_MODE" ]; then
    [ -n "$PRED_PKG" ] && pm_flush
    PRED_PKG=$1; PRED_MODE=$2; PRS=0; PRFN=""; PRIO=""
    if [ -n "$PRED_PKG" ]; then pm_load; event "📈 Prediksi: memantau $PRED_PKG ($PRED_MODE)"; else BN=none; fi
  fi
  PRED_APP=$PRED_PKG
}
pred_tick() {
  # aplikasi di depan, layar menyala, dan ada di daftar -> pemantauan lengkap
  pw_=""; pmode_=after; [ "$NEU" = 1 ] && pmode_=before
  if [ "$SCR" = 1 ] && [ -n "$FGPKG" ]; then case "$PRED_LIST" in *" $FGPKG "*) pw_=$FGPKG;; esac; fi
  pred_switch "$pw_" "$pmode_"
  [ -n "$PRED_PKG" ] || return 0
  PRC=$((PRC+1)); [ $((PRC%4)) -eq 0 ] || return 0
  pm_add cpu "$LOAD"; [ -n "$GPUBV" ] && pm_add gpu "$GPUBV"; pm_add ram "$RAMP"; pm_add io "${IPR:-0}"
  # latensi storage (ms per operasi) dari /sys/block/<dev>/stat pada perangkat utama
  for pd_ in $BDEVS; do
    if read -r r1 _ _ r4 w1 _ _ w4 _ < "/sys/block/$pd_/stat" 2>/dev/null; then
      po_=$((r1+w1)); pt_=$((r4+w4))
      if [ -n "$PRIO" ]; then
        dop=$((po_-${PRIO%%:*})); dt=$((pt_-${PRIO#*:}))
        [ "$dop" -gt 0 ] && pm_add lat $((dt/dop))
      fi
      PRIO="$po_:$pt_"
    fi
    break
  done
  # FPS: selisih "Total frames rendered" (gfxinfo), tiap >=10 dtk; hanya berlaku untuk aplikasi yang memakai HWUI
  pn2_=$(date +%s)
  if [ $((pn2_-PRFT)) -ge 10 ]; then
    pfn_=$(dumpsys gfxinfo "$PRED_PKG" 2>/dev/null | sed -n 's/.*Total frames rendered: *\([0-9]*\).*/\1/p' | head -n 1)
    if [ -n "$pfn_" ] && [ -n "$PRFN" ] && [ "$PRFT" -gt 0 ] && [ "$pfn_" -ge "$PRFN" ]; then
      pdt_=$((pn2_-PRFT)); pdf_=$((pfn_-PRFN)); [ "$pdt_" -gt 0 ] && [ "$pdf_" -gt 0 ] && pm_add fps $((pdf_/pdt_))
    fi
    [ -n "$pfn_" ] && PRFN=$pfn_; PRFT=$pn2_
  fi
  # bottleneck saat ini
  BN=none
  if [ "${GPUBV:-0}" -ge 90 ] 2>/dev/null; then BN=gpu
  elif [ "$LOAD" -ge 85 ]; then BN=cpu
  elif [ "$RAMP" -ge 90 ] || [ "${MPS:-0}" -ge 50 ]; then BN=ram
  elif [ "${IPS:-0}" -ge 50 ]; then BN=storage; fi
  PRS=$((PRS+1)); [ $((PRS%40)) -eq 0 ] && pm_flush
  return 0
}
