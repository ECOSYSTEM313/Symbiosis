#!/usr/bin/env python3
"""Writes Docs/DEVICE_REFERENCE.md from the app's own list of modules.

    zig build
    zig-out/Symbiosis.app/Contents/MacOS/Symbiosis modules | python3 tools/device_reference.py
"""
import re
import sys
from pathlib import Path

root = Path(__file__).resolve().parent.parent
browser = (root / "src/app/ui/browser.zig").read_text()

body = browser[browser.index("pub fn shelfOf"):]
body = body[:body.index("\n}\n")]
shelf_of = {}
for kinds, shelf in re.findall(r"^\s*((?:\.\w+,\s*)*\.\w+)\s*=>\s*\.(\w+),", body, re.M):
    for kind in re.findall(r"\.(\w+)", kinds):
        shelf_of[kind] = shelf
titles = dict(re.findall(r'^\s*\.(\w+) => "([^"]+)",', browser, re.M))

order = ["instruments", "drums", "midi", "dynamics", "tone", "drive", "motion", "space",
         "pitch", "voice", "strips", "sources", "filters", "vintage", "control",
         "generators", "nature", "chaos", "life", "processors", "tools", "proteins"]

devices = []
for line in sys.stdin.read().splitlines():
    if not line:
        continue
    if not line.startswith(" "):
        m = re.match(r"(.*) \((\w+)\)$", line)
        if not m:
            sys.exit(f"unexpected line: {line}")
        devices.append({"title": m[1], "kind": m[2], "in": "", "out": "", "settings": []})
        continue
    name, _, value = line.strip().partition(": ")
    if name in ("in", "out"):
        devices[-1][name] = value
    else:
        devices[-1]["settings"].append((name, value))


def folded(settings):
    """Numbered settings that only differ in their number become one row."""
    rows = []  # [key, first, last, name, value]
    for name, value in settings:
        m = re.match(r"(.*?)(\d+)(.*)$", name)
        key = (m[1], m[3], value) if m else None
        n = int(m[2]) if m else 0
        if key and rows and rows[-1][0] == key and rows[-1][2] == n - 1:
            rows[-1][2] = n
        else:
            rows.append([key, n, n, name, value])
    return [(f"{key[0]}{first} to {last}{key[1]}" if key and last > first else name, value)
            for key, first, last, name, value in rows]


def cell(text):
    return text.replace("|", "\\|")


shelves = {}
for d in devices:
    shelf = shelf_of.get(d["kind"])
    if shelf:
        shelves.setdefault(shelf, []).append(d)
missing = set(shelves) - set(order)
if missing:
    sys.exit(f"shelves without a place: {missing}")


def anchor(title):
    return re.sub(r"[^\w\- ]", "", title.lower()).replace(" ", "-")


out = ["# Symbiosis Device Reference", "",
       "Every built-in device with its jacks and settings, grouped as in the browser. "
       "A `*` marks the value a choice starts at. For ranges, the last number is the starting value. "
       "See the [user manual](USER_MANUAL.md) for how to use them.", "",
       "This file is written by `tools/device_reference.py`. Do not edit it by hand.", "",
       "## Contents", ""]
out += [f"- [{titles[s]}](#{anchor(titles[s])})" for s in order if s in shelves]
for shelf in order:
    if shelf not in shelves:
        continue
    out += ["", f"## {titles[shelf]}"]
    for d in shelves[shelf]:
        out += ["", f"### {d['title']}", ""]
        if d["in"]:
            out.append(f"**In:** {d['in']}  ")
        if d["out"]:
            out.append(f"**Out:** {d['out']}")
        if d["settings"]:
            out += ["", "| Setting | Values |", "| --- | --- |"]
            out += [f"| {cell(n)} | {cell(v)} |" for n, v in folded(d["settings"])]

(root / "Docs/DEVICE_REFERENCE.md").write_text("\n".join(out) + "\n")
print(sum(map(len, shelves.values())), "devices")
