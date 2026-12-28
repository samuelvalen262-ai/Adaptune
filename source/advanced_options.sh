#!/system/bin/sh
# Opsi lanjutan (opt-in): animasi, dexopt saat idle. Semua dipulihkan saat dimatikan/uninstall.
apply_adv() {
  ANIMK="window_animation_scale transition_animation_scale animator_duration_scale"
  if [ "$ANIM" = 1 ] && [ ! -f "$DATA/anim.orig" ]; then
    for k in $ANIMK; do echo "$k=$(settings get global $k 2>/dev/null)"; done > "$DATA/anim.orig"
    for k in $ANIMK; do settings put global "$k" 0.6 2>/dev/null; done
    event "🎞️ Animasi dipercepat (0.6x)"
  elif [ "$ANIM" != 1 ] && [ -f "$DATA/anim.orig" ]; then
    while IFS== read -r k v; do
      if [ "$v" = null ] || [ -z "$v" ]; then settings delete global "$k" 2>/dev/null; else settings put global "$k" "$v" 2>/dev/null; fi
    done < "$DATA/anim.orig"
    rm -f "$DATA/anim.orig"; event "🎞️ Animasi dikembalikan"
  fi
}
maybe_clean() { # opsional (CLEANAUTO=1): sekali seminggu, hanya saat dicas, layar mati, dan lama tidak dipakai; hanya log crash lama
  [ "${CLEANAUTO:-0}" = 1 ] && [ "$SCR" = 0 ] && [ "$CHG" = "Charging" ] && [ "$IDLEC" -gt 100 ] || return 0
  wk=$(date +%Y%V); [ "$(cat "$DATA/cleanweek" 2>/dev/null)" = "$wk" ] && return 0
  echo "$wk" > "$DATA/cleanweek"; sh "$MODDIR/lib/command_line.sh" clean logs >/dev/null 2>&1 &
  event "🧹 Pembersihan log lama dimulai"
}
maybe_dexopt() {
  [ "$DEXOPT" = 1 ] && [ "$SCR" = 0 ] && [ "$CHG" = "Charging" ] && [ "$IDLEC" -gt 100 ] || return 0
  day=$(date +%Y%j); [ "$(cat "$DATA/dexday" 2>/dev/null)" = "$day" ] && return 0
  echo "$day" > "$DATA/dexday"; cmd package bg-dexopt-job >/dev/null 2>&1 &
  event "🧱 Dexopt saat idle dimulai"
}
