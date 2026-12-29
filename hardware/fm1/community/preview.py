#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-or-later
"""Serve just the static FM-1 previews on an ephemeral loopback port."""
import argparse
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory
import webbrowser


class Assets(SimpleHTTPRequestHandler):
    extensions_map = {**SimpleHTTPRequestHandler.extensions_map,
                      ".wasm": "application/wasm", ".js": "text/javascript"}

    def send_head(self):
        # The server has no management routes. Restrict preview data even
        # if a local build folder is later edited or contains a symlink.
        path = Path(self.translate_path(self.path))
        if path.is_dir():
            path = path / "index.html"
        allowed = {".js", ".json", ".html", ".css", ".png", ".woff2", ".wasm"}
        if path.suffix not in allowed or Path(self.directory).resolve() not in path.resolve().parents:
            self.send_error(404)
            return None
        return super().send_head()

    def list_directory(self, path):
        self.send_error(404)

    def log_message(self, format, *args):
        if args and len(args) > 1 and str(args[1]).startswith(("4", "5")):
            super().log_message(format, *args)


def offline_panel(page):
    # Use the system reader without making requests for the optional speech engine.
    page = page.replace('<label><input type="radio" name="speak" value="voice"> Built-in voice</label>', '')
    page = page.replace('["sr", "voice", "off"]', '["sr", "off"]')
    page = page.replace('import("./reader/words.js").then((m) => { spoken = m.spoken; return m; }).catch(() => null)',
                        'Promise.resolve(null)')
    return page


def compile_export(kit, source, scratch):
    """Compile a copy of a trusted Symbiosis export. Only serve its web assets."""
    code = scratch / "instrument"
    code.mkdir()
    for item in source.iterdir():
        if item.suffix in (".c", ".h", ".toml", ".tsv") or item.name in ("LICENSE", "FELUCCA-LICENSE.txt"):
            if not item.is_file() or item.is_symlink():
                raise ValueError(f"Expected a regular file at {item}")
            shutil.copyfile(item, code / item.name)
    subprocess.run([sys.executable, str(kit / "hardware/fm1/build.py"), "web",
                    "--app", str(code), "--base", str(kit / "Sources/fm1-base")],
                   check=True, stdout=sys.stderr)
    root = scratch / "web"
    for src in (code / "build/emu").rglob("*"):
        if src.suffix in (".js", ".wasm", ".html") and src.is_file() and not src.is_symlink():
            dst = root / src.relative_to(code / "build/emu")
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(src, dst)
    page = root / "index.html"
    html = offline_panel(page.read_text())
    page.write_text(html.replace("</head>", '<link rel="icon" href="data:,"></head>'))
    shutil.copytree(kit / "web/fonts", root / "fonts")
    shutil.copytree(code / "web/words", root / "words")
    return root


def main():
    args = argparse.ArgumentParser(description=__doc__)
    args.add_argument("--no-open", action="store_true", help="print the URL only")
    args.add_argument("--app", type=Path, help="compile and play a trusted Symbiosis FM-1 source folder")
    opts = args.parse_args()
    root = Path(__file__).resolve().with_name("web")
    if not (root / "index.html").is_file():
        args.error("Extract the complete Community archive before starting the preview.")
    if opts.app:
        try:
            with TemporaryDirectory(prefix="symbiosis-fm1-") as temp:
                serve(compile_export(root.parent, opts.app, Path(temp)), opts.no_open)
        except (OSError, ValueError, subprocess.CalledProcessError) as exc:
            args.error(str(exc))
    else:
        serve(root, opts.no_open)


def serve(root, no_open):
    with ThreadingHTTPServer(("127.0.0.1", 0), partial(Assets, directory=str(root))) as server:
        url = "http://127.0.0.1:%d/" % server.server_port
        print(url, flush=True)
        print("Leave this window open while playing. Press Control-C to stop.", flush=True)
        if not no_open:
            webbrowser.open(url)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass


if __name__ == "__main__":
    main()
