#!/usr/bin/env python3
"""Build artist-editable modules from real Symbiosis Lab programs."""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
KIT = ROOT / "hardware/modular"
sys.dont_write_bytecode = True
sys.path.insert(0, str(KIT))
import emit

AUDIO = {"osc", "effect", "filter"}
ALL = AUDIO | {"control"}
RV = {"esp32-c3", "esp32-c6", "esp32-p4"}
TARGETS = {
    **{chip: ALL for chip in sorted(RV)},
    "genexpr": {"osc", "effect"}, "max": ALL,
    "zig": ALL, "web": ALL, "rack": ALL, "esp32": {"osc"},
    "daisy": AUDIO, "patch-init": ALL, "owl": AUDIO, "bela": AUDIO, "ctag": AUDIO,
    "disting-nt": ALL, "europi": {"control"},
}
ZIG = os.environ.get("ZIG", "zig")


def compile_lab(compiler, paths=()):
    cmd = [compiler] if compiler else [ZIG, "run", ROOT / "src/protein/board.zig", "--"]
    reply = subprocess.check_output(cmd + list(paths))
    if not paths:
        return json.loads(reply)
    programs = []
    for path, line in zip(paths, reply.splitlines()):
        p = json.loads(line)
        if "fault" in p:
            raise ValueError(f'{path}:{p["line"] + 1}:{p["column"] + 1} {p["fault"]}')
        programs.append(p)
    if len(programs) != len(paths):
        raise ValueError("Incomplete Lab compiler output")
    return programs


def library(compiler):
    return {e["text"].splitlines()[0].split(maxsplit=2)[2]: e for e in compile_lab(compiler)}


def resolve(compiler, source):
    path = Path(source).expanduser()
    if path.is_file():
        text = path.read_text()
    else:
        entry = library(compiler).get(source)
        if entry is None:
            raise ValueError(f"No such Protein or Lab starter: {source}. Use list to see titles.")
        text = entry["text"] + "\n"
    # Compile exactly the source that travels with the export.
    with tempfile.TemporaryDirectory() as work:
        path = Path(work) / "source.protein"
        path.write_text(text)
        try:
            return text, compile_lab(compiler, [path])[0]
        except ValueError as e:
            raise ValueError(str(e).replace(str(path), source)) from e


def check_target(p, target):
    if p["sort"] not in TARGETS[target]:
        raise ValueError(f'{target} accepts {", ".join(sorted(TARGETS[target]))}. Got {p["sort"]} {p["title"]}.')
    if target == "genexpr":
        from targets.genexpr.export import check
        return check(p)
    if target == "europi":
        from targets.europi.export import supports
        if not supports(p):
            raise ValueError("This Protein uses operations unavailable in the EuroPi runtime.")
        return
    missing = sorted({s["op"] for s in p["steps"]} - emit.SUPPORTED)
    if missing:
        raise ValueError("Unsupported board blocks: " + ", ".join(missing))
    emit.layout(p)


def copy_target(root, target):
    folder = KIT / "targets" / target
    for file in folder.iterdir():
        if file.is_file() and not file.name.startswith("."):
            shutil.copy2(file, root / file.name)


def export(root, target, p, text, chosen):
    check_target(p, target)
    if target == "genexpr":
        from targets.genexpr.export import export as genexpr
        genexpr(root, p, chosen)
    elif target == "europi":
        from targets.europi.export import export as micropython
        micropython(root, p, chosen)
    else:
        header = root / "sym_device.h"
        header.write_text(emit.header(p, chosen, signal_inputs=target == "max"))
        if target in RV or target in ("zig", "esp32", "daisy", "patch-init"):
            copy_target(root, "zig")
            (root / "platform.txt").write_text(target + "\n")
            if target != "zig":
                (root / "README.md").rename(root / "ZIG.md")
            cpu = "riscv32-freestanding-none" if target in RV else (
                "xtensa-freestanding-none" if target == "esp32" else "thumb-freestanding-eabihf")
            emit.translate(ZIG, header, cpu, root / "dsp.zig")
        if target == "web":
            from preview import compile_device, page
            (root / "preview.html").write_text(page([compile_device(root, p, chosen, ZIG, text)]))
        elif target == "rack":
            from rack_panel import build
            build(root, p, chosen)
        elif target == "max":
            from targets.max.export import build
            build(root, p, chosen)
        elif target in RV:
            copy_target(root, "riscv")
            (root / "chip.txt").write_text(target.replace("-", "") + "\n")
        elif target != "zig":
            copy_target(root, target)
            if target == "patch-init":
                shutil.copy2(KIT / "targets/daisy/verify_seed.py", root)
    (root / "source.protein").write_text(text)
    data = dict(name=p["title"], id=emit.slug(p["title"]), kind=p["sort"], target=target,
                controls=chosen, fixed=[k for k in p["controls"] if k not in chosen],
                blocks=[s["op"] for s in p["steps"]])
    (root / "panel.json").write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n")
    if target == "ctag":
        from targets.ctag.ctag import export as ctag
        ctag(root)
    shutil.copy2(ROOT / "LICENSE", root / "SYMBIOSIS-LICENSE.txt")
    if target == "rack":
        # 4ms packages the contents of assets/. Rack uses DISTRIBUTABLES.
        shutil.copy2(root / "SYMBIOSIS-LICENSE.txt", root / "assets/SYMBIOSIS-LICENSE.txt")


def submit(dest, target, p, text, chosen):
    check_target(p, target)
    dest = dest.expanduser().absolute()
    if dest.exists() or dest.is_symlink():
        raise ValueError(f"Choose a new output directory to keep existing files: {dest}")
    dest.parent.mkdir(parents=True, exist_ok=True)
    # Stage beside the requested output. A failed build leaves no partial project.
    with tempfile.TemporaryDirectory(dir=dest.parent, prefix=".modular-") as tmp:
        work = Path(tmp) / "device"
        work.mkdir()
        export(work, target, p, text, chosen)
        work.rename(dest)
    print(f'{p["title"]}  →  {dest}')
    print("Panel   " + "   ".join(f'{i+1} {k["name"]}' for i,k in enumerate(chosen)))
    fixed = [f'{k["name"]}={k["start"]:.6g}' for k in p["controls"] if k not in chosen]
    if fixed:
        print("Fixed at Lab defaults   " + "   ".join(fixed))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--compiler", help=argparse.SUPPRESS)
    sub = parser.add_subparsers(dest="command", required=True)
    show = sub.add_parser("list", help="show compatible Lab starters for this target")
    show.add_argument("--all", action="store_true", help="show unsupported starters with reasons")
    for cmd in ("check", "export"):
        arg = sub.add_parser(cmd, help="check or export a saved Protein file or a built-in title")
        arg.add_argument("source", help="Lab file or a starter such as 'Glass Reed'")
        arg.add_argument("--knobs", nargs="+", default=[], metavar="NAME",
                         help="map up to four knobs by name in panel order")
        if cmd == "export":
            arg.add_argument("--out", type=Path, required=True, help="new project directory")
    for arg in sub.choices.values():
        arg.add_argument("--target", choices=list(TARGETS), default="zig")
    gallery = sub.add_parser("gallery", help="one offline browser instrument with every compatible Lab starter")
    gallery.add_argument("--out", type=Path, required=True, help="new .html file")
    kit = sub.add_parser("kit", help="standalone source kit with the gallery and three Zig examples")
    kit.add_argument("--out", type=Path, required=True, help="new .zip file")
    args = parser.parse_args()
    if args.command in ("list", "gallery", "kit"):
        from preview import compile_device, page
        devices = []
        if args.command != "list":
            args.target = "web"
            args.out = args.out.expanduser()
            if args.out.exists():
                raise ValueError("Choose a new output filename")
        items = library(args.compiler)
        with tempfile.TemporaryDirectory() as tmp:
            paths = [Path(tmp) / str(i) for i in range(len(items))]
            for path, entry in zip(paths, items.values()):
                path.write_text(entry["text"])
            for p, entry in zip(compile_lab(args.compiler, paths), items.values()):
                result = entry["what"]
                try:
                    check_target(p, args.target)
                except ValueError as e:
                    if args.command != "list" or not args.all:
                        continue
                    result = "Unavailable. " + str(e)
                if args.command != "list":
                    chosen = emit.panel(p)
                    (Path(tmp)/"sym_device.h").write_text(emit.header(p, chosen))
                    devices.append(compile_device(Path(tmp),p,chosen,ZIG,entry["text"]+"\n"))
                    if args.command == "kit" and p["title"] in ("Glass Reed", "Barnacle", "Moth"):
                        dest = Path(tmp)/"examples"/emit.slug(p["title"])
                        dest.mkdir(parents=True)
                        export(dest, "zig", p, devices[-1]["source"], chosen)
                    continue
                print(f'{p["title"]:<22} {p["sort"]:<8} {result}')
            if args.command == "kit":
                from bundle import package
                package(args.out, page(devices), Path(tmp)/"examples")
                print(f"Kit with {len(devices)} devices in {args.out}")
        if args.command == "gallery":
            if not devices:
                raise ValueError("No compatible devices")
            args.out.parent.mkdir(parents=True, exist_ok=True)
            with args.out.open("x") as f:
                f.write(page(devices))
            print(f"{len(devices)} devices in {args.out}")
        return
    text, p = resolve(args.compiler, args.source)
    chosen = emit.panel(p, args.knobs)
    if args.command == "check":
        check_target(p, args.target)
        if args.target == "genexpr":
            from targets.genexpr.export import generate
            generate(p, chosen)
        elif args.target != "europi":
            emit.header(p, chosen, signal_inputs=args.target == "max")
        print(f'{p["title"]} · {p["sort"]} · {len(p["steps"])} steps · {p["cells"]} state cells')
        for k in p["controls"]:
            print(f'{str(chosen.index(k)+1) if k in chosen else "–"} {k["name"]}  {k["low"]:.6g}…{k["high"]:.6g}  {k["start"]:.6g}  {k["way"]}')
    else:
        submit(args.out, args.target, p, text, chosen)


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, UnicodeError, subprocess.CalledProcessError) as error:
        sys.exit(f"modular: {error}")
