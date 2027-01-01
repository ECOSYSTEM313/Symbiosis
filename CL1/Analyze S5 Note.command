#!/bin/sh
set -eu
cd "$(dirname "$0")"
exe="$PWD/../zig-out/cl1-s5-studio/s5-source"
if [ ! -x "$exe" ]; then
    echo 'Build the local analyzer using CL1/Guides/S5 Studio.md first.'
    exit 1
fi
source_file=$(osascript -e 'POSIX path of (choose file with prompt "Choose a single pitched note in WAV format")') || exit 0
hz=$(osascript -e 'text returned of (display dialog "Fundamental in Hz. For A3 enter 220." default answer "220" with title "S5 Studio")') || exit 0
offset=$(osascript -e 'text returned of (display dialog "Start of the steady part, in seconds" default answer "0.1" with title "S5 Studio")') || exit 0
name=$(osascript -e 'text returned of (display dialog "Name for the new preset" default answer "My spectrum" with title "S5 Studio")') || exit 0
case "$name" in
    ''|.*|*/*|*:*) echo 'Choose a simple preset name.'; exit 1 ;;
esac
folder="$HOME/Music/Symbiosis/Presets/CL1 Morph/CL1"
mkdir -p "$folder"
dest="$folder/$name.symbiosis-preset"
"$exe" "$source_file" "$hz" "$offset" "$dest"
printf 'Saved %s\n' "$dest"
