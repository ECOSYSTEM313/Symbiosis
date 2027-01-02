#!/usr/bin/env python3
"""Writes Docs/DEVICE_REFERENCE.md from the app's own list of modules.

    zig build
    zig-out/Symbiosis.app/Contents/MacOS/Symbiosis modules | python3 tools/device_reference.py
"""
import argparse
import re
import sys
from pathlib import Path

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--check", action="store_true", help="fail on stale documentation without writing")
args = parser.parse_args()
root = Path(__file__).resolve().parent.parent
browser = (root / "src/app/ui/browser.zig").read_text()

body = browser[browser.index("pub fn shelfOf"):]
body = body[:body.index("\n}\n")]
shelf_of = {}
for kinds, shelf in re.findall(r"^\s*((?:\.\w+,\s*)*\.\w+)\s*=>\s*\.(\w+),", body, re.M):
    for kind in re.findall(r"\.(\w+)", kinds):
        shelf_of[kind] = shelf
titles = dict(re.findall(r'^\s*\.(\w+) => "([^"]+)",', browser, re.M))

# Keep the parent visible for decade labels that could belong to another family.
for key in ("seventies", "modern_pedals"):
    titles[key] = f'{titles["pedals"]} · {titles[key]}'

order = ["instruments", "poly", "mono", "drums", "drum_synths", "midi", "dynamics", "tone", "drive", "motion", "space",
         "pitch", "eighties", "pedals", "seventies", "modern_pedals", "voice", "strips", "sources", "filters", "vintage", "control",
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


def pad_settings(settings):
    """Combine matching columns across banks without merging the three inserts."""
    groups = {}
    for name, value in settings:
        m = re.fullmatch(r"(.+?) (\d+)(?:\.(\d+))?", name)
        if not m:
            yield name, value
            continue
        groups.setdefault((m[1], m[3], value), []).append(int(m[2]))
    for (control, slot, value), pads in groups.items():
        suffix = f" · slot {slot}" if slot else ""
        if pads == list(range(pads[0], pads[-1] + 1)) and len(pads) > 1:
            yield f"{control} {pads[0]} to {pads[-1]}{suffix}", value
        else:
            for pad in pads:
                yield f"{control} {pad}{suffix}", value


def cell(text):
    return text.replace("|", "\\|")


shelves = {}
for d in devices:
    shelf = shelf_of.get(d["kind"])
    if shelf:
        shelves.setdefault(shelf, []).append(d)
# These are project infrastructure. Every other module belongs on a browser shelf.
internal = {"track", "tape", "channel", "out", "plugin"}
unlisted = {d["kind"] for d in devices} - shelf_of.keys() - internal
if unlisted:
    sys.exit(f"Missing browser shelf for {sorted(unlisted)}")
missing = set(shelves) - set(order)
if missing:
    sys.exit(f"shelves without a place: {missing}")


def anchor(title):
    return re.sub(r"[^\w\- ]", "", title.lower()).replace(" ", "-")


# The section names double as stable links back from the small README panels.
def headings(file):
    return re.findall(r"^## (.+)$", (root / "Docs" / file).read_text(), re.M)


racks = headings("RackPanels.md")
poly = dict(zip(
    "keys mallet artemis octavia traveler leto ceres mega_parsec nimbus ion_p8 wave16 cl1_morph reef".split(),
    ["Keys", "Mallet", "Artemis 16", "Octavia 12", "Traveler 01", "LETO X Poly",
     "CERES 01", "MegaParsec", "Nimbus", "Ion P8", "Wave 16", "CL1 Morph", "Coral Reef 12"]))
poly["helix_f8"] = "Helix F8"
poly.update({k: "Felucca" for k in shelf_of if k.startswith("fm1_")})


def panel(device):
    kind = device["kind"]
    if (root / "Docs" / "EffectPanels" / (kind + ".png")).is_file():
        return "EffectPanels.md#" + kind
    if kind.startswith("foundry_"):
        return "Foundry.md"
    if kind == "surround51":
        return "Surround51.md"
    if kind == "pigeon":
        return "../src/app/assets/hardware-synth.png"
    if kind == "cc_line":
        return "DeviceCoverage.md#midi-and-performance"
    if kind == "drums":
        return "DrumStation.md"
    if kind in poly:
        return "PolyPanels.md#" + anchor(poly[kind])
    title = device["title"].split(",")[0]
    for name in ("Vesta1", *racks):
        if title == name or title.startswith(name + " "):
            return "RackPanels.md#" + anchor("Vesta1 Orbit" if name == "Vesta1" else name)
    return None


out = ["# Symbiosis Device Reference", "",
       "[Effects gallery](EffectPanels.md) · [Poly gallery](PolyPanels.md) · [Modular gallery](RackPanels.md)", "",
       "Every built-in device with its jacks and settings, grouped as in the browser. "
       "A `*` marks the value a choice starts at. For ranges, the last number is the starting value. "
       "See the [user manual](USER_MANUAL.md) for how to use them.", "",
       "This file is written by `tools/device_reference.py`. Do not edit it by hand.", "",
       "## Contents", ""]
out += [f"- [{titles[s]}](#{anchor(titles[s])})" for s in order if s in shelves]
for shelf in order:
    if shelf not in shelves:
        continue
    if shelf == "poly":
        out += ['', '<a id="instruments"></a>']
    out += ["", f"## {titles[shelf]}"]
    if shelf == "drum_synths":
        out += ["", "[Find a sound by pad](../Instruments/Drums/README.md#studio-94) · [Kit Rack](KitRack.md) · [Step keys](DrumKeys.md)"]
    for d in shelves[shelf]:
        out += ["", f"### {d['title']}", ""]
        if picture := panel(d):
            out += [f"[View full panel]({picture})", ""]
        if d["in"]:
            out.append(f"**In:** {d['in']}<br>")
        if d["out"]:
            ports = d["out"]
            if d["kind"] == "drums":
                ports = ports.split(", Pad 1 (audio)")[0] + ". [Pad outputs 1–128](KitRack.md#add-a-rack-processor-to-one-pad) are managed by each pad’s rack chain."
            out.append(f"**Out:** {ports}")
        if d["settings"]:
            out += ["", "| Setting | Values |", "| --- | --- |"]
            group = pad_settings if d["kind"] == "drums" else folded
            out += [f"| {cell(n)} | {cell(v)} |" for n, v in group(d["settings"])]

reference = root / "Docs/DEVICE_REFERENCE.md"
text = "\n".join(out) + "\n"
if not any(shelves.values()):
    sys.exit("No devices found. Supply the output of Symbiosis modules.")
if args.check:
    if reference.read_text() != text:
        sys.exit("Stale device reference. Regenerate with tools/device_reference.py and review the diff.")
else:
    reference.write_text(text)
print(sum(map(len, shelves.values())), "devices")
