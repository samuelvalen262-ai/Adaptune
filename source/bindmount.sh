#!/system/bin/sh
CONF=${CONF:-/data/adb/ubm}; MB=${MB:-/data/local/tmp/ubm}; SDG=${SDG:-/mnt/media_rw}
DD=${DD:-/data/data}; MD=${MD:-/data/media/0/Android}; MI=${MI:-/proc/self/mountinfo}
mkdir -p $CONF/apps $MB
die() { echo "GAGAL: $*"; exit 1; }
src() { case $1 in data) echo $DD/$P;; ext) echo $MD/data/$P;; obb) echo $MD/obb/$P;; media) echo $MD/media/$P;; esac; }
on() { grep -qF " $1 " "$MI"; }
sd() { # kartu SD (blok mmc, major 179) diutamakan; flashdisk OTG (sd*, major 8) hanya dipakai bila tidak ada pilihan lain
  for d in "$SDG"/*; do
    [ -d "$d" ] || continue
    while read -r _a _b _mm _r _mp _rest; do
      [ "$_mp" = "$d" ] && case $_mm in 179:*) echo "$d"; return;; esac
    done < "$MI"
  done
  for d in "$SDG"/*; do [ -d "$d" ] && { echo "$d"; return; }; done
}
kb() { set -- $(du -sk "$1" 2>/dev/null); echo ${1:-0}; }
# ukuran berkas dalam GiB (dibulatkan ke bawah). Shell Android bisa berhitung 32-bit (terutama arm32): 14 GiB = 15032385536 byte meluap.
# Karena itu byte tidak pernah dibagi dengan $(( )): pakai expr (64-bit), cadangan: pemotongan angka desimal. Kosong bila tidak terbaca.
gib() {
  _s=$(stat -c %s "$1" 2>/dev/null); case $_s in ''|*[!0-9]*) return 1;; esac
  if [ ${#_s} -le 9 ]; then echo 0; return 0; fi
  _v=$(expr "$_s" / 1073741824 2>/dev/null)
  case $_v in ''|*[!0-9]*) ;; *) echo "$_v"; return 0;; esac
  _k=${_s%???}; echo $((_k/1073741))   # byte dipotong 3 digit lalu dibagi 1073741: tepat untuk kelipatan GiB (IMG selalu dibuat dalam GiB)
}
free() { set -- $(df -k "$1" | tail -n 1); echo $4; }
blocked() {
  case $1 in com.android.*|com.google.*|com.samsung.*|com.sec.*|android*|*magisk*|*kernelsu*|*apatch*|moe.shizuku*|me.weishu*) return 0;; esac
  pm list packages -3 | grep -qx "package:$1" || return 0
  case "$(settings get secure default_input_method 2>/dev/null)" in $1/*) return 0;; esac
  return 1
}
img() { cat $CONF/apps/$P 2>/dev/null; }
open_img() {
  I=$(img); [ -f "$I" ] || die "file IMG tidak ditemukan"
  on $MB/$P && return 0
  losetup -a | grep -qF "$I" && die "IMG sedang dipakai modul lain, reboot dulu"
  mkdir -p $MB/$P
  mount -t ext4 -o loop,noatime "$I" $MB/$P && return 0
  e2fsck -p "$I"; [ $? -le 1 ] || die "IMG rusak"
  mount -t ext4 -o loop,noatime "$I" $MB/$P || die "IMG tidak bisa dibuka"
}
up() {
  am force-stop $P; open_img
  [ -d $MB/$P/data ] || die "data tidak ada di IMG"
  UPDONE=""
  for n in data ext obb media; do
    [ -d $MB/$P/$n ] || continue
    s=$(src $n); on "$s" && continue
    mkdir -p "$s"
    if mount -o bind "$MB/$P/$n" "$s"; then UPDONE="$UPDONE $s"
    else
      for u in $UPDONE; do umount "$u"; done   # gulung balik bind mount parsial dari panggilan ini
      die "$n gagal disambung (mount parsial digulung balik)"
    fi
  done
}
down() {
  am force-stop $P
  for n in data ext obb media; do s=$(src $n); on "$s" && { umount "$s" || die "$n sedang dipakai, reboot dulu"; }; done
  on "$MB/$P" && { umount "$MB/$P" || die "IMG sedang dipakai, reboot dulu"; }
  return 0
}
wipe() { # hanya boleh jika tidak tersambung
  s=$(src $1); on $s && die "masih tersambung"
  [ -n "$P" ] && [ -d $s ] && find $s -mindepth 1 -delete
}
count() { find "$1" 2>/dev/null | wc -l; }
do_bind() {
  blocked $P && die "aplikasi ini dilarang"
  [ -z "$(img)" ] || die "sudah terpasang"
  S=$(sd); [ -n "$S" ] || die "kartu SD tidak ada"
  case $G in ''|*[!0-9]*|0) die "ukuran salah";; esac
  need=0; for n in data ext obb media; do s=$(src $n); [ -d $s ] && need=$((need+$(kb $s))); done
  [ $((G*1048576)) -gt $((need+need/5+102400)) ] || die "ukuran terlalu kecil"
  [ $(free $S) -gt $((G*1048576+524288)) ] || die "ruang SD tidak cukup"
  I=$S/UBM/$P.img; mkdir -p $S/UBM; [ -e $I ] && die "IMG lama masih ada di folder UBM ($I): hapus atau pindahkan berkas itu lalu coba lagi"
  am force-stop $P
  truncate -s ${G}G $I && mke2fs -q -F -t ext4 $I || { rm -f $I; die "IMG gagal dibuat (kartu harus exFAT)"; }
  echo $I > $CONF/apps/$P.tmp; mkdir -p $MB/$P
  mount -t ext4 -o loop,noatime $I $MB/$P || { rm -f "$I" "$CONF/apps/$P.tmp"; die "IMG tidak bisa dibuka (sisa dibersihkan, coba lagi)"; }
  for n in data ext obb media; do
    s=$(src $n); [ -d $s ] || continue
    cp -a --preserve=all $s $MB/$P/$n && [ $(count $s) = $(count $MB/$P/$n) ] || { umount "$MB/$P"; rm -f "$I" "$CONF/apps/$P.tmp"; die "salinan tidak lengkap, data asli aman"; }
  done
  mv $CONF/apps/$P.tmp $CONF/apps/$P
  up
}
do_free() { # kosongkan salinan lama di internal
  down; open_img
  [ -d $MB/$P/data ] || die "data tidak ada di IMG"
  for n in data ext obb media; do [ -d $MB/$P/$n ] && wipe $n; done
  up
}
do_remove() {
  down; open_img
  [ $(free $DD) -gt $(( $(kb $MB/$P)+524288 )) ] || die "ruang internal tidak cukup"
  for n in data ext obb media; do
    [ -d $MB/$P/$n ] || continue
    s=$(src $n); mkdir -p $s; wipe $n
    cp -a --preserve=all $MB/$P/$n/. $s/ && [ $(count $s) = $(count $MB/$P/$n) ] || die "pengembalian gagal, data masih ada di IMG"
  done
  I=$(img); umount "$MB/$P" || die "IMG sedang dipakai"
  rm -f $CONF/apps/$P; mv $I $I.lama
}
do_resize() {
  case $G in ''|*[!0-9]*|0) die "ukuran salah";; esac
  down; I=$(img); [ -f "$I" ] || die "IMG tidak ditemukan"
  losetup -a | grep -qF "$I" && die "IMG sedang dipakai, reboot dulu"
  old=$(gib "$I") || die "ukuran IMG tidak terbaca, tidak ada yang diubah"
  case $old in ''|*[!0-9]*|0) die "ukuran IMG tidak terbaca ($old), tidak ada yang diubah";; esac
  e2fsck -f -p $I; [ $? -le 1 ] || die "IMG rusak"
  if [ $G -gt $old ]; then
    [ $(free $(sd)) -gt $(((G-old)*1048576+524288)) ] || die "ruang SD tidak cukup"
    truncate -s ${G}G $I && resize2fs $I || die "gagal diperbesar"   # hanya dijalankan bila G > ukuran lama yang valid
  elif [ $G -lt $old ]; then
    resize2fs $I ${G}G && truncate -s ${G}G $I || { up; die "tidak muat, ukuran tidak diubah"; }
  fi
  up
}
state() {
  S=$(sd); echo "SD|$([ -n "$S" ] && df -k $S | tail -n 1)"; echo "INT|$(df -k $DD | tail -n 1)"; echo "BOOT|$(tail -n 1 /data/adb/modules/adaptune/lib/bindmount/boot.log 2>/dev/null)"
  off=" $(echo $(pm list packages -d | cut -d: -f2)) "
  use=$(dumpsys usagestats 2>/dev/null | grep 'lastTimeUsed=' )
  for p in $(pm list packages -3 | cut -d: -f2); do
    P=$p; I=$(img)
    e=0; case "$off" in *" $p "*) e=1;; esac
    a=$(pm path $p 2>/dev/null | head -n 1); a=${a#package:}; up_t=$(stat -c %Y "${a%/*}" 2>/dev/null)
    last=$(echo "$use" | grep -F "package=$p " | grep -o 'lastTimeUsed="[^"]*"' | sort | tail -n 1 | cut -d'"' -f2)
    if [ -n "$I" ]; then echo "INFO|$p|$e|$up_t|$last"; continue; fi
    if blocked $p; then echo "NO|$p|0|$e|$up_t|$last|1"; else t=0; for n in data ext obb media; do d=$(src $n); [ -d $d ] && t=$((t+$(kb $d))); done; echo "OK|$p|$t|$e|$up_t|$last|1"; fi
  done
  for p in $(pm list packages -s | cut -d: -f2); do e=0; case "$off" in *" $p "*) e=1;; esac; echo "NO|$p|0|$e|||0"; done
  for f in $CONF/apps/*; do
    [ -f $f ] || continue; case $f in *.tmp) continue;; esac
    P=${f##*/}; I=$(img)
    a=0; pm path $P >/dev/null 2>&1 && a=1
    d=0; on $(src data) && d=1
    x=-; [ -d $MB/$P/ext ] && { x=0; on $(src ext) && x=1; }
    z=0; [ -f "$I" ] && z=$(gib "$I" || echo 0)
    u=""; on $MB/$P && u=$(df -k $MB/$P | tail -n 1)
    o=-; [ -d $MB/$P/obb ] && { o=0; on $(src obb) && o=1; }
    m=-; [ -d $MB/$P/media ] && { m=0; on $(src media) && m=1; }
    echo "APP|$P|$a|$([ -f "$I" ] && echo 1 || echo 0)|$d|$x|$z|$u|$o|$m"
  done
}
[ "$(id -u)" = 0 ] || die "butuh root"
A=$1; P=$2; G=$3
case $A in
  state) state; exit;;
  boot) r=0; for f in $CONF/apps/*; do [ -f $f ] || continue; case $f in *.tmp) continue;; esac
    ( P=${f##*/}; pm path $P >/dev/null 2>&1 || die "$P tidak terpasang"; up ) || r=1; done; exit $r;;
esac
case $P in ''|*[!a-zA-Z0-9._]*) die "nama aplikasi salah";; esac
mkdir $CONF/lock 2>/dev/null || die "masih ada proses lain"
trap 'rmdir $CONF/lock' EXIT
case $A in bind) do_bind;; mount) up;; free) do_free;; remove) do_remove;; resize) do_resize;; *) die "perintah salah";; esac
echo BERHASIL
