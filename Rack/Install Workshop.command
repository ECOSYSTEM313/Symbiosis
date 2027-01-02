#!/bin/sh
# Add the workshop examples without replacing local edits.
set -eu
cd "$(dirname "$0")"
base="${HOME:?}/Music/Symbiosis"
mkdir -p "$base/Premade" "$base/Presets/Chains"
for src in \
    "Witch King/Witch King Claw.symbiosis-chain" \
    "Witch King/Witch King Hive.symbiosis-chain" \
    "Witch King/Witch King Relay.symbiosis-chain" \
    "Witch King/Witch King Velvet.symbiosis-chain" \
    "Witch King/Witch King.symbiosis-chain" \
    "BODE 21/BODE 21 Choir.symbiosis-chain" \
    "BODE 21/BODE 21 Drift.symbiosis-chain" \
    "BODE 21/BODE 21.symbiosis-chain" \
    "BODE 21/Charge Wheel.premade" \
    "BODE 21/Formant Loom.premade" \
    "BODE 21/Fourfold.premade" \
    "BODE 21/Moving Glass.premade" \
    "Daphne EX/Ink Reader.premade" \
    "Daphne EX/Reel Room.premade" \
    "Daphne EX/Daphne EX.symbiosis-chain" \
    "Digitalis X/Iris Stack.premade" \
    "Digitalis X/Digitalis X.symbiosis-chain" \
    "Substation 01/Copper Sub.premade" \
    "Substation 01/Substation 01.symbiosis-chain" \
    "Scorpio 900/Stellar Cross.premade" \
    "Scorpio 900/Scorpio 900.symbiosis-chain" \
    "Faraday 1X/Vowel Ladder.premade" \
    "VIDAR E1/Folded Halo.premade" \
    "VIDAR E1/Folded Ramp.premade" \
    "Faraday 1X/Faraday 1X.symbiosis-chain" \
    "VIDAR E1/VIDAR E1.symbiosis-chain"; do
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
