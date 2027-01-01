#!/bin/sh
# Rebuild in a disposable checkout, run simulator tests and compare the exact
# SysEx reply used by the DAW tests. No USB, downloader or firmware packer.
set -eu
root=$(cd "$(dirname "$0")/../.." && pwd)
repo=${1:-"$root/../Symbiosis-PRO-8000"}
base=8e007450674e835f56824b70f57b86ef09c093db
scratch=$(mktemp -d "${TMPDIR:-/tmp}/symbiosis-pro8000.XXXXXXXX")
trap 'rm -rf "$scratch"' EXIT
git -C "$repo" archive --format=tar -o "$scratch/base.tar" "$base"
cd "$scratch"
tar -xf base.tar
git apply --check "$root/hardware/pro-8000/symbiosis.patch"
git apply "$root/hardware/pro-8000/symbiosis.patch"
# The simulator runs 'zig cc'. Put the actual compiler on PATH, not the
# version selector, which itself resolves zig on PATH.
ZIG=${ZIG:-"$root/CL1/Tools/zig"}
export ZIG
compiler=$("$ZIG" env | awk -F '"' '/.zig_exe =/ {print $2; exit}')
test -x "$compiler"
PATH="$(dirname "$compiler"):$PATH"
export PATH
scripts/build.sh --no-pack
python3 tools/test_panel.py SymbiosisSnapshot SymbiosisScatter
python3 - "$root/src/app/ui/pro800_snapshot.bin" "$root/src/app/ui/pro800_voices.zig" <<'PY'
import sys
from pathlib import Path
sys.path.insert(0, "tools")
from test_panel import SymbiosisSnapshot, SymbiosisScatter, CV_FIL1, CV_PER_SEMITONE
import re
test = SymbiosisSnapshot("test_effective_knobs_and_preserved_raw_patch")
test.setUp()
try:
    message = test.fixture()
finally:
    test.tearDown()
if message != Path(sys.argv[1]).read_bytes():
    raise SystemExit("Firmware reply differs from DAW test fixture")
print(f"Simulator and DAW agree on all {len(message)} bytes.")
# Compare the actual simulated control voltages with the DAW preview at
# maximum settings. Allow one step for rounding at the DAC.
source = Path(sys.argv[2]).read_text().split("const cents =", 1)[1].split("};", 1)[0]
rows = re.findall(r"\.\{\s*(-?\d+),\s*(-?\d+),\s*(-?\d+)\s*\}", source)
if len(rows) != 8:
    raise SystemExit("Expected eight voices in the DAW preview")
test = SymbiosisScatter("test_fixed_per_voice_balanced_bounded_and_reversible")
test.setUp()
try:
    test.send(0, 16383)
    test.send(1, 16383)
    changes = test.changes()
    for voice, row in enumerate(rows):
        for base, cents in zip((0, 8, CV_FIL1), row):
            expected = int(cents) * CV_PER_SEMITONE / 100
            if abs(changes[base + voice] - expected) > 1:
                raise SystemExit(f"Voice {voice + 1}, CV {base} differs from DAW preview")
finally:
    test.tearDown()
print("All 24 voice offsets agree with the preview within one DAC step.")
PY
if [ -f "$repo/build/pro800.bin" ]; then
    cmp build/pro800.bin "$repo/build/pro800.bin"
    echo 'Firmware matches the sibling build byte for byte.'
fi
