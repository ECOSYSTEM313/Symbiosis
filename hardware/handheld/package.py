#!/usr/bin/env python3
"""Build a private PortMaster install archive from this Symbiosis source tree."""
import json
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
from zipfile import ZIP_DEFLATED, ZipFile
import xml.etree.ElementTree as ET

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
OUT = ROOT / "zig-out"
PROJECT = "FM-1 Studio.symbiosis"
ARCHIVE = OUT / "Symbiosis-PortMaster-ARM64.zip"


def source_files():
    # Keep the archive independent of user takes, presets, and the build caches.
    for item in ("build.zig", "build.zig.zon", "Info.plist", "LICENSE", "README.md",
                 "Docs/Realtime_Scheduling.md", "Docs/" + PROJECT):
        yield ROOT / item
    for directory in ("src", "tests", "tools", "hardware/linux", "hardware/handheld", "hardware/fm1"):
        for p in sorted((ROOT / directory).rglob("*")):
            if p.is_symlink() or not p.is_file():
                continue
            if any(x.startswith(".") or x == "__pycache__" for x in p.relative_to(ROOT).parts):
                continue
            if p.name == "LICENSE" or p.suffix in (
                ".zig", ".c", ".h", ".cpp", ".rs", ".py", ".sh", ".metal", ".md", ".txt",
                ".conf", ".finalize", ".service", ".toml", ".tsv", ".ini", ".json", ".xml",
                ".flac", ".pcm", ".bin", ".png", ".preset", ".pd",
            ):
                yield p


def make_package(player: Path, notice: Path, source: Path, target: Path):
    with player.open("rb") as exe:
        header = exe.read(20)
    if header[:6] != b"\x7fELF\x02\x01" or header[18:20] != b"\xb7\x00":
        raise ValueError("Expected an AArch64 Linux executable")
    if json.loads((HERE / "port.json").read_text())["items"] != ["Symbiosis.sh", "symbiosis"]:
        raise ValueError("Unexpected PortMaster items")
    ET.parse(HERE / "gameinfo.xml")
    with ZipFile(source, "w", compression=ZIP_DEFLATED) as src, ZipFile(target, "w", compression=ZIP_DEFLATED) as z:
        z.write(HERE / "Symbiosis.sh", "Symbiosis.sh")
        z.write(player, "symbiosis/symbiosis-player.aarch64")
        z.write(notice, "symbiosis/licenses/" + notice.name)
        for file in ("README.md", "gameinfo.xml", "port.json", "screenshot.png", "settings.ini"):
            z.write(HERE / file, "symbiosis/" + file)
        z.write(ROOT / "Docs" / PROJECT, "symbiosis/projects/" + PROJECT)
        for file in source_files():
            name = file.relative_to(ROOT).as_posix()
            src.write(file, name)
            if "LICENSE" in file.name:
                z.write(file, "symbiosis/licenses/" + name)
        src.close()
        z.write(source, "symbiosis/source.zip", compress_type=0)
    with ZipFile(target) as z:
        if (bad := z.testzip()) is not None:
            raise ValueError(f"Corrupt entry {bad}")
        for item in ("Symbiosis.sh", "symbiosis/symbiosis-player.aarch64"):
            if not (z.getinfo(item).external_attr >> 16 & 0o111):
                raise ValueError(f"Missing executable bit on {item}")


def main():
    OUT.mkdir(exist_ok=True)
    prefix = OUT / "handheld"
    zig = os.environ.get("ZIG", "zig")
    subprocess.run([zig, "build", "player", "-Dtarget=aarch64-linux-gnu.2.31",
                    "-Doptimize=ReleaseSafe", "-p", prefix], cwd=ROOT, check=True)
    with TemporaryDirectory(dir=OUT) as tmp:
        work = Path(tmp)
        player = prefix / "bin/symbiosis-player"
        target = work / "symbiosis.zip"
        notice = prefix / "share/doc/symbiosis/PURE-DATA-LICENSE.txt"
        make_package(player, notice, work / "source.zip", target)
        target.replace(ARCHIVE)
    print(ARCHIVE)


if __name__ == "__main__":
    main()
