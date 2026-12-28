# Sumber tunggal daftar dan pemeriksaan binary native (C, C++, Lua, Rust, Zig). Dipakai service.sh, command_line.sh, dan installer.
NATIVE_REQ="adaptune-verify lua adaptune-db adaptune-classify"   # wajib: kurang/tidak cocok -> mode shell
NATIVE_OPT="adaptune-sense adaptune-wake adaptune-procstat"       # opsional (Rust, C, Zig): salah arsitektur -> hanya dilewati
NATIVE_ALL="adaptune-db adaptune-verify adaptune-classify adaptune-wake adaptune-sense adaptune-procstat lua"
# native_scan DIR: mengisi BINOK DEVARCH BINARCH ARCHBAD OPTBAD WAKEBIN
# manifest_add_bins DIR: sesudah arsitektur dipilih saat pemasangan, tambahkan hash semua berkas bin/ ke manifest.sha256
# (sebelumnya hanya skrip yang diperiksa integritasnya). Memakai adaptune-verify --hash; bila tidak bisa dijalankan, dilewati tanpa efek.
manifest_add_bins() {
  _d=$1; _v=$_d/bin/adaptune-verify; _m=$_d/manifest.sha256
  [ -x "$_v" ] && [ -f "$_m" ] || return 0
  : > "$_m.bin"
  for _f in "$_d"/bin/*; do
    [ -f "$_f" ] || continue
    _h=$("$_v" --hash "$_f" 2>/dev/null) || { rm -f "$_m.bin"; return 0; }
    [ ${#_h} = 64 ] || { rm -f "$_m.bin"; return 0; }
    case $_h in *[!0-9a-f]*) rm -f "$_m.bin"; return 0;; esac
    echo "$_h  bin/${_f##*/}" >> "$_m.bin"
  done
  grep -v '  bin/' "$_m" > "$_m.s" 2>/dev/null && cat "$_m.s" > "$_m"; rm -f "$_m.s"
  cat "$_m.bin" >> "$_m"; rm -f "$_m.bin"
  return 0
}
native_scan() {
  _d=$1/bin; BINOK=1; BINARCH=none; ARCHBAD=""; OPTBAD=""; WAKEBIN=""
  . "$1/lib/architecture.sh"; DEVARCH=$(dev_arch)
  for _b in $NATIVE_REQ; do
    [ -f "$_d/$_b" ] || continue
    _a=$(elf_arch "$_d/$_b"); [ "$BINARCH" = none ] && BINARCH=$_a
    arch_ok "$DEVARCH" "$_a" || ARCHBAD="$ARCHBAD $_b($_a)"
  done
  for _b in $NATIVE_OPT; do
    [ -f "$_d/$_b" ] || continue
    _a=$(elf_arch "$_d/$_b"); arch_ok "$DEVARCH" "$_a" || OPTBAD="$OPTBAD $_b($_a)"
  done
  [ -n "$ARCHBAD" ] && BINOK=0
  [ "$BINOK" = 1 ] && for _b in $NATIVE_OPT; do
    case "$_b" in adaptune-sense|adaptune-wake) ;; *) continue;; esac
    case "$OPTBAD" in *"$_b("*) continue;; esac
    [ -x "$_d/$_b" ] && { WAKEBIN="$_d/$_b"; break; }
  done
  return 0
}
