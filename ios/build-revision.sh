#!/bin/sh
set -eu
revision=${CI_COMMIT_SHA:-${CI_COMMIT:-}}
if [ -z "$revision" ]; then
    revision=$(git -C "$SRCROOT/.." rev-parse --verify HEAD 2>/dev/null || :)
fi
if ! printf '%s\n' "$revision" | grep -Eq '^[a-f0-9]{7,64}$'; then
    if [ "$CONFIGURATION" = Release ]; then
        printf '%s\n' 'error: Missing Git revision. Build from a checkout or set CI_COMMIT_SHA.' >&2
        exit 1
    fi
    revision=dev
fi
printf '%.7s\n' "$revision" > "$SCRIPT_OUTPUT_FILE_0"
