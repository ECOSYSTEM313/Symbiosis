#!/bin/sh
set -eu
cd "$(dirname "$0")"
bundle="$PWD/../../zig-out/Symbiosis.app"
if [ ! -x "$bundle/Contents/MacOS/Symbiosis" ]; then
    echo 'Build the main application using Rack/Vesta1/Vesta1 Brass.md first.'
    exit 1
fi
exec /usr/bin/open -n "$bundle" --args "$PWD/Vesta1 Brass.symbiosis"
