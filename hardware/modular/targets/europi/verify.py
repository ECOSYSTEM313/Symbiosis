"""Verify the compiled EuroPi catalog, optionally with the official SDK mocks."""
import argparse
import importlib
import math
from pathlib import Path
import random
import runpy
import subprocess
import sys
import tempfile
from types import SimpleNamespace

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "tools"))
import modular as kit


def check_panel(folder):
    import europi
    from mock_hardware import MockHardware

    hardware = MockHardware(SimpleNamespace(setattr=setattr))
    for pin in (europi.din, europi.b1, europi.b2):
        hardware.set_digital_value(pin, False)
    for knob in (europi.k1, europi.k2):
        hardware.set_knob_percent(knob, 0.0)
    hardware.set_analogue_input_percent(europi.ain, 0.1)
    sys.path.insert(0, str(folder))
    try:
        kernel = importlib.import_module("sym_control")
        main = importlib.import_module("main")
        panel = main.Panel()
        panel.scan()
        assert panel.values == kernel.START
        hardware.set_knob_percent(europi.k1, 1.0)
        panel.scan()
        if panel.values:
            assert panel.values[0] > 0.95
        panel.change_page()
        assert panel.page == (2 if len(kernel.NAMES) > 2 else 0)
        before = panel.values[:]
        panel.scan()
        assert panel.values == before

        panel.rising()
        panel.tick(0.002)
        assert panel.program.r[0] == 1
        panel.tick(0.002)
        assert panel.program.r[0] == 0
        for pin in (europi.din, europi.b1):
            hardware.set_digital_value(pin, True)
            panel.tick(0.002)
            assert panel.program.r[0] == 1
            hardware.set_digital_value(pin, False)
        for _ in range(100):
            panel.tick(0.002)
            assert all(0 <= output.voltage() <= 5.1 for output in europi.cvs[:4])

        # Exercise the actual event loop without touching a physical board.
        elapsed = 0

        def sleep(ms):
            nonlocal elapsed
            elapsed += ms
            if elapsed >= 120:
                raise KeyboardInterrupt

        main.sleep_ms = sleep
        main.ticks_ms = lambda: elapsed
        main.ticks_diff = lambda later, earlier: later - earlier
        try:
            main.main()
        except KeyboardInterrupt:
            pass
        assert elapsed == 120 and all(cv.voltage() == 0 for cv in europi.cvs)
    finally:
        sys.path.pop(0)
        sys.modules.pop("sym_control", None)
        sys.modules.pop("main", None)


def check(args, work):
    if args.sdk:
        software = args.sdk.resolve() / "software"
        sys.path[:0] = [str(software / p) for p in ("firmware", "tests/mocks", "tests")]
    rng = random.Random(73)
    sources = []
    for i, entry in enumerate(kit.library(args.compiler).values()):
        src = work / ("%d.protein" % i)
        src.write_text(entry["text"])
        sources.append(src)
    verified = []
    for src, p in zip(sources, kit.compile_lab(args.compiler, sources)):
        if p["sort"] != "control":
            continue
        folder = work / kit.emit.slug(p["title"])
        folder.mkdir()
        kit.export(folder, "europi", p, src.read_text(), kit.emit.panel(p))
        if args.mpy_cross:
            for name in ("main.py", "sym_control.py"):
                subprocess.run([args.mpy_cross, "-march=armv6m", folder / name], check=True)
        program = runpy.run_path(str(folder / "sym_control.py"))["Program"]()
        values = [program.step(0.002, n == 0, 0.5) for n in range(900)]
        assert all(math.isfinite(y) and -1 <= y <= 1 for y in values)
        if p["title"] == "Moth":
            assert min(values) < -0.46 and max(values) > 0.46
        elif p["title"] == "Tide Table":
            assert max(values) > 0.999 and values[-1] == 0
        elif p["title"] == "Bloodhound":
            assert abs(values[-1] - 0.19953) < 0.001
            assert 0 < program.step(0.002, False, 0) < values[-1]
        for i in range(120):
            program.panel([rng.random() for _ in kit.emit.panel(p)])
            y = program.step(rng.uniform(0.002, 0.03), bool(i % 2), rng.random() * 8)
            assert math.isfinite(y) and -1 <= y <= 1
        if args.sdk:
            check_panel(folder)
        verified.append(p["title"])
    assert {"Moth", "Tide Table", "Bloodhound"} <= set(verified)
    print("EuroPi verified %d programs" % len(verified))


if __name__ == "__main__":
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--compiler", help="Path to an existing Symbiosis Lab board compiler")
    cli.add_argument("--sdk", type=Path, help="EuroPi checkout for mocked hardware checks")
    cli.add_argument("--mpy-cross", help="MicroPython cross-compiler executable")
    with tempfile.TemporaryDirectory() as tmp:
        check(cli.parse_args(), Path(tmp))
