# SPDX-License-Identifier: AGPL-3.0-or-later
"""Run with python3 -B -m unittest -v test_manager in the extracted kit."""
from http.client import HTTPConnection
import json
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
import threading
import unittest
from unittest.mock import patch

import manager


class SourceTests(unittest.TestCase):
    def setUp(self):
        tmp = TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.kit = Path(tmp.name)
        self.library = self.kit / "copies"
        self.source = self.kit / "Projects" / "Sound & keys $(false)"
        self.source.mkdir(parents=True)
        for filename in manager.REQUIRED:
            (self.source / filename).touch()
        (self.source / "fm1.toml").write_text('name = "test"\n')
        (self.source / "sym_fm1.h").write_text('#define SYM_FM1_NAME "Pulsar 8"\n')
        (self.source / "sym_patch.h").write_text(
            '#define SYM_FM1_PATCH {0,1,2,3,4,5,6,127}\n#define SYM_FM1_VOICES 1\n')
        self.knobs = '{"Cutoff","Res","Drive","D","E","F","G","H"}'
        (self.source / "sym_fm1.c").write_text('const char *sym_fm1_labels[8] = ' + self.knobs + ';')
        self.project = manager.Project.read(self.source)

    def test_versions_preserve_inspected_bytes(self):
        p = self.project
        self.assertEqual((p.role, p.labels[0]), ("Acid bass", "Cutoff"))
        (self.source / "app.c").write_text("later edit")
        clean = manager.snapshot(p, self.library)
        edited = manager.snapshot(p, self.library, [60] * 8, 8)
        self.assertEqual(clean.files, p.files)
        self.assertEqual(edited.values, [60] * 8)
        self.assertEqual(edited.voices, 8)
        self.assertNotEqual(edited.digest, p.digest)
        self.assertEqual((self.source / "app.c").read_text(), "later edit")
        self.assertEqual([v for v, _ in manager.sources(self.kit, self.library)], ["Kit", "v0002", "v0001"])

    def test_guest_license_and_labels(self):
        (self.source / "sym_fm1.h").write_text('#define SYM_FM1_NAME "Felucca Phase"\n')
        with (self.source / "sym_patch.h").open("a") as f:
            f.write("#define SYM_FM1_ENGINE 2\n#define SYM_FM1_LABELS " + self.knobs + "\n")
        with self.assertRaises(ValueError):
            manager.Project.read(self.source)
        (self.source / "FELUCCA-LICENSE.txt").write_text("test license")
        guest = manager.Project.read(self.source)
        self.assertEqual(guest.role, "Phase distortion")
        self.assertEqual(guest.labels, self.project.labels)
        self.assertIn("FELUCCA-LICENSE.txt", manager.snapshot(guest, self.library).files)

    def test_invalid_edits_leave_no_versions(self):
        for knobs, voices in [([0] * 9, 1), ([128] * 8, 2), ([-1] * 8, 1), (None, 0), (None, 9)]:
            with self.assertRaises(ValueError):
                manager.snapshot(self.project, self.library, knobs, voices)
        self.assertEqual(len(list(manager.sources(self.kit, self.library))), 1)

    def test_reject_redirects_and_custom_build_steps(self):
        manifest = self.source / "fm1.toml"
        for config in ('name = "../escape"', 'name="ok"\nhook="echo"', 'name="ok"\no2=["../escape.c"]'):
            manifest.write_text(config)
            with self.assertRaises(ValueError):
                manager.Project.read(self.source)
        manifest.write_text('name="test"')
        (self.source / "other.c").symlink_to(self.source / "app.c")
        with self.assertRaises(ValueError):
            manager.Project.read(self.source)
        self.library.mkdir()
        (self.library / "Versions").symlink_to(self.source)
        with self.assertRaises(ValueError):
            manager.snapshot(self.project, self.library)

    def test_host_tests_use_private_copy_and_fixed_arguments(self):
        def host(args, **opts):
            self.assertFalse(opts.get("shell"))
            self.assertEqual(args[3:5], ["host", "--app"])
            app = Path(args[5])
            self.assertEqual(app.parent, opts["cwd"])
            self.assertEqual(manager.Project.read(app).files, self.project.files)
            output = app / "build/host"
            output.mkdir(parents=True)
            for page in ("bank-a.png", "bank-b.png"):
                (output / page).touch()
            return subprocess.CompletedProcess(args, 0, stdout="pass")

        with patch.object(manager.subprocess, "run", side_effect=host) as run:
            with self.assertRaises(ValueError):
                manager.build(self.project, self.kit, self.library, "device")
            run.assert_not_called()
            first, second = [manager.build(self.project, self.kit, self.library, "host") for _ in range(2)]
        self.assertEqual((first / "report.txt").read_text(), "pass")
        self.assertEqual(manager.products(self.project, self.kit, self.library)["host"], second / "report.txt")
        (second / "complete.txt").write_text("out of date")
        self.assertEqual(manager.products(self.project, self.kit, self.library)["host"], first / "report.txt")
        self.assertFalse((self.source / "build").exists())

    def test_failed_build_has_no_output(self):
        with patch.object(manager.subprocess, "run", return_value=subprocess.CompletedProcess([], 1, stdout="error")):
            with self.assertRaisesRegex(ValueError, "error"):
                manager.build(self.project, self.kit, self.library, "rfm1")
        self.assertEqual(manager.products(self.project, self.kit, self.library), {})

    def test_preview_only_serves_local_assets_for_exact_source(self):
        web = self.kit / "web/pocket"
        web.mkdir(parents=True)
        (web / "app.wasm").write_bytes(b"wasm")
        (web / "index.html").write_text("hello")
        (web / "redirect.js").symlink_to(self.source / "app.c")
        (web / "private.txt").write_text("private")
        (self.kit / "Projects.json").write_text(json.dumps({self.project.digest: {"web":"pocket","rfm1":"test.rfm1"}}))
        edited = manager.snapshot(self.project, self.library, voices=4)
        self.assertEqual(manager.products(edited, self.kit, self.library), {})
        server, url = manager.preview(self.project, self.kit, self.library)
        with server, patch.object(manager.Assets, "log_message"):
            self.assertEqual(url, f"http://127.0.0.1:{server.server_port}/pocket/")
            thread = threading.Thread(target=server.serve_forever, args=(0.01,))
            thread.start()
            try:
                for asset, status in (("", 200), ("app.wasm", 200), ("redirect.js", 404), ("private.txt", 404)):
                    conn = HTTPConnection(*server.server_address, timeout=3)
                    conn.request("GET", "/pocket/" + asset)
                    self.assertEqual(conn.getresponse().status, status)
                    conn.close()
            finally:
                server.shutdown()
                thread.join()
