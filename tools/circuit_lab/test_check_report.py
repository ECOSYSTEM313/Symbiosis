"""Analytic signals for saved Circuit Bench comparisons, without a simulator."""

from contextlib import redirect_stdout, redirect_stderr
import io
import json
import math
from pathlib import Path
import tempfile
import unittest

if __package__:
    from . import check_report as check
else:
    import check_report as check


def signal(index):
    return math.sin(math.tau * 1000 * index / 48000)


def divider():
    """Two equal resistors, one volt peak. All expected metrics are analytic."""
    return {
        "version": 1, "rate_hz": 48000,
        "job": {
            "fixture": "drawing", "hz": 1000, "peak": 1, "factor": 1,
            "parts": [{"kind": "resistor", "a": a, "b": b, "value": 10000}
                      for a, b in [(1, 2), (2, 0)]],
            "clipper": {"resistance": 10000, "capacitance": 1e-8, "saturation": 2.52e-9,
                        "ideality": 1.752, "temperature_c": 27},
            "bridge": {"profile": "classic", "bass": 0.5, "mid": 0.5, "treble": 0.5},
        },
        "report": {
            "peak_v": 0.5, "rms_v": math.sqrt(0.125), "dc_v": 0,
            "gain_db": 20 * math.log10(0.5), "phase_deg": 0, "residual_pct": 0,
            "max_iterations": 0, "residual_a": 0, "wdf_error_v": None,
            "trace": [signal(i) / 2 for i in range(9600, 9792)],
        },
    }


def capture(indices=range(9600, 14400), source=signal, output=lambda i: signal(i) / 2):
    return "time_s,input_v,output_v\n" + "".join(
        f"{i / 48000},{source(i)},{output(i)}\n" for i in indices)


def example(directory):
    """Write a passing pair and a late fault in a new directory."""
    root = Path(directory)
    root.mkdir()
    (root / "divider.test.json").write_text(json.dumps(divider()), encoding="utf-8")
    (root / "matched.csv").write_text(capture(), encoding="utf-8")
    bad = capture(output=lambda i: signal(i) / 2 + (0.05 if i >= 10080 else 0))
    (root / "late-offset.csv").write_text(bad, encoding="utf-8")


class CheckReportTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name) / "demo"
        example(self.root)
        self.report = self.root / "divider.test.json"
        self.scope = self.root / "matched.csv"

    def run_cli(self, *args):
        out = io.StringIO()
        with redirect_stdout(out), redirect_stderr(out):
            try:
                status = check.main([str(self.report), str(self.scope), *args])
            except SystemExit as error:
                status = error.code
        return status, out.getvalue()

    def test_divider_and_late_fault(self):
        code, text = self.run_cli()
        self.assertEqual(code, 0, text)
        self.assertIn("4800 samples", text)
        self.assertEqual(text.count("PASS "), 9)
        self.scope = self.root / "late-offset.csv"
        code, text = self.run_cli()
        self.assertEqual(code, 1)
        self.assertIn("PASS trace_v", text)
        self.assertIn("PASS peak_v", text)  # Inclusive 0.05 V boundary.
        self.assertIn("FAIL dc_v", text)
        self.assertIn("FAIL residual_pct", text)

    def test_trace_only_requires_explicit_opt_in(self):
        self.scope.write_text(capture(range(9600, 9792)))
        self.assertEqual(self.run_cli()[0], 2)
        code, text = self.run_cli("--trace-only")
        self.assertEqual(code, 0, text)
        self.assertIn("100 ms metrics skipped", text)
        self.assertNotIn("gain_db", text)
        self.assertEqual(self.run_cli("--trace-only", "--max-gain-db", "1")[0], 2)

    def test_neither_signal_can_be_shifted_or_scaled(self):
        self.scope.write_text(capture(source=lambda i: signal(i - 1)))
        code, text = self.run_cli()
        self.assertEqual(code, 1)
        self.assertIn("FAIL source_pct", text)
        self.scope.write_text(capture(output=lambda i: signal(i - 1) / 2))
        code, text = self.run_cli()
        self.assertEqual(code, 1)
        self.assertIn("FAIL phase_deg", text)
        self.assertIn("FAIL trace_pct", text)
        self.scope.write_text(capture(output=lambda i: signal(i) * 0.46))
        self.assertIn("FAIL gain_db", self.run_cli()[1])

    def test_single_spike_and_custom_limit(self):
        self.scope.write_text(capture(output=lambda i: signal(i) / 2 + (0.04 if i == 9682 else 0)))
        code, text = self.run_cli("--max-trace-v", "0.03")
        self.assertEqual(code, 1)
        self.assertIn("FAIL trace_v", text)
        self.assertIn("trace[82]", text)
        self.assertIn("PASS trace_pct", text)
        self.assertEqual(self.run_cli("--max-trace-v", "0.04")[0], 0)

    def test_phase_wrap_and_nonfundamental_energy(self):
        phases = [math.tau * 1000 * i / 48000 for i in range(9600, 14400)]
        # A shifted half-volt fundamental, plus 0.1 V DC and a second harmonic.
        phase = math.radians(-179.5)
        y = [0.1 + 0.5 * math.sin(p + phase) + 0.2 * math.sin(2 * p) for p in phases]
        result = check.measure(y, phases, 1)
        self.assertAlmostEqual(result["phase_deg"], -179.5)
        self.assertAlmostEqual(result["gain_db"], 20 * math.log10(0.5))
        self.assertAlmostEqual(result["dc_v"], 0.1)
        self.assertAlmostEqual(result["rms_v"], math.sqrt(0.155))
        self.assertAlmostEqual(result["residual_pct"], 100 * math.sqrt(0.02 / 0.155))
        job = divider()["job"]
        ref = dict(result, trace=y[:192], phase_deg=179.5)
        errors = {k: e for k, e, _ in check.compare(job, ref, list(zip(map(math.sin, phases), y)))}
        self.assertAlmostEqual(errors["phase_deg"], 1)

    def test_variable_sample_grid_and_pretrigger(self):
        raw = capture((i / 2 - 0.25 for i in range(-5, 28801)),
                      source=lambda i: 2 * i, output=lambda i: -i)
        rows = check.sample_window(io.StringIO(raw), 4800)
        for j in (0, 191, 4799):
            self.assertAlmostEqual(rows[j][0], 2 * (9600 + j))
            self.assertAlmostEqual(rows[j][1], -(9600 + j))

    def test_invalid_time_axis_and_trailing_rows(self):
        good = capture()
        for bad in (capture(range(9601, 14400)), capture(range(9600, 14399)),
                    capture(i for i in range(9600, 14400) if i != 9810),
                    good.replace("input_v", "V"), good + "0.4,nan,0\n",
                    good + "0.4,1,2,3\n", good + "0.1,0,0\n", good + "0.4,1,inf\n"):
            self.scope.write_text(bad)
            self.assertEqual(self.run_cli()[0], 2)

    def test_fixture_metadata_and_factor(self):
        for fixture, factor in (("diodes", 1), ("diodes", 4), ("stack", 1)):
            ref = divider()
            ref["job"].update(fixture=fixture, factor=factor, parts=[])
            self.report.write_text(json.dumps(ref))
            job, _ = check.load_report(self.report)
            self.assertEqual(job["factor"], factor)

    def test_malformed_report_is_an_error_not_a_failed_measurement(self):
        for section, key, value in (
            (None, "version", True), (None, "rate_hz", 44100),
            ("job", "hz", 997), ("job", "peak", 0), ("job", "parts", []),
            ("job", "factor", 4), ("job", "fixture", "other"), ("job", "extra", 3),
            ("report", "phase_deg", 360), ("report", "rms_v", math.inf),
            ("report", "dc_v", "0"), ("report", "trace", [1] * 191),
            ("report", "trace", [False] * 192), ("report", "trace", [math.nan] * 192),
            ("report", "trace", [1] * 192), ("report", "trace", [0] * 192),
        ):
            data = divider()
            (data[section] if section else data)[key] = value
            self.report.write_text(json.dumps(data))
            with self.subTest(key=key, value=value):
                self.assertEqual(self.run_cli()[0], 2)
        for raw in (b'{"version":1,"version":1}', b" " * 65537, b"\xff"):
            self.report.write_bytes(raw)
            self.assertEqual(self.run_cli()[0], 2)

    def test_bad_limits(self):
        for value in ("-1", "nan", "inf", "nonsense"):
            self.assertEqual(self.run_cli("--max-trace-pct", value)[0], 2)


if __name__ == "__main__":
    unittest.main()
