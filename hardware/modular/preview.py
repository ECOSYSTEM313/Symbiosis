"""Compile the editable Zig device into a self-contained Web Audio preview."""
import base64
import json
from pathlib import Path
import shutil
import subprocess
import tempfile
import emit

KIT = Path(__file__).parent


def compile_device(root, p, chosen, zig, text):
    with tempfile.TemporaryDirectory() as folder:
        work = Path(folder)
        for path in (KIT/"targets/zig").glob("*.zig"):
            shutil.copy2(path, work)
        shutil.copy2(KIT/"preview.zig", work)
        emit.translate(zig, root/"sym_device.h", "wasm32-freestanding", work/"dsp.zig")
        subprocess.run([zig, "build-exe", "preview.zig", "-target", "wasm32-freestanding",
                        "-fno-entry", "-rdynamic", "-Osmall", "-femit-bin=lab.wasm"], cwd=work, check=True)
        return dict(title=p["title"], kind=p["sort"], controls=chosen, source=text,
                    wasm=base64.b64encode((work/"lab.wasm").read_bytes()).decode())


def page(devices):
    literal = json.dumps(devices, ensure_ascii=True, separators=(",", ":")).replace("<", r"\u003c")
    html = (KIT/"preview.html").read_text().replace("/*DEVICE*/", literal)
    notice = (KIT.parents[1]/"LICENSE").read_text().rstrip()
    return html + "\n<!-- Symbiosis preview runtime\n" + notice + "\n-->\n"
