#!/data/data/com.termux/files/usr/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

AJ=${ANDROID_JAR:-/data/data/com.termux/files/home/.cache/floatcam-sdk35/android.jar}
LIB=lib
OUT=build
KS=ksu-installer.keystore

rm -rf "$OUT"
mkdir -p "$OUT/classes" "$OUT/libclasses" "$OUT/dex"

for jar in api aidl shared provider; do
  (cd "$OUT/libclasses" && unzip -oq "../../$LIB/$jar/classes.jar")
done

javac -encoding UTF-8 -source 8 -target 8 -Xlint:-options \
  -classpath "$AJ:$LIB/api/classes.jar:$LIB/aidl/classes.jar:$LIB/shared/classes.jar:$LIB/provider/classes.jar" \
  -d "$OUT/classes" $(find src -name '*.java')

d8 --lib "$AJ" --min-api 23 --output "$OUT/dex" \
  $(find "$OUT/classes" "$OUT/libclasses" -name '*.class')

aapt2 link -o "$OUT/base.apk" -I "$AJ" --manifest AndroidManifest.xml \
  -A assets --min-sdk-version 23 --target-sdk-version 28 \
  --version-code 1 --version-name 1.0

(cd "$OUT/dex" && zip -q ../base.apk classes.dex)

zipalign -f 4 "$OUT/base.apk" "$OUT/aligned.apk"

if [ ! -f "$KS" ]; then
  keytool -genkeypair -keystore "$KS" -storetype PKCS12 -alias ksu \
    -keyalg RSA -keysize 2048 -validity 10000 \
    -storepass ksuinstaller -keypass ksuinstaller \
    -dname "CN=KSU Installer"
fi

apksigner sign --ks "$KS" --ks-key-alias ksu \
  --ks-pass pass:ksuinstaller --key-pass pass:ksuinstaller \
  --out "$OUT/KSUInstaller.apk" "$OUT/aligned.apk"

apksigner verify --print-certs "$OUT/KSUInstaller.apk" | head -n 8
ls -l "$OUT/KSUInstaller.apk"
