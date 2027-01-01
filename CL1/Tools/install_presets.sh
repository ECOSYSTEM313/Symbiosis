#!/bin/sh
# The native preset browser scans this subfolder. Preserve any edited copies.
set -eu
cd "$(dirname "$0")/.."
for file in Presets/*.symbiosis-preset; do
    kind=$(plutil -extract device.kind raw -o - "$file")
    case "$kind" in
        cl1_morph) device="CL1 Morph" ;;
        putney) device="Putney" ;;
        meridian) device="Meridian 25-26" ;;
        dual258) device="Tide 258" ;;
        quad281) device="Rise 281" ;;
        gate292) device="Glow 292" ;;
        math257) device="Kite 257" ;;
        stage245) device="Dune 245" ;;
        space227) device="Orbit 227" ;;
        follow230) device="Trace 230" ;;
        shift285) device="Mirage 285" ;;
        bands296) device="Prism 296" ;;
        r_vco) device="R Series VCO" ;;
        r_vcf) device="R Series VCF" ;;
        ir3109) device="Lyra F46" ;;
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
