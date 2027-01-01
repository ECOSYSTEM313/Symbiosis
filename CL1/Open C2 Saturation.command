#!/bin/sh
set -eu
cd "$(dirname "$0")"
bundle="$PWD/../zig-out/cl1-c2/Symbiosis.app"
if [ ! -x "$bundle/Contents/MacOS/Symbiosis" ]; then
    echo 'Build this preview using CL1/Guides/C2 Saturation.md first.'
    exit 1
fi
exec /usr/bin/open -n "$bundle" --args "$PWD/C2 Saturation.symbiosis"
