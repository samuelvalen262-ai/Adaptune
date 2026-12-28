#!/system/bin/sh
# Monitor realtime AdapTune. Terpisah dari pemantauan tuning milik daemon.
# Hanya MEMBACA data sistem (tidak menulis ke kernel atau pengaturan); satu-satunya penulisan adalah berkas CSV
# di folder Download bila pengguna menekan "Simpan CSV". Dipanggil WebUI tiap 1-5 dtk hanya selama halaman Monitor terbuka.
# Pemakaian: realtime_monitor.sh caps | snap | fg | fps <paket> | all <paket|-> <f|p|t|s>... | name <pid>... | mem | ovl status|install|start|stop | ovlcfg get|set | csvnew | csvadd <nama> <base64>
RT=/dev/.adaptune; mkdir -p "$RT" 2>/dev/null
rdv() { _r=""; { read -r _r < "$1"; } 2>/dev/null; }
num() { case "$1" in ''|*[!0-9]*) return 1;; esac; return 0; }
. "${0%/*}/frame_source.sh"
tm() { fs_tm "$@"; }
[ -x /system/bin/date ] && date() { /system/bin/date "$@"; }
mhz() { # nilai frekuensi (Hz, kHz, atau MHz) -> MHZ (variabel, tanpa subshell)
  MHZ=""; num "$1" || return 0
  if [ "$1" -ge 100000000 ]; then MHZ=$(($1/1000000)); elif [ "$1" -ge 10000 ]; then MHZ=$(($1/1000)); else MHZ=$1; fi
}
caps() {
  for p in /sys/devices/system/cpu/cpufreq/policy[0-9]*; do
    [ -d "$p" ] || continue
    rdv "$p/cpuinfo_max_freq"; mx=$_r; [ -n "$mx" ] || { rdv "$p/scaling_max_freq"; mx=$_r; }
    rdv "$p/related_cpus"; rc=$(echo "$_r" | tr ' ' ',')
    rdv "$p/scaling_governor"
    echo "P ${p##*policy} ${mx:--} ${rc:--} ${_r:--}"
  done
  echo "K $(getprop ro.product.model | tr ' ' _) $(getprop ro.board.platform) $(getprop ro.build.version.sdk)"
  g=""; for f in /sys/class/kgsl/kgsl-3d0/gpu_busy_percentage /sys/class/kgsl/kgsl-3d0/gpubusy /sys/kernel/gpu/gpu_busy; do [ -r "$f" ] && { g=$f; break; }; done
  echo "X gpubusy ${g:--}"
  [ -r /proc/pressure/cpu ] && echo "X psi ya" || echo "X psi tidak"
  [ -r /sys/class/drm/sde-crtc-0/measured_fps ] && echo "X drmfps ya" || echo "X drmfps tidak"
}
snap() {
  rdv /proc/uptime; echo "T ${_r%% *}"
  while read -r n u ni s id io irq sirq st _; do
    case "$n" in cpu*) echo "C $n $(( ${u:-0}+${ni:-0}+${s:-0}+${irq:-0}+${sirq:-0}+${st:-0} )) $(( ${id:-0}+${io:-0} ))";; esac
  done < /proc/stat
  for c in /sys/devices/system/cpu/cpu[0-9]*; do
    rdv "$c/cpufreq/scaling_cur_freq"; num "$_r" && echo "Q ${c##*cpu} $_r"
  done
  gb=""
  for f in /sys/class/kgsl/kgsl-3d0/gpu_busy_percentage /sys/kernel/gpu/gpu_busy; do
    [ -r "$f" ] || continue; rdv "$f"; v=${_r%%[ %]*}
    num "$v" && [ "$v" -le 100 ] && { gb=$v; break; }
  done
  if [ -z "$gb" ] && [ -r /sys/class/kgsl/kgsl-3d0/gpubusy ]; then
    rdv /sys/class/kgsl/kgsl-3d0/gpubusy; set -- $_r
    num "$1" && num "$2" && [ "$2" -gt 0 ] && gb=$(($1*100/$2))
  fi
  gf=""
  for d in /sys/class/devfreq/*; do
    case "${d##*/}" in *mali*|*kgsl*|*gpu*|*g3d*) rdv "$d/cur_freq"; num "$_r" && { mhz "$_r"; gf=$MHZ; break; };; esac
  done
  if [ -z "$gf" ]; then
    for f in /sys/kernel/gpu/gpu_clock /sys/class/kgsl/kgsl-3d0/gpuclk; do
      [ -r "$f" ] || continue; rdv "$f"; v=${_r%%[!0-9]*}; num "$v" && { mhz "$v"; gf=$MHZ; [ -n "$gf" ] && break; }
    done
  fi
  echo "G ${gb:--} ${gf:--}"
  while read -r k v _; do
    case "$k" in MemTotal:) mt=$v;; MemAvailable:) ma=$v;; MemFree:) mf=$v;; SwapTotal:) sw=$v;; SwapFree:) sf=$v;; esac
  done < /proc/meminfo
  echo "M ${mt:-0} ${ma:-${mf:-0}} ${sw:-0} ${sf:-0}"
  zo=0; zu=0
  for z in /sys/block/zram[0-9]*; do
    rdv "$z/mm_stat"; set -- $_r; num "$1" && num "$3" && { zo=$((zo+$1)); zu=$((zu+$3)); }
  done
  echo "Z $zo $zu"
  for r in cpu memory io; do
    ps=""; if [ -r "/proc/pressure/$r" ]; then while read -r k a _; do [ "$k" = some ] && ps=${a#avg10=}; done < "/proc/pressure/$r"; fi
    echo "S $r ${ps:--}"
  done
  cnt=0
  for z in /sys/class/thermal/thermal_zone[0-9]*; do
    rdv "$z/temp"; num "$_r" || continue
    t=$_r; [ "$t" -gt 1000 ] && t=$((t/1000))
    [ "$t" -gt 0 ] && [ "$t" -lt 120 ] || continue
    rdv "$z/type"; set -- $_r; ty=${1:-zone}
    echo "Y $ty $t"; cnt=$((cnt+1)); [ "$cnt" -ge 24 ] && break
  done
  for b in /sys/class/power_supply/battery /sys/class/power_supply/Battery /sys/class/power_supply/bms; do [ -r "$b/capacity" ] && break; done
  rdv "$b/capacity"; cap=$_r; rdv "$b/status"; bs=$_r; rdv "$b/current_now"; cu=$_r; rdv "$b/voltage_now"; vo=$_r; rdv "$b/temp"; bt=$_r
  case "$bs" in "Not charging") bs=Not_charging;; *" "*) bs=${bs%% *};; esac
  echo "B ${cap:--} ${bs:--} ${cu:--} ${vo:--} ${bt:--}"
  wr=0; wt=0; mr=0; mt2=0
  while IFS=': ' read -r i r1 a2 a3 a4 a5 a6 a7 a8 t1 _; do
    num "$r1" && num "$t1" || continue
    case "$i" in wlan*|swlan*) wr=$((wr+r1)); wt=$((wt+t1));; rmnet*|ccmni*|v4-rmnet*|rev_rmnet*|pdp*|ppp*) mr=$((mr+r1)); mt2=$((mt2+t1));; esac
  done < /proc/net/dev
  echo "N $wr $wt $mr $mt2"
  dr=0; dw=0
  while read -r ma_ mi_ nm rc_ rm_ rs_ rt_ wc_ wm_ ws_ _; do
    case "$nm" in sd[a-z]|mmcblk[0-9]|nvme[0-9]n[0-9]|vd[a-z]) num "$rs_" && num "$ws_" && { dr=$((dr+rs_)); dw=$((dw+ws_)); };; esac
  done < /proc/diskstats
  echo "D $dr $dw"
}
fgp_set() { # paket aplikasi di depan -> FGV ("-" bila tidak diketahui); satu rangkaian pipa per sumber
  FGV=$(tm 3 dumpsys activity activities 2>/dev/null | grep -m1 -E 'topResumedActivity|ResumedActivity' | sed -n 's/.* u[0-9]* \([A-Za-z0-9_.][A-Za-z0-9_.]*\)\/.*/\1/p')
  if [ -z "$FGV" ]; then
    FGV=$(tm 3 dumpsys window 2>/dev/null | grep -m1 'mCurrentFocus' | sed -n 's/.* u[0-9]* \([A-Za-z0-9_.][A-Za-z0-9_.]*\)\/.*/\1/p')
  fi
  [ -n "$FGV" ] || FGV=-
}
fgp() { fgp_set; echo "FG $FGV"; }
lat() { fs_lat "$1"; _rc=$?; LP=$FS_LP; LT=$FS_TS; LN=$FS_N; return $_rc; }   # $1=layer -> LP (periode refresh ns), LT (waktu present), LN (jumlah)
pick() { fs_pick "$1"; ly=$FS_LY; }                                            # $1=paket -> ly (layer terbaik)

fps() {
  pk=$1
  case "$pk" in ''|-|*[!A-Za-z0-9_.]*) echo "FE paket"; return 0;; esac
  ly=""; cp=""
  [ -r "$RT/mon.layer" ] && { IFS='|' read -r cp ly < "$RT/mon.layer"; }
  [ "$cp" = "$pk" ] || ly=""
  LN=0
  [ -n "$ly" ] && lat "$ly"
  if [ "$LN" -lt 2 ]; then
    pick "$pk"
    if [ -n "$ly" ]; then echo "$pk|$ly" > "$RT/mon.layer"; lat "$ly"; else rm -f "$RT/mon.layer"; fi
  fi
  if [ "$LN" -ge 2 ]; then
    echo "FL ${LP:--} $LN"; echo "FT$LT"; echo "FY SurfaceFlinger"
  else
    if [ -r /sys/class/drm/sde-crtc-0/measured_fps ]; then
      rdv /sys/class/drm/sde-crtc-0/measured_fps; v=${_r#*fps: }; v=${v%% *}
      case "$v" in ''|*[!0-9.]*) ;; *) echo "FD $v";; esac
    fi
    g=$(tm 3 dumpsys gfxinfo "$pk" 2>/dev/null | sed -n 's/.*Total frames rendered: *\([0-9][0-9]*\).*/\1/p' | head -n 1)
    num "$g" && echo "FH $g"
  fi
}
D=/data/adb/adaptune
mem() { # memori (PSS/RSS) semua proses milik modul: daemon, anaknya (listener/logcat, sense/wake, inotifyd, JVM) dan mesin suara
  dp=""; [ -f "$D/pid" ] && { read -r dp < "$D/pid"; } 2>/dev/null
  if ! num "$dp" || [ ! -d "/proc/$dp" ]; then echo "MX daemon"; return 0; fi
  pp=""
  for d in /proc/[0-9]*; do
    { read -r ln < "$d/stat"; } 2>/dev/null || continue
    set -- ${ln##*) }
    pp="$pp ${d#/proc/}:$2"
  done
  st=" $dp "
  if [ -f "$D/sfx.pid" ]; then read -r sp < "$D/sfx.pid"; num "$sp" && [ -d "/proc/$sp" ] && st="$st$sp "; fi
  ch=1; n=0
  while [ "$ch" = 1 ] && [ "$n" -lt 8 ]; do
    ch=0; n=$((n+1))
    for e in $pp; do
      pid=${e%%:*}; par=${e#*:}
      case "$st" in *" $par "*) case "$st" in *" $pid "*) ;; *) st="$st$pid "; ch=1;; esac;; esac
    done
  done
  tp=0; tr_=0
  for pid in $st; do
    [ -d "/proc/$pid" ] || continue
    rss=""; pss=""
    { while read -r k v _; do [ "$k" = VmRSS: ] && { rss=$v; break; }; done < "/proc/$pid/status"; } 2>/dev/null
    { while read -r k v _; do [ "$k" = Pss: ] && { pss=$v; break; }; done < "/proc/$pid/smaps_rollup"; } 2>/dev/null
    num "$rss" || rss=0
    num "$pss" || pss=$rss
    tp=$((tp+pss)); tr_=$((tr_+rss))
    cm=$(tr '\0' ' ' < "/proc/$pid/cmdline" 2>/dev/null | cut -c1-90)
    if [ -z "$cm" ]; then read -r ln < "/proc/$pid/stat" 2>/dev/null; cm=${ln#*(}; cm=${cm%)*}; fi
    echo "MR $pid $rss $pss $cm"
  done
  echo "MT $tp $tr_"
}
tops() { # tick CPU kumulatif (utime+stime) tiap proses; selisihnya dihitung WebUI
  # binary Zig opsional (tanpa loop shell); gagal/tidak ada/arsitektur salah -> loop shell di bawah
  if [ -x "$MOD/bin/adaptune-procstat" ] && "$MOD/bin/adaptune-procstat" 2>/dev/null; then return 0; fi
  for d in /proc/[0-9]*; do
    { read -r ln < "$d/stat"; } 2>/dev/null || continue
    set -- ${ln##*) }
    t=$((${12:-0}+${13:-0}))
    [ "$t" -gt 0 ] && echo "PR ${d#/proc/} $t"
  done
}
names() { # nama proses dari cmdline (fallback comm)
  for pid in "$@"; do
    num "$pid" || continue
    n=$(tr '\0' ' ' < "/proc/$pid/cmdline" 2>/dev/null | cut -c1-60)
    if [ -z "$n" ]; then read -r ln < "/proc/$pid/stat" 2>/dev/null; n=${ln#*(}; n=${n%)*}; fi
    echo "PN $pid ${n:-?}"
  done
}
stor() { set -- $(df -k /data 2>/dev/null | tail -n 1); num "$2" && num "$3" && num "$4" && echo "DF $2 $3 $4"; }
csvdir() { for d in /sdcard/Download /storage/emulated/0/Download /sdcard; do [ -d "$d" ] && [ -w "$d" ] && { echo "$d"; return; }; done; }
csvnew() { d=$(csvdir); [ -n "$d" ] || { echo GAGAL; return 1; }; f="AdapTune-monitor-$(date +%Y%m%d-%H%M%S).csv"; if : > "$d/$f" 2>/dev/null; then echo "$f|$d"; else echo GAGAL; return 1; fi; }
csvadd() {
  case "$1" in */*|'') echo GAGAL; return 1;; AdapTune-monitor-[0-9]*.csv) ;; *) echo GAGAL; return 1;; esac
  case "$2" in ''|*[!A-Za-z0-9+/=]*) echo GAGAL; return 1;; esac
  d=$(csvdir); [ -n "$d" ] || { echo GAGAL; return 1; }
  if printf '%s' "$2" | base64 -d >> "$d/$1" 2>/dev/null; then echo OK; else echo GAGAL; return 1; fi
}
# ===== Tampilan mengambang (overlay) =====
# Modul (root) menulis data ke berkas overlay.txt di folder aplikasi com.adaptune.overlay; aplikasi hanya menggambar.
# Pilihan pengguna disimpan di $D/overlay.cfg (di luar cfg/: folder itu dipantau inotifyd dan memicu muat-ulang daemon). Detail: docs/FLOATING_OVERLAY_GUIDE.md
OPKG=com.adaptune.overlay; OCFG=$D/overlay.cfg; OPID=$RT/ovl.pid; MOD=/data/adb/modules/adaptune
ocfg_load() {
  OVL_ON=0; OVL_ITEMS=fps,cpu,temp; OVL_POS=tl; OVL_SIZE=m; OVL_ALPHA=70; OVL_MODE=list; OVL_LANG=id
  [ -r "$OCFG" ] || return 0
  while IFS='=' read -r k v; do
    case "$k" in OVL_ON|OVL_ITEMS|OVL_POS|OVL_SIZE|OVL_ALPHA|OVL_MODE|OVL_LANG) case "$v" in ''|*[!a-z0-9,]*) ;; *) eval "$k=\$v";; esac;; esac
  done < "$OCFG"
}
ovl_check() { # kunci nilai -> 0 bila sah
  case "$1" in
    OVL_ON) case "$2" in 0|1) return 0;; esac; return 1;;
    OVL_POS) case "$2" in tl|tr|bl|br) return 0;; esac; return 1;;
    OVL_SIZE) case "$2" in s|m|l) return 0;; esac; return 1;;
    OVL_MODE) case "$2" in list|line) return 0;; esac; return 1;;
    OVL_LANG) case "$2" in id|en) return 0;; esac; return 1;;
    OVL_ALPHA) num "$2" && [ "$2" -ge 20 ] && [ "$2" -le 100 ] && return 0; return 1;;
    OVL_ITEMS)
      [ -n "$2" ] || return 1
      _o=$IFS; IFS=,; set -- $2; IFS=$_o
      [ "$#" -le 9 ] || return 1
      for it in "$@"; do case " fps ft cpu gpu ram temp pow bat net " in *" $it "*) ;; *) return 1;; esac; done
      return 0;;
  esac
  return 1
}
ocfg_save() {
  printf 'OVL_ON=%s\nOVL_ITEMS=%s\nOVL_POS=%s\nOVL_SIZE=%s\nOVL_ALPHA=%s\nOVL_MODE=%s\nOVL_LANG=%s\n' "$OVL_ON" "$OVL_ITEMS" "$OVL_POS" "$OVL_SIZE" "$OVL_ALPHA" "$OVL_MODE" "$OVL_LANG" > "$OCFG.tmp" 2>/dev/null && mv -f "$OCFG.tmp" "$OCFG"
}
ovlcfg() { # get | set "KUNCI=nilai;KUNCI=nilai"
  case "$1" in
    get) ocfg_load; echo "OVL_ON=$OVL_ON"; echo "OVL_ITEMS=$OVL_ITEMS"; echo "OVL_POS=$OVL_POS"; echo "OVL_SIZE=$OVL_SIZE"; echo "OVL_ALPHA=$OVL_ALPHA"; echo "OVL_MODE=$OVL_MODE"; echo "OVL_LANG=$OVL_LANG";;
    set)
      ocfg_load; rest=$2
      case "$rest" in ''|*[!A-Za-z0-9_=,\;]*) echo "GAGAL: format"; return 1;; esac
      while [ -n "$rest" ]; do
        kv=${rest%%;*}; case "$rest" in *\;*) rest=${rest#*;};; *) rest="";; esac
        [ -n "$kv" ] || continue
        k=${kv%%=*}; v=${kv#*=}
        ovl_check "$k" "$v" || { echo "GAGAL: nilai $k tidak sah"; return 1; }
        eval "$k=\$v"
      done
      ocfg_save && echo ok || echo "GAGAL: tidak bisa menulis";;
    *) echo "ovlcfg get | set 'KUNCI=nilai;...'";;
  esac
}
ovl_dir() { echo "/sdcard/Android/data/$OPKG/files"; }
ovl_pid() { _p=""; [ -f "$OPID" ] && { read -r _p < "$OPID"; } 2>/dev/null; num "$_p" && [ -d "/proc/$_p" ] && case "$(tr '\0' ' ' < "/proc/$_p/cmdline" 2>/dev/null)" in *realtime_monitor.sh*) echo "$_p"; return 0;; esac; return 1; }
ovl_grant() {
  cmd appops set "$OPKG" SYSTEM_ALERT_WINDOW allow >/dev/null 2>&1 || appops set "$OPKG" SYSTEM_ALERT_WINDOW allow >/dev/null 2>&1
  cmd appops set "$OPKG" RUN_IN_BACKGROUND allow >/dev/null 2>&1 || appops set "$OPKG" RUN_IN_BACKGROUND allow >/dev/null 2>&1
  pm grant "$OPKG" android.permission.POST_NOTIFICATIONS >/dev/null 2>&1
  cmd deviceidle whitelist "+$OPKG" >/dev/null 2>&1
  return 0
}
ovl_installed() { [ -d "/data/data/$OPKG" ] || [ -d "/data/user/0/$OPKG" ]; }
ovl_apk() { for c in "$MOD/assets/AdapTuneOverlay.apk" /sdcard/Download/AdapTuneOverlay.apk /sdcard/AdapTuneOverlay.apk; do [ -f "$c" ] && { echo "$c"; return 0; }; done; return 1; }
ovl_status() {
  ovl_installed && echo "OV installed 1" || echo "OV installed 0"
  pm_=$(cmd appops get "$OPKG" SYSTEM_ALERT_WINDOW 2>/dev/null | head -n 1)
  case "$pm_" in *allow*) echo "OV perm 1";; '') echo "OV perm ?";; *) echo "OV perm 0";; esac
  ovl_pid >/dev/null && echo "OV running 1" || echo "OV running 0"
  a=$(ovl_apk) && echo "OV apk $a" || echo "OV apk -"
  f="$(ovl_dir)/overlay.txt"
  if [ -f "$f" ]; then mt_=$(stat -c %Y "$f" 2>/dev/null); nw=$(date +%s); if num "$mt_" && [ $((nw-mt_)) -le 6 ]; then echo "OV data ok"; else echo "OV data stale"; fi; else echo "OV data none"; fi
}
ovl_install() {
  a=$(ovl_apk) || { echo "GAGAL: AdapTuneOverlay.apk belum ada (bangun dulu: docs/FLOATING_OVERLAY_GUIDE.md)"; return 1; }
  cp "$a" /data/local/tmp/adaptune-ovl.apk 2>/dev/null && chmod 644 /data/local/tmp/adaptune-ovl.apk
  r=$(pm install -r -t /data/local/tmp/adaptune-ovl.apk 2>&1 | tail -n 1); rm -f /data/local/tmp/adaptune-ovl.apk
  case "$r" in *Success*) ovl_grant; echo ok;; *) echo "GAGAL: $r"; return 1;; esac
}
ovl_start() {
  if [ "$1" = boot ]; then
    i=0; until [ "$(getprop sys.boot_completed)" = 1 ] && [ -d /sdcard/Android/data ]; do i=$((i+1)); [ "$i" -gt 60 ] && return 1; sleep 3; done
  fi
  ovl_installed || { echo "GAGAL: aplikasi overlay belum terpasang"; return 1; }
  ovl_grant
  ocfg_load; OVL_ON=1; ocfg_save
  _o=$(ovl_pid) && kill "$_o" 2>/dev/null
  nohup sh "$MOD/lib/realtime_monitor.sh" ovlrun >/dev/null 2>&1 &
  echo $! > "$OPID"
  sleep 1
  am start -n "$OPKG/.StartActivity" >/dev/null 2>&1
  echo ok
}
ovl_stop() {
  ocfg_load; OVL_ON=0; ocfg_save
  d=$(ovl_dir)
  [ -d "$d" ] && printf 'CFG on=0\n' > "$d/overlay.txt" 2>/dev/null
  _o=$(ovl_pid) && kill "$_o" 2>/dev/null
  rm -f "$OPID"
  sleep 2
  am force-stop "$OPKG" >/dev/null 2>&1
  rm -f "$d/overlay.txt" 2>/dev/null
  echo ok
}
ovlrun() { # pengirim data: ditulis tiap detik selama OVL_ON=1 dan aplikasi terpasang
  # nama variabel diawali o_: snap/fps berjalan di shell yang sama dan memakai d, n, f, b, i, dll.
  o_d=$(ovl_dir); o_i=0
  until [ -d /sdcard/Android/data ] && mkdir -p "$o_d" 2>/dev/null; do o_i=$((o_i+1)); [ "$o_i" -gt 60 ] && return 1; sleep 5; done
  o_fg=""; o_n=0; o_w=0
  while [ "$o_w" -lt 10 ]; do o_pp=""; [ -f "$OPID" ] && { read -r o_pp < "$OPID"; } 2>/dev/null; [ "$o_pp" = "$$" ] && break; sleep 0.3; o_w=$((o_w+1)); done   # tunggu pemanggil menulis PID
  while :; do
    o_pp=""; [ -f "$OPID" ] && { read -r o_pp < "$OPID"; } 2>/dev/null; [ "$o_pp" = "$$" ] || break
    ocfg_load; [ "$OVL_ON" = 1 ] || break
    ovl_installed || break
    o_bv=1; for o_b in /sys/class/backlight/*/brightness; do [ -r "$o_b" ] && { read -r o_bv < "$o_b"; break; }; done 2>/dev/null
    if [ "$o_bv" = 0 ]; then sleep 3; continue; fi
    o_need=""; case ",$OVL_ITEMS," in *,fps,*|*,ft,*) o_need=1;; esac
    o_got=""
    if [ -n "$o_need" ] && { [ -z "$o_fg" ] || [ $((o_n%4)) -eq 0 ]; }; then fgp_set; o_fg=$FGV; [ "$o_fg" = - ] && o_fg=""; o_got=1; fi
    # ditulis langsung ke berkas (tanpa $(...)): tidak ada subshell tambahan tiap detik
    { printf 'CFG on=1 items=%s pos=%s size=%s alpha=%s mode=%s lang=%s\n' "$OVL_ITEMS" "$OVL_POS" "$OVL_SIZE" "$OVL_ALPHA" "$OVL_MODE" "$OVL_LANG"
      snap
      [ -n "$o_got" ] && echo "FG ${o_fg:--}"
      [ -n "$o_need" ] && [ -n "$o_fg" ] && fps "$o_fg"
    } > "$o_d/overlay.tmp" 2>/dev/null && mv -f "$o_d/overlay.tmp" "$o_d/overlay.txt"
    o_n=$((o_n+1)); sleep 1
  done
  [ "$o_pp" = "$$" ] && rm -f "$OPID"
}
ovl() {
  case "$1" in
    status) ovl_status;; install) ovl_install;; start) ovl_start "$2";; stop) ovl_stop;; grant) ovl_grant; echo ok;;
    *) echo "ovl status|install|start|stop|grant";;
  esac
}
case "$1" in
  caps) caps;;
  snap) snap;;
  fg) fgp;;
  fps) fps "$2";;
  all) snap; case "$3" in *f*) fgp;; esac; case "$3" in *p*) fps "$2";; esac; case "$3" in *t*) tops;; esac; case "$3" in *s*) stor;; esac;;
  name) shift; names "$@";;
  mem) mem;;
  ovl) ovl "$2" "$3";;
  ovlcfg) ovlcfg "$2" "$3";;
  ovlrun) ovlrun;;
  csvnew) csvnew;;
  csvadd) csvadd "$2" "$3";;
  *) echo "realtime_monitor.sh caps|snap|fg|fps <paket>|all <paket|-> <f|p|t|s>|name <pid>|csvnew|csvadd";;
esac
