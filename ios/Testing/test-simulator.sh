#!/bin/bash
# Run against a dedicated disposable simulator. Never install a test app on a developer's active phone.
set -euo pipefail
cd "$(dirname "$0")/.."
report="$(mktemp -d "${TMPDIR:-/tmp}/HiYoung-Tests.XXXXXXXX")"
simulator=""
fixture=""
cleanup_hiyoung_tests() {
    if [[ -n "$fixture" ]]; then
        kill "$fixture" 2>/dev/null || true
        wait "$fixture" 2>/dev/null || true
    fi
    if [[ -n "$simulator" ]]; then
        xcrun simctl shutdown "$simulator" >/dev/null 2>&1 || true
        xcrun simctl delete "$simulator"
    fi
    printf '测试输出保存在 %s\n' "$report"
}
trap cleanup_hiyoung_tests EXIT
trap 'exit 130' INT TERM

# Choose a device type that is installed for the newest available iOS runtime.
read -r runtime phone < <(xcrun simctl list devices available -j | python3 -c '
import json, re, sys
candidates = []
for runtime, devices in json.load(sys.stdin)["devices"].items():
    version = re.search(r"\.iOS-(\d+)-(\d+)(-iPhone\d+-\d+)?$",runtime)
    if not version or int(version[1]) < 17:
        continue
    for device in devices:
        kind = device.get("deviceTypeIdentifier","")
        if ".iPhone-" in kind:
            # Prefer a general runtime, but allow a device-specific one when it is the only option.
            candidates.append(((int(version[1]), int(version[2]), version[3] is None),runtime,kind))
if not candidates:
    sys.exit("需要至少一台可用的 iOS 17 或更高版本的 iPhone 模拟器。")
print(*max(candidates)[1:])
')
simulator="$(xcrun simctl create "HiYoung QA ${report##*.}" "$phone" "$runtime")"
xcrun simctl bootstatus "$simulator" -b >"$report/boot.log"
# iOS 27.2 can report boot completion while SpringBoard has no local notification
# client for newly installed apps. Register the disposable QA app for provisional
# notifications before restart. Keep the full suite and sign-out checks unchanged.
if grep -q 'Data Migration Failed' "$report/boot.log"; then
    if ! xcodebuild -project HiYoung.xcodeproj -scheme HiYoung -configuration Debug \
        -destination "platform=iOS Simulator,id=$simulator" -derivedDataPath "$PWD/build/test" \
        -only-testing:HiYoungTests/WorkspaceSyncTests/testDisposableNotificationAuthorization \
        HIYOUNG_BUNDLE_SUFFIX=.qa test >"$report/prepare.log" 2>&1; then
        tail -n 35 "$report/prepare.log"
        exit 1
    fi
    grep -q 'testDisposableNotificationAuthorization.* passed' "$report/prepare.log"
    xcrun simctl shutdown "$simulator"
    xcrun simctl bootstatus "$simulator" -b >"$report/reboot.log"
fi
xcrun simctl ui "$simulator" appearance "${HIYOUNG_APPEARANCE:-light}"
# Exercise denial and draft recovery without ever opening the host microphone.
xcrun simctl privacy "$simulator" revoke microphone com.hiyoung.harness.ios.qa
python3 Testing/harness_fixture.py >"$report/origin.txt" 2>"$report/fixture.log" &
fixture=$!
for ((step=0; step<100; ++step)); do
    [[ -s "$report/origin.txt" ]] && break
    kill -0 "$fixture"
    sleep 0.1
done
read -r origin < "$report/origin.txt"
[[ "$origin" =~ ^http://127\.0\.0\.1:[0-9]+$ ]]
export TEST_RUNNER_HIYOUNG_TEST_ORIGIN="$origin"
xcrun simctl spawn "$simulator" launchctl setenv HIYOUNG_TEST_ORIGIN "$origin"

android_workspace() {
    printf 'Android workspace: %s\n' "$1"
    if ! HIYOUNG_TEST_ORIGIN="$origin" GOPROXY=off ../gradlew -p .. --offline -PworkspacePhase="$1" \
        :app:testDebugUnitTest --rerun --tests 'com.wangzan101.mika.enterprise.MobileWorkspaceTest.simulatorRoundTrip' \
        >"$report/android-$1.log" 2>&1; then
        tail -n 35 "$report/android-$1.log"
        return 1
    fi
}
if [[ "${HIYOUNG_CROSS_PLATFORM:-0}" == 1 ]]; then
    android_workspace seed
    export TEST_RUNNER_HIYOUNG_CROSS_PLATFORM=1
    xcrun simctl spawn "$simulator" launchctl setenv HIYOUNG_CROSS_PLATFORM 1
fi

if ! xcodebuild -project HiYoung.xcodeproj -scheme HiYoung -configuration Debug \
    -destination "platform=iOS Simulator,id=$simulator" -parallel-testing-enabled NO \
    -derivedDataPath "$PWD/build/test" -resultBundlePath "$report/HiYoung.xcresult" \
    HIYOUNG_BUNDLE_SUFFIX=.qa test >"$report/xcodebuild.log" 2>&1; then
    tail -n 60 "$report/xcodebuild.log"
    exit 1
fi
xcrun xcresulttool get test-results summary --path "$report/HiYoung.xcresult" | python3 -c '
import json, sys
r = json.load(sys.stdin)
print("测试通过 %d，失败 %d，跳过 %d" % (r["passedTests"],r["failedTests"],r["skippedTests"]))
if r["failedTests"] or r["skippedTests"] or not r["passedTests"]:
    sys.exit(1)
'
if [[ "${HIYOUNG_CROSS_PLATFORM:-0}" == 1 ]]; then
    android_workspace verify
    printf 'Android → iOS → Android 同账号读写通过\n'
fi
