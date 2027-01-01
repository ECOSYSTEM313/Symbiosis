#!/usr/bin/env python3
"""Check the GenExpr pilot against the portable DSP for two built-in Lab starters.

This checks exported equations and wiring, not Max's codebox parser.
"""
import argparse
import json
import math
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True
import modular as kit
from test_modular import rejects


NUMBER = r"[-+]?(?:\d+\.?\d*|\.\d+)(?:[Ee][+-]?\d+)?"
PARAM = re.compile(rf"Param\s+sym(\d+)\(\s*({NUMBER}),\s*min\s*=\s*0(?:\.0*)?,\s*max\s*=\s*1(?:\.0*)?\s*\);")
HISTORY = re.compile(rf"History\s+((?:prev)?h\w*)\(\s*({NUMBER})\s*\);")


def equations(source, chosen):
    """Translate only the scalar declarations and assignments in these fixtures."""
    fields, body, params = [], [], []
    known = {"in1", "in2", "in3", "in4", "samplerate", "out1", "out2"}
    functions = {"pow", "log2", "sin", "tan", "max", "min", "abs", "floor", "sqrt", "tanh"}
    for raw in source.splitlines():
        line = raw.partition("//")[0].strip()
        if not line:
            continue
        param = PARAM.fullmatch(line)
        if param:
            index, share = param.groups()
            params.append(float(share))
            assert int(index) == len(params), line
            name = "sym" + index
            known.add(name)
            body.append(f"const double {name} = knobs[{len(params) - 1}];")
            continue
        history = HISTORY.fullmatch(line)
        if history:
            name, initial = history.groups()
            assert name not in known and float(initial) == 0, line
            known.add(name)
            fields.append(f"double {name} = 0;")
            continue
        assignment = re.fullmatch(r"([a-zA-Z]\w*)\s*=\s*([\w\t .()+*/,:?!<>=&|-]+);", line)
        assert assignment, line
        name, expr = assignment.groups()
        identifiers = set(re.findall(r"\b[a-zA-Z]\w*", expr))
        assert identifiers <= known | functions, line
        body.append(("" if name in known else "double ") + line)
        known.add(name)
    assert fields and len(params) == len(chosen)
    for value, control in zip(params, chosen):
        assert math.isclose(value, control["share"], abs_tol=1e-7), control
    for port in ("out1", "out2"):
        assert sum(bool(re.match(port + r"\s*=", line)) for line in body) == 1
    return "\n".join(fields + [
        "void tick(const float *knobs, double samplerate, double in1, double in2,",
        "          double in3, double in4, double &out1, double &out2) {",
    ] + body + ["}"])


# Use the actual portable backend as the independent reference, including its
# 32-bit math approximations. The two test signals are deliberately different
# on L/R. For the voice, send the FM offset to the reference as a change of Hz.
HARNESS = r"""
#include <algorithm>
#include <cmath>
#include <cstdio>
#include "reference.h"
using namespace std;
struct Codebox {
    /* equations */
};
int main() {
    double worst = 0;
    for (int edited = 0; edited < 2; ++edited) {
        Codebox box{};
        SymDevice dsp{};
        sym_init(&dsp, 48000);
        float knobs[4] = {0.43f, 0.37f, 0.74f, 0.10f};
        for (int k = 0; k < 4; ++k)
            if (!edited) knobs[k] = sym_control_defaults[k];
        double power = 0, error = 0;
        for (int i = 0; i < 4096; ++i) {
            const double note = 48, fm = i >= 960 ? 1 : 0;
            const bool gate = i < 2048;
            const double l = 0.27*cos(0.053*i), r = 0.18*sin(0.11*i);
            double a = 0, b = 0;
            float x, y;
            if (SYM_KIND_VOICE)
                box.tick(knobs, dsp.rate, note, gate, fm, 0, a, b);
            else
                box.tick(knobs, dsp.rate, l, r, 0, 0, a, b);
            const float hz = 261.625565f * pow(2.0, (note-60)/12.0 + fm);
            sym_process(&dsp, knobs, hz, gate, l, r, &x, &y);
            if (!isfinite(a) || !isfinite(b) || abs(a) > 1 || abs(b) > 1) return 1;
            if (SYM_KIND_VOICE && i > 3600 && (abs(a) > 1e-6 || abs(b) > 1e-6)) return 2;
            power += x*x + y*y;
            error += (a-x)*(a-x) + (b-y)*(b-y);
        }
        const double rms = sqrt(error / 8192);
        if (!(power > 1 && rms < 0.002)) {
            fprintf(stderr, "edited=%d reference power=%g RMS error=%g\n", edited, power, rms);
            return 3;
        }
        worst = max(worst, rms);
    }
    printf("max RMS error %.6g\n", worst);
}
"""


def compare(out, p, chosen, source):
    code = HARNESS.replace("/* equations */", equations(source, chosen))
    (out / "reference.h").write_text(kit.emit.header(p, chosen))
    (out / "compare.cpp").write_text(code)
    subprocess.run([os.environ.get("CXX", "c++"), "-std=c++17", "compare.cpp", "-o", "compare"],
                   cwd=out, check=True)
    result = subprocess.check_output([out / "compare"], text=True)
    print(f'{p["title"]} ({", ".join(k["name"] for k in chosen)}): {result.strip()}')


def check(compiler, work):
    # Read only these fixed built-ins from the Lab compiler, never a same-named
    # Protein file in the caller's current directory.
    orders = {"Glass Reed": ["fall", "ratio"], "Eel": ["back", "place", "depth"]}
    library = kit.library(compiler)
    files = []
    for title in [*orders, "Spider Silk"]:
        path = work / (kit.emit.slug(title) + ".protein")
        path.write_text(library[title]["text"] + "\n")
        files.append(path)
    voice, effect, delay = kit.compile_lab(compiler, files)
    cli = [sys.executable, kit.ROOT / "tools/modular.py"]
    if compiler:
        cli.extend(["--compiler", compiler])
    check_voice = cli + ["check", files[0], "--target", "genexpr", "--knobs"]
    output = subprocess.check_output(check_voice + orders["Glass Reed"], text=True)
    assert "1 fall" in output and "2 ratio" in output
    invalid_knob = subprocess.run(check_voice + ["missing"], capture_output=True, text=True)
    assert invalid_knob.returncode != 0 and "different knobs" in invalid_knob.stderr
    rejects(lambda: kit.check_target(delay, "genexpr"), "delay")
    rejects(lambda: kit.submit(work / "unsupported", "genexpr", delay, files[2].read_text(),
                               kit.emit.panel(delay)), "delay")
    assert not (work / "unsupported").exists()
    for invalid in (["bite", "bite"], ["missing"], ["ratio", "bite", "fall", "edge", "ratio"]):
        rejects(lambda: kit.emit.panel(voice, invalid), "different knobs")
    for p, path in zip((voice, effect), files):
        for order in ([], orders[p["title"]]):
            text = path.read_text()
            chosen = kit.emit.panel(p, order)
            out = work / (path.stem + ("-custom" if order else "-default"))
            out.mkdir()
            kit.export(out, "genexpr", p, text, chosen)
            assert (out / "source.protein").read_text() == text
            readme = (out / "README.md").read_text()
            assert "device.genexpr" in readme and "codebox" in readme.lower()
            for index, knob in enumerate(chosen, 1):
                assert any(f"sym{index}" in line and knob["name"] in line for line in readme.splitlines())
            panel = json.loads((out / "panel.json").read_text())
            assert panel["name"] == p["title"] and panel["target"] == "genexpr"
            assert panel["controls"] == chosen
            assert panel["fixed"] == [k for k in p["controls"] if k not in chosen]
            assert [k["name"] for k in chosen] == (order or [k["name"] for k in p["controls"]])
            source = (out / "device.genexpr").read_text()
            for port in range(1, 5 if p is voice else 3):
                assert re.search(rf"\bin{port}\b", source), (p["title"], port)
            compare(out, p, chosen, source)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--compiler", help="prebuilt Lab compiler executable")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as work:
        check(args.compiler, Path(work))
