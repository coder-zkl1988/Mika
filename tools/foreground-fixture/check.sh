#!/bin/bash
# Isolated Android emulator only. Build and install Mika debug + androidTest before running.
set -euo pipefail
cd "$(dirname "$0")"
: "${ANDROID_HOME:?Set ANDROID_HOME to your Android SDK}"
serial=${1:?Pass the emulator serial}
[[ "$serial" == emulator-* ]] || exit 2
adb_device() { "$ANDROID_HOME/platform-tools/adb" -s "$serial" "$@"; }
[[ $(adb_device shell getprop ro.kernel.qemu | tr -d '\r') == 1 ]] || exit 2
[[ $(adb_device shell settings get global adb_wifi_enabled | tr -d '\r') != 1 ]] || exit 2
sdk="$ANDROID_HOME/build-tools/35.0.0"
jar="$ANDROID_HOME/platforms/android-35/android.jar"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/classes" "$tmp/dex"
javac --release 11 -cp "$jar" -d "$tmp/classes" ForegroundFixture.java
"$sdk/d8" --lib "$jar" --min-api 31 --output "$tmp/dex" "$tmp"/classes/com/wangzan101/mika/foregroundfixture/*.class
"$sdk/aapt2" link -I "$jar" --manifest AndroidManifest.xml -o "$tmp/sample.apk"
(cd "$tmp/dex" && zip -q "$tmp/sample.apk" classes.dex)
export FIXTURE_PASS
FIXTURE_PASS=$(openssl rand -hex 16)
keytool -genkeypair -alias fixture -keystore "$tmp/dev.p12" -storepass:env FIXTURE_PASS -dname 'CN=Local Test' -keyalg RSA -validity 1
"$sdk/apksigner" sign --ks "$tmp/dev.p12" --ks-pass env:FIXTURE_PASS "$tmp/sample.apk"
adb_device install -t "$tmp/sample.apk"
trap 'adb_device uninstall com.wangzan101.mika.foregroundfixture >/dev/null; rm -rf "$tmp"' EXIT
adb_device shell am instrument -w -r -e class com.wangzan101.mika.cap.phone.a11y.ForegroundExecutionTest \
    com.wangzan101.mika.test/androidx.test.runner.AndroidJUnitRunner | tee "$tmp/report"
grep -q '^OK (1 test)' "$tmp/report"
! grep -q 'INSTRUMENTATION_STATUS_CODE: -[34]' "$tmp/report"
