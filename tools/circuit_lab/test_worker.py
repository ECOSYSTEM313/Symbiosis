"""Exercise the installed worker without opening the audio device."""

import json
import math
import os
from pathlib import Path
import subprocess
import unittest

import netlist

HERE = Path(__file__).resolve().parent
APP = os.environ.get("SYMBIOSIS_APP")


@unittest.skipUnless(APP, "set SYMBIOSIS_APP to a local Symbiosis executable")
class WorkerTests(unittest.TestCase):
    def run_job(self, job, reject=False):
        path = Path(APP).resolve(strict=True)
        result = subprocess.run([str(path), "circuit-lab", "measure", json.dumps(job)],
                                capture_output=True, timeout=10)
        if reject:
            self.assertNotEqual(result.returncode, 0)
            self.assertFalse(result.stdout)
            return
        self.assertEqual(result.returncode, 0, result.stderr[:250])
        self.assertLess(len(result.stdout), 16384)
        report = json.loads(result.stdout)
        self.assertEqual(len(report["trace"]), 192)
        self.assertTrue(all(math.isfinite(x) for x in report["trace"]))
        return report

    def test_coupling_from_nominal_stock(self):
        with (HERE / "Parts.example.json").open() as stream:
            library = json.load(stream)
        by_ref = {part["ref"]: part for part in library}
        self.assertEqual(len(library), len(by_ref))
        self.assertEqual({"nominal", "simulated"}, {part["origin"] for part in library})
        cap, load = by_ref["C100"], by_ref["Rload"]
        job = {"parts": [
            {"kind": cap["kind"], "a": 1, "b": 2, "value": cap["amount"] * 1e-9},
            {"kind": load["kind"], "a": 2, "b": 0, "value": load["amount"]},
        ]}
        report = self.run_job(job)
        self.assertLess(report["wdf_error_v"], 2e-12)
        self.assertGreater(report["gain_db"], -0.01)
        self.assertLess(report["gain_db"], 0)

    def test_imported_classic_matches_native_stack(self):
        drawing = netlist.parse((HERE / "classic.cir").read_text())
        parts = []
        for item in drawing["items"][:drawing["count"]]:
            kind = item["own"]["kind"]
            parts.append({"a": item["a"], "b": item["b"], "kind": kind,
                          "value": item["amount"] * (1e-9 if kind == "capacitor" else 1)})
        imported = self.run_job({"parts": parts})
        built_in = self.run_job({"fixture": "stack"})
        self.assertAlmostEqual(imported["gain_db"], built_in["gain_db"], places=8)
        self.assertLess(max(abs(x - y) for x, y in zip(imported["trace"], built_in["trace"])), 1e-6)

    def test_oversampling_and_invalid_jobs(self):
        for factor in (1, 2, 4):
            report = self.run_job({"fixture": "diodes", "factor": factor})
            self.assertTrue(0 < report["max_iterations"] <= 32)
            self.assertLess(report["residual_a"], 1e-10)
            self.assertGreater(report["residual_pct"], 5)
        for bad in ({"fixture": "other"}, {"fixture": "diodes", "factor": 3}, {"parts": []}):
            self.run_job(bad, reject=True)


if __name__ == "__main__":
    unittest.main()
