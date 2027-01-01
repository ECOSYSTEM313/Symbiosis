#!/bin/sh
# macOS build verification. No microphone, plug-in installation or external host needed.
set -eu
cd "$(dirname "$0")/../.."
dir=zig-out/cl1
if [ ! -x "$dir/Symbiosis.clap/Contents/MacOS/Symbiosis" ]; then dir=zig-out/cl1-r2; fi
for format in app clap vst3 component; do
    codesign --verify --strict "$dir/Symbiosis.$format"
done
exe="$dir/Symbiosis.app/Contents/MacOS/Symbiosis"
"$exe" modules >"$dir/catalog.txt" 2>&1
grep -F '(cl1_repeat)' "$dir/catalog.txt"
grep -F -A 17 '(cl1_memory)' "$dir/catalog.txt"
"$exe" picture "$dir/memory.bmp" 0 rack devices 1660x800 "$PWD/CL1/Memory/CL1 Memory.symbiosis"
sips -s format png -Z 1660 "$dir/memory.bmp" --out CL1/Memory/Rack.png >/dev/null
CL1/Tools/zig build-exe -lc --dep abi -Mroot=CL1/Memory/probe.zig -Mabi=src/chrono/clap.zig -femit-bin="$dir/probe"
"$dir/probe" "$dir/Symbiosis.clap/Contents/MacOS/Symbiosis"
