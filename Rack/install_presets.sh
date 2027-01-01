#!/bin/sh
# The native preset browser scans this subfolder. Preserve any edited copies.
set -eu
cd "$(dirname "$0")"
for file in */Presets/*.symbiosis-preset; do
    kind=$(plutil -extract device.kind raw -o - "$file")
    case "$kind" in
        fons4) device="Fons4" ;;
        cardea6) device="Cardea6" ;;
        pales3_tide) device="Pales3 Tide" ;;
        pales3_rise) device="Pales3 Rise" ;;
        pales3_glow) device="Pales3 Glow" ;;
        pales3_kite) device="Pales3 Kite" ;;
        pales3_dune) device="Pales3 Dune" ;;
        pales3_orbit) device="Pales3 Orbit" ;;
        pales3_trace) device="Pales3 Trace" ;;
        pales3_mirage) device="Pales3 Mirage" ;;
        pales3_prism) device="Pales3 Prism" ;;
        pluto1_vco) device="Pluto1 VCO" ;;
        pluto1_vcf) device="Pluto1 VCF" ;;
        *) printf 'Unknown preset device %s in %s\n' "$kind" "$file" >&2; exit 1 ;;
    esac
    target="$HOME/Music/Symbiosis/Presets/$device/Rack"
    mkdir -p "$target"
    dest="$target/${file##*/}"
    if [ -e "$dest" ] || [ -L "$dest" ]; then
        cmp -s "$file" "$dest" || printf 'Kept edited preset %s\n' "$dest"
    else
        cp -n "$file" "$dest"
        cmp "$file" "$dest"
        printf 'Installed %s\n' "$dest"
    fi
done
