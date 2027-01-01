#!/bin/sh
# Use an explicitly supplied IR, dimensions, and an isolated preset library.
set -eu
if [ "$#" != 4 ]; then
    echo 'Usage: test_calibrate_rev.sh ROOM.wav WIDTH DEPTH HEIGHT' >&2
    exit 1
fi
export CAPTURE="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
export METRES="$2 $3 $4"
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp"
export PATH="$tmp:$PATH"
cat >"$tmp/osascript" <<'STUB'
#!/bin/sh
case "$2" in
    *'choose file'*) echo "$CAPTURE" ;;
    *'Enter width'*) echo "$METRES" ;;
    *'New preset name'*) echo 'Room test' ;;
    *) exit 1 ;;
esac
STUB
chmod +x "$tmp/osascript"
./Calibrate\ Rev.command
file="$tmp/Music/Symbiosis/Presets/Rev/CL1/Room test.symbiosis-preset"
test "$(plutil -extract device.kind raw -o - "$file")" = rev
test "$(plutil -extract device.settings.12.name raw -o - "$file")" = MIX
! grep -F -q "$CAPTURE" "$file" || exit 1
cp "$file" "$tmp/original"
if ../zig-out/cl1-rev2/Symbiosis.app/Contents/MacOS/Symbiosis fit-rev "$CAPTURE" "$file" "$2" "$3" "$4" 2>"$tmp/error"; then
    exit 1
fi
grep -q PathAlreadyExists "$tmp/error"
cmp "$tmp/original" "$file"
echo 'Rev calibration and overwrite protection passed'
