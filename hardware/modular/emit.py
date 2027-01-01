"""Lower a Lab register program into a portable, single-instance-per-state header."""
import math
from pathlib import Path
import re
import struct
import subprocess
import tempfile

OSC = {"sine", "saw", "tri", "pulse", "lfo"}
FILTER = {"low", "high", "band", "notch", "low1", "high1"}
MEMORY = {"env", "decay", "ramp", "slope", "slew", "follow", "thin"}
CELL = {"noise", "random", "hold", "last"}
INFIX = {"add": "+", "sub": "-", "mul": "*", "less": "<", "more": ">"}
MATH = {"abs", "min", "max", "floor", "wrap", "sqrt", "tanh", "mix", "fold",
        "clip", "div", "crush", "hz", "pick"}
SPECIAL = {"left", "right", "mono", "stereo", "pan", "neg", "decibels", "db",
           "octaves", "load", "keep"}
EXTRA = {"ring", "lowgate", "sync", "ladder", "beat", "burst", "drop", "euclid",
         "steps", "swingphase", "stutter", "spreadcv", "compand"}
MEMORY |= {"ring", "lowgate", "sync", "ladder", "beat", "burst", "drop"}
CELL |= {"euclid", "steps"}
SUPPORTED = OSC | FILTER | MEMORY | CELL | set(INFIX) | MATH | SPECIAL | EXTRA


def layout(p):
    operations = [step["op"] for step in p["steps"]]
    extended = bool(EXTRA.intersection(operations))
    # Lab beat() reads host time. On a board each clock needs a phase.
    cells = max(1, p["cells"] + operations.count("beat"))
    if cells * (48 if extended else 32) > 7168:
        raise ValueError("Too many state cells for the shared 8 KiB profile")
    return cells, extended


def slug(title):
    return re.sub("[^a-z0-9]+", "_", title.lower()).strip("_")[:31] or "protein"


def literal(x):
    if not math.isfinite(x) or abs(x) > 1e20:
        raise ValueError("Board numbers must be finite and within ±1e20")
    return f"{x:.8e}f"


# Zig 0.17.1 translate-c writes many C floats with six decimals. That
# rounds 1e-9f to zero, including the guard on division. Carry the exact
# binary32 value as a ratio of integers, folded at compile time. Leave
# strings, including artist-provided names, byte-for-byte unchanged.
SCALAR = re.compile(r'"(?:[^"\\]|\\.)*"|(?<![\w.])(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?f\b')


def exact(match):
    token = match.group()
    if token.startswith('"'):
        return token
    value = struct.unpack('f', struct.pack('f', float(token[:-1])))[0]
    top, bottom = value.as_integer_ratio()
    def product(n):
        parts = []
        while n >= 2**30:
            factor = min(n & -n, 2**29)
            if factor <= 1:
                raise ValueError("Not an exact binary32 literal")
            parts.append(f"(float){factor}")
            n //= factor
        return "(" + "*".join(parts + [f"(float){n}"]) + ")"
    if bottom == 1:
        return product(top)
    # Divide in stages to avoid overflowing the denominator for subnormals.
    return "(" + product(top) + "/" + product(bottom)[1:-1].replace("*", "/") + ")"


def translate(zig, header, cpu, out):
    with tempfile.TemporaryDirectory() as tmp:
        source = Path(tmp) / "sym_device.h"
        source.write_text(SCALAR.sub(exact, header.read_text()))
        with out.open("wb") as f:
            subprocess.run([zig, "translate-c", "-target", cpu, source], stdout=f, check=True)


def string(s):
    # No user text becomes an identifier, preprocessor directive or comment.
    return '"' + ''.join(chr(b) if 32 <= b <= 126 and b not in (34, 63, 92)
                          else ("\\%03o" % b) for b in s.encode()) + '"'


def panel(p, names=()):
    by_name = {k["name"]: k for k in p["controls"]}
    if len(names) > 4 or len(set(names)) != len(names) or not set(names) <= by_name.keys():
        raise ValueError("Choose up to four different knobs from " + ", ".join(by_name))
    return [by_name[k] for k in names] if names else p["controls"][:4]


def lane(step, side):
    op = step["op"]
    i = int(side == "r")
    cell = f'd->cells[{step["cell"]}][{i}]'
    args = [f"r{x}.{side}" for x in step["in"] if x != 65535]
    a, b = (args + ["0", "0"])[:2]
    if op in INFIX:
        return f"({a} {INFIX[op]} {b})" + (" ? 1.f : 0.f" if op in ("less", "more") else "")
    if op == "neg":
        return "-" + a
    if op == "db":
        return f"sym_exp2({a}/6.0206f)"
    if op == "octaves":
        return f"sym_log2({a})"
    if op == "decibels":
        return f"6.0206f*sym_log2(sym_abs({a}))"
    if op == "load":
        return f"{cell}.a"
    if op in ("left", "right"):
        return f'r{step["in"][0]}.{op[0]}'
    if op in ("mono", "stereo"):
        x = step["in"][i if op == "stereo" else 0]
        return f"0.5f*(r{x}.l+r{x}.r)"
    if op == "pan":
        sign = "-" if side == "l" else "+"
        return f'{a}*sym_clip(1{sign}r{step["in"][1]}.l,0,1)'
    fn = op
    if op in OSC | FILTER:
        fn = "osc" if op in OSC else "filter"
        count = 2 if op in OSC else 3
        args = ["&" + cell, "d->rate", "SYM_" + op.upper()] + args + ["0"]*(count-len(args))
    elif op in MEMORY:
        if op == "follow":
            first = step["in"][0]
            args[0] = f"sym_max(sym_abs(r{first}.l),sym_abs(r{first}.r))"
        args = ["&" + cell, "d->rate"] + args
    elif op in CELL:
        args = ["&" + cell] + args
    return f"sym_{fn}({', '.join(args)})"


def header(p, chosen, *, signal_inputs=False):
    missing = sorted({s["op"] for s in p["steps"]} - SUPPORTED)
    if missing:
        raise ValueError("Unsupported board blocks: " + ", ".join(missing))
    cells, extended = layout(p)
    if any(ord(c) < 32 for c in p["title"]):
        raise ValueError("Device names must use printable characters")
    names = [k["name"] for k in chosen] + ["Unused"]*(4-len(chosen))
    defaults = [literal(k["share"]) for k in chosen] + ["0"]*(4-len(chosen))
    code = [
        "#ifndef SYM_DEVICE_H", "#define SYM_DEVICE_H",
        "#define SYM_DEVICE_NAME " + string(p["title"]),
        "#define SYM_DEVICE_ID " + string(slug(p["title"])),
        f'#define SYM_KIND_VOICE {int(p["sort"] == "osc")}',
        f'#define SYM_KIND_CONTROL {int(p["sort"] == "control")}',
        "#define SYM_CONTROL_COUNT 4", f"#define SYM_CELLS {cells}",
        "#define SYM_EXTENDED 1" if extended else "",
        "static const char *const sym_control_names[4] = {" + ", ".join(map(string,names)) + "};",
        "static const float sym_control_defaults[4] = {" + ", ".join(defaults) + "};",
        Path(__file__).with_name("dsp.h").read_text(),
        Path(__file__).with_name("extra.h").read_text() if extended else "",
    ]
    if signal_inputs:
        # Signal hosts can supply each Lab jack directly, in declared order.
        code += [
            "static inline void sym_process_signals(SymDevice *d, const float controls[4],",
            "                                       const SymPair *inputs, float *out_l, float *out_r) {",
            "    (void)d; (void)controls; (void)inputs;",
        ]
        if p["sort"] == "osc":
            code.append(f'    const int gate = inputs[{p["inputs"].index("gate")}].l > 0.5f;')
    else:
        code += [
            "static inline void sym_process(SymDevice *d, const float controls[4], float hz, int gate,",
            "                               float l, float r, float *out_l, float *out_r) {",
            "    (void)d; (void)controls; (void)hz; (void)gate; (void)l; (void)r;",
        ]
    # Only emit source registers that feed an instruction. The source language
    # permits unused lines, and the portable build enables unused-variable errors.
    used = {x for step in p["steps"] for x in step["in"]} | {p["out"]}

    def assign(reg, expr):
        if reg in used:
            code.append(f"    const SymPair r{reg} = {expr};")
        else:
            code.append(f"    (void)({expr});")

    for reg, name in enumerate(p["inputs"]):
        if reg in used:
            expr = {"pitch": "sym_both(sym_log2(hz/261.625565f))",
                    "gate": "sym_both(gate ? 1.f : 0.f)",
                    "in": "sym_pair(sym_clean(l), sym_clean(r))"}.get(name, "sym_both(0)")
            assign(reg, f"inputs[{reg}]" if signal_inputs else expr)
    for k in p["controls"]:
        if k["reg"] not in used:
            continue
        v = literal(k["start"])
        if k in chosen:
            x = f'sym_clip(sym_clean(controls[{chosen.index(k)}]),0,1)'
            lo, hi = literal(k["low"]), literal(k["high"])
            if k["way"] == "log":
                v = f'{lo}*sym_exp2({x}*{literal(math.log2(k["high"]/k["low"]))})'
            else:
                v = f"sym_mix({lo},{hi},{x})"
                if k["way"] == "whole":
                    v = f"sym_round({v})"
            if k["way"] != "whole":
                v = f'(controls[{chosen.index(k)}] == {literal(k["share"])} ? {literal(k["start"])} : {v})'
        assign(k["reg"], "sym_both("+v+")")
    for number in p["constants"]:
        if number["reg"] in used:
            assign(number["reg"], f'sym_both({literal(number["value"])})')
    clock = p["cells"]
    for s in p["steps"]:
        if s["op"] == "beat":
            s = dict(s, cell=clock)
            clock += 1
        if s["op"] == "keep":
            for i, side in enumerate("lr"):
                code.append(f'    d->cells[{s["cell"]}][{i}].a = r{s["in"][0]}.{side};')
        else:
            assign(s["to"], f'sym_pair({lane(s, "l")}, {lane(s, "r")})')
    if p["sort"] == "osc":
        code += ["    d->envelope = sym_clip(d->envelope + (gate ? 250.f : -33.333333f)/d->rate, 0, 1);"]
    gain = " * d->envelope" if p["sort"] == "osc" else ""
    for side in "lr":
        code.append(f'    *out_{side} = sym_clip(sym_clean(r{p["out"]}.{side}){gain}, -1, 1);')
    return "\n".join(code + ["}", "#endif", ""])
