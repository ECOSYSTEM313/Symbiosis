"""Package the same Lab compiler and target templates without the desktop app."""
from pathlib import Path
import shutil
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[2]
PREFIX = "Symbiosis-Modular/"
START = """# Symbiosis Modular

Open [the Lab](Docs/Modular-Lab.html) in a browser. Choose Glass Reed, press
Start and move Bite. Save Protein downloads a copy with your knob settings.

[The guide](Docs/MODULAR.md) covers the tools and every board.
Three editable Zig projects are in examples/. Try this from this folder
with Zig 0.17.1 and Python 3.9 or newer.

```sh
zig build modular -- list
zig build modular -- export examples/glass_reed/source.protein --target web --out my-reed
```

Open my-reed/preview.html to hear it. Keep the rest of this folder together.
Board SDKs are separate downloads. No firmware images are included.
"""


def package(path, html, examples):
    path = path.expanduser().absolute()
    # Select source files only. Exclude caches, SDKs and local build products.
    files = [Path(s) for s in ("LICENSE", "Docs/MODULAR.md", "Docs/MAX_PUSH_MOVE.md",
                               "src/app/assets/modular-lab.png", "tools/modular.py",
                               "tools/test_modular.py", "tools/test_genexpr.py", "tools/test_max.py")]
    for tree in ("src/protein", "src/analog"):
        files.extend(sorted(p.relative_to(ROOT) for p in (ROOT/tree).glob("*.zig")))
    for p in sorted((ROOT/"hardware/modular").rglob("*")):
        if (p.name in ("CMakeLists.txt", "Makefile") or
                p.suffix in (".py", ".zig", ".c", ".cpp", ".h", ".hpp", ".cmake", ".in", ".md", ".html")):
            files.append(p.relative_to(ROOT))
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=path.parent) as work:
        archive = Path(work)/"kit.zip"
        with zipfile.ZipFile(archive, "x", zipfile.ZIP_DEFLATED) as out:
            def put(name, data):
                info = zipfile.ZipInfo(PREFIX+str(name))
                info.compress_type = zipfile.ZIP_DEFLATED
                out.writestr(info, data)
            for f in files:
                put(f.as_posix(), (ROOT/f).read_bytes())
            put("README.md", START)
            put("build.zig", (ROOT/"hardware/modular/kit.zig").read_bytes())
            put("Docs/Modular-Lab.html", html)
            for f in sorted(examples.rglob("*")):
                if f.is_file():
                    put("examples/"+f.relative_to(examples).as_posix(), f.read_bytes())
        # Keep an existing artist archive intact, even if created during the build.
        with path.open("xb") as dst, archive.open("rb") as src:
            shutil.copyfileobj(src, dst)
