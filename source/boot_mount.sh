#!/system/bin/sh
M=${0%/*}; L=$M/boot.log; : > $L
i=0; until [ "$(getprop sys.boot_completed)" = 1 ] && [ -d /data/media/0/Android/data ] && ls -d /mnt/media_rw/* >/dev/null 2>&1; do
  i=$((i+1)); [ $i -gt 100 ] && { echo "GAGAL: penyimpanan belum siap" >> $L; exit 1; }; sleep 3
done
rmdir /data/adb/ubm/lock 2>/dev/null
command -v nsenter >/dev/null 2>&1 || { echo "GAGAL: perintah nsenter tidak tersedia di perangkat ini (Bind Mount dilewati)" >> $L; exit 1; }
nsenter -t 1 -m -- sh $M/bindmount.sh boot >> $L 2>&1 && echo BERHASIL >> $L || echo GAGAL >> $L
