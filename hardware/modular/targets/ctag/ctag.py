"""Create a source overlay for CTAG TBD and test it against a local SDK."""

import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import zlib

HERE = Path(__file__).resolve().parent


def export(project=HERE):
    panel = json.loads((project / "panel.json").read_text())
    sliders = panel["controls"]
    if panel["kind"] not in ("osc", "effect", "filter") or len(sliders) > 4:
        raise SystemExit("CTAG needs a stereo audio device with at most four controls")
    # SPIFFS limits the processor ID to eight characters. Preserve the full
    # display name in the browser and derive a stable, portable filename.
    code = f'S{zlib.crc32(panel["id"].encode()) & 0x0fffffff:07X}'
    root = project / "build" / code / "overlay"
    src = root / "components/ctagSoundProcessor"
    data = root / "spiffs_image/data/sp"
    for path in (src, data):
        path.mkdir(parents=True, exist_ok=True)
    for ext in ("hpp", "cpp"):
        template = (project / f"processor.{ext}.in").read_text()
        text = template.replace("@ID@", code).replace("@COUNT@", str(len(sliders)))
        (src / f"ctagSoundProcessor{code}.{ext}").write_text(text)
    shutil.copyfile(project / "sym_device.h", src / f"sym_{code}.h")

    params, preset = [], []
    for i, slider in enumerate(sliders, 1):
        key = f"p{i}"
        params.append(dict(id=key, name=slider["name"], type="int", min=0, max=4095,
                           hint=f'{slider["low"]} to {slider["high"]} ({slider["way"]})'))
        preset.append(dict(id=key, current=int(slider["share"] * 4095 + 0.5), cv=-1))
    if panel["kind"] == "osc":
        params.append(dict(id="pitch", name="Pitch", type="int", min=0, max=127,
                           hint="MIDI base note plus five octaves per full-scale CV"))
        params.append(dict(id="gate", name="Gate", type="bool",
                           hint="Enable manually or assign an active-low trigger"))
        preset.extend([dict(id="pitch", current=33, cv=0), dict(id="gate", current=0, trig=0)])
    ui = dict(id=code, name=panel["name"], isStereo=True, hint="Symbiosis", params=params)
    bank = dict(activePatch=0, patches=[dict(name="Default", params=preset)])
    for prefix, document in (("mui", ui), ("mp", bank)):
        (data / f"{prefix}-{code}.jsn").write_text(json.dumps(document, indent=2) + "\n")
    return root, code


def build(root, code, sdk, xtensa):
    processor = sdk / "components/ctagSoundProcessor"
    if not (processor / "ctagSoundProcessor.hpp").is_file():
        raise SystemExit(f"Expected a CTAG TBD checkout at {sdk}")
    build_dir = root.parent / "check"
    subprocess.run(["cmake", "-S", HERE, "-B", build_dir, f"-DCTAG_SDK={sdk}",
                    f"-DOVERLAY={root}", f"-DPLUGIN_CODE={code}"], check=True)
    subprocess.run(["cmake", "--build", build_dir, "--parallel", "3"], check=True)
    # CTAG stores the last preset on load. Keep the distributed presets pristine.
    with tempfile.TemporaryDirectory() as work:
        files = shutil.copytree(root / "spiffs_image", Path(work) / "spiffs_image")
        subprocess.run([build_dir / "check_plugin", files, code], check=True)
    if xtensa:
        src = root / "components/ctagSoundProcessor"
        project = root.parent / "esp32"
        (project / "main").mkdir(parents=True, exist_ok=True)
        shutil.copyfile(HERE / "idf.cmake", project / "CMakeLists.txt")
        shutil.copyfile(HERE / "component.cmake", project / "main/CMakeLists.txt")
        out = project / "build"
        subprocess.run(["cmake", "-S", project, "-B", out, "-G", "Unix Makefiles",
                        "-DIDF_TARGET=esp32", "-DCMAKE_POLICY_VERSION_MINIMUM=3.5",
                        f"-DCTAG_SDK={sdk}", f"-DPYTHON={sys.executable}",
                        f"-DPLUGIN={src / ('ctagSoundProcessor' + code + '.cpp')}"], check=True)
        subprocess.run(["cmake", "--build", out, "--target", "__idf_main",
                        "--parallel", "3"], check=True)
        shutil.copyfile(out / "esp-idf/main/libmain.a", root.parent / f"{code}.a")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("export", "build"))
    parser.add_argument("--sdk", type=Path, help="Path to the CTAG TBD checkout")
    parser.add_argument("--xtensa", action="store_true", help="Also compile an ESP32 IDF component")
    args = parser.parse_args()
    if args.action == "build" and not args.sdk:
        parser.error("build needs --sdk")
    if args.action == "export" and args.xtensa:
        parser.error("--xtensa requires build")
    if args.xtensa and not os.getenv("IDF_PATH"):
        parser.error("--xtensa requires an exported ESP-IDF environment")
    location, processor_id = export()
    print(f"CTAG {processor_id} in {location}", flush=True)
    if args.action == "build":
        build(location, processor_id, args.sdk.resolve(), args.xtensa)
