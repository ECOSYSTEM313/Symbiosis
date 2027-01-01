#!/bin/sh
# Run from any directory. No window, audio device or MIDI hardware needed.
set -eu
cd "$(dirname "$0")/../.."
(cd src/rack/cl1 && shasum -a 256 -c SHA256SUMS)
(cd src/cl1 && shasum -a 256 -c SHA256SUMS)
(cd CL1 && shasum -a 256 -c SHA256SUMS)
CL1/Tools/zig test src/rack/cl1/flagship.zig
CL1/Tools/zig test src/cl1/transcribe.zig -OReleaseSafe
CL1/Tools/zig test src/cl1/drums.zig -OReleaseSafe
app=zig-out/cl1/Symbiosis.app
if [ ! -x "$app/Contents/MacOS/Symbiosis" ]; then
    echo "Checking the earlier Morph preview only. Build with -p zig-out/cl1 for clip analysis." >&2
    app=zig-out/cl1-preview/Symbiosis.app
else
    cmp src/cl1/LICENSE.txt "$app/Contents/Resources/CL1-LICENSE.txt"
fi
/usr/bin/codesign --verify --strict "$app"
exe="$app/Contents/MacOS/Symbiosis"
tmp=$(mktemp -d)
trap 'rm -f "$tmp/modules" "$tmp/rack.bmp"; rmdir "$tmp"' EXIT
"$exe" modules >"$tmp/modules" 2>&1
grep -F -A 10 '(cl1_morph)' "$tmp/modules"
"$exe" picture "$tmp/rack.bmp" 0 rack devices 1200x760 "$PWD/CL1/CL1 Morph.symbiosis"
test -s "$tmp/rack.bmp"
if [ "$app" = zig-out/cl1/Symbiosis.app ]; then
    "$exe" picture "$tmp/rack.bmp" 0 grid clip 1135x828 "$PWD/CL1/CL1 Analysis.symbiosis"
    test -s "$tmp/rack.bmp"
fi
echo "CL1 model, rack and project checks passed"
