"""Compile the editable Zig device into a self-contained Web Audio preview."""
import base64
import json
from pathlib import Path
import shutil
import subprocess
import tempfile

KIT = Path(__file__).parent


def build(root, p, chosen, zig):
    with tempfile.TemporaryDirectory() as folder:
        work = Path(folder)
        for path in (KIT/"targets/zig").glob("*.zig"):
            shutil.copy2(path, work)
        shutil.copy2(KIT/"preview.zig", work)
        with (work/"dsp.zig").open("wb") as out:
            subprocess.run([zig, "translate-c", "-target", "wasm32-freestanding",
                            (root/"sym_device.h").resolve()], stdout=out, check=True)
        subprocess.run([zig, "build-exe", "preview.zig", "-target", "wasm32-freestanding",
                        "-fno-entry", "-rdynamic", "-Osmall", "-femit-bin=lab.wasm"], cwd=work, check=True)
        data = dict(title=p["title"], kind=p["sort"], controls=chosen,
                    wasm=base64.b64encode((work/"lab.wasm").read_bytes()).decode())
    literal = json.dumps(data, ensure_ascii=True).replace("<", r"\u003c")
    (root/"preview.html").write_text((KIT/"preview.html").read_text().replace("/*DEVICE*/", literal))
