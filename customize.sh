#!/system/bin/sh
SKIPUNZIP=0
case "$MODPATH" in ""|/) ui_print "! MODPATH tidak valid, instalasi dibatalkan"; exit 1;; esac
ui_print "- AdapTune: instalasi"
ui_print "- Android SDK : $(getprop ro.build.version.sdk)"
ui_print "- Platform    : $(getprop ro.board.platform)"
if [ -n "$KSU" ]; then ui_print "- Root        : KernelSU"; elif [ -n "$APATCH" ]; then ui_print "- Root        : APatch"; elif [ -n "$MAGISK_VER" ]; then ui_print "- Root        : Magisk $MAGISK_VER"; else ui_print "- Root        : tidak dikenali"; fi
. "$MODPATH/lib/architecture.sh"
DA=$(dev_arch); ui_print "- Arsitektur  : $DA ($(getprop ro.product.cpu.abilist))"
# Dua set binary di ZIP: bin/ (arm64) dan bin32/ (arm32). Hanya yang cocok dengan perangkat yang dipasang.
case "$DA" in
  arm64) [ -d "$MODPATH/bin32" ] && rm -rf "$MODPATH/bin32";;
  arm32)
    if [ -d "$MODPATH/bin32" ]; then rm -rf "$MODPATH/bin"; mv "$MODPATH/bin32" "$MODPATH/bin"; ui_print "- Memakai binary arm32"
    else rm -rf "$MODPATH/bin"; ui_print "! Binary arm32 tidak ada di ZIP ini: mode shell tetap jalan"; fi;;
  *) ui_print "! Arsitektur $DA belum punya binary: mode shell tetap jalan"; rm -rf "$MODPATH/bin" "$MODPATH/bin32";;
esac
if [ -d "$MODPATH/bin" ]; then
  for b in "$MODPATH"/bin/*; do
    case "$b" in *.so) continue;; esac
    ba=$(elf_arch "$b"); arch_ok "$DA" "$ba" || { ui_print "! $(basename "$b"): arsitektur $ba tidak cocok, dihapus"; rm -f "$b"; }
  done
fi
SDKI=$(getprop ro.build.version.sdk)
if [ "$SDKI" -lt 28 ] 2>/dev/null; then
  abort "! AdapTune mendukung Android 9-17 (API 28-37). Perangkat ini API $SDKI."
fi
[ "$SDKI" -gt 37 ] 2>/dev/null && ui_print "! Android API $SDKI lebih baru dari yang diuji (maks API 37): modul tetap dipasang, semua node divalidasi sebelum ditulis"
# Berkas opsional dari build-full.sh: bin/adaptune-db (SQLite) dan assets/resolver.jar (Binder)
if [ -d "$MODPATH/bin" ]; then
  ui_print "- Binary terpasang: $(ls "$MODPATH/bin" | tr '\n' ' ')"
else ui_print "- ZIP dasar: tanpa binary (statistik aplikasi disimpan sebagai teks)"; fi
mkdir -p /data/adb/adaptune
[ -f /data/adb/adaptune/rules.lua ] || cp "$MODPATH/assets/rules.default.lua" /data/adb/adaptune/rules.lua 2>/dev/null
if [ -f "$MODPATH/assets/resolver.jar" ]; then mkdir -p /data/adb/adaptune && cp "$MODPATH/assets/resolver.jar" /data/adb/adaptune/resolver.jar && chmod 644 /data/adb/adaptune/resolver.jar && ui_print "- resolver.jar terpasang (uji otomatis saat berjalan; gagal -> logcat)"; fi
[ -d "$MODPATH/webroot/emoji" ] && ui_print "- Emoji 3D terpasang"
mkdir -p /data/adb/adaptune/cfg
[ -f /data/adb/adaptune/cfg/config ] || printf "SEL=auto\nNOTIFY=1\nLAUNCH=1\nANIM=0\nDEXOPT=0\nRENDER=0\nHARMONY=1\nNEUTRAL=0\nCOOL=0\nCOOLLV=2\nGUARDON=1\nHOTC=42\nLOWB=15\nIDLEM=1\nLOGLEVEL=0\nLOGMASK=0\nLOGBASE=0\nLOGEXP=0\nCHGMODE=0\n" > /data/adb/adaptune/cfg/config
for kv in HARMONY=1 NEUTRAL=0 COOL=0 COOLLV=2 GUARDON=1 HOTC=42 LOWB=15 IDLEM=1 LOGLEVEL=0 LOGMASK=0 LOGBASE=0 LOGEXP=0 CHGMODE=0 NETMODE=1 NETWIFI=1 FOCUS=1 FOCUSDND=0 QUIET=1 QUIETFULL=0 REFCAP=0 SCANOFF=0 RESOLVER=0 JVMLITE=1 FRAMEADAPT=0 FRAMETOL=3 FRAMEFPS=0 CHGLIMIT=0 CHGHOT=0 CHGHOTC=41 CLEANAUTO=0; do grep -q "^${kv%%=*}=" /data/adb/adaptune/cfg/config 2>/dev/null || echo "$kv" >> /data/adb/adaptune/cfg/config; done
# Hemat ruang: kode sumber hanya ada di ZIP, tidak perlu ikut terpasang
rm -rf "$MODPATH/source" 2>/dev/null
set_perm_recursive "$MODPATH" 0 0 0755 0644
# Binary harus bisa dieksekusi: set_perm_recursive di atas menurunkan semua berkas ke 0644, jadi izin bin/ dipasang SETELAHNYA.
[ -d "$MODPATH/bin" ] && set_perm_recursive "$MODPATH/bin" 0 0 0755 0755
[ -d "$MODPATH/bin" ] && [ -f "$MODPATH/lib/native_binaries.sh" ] && { . "$MODPATH/lib/native_binaries.sh"; manifest_add_bins "$MODPATH"; }   # hash binary ikut diperiksa integritasnya
[ -d "$MODPATH/webroot" ] && set_perm_recursive "$MODPATH/webroot" 0 0 0755 0644
for f in post-fs-data.sh service.sh uninstall.sh lib/config_change_handler.sh lib/command_line.sh lib/bindmount/boot_mount.sh lib/bindmount/bindmount.sh; do [ -f "$MODPATH/$f" ] && set_perm "$MODPATH/$f" 0 0 0755; done
[ -f "$MODPATH/system/bin/adaptune" ] && set_perm "$MODPATH/system/bin/adaptune" 0 0 0755 u:object_r:system_file:s0
ui_print "- Selesai. Pengaturan lewat WebUI (Pengaturan). Profil dipilih otomatis oleh modul."

mkdir -p /data/adb/ubm && cp "$MODPATH/lib/bindmount/bindmount.sh" /data/adb/ubm/ubm.sh && chmod 755 /data/adb/ubm/ubm.sh && ui_print "- Salinan ubm.sh di /data/adb/ubm (untuk pemulihan manual)"
# Bind Mount: nonaktifkan modul terpisah agar tidak bentrok
for m in ubm ml_sdcard; do [ -d /data/adb/modules/$m ] && touch /data/adb/modules/$m/disable && ui_print "- Modul $m dinonaktifkan, REBOOT PENUH"; done
for f in /mnt/media_rw/*/ml.img; do
  [ -f "$f" ] && [ ! -e /data/adb/ubm/apps/com.mobile.legends ] && mkdir -p /data/adb/ubm/apps && echo "$f" > /data/adb/ubm/apps/com.mobile.legends
done
# Deskripsi modul dan notifikasi: terpasang tetapi belum aktif sampai reboot / soft reboot
if [ -f "$MODPATH/lib/module_description.sh" ]; then
  . "$MODPATH/lib/module_description.sh"; set_desc pend "$MODPATH"
  ui_print "- $(desc_state pend)"
  if [ "$DL" = id ]; then state_notify "AdapTune 📦" "Terpasang! Reboot atau soft reboot agar modul berjalan 🔄"; else state_notify "AdapTune 📦" "Installed! Reboot or soft reboot to activate the module 🔄"; fi
fi
