#!/usr/bin/env python3
"""Test and package the two local Tracker utilities for Intel and Apple Silicon Macs."""
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
from zipfile import ZIP_DEFLATED, ZipFile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
OUT = ROOT / "zig-out"
INSTRUMENT = ROOT / "hardware/tracker-instrument"
ZIG = os.environ.get("ZIG", "zig")
BUNDLE = "Symbiosis Tracker Tools/"
ARCHIVE = OUT / "Symbiosis-Tracker-macOS.zip"
TOOLS = {"symbiosis-pattern": HERE / "pattern.zig", "sym-pti": INSTRUMENT / "main.zig"}


def run(*args):
    subprocess.run(args, check=True, cwd=ROOT)


def build(source, dest):
    run(ZIG, "test", source, "-O", "ReleaseSafe")
    parts = []
    for arch in ("aarch64", "x86_64"):
        part = dest.with_suffix("." + arch)
        run(ZIG, "build-exe", source, "-target", arch + "-macos", "-O", "ReleaseSafe",
            "-fstrip", "-femit-bin=" + str(part))
        parts.append(part)
    run("lipo", "-create", *parts, "-output", dest)
    run("codesign", "--force", "--sign", "-", dest)
    run("codesign", "--verify", "--all-architectures", dest)
    run("lipo", dest, "-verify_arch", "arm64", "x86_64")
    subprocess.run([dest, "--help"], check=True, capture_output=True)


def main():
    OUT.mkdir(exist_ok=True)
    with TemporaryDirectory(dir=OUT) as tmp:
        work = Path(tmp)
        for name, source in TOOLS.items():
            build(source, work / name)
        target = work / "tools.zip"
        with ZipFile(target, "w", compression=ZIP_DEFLATED) as z:
            for name in TOOLS:
                z.write(work / name, BUNDLE + name)
            z.write(HERE / "ARCHIVE.md", BUNDLE + "README.md")
            z.write(ROOT / "LICENSE", BUNDLE + "LICENSE")
            for p in (HERE / "pattern.zig", HERE / "PATTERNS.md", HERE / "ARCHIVE.md",
                      HERE / "package.py", INSTRUMENT / "README.md", *sorted(INSTRUMENT.glob("*.zig"))):
                z.write(p, BUNDLE + p.relative_to(ROOT).as_posix())
        with ZipFile(target) as z:
            if z.testzip() is not None:
                raise ValueError("Archive verification failed")
        target.replace(ARCHIVE)
    print(ARCHIVE)


if __name__ == "__main__":
    main()
