#!/data/data/com.termux/files/usr/bin/sh
# Membangun AdapTuneOverlay.apk di Termux (aplikasi kecil yang hanya menggambar tampilan mengambang).
# Prasyarat (sekali saja):  pkg install openjdk-17 aapt2 apksigner zip   dan d8 (sama seperti build-resolver.sh)
# Serta android.jar (API 28 atau lebih baru) di ~/android.jar atau ~/tes/android.jar, atau set ANDROID_JAR.
set -e
cd "$(dirname "$0")"
for c in javac d8 aapt2 apksigner zip keytool; do
  command -v "$c" >/dev/null 2>&1 || { echo "$c tidak ada. Pasang: pkg install openjdk-17 aapt2 apksigner zip (d8 seperti pada build-resolver.sh)"; exit 1; }
done
AJ=${ANDROID_JAR:-}
for c in "$AJ" "$HOME/android.jar" "$HOME/tes/android.jar" "$PREFIX/share/java/android.jar"; do
  [ -n "$c" ] && [ -f "$c" ] && { AJ=$c; break; }
done
[ -n "$AJ" ] && [ -f "$AJ" ] || { echo "android.jar tidak ditemukan (butuh API 28 atau lebih baru). Letakkan di ~/android.jar"; exit 1; }
rm -rf out; mkdir -p out/classes
echo "1/5 kompilasi Java"
javac --release 8 -encoding UTF-8 -cp "$AJ" -d out/classes $(find src -name '*.java')
echo "2/5 membuat classes.dex"
d8 --lib "$AJ" --output out $(find out/classes -name '*.class')
echo "3/5 menyusun APK dari manifest"
aapt2 link -o out/base.apk -I "$AJ" --manifest AndroidManifest.xml --min-sdk-version 26 --target-sdk-version 29
cp out/base.apk out/unsigned.apk
( cd out && zip -q unsigned.apk classes.dex )
KS="$HOME/.adaptune-debug.jks"
if [ ! -f "$KS" ]; then
  echo "4/5 membuat kunci tanda tangan lokal (sekali saja)"
  keytool -genkeypair -keystore "$KS" -storepass adaptune -keypass adaptune -alias adaptune -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=AdapTune" >/dev/null 2>&1
fi
echo "5/5 menandatangani"
apksigner sign --ks "$KS" --ks-pass pass:adaptune --key-pass pass:adaptune --out out/AdapTuneOverlay.apk out/unsigned.apk
echo
echo "jadi: $(pwd)/out/AdapTuneOverlay.apk"
echo "pasang lewat modul (disarankan):"
echo "  su -c 'cp $(pwd)/out/AdapTuneOverlay.apk /data/adb/modules/adaptune/assets/AdapTuneOverlay.apk'"
echo "lalu buka WebUI AdapTune > Monitor > Tampilan mengambang > Pasang."
