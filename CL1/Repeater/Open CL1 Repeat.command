#!/bin/sh
# Open a new instance so existing projects in an older build stay open.
set -eu
cd "$(dirname "$0")"
bundle="$PWD/../../zig-out/cl1/Symbiosis.app"
if [ ! -x "$bundle/Contents/MacOS/Symbiosis" ]; then
    bundle="$PWD/../../zig-out/cl1-r2/Symbiosis.app"
fi
if [ ! -x "$bundle/Contents/MacOS/Symbiosis" ]; then
    bundle="$PWD/../../zig-out/cl1-repeat/Symbiosis.app"
fi
if [ ! -x "$bundle/Contents/MacOS/Symbiosis" ]; then
    printf '%s\n' 'Build the preview first using the instructions in CL1/Repeater/README.md.'
    exit 1
fi
exec /usr/bin/open -n "$bundle" --args "$PWD/CL1 Repeat.symbiosis"
