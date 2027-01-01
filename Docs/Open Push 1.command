#!/bin/sh
# Open the Push build explicitly so macOS cannot pick an older registered app.
set -eu
cd "$(dirname "$0")/.."
bundle="$PWD/zig-out/push1/Symbiosis.app"
if [ ! -x "$bundle/Contents/MacOS/Symbiosis" ]; then
    printf '%s\n' 'Build the Push version from the Symbiosis project folder first.' \
        'CL1/Tools/zig build install -Doptimize=ReleaseSafe -p zig-out/push1'
    exit 1
fi
exec /usr/bin/open -n "$bundle" --args "$PWD/Docs/Push 1 Session.symbiosis"
