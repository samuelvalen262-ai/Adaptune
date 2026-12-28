#!/system/bin/sh
MODDIR=${0%/*}
DATA=/data/adb/adaptune
mkdir -p "$DATA"
[ -f "$MODDIR/lib/module_description.sh" ] && { . "$MODDIR/lib/module_description.sh"; set_desc boot; }
# Pengaman bootloop 3 level. Hanya berjalan bila modul dimuat manajer saat boot (post-fs-data berjalan).
# Boot dianggap gagal bila penanda "booting" masih ada (boot sebelumnya tidak sampai boot_completed).
#  Level 1 (gagal >= 2): mode aman, tuning dilewati; panduan pemulihan ditulis.
#  Level 2 (gagal >= 4): modul dinonaktifkan. Bila bind mount aktif, modul TIDAK dinonaktifkan (agar data aplikasi tidak
#                        tiba-tiba berpindah), diganti "lockdown": tuning mati permanen sampai `adaptune unlock`.
#  Level 3: panduan pemulihan di /data/adb/adaptune/RECOVERY.txt dan /data/local/tmp/ADAPTUNE-RECOVERY.txt.
# Tidak ada pengaman yang menjamin keselamatan mutlak.
cat /proc/sys/kernel/random/boot_id > "$DATA/bootid" 2>/dev/null
write_guide() {
  cat > "$DATA/RECOVERY.txt" <<EOF
AdapTune: boot gagal berulang terdeteksi ($(date)).
Cara memulihkan:
1) Lewat adb/recovery: buat berkas kosong /data/adb/modules/adaptune/disable lalu reboot.
2) Atau hapus folder /data/adb/modules/adaptune lalu reboot.
3) Bila memakai Bind Mount: jangan hapus /data/adb/ubm. Kembalikan data dulu: su -c 'sh /data/adb/ubm/ubm.sh remove <paket>'.
4) Setelah stabil: su -c 'adaptune unlock' untuk membuka kunci (bila lockdown aktif).
EOF
  cp "$DATA/RECOVERY.txt" /data/local/tmp/ADAPTUNE-RECOVERY.txt 2>/dev/null
}
if [ -f "$DATA/booting" ]; then
  n=$(cat "$DATA/bootfail" 2>/dev/null); n=$((${n:-0}+1)); echo "$n" > "$DATA/bootfail"
  echo "$(date) boot sebelumnya belum selesai (gagal ke-$n)" >> "$DATA/log.txt"
  if [ "$n" -ge 2 ]; then
    touch "$DATA/safe"; write_guide
    echo "$(date) level 1: mode aman, tuning dilewati boot ini" >> "$DATA/log.txt"
  fi
  if [ "$n" -ge 4 ]; then
    if [ -n "$(ls "/data/adb/ubm/apps" 2>/dev/null)" ]; then
      touch "$DATA/lockdown"
      echo "$(date) level 2: lockdown (bind mount aktif, modul tidak dinonaktifkan)" >> "$DATA/log.txt"
    else
      touch "$MODDIR/disable"
      echo "$(date) level 2: modul dinonaktifkan" >> "$DATA/log.txt"
    fi
  fi
fi
touch "$DATA/booting"
{ [ -f "$DATA/safe" ] || [ -f "$DATA/lockdown" ]; } && exit 0
# Opsi rendering (opt-in, efektif setelah reboot; properti tak dikenal diabaikan sistem)
RENDER=0
[ -f "$DATA/cfg/config" ] && { _rv=$(sed -n 's/^RENDER=//p' "$DATA/cfg/config" | head -n 1); [ "$_rv" = 1 ] && RENDER=1; }   # hanya RENDER yang dibutuhkan di sini; config tidak dijalankan sebagai skrip
if [ "$RENDER" = 1 ]; then
  for kv in debug.sf.latch_unsignaled=1 debug.hwui.skia_atrace_enabled=false debug.hwui.use_hint_manager=true; do
    p=${kv%%=*}; v=${kv#*=}
    if command -v resetprop >/dev/null 2>&1; then resetprop -n "$p" "$v"; else setprop "$p" "$v"; fi
  done
fi
