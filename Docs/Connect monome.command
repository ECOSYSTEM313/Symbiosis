#!/bin/sh
# Local serialosc bridge. Connecting requires an explicit device selection.
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d "${TMPDIR:-/tmp}/symbiosis-monome.XXXXXXXX")
cleanup() {
    if [ -f "$work/bridge" ]; then unlink "$work/bridge"; fi
    rmdir "$work"
}
trap cleanup EXIT
clang -std=c11 -O2 -Wall -Wextra -Wno-deprecated-declarations tools/monome_bridge.c \
    -framework CoreMIDI -framework CoreFoundation -o "$work/bridge"
"$work/bridge" "$@"
