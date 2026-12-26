"""Bakes the signs of the score from a music font that follows SMuFL, as coverage masks.

    python3 tools/signs.py Bravura.otf src/app/assets/signs.bin

For every size and every sign, in the order below: left, top, width and height as signed
16-bit numbers and where its mask begins as an unsigned 32-bit one, all with the low byte
first. Then come the masks, one byte per device pixel. Left and top count from the origin
of the sign, on the line or in the space that it stands on.
"""
import struct
import sys

from PIL import Image, ImageDraw, ImageFont

# Device pixels from one line of the staff to the next.
SPACES = (12, 16, 20)
SIGNS = (
    [0xE050, 0xE062, 0xE069]  # clefs
    + list(range(0xE080, 0xE08A))  # numbers of the meter
    + [0xE0A2, 0xE0A3, 0xE0A4, 0xE0A7, 0xE0A8, 0xE0A9]  # heads, then crosses
    + [0xE240, 0xE241, 0xE242, 0xE243, 0xE244, 0xE245]  # flags, up and down
    + [0xE264, 0xE260, 0xE261, 0xE262, 0xE263]  # two flats to two sharps
    + [0xE1E7]  # the dot
    + [0xE4E3, 0xE4E4, 0xE4E5, 0xE4E6, 0xE4E7, 0xE4E8]  # rests
    + [0xE4A2, 0xE4A3, 0xE4A4, 0xE4A5, 0xE4A0, 0xE4A1, 0xE4AC, 0xE4AD, 0xE4A6, 0xE4A7]  # touches, above and below
    + [0xE520, 0xE521, 0xE522]  # p, m, f
    + [0xE883]  # the three of a triplet
)


def main(font_path, out_path):
    table, masks = b"", b""
    for space in SPACES:
        font = ImageFont.truetype(font_path, space * 4)
        for code in SIGNS:
            left, top, right, bottom = font.getbbox(chr(code), anchor="ls")
            left, top, right, bottom = left - 1, top - 1, right + 1, bottom + 1
            image = Image.new("L", (right - left, bottom - top), 0)
            ImageDraw.Draw(image).text((-left, -top), chr(code), font=font, fill=255, anchor="ls")
            # Nothing but the sign itself.
            box = image.getbbox() or (0, 0, 1, 1)
            image = image.crop(box)
            table += struct.pack("<hhhhI", left + box[0], top + box[1], image.width, image.height, len(masks))
            masks += image.tobytes()
    with open(out_path, "wb") as f:
        f.write(table + masks)
    print(len(SIGNS), "signs,", len(table) + len(masks), "bytes")


main(*sys.argv[1:])
