#!/bin/sh
# Build only. No MIDI, no SDK install and no network access.
set -eu
cd "$(dirname "$0")"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/symbiosis-xd.XXXXXXXX")
trap 'rm -rf "$tmp"' EXIT
zig=${ZIG:-../../CL1/Tools/zig}
export ZIG_LOCAL_CACHE_DIR="${ZIG_LOCAL_CACHE_DIR:-$tmp/cache}"
"$zig" test --dep protein -Mroot=test.zig --dep analog \
    -Mprotein=../../src/protein/root.zig -Manalog=../../src/analog/root.zig
"$zig" build-exe unit.zig -target thumb-freestanding-eabihf \
    -mcpu cortex_m4+vfp4d16sp -O ReleaseSmall -fentry=entry \
    --script unit.ld -femit-bin="$tmp/unit.elf"
"$zig" objcopy -O binary "$tmp/unit.elf" "$tmp/payload.bin"
python3 package.py "$tmp/payload.bin" "$tmp/Symbiosis.mnlgxdunit"
if ! cmp -s "$tmp/Symbiosis.mnlgxdunit" Symbiosis.mnlgxdunit; then
    mv "$tmp/Symbiosis.mnlgxdunit" Symbiosis.mnlgxdunit
fi
