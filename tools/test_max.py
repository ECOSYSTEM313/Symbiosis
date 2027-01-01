#!/usr/bin/env python3
"""Exercise every portable Max signal adapter without Max. Optionally build against its SDK."""
import argparse
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True
import modular as kit
from test_modular import rejects

# Test the actual export header without linking an SDK or starting an audio device.
HARNESS = r"""
#include "source/processor.h"
#include <cassert>
#include <cmath>
#include <limits>

int main() {
    Processor p{};
    short mask[kInputs] = {};
    double buffers[kInputs][257] = {}, *in[kInputs] = {};
    double a[257] = {}, b[257] = {}, *out[2] = {a, b};
    p.setup(44100.,mask);
    p.render(in,out,257); // unconnected inlets must never dereference null buffers
    assert(p.device.rate == 44100.f);
    if (SYM_KIND_VOICE) for (double y : a) assert(y == 0);
    for (int j = 0; j < kInputs; ++j) {
        in[j] = buffers[j];
        mask[j] = 1;
        for (int i = 0; i < 257; ++i) in[j][i] = (i + j) / 256.;
    }
    p.setup(48000.,mask);
    p.render(in,out,257);
    for (int i = 0; i < 257; ++i) {
        assert(std::isfinite(a[i]) && std::isfinite(b[i]));
        assert(std::abs(a[i]) <= 1 && std::abs(b[i]) <= 1);
    }
    /* signal tests */
}
"""

CASES = [
    ("""protein effect A "B" $name
knob gain 0 to 2 at 1
knob wet 0 to 1 at 0.25
out = mix(in, side, wet) * gain + mod
""", ["wet", "gain"], """
    static_assert(kInputs == 7);
    for (int i=0;i<2;++i) {
        in[0][i] = 0.2; in[1][i] = 0.4; in[2][i] = -0.5; in[3][i] = -0.1;
        in[4][i] = 0.05; in[5][i] = i; in[6][i] = 0.25;
    }
    p.render(in,out,2);
    assert(std::abs(a[0]-0.15) < 1e-5 && std::abs(b[0]-0.25) < 1e-5);
    assert(std::abs(a[1]+0.20) < 1e-5 && std::abs(b[1]) < 1e-5);
    mask[1] = mask[3] = mask[5] = 0;
    in[6][0] = std::numeric_limits<double>::infinity();
    p.setup(96000.,mask); p.render(in,out,1);
    // Unpatched right jacks copy their own left. Disconnected / invalid knobs use defaults.
    assert(std::abs(a[0]-0.075) < 1e-5 && a[0] == b[0]);
"""),
    ("""protein osc Pitch Test
out = (pitch + fm + mod) * 0.25
""", [], """
    static_assert(kInputs == 4);
    for (int i=0;i<257;++i) {
        in[0][i] = 72.; in[1][i] = 1.; in[2][i] = -0.5; in[3][i] = 0.25;
    }
    p.setup(48000.,mask); p.render(in,out,257);
    assert(std::abs(a[256]-0.1875) < 1e-5);
    mask[1] = 0; p.setup(48000.,mask); p.render(in,out,257);
    assert(a[256] == 0);
"""),
    ("""protein filter Cut Test
out = in * (cutoff + pitch + mod)
""", [], """
    static_assert(kInputs == 5);
    in[0][0] = 0.3; in[1][0] = -0.2; in[2][0] = 0.15; in[3][0] = 66.; in[4][0] = 0.1;
    p.render(in,out,1);
    assert(std::abs(a[0]-0.225) < 1e-5 && std::abs(b[0]+0.15) < 1e-5);
"""),
    ("""protein control Gate Test
out = in * 0.1 + gate * 0.3 + pitch * 0.2 + mod
""", [], """
    static_assert(kInputs == 5);
    in[0][0] = 0.8; in[1][0] = 72.; in[2][0] = 0.3; in[3][0] = -0.2; in[4][0] = -0.1;
    p.render(in,out,1);
    assert(std::abs(a[0]-0.43) < 1e-5 && std::abs(b[0]-0.38) < 1e-5);
"""),
]


def sdk_build(sdk, dest, obj):
    build = dest / "build"
    subprocess.run(["cmake", "-S", dest, "-B", build, f"-DMAX_SDK_BASE={sdk}",
                    "-DCMAKE_BUILD_TYPE=Release"], check=True, stdout=subprocess.DEVNULL)
    subprocess.run(["cmake", "--build", build, "--config", "Release"], check=True, stdout=subprocess.DEVNULL)
    package = build / "package"
    assert (package / "MAX-SDK-LICENSE.md").read_bytes() == (sdk / "LICENSE.md").read_bytes()
    assert (package / "SYMBIOSIS-LICENSE.txt").read_bytes() == (kit.ROOT / "LICENSE").read_bytes()
    assert (package / "help" / (obj + ".maxhelp")).is_file()
    if sys.platform == "darwin":
        bundle = package / "externals" / (obj + ".mxo")
        binary = bundle / "Contents/MacOS" / obj
        assert " T _ext_main" in subprocess.check_output(["nm", "-gU", binary], text=True)
        subprocess.run(["codesign", "--verify", "--strict", bundle], check=True)
    else:
        assert list((package / "externals").glob(obj + ".mx*"))


def check_export(dest, text, p, sdk, order=(), tests=""):
    chosen = kit.emit.panel(p, order)
    dest.mkdir()
    kit.export(dest, "max", p, text, chosen)
    assert (dest / "source.protein").read_text() == text
    assert json.loads((dest / "panel.json").read_text())["controls"] == chosen
    obj = "sym." + kit.emit.slug(p["title"]).replace("_", "-") + "~"
    patch = json.loads((dest / "help" / (obj + ".maxhelp")).read_text())["patcher"]
    boxes = {x["box"]["id"]: x["box"] for x in patch["boxes"]}
    assert boxes["device"]["text"] == obj
    wires = [x["patchline"] for x in patch["lines"]]
    assert all(x[k][0] in boxes for x in wires for k in ["source", "destination"])
    assert sorted(x["destination"][1] for x in wires if x["destination"][0] == "device") == list(range(boxes["device"]["numinlets"]))
    if p["sort"] == "control":
        assert not any(x["destination"][0] == "audio" for x in wires)
    (dest / "check.cpp").write_text(HARNESS.replace("/* signal tests */", tests))
    subprocess.run([os.environ.get("CXX", "c++"), "-std=c++17", "-I.", "check.cpp", "-o", "check"],
                   check=True, cwd=dest)
    subprocess.run([dest / "check"], check=True)
    if sdk:
        sdk_build(sdk, dest, obj)


def check(compiler, work, sdk):
    items = list(kit.library(compiler).values())
    paths = []
    for i, text in enumerate([entry["text"] for entry in items] + [case[0] for case in CASES]):
        path = work / f"{i}.protein"
        path.write_text(text)
        paths.append(path)
    programs = kit.compile_lab(compiler, paths)
    good = set()
    for path, p in zip(paths[:len(items)], programs):
        if p["title"] == "Spider Silk":
            rejects(lambda: kit.check_target(p, "max"), "delay")
        try:
            kit.check_target(p, "zig")
        except ValueError:
            continue
        check_export(work / kit.emit.slug(p["title"]), path.read_text(), p, sdk)
        good.add(p["title"])
    assert len(good) >= 27 and {"Glass Reed", "Moth", "Eel", "Bloodhound", "Riverbed"} <= good
    for i, (text, knobs, tests) in enumerate(CASES):
        check_export(work / f"custom-{i}", text, programs[len(items)+i], sdk, knobs, tests)
    print(f"Max adapters passed for {len(good)} starters and {len(CASES)} signal fixtures" +
          (" including SDK builds." if sdk else "."))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--compiler")
    parser.add_argument("--sdk", type=Path, help="also build externals against a local max-sdk-base")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as tmp:
        check(args.compiler, Path(tmp), args.sdk.resolve() if args.sdk else None)
