#!/system/bin/sh
# Firewall per aplikasi (opsional, hanya lewat perintah "adaptune fw"). Memblokir lalu lintas keluar aplikasi yang dipilih dengan rantai
# iptables tersendiri (adaptune_fw) yang dikaitkan ke OUTPUT; tidak menyentuh aturan milik sistem. Daftar: $DATA/fw.list (satu paket per baris).
# Aturan hilang saat reboot, jadi daemon memasangnya lagi saat mulai. Hanya pengguna utama (user 0); aplikasi sistem (UID < 10000) ditolak.
FW_LIST="${DATA:-/data/adb/adaptune}/fw.list"
fw_uid() { # $1=paket -> FW_UID dari packages.list (tanpa proses tambahan)
  FW_UID=""; [ -r /data/system/packages.list ] || return 0
  while read -r fw_p fw_u fw_r; do [ "$fw_p" = "$1" ] && { FW_UID=$fw_u; break; }; done < /data/system/packages.list
  case "$FW_UID" in ''|*[!0-9]*) FW_UID="";; esac
}
fw_have() { command -v iptables >/dev/null 2>&1; }
fw_clear() { # lepas dan hapus rantai kita (aman bila belum ada)
  for fw_t in iptables ip6tables; do
    command -v "$fw_t" >/dev/null 2>&1 || continue
    fw_n=0; while "$fw_t" -w 2 -D OUTPUT -j adaptune_fw >/dev/null 2>&1 && [ "$fw_n" -lt 5 ]; do fw_n=$((fw_n+1)); done
    "$fw_t" -w 2 -F adaptune_fw >/dev/null 2>&1; "$fw_t" -w 2 -X adaptune_fw >/dev/null 2>&1
  done
  return 0
}
fw_apply() { # pasang ulang sesuai daftar; kosong = bersihkan. Keluaran: jumlah aturan terpasang
  [ -s "$FW_LIST" ] || { fw_clear; echo "0"; return 0; }
  fw_have || { echo "GAGAL: iptables tidak ada di perangkat ini"; return 1; }
  fw_ok=0; fw_fail=0
  for fw_t in iptables ip6tables; do
    command -v "$fw_t" >/dev/null 2>&1 || continue
    "$fw_t" -w 2 -N adaptune_fw >/dev/null 2>&1; "$fw_t" -w 2 -F adaptune_fw >/dev/null 2>&1
    "$fw_t" -w 2 -C OUTPUT -j adaptune_fw >/dev/null 2>&1 || "$fw_t" -w 2 -I OUTPUT 1 -j adaptune_fw >/dev/null 2>&1 || { fw_fail=1; continue; }
    while IFS= read -r fw_k; do
      [ -n "$fw_k" ] || continue; fw_uid "$fw_k"; [ -n "$FW_UID" ] && [ "$FW_UID" -ge 10000 ] || continue
      if "$fw_t" -w 2 -A adaptune_fw -m owner --uid-owner "$FW_UID" -j REJECT >/dev/null 2>&1; then [ "$fw_t" = iptables ] && fw_ok=$((fw_ok+1)); else fw_fail=1; fi
    done < "$FW_LIST"
  done
  if [ "$fw_fail" = 1 ]; then fw_clear; echo "GAGAL: kernel/iptables menolak aturan (modul owner mungkin tidak ada); semua aturan dilepas"; return 1; fi
  echo "$fw_ok"
}
