#!/bin/sh
set -eu
cd "$(dirname "$0")"
bundle="$PWD/../zig-out/cl1/Symbiosis.app"
if [ ! -x "$bundle/Contents/MacOS/Symbiosis" ]; then
    printf '%s\n' 'Build the shared app first using CL1/Guides/Integration.md.'
    exit 1
fi
exec /usr/bin/open -n "$bundle" --args "$PWD/R1 and R2.symbiosis"
