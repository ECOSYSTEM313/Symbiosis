"""Bakes the letters that font.bin lacks, and all letters in the large size of the stage.

    python3 tools/letters.py JetBrainsMono-SemiBold.ttf src/app/assets/letters.bin

First come the letters in EXTRA for each of the three faces of font.bin, then the large
face with the printable ASCII letters, the signs in SIGNS and those in EXTRA. A letter is
a coverage mask of one cell, row by row, with half a byte per device pixel and the left
one in the high half. A row with an odd width ends with half a byte of nothing.
"""
import sys

from PIL import Image, ImageDraw, ImageFont

EXTRA = [chr(c) for c in range(0xA1, 0x180)] + list("‘’“”–—…")
SIGNS = list("·×→←▶■●▾")
# Width and height of a cell, the size of the font and where its base line is.
FACES = ((12, 26, 20, 20), (13, 28, 22, 22), (15, 32, 25, 25))
STAGE = (32, 68, 53, 52)


def mask(font, cell, char):
    w, h, _, base = cell
    image = Image.new("L", (w, h))
    ImageDraw.Draw(image).text((w / 2, base), char, fill=255, font=font, anchor="ms")
    bits = image.tobytes()
    out = bytearray()
    for y in range(h):
        row = [(x + 8) // 17 for x in bits[y * w : (y + 1) * w]] + [0] * (w % 2)
        out += bytes(row[i] << 4 | row[i + 1] for i in range(0, len(row), 2))
    return bytes(out)


def main():
    source, target = sys.argv[1:]
    out = bytearray()
    for cell in FACES:
        font = ImageFont.truetype(source, cell[2])
        for c in EXTRA:
            out += mask(font, cell, c)
    font = ImageFont.truetype(source, STAGE[2])
    for c in [chr(c) for c in range(32, 127)] + SIGNS + EXTRA:
        out += mask(font, STAGE, c)
    open(target, "wb").write(out)
    print(len(out), "bytes")


main()
