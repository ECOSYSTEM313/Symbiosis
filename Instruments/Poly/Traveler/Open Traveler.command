#!/bin/sh
set -eu
cd "$(dirname "$0")"
app="$PWD/../../../zig-out/Symbiosis.app"
if [ ! -x "$app/Contents/MacOS/Symbiosis" ]; then
    echo 'Build Symbiosis using the instructions in Instruments/Poly/README.md first.'
    exit 1
fi
exec /usr/bin/open -n "$app" --args "$PWD/Sounds/Traveler Transit.symbiosis"
