"""Package the xd's directory, manifest and raw Thumb image as a Korg unit."""

import json
import struct
import sys
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo


def validate(manifest, image):
    h = json.loads(manifest)["header"]
    if (h["platform"], h["module"], h["api"]) != ("minilogue-xd", "osc", "1.1-0"):
        raise ValueError("Wrong Korg target")
    if h["num_param"] != len(h["params"]) or not 0 <= h["num_param"] <= 6:
        raise ValueError("Invalid parameter count")
    for label, low, high, units in h["params"]:
        if not (0 < len(label.encode("ascii")) <= 10 and 0 <= low < high <= 100 and units == "%"):
            raise ValueError("Expected a short unipolar percentage parameter")
    if not 64 < len(image) <= 28 * 1024 or len(image) % 4:
        raise ValueError("Invalid image size")
    if image[:16] != struct.pack("<4sIB7x", b"UOSC", 0x10100, 2) or any(image[44:64]):
        raise ValueError("Bad oscillator hook table")
    for ptr in struct.unpack_from("<7I", image, 16):
        if not (ptr & 1 and 0x20000040 < ptr < 0x20000000 + len(image)):
            raise ValueError("Hook outside the loaded Thumb program")


def package(payload, destination, manifest=None):
    if manifest is None:
        manifest = Path(__file__).with_name("manifest.json").read_bytes()
    image = payload.read_bytes()
    validate(manifest, image)
    root = destination.stem + "/"
    # As in the SDK, the one enclosing directory matches the archive stem.
    # Use fixed ZIP timestamps so identical builds leave the file untouched.
    with ZipFile(destination, "w") as archive:
        folder = ZipInfo(root)
        folder.external_attr = (0o40755 << 16) | 0x10
        archive.writestr(folder, b"")
        for name, data in [("manifest.json", manifest), ("payload.bin", image)]:
            entry = ZipInfo(root + name)
            entry.external_attr = 0o100644 << 16
            archive.writestr(entry, data, compress_type=ZIP_DEFLATED)
    with ZipFile(destination) as archive:
        validate(archive.read(root + "manifest.json"), archive.read(root + "payload.bin"))
    print(f"{destination.name} contains a {len(image)}-byte oscillator image")


if __name__ == "__main__":
    package(Path(sys.argv[1]), Path(sys.argv[2]))
