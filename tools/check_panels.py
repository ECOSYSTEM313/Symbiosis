#!/usr/bin/env python3
"""Check the local image paths and section links in the native device index."""
from functools import lru_cache
from pathlib import Path
from urllib.parse import unquote, urlsplit
import re

root = Path(__file__).resolve().parents[1]
docs = root / "Docs"
pages = ["EffectPanels.md", "PolyPanels.md", "RackPanels.md", "DEVICE_REFERENCE.md"]
files = [docs / f for f in pages] + [root / "README.md"]
files.extend((root / "Rack").glob("*/*.md"))
files.extend((root / "Instruments" / "Poly").glob("*/README.md"))
files.extend(docs / f for f in ("compressors.md", "vintage_preamps.md", "delays.md", "reverb.md", "CircuitBench.md"))


@lru_cache(None)
def anchors(p):
    text = p.read_text()
    ids = set(re.findall(r'<a (?:name|id)="([^"]+)"', text))
    for title in re.findall(r"^#+ (.+)$", text, re.M):
        ids.add(re.sub(r"[^\w\- ]", "", title.strip().lower()).replace(" ", "-"))
    return ids


def links(p):
    text = p.read_text()
    if p.name not in pages and p != root / "README.md":
        text = "\n".join(line for line in text.splitlines() if any(f in line for f in pages))
    for match in re.finditer(r'(?:href="|src="|\]\()([^)"\n]+)', text):
        link = urlsplit(match[1])
        if link.netloc or link.scheme:
            continue
        dest = (p.parent / unquote(link.path)).resolve() if link.path else p
        yield dest, unquote(link.fragment)


if __name__ == "__main__":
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
