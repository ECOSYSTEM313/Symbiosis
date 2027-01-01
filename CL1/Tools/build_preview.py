"""Build an offline audition page using the native S4 source and a local CL1M."""
import base64
from pathlib import Path
import struct
import subprocess
import shutil
import tempfile
import zlib

root = Path(__file__).resolve().parents[1]
engine = root.parent / "src/rack/cl1"
data = (engine / "synth4.cl1m").read_bytes()
dest = root / "Preview/S5.html"
if (len(data) != 56788 or struct.unpack_from("<4sIII", data) != (b"CL1M", 0x53594E04, 0, 14192)
        or zlib.crc32(data[:-4]) != int.from_bytes(data[-4:], "little")
        or not all(abs(x) <= 64 for x, in struct.iter_unpack("<f", data[16:-4]))):
    raise ValueError("Invalid S4 checkpoint")
with tempfile.TemporaryDirectory() as tmp:
    # Give the bridge its expected import layout without maintaining a second engine.
    shutil.copyfile(root / "Tools/morph_web.zig", Path(tmp) / "morph_web.zig")
    shutil.copytree(engine, Path(tmp) / "music")
    wasm = Path(tmp) / "s5.wasm"
    subprocess.run([root / "Tools/zig", "build-exe", "morph_web.zig", "-target",
                    "wasm32-freestanding", "-O", "ReleaseSmall", "-fno-entry", "-rdynamic",
                    f"-femit-bin={wasm}"], cwd=tmp, check=True)
    page = (root / "Tools/morph.html").read_text()
    for tag, payload in (("WASM", wasm.read_bytes()), ("MODEL", data[16:-4])):
        page = page.replace("@@" + tag + "@@", base64.b64encode(payload).decode())
    dest.write_text(page)
