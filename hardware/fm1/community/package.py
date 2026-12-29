#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-or-later
"""Assemble host-tested projects, browser applications and RemoteFM1 builds."""
import argparse
from html import escape
import json
from pathlib import Path
import shutil
import subprocess
from tempfile import TemporaryDirectory
import zipfile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
NAMES = ("pocket", "analog", "lofi", "noise", "phase", "trio", "wheel")


def instrument_page(path, build):
    # Keep the upstream page's MPL notice. All changes are in the distributed HTML.
    info = json.loads((build / "rfm1" / "manifest.json").read_text())
    name, short = escape(info["name"]), info["id"]
    page = path.read_text()
    page = page.replace(f"<title>{short} in the browser</title>",
                        f'<title>{name} · Symbiosis</title>\n<link rel="icon" href="data:,">')
    page = page.replace(f"<h1>{short}</h1>", f'<h1>{name}</h1>'
                        '<nav><a href="../">← All instruments</a></nav>')
    page = page.replace("</style>", """
/* Symbiosis preview navigation and colors */
:root:not([data-theme="light"]) {
    --ground:#0d121d; --ink:#f1f5fa; --muted:#acbed0; --teal:#41dfc3;
    --accent:#ffb85c; --card:#172131; --rule:#30425a; color-scheme:dark;
}
body > header { padding-bottom:16px }
header nav a { color:var(--teal); font-weight:600; text-decoration:none }
</style>""")
    # Use the system reader without making requests for the optional speech engine.
    page = page.replace('<label><input type="radio" name="speak" value="voice"> Built-in voice</label>', '')
    page = page.replace('["sr", "voice", "off"]', '["sr", "off"]')
    page = page.replace('import("./reader/words.js").then((m) => { spoken = m.spoken; return m; }).catch(() => null)',
                        'Promise.resolve(null)')
    path.write_text(page)


def tracked(root, *patterns):
    files = subprocess.check_output(["git", "-C", str(root), "ls-files", "-z", "--", *patterns])
    return [p.decode() for p in files.split(b"\0") if p]


def pack(dst, kit, base, zig):
    def copy(source, relative):
        if source.is_symlink() or not source.is_file():
            raise ValueError(f"Expected regular file: {source}")
        target = dst / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy(source, target)

    for name in ("Read me.txt", "preview.py", "Preview.command"):
        copy(HERE / name, name)
    copy(HERE / "index.html", "web/index.html")
    copy(HERE / "NOTICES.md", "Sources/NOTICES.md")
    copy(ROOT / "LICENSE", "LICENSE")
    for rel in ("hardware/fm1", "hardware/fm1/community", "hardware/fm1/tests", "tools/fm1-community",
                "src/fm1/felucca", "src/fm1"):
        for src in (ROOT / rel).iterdir():
            if src.suffix in (".c", ".h", ".toml", ".mjs", ".py", ".tsv", ".md", ".txt", ".command", ".html") or src.name in ("engines.zig", "LICENSE"):
                copy(src, Path(rel) / src.name)
    for n in NAMES:
        project = kit / n
        build = project / "build"
        inputs = ["LICENSE", "README.txt", "app.h", "app.c", "sym_fm1.c", "sym_fm1.h",
                  "sym_patch.h", "fm1.toml", "words.tsv"]
        if n != "pocket":
            inputs.append("FELUCCA-LICENSE.txt")
        for filename in inputs:
            copy(project / filename, Path("Projects") / n / filename)
        package, = (build / "rfm1").glob("*.rfm1")
        copy(package, Path("RemoteFM1") / package.name)
        for source in (build / "emu").rglob("*"):
            rel = source.relative_to(build / "emu")
            if source.is_file() and rel.parts[0] not in ("o2", "web", "reader"):
                copy(source, Path("web") / n / rel)
        instrument_page(dst / "web" / n / "index.html", build)
    for filename in ("bank-a.png", "bank-b.png"):
        copy(kit / "pocket" / "build" / "host" / filename, Path("web") / filename)
    for src in (kit / "pocket" / "web" / "words").glob("*.json"):
        copy(src, Path("web/words") / src.name)
    vendor = Path("Sources/fm1-base")
    for name in tracked(base, "CREDITS.md", "LICENSING.md", "LICENSE", "LICENSES", "NOTICE",
                        "assets/fonts", "include", "host/plat_host.c", "host/rfm1.c", "web/emu",
                        "web/fonts", "web/fm1panel.js", "lib/sense.c", "lib/touch.c", "lib/touch.h",
                        "device/announce.c", "device/batt_volts.h", "device/gfx.c", "device/companion.c",
                        "device/plat_xdata2.h", "device/uac_mix.h", "device/crashlog.c", "device/dbgstats.c",
                        "device/fm1_flash_ok.h", "docs/COMPANION.md", "tools/toolchain.lock",
                        "tools/boot_pack.py", "tools/build.py", "tools/firmware_json.py", "tools/fm1_companion.py",
                        "tools/fm1_install.py", "tools/fm1pkg_make.py", "tools/fm1ports.py",
                        "tools/gen_font.py", "tools/gen_words.py", "tools/lz4blk.py", "tools/rfm1_pack.py"):
        copy(base / name, vendor / name)
        if name.startswith("web/fonts/"):
            copy(base / name, name)
    for name in tracked(base / "bsp", "LICENSE", "NOTICE", "LICENSES", "LICENSING.md", "docs/CPU.md"):
        copy(base / "bsp" / name, vendor / "bsp" / name)
    copy(zig / "LICENSE", "Sources/zig/LICENSE")
    for notice in (zig / "lib" / "libc" / "wasi").glob("LICENSE*"):
        copy(notice, Path("Sources/zig/wasi") / notice.name)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("kit", type=Path, help="directory with seven built projects")
    parser.add_argument("--base", type=Path, required=True)
    parser.add_argument("--zig", type=Path, default=Path(shutil.which("zig") or "zig").resolve().parent)
    parser.add_argument("--out", type=Path, default=ROOT / "zig-out" / "Symbiosis-FM1-Community.zip")
    args = parser.parse_args()
    with TemporaryDirectory() as temp:
        folder = Path(temp) / "Symbiosis-FM1"
        pack(folder, args.kit, args.base, args.zig)
        args.out.parent.mkdir(parents=True, exist_ok=True)
        with zipfile.ZipFile(args.out, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
            for file in sorted(folder.rglob("*")):
                if file.is_file():
                    z.write(file, file.relative_to(folder.parent))
    print(args.out)


if __name__ == "__main__":
    main()
