#!/bin/sh
# The native preset browser scans this subfolder. Preserve any edited copies.
set -eu
cd "$(dirname "$0")/.."
target="$HOME/Music/Symbiosis/Presets/CL1 Morph/CL1"
mkdir -p "$target"
for file in Presets/*.symbiosis-preset; do
    dest="$target/${file##*/}"
    if [ -e "$dest" ] || [ -L "$dest" ]; then
        cmp -s "$file" "$dest" || printf 'Kept edited preset %s\n' "$dest"
    else
        cp -n "$file" "$dest"
        cmp "$file" "$dest"
        printf 'Installed %s\n' "$dest"
    fi
done
./Repeater/install_presets.sh
./Memory/install_presets.sh
