#!/system/bin/sh
# Sumber data frame (SurfaceFlinger), dipakai bersama oleh realtime_monitor.sh (menu Monitor) dan frame_adaptive.sh (Frame Adaptif).
# Hanya MEMBACA. Tidak ada proses yang hidup terus: setiap pembacaan = satu pemanggilan dumpsys singkat.
# Stempel waktu SurfaceFlinger berukuran ~1e15 ns dan meluap pada shell 32-bit, jadi selisihnya dihitung dari 9 digit terakhir (modulo 1e9 ns).
fs_tm() { if command -v timeout >/dev/null 2>&1; then timeout "$@"; else shift; "$@"; fi; }
fs_lat() { # $1=nama layer -> FS_LP (periode refresh ns), FS_TS (waktu present, ns), FS_N (jumlah)
  FS_LP=""; FS_TS=""; FS_N=0
  fs_f="${RT:-/dev/.adaptune}/mon.lat.$$"
  fs_tm 2 dumpsys SurfaceFlinger --latency "$1" > "$fs_f" 2>/dev/null || { rm -f "$fs_f"; return 1; }
  read -r FS_LP < "$fs_f" 2>/dev/null
  while read -r fs_a fs_b fs_c; do
    case "$fs_b" in ''|0|9223372036854775807|*[!0-9]*) ;; *) FS_TS="$FS_TS $fs_b"; FS_N=$((FS_N+1));; esac
  done < "$fs_f"
  rm -f "$fs_f"
  return 0
}
fs_pick() { # $1=paket -> FS_LY (layer terbaik: SurfaceView lebih dulu, lalu layer aktivitas)
  FS_LY=""; fs_fb=""
  fs_f="${RT:-/dev/.adaptune}/mon.lst.$$"
  fs_tm 2 dumpsys SurfaceFlinger --list 2>/dev/null | grep -F -- "$1" > "$fs_f"
  while IFS= read -r fs_l; do
    case "$fs_l" in "Background for"*|*"Task="*|"Bounds for"*|*"Dim layer"*) continue;; esac
    case "$fs_l" in SurfaceView*) FS_LY=$fs_l; break;; esac
    [ -z "$fs_fb" ] && fs_fb=$fs_l
  done < "$fs_f"
  rm -f "$fs_f"
  [ -n "$FS_LY" ] || FS_LY=$fs_fb
}
FS_L9=""
fs_calc() { # dari FS_TS: FS_F10 (fps x10), FS_GAP (selang terpanjang, mikrodetik), FS_NEW (1 bila ada frame baru sejak pembacaan lalu)
  FS_F10=0; FS_GAP=0; FS_NEW=0; fs_dl=""; fs_n=0; fs_tot=0; fs_pv=""; fs_c=""
  for fs_t in $FS_TS; do
    case $fs_t in ''|*[!0-9]*) continue;; esac
    if [ ${#fs_t} -gt 9 ]; then fs_p=${fs_t%?????????}; fs_c=${fs_t#"$fs_p"}; else fs_c=$fs_t; fi
    while :; do case $fs_c in 0?*) fs_c=${fs_c#0};; *) break;; esac; done
    if [ -n "$fs_pv" ]; then
      fs_d=$((fs_c-fs_pv)); [ "$fs_d" -lt 0 ] && fs_d=$((fs_d+1000000000))
      fs_u=$((fs_d/1000))
      if [ "$fs_u" -gt 0 ]; then fs_dl="$fs_dl $fs_u"; fs_n=$((fs_n+1)); fs_tot=$((fs_tot+fs_u)); fi
    fi
    fs_pv=$fs_c
  done
  [ -n "$fs_c" ] && [ "$fs_c" != "$FS_L9" ] && FS_NEW=1
  FS_L9=$fs_c
  [ "$fs_n" -ge 3 ] || return 1
  # jendela dipendekkan ke <= 1,5 detik (buang frame tertua) supaya cepat bereaksi pada game 30 fps sekalipun
  while [ "$fs_tot" -gt 1500000 ] && [ "$fs_n" -gt 8 ]; do
    set -- $fs_dl; fs_tot=$((fs_tot-$1)); fs_n=$((fs_n-1)); shift; fs_dl=" $*"
  done
  for fs_u in $fs_dl; do [ "$fs_u" -gt "$FS_GAP" ] && FS_GAP=$fs_u; done
  [ "$fs_tot" -gt 0 ] || return 1
  [ "$FS_NEW" = 1 ] && FS_F10=$((fs_n*10000000/fs_tot))
  return 0
}
fs_sample() { # $1=paket game -> FS_F10 FS_GAP FS_NEW FS_HZ10 ; kode keluar 0 bila data layak
  fs_pk=$1
  case "$fs_pk" in ''|-|*[!A-Za-z0-9_.]*) return 1;; esac
  fs_y=""; fs_cp=""
  [ -r "${RT:-/dev/.adaptune}/mon.layer" ] && { IFS='|' read -r fs_cp fs_y < "${RT:-/dev/.adaptune}/mon.layer"; }
  [ "$fs_cp" = "$fs_pk" ] || fs_y=""
  FS_N=0
  [ -n "$fs_y" ] && fs_lat "$fs_y"
  if [ "$FS_N" -lt 3 ]; then
    fs_pick "$fs_pk"
    if [ -n "$FS_LY" ]; then echo "$fs_pk|$FS_LY" > "${RT:-/dev/.adaptune}/mon.layer"; fs_lat "$FS_LY"; else rm -f "${RT:-/dev/.adaptune}/mon.layer"; fi
  fi
  [ "$FS_N" -ge 3 ] || return 1
  fs_calc || return 1
  FS_HZ10=0
  case "$FS_LP" in ''|*[!0-9]*) ;; *) [ "$FS_LP" -gt 1000000 ] && FS_HZ10=$((1000000000/(FS_LP/10)));; esac
  return 0
}
fs_fg() { # paket aplikasi di depan -> FS_FG ("-" bila tidak diketahui); dipakai bila pendengar peluncuran tidak aktif
  FS_FG=$(fs_tm 3 dumpsys activity activities 2>/dev/null | grep -m1 -E 'topResumedActivity|ResumedActivity' | sed -n 's/.* u[0-9]* \([A-Za-z0-9_.][A-Za-z0-9_.]*\)\/.*/\1/p')
  [ -n "$FS_FG" ] || FS_FG=-
}
