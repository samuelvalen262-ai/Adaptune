#!/system/bin/sh
# Deteksi otomatis lingkungan
SDK=$(getprop ro.build.version.sdk)
BOARD=$(getprop ro.board.platform)
HW=$(getprop ro.hardware)
SOC_MFR=$(getprop ro.soc.manufacturer)
UID_NOW=$(id -u)

detect_soc() {
  s=$(echo "$SOC_MFR $BOARD $HW" | tr 'A-Z' 'a-z')
  # Exynos diperiksa lebih dulu: kata "samsung" memuat "sun", yang dulu salah dikenali sebagai Qualcomm
  case "$s" in *exynos*|*s5e[0-9]*|*universal[0-9]*) echo exynos; return;; esac
  case "$s" in *qualcomm*|*qcom*|*msm*|*sm[0-9]*|*kona*|*lahaina*|*taro*|*kalama*) echo qcom; return;; esac
  for t_ in $s; do [ "$t_" = sun ] && { echo qcom; return; }; done   # Snapdragon 8 Elite: papan bernama persis "sun"
  case "$s" in
    *mt[0-9]*|*mediatek*) echo mtk;;
    *samsung*) echo exynos;;
    *unisoc*|*spreadtrum*|*ums*|*sprd*) echo unisoc;;
    *tensor*|*gs[0-9]*|*zuma*) echo tensor;;
    *) echo generic;;
  esac
}
detect_root() {
  if [ -n "$KSU" ] || [ -d /data/adb/ksu ]; then echo kernelsu
  elif [ -n "$APATCH" ] || [ -d /data/adb/ap ]; then echo apatch
  elif [ -n "$MAGISK_VER" ] || command -v magisk >/dev/null 2>&1; then echo magisk
  else echo unknown; fi
}
# root sementara: dikenali dari modul yang tidak dimuat saat boot (BOOTGUARD=0), bukan dari nama manajer

# tier: 2 = root penuh, 1 = shell (adb/shizuku), 0 = tidak ada
detect_tier() {
  case "$UID_NOW" in 0) echo 2;; 2000) echo 1;; *) echo 0;; esac
}

detect_conflicts() {
  for d in /data/adb/modules/*; do
    [ -d "$d" ] || continue
    [ -f "$d/disable" ] && continue
    n=$(basename "$d" | tr 'A-Z' 'a-z')
    case "$n" in *encore*|*fas*rs*|*fas_rs*|*scene*|*perfd*|*kernel*tweak*) echo "$n";; esac
  done
}
