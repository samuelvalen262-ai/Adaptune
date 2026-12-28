#!/system/bin/sh
# Perawatan dan diagnostik sekali-jalan, dipanggil lewat "adaptune clean|compile|thermal|kdiff" (atau tombol WebUI). Tidak ada proses
# yang hidup terus. Semua perintah aman diulang. Hanya clean dan compile mengubah sistem, dan hanya atas permintaan pengguna
# (clean log juga bisa otomatis seminggu sekali saat dicas dan layar mati bila CLEANAUTO=1).
mt_free() { # sisa ruang /data (KB) -> MT_FREE
  MT_FREE=0; mt_l=$(df -k /data 2>/dev/null | tail -n 1)
  set -- $mt_l; [ $# -ge 4 ] && case "$4" in ''|*[!0-9]*) ;; *) MT_FREE=$4;; esac
  return 0
}
mt_clean() { # $1 = logs (bawaan) | all ; hanya log crash lama (> 1 hari), "all" juga memangkas cache aplikasi. Data login tidak disentuh.
  mt_free; mt_b=$MT_FREE
  for mt_d in /data/tombstones /data/anr /data/system/dropbox; do
    [ -d "$mt_d" ] && find "$mt_d" -type f -mtime +0 -exec rm -f {} + 2>/dev/null
  done
  if [ "$1" = all ]; then
    if command -v timeout >/dev/null 2>&1; then timeout 240 cmd package trim-caches 999G >/dev/null 2>&1 || timeout 240 pm trim-caches 999G >/dev/null 2>&1
    else cmd package trim-caches 999G >/dev/null 2>&1 || pm trim-caches 999G >/dev/null 2>&1; fi
  fi
  mt_free; mt_a=$MT_FREE
  mt_g=$((mt_a-mt_b)); [ "$mt_g" -lt 0 ] && mt_g=0
  echo "OK mode=${1:-logs} dibebaskan_kb=$mt_g sisa_kb=$mt_a"
}
mt_compile() { # $1 = paket | all ; $2 = mode (speed-profile bawaan)
  mt_m=${2:-speed-profile}
  case "$mt_m" in speed-profile|speed|quicken|verify|everything) ;; *) echo "GAGAL: mode tidak dikenal ($mt_m)"; return 1;; esac
  if [ "$1" = all ]; then
    mkdir -p "$RT" 2>/dev/null
    [ -f "$RT/compile.state" ] && read -r mt_s < "$RT/compile.state" 2>/dev/null
    case "$mt_s" in jalan*) echo "SUDAH berjalan"; return 0;; esac
    echo "jalan $mt_m" > "$RT/compile.state"
    ( cmd package compile -m "$mt_m" -a >/dev/null 2>&1; echo "selesai $mt_m" > "$RT/compile.state" ) >/dev/null 2>&1 &
    echo "OK dimulai di latar belakang (semua aplikasi, mode $mt_m); selesai sendiri; cek: adaptune compile status"; return 0
  fi
  case "$1" in ''|*[!A-Za-z0-9_.]*|[0-9.]*) echo "GAGAL: nama paket tidak valid"; return 1;; esac
  mt_o=$(cmd package compile -m "$mt_m" -f "$1" 2>&1 | tail -n 1)
  case "$mt_o" in *Success*|*success*) echo "OK $1 dikompilasi ($mt_m)";; *) echo "GAGAL: ${mt_o:-tidak ada keluaran}"; return 1;; esac
}
mt_thermal() { # semua titik suhu: Z|nama|suhu x10 (C)|ok atau Z|nama|-|tidak-terbaca
  for mt_z in /sys/class/thermal/thermal_zone*; do
    [ -d "$mt_z" ] || continue
    mt_n=""; { read -r mt_n < "$mt_z/type"; } 2>/dev/null; [ -n "$mt_n" ] || mt_n=${mt_z##*/}
    mt_v=""; { read -r mt_v < "$mt_z/temp"; } 2>/dev/null
    case "$mt_v" in ''|*[!0-9-]*) echo "Z|$mt_n|-|tidak-terbaca";; *)
      if [ "$mt_v" -ge 1000 ] || [ "$mt_v" -le -1000 ]; then mt_t=$((mt_v/100)); else mt_t=$((mt_v*10)); fi
      if [ "$mt_t" -le -500 ] || [ "$mt_t" -ge 2000 ]; then echo "Z|$mt_n|-|tidak-terbaca"; else echo "Z|$mt_n|$mt_t|ok"; fi;;
    esac
  done
  mt_v=""; { read -r mt_v < /sys/class/power_supply/battery/temp; } 2>/dev/null; case "$mt_v" in ''|*[!0-9-]*) ;; *) echo "Z|battery|$mt_v|ok";; esac
}
mt_kdiff() { # nilai kernel yang pernah diubah modul: K|jalur|asli|sekarang|diubah/sama (dari daftar cadangan modul)
  [ -s "$BKP" ] || { echo "KOSONG"; return 0; }
  mt_c=0; mt_s=0
  while IFS='|' read -r mt_p mt_o; do
    [ -n "$mt_p" ] || continue
    mt_w=""; { read -r mt_w < "$mt_p"; } 2>/dev/null
    if [ "$mt_w" = "$mt_o" ]; then mt_s=$((mt_s+1)); else mt_c=$((mt_c+1)); echo "K|$mt_p|$mt_o|$mt_w|diubah"; fi
  done < "$BKP"
  echo "N|$mt_c|$mt_s"
}
