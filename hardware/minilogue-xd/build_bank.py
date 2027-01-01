"""Build all 13 additional Cortex-M4F units without opening MIDI ports."""
import concurrent.futures
import json
import os
from pathlib import Path
import subprocess
import tempfile

from package import package

HERE = Path(__file__).resolve().parent
ZIG = os.environ.get("ZIG", str(HERE.parents[1] / "CL1/Tools/zig"))
OUT = HERE / "units"


def run(*args, **kwargs):
    return subprocess.run([ZIG, *map(str, args)], cwd=HERE, check=True, **kwargs)


def build(folder, number, spec):
    work = folder / str(number)
    work.mkdir()
    choice = work / "choice.zig"
    choice.write_text(f"pub const index = {number - 2};\n")
    elf = work / "unit.elf"
    payload = work / "payload.bin"
    run("build-exe", "-target", "thumb-freestanding-eabihf", "-mcpu", "cortex_m4+vfp4d16sp",
        "-O", "ReleaseSmall", "-fentry=entry", "--script", "unit.ld", f"-femit-bin={elf}",
        "--dep", "choice", "-Mroot=bank_unit.zig", f"-Mchoice={choice}")
    run("objcopy", "-O", "binary", elf, payload)
    manifest = json.loads((HERE / "manifest.json").read_text())
    manifest["header"].update(name=spec["name"], prg_id=number,
                              params=[[x, 0, 100, "%"] for x in spec["params"]])
    path = work / (spec["name"] + ".mnlgxdunit")
    package(payload, path, (json.dumps(manifest, indent=2) + "\n").encode())
    return path


def main():
    with tempfile.TemporaryDirectory(prefix="symbiosis-xd-") as scratch:
        root = Path(scratch)
        os.environ.setdefault("ZIG_LOCAL_CACHE_DIR", str(root / "cache"))
        run("test", "bank_unit.zig")
        specs = json.loads(run("run", "catalog.zig", stderr=subprocess.PIPE).stderr)
        assert len(specs) == len({s["name"] for s in specs}) == 14
        for s in specs:
            if isinstance(s["defaults"], str):
                s["defaults"] = list(s["defaults"].encode("ascii"))
            assert 0 < len(s["name"].encode("ascii")) <= 12 and s["name"].replace(" ","").isalnum()
            assert len(s["defaults"]) == len(s["params"]) == 6
            assert all(0 <= v <= 100 for v in s["defaults"])
        with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
            tasks = [pool.submit(build, root, i, spec) for i, spec in enumerate(specs[1:], 2)]
            units = [task.result() for task in tasks]
        OUT.mkdir(exist_ok=True)
        for path in units:
            dest = OUT / path.name
            if not dest.exists() or path.read_bytes() != dest.read_bytes():
                dest.write_bytes(path.read_bytes())
        (OUT / "catalog.json").write_text(json.dumps(specs, indent=2) + "\n")


if __name__ == "__main__":
    main()
