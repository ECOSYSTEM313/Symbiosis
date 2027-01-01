#!/bin/sh
# A standalone test. Leave the DAW closed so the same buttons do not fire clips.
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/symbiosis-push1.XXXXXXXX")
cleanup() {
    if [ -f "$work/check" ]; then unlink "$work/check"; fi
    rmdir "$work"
}
trap cleanup EXIT
clang -std=c11 -Wall -Wextra -Wno-deprecated-declarations tools/push1_check.c \
    -framework CoreMIDI -framework CoreFoundation -o "$work/check"
"$work/check" "$@"
