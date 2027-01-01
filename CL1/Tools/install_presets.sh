#!/bin/sh
# The native preset browser scans this subfolder. Preserve any edited copies.
set -eu
cd "$(dirname "$0")/.."
for file in Presets/*.symbiosis-preset; do
    kind=$(plutil -extract device.kind raw -o - "$file")
    case "$kind" in
        cl1_morph) device="CL1 Morph" ;;
        putney) device="Fons4" ;;
        meridian) device="Cardea6" ;;
        dual258) device="Pales3 Tide" ;;
        quad281) device="Pales3 Rise" ;;
        gate292) device="Pales3 Glow" ;;
        math257) device="Pales3 Kite" ;;
        stage245) device="Pales3 Dune" ;;
        space227) device="Pales3 Orbit" ;;
        follow230) device="Pales3 Trace" ;;
        shift285) device="Pales3 Mirage" ;;
        bands296) device="Pales3 Prism" ;;
        r_vco) device="Pluto1 VCO" ;;
        r_vcf) device="Pluto1 VCF" ;;
        ir3109) device="Pluto1 OTA" ;;
        c4_forge) device="C4 Forge" ;;
        d1_pressure) device="D1 Pressure" ;;
        c3_dynamics) device="C3 Dynamics" ;;
        c2_saturation) device="C2 Saturation" ;;
        rev) device="Rev" ;;
        *) printf 'Unknown preset device %s in %s\n' "$kind" "$file" >&2; exit 1 ;;
    esac
    target="$HOME/Music/Symbiosis/Presets/$device/CL1"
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
./Repeater/install_presets.sh
./Memory/install_presets.sh
