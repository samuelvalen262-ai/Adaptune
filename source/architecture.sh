# Deteksi arsitektur (dipakai customize.sh, service.sh, dan command_line.sh)
# dev_arch : arsitektur yang BISA dijalankan perangkat -> arm64 | arm32 | x86_64 | x86 | unknown
# elf_arch : arsitektur sebuah binary ELF dari byte header (e_machine) -> arm64 | arm32 | x86_64 | x86 | none | notelf
dev_arch() {
  al_=$(getprop ro.product.cpu.abilist 2>/dev/null)
  [ -n "$al_" ] || al_="$(getprop ro.product.cpu.abi 2>/dev/null),$(uname -m 2>/dev/null)"
  zy_=$(getprop ro.zygote 2>/dev/null)
  case "$al_" in
    *armv8l*|*armv7*) echo arm32;;
    *arm64*|*aarch64*|*armv8*) [ "$zy_" = zygote32 ] && echo arm32 || echo arm64;;
    *armeabi*) echo arm32;;
    *x86_64*) echo x86_64;;
    *x86*|*i686*|*i386*) echo x86;;
    *) echo unknown;;
  esac
}
elf_arch() {
  [ -f "$1" ] || { echo none; return; }
  h_=$(od -An -tx1 -N20 "$1" 2>/dev/null | tr -d ' \n')
  case "$h_" in 7f454c46*) ;; *) echo notelf; return;; esac
  cl_=$(printf '%s' "$h_" | cut -c9-10); em_=$(printf '%s' "$h_" | cut -c37-40)
  case "$em_:$cl_" in
    b700:02) echo arm64;;
    2800:01) echo arm32;;
    3e00:02) echo x86_64;;
    0300:01) echo x86;;
    *) echo "other-$em_";;
  esac
}
# Kunci keras: binary hanya boleh dipakai bila arsitekturnya SAMA PERSIS dengan perangkat (arm64 hanya arm64, arm32 hanya arm32).
arch_ok() { [ -n "$1" ] && [ "$1" = "$2" ]; }
