#!/bin/sh
set -eu
cd "$(dirname "$0")"
bundle="$PWD/../../zig-out/Symbiosis.app"
if [ ! -x "$bundle/Contents/MacOS/Symbiosis" ]; then
    echo 'Build the main application using Rack/Cardea6/README.md first.'
    exit 1
fi
exec /usr/bin/open -n "$bundle" --args "$PWD/Cardea6 Matrix.symbiosis"
