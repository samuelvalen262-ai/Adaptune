#!/data/data/com.termux/files/usr/bin/sh
# Membangun adaptune-procstat (Zig) untuk arm64 dan arm32. Prasyarat di Termux: pkg install zig
# Hasil: out/arm64/adaptune-procstat  dan  out/arm32/adaptune-procstat  (letakkan di bin/ dan bin32/ pada ZIP modul)
set -e
cd "$(dirname "$0")"
command -v zig >/dev/null 2>&1 || { echo "zig tidak ada. Pasang: pkg install zig"; exit 1; }
echo "Zig $(zig version)"
rm -rf out; mkdir -p out/arm64 out/arm32
FLAGS="-O ReleaseSmall -fstrip -fsingle-threaded"
echo "1/2 arm64"
zig build-exe procstat.zig -target aarch64-linux-musl $FLAGS -femit-bin=out/arm64/adaptune-procstat
echo "2/2 arm32"
zig build-exe procstat.zig -target arm-linux-musleabihf $FLAGS -femit-bin=out/arm32/adaptune-procstat
rm -f out/*/*.o 2>/dev/null || true
ls -l out/arm64/adaptune-procstat out/arm32/adaptune-procstat
echo
echo "Uji (arm64, sebagai root agar semua proses terbaca):"
echo "  su -c \"$PWD/out/arm64/adaptune-procstat | head -n 5\""
echo "  su -c \"$PWD/out/arm64/adaptune-procstat | wc -l\""
