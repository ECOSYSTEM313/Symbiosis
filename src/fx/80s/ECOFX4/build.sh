#!/bin/sh
# Native, source-only build. Never load or replace the supplied package binaries.
set -eu

src=$(CDPATH= cd "$(dirname "$0")" && pwd)
root=$(CDPATH= cd "$src/../../../.." && pwd)
zig="$root/CL1/Tools/zig"
out="$root/zig-out/ecofx4"
headers="$src/clap-1.2.6/include"
mode=${1:-build}
case "$mode" in
    build|test|measure) ;;
    *) echo 'Usage: sh build.sh [build|test|measure]' >&2; exit 2 ;;
esac

case "$(uname -s)" in
    Darwin)
        bundle="$out/ECOFX4.clap/Contents"
        dest="$bundle/MacOS/ECOFX4"
        mkdir -p "$bundle/MacOS"
        cat > "$bundle/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>ECOFX4</string>
<key>CFBundleIdentifier</key><string>org.ecosystem.ecofx4</string>
<key>CFBundleName</key><string>ECOFX4</string>
<key>CFBundlePackageType</key><string>BNDL</string>
<key>CFBundleVersion</key><string>2</string>
<key>CFBundleShortVersionString</key><string>0.2</string>
</dict></plist>
PLIST
        ;;
    Linux)
        dest="$out/ECOFX4.clap"
        mkdir -p "$out"
        ;;
    *) echo 'A native macOS or Linux toolchain is required' >&2; exit 2 ;;
esac

cd "$root"
"$zig" build-exe "$src/render.zig" -O ReleaseSafe -femit-bin="$out/ecofx"
if [ "$mode" = measure ]; then
    python3 -B "$src/measure.py" > "$out/response.csv"
    cat "$out/response.csv"
    exit
fi
"$zig" build-lib "$src/bridge.zig" "$src/clap.c" -I"$headers" -lc -dynamic \
    -O ReleaseSafe -femit-bin="$dest"
"$zig" cc -std=c11 -Wall -Wextra -Werror -I"$headers" "$src/smoke.c" \
    -ldl -lm -o "$out/host-test"
echo "Built $out"
if [ "$mode" = test ]; then
    "$zig" test "$src/ecofx.zig" -O ReleaseSafe
    "$zig" translate-c -lc "$src/../c_lab/edge.h" > "$out/edge.zig"
    "$zig" test -lc "$src/../c_lab/edge.c" -O ReleaseSafe --dep edge \
        -Mroot="$src/../parallel.zig" -Medge="$out/edge.zig" --test-filter 'independent C converter'
    "$out/host-test" "$dest"
    python3 -B "$src/verify.py"
fi
