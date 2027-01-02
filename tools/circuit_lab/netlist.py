#!/usr/bin/env python3
"""Import plain passive R/C lines into a new Symbiosis Circuit Bench slot."""

import argparse
from decimal import Decimal, localcontext
import json
from pathlib import Path
import re
import sys

MAX_BYTES = 65536
MAX_PARTS = 16
NODES = {"IN": 1, "OUT": 2, "GND": 0, **{str(i): i for i in range(10)},
         **{f"N{i}": i for i in range(3, 10)}}
# Board.Item.model indexes the factory catalog. Each part also carries an
# independent Stock entry so Reset returns to the value in the input.
MODELS = {"R": (5, "resistor"), "C": (6, "capacitor")}
PREFIX = {"": 0, "meg": 6, "k": 3, "m": -3, "u": -6, "n": -9, "p": -12}
REFERENCE = re.compile(r"[RCrc][A-Za-z0-9_-]{0,9}")
VALUE = re.compile(r"([+]?(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)(?:[Ee][+-]?[0-9]{1,2})?)([A-Za-zµμΩ]*)")


def amount(token, kind):
    """Check limits before floating-point rounding. Board units are ohms and nF."""
    match = VALUE.fullmatch(token) if len(token) <= 64 else None
    if not match:
        raise ValueError("expected a positive numeric value and an optional unit")
    number, suffix = match.groups()
    suffix = suffix.lower().replace("µ", "u").replace("μ", "u")
    units = ("ohms", "ohm", "ω", "r") if kind == "R" else ("f",)
    for unit in units:
        if suffix.endswith(unit):
            suffix = suffix[:-len(unit)]
            break
    if suffix not in PREFIX:
        raise ValueError("unsupported prefix or wrong unit for this part")
    with localcontext() as ctx:
        ctx.prec = 64
        n = Decimal(number).scaleb(PREFIX[suffix] + (9 if kind == "C" else 0))
        if not Decimal("0.001") <= n <= 10_000_000:
            unit = "ohms" if kind == "R" else "nF"
            raise ValueError(f"Bench needs a value from 0.001 to 10000000 {unit}")
        return float(n)


def component(line):
    fields = line.split()
    if len(fields) != 4 or not REFERENCE.fullmatch(fields[0]):
        raise ValueError("expected R or C reference (1–10 characters), two nodes and a value")
    ref, left, right, token = fields
    if not (left.isascii() and right.isascii()):
        raise ValueError("invalid node label")
    try:
        a, b = NODES[left.upper()], NODES[right.upper()]
    except KeyError as exc:
        raise ValueError("expected IN, OUT, GND, N3–N9 or one digit 0–9") from exc
    if a == b:
        raise ValueError("both terminals use the same node")
    kind = ref[0].upper()
    model, name = MODELS[kind]
    value = amount(token, kind)
    stock = {"ref": ref, "kind": name, "amount": value, "tolerance": 0,
             "origin": "nominal", "source": "Passive netlist import"}
    return {"model": model, "own": stock, "amount": value, "a": a, "b": b}


def check_network(items):
    # The two walks mirror src/analog/network.zig. Ground alone cannot
    # transmit the drive, but it can reference an otherwise isolated net.
    edges = [(item["a"], item["b"]) for item in items]
    used = {node for edge in edges for node in edge}
    if 0 not in used:
        raise ValueError("missing ground (0 or GND)")

    def reach(start):
        seen = set(start)
        for _ in range(len(used)):
            for a, b in edges:
                if 0 not in start and (a == 0 or b == 0):
                    continue
                if a in seen or b in seen:
                    seen.update((a, b))
        return seen

    if 2 not in reach({1}):
        raise ValueError("no path from IN to OUT without going through ground")
    if used - reach({0, 1}):
        raise ValueError("floating group of parts")


def layout(items):
    cols = 2 if len(items) <= 4 else 3 if len(items) <= 9 else 4
    rows = (len(items) + cols - 1) // cols
    for i, item in enumerate(items):
        row, col = divmod(i, cols)
        width = min(cols, len(items) - row * cols)
        # Board coordinates are independent of zoom. Leave headroom
        # above the first row for the bench legend.
        item["x"] = 500 + (2 * col - width + 1) * {2: 250, 3: 190, 4: 161}[cols]
        item["y"] = 550 if rows == 1 else 140 + 820 * row // (rows - 1)


def parse(text):
    if any(ord(c) < 32 and c not in "\r\n\t" for c in text):
        raise ValueError("unexpected control character in input")
    items = []
    names = set()
    ended = False
    for n, raw in enumerate(text.splitlines(), 1):
        line = raw.strip()
        if not line or line.startswith("*"):
            continue
        line = re.split(r";|\$|//", line, maxsplit=1)[0].strip()
        if not line:
            continue
        if ended:
            raise ValueError(f"line {n}: unexpected content after .end")
        if line.lower() == ".end":
            ended = True
            continue
        if line.startswith("."):
            raise ValueError(f"line {n}: directives are unsupported except a final .end")
        if len(items) >= MAX_PARTS:
            raise ValueError(f"line {n}: Circuit Bench holds at most {MAX_PARTS} parts")
        try:
            part = component(line)
        except ValueError as exc:
            raise ValueError(f"line {n}: {exc}") from exc
        name = part["own"]["ref"].upper()
        if name in names:
            raise ValueError(f"line {n}: duplicate reference {name}")
        names.add(name)
        items.append(part)

    check_network(items)
    layout(items)
    # Zig decodes a fixed [16]Item. Empty objects use Item's defaults.
    return {"version": 1, "count": len(items), "items": items + [{} for _ in range(MAX_PARTS - len(items))]}


def convert(source, folder, slot):
    if slot not in range(1, 9):
        raise ValueError("choose a slot from 1 through 8")
    with source.open("rb") as stream:
        data = stream.read(MAX_BYTES + 1)
    if len(data) > MAX_BYTES:
        raise ValueError("netlist exceeds 64 KiB")
    board = parse(data.decode("utf-8-sig"))
    payload = json.dumps(board, indent=2) + "\n"
    if len(payload) > MAX_BYTES:
        raise ValueError("drawing exceeds the Circuit Bench file limit")
    target = folder / f"Bench-{slot}.circuit.json"
    with target.open("x", encoding="ascii") as stream:
        stream.write(payload)
    return target


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("--slot", type=int, choices=range(1, 9), required=True)
    parser.add_argument("--output-dir", type=Path, default=Path.cwd(),
                        help="existing folder for Bench-N.circuit.json (default: current directory)")
    args = parser.parse_args()
    try:
        path = convert(args.source, args.output_dir, args.slot)
    except FileExistsError:
        print("Slot file exists. Choose another slot or output directory.", file=sys.stderr)
        return 1
    except (OSError, ValueError) as exc:
        print(f"Import failed: {exc}", file=sys.stderr)
        return 1
    print(f"Created {path}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
