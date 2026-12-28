#!/system/bin/sh
MODDIR=${0%/*}
. "$MODDIR/lib/common.sh"
. "$MODDIR/lib/advanced_options.sh"
. "$MODDIR/lib/process_utils.sh"; DATA=/data/adb/adaptune; dsig -TERM
. "$MODDIR/lib/charge_control.sh"; chg_restore; . "$MODDIR/lib/app_firewall.sh"; fw_clear   # pengisian yang sedang dijeda modul harus dilanjutkan sebelum data dihapus
if [ "$(getprop sys.boot_completed)" = 1 ]; then
  sh "$MODDIR/lib/command_line.sh" sound reset >/dev/null 2>&1   # kembalikan volume/suara sistem yang pernah diubah, sebelum data dihapus
  restore_all
  ANIM=0; apply_adv
  sh "$MODDIR/lib/realtime_monitor.sh" ovl stop >/dev/null 2>&1   # matikan tampilan mengambang bila aktif
  pm uninstall com.adaptune.overlay >/dev/null 2>&1
else
  # Manajer root menjalankan uninstall.sh awal saat boot, sebelum layanan settings/pm aktif: "settings put" gagal diam-diam dan
  # animasi/suara tidak kembali. Nilai asli disimpan di luar folder data, lalu dipulihkan sekali setelah boot selesai (service.d).
  restore_all
  mkdir -p /data/adb/adaptune-restore /data/adb/service.d
  for f_ in anim.orig sound.orig; do [ -f "$DATA/$f_" ] && cp "$DATA/$f_" "/data/adb/adaptune-restore/$f_"; done
  cat > /data/adb/service.d/adaptune-restore-once.sh <<'EOS'
#!/system/bin/sh
# AdapTune: pemulihan sekali jalan sesudah modul dihapus (dibuat oleh uninstall.sh). Menghapus dirinya sendiri setelah selesai.
R=/data/adb/adaptune-restore
i=0; until [ "$(getprop sys.boot_completed)" = 1 ]; do i=$((i+1)); [ "$i" -gt 150 ] && exit 0; sleep 2; done
i=0; until settings get global airplane_mode_on >/dev/null 2>&1; do i=$((i+1)); [ "$i" -gt 40 ] && exit 0; sleep 3; done
TBL='VOL_MEDIA|vol:3
VOL_RING|vol:2
VOL_NOTIF|vol:5
VOL_ALARM|vol:4
VOL_CALL|vol:0
VOL_SYSTEM|vol:1
SND_BAL|bal
SND_MONO|sys:master_mono
SND_TOUCH|sys:sound_effects_enabled
SND_DIAL|sys:dtmf_tone
SND_LOCK|sys:lockscreen_sounds_enabled
SND_CHARGE|glob:charging_sounds_enabled
SND_HAPTIC|sys:haptic_feedback_enabled
SND_VIBRING|sys:vibrate_when_ringing
VIB_NOTIF|sys:notification_vibration_intensity
VIB_HAPTIC|sys:haptic_feedback_intensity
VIB_RING|sys:ring_vibration_intensity
VIB_MEDIA|sys:media_vibration_intensity
SAFE_VOL|safe
BT_ABSVOL|prop:persist.bluetooth.disableabsvol'
tp() { printf '%s\n' "$TBL" | while IFS='|' read -r k t; do [ "$k" = "$1" ] && { echo "$t"; break; }; done; }
delv() { t=$(tp "$1"); case "$t" in sys:*) settings delete system "${t#sys:}" >/dev/null 2>&1;; glob:*) settings delete global "${t#glob:}" >/dev/null 2>&1;; esac; }
putv() {
  t=$(tp "$1"); v=$2
  case "$t" in
    vol:*) cmd media_session volume --stream "${t#vol:}" --set "$v" >/dev/null 2>&1 || media volume --stream "${t#vol:}" --set "$v" >/dev/null 2>&1;;
    bal) n=$v; ng=""; [ "$n" -lt 0 ] && { ng=-; n=$((0-n)); }
         if [ "$n" -ge 100 ]; then b=${ng}1.0; else b=$(printf '%s0.%02d' "$ng" "$n"); fi
         settings put system master_balance "$b" >/dev/null 2>&1;;
    sys:*) settings put system "${t#sys:}" "$v" >/dev/null 2>&1;;
    glob:*) settings put global "${t#glob:}" "$v" >/dev/null 2>&1;;
    prop:*) [ "$v" = 1 ] && setprop "${t#prop:}" true || setprop "${t#prop:}" false;;
    safe) if [ "$v" = 1 ]; then settings put global audio_safe_volume_state 1 >/dev/null 2>&1; setprop audio.safemedia.bypass true; else settings put global audio_safe_volume_state 3 >/dev/null 2>&1; setprop audio.safemedia.bypass false; fi;;
  esac
}
if [ -f "$R/anim.orig" ]; then
  while IFS== read -r k v; do
    case "$k" in window_animation_scale|transition_animation_scale|animator_duration_scale) ;; *) continue;; esac
    if [ "$v" = null ] || [ -z "$v" ]; then settings delete global "$k" >/dev/null 2>&1; else settings put global "$k" "$v" >/dev/null 2>&1; fi
  done < "$R/anim.orig"
fi
if [ -f "$R/sound.orig" ]; then
  while IFS='=' read -r k v; do
    [ -n "$(tp "$k")" ] || continue
    case "$v" in '?'|'') delv "$k";; *) case "$v" in *[!0-9.-]*) continue;; esac; putv "$k" "$v";; esac
  done < "$R/sound.orig"
fi
pm uninstall com.adaptune.overlay >/dev/null 2>&1
rm -rf "$R"; rm -f "$0"
EOS
  chmod 755 /data/adb/service.d/adaptune-restore-once.sh
fi
rm -rf /data/adb/adaptune
# Bind mount tidak dibongkar di sini: konfigurasi & IMG dibiarkan. Mount lepas saat reboot.
mkdir -p /data/adb/ubm
echo "$(date) AdapTune dihapus. Kembalikan data: su -c 'sh /data/adb/ubm/ubm.sh remove <paket>'" >> /data/adb/ubm/uninstall.log
