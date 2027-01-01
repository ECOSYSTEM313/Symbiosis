"""Emit an MSP signal external and a matching local test patch for one Protein."""
import json
from pathlib import Path
import shutil

import emit

HERE = Path(__file__).parent
PORTS = {
    "pitch": ("note", "MIDI note"), "gate": ("gate", "Gate (0 or 1)"),
    "in": ("stereo", "Input"), "side": ("stereo", "Sidechain"),
    "cutoff": ("scalar", "Cutoff CV"), "fm": ("scalar", "FM (octaves)"),
    "mod": ("scalar", "Modulation"),
}


def jacks(p, chosen):
    for name in p["inputs"]:
        kind, label = PORTS[name]
        if kind == "stereo":
            for side in ["L", "R"]:
                yield name, f"{label} {side}", 0
        else:
            yield name, label, 69 if name == "pitch" else 0
    for k in chosen:
        yield "knob", k["name"], k["share"]


def help_patch(name, p, inputs):
    boxes, lines = [], []
    width = max(620, len(inputs) * 110 + 30)

    def box(id_, kind, x, y, w, text=None, height=22, **kw):
        data = dict(id=id_, maxclass=kind, patching_rect=[x, y, w, height], **kw)
        if text is not None:
            data["text"] = text
        boxes.append({"box": data})

    def wire(src, dst, inlet=0, outlet=0):
        lines.append({"patchline": dict(source=[src, outlet], destination=[dst, inlet])})

    box("title", "comment", 18, 12, width-32, f'SYMBIOSIS   /   {p["title"]}     •     {name}', fontsize=15)
    box("hint", "comment", 18, 40, width-32, "Switch on DSP below. Toggle Gate to trigger a note. Orange controls range from 0 to 1.")
    for i, (kind, label, value) in enumerate(inputs):
        x = 18 + 110*i
        start, arg, signal = f"load{i}", f"input{i}", f"signal{i}"
        box(f"label{i}", "comment", x, 82, 108, label, fontsize=11,
            textcolor=[0.96, 0.57, 0.20, 1.] if kind == "knob" else [0.37, 0.83, 0.97, 1.])
        if kind == "gate":
            box(arg, "toggle", x, 144, 22)
            box(signal, "newobj", x, 180, 92, "sig~ 0.")
        elif kind in ("in", "side"):
            box(arg, "newobj", x, 144, 92, "noise~")
            box(signal, "newobj", x, 180, 92, "*~ 0.1")
        else:
            box(start, "newobj", x, 109, 105, f"loadmess {value:.9g}", fontsize=10)
            bounds = {"minimum": 0., "maximum": 1.} if kind == "knob" else {}
            box(arg, "flonum", x, 144, 86, **bounds)
            box(signal, "newobj", x, 180, 102, f"sig~ {value:.9g}")
            wire(start, arg)
        wire(arg, signal)
        wire(signal, "device", i)

    box("device", "newobj", 18, 235, 110*(len(inputs)-1)+12, name,
        numinlets=len(inputs), numoutlets=2, outlettype=["signal", "signal"])
    cv = p["sort"] == "control"
    for side in range(2):
        dst = f"output{side}"
        if cv:
            box(dst, "number~", 18 + side*120, 300, 105, mode=2)
        else:
            box(dst, "newobj", 18 + side*120, 300, 105, "*~ 0.08")
        wire("device", dst, outlet=side)
        if not cv:
            wire(dst, "audio", inlet=side)
    box("audio", "ezdac~", 18, 355, 47, height=47)
    hint = "Monitor control signals above. No CV reaches the speakers." if cv else "Start with monitor gain down. Output is attenuated in this patch."
    box("notice", "comment", 85, 365, width-100, hint)
    return {"patcher": {"fileversion": 1, "rect": [90, 90, width, 430], "boxes": boxes, "lines": lines}}


def build(root, p, chosen):
    source, help_dir = root / "source", root / "help"
    source.mkdir()
    help_dir.mkdir()
    for file in ["external.cpp", "processor.h"]:
        shutil.copy2(HERE / file, source)
    for file in ["CMakeLists.txt", "README.md"]:
        shutil.copy2(HERE / file, root)
    # Limit every identifier used by Max and CMake to a portable alphabet.
    slug = emit.slug(p["title"]).replace("_", "-")
    name = f"sym.{slug}~"
    inputs = list(jacks(p, chosen))
    ports = ", ".join("Port::" + PORTS[j][0] for j in p["inputs"])
    labels = ", ".join(emit.string(label + (" (0 to 1)" if k == "knob" else "")) for k, label, _ in inputs)
    (source / "ports.h").write_text(f"""#pragma once
constexpr char kName[] = "{name}";
constexpr int kJacks = {len(p["inputs"])}, kKnobs = {len(chosen)}, kInputs = {len(inputs)};
enum class Port {{ scalar, stereo, gate, note }};
constexpr Port kPorts[kJacks] = {{{ports}}};
constexpr const char *kLabels[kInputs] = {{{labels}}};
""")
    (source / "CMakeLists.txt").write_text(f"""set_property(DIRECTORY PROPERTY max::external ON)
set(BUNDLE_IDENTIFIER "{slug}")
project(sym.{slug}_tilde LANGUAGES CXX)
target_sources(${{PROJECT_NAME}} PRIVATE external.cpp)
target_include_directories(${{PROJECT_NAME}} PRIVATE ..)
""")
    (help_dir / (name + ".maxhelp")).write_text(json.dumps(help_patch(name, p, inputs), indent=2) + "\n")
    info = dict(name=f"sym-{slug}", displayname=f'Symbiosis {p["title"]}', version="1.0.0",
                description=f"Lab {p['sort']} for MSP", tags=["audio", "Symbiosis"])
    (root / "package-info.json").write_text(json.dumps(info, indent=2) + "\n")
