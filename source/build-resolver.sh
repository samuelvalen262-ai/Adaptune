#!/data/data/com.termux/files/usr/bin/sh
# Kompilasi Resolver.java di Termux -> resolver.jar (berisi classes.dex)
# Prasyarat (sudah terbukti jalan lewat tes.apk): pkg install openjdk-17 zip, serta d8
set -e
cd "$(dirname "$0")"
command -v javac >/dev/null 2>&1 || { echo "javac tidak ada: pkg install openjdk-17"; exit 1; }
command -v d8 >/dev/null 2>&1 || { echo "d8 tidak ada"; exit 1; }
command -v zip >/dev/null 2>&1 || { echo "zip tidak ada: pkg install zip"; exit 1; }
AJ=${ANDROID_JAR:-}
for c in "$AJ" "$HOME/android.jar" "$HOME/tes/android.jar" "$PREFIX/share/java/android.jar"; do
  [ -n "$c" ] && [ -f "$c" ] && { AJ=$c; break; }
done
rm -rf out; mkdir -p out/classes
if [ -n "$AJ" ] && [ -f "$AJ" ]; then
  javac --release 8 -cp "$AJ" -d out/classes Resolver.java
  d8 --lib "$AJ" --output out out/classes/Resolver.class
else
  echo "android.jar tidak ditemukan; memakai refleksi saja"
  javac --release 8 -d out/classes Resolver.java
  d8 --output out out/classes/Resolver.class
fi
( cd out && zip -q resolver.jar classes.dex )
echo "jadi: $(pwd)/out/resolver.jar"
echo "pasang : su -c 'cp $(pwd)/out/resolver.jar /data/adb/adaptune/resolver.jar'"
echo "uji    : su -c 'adaptune fg'   (buka aplikasi lain dulu, lalu jalankan)"
