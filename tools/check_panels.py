#!/usr/bin/env python3
"""Check the local image paths and section links in the native device index."""
from functools import lru_cache
from pathlib import Path
from urllib.parse import unquote, urlsplit
import re
import argparse

root = Path(__file__).resolve().parents[1]
docs = root / "Docs"
pages = ["README.md", "research/README.md", "RELEASE.md", "BETA_CHECKS.md", "TABLETS.md", "CONSOLES.md", "NEARBY.md", "PLATFORMS.md",
         "EffectPanels.md", "PolyPanels.md", "RackPanels.md", "DEVICE_REFERENCE.md", "CircuitBench.md",
         "DrumStation.md", "DrumKeys.md", "KitRack.md", "RackWindow.md", "DeviceCoverage.md",
         "Foundry.md", "Surround51.md", "FreezeR09.md", "ChronoDrums.md", "TrackBoxes.md", "LoopLoom.md", "LiveTools.md"]
files_lab = list((root / "tools" / "circuit_lab").glob("*.md"))
fx = root / "src" / "fx" / "80s"
files_lab.extend(p for p in fx.rglob("*.md") if "clap-1.2.6" not in p.parts)
files_lab.extend((root / "src/fx/Pedals").rglob("*.md"))
files_lab.append(docs / "NativeNames.md")
files_lab.extend([root / "Instruments/Drums/README.md", root / "src/drums/README.md"])
files_lab.extend((docs / "EQS").glob("*.md"))
files = files_lab + [docs / f for f in pages] + [root / "README.md"]
files.extend((root / "Rack").glob("*/*.md"))
files.extend((root / "Instruments" / "Poly").glob("*/README.md"))
files.extend(docs / f for f in ("compressors.md", "vintage_preamps.md", "delays.md", "reverb.md", "GUIDE.md", "USER_MANUAL.md"))


@lru_cache(None)
def anchors(p):
    text = p.read_text()
    ids = set(re.findall(r'<a (?:name|id)="([^"]+)"', text))
    for title in re.findall(r"^#+ (.+)$", text, re.M):
        ids.add(re.sub(r"[^\w\- ]", "", title.strip().lower()).replace(" ", "-"))
    return ids


def links(p):
    # Display equations can contain adjacent brackets and parentheses.
    text = re.sub(r"(?ms)^\$\$[ \t]*\n.*?^\$\$[ \t]*$", "", p.read_text())
    if p.name not in pages and p not in files_lab and p != root / "README.md":
        text = "\n".join(line for line in text.splitlines() if any(f in line for f in pages))
    for match in re.finditer(r'(?:href="|src="|\]\()([^)"\n]+)', text):
        link = urlsplit(match[1])
        if link.netloc or link.scheme:
            continue
        dest = (p.parent / unquote(link.path)).resolve() if link.path else p
        yield dest, unquote(link.fragment)


def effect_previews():
    """Use the first picture in each labeled device or circuit section."""
    result = ["<!-- effect-previews -->"]
    text = (docs / "EffectPanels.md").read_text()
    for group in re.split(r"^## ", text, flags=re.M)[1:]:
        family = group.splitlines()[0]
        cards = []
        for entry in re.split(r'^<a id="', group, flags=re.M)[1:]:
            anchor = entry.split('"', 1)[0]
            title = re.search(r"^#{4,5} (.+)$", entry, re.M)[1].split(" · ")[0]
            photo = re.search(r'!\[.*?\]\((EffectPanels/[^)]+)\)', entry)[1]
            url = f"Docs/EffectPanels.md#{anchor}"
            cards.append(f'<a href="{url}"><img width="185" src="Docs/{photo}" alt="{title}"><br>{title}</a>')
        result += ["", "<details>", f"<summary>{family} · {len(cards)} panels</summary>", "",
                   "| | | | |", "| :---: | :---: | :---: | :---: |"]
        for i in range(0, len(cards), 4):
            result.append("| " + " | ".join((cards[i:i + 4] + [""] * 4)[:4]) + " |")
        result += ["", "</details>"]
    return "\n".join(result + ["", "<!-- end-effect-previews -->"])


def check_index(update):
    readme = root / "README.md"
    old = readme.read_text()
    start = old.index("<!-- effect-previews -->")
    end = old.index("<!-- end-effect-previews -->", start) + len("<!-- end-effect-previews -->")
    new = old[:start] + effect_previews() + old[end:]
    if new != old:
        if not update:
            raise SystemExit("Refresh the effect previews with python3 tools/check_panels.py --update")
        readme.write_text(new)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--update", action="store_true", help="Refresh the README grids from EffectPanels.md")
    check_index(parser.parse_args().update)
    checked = 0
    errors = set()
    for page in files:
        for dest, anchor in links(page):
            checked += 1
            if not dest.exists() or (anchor and dest.suffix == ".md" and anchor not in anchors(dest)):
                errors.add(f"{page.relative_to(root)} -> {dest}#{anchor}")
    if errors:
        raise SystemExit("\n".join(sorted(errors)))
    print(f"Verified {checked} local links across {len(files)} documents.")
