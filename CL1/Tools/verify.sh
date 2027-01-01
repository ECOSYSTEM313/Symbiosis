#!/bin/sh
# Run from any directory. No window, audio device or MIDI hardware needed.
set -eu
cd "$(dirname "$0")/../.."
(cd src/rack/cl1 && shasum -a 256 -c SHA256SUMS)
(cd CL1 && shasum -a 256 -c SHA256SUMS)
CL1/Tools/zig test src/rack/cl1/flagship.zig
app=zig-out/cl1-preview/Symbiosis.app
/usr/bin/codesign --verify --strict "$app"
exe="$app/Contents/MacOS/Symbiosis"
tmp=$(mktemp -d)
trap 'rm -f "$tmp/modules" "$tmp/rack.bmp"; rmdir "$tmp"' EXIT
"$exe" modules >"$tmp/modules" 2>&1
grep -F -A 10 '(cl1_morph)' "$tmp/modules"
"$exe" picture "$tmp/rack.bmp" 0 rack devices 1200x760 "$PWD/CL1/CL1 Morph.symbiosis"
test -s "$tmp/rack.bmp"
echo "CL1 rack and project checks passed"
