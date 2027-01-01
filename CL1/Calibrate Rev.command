#!/bin/sh
# Only the selected file is opened. Save directly to the existing Rev browser.
set -eu
cd "$(dirname "$0")"
exe="$PWD/../zig-out/cl1-rev2/Symbiosis.app/Contents/MacOS/Symbiosis"
if [ ! -x "$exe" ]; then
    echo 'Build the preview using CL1/Guides/Rev 2.md first.'
    exit 1
fi
response=$(osascript -e 'POSIX path of (choose file with prompt "Choose one room impulse response with a direct arrival and a complete tail")') || exit 0
dimensions=$(osascript -e 'text returned of (display dialog "Enter width, depth and height in metres, separated by spaces. Use a decimal point." default answer "8 12 4" with title "Calibrate Rev")') || exit 0
name=$(osascript -e 'text returned of (display dialog "New preset name" default answer "My room" with title "Calibrate Rev")') || exit 0
case "$name" in
    ''|.*|*/*|*:*) echo 'Please choose a simple preset name.'; exit 1 ;;
esac
read -r width depth height extra <<END
$dimensions
END
if [ -z "$height" ] || [ -n "$extra" ]; then
    echo 'Enter three measurements, for example 8 12 4.'
    exit 1
fi
folder="$HOME/Music/Symbiosis/Presets/Rev/CL1"
mkdir -p "$folder"
dest="$folder/$name.symbiosis-preset"
if [ -e "$dest" ]; then
    echo 'That preset already exists. Choose a different name.'
    exit 1
fi
"$exe" fit-rev "$response" "$dest" "$width" "$depth" "$height"
printf 'Saved %s\n' "$dest"
