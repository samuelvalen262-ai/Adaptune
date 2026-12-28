#!/system/bin/sh
MODDIR=${0%/*}
[ -n "$ADAPTUNE_MANUAL" ] || sh "$MODDIR/lib/bindmount/boot_mount.sh" &
for f in common module_description environment_detection harmony_mode vendor_tweaks load_prediction profile_selection app_learning app_prediction ignore_list_and_stats cpu_tuning kernel_tuning load_curves gpu_and_thermal advanced_options notifications app_launch_listener network_tuning focus_mode quiet_mode process_utils power_saving self_monitor compatibility frame_source frame_adaptive charge_control; do . "$MODDIR/lib/$f.sh"; done

while [ "$(getprop sys.boot_completed)" != "1" ]; do sleep 2; done
SAFE=0; LOCKDOWN=0; [ -f "$DATA/safe" ] && SAFE=1; [ -f "$DATA/lockdown" ] && { SAFE=1; LOCKDOWN=1; }
rm -f "$DATA/booting" "$DATA/bootfail" "$DATA/safe"
# perlindungan boot hanya berlaku bila modul dimuat manajer saat boot (post-fs-data berjalan pada boot ini)
read -r BID 2>/dev/null < /proc/sys/kernel/random/boot_id; read -r PBID 2>/dev/null < "$DATA/bootid"
[ -n "$BID" ] && [ "$BID" = "$PBID" ] && BOOTGUARD=1 || BOOTGUARD=0
if [ "$SAFE" = 1 ]; then
  [ -f "$CFG/config" ] && sed -i 's/^RENDER=.*/RENDER=0/' "$CFG/config"
  logc "mode aman: tuning dilewati boot ini (RENDER dimatikan); bind mount tetap jalan lockdown=$LOCKDOWN"
  ACT=safe; MSG="🛡️ Mode aman: tuning dilewati"; HARMONY=0; evt c "$MSG"; set_desc safe; notify "AdapTune 🛡️" "$MSG"; write_status
  exit 0
fi
# Kompatibilitas ketat: hanya Android 9-17 (API 28-37). Lebih lama: tuning tidak dijalankan. Lebih baru: berjalan, semua node tetap divalidasi sebelum ditulis.
case "$(compat_api)" in
  old) logc "Android terlalu lama (API $SDK): modul mendukung Android 9-17; tuning tidak dijalankan"; ACT=safe; MSG="⛔ Android API $SDK tidak didukung (Android 9-17)"; evt c "$MSG"; set_desc safe; write_status; exit 0;;
  new) logc "Android lebih baru dari yang diuji (API $SDK > $COMPAT_MAX): tetap berjalan"; evt w "⚠️ Android API $SDK lebih baru dari yang diuji (maks API $COMPAT_MAX). Modul tetap berjalan; semua node divalidasi sebelum ditulis.";;
esac
# Binary native (C/C++/Lua) dibuat untuk arm64. Bila tidak bisa dijalankan (arsitektur beda, rc 126/127), pakai jalur shell biasa
# dan jangan salah menganggap berkas rusak.
. "$MODDIR/lib/native_binaries.sh"; native_scan "$MODDIR"
[ -n "$OPTBAD" ] && evt w "⚠️ Komponen opsional dilewati (arsitektur tidak cocok):$OPTBAD"
if [ -n "$ARCHBAD" ]; then logc "arsitektur tidak cocok: perangkat=$DEVARCH, binary:$ARCHBAD"; evt w "⚠️ Arsitektur binary tidak cocok dengan perangkat ($DEVARCH):$ARCHBAD. Mode shell dipakai."; fi
if [ "$BINOK" = 1 ] && [ -x "$MODDIR/bin/adaptune-verify" ]; then
  "$MODDIR/bin/adaptune-verify" --hash "$MODDIR/module.prop" >/dev/null 2>&1; rc_=$?
  { [ "$rc_" -eq 126 ] || [ "$rc_" -eq 127 ]; } && BINOK=0
fi
if [ "$BINOK" = 0 ]; then
  DBBIN=""; CLSBIN=""; LUABIN=""
  logc "binary native tidak bisa dijalankan di arsitektur ini: memakai mode shell (SQLite, C++, Lua, PSI dinonaktifkan)"
fi
NATMISS=""
for b_ in $NATIVE_REQ; do { [ "$BINOK" = 1 ] && [ -x "$MODDIR/bin/$b_" ]; } || NATMISS="$NATMISS $b_"; done
SHELLMODE=0; [ -n "$NATMISS" ] && SHELLMODE=1
INTEG=1
if [ "$BINOK" = 1 ] && [ -x "$MODDIR/bin/adaptune-verify" ] && [ -f "$MODDIR/manifest.sha256" ]; then
  "$MODDIR/bin/adaptune-verify" "$MODDIR/manifest.sha256" >/dev/null 2>&1 || INTEG=0
fi
if [ "$INTEG" = 0 ]; then
  logc "integritas gagal: berkas modul rusak atau berubah (jalankan: adaptune verify)"
  ACT=safe; MSG="🛡️ Berkas modul rusak/berubah: tuning dilewati"; HARMONY=0; evt c "$MSG"; set_desc safe; notify "AdapTune 🛡️" "$MSG"; write_status
  exit 0
fi
[ -n "$ADAPTUNE_MANUAL" ] || sleep 20

SEL=auto; NOTIFY=1; LAUNCH=1; ANIM=0; DEXOPT=0; RENDER=0; HARMONY=1
NEUTRAL=0; COOL=0; COOLLV=2; GUARDON=1; HOTC=42; LOWB=15; IDLEM=1; LOGLEVEL=0; LOGMASK=0; LOGEXP=0; LOGBASE=0; CHGMODE=0; NETMODE=1; NETWIFI=1; FOCUS=1; FOCUSDND=0; QUIET=1; QUIETFULL=0; REFCAP=0; SCANOFF=0; RESOLVER=0; JVMLITE=1; FRAMEADAPT=0; FRAMETOL=3; FRAMEFPS=0; CHGLIMIT=0; CHGHOT=0; CHGHOTC=41; CLEANAUTO=0; TCPCC=""; PLUG=0; UNPLUG=1; PLUGSRC=""; LASTPLUG=""; HOTE=42; LOWW=0; MSGTS=""; NEU=0
cfg_load "$CFG/config"
cfg_sanitize
SEL=auto
TIER=$(detect_tier); SOC=$(detect_soc); ROOT=$(detect_root)
[ "$BOOTGUARD" = 0 ] && ROOT="temporary($ROOT)"
CONF=$(detect_conflicts | tr '\n' ',')
case "$(getprop persist.sys.locale)$(getprop ro.product.locale)" in id*|*id-ID*|*in-ID*) LOC_ID=1;; *) LOC_ID=0;; esac
ACT=init; PSINCE=$(date +%H:%M:%S); GAME=""; LAUNCHPKG=""; REASON=""; GUARD=""; LISTEN=0
FL=0; CE=100; RA=0; INTV=1; CAP=0; CHG=""; BTEMP=0; BOOSTN=0; SCR=1; BL=""; DEC=35; FGPKG=""; HEAVYC=0; GRACE=0; MSG=""; DEC=30; GFL=0; GCE=100; BFL=0; IOPEND=0; IOW=0; LASTSC=""; LASTG=""; LASTT=""
: > "$EVENTS"
logc "=== start | tier=$TIER soc=$SOC root=$ROOT sdk=$SDK bootguard=$BOOTGUARD"
[ "$BOOTGUARD" = 0 ] && event "⚠️ Perlindungan boot nonaktif: modul tidak dimuat saat boot (root sementara atau start manual)"
event "🚀 Modul aktif (soc=$SOC, root=$ROOT, tier=$TIER)"
if [ "$SHELLMODE" = 1 ]; then
  if [ "$LOC_ID" = 1 ]; then SH_T="ℹ️ Berjalan dalam mode shell: sebagian binary (C/C++/Lua) belum lengkap atau tidak kompatibel di perangkat ini. Modul masih beta; fitur inti tetap berfungsi."
  else SH_T="ℹ️ Running in shell mode: some binaries (C/C++/Lua) are missing or incompatible on this device. The module is still beta; core features keep working."; fi
  evt w "$SH_T"; logc "mode shell: binary hilang/tidak kompatibel:$NATMISS"; notify "AdapTune" "$SH_T"
fi

if [ "$TIER" != "2" ]; then
  ACT=none; read_guard; write_status
  set_desc noroot; evt c "🚫 Tanpa root: tweak sysfs dilewati"; exit 0
fi
if [ -n "$CONF" ]; then
  if [ "$HARMONY" != 1 ]; then
    if [ "$LOC_ID" = 1 ]; then evt r "⚠️ Modul lain terdeteksi: ${CONF%,}. Disarankan aktifkan Mode Harmoni agar pengaturan tidak saling menimpa."; else evt r "⚠️ Other module detected: ${CONF%,}. Enabling Harmony Mode is recommended so settings do not overwrite each other."; fi
  else
    if [ "$LOC_ID" = 1 ]; then event "🤝 Mode Harmoni aktif berdampingan dengan: ${CONF%,}"; else event "🤝 Harmony Mode active alongside: ${CONF%,}"; fi
  fi
fi

# satu daemon saja: bila instance lain yang sah masih hidup, keluar (mencegah pencatatan nilai asli ganda)
_op=$(daemon_pid) && [ "$_op" != "$$" ] && { logc "daemon sudah berjalan (pid $_op): instance ini berhenti"; exit 0; }
echo $$ > "$DATA/pid"
[ -f "$DATA/overlay.cfg" ] && grep -q '^OVL_ON=1' "$DATA/overlay.cfg" 2>/dev/null && { sh "$MODDIR/lib/realtime_monitor.sh" ovl start boot >/dev/null 2>&1 & }   # tampilan mengambang dipulihkan bila terakhir aktif
pw_recover; focus_recover
sh "$MODDIR/lib/command_line.sh" sound apply >/dev/null 2>&1 &   # terapkan ulang pengaturan Suara (properti non-persist hilang saat reboot)
renice -n 10 -p $$ >/dev/null 2>&1   # prioritas rendah
chg_restore                           # bila daemon sebelumnya mati saat pengisian dijeda, lanjutkan dulu
[ -s "$DATA/fw.list" ] && { . "$MODDIR/lib/app_firewall.sh"; fw_apply >/dev/null 2>&1; }   # firewall per aplikasi (hanya bila pengguna membuat daftar)
RELOAD=0; LEVT=0
trap 'RELOAD=1' USR1
trap 'LEVT=1' USR2
trap 'WAKE=1' WINCH
trap 'stop_wake; stop_listener; net_off; focus_off; quiet_off; power_off; chg_restore; restore_all; rm -f "$DATA/pid"; if [ "$DSTATE" = running ]; then set_desc stop; state_notify "AdapTune ⏹️" "$(desc_state stop)"; fi; exit 0' TERM INT

sleep 0.01 2>/dev/null && FRAC=1 || FRAC=0
NAPF=0
nap_probe() { # mksh: tunggu tanpa fork lewat read -t pada FIFO; diuji dulu, bila tidak akurat pakai sleep
  [ -n "$KSH_VERSION" ] || return 0
  [ -p "$RT/nap" ] || mkfifo "$RT/nap" 2>/dev/null || return 0
  exec 8<>"$RT/nap" 2>/dev/null || return 0
  np_s=$SECONDS; read -t 1 -u 8 np_x 2>/dev/null
  [ $((SECONDS-np_s)) -ge 1 ] || { exec 8<&-; return 0; }
  np_s=$SECONDS; for np_i in 1 2 3 4; do read -t 0.5 -u 8 np_x 2>/dev/null; done
  np_d=$((SECONDS-np_s))
  if [ "$np_d" -ge 1 ] && [ "$np_d" -le 3 ]; then NAPF=1; else exec 8<&-; fi
}
nap() {
  if [ "$NAPF" = 1 ]; then
    # potongan <=1 dtk: sinyal (RELOAD/LEVT) tetap ditanggapi dalam <=1 dtk tanpa membuat proses baru
    np_n=${1%.*}; [ -n "$np_n" ] && [ "$np_n" -ge 1 ] 2>/dev/null || { read -t "$1" -u 8 np_x 2>/dev/null; return 0; }
    while [ "$np_n" -gt 0 ]; do read -t 1 -u 8 np_x 2>/dev/null; [ "$RELOAD" = 1 ] || [ "$LEVT" = 1 ] && return 0; np_n=$((np_n-1)); done
  else sleep "$1" & SP=$!; wait $SP 2>/dev/null; kill $SP 2>/dev/null; fi
}
nap_probe
# Pembangun PSI (opsional, bin/adaptune-wake): membatalkan tidur saat tekanan CPU melonjak -> reaksi dalam ratusan ms, bukan sampai 4 dtk
# adaptune-sense (Rust) lebih diutamakan: PSI CPU/memori/IO + uevent charger/termal; bila tidak ada, adaptune-wake (PSI CPU saja)
# WAKEBIN dipilih oleh native_scan (adaptune-sense lebih diutamakan daripada adaptune-wake)
[ "$BINOK" = 1 ] || WAKEBIN=""
SENSEKIND=""; [ -n "$WAKEBIN" ] && SENSEKIND=${WAKEBIN##*/}; SENSEN=0
WAKEPID=""; WAKE=0; WAKES=0; WAKEFAIL=0
start_wake() {
  [ "$WAKEFAIL" = 1 ] && return 0
  [ -x "$WAKEBIN" ] || return 0
  [ -n "$WAKEPID" ] && kill -0 "$WAKEPID" 2>/dev/null && return 0
  "$WAKEBIN" $$ 50000 500000 $AT_WAKE_TEST >/dev/null 2>&1 & WAKEPID=$!
  sleep 0.4
  if kill -0 "$WAKEPID" 2>/dev/null; then NAPF=0; logc "wake: trigger PSI aktif (sleep+sinyal)"
  else WAKEPID=""; WAKEFAIL=1; logc "wake: trigger PSI tidak tersedia, memakai timer biasa"; fi
}
stop_wake() { [ -n "$WAKEPID" ] && { kill "$WAKEPID" 2>/dev/null; WAKEPID=""; }; return 0; }
command -v inotifyd >/dev/null 2>&1 && inotifyd "$MODDIR/lib/config_change_handler.sh" "$CFG:nwc" >/dev/null 2>&1 &

engine_init() {
  POLS=""; PNAMES=""; BDEVS=""; GPUN=""; BUSN=""; TZS=""; TZL=""; NN=0; HY_KEYS=""
  init_tuning; init_kernel; init_dyn; init_gpu; init_thermal; apply_adv
  read_load; sleep 0.2 2>/dev/null || sleep 1; read_load; predict
  "apply_$SOC"
  hy_init
  LASTL=""; LASTR=""; LASTQ=""; LASTD=""; LASTG=""; IDLEC=0; C=0; LASTT=""
}
HOTW=0
LASTL=""; LASTR=""; IDLEC=0; C=0; LASTT=""
# Modul siap: deskripsi di manajer root berubah menjadi "berjalan" dan pengguna diberi tahu (sesuai pengaturan notifikasi)
DSTATE=running
if [ "${SHELLMODE:-0}" = 1 ]; then set_desc shell; else set_desc run; fi
if [ "$LOC_ID" = 1 ]; then notify "AdapTune ✅" "🚀 Modul terpasang dan siap berjalan 🎉"; else notify "AdapTune ✅" "🚀 Module installed and ready 🎉"; fi
pm_reset; pred_load_list; ign_load; pt_load
[ -x "$DBBIN" ] && "$DBBIN" "$DBF" prune >/dev/null 2>&1
[ "$NEUTRAL" = 1 ] || engine_init

while true; do
  if [ "$RELOAD" = 1 ]; then
    RELOAD=0; OLDCOOL=$COOL; OLDHOTC=$HOTC
    cfg_load "$CFG/config"
    cfg_sanitize
    # Mode Sejuk aktif: batas suhu dikunci, perubahan dari luar (WebUI/berkas) ditolak dan dicatat
    if [ "$OLDCOOL" = 1 ] && [ "$COOL" = 1 ] && [ "$HOTC" != "$OLDHOTC" ]; then
      logc "perubahan batas suhu ditolak ($OLDHOTC -> $HOTC): Mode Sejuk aktif"; evt w "🔒 Batas suhu dikunci oleh Mode Sejuk ($OLDHOTC°C)"
      HOTC=$OLDHOTC; sed -i "s/^HOTC=.*/HOTC=$OLDHOTC/" "$CFG/config" 2>/dev/null
    fi
    [ "$HOTC" -lt 30 ] 2>/dev/null && HOTC=30; [ "$HOTC" -gt 50 ] 2>/dev/null && HOTC=50
    SEL=auto
    event "♻️ Konfigurasi dimuat ulang ✨"
    [ "$LAUNCH" = 1 ] || stop_listener
    [ "$NEU" = 1 ] || { apply_adv; hy_reload; }
    pred_load_list; ign_load
    if [ -f "$RT/rescan" ]; then
      rm -f "$RT/rescan"
      [ "$NEU" = 1 ] || { net_off; focus_off; quiet_off; power_off; restore_all; engine_init; event "🔎 Deteksi ulang perangkat selesai ($NN node)"; }
    fi
  fi
  if [ "$NEUTRAL" = 1 ]; then
    if [ "$NEU" != 1 ]; then
      NEU=1; PEP=0; stop_wake; stop_listener; net_off; focus_off; quiet_off; power_off; restore_all
      OA=$ANIM; ANIM=0; apply_adv; ANIM=$OA
      ACT=neutral; REASON=neutral; PSINCE=$(date +%H:%M:%S); HY_N=0; HY_WHO=""; COOLON=0; IDLEON=0
      set_desc neutral; event "⏸️ Mode Netral: tuning dihentikan, nilai bawaan dipulihkan"; logc "mode netral aktif"
    fi
    read_guard
    if [ -n "${PRED_LIST# }" ]; then
      [ "$LEVT" = 1 ] && { LEVT=0; read -r FGPKG 2>/dev/null < "$RT/launch"; }
      start_listener; SCR=1; read_load; read_press; pred_tick
    fi
    status_tick; nap 3; continue
  elif [ "$NEU" = 1 ]; then
    NEU=0; ACT=init; if [ "${SHELLMODE:-0}" = 1 ]; then set_desc shell; else set_desc run; fi; event "▶️ Mode Netral dimatikan: tuning dilanjutkan"; logc "mode netral dimatikan"
    engine_init
  fi
  if [ "$LEVT" = 1 ]; then
    LEVT=0; read -r LAUNCHPKG 2>/dev/null < "$RT/launch"
    if ignored "$LAUNCHPKG"; then
      app_commit; FGPKG=$LAUNCHPKG; APPPKG=""; TYPE=general; GAME=""; HEAVYC=0
      event "🙈 Diabaikan: $LAUNCHPKG (tanpa boost dan pembelajaran)"
    else
      BOOSTN=8; app_commit; APPPKG=$LAUNCHPKG; app_hint "$LAUNCHPKG"
      FGPKG=$LAUNCHPKG; HEAVYC=0; GAME=""
      classify_app "$LAUNCHPKG"; lua_rules "$LAUNCHPKG"
      [ "$TYPE" = game ] && { GAME=$LAUNCHPKG; GRACE=40; }
      event "🚀 Peluncuran: $LAUNCHPKG [$TYPE] → pre-boost${LEARNH:+ (riwayat $LEARNH%)}"
    fi
  fi

  SCR=1
  if [ -n "$BL" ]; then read -r br 2>/dev/null < "$BL"; [ "$br" = 0 ] && SCR=0; fi
  if [ "$SCR" = 0 ]; then stop_wake; else start_wake; fi
  if [ "$WAKE" = 1 ]; then
    WAKE=0; WAKES=$((WAKES+1))
    # alasan bangun dari adaptune-sense: charger/baterai/termal -> baca ulang pengaman segera (tanpa menunggu siklus ke-10)
    if [ -f "$RT/sense" ]; then
      read -r SENSER < "$RT/sense"; rm -f "$RT/sense"; SENSEN=$((SENSEN+1))
      case "$SENSER" in power|thermal) read_guard; read_thermal;; esac
    fi
  fi
  C=$((C+1))
  if [ $((C%10)) -eq 1 ] || { [ "$TMAX" -ge 60 ] && [ $((C%3)) -eq 0 ]; }; then read_guard; read_thermal; chg_tick; fi
  read_load; predict
  [ $((C%3)) -eq 1 ] && read_press
  smooth
  pred_tick
  [ -n "$APPPKG" ] && { APPSUM=$((APPSUM+ES)); APPN=$((APPN+1)); }
  if [ -n "$GPUBUSY" ]; then
    { read -r GPUBV _ < "$GPUBUSY"; } 2>/dev/null; GPUBV=${GPUBV%\%}
    case "$GPUBV" in ''|*[!0-9]*) GPUBV="";; *) [ "$GPUBV" -gt 100 ] && GPUBV="";; esac
  fi

  # Deteksi otomatis dari beban: tidak butuh daftar manual
  [ "$GRACE" -gt 0 ] && GRACE=$((GRACE-1))
  if [ "$ESL" -ge 50 ]; then HEAVYC=$((HEAVYC+1)); elif [ "$ESL" -lt 25 ]; then HEAVYC=0; fi
  if [ "$HEAVYC" -ge 6 ] && [ "$TYPE" != camera ] && ! { [ -n "$FGPKG" ] && ignored "$FGPKG"; }; then
    TYPE=game; [ -n "$FGPKG" ] && GAME=$FGPKG
  elif [ "$HEAVYC" -eq 0 ] && [ "$GRACE" -eq 0 ] && [ "$TYPE" = game ]; then
    TYPE=general; GAME=""
  fi
  if [ "$HEAVYC" -eq 20 ] && [ -n "$FGPKG" ] && ! ignored "$FGPKG"; then
    case "$FGPKG" in *launcher*|*systemui*|*.home*|*camera*) ;; *)
      if ! grep -qxF "$FGPKG" "$DATA/learned.list" 2>/dev/null; then
        echo "$FGPKG" >> "$DATA/learned.list"; CLSC=""
        tail -n 50 "$DATA/learned.list" > "$DATA/learned.tmp" && mv "$DATA/learned.tmp" "$DATA/learned.list"
        event "🧠 Dipelajari: $FGPKG termasuk aplikasi berat"
      fi;;
    esac
  fi

  DWELL=$((DWELL+1)); [ $((C%40)) -eq 5 ] && log_expire; [ $((C%200)) -eq 7 ] && db_metric; [ $((C%60)) -eq 11 ] && { pt_tick; self_tick; }
  hy_tick
  if [ "$GUARD" = hot ]; then
    if [ "$HOTW" != 1 ]; then
      HOTW=1
      if [ "$LOC_ID" = 1 ]; then HW_T="🔥 Suhu baterai $((BTEMP/10))°C melewati batas: performa diturunkan"; else HW_T="🔥 Battery at $((BTEMP/10))°C passed the limit: performance reduced"; fi
      evt w "$HW_T"; logc "peringatan panas: btemp=$BTEMP batas=${HOTE:-$HOTC}"; notify "AdapTune" "$HW_T"
    fi
  else HOTW=0; fi
  if [ "$GUARD" = low ]; then
    if [ "${LOWW:-0}" != 1 ]; then
      LOWW=1
      if [ "$LOC_ID" = 1 ]; then evt w "🪫 Baterai ${CAP}% (batas ${LOWB}%): beralih ke Battery Saver"; else evt w "🪫 Battery ${CAP}% (limit ${LOWB}%): switching to Battery Saver"; fi
    fi
  else LOWW=0; fi
  choose_profile
  if [ "$NACT" != "$ACT" ]; then
    OLD=$ACT; ACT=$NACT; d_=$(date "+%H:%M:%S %s"); PSINCE=${d_%% *}; PN_=${d_#* }; [ "$PEP" -gt 0 ] && pt_acc "$OLD" $((PN_-PEP)); PEP=$PN_; DWELL=0; logd "profil $OLD -> $ACT alasan=$REASON load=$LOAD es=$ES pred=$PRED"
    pname "$OLD"; a=$PN; pname "$ACT"
    if [ "$OLD" = init ]; then
      if [ "$LOC_ID" = 1 ]; then event "✅ Profil aktif: $PN ($(reason_txt "$REASON"))"; else event "✅ Active profile: $PN ($(reason_txt "$REASON"))"; fi
    elif [ "$LOC_ID" = 1 ]; then event "🔄 Profil: $a → $PN ($(reason_txt "$REASON"))"; else event "🔄 Profile: $a → $PN ($(reason_txt "$REASON"))"; fi
    [ "$OLD" = init ] && OLD=$ACT
    notify_profile "$OLD" "$ACT" "$REASON"
  fi
  if [ "$LAUNCH" = 1 ] && [ "$ACT" != battery ] && [ "$SCR" = 1 ]; then start_listener; else stop_listener; fi

  compute_targets; apply_idle; apply_cool; frm_apply; net_tick; focus_tick; quiet_tick; power_tick
  [ "$ACT:$TYPE" != "$LASTT" ] && { IOPEND=1; IOW=0; LASTT="$ACT:$TYPE"; }
  if [ "$IOPEND" = 1 ] && [ "$BLN" -ge 100 ]; then
    IOW=$((IOW+1))
    if [ "$ES" -lt 70 ] || [ "$IOW" -gt 40 ]; then apply_io; IOPEND=0; fi
  fi
  [ "$FL:$CE" != "$LASTL" ] && { apply_limits "$FL" "$CE"; LASTL="$FL:$CE"; }
  [ "$RA" != "$LASTR" ] && { apply_ra "$RA"; LASTR=$RA; }
  apply_vm; apply_dyn
  GK="$GFL:$GCE:$BFL"; [ "$GK" != "$LASTG" ] && { apply_gpu; LASTG=$GK; }

  [ "$ES" -lt 5 ] && IDLEC=$((IDLEC+1)) || IDLEC=0
  if [ "$SCR" = 0 ]; then INTV=5; [ "$IDLEON" = 1 ] && INTV=10
  elif [ "$BOOSTN" -gt 0 ] || [ "$ES" -ge 60 ]; then INTV=0.3
  elif [ "$ES" -ge 30 ]; then INTV=0.5
  elif [ "$ES" -ge 10 ]; then INTV=1
  elif [ "$IDLEC" -gt 20 ]; then INTV=4
  else INTV=2; fi
  maybe_dexopt; maybe_clean
  [ "$ACT" = battery ] && case "$INTV" in 0.3|0.5) INTV=1;; esac
  [ "$FRAC" = 0 ] && case "$INTV" in 0.3|0.5) INTV=1;; esac
  status_tick
  nap "$INTV"
done
