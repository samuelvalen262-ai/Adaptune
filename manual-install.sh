#!/system/bin/sh
# Pemasangan manual untuk root SEMENTARA (tanpa manajer modul). Jalankan sebagai root dari folder hasil ekstrak ZIP:
#   su -c 'sh manual-install.sh'
# Hanya menyalin berkas ke /data/adb/modules/adaptune dan memulai daemon. Daemon TIDAK otomatis jalan setelah reboot:
# jalankan ulang `su -c "adaptune start"`. Perlindungan boot (anti-bootloop) tidak aktif pada mode ini.
SRC=${0%/*}; [ "$SRC" = "$0" ] && SRC=.
DST=/data/adb/modules/adaptune
[ "$(id -u)" = 0 ] || { echo "butuh root"; exit 1; }
SDKI=$(getprop ro.build.version.sdk); [ "$SDKI" -lt 28 ] 2>/dev/null && { echo "AdapTune mendukung Android 9-17 (API 28-37); perangkat ini API $SDKI"; exit 1; }
[ -f "$SRC/module.prop" ] || { echo "jalankan dari folder hasil ekstrak ZIP"; exit 1; }
mkdir -p "$DST" /data/adb/adaptune/cfg
# pembaruan di atas pemasangan lama: hentikan daemon lama (nilai asli dipulihkan) memakai nama skrip lama atau baru, lalu ganti seluruh lib/ agar tidak ada berkas ganda
for c_ in command_line cli; do
  if [ -f "$DST/lib/$c_.sh" ]; then
    if command -v timeout >/dev/null 2>&1; then timeout 20 sh "$DST/lib/$c_.sh" stop >/dev/null 2>&1; else sh "$DST/lib/$c_.sh" stop >/dev/null 2>&1; fi
    break
  fi
done
# susunan folder lama (sebelum v7.13.0): bersihkan juga; data pengguna di /data/adb/adaptune tidak disentuh
rm -rf "$DST/lib" "$DST/webroot/bind.html" "$DST/ubm" "$DST/resolver" "$DST/soundfx" "$DST/overlay" "$DST/native" "$DST/sense" "$DST/rules.default.lua" "$DST/CHANGELOG.md" "$DST/THIRD_PARTY_NOTICES.txt" 2>/dev/null
cp -r "$SRC"/. "$DST"/
rm -rf "$DST/source" 2>/dev/null   # kode sumber hanya ada di ZIP
rm -f "$DST/manual-install.sh"
. "$DST/lib/architecture.sh"; DA=$(dev_arch); echo "arsitektur perangkat: $DA"
case "$DA" in
  arm64) rm -rf "$DST/bin32";;
  arm32) rm -rf "$DST/bin"; [ -d "$DST/bin32" ] && mv "$DST/bin32" "$DST/bin" || echo "! binary arm32 tidak ada: mode shell";;
  *) rm -rf "$DST/bin" "$DST/bin32"; echo "! arsitektur $DA belum punya binary: mode shell";;
esac
for b in "$DST"/bin/*; do
  [ -f "$b" ] || continue; case "$b" in *.so) continue;; esac
  ba=$(elf_arch "$b"); arch_ok "$DA" "$ba" || { echo "! $(basename "$b"): arsitektur $ba tidak cocok, dihapus"; rm -f "$b"; }
done
[ -f "$DST/assets/resolver.jar" ] && cp "$DST/assets/resolver.jar" /data/adb/adaptune/resolver.jar
mkdir -p /data/adb/adaptune; [ -f /data/adb/adaptune/rules.lua ] || cp "$DST/assets/rules.default.lua" /data/adb/adaptune/rules.lua 2>/dev/null
for p_ in "$DST/bin" "$DST/lib" "$DST/service.sh" "$DST/post-fs-data.sh" "$DST/uninstall.sh" "$DST/system/bin/adaptune"; do
  [ -e "$p_" ] && { chmod -R 755 "$p_" 2>/dev/null || echo "! chmod gagal: $p_ (binary bisa tidak berjalan; modul memakai mode shell)"; }
done
[ -f "$DST/lib/native_binaries.sh" ] && { . "$DST/lib/native_binaries.sh"; manifest_add_bins "$DST"; }   # hash binary ikut diperiksa integritasnya
[ -f /data/adb/adaptune/cfg/config ] || printf "SEL=auto\nNOTIFY=1\nLAUNCH=1\nANIM=0\nDEXOPT=0\nRENDER=0\nHARMONY=1\nNEUTRAL=0\nCOOL=0\nCOOLLV=2\nGUARDON=1\nHOTC=42\nLOWB=15\nIDLEM=1\nLOGLEVEL=0\nLOGMASK=0\nLOGBASE=0\nLOGEXP=0\nCHGMODE=0\nNETMODE=1\nNETWIFI=1\nFOCUS=1\nFOCUSDND=0\nQUIET=1\nQUIETFULL=0\nREFCAP=0\nSCANOFF=0\n" > /data/adb/adaptune/cfg/config
echo "terpasang di $DST"
echo "perintah: sh $DST/lib/command_line.sh start | stop | status | set KUNCI NILAI | config"
sh "$DST/lib/command_line.sh" start
