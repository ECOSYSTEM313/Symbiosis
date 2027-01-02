#!/usr/bin/env python3
"""Catch known reference-machine names on native surfaces. See Docs/NativeNames.md."""
import argparse
from pathlib import Path
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
APP = ROOT / "zig-out/Symbiosis.app/Contents/MacOS/Symbiosis"
# Review terms only. These are neither reserved words nor an availability search.
TERMS = re.compile(r"""(?ix)
\b(?:
    moog|minimoog|roland|korg|akai|casio|teisco|crumar|yamaha|lexicon|eventide|
    buchla|polyfusion|arp[- ]?2[56]00|serge|oberheim|kawai|rhodes|wurlitzer|wurl[iy]|
    sequential[ ]circuits|pultec|neve|fairchild|distressor|ssl|focusrite|teletronix|
    ensoniq|hammond|mellotron|binson|tc[ ]electronic|boss[ ](?:dm-2|ce-1|tw-1)|rangemaster|fuzz[ ]face|uni[- ]?vibe|big[ ]muff|pro[ ]?co[ ]rat|sbf[- ]?325|fz-1|ams[ ]rmx16|
    spx90\w*|sde[- ]?3000|h3000|pcm[- ]?[476]\d|sh[- ]?101|tr[- ]?(?:808|909)|tb[- ]?303|
    ems[ ]vcs\w*|fender|marshall|vox[ ]ac\w*|prophet[- ]?[56]|juno[- ]?[16]\d*|
    larc|1176|la-2a|api[ ]2\d+|dx[- ]?7|jupiter[- ]?8|steinway|electro-harmonix|
    dimension[ ](?:d|ultra)|sdd[- ]?320|tc[ ]1210|strymon|timeline[ ]mx|proco[ ]rat|
    rmx[- ]?16|dmx[- ]?15|alesis|digitech|emt[- ]?\d+|shure|tc[ ]2290|urei|
    dbx|manley|(?<!\d\.)(?:303|808|909|1073|2520)(?!\.\d|\s*(?:Hz|ms|Ω|mA|dB)\b)|reaktor|ableton|uad|elektron|akg|klark[ ]teknik|sennheiser|
    neumann|cs[- ]80|tube[ ]screamer|clavinet|mistress|a/da|hydrasynth|ms[- ]?20|vcs[- ]?3|korg35|vari[- ]mu|10[ ]opto|dist[ ][23]|nuke|
    (?:afterglow|parallax|backspin|lattice|symphonic|dimension|nonlinear|latch)[ ]80
)\b""")
TAG = re.compile(r" \([a-zA-Z0-9_]+\)$")
FIELD = re.compile(r'\.(?:words|what|summary)\s*=\s*"([^"]*)"')
# The manuals also document connections to real instruments. Restrict checks
# there to the parts of the manual devoted to the native catalog.
SECTIONS = {
    "README.md": {"Instruments and drums", "Effects", "Mixing", "Audio devices", "Poly", "Rack"},
    "Docs/GUIDE.md": {"Device catalog", "MIDI effects", "Audio effects", "Instruments", "Vocoders and voice effects"},
    "Docs/USER_MANUAL.md": {"8. Instruments", "9. MIDI effects", "10. Audio effects", "13. The rack and the lab"},
}


def manual(path):
    sections = SECTIONS.get(path.relative_to(ROOT).as_posix())
    active = sections is None
    for number, line in enumerate(path.read_text().splitlines(), 1):
        if sections and (line.startswith("## ") or (path == ROOT / "README.md" and line.startswith("### "))):
            active = line.lstrip("# ").strip() in sections
        if active:
            # Keep link text and image captions. Ignore link destinations.
            yield number, re.sub(r'\]\([^)]*\)|(?:src|href)="[^"]*"', "", line)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--modules", type=Path, help="saved output of Symbiosis modules")
    args = parser.parse_args()
    if not args.modules and not APP.is_file():
        parser.error("Build the app first or pass --modules FILE")
    listing = (args.modules.read_text() if args.modules else
               subprocess.check_output([APP, "modules"], text=True))
    failures = []

    def check(where, line):
        match = TERMS.search(line)
        if match:
            failures.append(f"{where}: review {match[0]!r} in {line.strip()[:120]}")

    devices = 0
    for number, line in enumerate(listing.splitlines(), 1):
        if line and not line[0].isspace() and TAG.search(line):
            devices += 1
            line = TAG.sub("", line)  # stable file identifier, never the visible title
        check(f"modules:{number}", line)
    if not devices:
        parser.error("No device titles found in module listing")

    fields = 0
    # Match .name only where names do not double as compatibility keys.
    extra = re.compile(r'\.name\s*=\s*"([^"]*)"')
    native_dirs = ("src/rack/devices/", "src/fx/80s/", "src/fx/Pedals/", "src/chrono/engines/polyphony/",
                   "src/app/premade.zig", "src/app/voice_keys.zig")
    for path in sorted((ROOT / "src").rglob("*.zig")):
        match_names = path.relative_to(ROOT).as_posix().startswith(native_dirs)
        for number, line in enumerate(path.read_text().splitlines(), 1):
            if line.lstrip().startswith("//"):
                continue
            for value in FIELD.findall(line) + (extra.findall(line) if match_names else []):
                fields += 1
                check(f"{path.relative_to(ROOT)}:{number}", value)

    presets = []
    for folder in ("src", "CL1/Presets", "Rack", "Instruments"):
        presets.extend((ROOT / folder).rglob("*.symbiosis-preset"))
    presets.extend((ROOT / "src/fx/80s/ECOFX4/presets").glob("*.json"))
    for path in sorted(presets):
        check(path.relative_to(ROOT), path.stem.replace("_", " "))

    pages = [ROOT / path for path in SECTIONS]
    pages.extend(ROOT / "Docs" / f"{name}.md" for name in
                 ("DEVICE_REFERENCE", "EffectPanels", "PolyPanels", "RackPanels", "DRUM_MODULES",
                  "NativeNames", "PLUGIN_COMPARISON", "NEW_VOICES_AND_FILTERS",
                  "IonP8/README", "SliceX4/README", "Models", "compressors",
                  "vintage_preamps", "delays", "reverb"))
    pages.extend((ROOT / "src/rack/devices").glob("*/*.md"))
    pages.append(ROOT / "Rack/Apollo1/apollo1.md")
    pages.extend((ROOT / "Docs/EQS").glob("*.md"))
    pages.extend((ROOT / "CL1/Guides").glob("*.md"))
    pages.extend(p for p in (ROOT / "src/fx/80s").rglob("*.md") if "clap-1.2.6" not in p.parts)
    pages.extend((ROOT / "src/fx/Pedals").rglob("*.md"))
    pages.extend((ROOT / "Instruments").rglob("README.md"))
    pages.extend((ROOT / "Rack").glob("*/README.md"))
    for path in sorted(pages):
        for number, value in manual(path):
            check(f"{path.relative_to(ROOT)}:{number}", value)

    print(f"Checked {devices} devices, {fields} browser fields, "
          f"{len(presets)} preset filenames and {len(pages)} documentation files.")
    for message in failures:
        print(message, file=sys.stderr)
    return int(bool(failures))


if __name__ == "__main__":
    sys.exit(main())
