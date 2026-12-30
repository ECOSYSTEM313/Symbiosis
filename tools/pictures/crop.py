"""Cuts the device pictures out of the rack and writes them as PNG.

    python3 tools/pictures/crop.py /tmp/symbiosis-pictures OUTPUT_FOLDER

Needs numpy and Pillow. The input files are 3400 by 2600 pixels, as devices.zig draws them.
"""
import glob, os, sys
import numpy as np
from PIL import Image

PANEL = np.array([25, 28, 38], np.uint8)  # the colour of a device in the first skin
source, target = sys.argv[1], sys.argv[2]
os.makedirs(target, exist_ok=True)
for path in sorted(glob.glob(os.path.join(source, "*.raw"))):
    name = os.path.splitext(os.path.basename(path))[0]
    image = np.fromfile(path, np.uint8).reshape(2600, 3400, 4)[:, :, [2, 1, 0]]
    panel = (image == PANEL).all(axis=2)
    panel[:182] = False   # the bars above the rack
    panel[-160:] = False  # and the line below it
    filled = panel.sum(axis=1) > 120
    rows, y = [], 0
    while y < 2600:
        end = y
        while end < 2600 and filled[end] == filled[y]:
            end += 1
        if filled[y] and end - y > 40:
            rows.append((y, end))
        y = end
    # The devices are the last rows. A wide gap parts them from the song above.
    first = len(rows) - 1
    while first and rows[first][0] - rows[first - 1][1] < 60:
        first -= 1
    top, bottom = rows[first][0], rows[-1][1]
    columns = np.where(panel[top:bottom + 1].sum(axis=0) > 20)[0]
    pad = 14
    cut = image[max(0, top - pad):bottom + pad, max(0, columns[0] - pad):columns[-1] + pad]
    Image.fromarray(cut).save(os.path.join(target, name + ".png"), optimize=True)
    print(name, cut.shape[1], "x", cut.shape[0])
