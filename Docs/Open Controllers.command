#!/bin/sh
# Pick the local controller build explicitly, even if another app is registered.
set -eu
cd "$(dirname "$0")/.."
bundle="$PWD/zig-out/controllers/Symbiosis.app"
if [ ! -x "$bundle/Contents/MacOS/Symbiosis" ]; then
    printf '%s\n' 'Build the controller version from the Symbiosis project folder first.' \
        'CL1/Tools/zig build install -Doptimize=ReleaseSafe -p zig-out/controllers'
    exit 1
fi
project="Push 1 Session.symbiosis"
if [ "${1:-}" = --xl ]; then project="Launch Control XL Session.symbiosis"; fi
exec /usr/bin/open "$bundle" --args "$PWD/Docs/$project"
