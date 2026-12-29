#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-or-later
"""Stage a Pulsar 8 board project or test/build a Symbiosis FM-1 source export."""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
BASE_REV = "7bc43d485ee4bc3e2735f05beab88d5e897e4940"
BOARD = ("app.c", "app.h", "words.tsv", "fm1.toml")
ENGINE = ("sym_fm1.c", "sym_fm1.h", "sym_patch.h")


def stage(core, out):
    sources = [HERE / f for f in BOARD] + [core / f for f in ENGINE]
    sources.append(core / "LICENSE" if (core / "LICENSE").exists() else ROOT / "LICENSE")
    for src in sources:
        if not src.is_file():
            raise SystemExit(f"Missing {src}. Run zig build fm1-core or choose --core src/fm1.")
    # A staged project is editable. Subsequent commands never overwrite local changes.
    if out.exists():
        if any(not (out / f.name).is_file() or (out / f.name).read_bytes() != f.read_bytes()
               for f in sources):
            raise SystemExit(f"{out} already exists. Use --app to build your edited copy or choose a new --out.")
    else:
        out.mkdir(parents=True)
        for src in sources:
            shutil.copyfile(src, out / src.name)
    print(f"Source   {out}", flush=True)


def test_host(base, app):
    host = app / "build" / "host"
    name = json.loads((app / "build" / "firmware.json").read_text())["id"]
    exe = str(host / (name + "_host"))
    subprocess.run([exe, str(HERE / "tests" / "check.txt"), str(host)], check=True, timeout=30)
    # The upstream Companion client talks only to the simulator's standard I/O.
    sys.path.insert(0, str(base / "tools"))
    import fm1_companion
    link = fm1_companion.ServeLink([exe, "--serve", str(host)])
    try:
        link.run(500)
        client = fm1_companion.Client(link, tries=1)
        info = client.hello()
        if info["params"] != 8 or info["files"] != 0 or client.groups() != ["A", "B"]:
            raise SystemExit(f"Unexpected Companion interface: {info}")
        params = client.params()
        ids = list(range(20, 28))
        if [p["id"] for p in params] != ids:
            raise SystemExit(f"Unexpected parameter IDs: {params}")
        startup = client.get(ids)
        for index, p in enumerate(params):
            if (not p["name"] or p["group"] != "AB"[index // 4] or
                    (p["min"], p["max"], p["default"]) != (0, 127, startup[p["id"]])):
                raise SystemExit(f"Inconsistent Companion description: {p}")
            if client.set(p["id"], index + 7) != index + 7:
                raise SystemExit(f"Companion write failed for {p['name']}")
        if client.get(ids) != dict(zip(ids, range(7, 15))):
            raise SystemExit("A parameter write affected a different parameter.")
        print("Companion round trip passed for " + ", ".join(p["name"] for p in params))
    finally:
        link.close()


def include_licenses(base, app):
    # Upstream finds LICENSE at the Git root or one directory above the
    # project. A DAW export has no Git repository and carries its own notices.
    sys.path.insert(0, str(base / "tools"))
    import rfm1_pack
    out = app / "build" / "rfm1"
    info = json.loads((out / "manifest.json").read_text())
    package = out / (info["id"] + "-" + info["version"] + ".rfm1")
    raw = package.read_bytes()
    problems, sections, _ = rfm1_pack.check(raw)
    if problems:
        raise SystemExit(str(problems))
    notices = [v for k, v in sections.items() if k.startswith("rfm1.license.")]
    files = [app / "LICENSE", base / "assets" / "fonts" / "Terminus-LICENSE.txt"]
    if (app / "FELUCCA-LICENSE.txt").is_file():
        files.append(app / "FELUCCA-LICENSE.txt")
    for path in files:
        data = path.read_bytes().strip()
        if not any(data in part for part in notices):
            part = path.name.encode() + b"\n" + data + b"\n"
            raw += rfm1_pack.section(f"rfm1.license.{len(notices)}", part)
            notices.append(part)
    package.write_bytes(raw)
    subprocess.run([sys.executable, str(base / "tools" / "rfm1_pack.py"), "--check", str(package)], check=True)


def main():
    args = argparse.ArgumentParser(description=__doc__)
    args.add_argument("action", choices=["stage", "host", "web", "rfm1", "device"])
    args.add_argument("--app", type=Path, help="build an existing source export in place")
    args.add_argument("--core", type=Path, help="Pulsar engine files (default zig-out/fm1-core)")
    args.add_argument("--out", type=Path, help="new source folder (default zig-out/fm1)")
    args.add_argument("--base", type=Path, default=os.environ.get("FM1_BASE"),
                      help=f"trusted fm1-base checkout with its BSP ({BASE_REV[:10]})")
    a = args.parse_args()
    if a.app and (a.action == "stage" or a.core or a.out):
        args.error("--app builds an existing export. Omit stage, --core and --out.")
    if a.action != "stage":
        if not a.base or not (a.base / "tools" / "build.py").is_file() or not (a.base / "bsp" / "LICENSE").is_file():
            args.error("Set --base or FM1_BASE to fm1-base with submodules initialized.")
        if a.action == "device" and not (a.base / "bsp" / "chip").is_dir():
            args.error("The device build needs a full fm1-base checkout with submodules.")
    if a.app:
        app = a.app.resolve()
        if not all((app / f).is_file() for f in BOARD + ENGINE):
            args.error(f"Missing Symbiosis FM-1 application sources in {app}")
    else:
        app = (a.out or ROOT / "zig-out" / "fm1").resolve()
        stage(a.core or ROOT / "zig-out" / "fm1-core", app)
    if a.action == "stage":
        return
    base = a.base.resolve()
    cmd = [sys.executable, str(base / "tools" / "build.py"), str(app)]
    if a.action != "device":
        cmd.append("--" + a.action)
    subprocess.run(cmd, env=dict(os.environ, X0X_FONTSET="terminus"), check=True)
    if a.action == "host":
        test_host(base, app)
    elif a.action == "rfm1":
        include_licenses(base, app)


if __name__ == "__main__":
    try:
        main()
    except (OSError, subprocess.SubprocessError) as exc:
        sys.exit(str(exc))
