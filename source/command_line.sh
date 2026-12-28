#!/system/bin/sh
# adaptune: alat diagnostik. Pemakaian: adaptune status|events|log [n]|mon|selftest|report|apps|fg|unlock|start|stop|restart|set|config|verify|rules|dbreport|pred|doctor|ptime|backup|restore|resetcfg|ignore|rescan|tcpcc|chgprobe|chg|clean|compile|thermal|kdiff|fw|reporttext|about|latency|arch|sound
M=/data/adb/modules/adaptune; D=/data/adb/adaptune; RT=/dev/.adaptune
. "$M/lib/process_utils.sh"
LOGMASK=0; cfg_load "$D/cfg/config"
# samarkan nama paket pada keluaran bila LOGMASK=1
mask() { if [ "$LOGMASK" = 1 ]; then sed -E 's/(Peluncuran: |Dipelajari: |launch=|game=|app: |harmoni: )[A-Za-z0-9_.]+/\1[paket]/g'; else cat; fi; }
build_report() {
      echo "AdapTune report $(date)"
      echo "modul: $(sed -n 's/^version=//p' "$M/module.prop" 2>/dev/null) | integritas: $( [ -x "$M/bin/adaptune-verify" ] && "$M/bin/adaptune-verify" "$M/manifest.sha256" 2>&1 | tail -n 1 || echo n/a)"
      echo "model: $(getprop ro.product.model) | android: $(getprop ro.build.version.release) (API $(getprop ro.build.version.sdk))"
      echo "soc: $(getprop ro.soc.manufacturer) $(getprop ro.soc.model) | platform: $(getprop ro.board.platform) | kernel: $(uname -r)"
      echo "anti-bootloop: gagal=$(cat "$D/bootfail" 2>/dev/null || echo 0) safe=$([ -f "$D/safe" ] && echo ya || echo tidak) lockdown=$([ -f "$D/lockdown" ] && echo ya || echo tidak)"
      [ -x "$M/bin/adaptune-db" ] && { echo "--- db"; "$M/bin/adaptune-db" "$D/adaptune.db" report; }
      echo "--- status (profil, suhu, dsb)"; echo "$$.$(date +%s)" > "$RT/ui" 2>/dev/null; sleep 2; cat "$RT/status" 2>/dev/null | mask
      echo "--- events"; cat "$RT/events" 2>/dev/null | mask
      echo "--- node (backup)"; cat "$D/backup.list" 2>/dev/null
      echo "--- log"; tail -n 200 "$D/log.txt" 2>/dev/null | mask
}
case "$1" in
  status) echo "$$.$(date +%s)" > "$RT/ui" 2>/dev/null; sleep 2; cat "$RT/status" 2>/dev/null || echo "daemon belum jalan";;
  events) cat "$RT/events" 2>/dev/null | mask;;
  log) tail -n "${2:-60}" "$D/log.txt" 2>/dev/null | mask;;
  apps) if [ -x "$M/bin/adaptune-db" ]; then if [ "$LOGMASK" = 1 ]; then "$M/bin/adaptune-db" "$D/adaptune.db" report; else "$M/bin/adaptune-db" "$D/adaptune.db" apps 50; fi; elif [ "$LOGMASK" = 1 ]; then echo "(nama paket disamarkan)"; wc -l < "$D/apps.stat" 2>/dev/null; else cat "$D/apps.stat" 2>/dev/null; fi;;
  dbreport) if [ -x "$M/bin/adaptune-db" ] && "$M/bin/adaptune-db" "$D/adaptune.db" report 2>/dev/null; then :; else echo "tanpa-db"; fi;;
  pred)
    P="$D/pred"; mkdir -p "$P"; pk=$3
    case "$2" in
      add|del|show|reset) case "$pk" in ''|*[!A-Za-z0-9_.]*|[0-9.]*) echo "nama paket tidak valid"; exit 1;; esac;;
    esac
    case "$2" in
      add) fps=${4:-0}; case "$fps" in ''|*[!0-9]*) echo "FPS harus angka"; exit 1;; esac
           { [ "$fps" = 0 ] || { [ "$fps" -ge 20 ] && [ "$fps" -le 240 ]; }; } || { echo "FPS 0 (otomatis) atau 20-240"; exit 1; }
           : > "$P/apps.tmp"; [ -f "$P/apps" ] && while IFS='|' read -r a b; do [ -n "$a" ] && [ "$a" != "$pk" ] && echo "$a|$b" >> "$P/apps.tmp"; done < "$P/apps"
           echo "$pk|$fps" >> "$P/apps.tmp"; mv "$P/apps.tmp" "$P/apps"; dsig -USR1; echo "ok";;
      del) : > "$P/apps.tmp"; [ -f "$P/apps" ] && while IFS='|' read -r a b; do [ -n "$a" ] && [ "$a" != "$pk" ] && echo "$a|$b" >> "$P/apps.tmp"; done < "$P/apps"
           mv "$P/apps.tmp" "$P/apps"; rm -f "$P/$pk.before" "$P/$pk.after"; dsig -USR1; echo "ok";;
      list) cat "$P/apps" 2>/dev/null;;
      reset) rm -f "$P/$pk.before" "$P/$pk.after"; echo "ok";;
      show) fps=$(sed -n "s/^$pk|\([0-9][0-9]*\)$/\1/p" "$P/apps" 2>/dev/null | head -n 1)
            case "$fps" in ''|0|60)   # 0 atau 60 (bawaan lama) = otomatis dari refresh rate layar
              fps=$(dumpsys display 2>/dev/null | sed -n 's/.*renderFrameRate=\([0-9][0-9]*\).*/\1/p' | head -n 1)
              case "$fps" in ''|*[!0-9]*) fps=60;; esac; [ "$fps" -lt 30 ] && fps=60; [ "$fps" -gt 165 ] && fps=60;;
            esac
            echo "target|$fps"
            for md in before after; do [ -f "$P/$pk.$md" ] && while read -r m mn mx av n sm; do echo "$md|$m|$mn|$mx|$av|$n"; done < "$P/$pk.$md"; done;;
      *) echo "adaptune pred add <paket> [fps] | del <paket> | list | show <paket> | reset <paket>";;
    esac;;
  latency)
    # Mengukur seberapa cepat daemon bereaksi saat beban naik mendadak (membebani semua inti ±4 dtk).
    daemon_pid >/dev/null || { echo "daemon tidak berjalan"; exit 1; }
    st() { sed -n "s/^$1=//p" "$RT/status" 2>/dev/null | head -n 1; }
    nowms() { x=$(date +%s%N 2>/dev/null); case "$x" in *N*|'') echo $(( $(date +%s) * 1000 ));; *) echo $((x/1000000));; esac; }
    nc=$(grep -c '^processor' /proc/cpuinfo 2>/dev/null); [ "${nc:-0}" -ge 1 ] || nc=4
    echo "tenang 4 dtk…"; sleep 4
    echo "$$.0" > "$RT/ui"; sleep 1
    e0=$(st es); f0=$(st floor); c0=$(st ceil); w0=$(st wakes); e0=${e0:-0}
    t0=$(nowms); PIDS=""; i=0
    while [ $i -lt "$nc" ]; do ( while :; do :; done ) & PIDS="$PIDS $!"; i=$((i+1)); done
    tes=""; tfl=""; n=0
    while [ $n -lt 160 ]; do
      echo "$$.$n" > "$RT/ui"; sleep 0.05; n=$((n+1)); t=$(nowms)
      e=$(st es); f=$(st floor); cc=$(st ceil)
      [ -z "$tes" ] && [ "${e:-0}" -ge $((e0+15)) ] 2>/dev/null && tes=$((t-t0))
      [ -z "$tfl" ] && { [ "$f" != "$f0" ] || [ "$cc" != "$c0" ]; } && tfl=$((t-t0))
      [ -n "$tes" ] && [ -n "$tfl" ] && break
    done
    kill $PIDS 2>/dev/null; wait 2>/dev/null
    echo "inti: $nc | interval daemon: $(st intv) dtk | wake PSI: $([ "$(st wake)" = 1 ] && echo aktif || echo tidak) (bangun $(( $(st wakes) - ${w0:-0} )) kali)"
    echo "beban terbaca naik   : ${tes:-tidak terdeteksi} ms"
    echo "batas clock berubah  : ${tfl:-tidak berubah} ms";;
  doctor)
    echo "$$.$(date +%s)" > "$RT/ui" 2>/dev/null; sleep 2
    st() { sed -n "s/^$1=//p" "$RT/status" 2>/dev/null | head -n 1; }
    e() { echo "$1|$2|$3"; }
    if dp_=$(daemon_pid); then e ok daemon "pid $dp_"; else e bad daemon "tidak berjalan"; fi
    ts=$(st ts); now=$(date +%s)
    if [ -n "$ts" ] && [ $((now-ts)) -le 30 ]; then e ok fresh "$((now-ts)) dtk"; else e warn fresh "status lama"; fi
    r=$(st root); case "$r" in temporary*) e warn root "$r";; ''|unknown) e warn root "${r:-?}";; *) e ok root "$r";; esac
    e ok selinux "$(getenforce 2>/dev/null || echo ?)"
    if [ -f "$D/lockdown" ]; then e bad safe "lockdown"; elif [ -f "$D/safe" ]; then e warn safe "mode aman"; else e ok safe "normal ($(cat "$D/bootfail" 2>/dev/null || echo 0) gagal boot)"; fi
    [ "$(st integrity)" = 0 ] && e bad integ "berkas berubah/rusak" || e ok integ "OK"
    miss=""; for b in adaptune-db adaptune-verify adaptune-classify lua; do [ -x "$M/bin/$b" ] || miss="$miss $b"; done
    "$M/bin/adaptune-verify" --hash "$M/module.prop" >/dev/null 2>&1; vrc=$?
    if [ -x "$M/bin/adaptune-verify" ] && { [ "$vrc" -eq 126 ] || [ "$vrc" -eq 127 ]; }; then e warn bins "tidak kompatibel dengan arsitektur ini (mode shell)"
    elif [ -z "$miss" ]; then e ok bins "C, C++, Lua lengkap"; else e warn bins "tidak ada:$miss"; fi
    n=$(st nodes); [ "${n:-0}" -gt 0 ] 2>/dev/null && e ok nodes "$n node" || e bad nodes "0 node terdaftar"
    cw=0; for f in /sys/devices/system/cpu/cpufreq/policy*/scaling_max_freq /sys/devices/system/cpu/cpu0/cpufreq/scaling_max_freq; do [ -w "$f" ] && { cw=1; break; }; done
    [ "$cw" = 1 ] && e ok cpuw "bisa ditulis" || e bad cpuw "tidak bisa ditulis"
    g=$(ls /sys/class/devfreq 2>/dev/null | grep -i -m1 'mali\|gpu\|kgsl'); [ -d /sys/class/kgsl/kgsl-3d0 ] && g=kgsl
    [ -n "$g" ] && e ok gpu "$g" || e warn gpu "tidak ditemukan"
    [ -r /proc/pressure/memory ] && e ok psi "tersedia" || e warn psi "tidak tersedia (pakai meminfo)"
    z=0; for f in /sys/class/thermal/thermal_zone*/temp; do [ -r "$f" ] && z=$((z+1)); done
    [ "$z" -gt 0 ] && e ok therm "$z zona" || e warn therm "tidak terbaca"
    sh -n "$D/cfg/config" 2>/dev/null && e ok cfg "valid" || e bad cfg "berkas konfigurasi rusak"
    if [ "$LAUNCH" = 1 ]; then [ "$(st listener)" = 1 ] && e ok listen "aktif" || e warn listen "belum aktif (aktif saat layar menyala)"; fi
    if [ "$(st wake)" = 1 ]; then e ok wake "PSI aktif ($(st sensekind)), $(st wakes)x bangun"; elif [ -x "$M/bin/adaptune-wake" ]; then e warn wake "trigger PSI tidak tersedia (timer biasa)"; else e warn wake "bin/adaptune-wake belum dibuat (opsional)"; fi
    cf=$(st conflict); [ -z "$cf" ] || [ "$cf" = none ] && e ok conflict "tidak ada" || e warn conflict "$cf"
    fk=$(df -k /data 2>/dev/null | tail -n 1 | tr -s ' ' | cut -d' ' -f4); [ "${fk:-0}" -gt 512000 ] 2>/dev/null && e ok space "$((fk/1024)) MB bebas" || e warn space "ruang /data sempit";;
  ptime)
    [ -f "$D/ptime" ] || exit 0
    while IFS== read -r k v; do
      case "$k" in
        performance|fast|balanced|battery) eval "T_$k=$v";;
        pw_performance|pw_fast|pw_balanced|pw_battery) eval "W_${k#pw_}=$v";;
      esac
    done < "$D/ptime"
    for k in performance fast balanced battery; do
      eval "tt=\$T_$k; ww=\$W_$k"; avg=""
      case "$ww" in *:*) s=${ww%:*}; n=${ww#*:}; [ "${n:-0}" -gt 0 ] 2>/dev/null && avg=$((s/n));; esac
      echo "$k|${tt:-0}|$avg"
    done;;
  ignore)
    I="$D/ignore.list"; pk=$3
    case "$2" in
      add|del) case "$pk" in ''|*[!A-Za-z0-9_.]*|[0-9.]*) echo "nama paket tidak valid"; exit 1;; esac;;
    esac
    case "$2" in
      add) : > "$I.tmp"; [ -f "$I" ] && while read -r x; do [ -n "$x" ] && [ "$x" != "$pk" ] && echo "$x" >> "$I.tmp"; done < "$I"; echo "$pk" >> "$I.tmp"; mv "$I.tmp" "$I"; dsig -USR1; echo ok;;
      del) : > "$I.tmp"; [ -f "$I" ] && while read -r x; do [ -n "$x" ] && [ "$x" != "$pk" ] && echo "$x" >> "$I.tmp"; done < "$I"; mv "$I.tmp" "$I"; dsig -USR1; echo ok;;
      list) cat "$I" 2>/dev/null;;
      *) echo "adaptune ignore add|del <paket> | list";;
    esac;;
  rescan) : > "$RT/rescan" 2>/dev/null; dsig -USR1 && echo ok || echo "daemon tidak berjalan";;
  backup)
    tmp="$D/backup.tmp"
    { echo "#ADAPTUNE-BACKUP 1"
      for f in cfg/config ignore.list pred/apps; do [ -f "$D/$f" ] && { echo "##FILE $f"; cat "$D/$f"; echo; }; done
    } > "$tmp"
    for dst in /sdcard/Download /sdcard "$D"; do
      if [ -d "$dst" ] && cp "$tmp" "$dst/AdapTune-backup.txt" 2>/dev/null; then rm -f "$tmp"; echo "$dst/AdapTune-backup.txt"; exit 0; fi
    done
    echo "GAGAL: penyimpanan tidak bisa ditulis"; exit 1;;
  restore)
    src=""; for f in "$2" /sdcard/Download/AdapTune-backup.txt /sdcard/AdapTune-backup.txt "$D/AdapTune-backup.txt"; do [ -n "$f" ] && [ -f "$f" ] && { src=$f; break; }; done
    [ -n "$src" ] || { echo "GAGAL: berkas cadangan tidak ditemukan"; exit 1; }
    head -n 1 "$src" | grep -q '^#ADAPTUNE-BACKUP' || { echo "GAGAL: bukan berkas cadangan AdapTune"; exit 1; }
    W="$D/restore.d"; rm -rf "$W"; mkdir -p "$W"; cur=""; cnt=0
    while IFS= read -r l; do
      case "$l" in
        "##FILE "*) n=${l#\#\#FILE }; case "$n" in cfg/config) cur=config;; ignore.list) cur=ignore.list;; pred/apps) cur=apps;; *) cur="";; esac; [ -n "$cur" ] && : > "$W/$cur";;
        *) [ -n "$cur" ] && echo "$l" >> "$W/$cur";;
      esac
    done < "$src"
    # berkas cadangan ada di penyimpanan yang bisa ditulis aplikasi lain: hanya baris yang cocok pola ketat yang diterima
    # (config di-"source" oleh daemon sebagai root, jadi tidak boleh ada kode di dalamnya)
    grep -E '^[A-Z][A-Z0-9_]*=[A-Za-z0-9_.-]*$' "$W/config" > "$W/config.ok" 2>/dev/null
    [ -s "$W/config.ok" ] && { cp "$D/cfg/config" "$D/cfg/config.prev" 2>/dev/null; cp "$W/config.ok" "$D/cfg/config" && cnt=$((cnt+1)); }
    grep -E '^[A-Za-z][A-Za-z0-9_.]*$' "$W/ignore.list" > "$W/ignore.ok" 2>/dev/null; [ -f "$W/ignore.list" ] && cp "$W/ignore.ok" "$D/ignore.list" && cnt=$((cnt+1))
    grep -E '^[A-Za-z][A-Za-z0-9_.]*\|[0-9]+$' "$W/apps" > "$W/apps.ok" 2>/dev/null; [ -f "$W/apps" ] && { mkdir -p "$D/pred"; cp "$W/apps.ok" "$D/pred/apps" && cnt=$((cnt+1)); }
    rm -rf "$W"; dsig -USR1; echo "ok $cnt berkas dipulihkan dari $src";;
  resetcfg)
    cp "$D/cfg/config" "$D/cfg/config.prev" 2>/dev/null
    printf "SEL=auto\nNOTIFY=1\nLAUNCH=1\nANIM=0\nDEXOPT=0\nRENDER=0\nHARMONY=1\nNEUTRAL=0\nCOOL=0\nCOOLLV=2\nGUARDON=1\nHOTC=42\nLOWB=15\nIDLEM=1\nLOGLEVEL=0\nLOGMASK=0\nLOGBASE=0\nLOGEXP=0\nCHGMODE=0\nNETMODE=1\nNETWIFI=1\nFOCUS=1\nFOCUSDND=0\nQUIET=1\nQUIETFULL=0\nREFCAP=0\nSCANOFF=0\nRESOLVER=0\nJVMLITE=1\nFRAMEADAPT=0\nFRAMETOL=3\nFRAMEFPS=0\nCHGLIMIT=0\nCHGHOT=0\nCHGHOTC=41\nCLEANAUTO=0\n" > "$D/cfg/config" && { dsig -USR1; echo "ok (cadangan lama: cfg/config.prev)"; } || echo "GAGAL";;
  about)
    echo "version|$(sed -n 's/^version=//p' "$M/module.prop")"; echo "code|$(sed -n 's/^versionCode=//p' "$M/module.prop")"
    echo "model|$(getprop ro.product.model)"; echo "android|$(getprop ro.build.version.release) (API $(getprop ro.build.version.sdk))"; echo "kernel|$(uname -r)"
    . "$M/lib/native_binaries.sh"; b=""; for x in $NATIVE_ALL; do [ -x "$M/bin/$x" ] && b="$b $x"; done; echo "bins|${b:-tidak ada}"
    . "$M/lib/architecture.sh"; echo "arch|$(dev_arch)"; echo "binarch|$(elf_arch "$M/bin/lua")"
    [ -f "$M/assets/resolver.jar" ] && echo "resolver|ada" || echo "resolver|tidak ada";;
  arch)
    . "$M/lib/architecture.sh"; DA=$(dev_arch); echo "perangkat|$DA|$(getprop ro.product.cpu.abilist)"
    . "$M/lib/native_binaries.sh"
    for x in $NATIVE_ALL; do
      [ -f "$M/bin/$x" ] || { echo "$x|tidak ada|-"; continue; }
      a=$(elf_arch "$M/bin/$x"); arch_ok "$DA" "$a" && ok=cocok || ok=TIDAK_COCOK; echo "$x|$a|$ok"
    done;;
  sound)
    # Menu Suara: hanya kunci daftar putih; nilai divalidasi; nilai asli disimpan sekali untuk "reset".
    SC="$D/sound.cfg"; SO="$D/sound.orig"; SJ="$M/assets/soundfx.jar"; SF="$RT/sfx.status"; SP="$D/sfx.pid"
    SDEF='VOL_MEDIA|vol:3|0|30
VOL_RING|vol:2|0|30
VOL_NOTIF|vol:5|0|30
VOL_ALARM|vol:4|0|30
VOL_CALL|vol:0|0|30
VOL_SYSTEM|vol:1|0|30
SND_BAL|bal|-100|100
SND_MONO|sys:master_mono|0|1
SND_TOUCH|sys:sound_effects_enabled|0|1
SND_DIAL|sys:dtmf_tone|0|1
SND_LOCK|sys:lockscreen_sounds_enabled|0|1
SND_CHARGE|glob:charging_sounds_enabled|0|1
SND_HAPTIC|sys:haptic_feedback_enabled|0|1
SND_VIBRING|sys:vibrate_when_ringing|0|1
VIB_NOTIF|sys:notification_vibration_intensity|0|3
VIB_HAPTIC|sys:haptic_feedback_intensity|0|3
VIB_RING|sys:ring_vibration_intensity|0|3
VIB_MEDIA|sys:media_vibration_intensity|0|3
SAFE_VOL|safe|0|1
BT_ABSVOL|prop:persist.bluetooth.disableabsvol|0|1
EQ_ON|eng|0|1
EQ_B1|eng|-1500|1500
EQ_B2|eng|-1500|1500
EQ_B3|eng|-1500|1500
EQ_B4|eng|-1500|1500
EQ_B5|eng|-1500|1500
FX_BASS|eng|0|1000
FX_VIRT|eng|0|1000
FX_LOUD|eng|0|1500'
    sdef() { printf '%s\n' "$SDEF" | while IFS='|' read -r k t a b; do [ "$k" = "$1" ] && { echo "$t|$a|$b"; break; }; done; }
    vget() { # stream -> "cur max" atau kosong
      o=$(cmd media_session volume --stream "$1" --get 2>/dev/null); case "$o" in *[0-9]*) ;; *) o=$(media volume --stream "$1" --get 2>/dev/null);; esac
      r_=$(printf '%s\n' "$o" | sed -n 's/.*volume is \([0-9][0-9]*\) in range \[[0-9]*\.\.\([0-9][0-9]*\)\].*/\1 \2/p' | head -n 1)
      [ -n "$r_" ] && { echo "$r_"; return 0; }
      set -- $(printf '%s' "$o" | tr -c '0-9\n' ' ' | tr -s ' '); [ -n "$1" ] && [ -n "$3" ] && echo "$1 $3"; }
    cur() { # kunci -> nilai saat ini atau ?
      s=$(sdef "$1"); t=${s%%|*}
      case "$t" in
        vol:*) r=$(vget "${t#vol:}"); [ -n "$r" ] && echo "${r%% *}" || echo "?";;
        bal) v=$(settings get system master_balance 2>/dev/null); case "$v" in null|''|*[!0-9.-]*) echo 0;; *)
               ng=""; case "$v" in -*) ng=-; v=${v#-};; esac
               ip=${v%%.*}; fp=${v#*.}; [ "$fp" = "$v" ] && fp=0; fp=${fp}00; fp=${fp%${fp#??}}
               [ -n "$ip" ] || ip=0; fp=${fp#0}; [ -n "$fp" ] || fp=0
               n=$((ip*100+fp)); [ "$n" -gt 100 ] && n=100; [ "$n" -eq 0 ] && ng=""; echo "$ng$n";; esac;;
        sys:*) v=$(settings get system "${t#sys:}" 2>/dev/null); case "$v" in null|'') echo "?";; *) echo "$v";; esac;;
        glob:*) v=$(settings get global "${t#glob:}" 2>/dev/null); case "$v" in null|'') echo "?";; *) echo "$v";; esac;;
        prop:*) v=$(getprop "${t#prop:}"); [ "$v" = true ] && echo 1 || echo 0;;
        safe) v=$(settings get global audio_safe_volume_state 2>/dev/null); [ "$v" = 1 ] && echo 1 || echo 0;;
        eng) v=$(sed -n "s/^$1=//p" "$SC" 2>/dev/null | tail -n 1); echo "${v:-0}";;
      esac; }
    delv() { # nilai asli tidak ada -> hapus kunci agar kembali ke bawaan sistem
      s=$(sdef "$1"); t=${s%%|*}
      case "$t" in sys:*) settings delete system "${t#sys:}" >/dev/null 2>&1;; glob:*) settings delete global "${t#glob:}" >/dev/null 2>&1;; esac; }
    putv() { # kunci nilai -> menerapkan
      s=$(sdef "$1"); t=${s%%|*}
      case "$t" in
        vol:*) cmd media_session volume --stream "${t#vol:}" --set "$2" >/dev/null 2>&1 || media volume --stream "${t#vol:}" --set "$2" >/dev/null 2>&1;;
        bal) n=$2; ng=""; [ "$n" -lt 0 ] && { ng=-; n=$((0-n)); }
             if [ "$n" -ge 100 ]; then b=${ng}1.0; else b=$(printf '%s0.%02d' "$ng" "$n"); fi
             settings put system master_balance "$b" >/dev/null 2>&1;;
        sys:*) settings put system "${t#sys:}" "$2" >/dev/null 2>&1;;
        glob:*) settings put global "${t#glob:}" "$2" >/dev/null 2>&1;;
        prop:*) [ "$2" = 1 ] && setprop "${t#prop:}" true || setprop "${t#prop:}" false;;
        safe) if [ "$2" = 1 ]; then settings put global audio_safe_volume_state 1 >/dev/null 2>&1; setprop audio.safemedia.bypass true; else settings put global audio_safe_volume_state 3 >/dev/null 2>&1; setprop audio.safemedia.bypass false; fi;;
        eng) ;;
      esac; }
    setcfg() { : > "$SC.tmp"; [ -f "$SC" ] && while IFS= read -r l; do [ "${l%%=*}" != "$1" ] && echo "$l" >> "$SC.tmp"; done < "$SC"; echo "$1=$2" >> "$SC.tmp"; mv "$SC.tmp" "$SC"; }
    dset() { # kunci nilai -> validasi, simpan nilai asli sekali, terapkan, simpan ke sound.cfg
      k=$1; v=$2; s=$(sdef "$k"); [ -n "$s" ] || { echo "kunci tidak dikenal: $k"; return 1; }
      case "$v" in ''|*[!0-9-]*|-|*-*[0-9]*-*) echo "nilai harus bilangan bulat"; return 1;; esac
      r=${s#*|}; mn=${r%%|*}; mx=${r#*|}
      t=${s%%|*}; if [ "${t%%:*}" = vol ]; then z=$(vget "${t#vol:}"); [ -n "$z" ] && mx=${z##* }; fi
      [ "$v" -ge "$mn" ] 2>/dev/null && [ "$v" -le "$mx" ] 2>/dev/null || { echo "di luar rentang ($mn..$mx)"; return 1; }
      if [ "$t" != eng ] && ! grep -q "^$k=" "$SO" 2>/dev/null; then o=$(cur "$k"); echo "$k=$o" >> "$SO"; fi
      putv "$k" "$v"; setcfg "$k" "$v"; return 0; }
    case "$2" in
      list) printf '%s\n' "$SDEF" | while IFS='|' read -r k t a b; do
              case "$t" in vol:*) r=$(vget "${t#vol:}"); echo "$k|${r%% *}|0|${r##* }";; *) echo "$k|$(cur "$k")|$a|$b";; esac; done;;
      get) cur "$3";;
      set) dset "$3" "$4" && echo ok;;
      setm) shift 2; ok=0; for kv in "$@"; do dset "${kv%%=*}" "${kv#*=}" && ok=$((ok+1)) || exit 1; done; echo "ok $ok";;
      apply) # dipanggil saat boot: terapkan ulang (properti non-persist hilang saat reboot)
        [ -f "$SC" ] || exit 0
        while IFS='=' read -r k v; do [ -n "$k" ] && putv "$k" "$v"; done < "$SC"
        [ "$(sed -n 's/^EQ_ON=//p' "$SC" | tail -n 1)" = 1 ] && sh "$M/lib/command_line.sh" sound start >/dev/null 2>&1; echo ok;;
      reset)
        sh "$M/lib/command_line.sh" sound stop >/dev/null 2>&1
        [ -f "$SO" ] && while IFS='=' read -r k v; do case "$v" in '?'|'') delv "$k";; *) putv "$k" "$v";; esac; done < "$SO"
        rm -f "$SC" "$SO"; echo "ok";;
      start)
        [ -f "$SJ" ] || { echo "GAGAL: soundfx.jar belum dibuat (jalankan add-extras.sh)"; exit 1; }
        [ -f "$SP" ] && kill -0 "$(cat "$SP")" 2>/dev/null && { echo "sudah berjalan"; exit 0; }
        rm -f "$D/sound.stop"; [ -f "$SC" ] || : > "$SC"
        sfx_go() { ( app_process $1 -Djava.class.path="$SJ" /system/bin SoundFx "$SC" "$SF" "$D/sound.stop" >/dev/null 2>&1 & echo $! > "$SP" ); sleep 2; kill -0 "$(cat "$SP" 2>/dev/null)" 2>/dev/null; }
        # hemat RAM: heap dibatasi dan JIT dimatikan (mesin ini kecil); bila VM menolak opsi, diulang tanpa opsi (fungsi tetap sama)
        if [ "${JVMLITE:-1}" != 0 ] && sfx_go "-Xmx32m -Xusejit:false"; then echo "ok"
        elif sfx_go ""; then echo "ok"
        else echo "GAGAL: mesin tidak berjalan (lihat $SF)"; fi;;
      stop) : > "$D/sound.stop"; [ -f "$SP" ] && kill "$(cat "$SP")" 2>/dev/null; rm -f "$SP"; echo "ok";;
      status) [ -f "$SP" ] && kill -0 "$(cat "$SP")" 2>/dev/null && echo "engine|jalan" || echo "engine|berhenti"
              [ -f "$SJ" ] && echo "jar|ada" || echo "jar|tidak ada"
              cat "$SF" 2>/dev/null | while IFS= read -r l; do echo "fx|$l"; done;;
      probe)
        echo "dev|$(dumpsys audio 2>/dev/null | grep -i -m1 'Devices:\|Current device\|mCurrentDevice' | tr -s ' ' | cut -c1-90)"
        echo "dolby|$(pm list packages 2>/dev/null | grep -i 'dolby' | cut -d: -f2 | tr '\n' ' ')"
        echo "fx|$(dumpsys media.audio_flinger 2>/dev/null | grep -i -o 'dolby[a-z ]*\|equalizer\|bass[ _]boost\|virtualizer\|loudness[ _]enhancer\|viper[a-z0-9]*\|dynamics[ _]processing' | sort -u | tr '\n' ',' | cut -c1-120)"
        echo "ver|$(getprop ro.build.version.sdk)";;
      openfx) am start -a android.media.action.DISPLAY_AUDIO_EFFECT_CONTROL_PANEL --ei android.media.extra.AUDIO_SESSION 0 --es android.media.extra.PACKAGE_NAME com.android.settings --ei android.media.extra.CONTENT_TYPE 0 2>&1 | tail -n 2;;
      opendolby)
        p=$(pm list packages 2>/dev/null | grep -i 'dolby' | cut -d: -f2 | head -n 1)
        if [ -n "$p" ]; then monkey -p "$p" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1 && echo "ok $p" || echo "GAGAL membuka $p"
        else am start -a android.settings.SOUND_SETTINGS >/dev/null 2>&1; echo "tidak ada aplikasi Dolby; membuka pengaturan suara sistem"; fi;;
      *) echo "adaptune sound list|get K|set K V|setm K=V ...|apply|reset|start|stop|status|probe|openfx|opendolby";;
    esac;;
  verify) if [ -x "$M/bin/adaptune-verify" ] && [ -f "$M/manifest.sha256" ]; then "$M/bin/adaptune-verify" "$M/manifest.sha256"; else echo "tidak ada manifest/adaptune-verify (ZIP dasar, bukan -full)"; fi;;
  rules) echo "$D/rules.lua"; [ -x "$M/bin/lua" ] && echo "lua: ada" || echo "lua: tidak ada (butuh ZIP -full)"; cat "$D/rules.lua" 2>/dev/null;;
  start)
    if dp_=$(daemon_pid); then echo "daemon sudah jalan (pid $dp_)"; exit 0; fi
    [ "$(id -u)" = 0 ] || { echo "butuh root: jalankan lewat su"; exit 1; }
    ADAPTUNE_MANUAL=1 nohup sh "$M/service.sh" >/dev/null 2>&1 &
    echo "daemon dimulai (start manual: tanpa perlindungan boot)";;
  stop)
    if dp_=$(daemon_pid); then kill "$dp_"; i_=0; while [ "$i_" -lt 10 ] && daemon_pid >/dev/null; do sleep 0.5; i_=$((i_+1)); done; echo "daemon dihentikan, nilai asli dipulihkan"; else echo "daemon tidak jalan"; fi;;
  restart) sh "$M/lib/command_line.sh" stop; sh "$M/lib/command_line.sh" start;;
  config) cat "$D/cfg/config" 2>/dev/null;;
  compat) . "$M/lib/compatibility.sh"; compat_report;;
  probe) . "$M/lib/compatibility.sh"; . "$M/lib/device_probe.sh"; probe_run "$2";;
  self) c_=$(sed -n 's/^selfcpu=//p' "$RT/status" 2>/dev/null); r_=$(sed -n 's/^selfrss=//p' "$RT/status" 2>/dev/null); c_=${c_:-0}; echo "CPU daemon: $((c_/10)).$((c_%10)) %  RSS: ${r_:-0} KB";;
  focus)
    . "$M/lib/focus_mode.sh"; FL="$D/focus.list"
    case "$2" in
      add) focus_blocked "$3" && { echo "paket ditolak (tidak valid atau penting bagi sistem): $3"; exit 1; }
        touch "$FL"; grep -qxF "$3" "$FL" || echo "$3" >> "$FL"; echo "ditambahkan: $3";;
      del) [ -f "$FL" ] && { grep -vxF "$3" "$FL" > "$FL.tmp"; mv "$FL.tmp" "$FL"; }; echo "dihapus: $3";;
      list|"") [ -s "$FL" ] && cat "$FL" || echo "(kosong)"; grep -E "^(FOCUS|FOCUSDND)=" "$D/cfg/config" 2>/dev/null;;
      *) echo "pemakaian: adaptune focus add|del <paket> | list";;
    esac;;
  net) grep -E "^(net|netact|wifill)=" "$RT/status" 2>/dev/null; grep -E "^(NETMODE|NETWIFI)=" "$D/cfg/config" 2>/dev/null;;
  set)
    # adaptune set KUNCI NILAI  (pengganti WebUI, mis. untuk root sementara)
    case "$2" in HARMONY|NEUTRAL|COOL|COOLLV|GUARDON|HOTC|LOWB|IDLEM|LOGLEVEL|LOGMASK|NOTIFY|LAUNCH|ANIM|DEXOPT|RENDER|CHGMODE|NETMODE|NETWIFI|FOCUS|FOCUSDND|QUIET|QUIETFULL|REFCAP|SCANOFF|RESOLVER|JVMLITE|FRAMEADAPT|FRAMETOL|FRAMEFPS|CHGLIMIT|CHGHOT|CHGHOTC|CLEANAUTO) ;; *) echo "kunci tidak dikenal: $2"; exit 1;; esac
    case "$3" in ''|*[!0-9]*) echo "nilai harus angka"; exit 1;; esac
    case "$2" in NETMODE|NETWIFI|FOCUS|FOCUSDND|QUIET|QUIETFULL|REFCAP|SCANOFF|RESOLVER|JVMLITE|FRAMEADAPT|CHGHOT|CLEANAUTO) [ "$3" -gt 1 ] && { echo "$2 harus 0 atau 1"; exit 1; };; esac
    [ "$2" = FRAMETOL ] && { [ "$3" -ge 1 ] && [ "$3" -le 10 ] || { echo "FRAMETOL harus 1 sampai 10"; exit 1; }; }
    if [ "$2" = CHGLIMIT ]; then [ "$3" -eq 0 ] || { [ "$3" -ge 50 ] && [ "$3" -le 100 ]; } || { echo "CHGLIMIT harus 0 (mati) atau 50 sampai 100"; exit 1; }; fi
    [ "$2" = CHGHOTC ] && { [ "$3" -ge 36 ] && [ "$3" -le 50 ] || { echo "CHGHOTC harus 36 sampai 50"; exit 1; }; }
    [ "$2" = FRAMEFPS ] && [ "$3" -gt 240 ] && { echo "FRAMEFPS harus 0 (otomatis) sampai 240"; exit 1; }
    [ "$2" = CHGMODE ] && [ "$3" -gt 2 ] && { echo "CHGMODE harus 0, 1, atau 2"; exit 1; }
    mkdir -p "$D/cfg"; touch "$D/cfg/config"
    if grep -q "^$2=" "$D/cfg/config"; then sed -i "s/^$2=.*/$2=$3/" "$D/cfg/config"; else echo "$2=$3" >> "$D/cfg/config"; fi
    dsig -USR1
    echo "$2=$3";;
  unlock) rm -f "$D/lockdown" "$D/safe" "$D/bootfail"; echo "kunci dibuka; reboot untuk mengaktifkan tuning";;
  sense)
    if [ -x "$M/bin/adaptune-sense" ]; then "$M/bin/adaptune-sense" --probe; else echo "bin/adaptune-sense belum ada (opsional; bangun dengan build-rust.sh)"; fi;;
  fg) J="$D/resolver.jar"; if [ -f "$J" ]; then app_process -Djava.class.path="$J" /system/bin Resolver 2>&1; else echo "resolver.jar belum ada di $D (lihat resolver/README.txt)"; fi;;
  selftest)
    echo "== AdapTune selftest =="
    [ "$(id -u)" = 0 ] && echo "root: OK" || echo "root: TIDAK (jalankan lewat su)"
    dp_=$(daemon_pid) && echo "daemon: JALAN (pid $dp_)" || echo "daemon: MATI"
    echo "node terdaftar (backup): $(grep -c . "$D/backup.list" 2>/dev/null || echo 0)"
    for p in /proc/sys/vm/swappiness /proc/sys/kernel/sched_latency_ns /proc/pressure/cpu /sys/class/kgsl/kgsl-3d0/devfreq /dev/cpuctl/top-app/cpu.uclamp.min; do
      [ -e "$p" ] && echo "ada   : $p" || echo "tidak : $p"
    done
    echo "scheduler I/O: $(for b in /sys/block/*/queue/scheduler; do cat "$b"; break; done 2>/dev/null)"
    echo "inotifyd: $(command -v inotifyd >/dev/null 2>&1 && echo ada || echo tidak)"
    ;;
  report)
    tmp="$D/report.tmp"; build_report > "$tmp" 2>/dev/null
    [ -s "$tmp" ] || { echo "GAGAL: tidak bisa membuat laporan"; exit 1; }
    for dst in /sdcard/Download /sdcard "$D"; do
      if [ -d "$dst" ] && cp "$tmp" "$dst/AdapTune-report.txt" 2>/dev/null; then rm -f "$tmp"; echo "$dst/AdapTune-report.txt"; exit 0; fi
    done
    echo "GAGAL: penyimpanan tidak bisa ditulis (laporan ada di $tmp)"; exit 1;;
  clean) . "$M/lib/maintenance.sh"; case "$2" in all) mt_clean all;; ''|logs) mt_clean logs;; *) echo "adaptune clean [logs|all]   (logs = log crash lama; all = juga cache aplikasi)";; esac;;
  compile) . "$M/lib/maintenance.sh"
    case "$2" in
      status) if [ -f "$RT/compile.state" ]; then cat "$RT/compile.state"; else echo "belum pernah"; fi;;
      fg) . "$M/lib/frame_source.sh"; fs_fg; if [ "$FS_FG" = - ]; then echo "GAGAL: aplikasi di depan tidak diketahui"; exit 1; fi; mt_compile "$FS_FG" "$3";;
      '') echo "adaptune compile <paket>|fg|all [speed-profile|speed|quicken|verify]   |   adaptune compile status";;
      *) mt_compile "$2" "$3";;
    esac;;
  thermal) . "$M/lib/maintenance.sh"; mt_thermal;;
  kdiff) . "$M/lib/maintenance.sh"; BKP="$D/backup.list"; mt_kdiff;;
  fw) . "$M/lib/app_firewall.sh"; DATA=$D; FW_LIST="$D/fw.list"; mkdir -p "$D"
    case "$2" in
      add|del) pk=$3
        case "$pk" in ''|*[!A-Za-z0-9_.]*|[0-9.]*) echo "GAGAL: nama paket tidak valid"; exit 1;; esac
        if [ "$2" = add ]; then
          fw_uid "$pk"; [ -n "$FW_UID" ] || { echo "GAGAL: paket tidak ditemukan"; exit 1; }
          [ "$FW_UID" -ge 10000 ] || { echo "GAGAL: aplikasi sistem tidak boleh diblokir"; exit 1; }
          touch "$FW_LIST"; grep -qxF "$pk" "$FW_LIST" || echo "$pk" >> "$FW_LIST"
        else
          : > "$FW_LIST.tmp"; [ -f "$FW_LIST" ] && while IFS= read -r l; do [ -n "$l" ] && [ "$l" != "$pk" ] && echo "$l" >> "$FW_LIST.tmp"; done < "$FW_LIST"
          mv "$FW_LIST.tmp" "$FW_LIST"
        fi
        r=$(fw_apply); echo "$2 $pk: $r";;
      apply) fw_apply;;
      clear) : > "$FW_LIST"; fw_clear; echo "ok (semua aturan dilepas)";;
      list) [ -s "$FW_LIST" ] && while IFS= read -r l; do fw_uid "$l"; echo "$l|${FW_UID:-?}"; done < "$FW_LIST";;
      status) if fw_have; then c=$(iptables -w 2 -S adaptune_fw 2>/dev/null | grep -c -- '-A adaptune_fw'); echo "iptables ada; aturan aktif: $c"; else echo "iptables tidak ada"; fi;;
      *) echo "adaptune fw add <paket> | del <paket> | list | apply | clear | status";;
    esac;;
  tcpcc) # adaptune tcpcc [nama|auto] : tanpa argumen menampilkan algoritma aktif, pilihan, dan yang diatur modul
    cur=""; av=""; { read -r cur < /proc/sys/net/ipv4/tcp_congestion_control; read -r av < /proc/sys/net/ipv4/tcp_available_congestion_control; } 2>/dev/null
    if [ -n "$2" ]; then
      want=$2; [ "$want" = auto ] && want=""
      case "$want" in *[!a-z0-9_]*) echo "GAGAL: nama tidak valid"; exit 1;; esac
      [ -z "$want" ] || case " $av " in *" $want "*) ;; *) echo "GAGAL: kernel tidak menyediakan $want (tersedia: $av)"; exit 1;; esac
      mkdir -p "$D/cfg"; touch "$D/cfg/config"
      if grep -q "^TCPCC=" "$D/cfg/config"; then sed -i "s/^TCPCC=.*/TCPCC=$want/" "$D/cfg/config"; else echo "TCPCC=$want" >> "$D/cfg/config"; fi
      dsig -USR1; echo "TCPCC=${want:-auto}"; exit 0
    fi
    set=""; [ -f "$D/cfg/config" ] && set=$(sed -n 's/^TCPCC=//p' "$D/cfg/config" | head -n 1)
    echo "CUR|$cur"; echo "SET|$set"; echo "AV|$av";;
  chgprobe) # baca-saja: node pengisian yang dikenali modul di perangkat ini
    PS=/sys/class/power_supply/battery
    for n in input_suspend charging_enabled battery_charging_enabled batt_slate_mode; do
      if [ -e "$PS/$n" ]; then v=""; { read -r v < "$PS/$n"; } 2>/dev/null; w=tidak-bisa-ditulis; [ -w "$PS/$n" ] && w=bisa-ditulis; echo "ADA $n nilai=$v $w"; else echo "TIDAK $n"; fi
    done
    for f in "$PS/status" "$PS/capacity" "$PS/temp"; do v=""; { read -r v < "$f"; } 2>/dev/null; echo "BACA ${f##*/}=$v"; done
    for f in /sys/class/power_supply/*/online; do [ -f "$f" ] || continue; v=""; { read -r v < "$f"; } 2>/dev/null; n=${f%/online}; echo "ONLINE ${n##*/}=$v"; done;;
  chg) # uji manual: adaptune chg pause | resume
    DATA=$D; LOC_ID=1; event() { :; }; . "$M/lib/charge_control.sh"
    case "$2" in
      pause) CAP=0; BTEMP=0; CHGLIMIT=0; if chg_pause manual; then echo "dijeda via $CHG_NODE (jalankan: adaptune chg resume)"; else echo "GAGAL: tidak ada node pengisian yang bisa dipastikan ($CHG_ST)"; fi;;
      resume) chg_restore; echo "dilanjutkan";;
      *) echo "adaptune chg pause|resume   (uji manual; lihat juga: adaptune chgprobe)";;
    esac;;
  reporttext) build_report 2>/dev/null;;
  mon) shift; sh "$M/lib/realtime_monitor.sh" "$@";;
  mem) sh "$M/lib/realtime_monitor.sh" mem;;
  *) echo "adaptune status|events|log [n]|selftest|report|apps|fg|unlock|start|stop|restart|set|config|verify|rules|dbreport|pred|doctor|ptime|backup|restore|resetcfg|ignore|rescan|tcpcc|chgprobe|chg|clean|compile|thermal|kdiff|fw|reporttext|about|latency";;
esac
