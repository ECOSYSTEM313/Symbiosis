#!/bin/sh
set -eu
cd "$(dirname "$0")"
bundle="$PWD/../zig-out/cl1-rev/Symbiosis.app"
if [ ! -x "$bundle/Contents/MacOS/Symbiosis" ]; then
    echo 'Build this preview using CL1/Guides/Rev and Great Basin.md first.'
    exit 1
fi
exec /usr/bin/open -n "$bundle" --args "$PWD/Rev and Great Basin.symbiosis"
