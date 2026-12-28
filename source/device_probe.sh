# adaptune probe [berkas]: ekspor kemampuan perangkat untuk dikirim ke pengembang. TIDAK memuat serial, IMEI, MAC, IP, daftar aplikasi, atau akun.
p1() { { read -r _pv < "$1"; } 2>/dev/null && echo "$_pv" || echo "-"; }
probe_body() {
  echo "== AdapTune probe $(sed -n 's/^version=//p' "$M/module.prop" 2>/dev/null) $(date)"
  echo "== sistem"
  echo "model=$(getprop ro.product.model) brand=$(getprop ro.product.brand) android=$(getprop ro.build.version.release) api=$(getprop ro.build.version.sdk)"
  echo "abi=$(getprop ro.product.cpu.abilist) soc=$(getprop ro.board.platform) hw=$(getprop ro.hardware) mfr=$(getprop ro.soc.manufacturer) socmodel=$(getprop ro.soc.model)"
  echo "kernel=$(uname -r) $(uname -m) selinux=$(getenforce 2>/dev/null)"
  echo "== cpu"; echo "online=$(p1 /sys/devices/system/cpu/online)"
  for p in /sys/devices/system/cpu/cpufreq/policy*; do
    [ -d "$p" ] || continue
    g_=""; for d in "$p"/*/; do [ -d "$d" ] && g_="$g_ ${d%/}"; done; g_=$(echo "$g_" | sed "s#$p/##g")
    echo "$p cpus=$(p1 $p/related_cpus) gov=$(p1 $p/scaling_governor) min=$(p1 $p/cpuinfo_min_freq) max=$(p1 $p/cpuinfo_max_freq) cur=$(p1 $p/scaling_cur_freq)"
    echo "  govs: $(p1 $p/scaling_available_governors)"; echo "  freqs: $(p1 $p/scaling_available_frequencies)"; echo "  govdirs:$g_"
  done
  echo "== devfreq"
  for d in /sys/class/devfreq/*; do
    [ -d "$d" ] || continue
    echo "$d gov=$(p1 $d/governor) min=$(p1 $d/min_freq) max=$(p1 $d/max_freq) cur=$(p1 $d/cur_freq)"; echo "  freqs: $(p1 $d/available_frequencies)"
  done
  echo "== gpu"
  for g in /sys/kernel/gpu /sys/kernel/ged /sys/class/kgsl/kgsl-3d0 /sys/class/misc/mali0/device; do [ -d "$g" ] && echo "$g: $(ls "$g" 2>/dev/null | tr '\n' ' ')"; done
  for f in /sys/kernel/gpu/gpu_busy /sys/kernel/gpu/gpu_clock /sys/kernel/gpu/gpu_model /sys/class/kgsl/kgsl-3d0/gpu_busy_percentage; do [ -e "$f" ] && echo "$f=$(p1 $f)"; done
  echo "== thermal"
  for z in /sys/class/thermal/thermal_zone*; do [ -d "$z" ] && echo "$(p1 $z/type) $(p1 $z/temp)"; done
  echo "== psi"; for f in cpu memory io; do echo "$f: $(cat /proc/pressure/$f 2>/dev/null | tr '\n' ' ')"; done
  echo "== memori"; grep -E "^(MemTotal|MemAvailable|SwapTotal|SwapFree):" /proc/meminfo; cat /proc/swaps 2>/dev/null
  for z in /sys/block/zram*; do [ -d "$z" ] && echo "$z mm_stat=$(p1 $z/mm_stat) comp=$(p1 $z/comp_algorithm)"; done
  for f in swappiness page-cluster vfs_cache_pressure watermark_scale_factor min_free_kbytes; do echo "vm.$f=$(p1 /proc/sys/vm/$f)"; done
  echo "== storage"
  for b in /sys/block/*; do
    n=${b##*/}; case "$n" in loop*|ram*|zram*|dm-*) continue;; esac
    echo "$n sched=$(p1 $b/queue/scheduler) ra=$(p1 $b/queue/read_ahead_kb) nr=$(p1 $b/queue/nr_requests) rot=$(p1 $b/queue/rotational)"
  done
  echo "== baterai"; for f in status health capacity temp technology; do echo "$f=$(p1 /sys/class/power_supply/battery/$f)"; done
  echo "== jaringan (nama antarmuka saja)"; ls /sys/class/net 2>/dev/null | tr '\n' ' '; echo
  echo "== layar"; echo "peak=$(settings get system peak_refresh_rate 2>/dev/null) min=$(settings get system min_refresh_rate 2>/dev/null)"
  echo "== kemampuan modul"; compat_report
  echo "== konfigurasi"; cat "$D/cfg/config" 2>/dev/null
}
probe_run() {
  _pm=$(getprop ro.product.model | tr -c 'A-Za-z0-9\n' _)
  _po=${1:-/sdcard/Download/adaptune-probe-${_pm:-device}.txt}
  probe_body > "$_po" 2>&1
  echo "selesai: $_po ($(wc -l < "$_po") baris). Kirim berkas ini ke pengembang."
}
