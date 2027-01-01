#!/bin/sh
# Exercise the real installer without touching the user's preset library.
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp"
root="$HOME/Music/Symbiosis/Presets"
./Tools/install_presets.sh >/dev/null
for file in Presets/*.symbiosis-preset; do
    case "${file##*/}" in
        Putney\ *) folder="Putney" ;;
        Meridian\ *) folder="Meridian 25-26" ;;
        Pacific\ *.symbiosis-preset) folder=${file##*/Pacific }; folder=${folder%.symbiosis-preset} ;;
        R\ VCO\ *) folder="R Series VCO" ;;
        R\ VCF\ *) folder="R Series VCF" ;;
        C4\ *) folder="C4 Forge" ;;
        D1\ *) folder="D1 Pressure" ;;
        C3\ *.symbiosis-preset) folder="C3 Dynamics" ;;
        C2\ *.symbiosis-preset) folder="C2 Saturation" ;;
        C1.symbiosis-preset) folder="Lyra F46" ;;
        Rev.symbiosis-preset|Rev\ *.symbiosis-preset) folder="Rev" ;;
        *) folder="CL1 Morph" ;;
    esac
    cmp "$file" "$root/$folder/CL1/${file##*/}"
done
test ! -e "$root/CL1 Morph/CL1/Rev.symbiosis-preset"
test ! -e "$root/CL1 Morph/CL1/C1.symbiosis-preset"
printf 'artist edit\n' > "$root/Rev/CL1/Rev.symbiosis-preset"
./Tools/install_presets.sh >/dev/null
test "$(cat "$root/Rev/CL1/Rev.symbiosis-preset")" = "artist edit"
echo "Preset routing and preservation passed"
