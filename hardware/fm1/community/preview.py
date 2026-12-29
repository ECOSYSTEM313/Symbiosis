#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-or-later
"""Serve just the static FM-1 previews on an ephemeral loopback port."""
import argparse
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import webbrowser


class Assets(SimpleHTTPRequestHandler):
    extensions_map = {**SimpleHTTPRequestHandler.extensions_map,
                      ".wasm": "application/wasm", ".js": "text/javascript"}

    def list_directory(self, path):
        self.send_error(404)

    def log_message(self, format, *args):
        if args and len(args) > 1 and str(args[1]).startswith(("4", "5")):
            super().log_message(format, *args)


def main():
    args = argparse.ArgumentParser(description=__doc__)
    args.add_argument("--no-open", action="store_true", help="print the URL only")
    opts = args.parse_args()
    root = Path(__file__).resolve().with_name("web")
    if not (root / "index.html").is_file():
        args.error("Extract the complete Community archive before starting the preview.")
    with ThreadingHTTPServer(("127.0.0.1", 0), partial(Assets, directory=str(root))) as server:
        url = "http://127.0.0.1:%d/" % server.server_port
        print(url, flush=True)
        print("Leave this window open while playing. Press Control-C to stop.", flush=True)
        if not opts.no_open:
            webbrowser.open(url)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass


if __name__ == "__main__":
    main()
