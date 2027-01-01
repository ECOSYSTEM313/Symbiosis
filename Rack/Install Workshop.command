#!/bin/sh
# Add the five examples without replacing local edits.
set -eu
cd "$(dirname "$0")"
base="${HOME:?}/Music/Symbiosis"
mkdir -p "$base/Premade" "$base/Presets/Chains"
for src in "Faraday 1X/Vowel Ladder.premade" "VIDAR E1/Folded Halo.premade" "VIDAR E1/Folded Ramp.premade" "Faraday 1X/Faraday 1X.symbiosis-chain" "VIDAR E1/VIDAR E1.symbiosis-chain"; do
    case "$src" in
        *.premade) dst="$base/Premade/${src##*/}" ;;
        *) dst="$base/Presets/Chains/${src##*/}" ;;
    esac
    if [ -e "$dst" ] || [ -L "$dst" ]; then
        printf 'Kept %s\n' "$dst"
    else
        cp -n "$src" "$dst"
        printf 'Installed %s\n' "$dst"
    fi
done
