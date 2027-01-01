"""Lower a mono control Protein to ordinary MicroPython statements for EuroPi."""
import math
from pathlib import Path
import shutil

# Input arity, followed by the MicroPython expression. Cell indices and register
# numbers come from the compiler. Never interpolate user-entered text as code.
SIMPLE = {
    "add": (2, "{0} + {1}"), "sub": (2, "{0} - {1}"), "mul": (2, "{0} * {1}"),
    "div": (2, "0.0 if abs({1}) < 1e-9 else {0} / {1}"),
    "abs": (1, "abs({0})"), "neg": (1, "-{0}"), "floor": (1, "floor({0})"),
    "wrap": (1, "{0} % 1.0"), "min": (2, "min({0}, {1})"), "max": (2, "max({0}, {1})"),
    "less": (2, "float({0} < {1})"), "more": (2, "float({0} > {1})"),
    "mix": (3, "{0} + ({1} - {0}) * {2}"),
    "clip": (3, "max({1}, min({2}, {0}))"),
    "db": (1, "2.0 ** max(-60, min(60, {0} / 6.0206))"),
    "pick": (5, "{1} if {0} < 0.9999 else {2} if {0} < 1.9999 else {3} if {0} < 2.9999 else {4}"),
    "spreadcv": (4, "{0} + {3} + min(1.0, max(-1.0, {1})) * {2}"),
    "swingphase": (3, "_swing({0}, {1}, {2})"),
    "stutter": (4, "_stutter({0}, {1}, {2}, {3})"),
    "polar": (4, "_polar({0}, {1}, {2}, {3})"),
}
CELL = {"beat": 1, "ramp": 2, "random": 1, "hold": 2, "slew": 2, "follow": 2,
        "slope": 4, "decay": 2, "lfo": 2, "steps": 5, "riff": 3, "shiftreg": 5,
        "drift": 1, "chaos": 1, "burst": 4}
INPUTS = {"gate": "float(gate)", "in": "volts * 0.2", "pitch": "volts - 2.25",
          "mod": "volts * 0.2"}


def _number(x):
    v = float(x)
    if not math.isfinite(v) or abs(v) > 1e20:
        raise ValueError("EuroPi requires finite control values within ±1e20")
    return repr(v)


def _register(i):
    if type(i) is not int or not 0 <= i < 256:
        raise ValueError("Invalid register in EuroPi program")
    return "r[%d]" % i


def _lower(p, chosen):
    if p["sort"] != "control":
        raise ValueError("EuroPi accepts control Proteins only")
    cells = p["cells"]
    if not 0 <= cells <= 64 or len(p["steps"]) > 96:
        raise ValueError("EuroPi accepts up to 64 state cells and 96 instructions")
    if len(chosen) > 4 or any(k not in p["controls"] for k in chosen):
        raise ValueError("Choose up to four EuroPi controls from this Protein")
    defaults = []
    panel = []
    body = []
    known = set()
    for i, name in enumerate(p["inputs"]):
        if name not in INPUTS:
            raise ValueError("EuroPi cannot read " + name)
        body.append("%s = %s" % (_register(i), INPUTS[name]))
        known.add(i)
    for item in p["constants"]:
        defaults.append("%s = %s" % (_register(item["reg"]), _number(item["value"])))
        known.add(item["reg"])
    for knob in p["controls"]:
        reg = _register(knob["reg"])
        known.add(knob["reg"])
        defaults.append("%s = %s" % (reg, _number(knob["start"])))
        if knob not in chosen:
            continue
        low, high = _number(knob["low"]), _number(knob["high"])
        value = "values[%d]" % chosen.index(knob)
        if knob["way"] == "log":
            if knob["low"] <= 0 or knob["high"] <= 0:
                raise ValueError("Log controls need positive endpoints")
            expr = "%s * (%s / %s) ** %s" % (low, high, low, value)
        elif knob["way"] in ("even", "whole"):
            expr = "%s + (%s - %s) * %s" % (low, high, low, value)
            if knob["way"] == "whole":
                expr = "_nearest(%s)" % expr
        else:
            raise ValueError("Unsupported control scale")
        panel.append("%s = %s" % (reg, expr))
    for step in p["steps"]:
        op = step["op"]
        args = [i for i in step["in"] if i != 65535]
        if op not in SIMPLE and op not in CELL and op != "gatedelay":
            raise ValueError("Unsupported EuroPi block: " + op)
        arity = 2 if op == "gatedelay" else (CELL[op] if op in CELL else SIMPLE[op][0])
        if len(args) != arity or not known.issuperset(args):
            raise ValueError("Invalid inputs to EuroPi block " + op)
        values = [_register(i) for i in args]
        if op == "gatedelay":
            line = step["line"]
            if type(line) is not int or not 0 <= line < 8:
                raise ValueError("EuroPi supports eight gate delay lines")
            defaults.append("self.line%d = _Delay()" % line)
            expr = "self.line%d.tick(dt, %s)" % (line, ", ".join(values))
        elif op in SIMPLE:
            expr = SIMPLE[op][1].format(*values)
        else:
            # In the DAW the transport supplies beat(). Each board clock
            # gets its own phase so changing its length keeps it continuous.
            if op == "beat":
                cell = cells
                cells += 1
            else:
                cell = step["cell"]
            if type(cell) is not int or not 0 <= cell < cells or cells > 64:
                raise ValueError("Invalid state cell for " + op)
            if op in ("riff", "shiftreg"):
                defaults.append("self.cells[%d].row = [0.0] * 16" % cell)
            expr = "self.cells[%d].%s(dt, %s)" % (cell, op, ", ".join(values))
        body.append("%s = %s" % (_register(step["to"]), expr))
        known.add(step["to"])
    if p["out"] not in known:
        raise ValueError("Missing EuroPi output")
    body.append("return max(-1.0, min(1.0, %s))" % _register(p["out"]))
    return max(known) + 1, cells, defaults, panel, body


def supports(p):
    try:
        _lower(p, p["controls"][:4])
        return True
    except (ValueError, KeyError, TypeError, OverflowError):
        return False


def export(root, p, chosen):
    count, cells, initial, panel, body = _lower(p, chosen)
    here = Path(__file__).parent
    lines = [(here / "runtime.py").read_text(), "TITLE = " + ascii(p["title"]),
             "NAMES = " + ascii([item["name"] for item in chosen]),
             "START = [" + ", ".join(_number(k["share"]) for k in chosen) + "]",
             "", "class Program:", "    def __init__(self):",
             "        self.cells = [_Cell(n) for n in range(%d)]" % cells,
             "        self.r = r = [0.0] * %d" % count]
    lines += ["        " + line for line in initial]
    lines += ["", "    def panel(self, values):", "        r = self.r"]
    lines += ["        " + line for line in panel]
    lines += ["", "    def step(self, dt, gate, volts):", "        r = self.r"]
    lines += ["        " + line for line in body]
    (root / "sym_control.py").write_text("\n".join(lines) + "\n")
    shutil.copyfile(here / "runner.py", root / "main.py")
    shutil.copyfile(here / "README.md", root / "README.md")
