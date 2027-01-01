#!/usr/bin/env python3
"""Build a Symbiosis host voice and audition the equivalent Scalar panel gestures."""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import wave

ROOT = Path(__file__).resolve().parent
ENGINES = ("VA", "WT", "FM", "3D", "TERRAIN", "GRAN")


def run(*args, **kwargs):
    subprocess.run(args, check=True, **kwargs)


def zig_plugin(host, source, build, chip=False):
    """Compile the same Zig instrument using the checked-out C ABI for each target."""
    zig = os.environ.get("ZIG", "zig")
    build.mkdir(parents=True, exist_ok=True)
    target = ["-target", "xtensa-freestanding-none"] if chip else []
    api = build / "sdk.zig"
    with api.open("wb") as file:
        run(zig, "translate-c", *target, host / "sdk/host_plugin.h", stdout=file)
    modules = ["--dep", "sdk", "--dep", "instrument", f"-Mroot={ROOT / 'panel.zig'}",
               f"-Msdk={api}", f"-Minstrument={source.resolve()}"]
    if not chip:
        run(zig, "test", "-Osafe", *modules)
        run(zig, "build-lib", "-dynamic", "-Osmall", f"-femit-bin={build / 'libsym_plugin.so'}", *modules)
        return
    # Zig 0.17 has no native Xtensa machine backend. Let the IDF compiler
    # lower Zig's C backend output, retaining the target's 32-bit ABI.
    run(zig, "build-obj", "-ofmt=c", *target, "-Osmall", f"-femit-bin={build / 'bleep.c'}", *modules)
    env = subprocess.check_output([zig, "env"], text=True)
    lib = next(line.split("=", 1)[1].strip().rstrip(",") for line in env.splitlines()
               if line.strip().startswith(".lib_dir ="))
    shutil.copyfile(Path(json.loads(lib)) / "zig.h", build / "zig.h")
    # Zig emits unused target helpers and SDK constants in this one source.
    with (build / "main/CMakeLists.txt").open("a") as cmake:
        cmake.write('\nset_source_files_properties("../bleep.c" PROPERTIES COMPILE_OPTIONS '
                    '"-Wno-unused-function;-Wno-unused-variable;-Wno-unused-const-variable")\n')


def native(root, key, out, *options):
    build = out / key.lower()
    run("cmake", "-S", ROOT, "-B", build, f"-D{key}_ROOT={root}", "-DCMAKE_BUILD_TYPE=Release", *options)
    run("cmake", "--build", build, "--parallel", "4")
    run("ctest", "--test-dir", build, "--output-on-failure")
    return build


def scalar_build(root, out):
    # In a full export, also compare the Zig panel with Scalar's own
    # ordered event queue. Standalone Scalar still needs only its C++ SDK.
    zig = os.environ.get("ZIG", "zig")
    router = ROOT / "router.zig"
    obj = out / "check_router.o"
    check = router.is_file() and shutil.which(zig)
    if check:
        run(zig, "build-obj", "-Osmall", "-fPIC", f"-femit-bin={obj}", "--dep", "router",
            f"-Mroot={ROOT / 'check_router.zig'}", f"-Mrouter={router}")
    return native(root, "SCALAR", out, "-DROUTER_OBJECT=" + (str(obj) if check else ""))


def audition(args, out):
    pitch = ["--hz", args.hz, "--seconds", args.seconds]
    panel = ["--timbre", args.timbre, "--morph", args.morph,
             "--timbre-to", args.timbre_to or args.timbre, "--morph-to", args.morph_to or args.morph]
    if args.host:
        # Keep native Zig and C binaries separate even when switching
        # repeatedly between a custom voice and the exported patch.
        base = out / "zig" if args.zig_voice else out
        if args.zig_voice:
            zig_plugin(args.host, args.zig_voice, base / "host")
        build = native(args.host, "HOST", base, "-DZIG_VOICE=" + ("ON" if args.zig_voice else "OFF"))
        run(build / "host/host_render", build / "libsym_plugin.so", out / "voice.wav", *pitch, *panel)
    if args.scalar:
        build = scalar_build(args.scalar, out)
        # Keep at most a single engine's data in memory while writing the six files.
        with tempfile.TemporaryFile() as raw:
            run(build / "scalar_panel", *pitch[1::2], *panel[1::2], stdout=raw)
            size, extra = divmod(raw.tell(), len(ENGINES))
            if not size or extra or size % 4 or sys.byteorder != "little":
                raise ValueError("Expected six equal 16-bit little-endian stereo renders")
            raw.seek(0)
            for name in ENGINES:
                with wave.open(str(out / f"scalar_{name}.wav"), "wb") as wav:
                    wav.setparams((2, 2, 48000, 0, "NONE", ""))
                    wav.writeframes(raw.read(size))
    print("Preview directory:", out)


def stage(root, is_host, out, zig_voice):
    # ESP-IDF writes sdkconfig, lockfiles and managed components into the
    # project. Give every cross-build its own clean, private working tree.
    stage_dir = Path(tempfile.mkdtemp(prefix="host-" if is_host else "scalar-", dir=out))
    skip = shutil.ignore_patterns("build", "managed_components", "sdkconfig", "sdkconfig.old")
    for name in (("firmware", "host", "sdk", "plugins/bleep") if is_host else ("firmware", "dsp")):
        src = (root / name).resolve()
        if src in stage_dir.parents:
            raise ValueError(f"Choose a build directory outside {src}")
        shutil.copytree(src, stage_dir / name, ignore=skip)
    if is_host:
        # Retain the SDK's tested entry point, linker options, manifest and
        # CMake project name. Replace only the example DSP in this local copy.
        plugin = stage_dir / "plugins/bleep"
        if zig_voice:
            zig_plugin(root, zig_voice, plugin, chip=True)
        else:
            shutil.copyfile(ROOT / "plugin.c", plugin / "bleep.c")
            shutil.copyfile(ROOT / "sym_device.h", plugin / "sym_device.h")
        (stage_dir / "plugins/files").mkdir()
    return stage_dir


def firmware(args, out):
    root = args.host or args.scalar
    tree = stage(root, bool(args.host), out, args.zig_voice)
    print("ESP32-S3 staging directory:", tree, flush=True)
    if args.stage_only:
        return
    if not shutil.which("idf.py"):
        raise ValueError("Activate ESP-IDF 5.2.3 and the SDK's requirements-build.txt first")
    if args.host:
        plugin = tree / "plugins/bleep"
        run("idf.py", "-G", "Unix Makefiles", "-C", plugin, "-DIDF_TARGET=esp32s3", "elf")
        image = plugin / "build/bleep.app.elf"
        run(sys.executable, root / "tools/inspect_elf.py", image)
        if image.stat().st_size > 512 * 1024:
            raise ValueError("Plugin exceeds the host loader's 512 KiB limit")
        shutil.copyfile(image, tree / "plugins/files/boot.elf")
    run("idf.py", "-C", tree / "firmware", "-DIDF_TARGET=esp32s3", "build", "size")
    print("Firmware build:", tree / "firmware/build")


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cmd = cli.add_subparsers(dest="action", required=True)
    for name in ("preview", "scalar", "firmware"):
        sub = cmd.add_parser(name)
        sub.add_argument("--out", type=Path, default=ROOT / "build/esp32")
        sdks = sub.add_mutually_exclusive_group(required=True) if name == "firmware" else sub
        if name != "scalar":
            sdks.add_argument("--host", type=Path, required=name == "preview")
            source = sub.add_mutually_exclusive_group()
            source.add_argument("--zig-voice", type=Path, help="Zig instrument module, e.g. orbit.zig")
            source.add_argument("--c-voice", action="store_true", help="Use the generated sym_device.h directly")
        sdks.add_argument("--scalar", type=Path, required=name == "scalar")
        if name == "firmware":
            sub.add_argument("--stage-only", action="store_true")
        else:
            sub.add_argument("--hz", default="220")
            sub.add_argument("--seconds", default="1")
            sub.add_argument("--timbre", default="0.25")
            sub.add_argument("--morph", default="0.5")
            sub.add_argument("--timbre-to")
            sub.add_argument("--morph-to")
    args = cli.parse_args()
    args.host = getattr(args, "host", None)
    for sdk, path in (("host", "sdk/host_plugin.h"), ("scalar", "dsp/scalar/ScalarVoice.h")):
        root = getattr(args, sdk)
        if root:
            if not (root / path).is_file():
                cli.error(f"--{sdk} must point to a checkout containing {path}")
            setattr(args, sdk, root.resolve())
    if not args.host and (getattr(args, "zig_voice", None) or getattr(args, "c_voice", False)):
        cli.error("--zig-voice and --c-voice require --host")
    if args.host and not args.c_voice and not args.zig_voice and (ROOT / "device.zig").is_file():
        args.zig_voice = ROOT / "device.zig"
    if args.host and args.zig_voice and not args.zig_voice.is_file():
        cli.error("--zig-voice requires a Zig instrument file")
    if args.host and not args.zig_voice and not (ROOT / "sym_device.h").is_file():
        cli.error("Run this command from a generated ESP32 device export")
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=True)
    (firmware if args.action == "firmware" else audition)(args, out)


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        sys.exit(str(error))
