#!/bin/sh
# Only the optional debug XCTest bundle gets the native dependency notices.
set -eu
out=$(dirname "$SCRIPT_OUTPUT_FILE_0")
if [ "${MIKA_PHONE_NATIVE:-NO}" != YES ]; then
    if [ -d "$out" ]; then
        for name in manifest.json SOURCE.json AGPL-3.0.txt LICENSE.idevice.txt NOTICES.txt THIRD_PARTY_CRATES.json; do
            if [ -f "$out/$name" ]; then unlink "$out/$name"; fi
        done
    fi
    exit 0
fi
[ "$TARGET_NAME:$CONFIGURATION:$PLATFORM_NAME" = PhoneResearch:Debug:iphoneos ] || exit 1
[ "${HIYOUNG_BUNDLE_SUFFIX:-}" = .phoneqa ] || { echo 'error: CoreDevice requires HIYOUNG_BUNDLE_SUFFIX=.phoneqa'; exit 1; }
mkdir -p "$out"
cd "$MIKA_CORE_DIR"
/usr/bin/shasum -a 256 --check CHECKSUMS.sha256
cp manifest.json SOURCE.json AGPL-3.0.txt LICENSE.idevice.txt NOTICES.txt THIRD_PARTY_CRATES.json "$out/"
