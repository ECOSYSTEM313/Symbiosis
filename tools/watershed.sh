#!/bin/sh
# Gets the network that Watershed takes sounds apart with, about 220 MB.
#
#   tools/watershed.sh [FOLDER]
#
# Without a folder it goes where Symbiosis looks for it by itself. The files come
# from the page of its authors, always in the same version. Only those are kept that
# are exactly what Symbiosis was tested with. If something breaks off, start it again:
# it goes on where it was.
set -eu

page=https://huggingface.co/archimickey/SubRoformer
version=52aec5eb034f06b897421de603b09622d83a9548
package=coreml/base-4stem-perceptual-200k-fp16-v1
usual="$HOME/Library/Application Support/Symbiosis/Watershed"
to=${1:-$usual}
# Another place that has the same files, such as file:///Volumes/Stick/network
from=${WATERSHED_FROM:-$page/resolve/$version/$package}

right() { [ -f "$1" ] && [ "$(shasum -a 256 <"$1" | cut -d ' ' -f 1)" = "$2" ]; }

echo "SubRoFormer, from $from"
echo "Its authors put it under the MIT licence. What is known about the songs that it"
echo "has learned from is in Docs/STEM_SEPARATION.md."
while read -r sum file; do
    if right "$to/$file" "$sum"; then
        echo "$file is there already."
        continue
    fi
    echo "$file"
    mkdir -p "$(dirname "$to/$file")"
    curl --fail --location --proto '=https,file' --proto-redir '=https' --retry 3 --continue-at - --progress-bar --output "$to/$file.part" "$from/$file"
    if ! right "$to/$file.part" "$sum"; then
        rm -f "$to/$file.part"
        echo "This is not the file that Symbiosis was tested with, so it is gone again." >&2
        exit 1
    fi
    mv -f "$to/$file.part" "$to/$file"
done <<'END'
392976e6ceecb1b34ed0fa4dcf359675820f53cab2f0980cf860941faee7cfb2 mask.mlmodelc/coremldata.bin
0631a70cd3b1281d89f621966189342436405735a7d5ae34b03203c42d9062a7 mask.mlmodelc/analytics/coremldata.bin
6d33b883d9ea922e42c01523a6abd9ef4e2c9f1a883f241aca65fa634b5eae9c mask.mlmodelc/model.mil
a9e5391dbb48895735b97a182209b3b1ec1f9bd42280530bbc5ad0fc91716f8e dsp.safetensors
aa37ceccd43d1f0f6d4d6918e2a322b242824fb9c8809e03ea483ef55125343c mask.mlmodelc/weights/weight.bin
END

echo "The network is in $to."
[ "$to" = "$usual" ] || echo "Choose this folder in Symbiosis with Create > Network for Watershed."
