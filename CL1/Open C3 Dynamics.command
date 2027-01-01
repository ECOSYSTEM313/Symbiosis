#!/bin/sh
set -eu
cd "$(dirname "$0")"
bundle="$PWD/../zig-out/cl1-c3/Symbiosis.app"
if [ ! -x "$bundle/Contents/MacOS/Symbiosis" ]; then
    echo 'Build this preview using CL1/Guides/C3 Dynamics.md first.'
    exit 1
fi
exec /usr/bin/open -n "$bundle" --args "$PWD/C3 Dynamics.symbiosis"
