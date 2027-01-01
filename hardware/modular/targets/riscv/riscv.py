#!/usr/bin/env python3
"""Build the exported Zig voice as an ESP-IDF component and optional smoke app."""
import argparse
import os
from pathlib import Path
import shutil
import struct
import subprocess
import sys

ROOT = Path(__file__).resolve().parent
# Keep the F extension in sync with the calling convention of IDF's GCC.
# C3 lacks atomics. Both C series parts use software float.
PROFILES = {
    "esp32c3": ("m+c", "ilp32"),
    "esp32c6": ("m+a+c", "ilp32"),
    "esp32p4": ("m+a+f+c", "ilp32f"),
}


def verify(path, abi, kind):
    """Check actual ELF class, byte order, ISA, file type and float ABI."""
    with path.open("rb") as stream:
        header = stream.read(52)
    if (len(header) != 52 or header[:7] != b"\x7fELF\x01\x01\x01" or
            struct.unpack_from("<HH", header, 16) != (kind, 243)):
        raise ValueError(f"Expected little-endian RV32 ELF in {path}")
    flags = struct.unpack_from("<I", header, 36)[0]
    if flags & 0x0e != (2 if abi == "ilp32f" else 0):
        raise ValueError(f"Expected {abi} in {path}, got ELF flags {flags:#x}")
    print(f"{abi} verified   {path}", flush=True)


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--firmware", action="store_true", help="Also link the pin-free IDF smoke test")
    cli.add_argument("--out", type=Path, default=ROOT / "build")
    args = cli.parse_args()
    chip = (ROOT / "chip.txt").read_text().strip()
    if chip not in PROFILES:
        cli.error("Expected esp32c3, esp32c6 or esp32p4 in chip.txt")
    features, abi = PROFILES[chip]
    project = args.out.resolve() / chip
    component = project / "components/symbiosis"
    component.mkdir(parents=True, exist_ok=True)
    obj = component / "sym_voice.o"
    subprocess.run([os.environ.get("ZIG", "zig"), "build-obj", ROOT / "bridge.zig",
                    "-target", "riscv32-freestanding-none", "-mcpu=generic_rv32+" + features +
                    "+zicsr+zifencei", "-Osmall", "-femit-bin=" + str(obj)], check=True)
    verify(obj, abi, 1)
    shutil.copyfile(ROOT / "sym_zig.h", component / "sym_zig.h")
    (component / "CMakeLists.txt").write_text(
        f'idf_component_register(SRCS "sym_voice.o" INCLUDE_DIRS "." REQUIRED_IDF_TARGETS {chip})\n')
    if not args.firmware:
        return

    if not shutil.which("idf.py"):
        cli.error("Activate the ESP-IDF environment before requesting firmware")
    main_dir = project / "main"
    main_dir.mkdir(exist_ok=True)
    shutil.copyfile(ROOT / "smoke.c", main_dir / "smoke.c")
    (main_dir / "CMakeLists.txt").write_text(
        'idf_component_register(SRCS "smoke.c" PRIV_REQUIRES symbiosis esp_timer)\n')
    (project / "CMakeLists.txt").write_text(
        'cmake_minimum_required(VERSION 3.16)\nset(COMPONENTS main)\n'
        'include($ENV{IDF_PATH}/tools/cmake/project.cmake)\nproject(sym_smoke)\n')
    # P4 was still a preview target in IDF 5.2.3.
    preview = ["--preview"] if chip == "esp32p4" else []
    subprocess.run(["idf.py", *preview, "-C", project, f"-DIDF_TARGET={chip}", "build"], check=True)
    verify(project / "build/sym_smoke.elf", abi, 2)


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        sys.exit(str(error))
