#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-or-later
"""Local FM-1 source manager for the extracted Symbiosis Community kit."""
import argparse
from dataclasses import dataclass
from functools import partial
import hashlib
from http.server import ThreadingHTTPServer
import json
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import webbrowser

from preview import Assets, compile_export

KIT = Path(__file__).resolve().parent
DEFAULT_LIBRARY = Path.home() / "Music" / "Symbiosis" / "FM-1"
TARGETS = ("host", "web", "rfm1")
ROLES = {
    "Pulsar 8": "Acid bass", "Felucca Analog": "Detuned oscillators",
    "Felucca Lofi": "Chip synth", "Felucca Noise": "Noise and percussion",
    "Felucca Phase": "Phase distortion", "Felucca Trio": "Stacked pitches",
    "Felucca Wheel": "Tonewheel organ",
}
REQUIRED = {"app.c", "app.h", "sym_fm1.c", "sym_fm1.h", "sym_patch.h", "words.tsv", "fm1.toml", "LICENSE"}
PATCH = r"(?m)^#define[ \t]+SYM_FM1_PATCH[ \t]+\{([0-9, \t]+)\}[ \t]*\r?$"
COUNT = r"(?m)^#define[ \t]+SYM_FM1_VOICES[ \t]+([1-8])[ \t]*\r?$"


def single(pattern, text, what):
    matches = re.findall(pattern, text)
    if len(matches) != 1:
        raise ValueError(f"Expected a single {what} in this Symbiosis export")
    return matches[0]


def validate(values, voices):
    if len(values) != 8 or any(not 0 <= n <= 127 for n in values):
        raise ValueError("Use eight knob values from 0 to 127")
    if not 1 <= voices <= 8:
        raise ValueError("Choose 1 to 8 voices")


def manifest(text):
    # The export uses a narrow TOML subset, one assignment per line. Reject
    # custom build hooks, path lists and flags before handing it to fm1-base.
    fixed = {"o2": ["sym_fm1.c"], "os": ["sym_fm1.c"],
             "o2_cflags": ["-fwrapv", "-fno-strict-aliasing"], "toolchain": "open"}
    fields = {"name", "id_prefix", "usb_manufacturer", "usb_product", "companion",
              "usb_audio_in", "usb_audio_out", "licence", "author", "repo",
              "credits", "tagline", "description", "tags"}
    out = {}
    for line in text.splitlines():
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        key, _, raw = line.partition("=")
        key = key.strip()
        if key in out or key not in fields and key not in fixed:
            raise ValueError(f"Unsupported or duplicate fm1.toml key {key!r}")
        out[key] = json.loads(raw)
        if key in fixed and out[key] != fixed[key]:
            raise ValueError(f"Use the exported {key} setting in fm1.toml")
    name = out.get("name")
    if not isinstance(name, str) or not re.fullmatch(r"[A-Za-z0-9_-]{1,64}", name):
        raise ValueError("Invalid project name in fm1.toml")
    return name


@dataclass
class Project:
    path: Path
    files: dict
    identifier: str
    title: str
    labels: list
    values: list
    voices: int
    digest: str

    @property
    def role(self):
        return ROLES.get(self.title, "Custom instrument")

    @classmethod
    def read(cls, folder):
        path = Path(folder).expanduser()
        if path.is_symlink() or not path.is_dir():
            raise ValueError(f"Choose a real source folder: {path}")
        files = {}
        for item in sorted(path.iterdir()):
            if item.name.startswith(".") or item.name in ("web", "build"):
                continue
            if item.is_symlink() or not item.is_file() or item.stat().st_size > 8_000_000:
                raise ValueError(f"Expected a regular export file up to 8 MB: {item.name}")
            if item.name != "LICENSE" and item.suffix not in (".c", ".h", ".tsv", ".toml", ".txt", ".md"):
                raise ValueError(f"Unsupported file in source export: {item.name}")
            files[item.name] = item.read_bytes()
        missing = REQUIRED.difference(files)
        if missing:
            raise ValueError("Missing " + ", ".join(sorted(missing)))
        identifier = manifest(files["fm1.toml"].decode())
        title = single(r'(?m)^#define\s+SYM_FM1_NAME\s+"([^"\r\n]+)"', files["sym_fm1.h"].decode(), "instrument title")
        patch = files["sym_patch.h"].decode()
        values = [int(v) for v in single(PATCH, patch, "startup patch").split(",")]
        voices = int(single(COUNT, patch, "voice count"))
        validate(values, voices)
        if "SYM_FM1_ENGINE" in patch:
            if "FELUCCA-LICENSE.txt" not in files:
                raise ValueError("Keep the Felucca license with this source export")
            raw = single(r"#define\s+SYM_FM1_LABELS\s+\{([^}]+)\}", patch, "knob table")
        else:
            raw = single(r"sym_fm1_labels\[8\]\s*=\s*\{([^}]+)\}", files["sym_fm1.c"].decode(), "knob table")
        labels = json.loads("[" + raw + "]")
        if len(labels) != 8 or not all(isinstance(x, str) and x for x in labels):
            raise ValueError("Expected eight knob names")
        checksum = hashlib.sha256()
        for name, data in files.items():
            checksum.update(name.encode() + b"\x00" + len(data).to_bytes(8, "big") + data)
        return cls(path.resolve(), files, identifier, title, labels, values, voices, checksum.hexdigest())

    def copy_to(self, destination, values=None, voices=None):
        # Every operation uses the exact bytes inspected by the user.
        files = dict(self.files)
        if values is not None or voices is not None:
            values = self.values if values is None else values
            voices = self.voices if voices is None else voices
            validate(values, voices)
            if values != self.values or voices != self.voices:
                patch = files["sym_patch.h"].decode()
                for pattern, value in ((PATCH, ",".join(map(str, values))), (COUNT, str(voices))):
                    found = re.search(pattern, patch)
                    patch = patch[:found.start(1)] + value + patch[found.end(1):]
                files["sym_patch.h"] = patch.encode()
        for name, data in files.items():
            with (destination / name).open("xb") as f:
                f.write(data)


def revisions(parent):
    return sorted((v for v in parent.glob("v[0-9]*") if re.fullmatch(r"v[0-9]{4,12}", v.name)),
                  key=lambda v: int(v.name[1:]), reverse=True)


def fresh(parent):
    parent.mkdir(parents=True, exist_ok=True)
    number = 1 + max((int(v.name[1:]) for v in revisions(parent)), default=0)
    while True:
        out = parent / f"v{number:04d}"
        try:
            out.mkdir()
            return out
        except FileExistsError:
            number += 1


def location(base, *names):
    path = base.expanduser().resolve()
    for name in names:
        path /= name
        if path.is_symlink():
            raise ValueError(f"Use real folders inside the library: {path}")
    return path


def snapshot(project, library, values=None, voices=None):
    out = fresh(location(library, "Versions", project.identifier))
    try:
        project.copy_to(out, values, voices)
        return Project.read(out)
    except Exception:
        shutil.rmtree(out)
        raise


def sources(kit, library):
    for path in sorted((kit / "Projects").glob("*")):
        if not path.name.startswith("."):
            yield "Kit", path
    versions = location(library, "Versions")
    if versions.is_dir():
        for group in sorted(versions.iterdir()):
            if group.is_dir() and not group.is_symlink():
                for path in revisions(group):
                    yield path.name, path


def build_root(project, library, kind):
    if kind not in TARGETS:
        raise ValueError("Choose host, web or rfm1")
    return location(library, "Builds", project.identifier, project.digest, kind)


def products(project, kit, library):
    results = {}
    # Prebuilt sounds are usable only for byte-identical source exports.
    catalog = kit / "Projects.json"
    if catalog.is_file():
        stock = json.loads(catalog.read_text()).get(project.digest)
        if stock:
            if not re.fullmatch(r"[a-z]+", stock["web"]) or not re.fullmatch(r"[a-zA-Z0-9_+.-]+[.]rfm1", stock["rfm1"]):
                raise ValueError("Invalid bundle entry in Projects.json")
            web = location(kit, "web", stock["web"])
            module = location(kit, "RemoteFM1", stock["rfm1"])
            if (web / "app.wasm").is_file() and (web / "index.html").is_file():
                results["web"] = web
            if module.is_file():
                results["rfm1"] = module
    for kind in TARGETS:
        versions = build_root(project, library, kind)
        for item in revisions(versions):
            marker = item / "complete.txt"
            if (item.is_symlink() or marker.is_symlink() or not marker.is_file()
                    or marker.read_bytes() != (project.digest + "\n").encode()):
                continue
            if kind == "web":
                output = item / "web"
                if output.is_symlink() or not (output / "app.wasm").is_file() or not (output / "index.html").is_file():
                    continue
            elif kind == "rfm1":
                output = next(item.glob("*.rfm1"), None)
                if not output or output.is_symlink() or not output.is_file():
                    continue
            else:
                output = item / "report.txt"
                if output.is_symlink() or not output.is_file():
                    continue
            results[kind] = output
            break
    return results


def build(project, kit, library, kind):
    root = build_root(project, library, kind)
    with tempfile.TemporaryDirectory(prefix="symbiosis-fm1-") as temp:
        tmp = Path(temp)
        app = tmp / "source"
        app.mkdir()
        project.copy_to(app)
        if kind == "web":
            web = compile_export(kit, app, tmp)
        else:
            cmd = [sys.executable, "-B", str(kit / "hardware/fm1/build.py"), kind,
                   "--app", str(app), "--base", str(kit / "Sources/fm1-base")]
            result = subprocess.run(cmd, cwd=tmp, stdout=subprocess.PIPE,
                                    stderr=subprocess.STDOUT, text=True)
            if result.returncode:
                raise ValueError(result.stdout[-1400:] or "Build failed")
        out = fresh(root)
        try:
            if kind == "web":
                shutil.copytree(web, out / "web")
            elif kind == "host":
                (out / "report.txt").write_text(result.stdout)
                for page in ("bank-a.png", "bank-b.png"):
                    shutil.copyfile(app / "build/host" / page, out / page)
            else:
                package, = (app / "build/rfm1").glob("*.rfm1")
                shutil.copyfile(package, out / package.name)
            (out / "complete.txt").write_text(project.digest + "\n")
        except Exception:
            shutil.rmtree(out)
            raise
    return out


def preview(project, kit, library):
    root = products(project, kit, library).get("web")
    if not root:
        root = build(project, kit, library, "web") / "web"
    # Only the static browser app can be requested. No local command API.
    suffix = ""
    if root.parent == kit.resolve() / "web":
        suffix = root.name + "/"
        root = root.parent
    server = ThreadingHTTPServer(("127.0.0.1", 0), partial(Assets, directory=str(root)))
    return server, f"http://127.0.0.1:{server.server_port}/{suffix}"


def summary(p, kit, library):
    ready = products(p, kit, library)
    print(f"{p.title}   /   {p.role}   /   {p.voices} voice(s)")
    print(f"{p.identifier}   {p.path}")
    for i, (label, value) in enumerate(zip(p.labels, p.values)):
        print(f"  {'AB'[i // 4]}{i % 4 + 1}   {label:16s}   {value:3d}")
    for kind in TARGETS:
        print(f"  {kind:6s}   {ready.get(kind, 'Not built')}")


def main():
    cmd = argparse.ArgumentParser(description=__doc__)
    cmd.add_argument("--library", type=Path, default=DEFAULT_LIBRARY, help="folder for versions and builds")
    actions = cmd.add_subparsers(dest="action")
    actions.add_parser("list", help="list included sounds and saved versions")
    for name in ("inspect", "snapshot", "preview", "build"):
        sub = actions.add_parser(name)
        if name == "build":
            sub.add_argument("target", choices=TARGETS)
        sub.add_argument("project", type=Path, help="trusted Symbiosis FM-1 source export")
        if name == "snapshot":
            sub.add_argument("--voices", type=int)
            sub.add_argument("--values", type=int, nargs=8)
        if name == "preview":
            sub.add_argument("--no-open", action="store_true")
    args = cmd.parse_args()
    library = args.library
    try:
        if args.action is None:
            from desktop import run
            run(KIT, library)
        elif args.action == "list":
            for origin, path in sources(KIT, library):
                try:
                    p = Project.read(path)
                    ready = " ".join(products(p, KIT, library)) or "unbuilt"
                    print(f"{origin:6}  {p.title:16}  {p.role:22}  {p.voices}v  {ready:12}  {path}")
                except (OSError, ValueError) as error:
                    print(f"{path}: {error}", file=sys.stderr)
        else:
            p = Project.read(args.project)
            if args.action == "inspect":
                summary(p, KIT, library)
            elif args.action == "snapshot":
                print(snapshot(p, library, args.values, args.voices).path)
            elif args.action == "build":
                print(build(p, KIT, library, args.target))
            elif args.action == "preview":
                server, url = preview(p, KIT, library)
                with server:
                    print(url, flush=True)
                    if not args.no_open:
                        webbrowser.open(url)
                    server.serve_forever()
    except ImportError as error:
        cmd.error(f"{error}. Install Python with Tk or use manager.py list for the terminal interface.")
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        cmd.error(str(error))
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
