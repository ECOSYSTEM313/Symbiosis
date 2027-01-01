"""Research target. Translate resolved Lab registers to editable gen~ codebox text.

Only numeric constants, generated register names and known operators enter the
code. No Max binaries, SDK files or RNBO-generated sources are required.
"""
import math

INFIX = {"add": "+", "sub": "-", "mul": "*", "less": "<", "more": ">"}
SUPPORTED = set(INFIX) | {
    "abs", "min", "max", "floor", "neg", "mix", "clip", "div", "wrap", "sqrt",
    "db", "octaves", "hz", "tanh", "fold", "mono", "left", "right", "stereo",
    "load", "keep", "last", "sine", "lfo", "decay", "low1", "high1",
}
PORTS = {
    "osc": {"pitch": "(in1 - 60.0) / 12.0", "gate": "in2", "fm": "in3", "mod": "in4"},
    "effect": {"in": ("in1", "in2"), "side": ("in3", "in4"), "mod": "in5"},
}


def check(p):
    if p["sort"] not in PORTS:
        raise ValueError("GenExpr pilot accepts osc or effect")
    missing = {s["op"] for s in p["steps"]} - SUPPORTED
    if missing:
        raise ValueError("Unsupported GenExpr blocks: " + ", ".join(sorted(missing)))


def number(x):
    if not math.isfinite(x) or abs(x) > 1e20:
        raise ValueError("Expected a finite Lab number within ±1e20")
    return repr(float(x))


def generate(p, chosen):
    check(p)
    declarations, body, updates = [], [], []
    voice = p["sort"] == "osc"
    used = {p["out"]} | {r for s in p["steps"] for r in s["in"] if r != 65535}

    def assign(name, expr):
        body.append(f"{name} = {expr};")
        return name

    def remember(name, expr):
        declarations.append(f"History {name}(0);")
        updates.append(f"{name} = {expr};")

    def pair(reg, value):
        if reg in used:
            for side, expr in zip("lr", value if isinstance(value, tuple) else (value, value)):
                assign(f"r{reg}{side}", expr)

    for reg, name in enumerate(p["inputs"]):
        pair(reg, PORTS[p["sort"]][name])
    for i, k in enumerate(chosen, 1):
        declarations.append(f'Param sym{i}({number(k["share"])}, min=0, max=1);')
    for k in p["controls"]:
        expr = number(k["start"])
        if k in chosen:
            unit = f"min(1.0, max(0.0, sym{chosen.index(k)+1}))"
            lo = number(k["low"])
            if k["way"] == "log":
                expr = f'{lo} * pow(2.0, {unit} * {number(math.log2(k["high"]/k["low"]))})'
            else:
                expr = f'{lo} + {unit} * {number(k["high"]-k["low"])}'
                if k["way"] == "whole":
                    # Match sym_round, including halfway cases below zero.
                    expr = f"({expr}) < 0.0 ? -floor(0.5 - ({expr})) : floor(({expr}) + 0.5)"
        pair(k["reg"], expr)
    for value in p["constants"]:
        pair(value["reg"], number(value["value"]))

    def hz(x):
        return f"(261.625565 * pow(2.0, min(7.0, max(-12.0, {x}))))"

    def lane(s, side):
        op = s["op"]
        regs = s["in"]
        cell = f'h{s["cell"]}{side}'
        a, b, c = [f"r{x}{side}" if x != 65535 else "0.0" for x in regs[:3]]
        if op in INFIX:
            return f"{a} {INFIX[op]} {b}"
        if op in ("abs", "floor"):
            return f"{op}({a})"
        if op in ("min", "max"):
            return f"{op}({a}, {b})"
        if op == "neg":
            return "-" + a
        if op == "div":
            return f"abs({b}) < 0.000000001 ? 0.0 : {a} / {b}"
        if op == "wrap":
            return f"{a} - floor({a})"
        if op == "sqrt":
            return f"sqrt(max(0.0, {a}))"
        if op == "fold":
            x = f"(({a} + 1.0) * 0.25)"
            return f"1.0 - abs(4.0 * ({x} - floor({x})) - 2.0)"
        if op == "tanh":
            return f"abs({a}) < 0.01 ? {a} : tanh(max(-9.0, min(9.0, {a})))"
        if op == "mix":
            return f"{a} + ({b} - {a}) * {c}"
        if op == "clip":
            return f"max({b}, min({c}, {a}))"
        if op == "octaves":
            return f"log2(max(0.000001, {a}))"
        if op == "hz":
            return hz(a)
        if op == "db":
            return f"pow(2.0, max(-60.0, min(60.0, {a} / 6.0206)))"
        if op in ("left", "right"):
            return f"r{regs[0]}{op[0]}"
        if op in ("mono", "stereo"):
            i = regs[1 if op == "stereo" and side == "r" else 0]
            return f"0.5 * (r{i}l + r{i}r)"
        if op == "load":
            return cell
        if op in ("last", "keep"):
            remember(cell, a)
            return cell
        if op in ("sine", "lfo"):
            freq = hz(a) if op == "sine" else a
            phase = assign("next" + cell, f"{cell} + {freq} / samplerate")
            remember(cell, f"{phase} - floor({phase})")
            return f"sin(6.283185307179586 * ({cell} + {b}))"
        if op == "decay":
            gate = f"(r{regs[0]}l > 0.5)"
            value = assign("dec" + cell, f"({gate} && prev{cell} < 0.5) ? 1.0 : {cell}")
            remember("prev" + cell, gate)
            remember(cell, f"{value} < 0.000001 ? 0.0 : {value} * pow(2.0, -9965.8 / (max(0.05, r{regs[1]}l) * samplerate))")
            return value
        if op in ("low1", "high1"):
            g = assign("coef" + cell, f"tan(3.141592653589793 * min(0.49, max(0.00002, {b} / samplerate)))")
            w = assign("diff" + cell, f"({a} - {cell}) * {g} / (1.0 + {g})")
            remember(cell, f"{cell} + 2.0 * {w}")
            low = f"({cell} + {w})"
            return low if op == "low1" else f"{a} - {low}"
        raise ValueError(f"Unsupported GenExpr block: {op}")

    for step in p["steps"]:
        for side in "lr":
            expr = lane(step, side)
            if step["op"] != "keep":
                assign(f'r{step["to"]}{side}', expr)
    if voice:
        assign("envnext", "min(1.0, max(0.0, hgate + ((in2 > 0.5) ? 250.0 : -33.333333) / samplerate))")
        remember("hgate", "envnext")
    for index, side in enumerate("lr", 1):
        value = f'r{p["out"]}{side}' + (" * envnext" if voice else "")
        assign(f"out{index}", f"min(1.0, max(-1.0, {value}))")
    return "\n".join(declarations + [""] + body + [""] + updates) + "\n"


def export(root, p, chosen):
    (root / "device.genexpr").write_text(generate(p, chosen), encoding="utf-8")
    ports = ("Use one voice per instance. Connect MIDI note number as a signal to in1, "
             "gate (0 or 1) to in2, FM in octaves to in3 and modulation to in4. "
             "The gate drives a 4 ms attack and a 30 ms release." if p["sort"] == "osc" else
             "Connect stereo audio L/R to in1 and in2, optional sidechain L/R to in3 and in4 "
             "and modulation to in5.")
    lines = ["# Symbiosis GenExpr pilot", "", "Paste device.genexpr into a codebox inside gen~. "
             "Wire the numbered inputs and out1/out2 to the left and right outputs. "
             "Unused inputs may be absent. Start at low gain.", "", ports, "",
             "Parameters use normalized values from 0 to 1. See panel.json for ranges and curves.", ""]
    for i, k in enumerate(chosen, 1):
        lines.append(f'- sym{i} maps to {k["name"]} and starts at {k["share"]:.6g}.')
    lines.extend(["", "For Push, build a Max for Live wrapper, map parameters, freeze and test on the unit. "
                  "For Move, put gen~ inside RNBO and use the Move simulator before exporting. "
                  "This folder contains editable source only. Hardware support and licensing depend on the host toolchain."])
    (root / "README.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
