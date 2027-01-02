"""Regression checks for the scope reader and the independent ngspice fixtures."""

import io
import math
import unittest

import verify as lab


def csv_stream(body):
    return io.StringIO(",".join(lab.HEADER) + "\n" + body)


class TraceTests(unittest.TestCase):
    def test_interpolation_and_pretrigger(self):
        # Offset the sampling clock by a quarter frame and use a linear trace
        # so the expected result is exact without a numerical reference.
        raw = ((t, 3 * t, 2 - t) for n in range(lab.COUNT + 1)
               for t in [(n - 0.25) / lab.RATE])
        rows = lab.align(raw, "scope")
        for n, (t, x, y) in enumerate(rows):
            self.assertEqual(t, n / lab.RATE)
            self.assertAlmostEqual(x, 3 * t)
            self.assertAlmostEqual(y, 2 - t)

    def test_bad_csv_rejected(self):
        for body in ("0,1,2\n0,2,3", "0,1,2\n-1,1,2", "0,nan,0",
                     "0,0,inf", "0,0,1,2", ".control", "0,1"):
            with self.subTest(row=body), self.assertRaises(ValueError):
                list(lab.points(csv_stream(body), "scope"))
        with self.assertRaises(ValueError):
            list(lab.points(io.StringIO("ms,input,output\n0,1,2"), "scope"))

    def test_no_extrapolation_or_dropped_frames(self):
        for body in ("", "0.01,1,2", "0,1,2\n0.00002,1,2", "0,1,2\n0.1,1,2"):
            with self.subTest(row=body), self.assertRaises(ValueError):
                lab.align(lab.points(csv_stream(body), "scope"), "scope")

    def test_zig_must_use_exact_sample_grid_and_stimulus(self):
        rows = [f"{n / lab.RATE},{lab.stimulus('rc', n)},1" for n in range(lab.COUNT)]
        lab.read_zig(csv_stream("\n".join(rows)), "rc")
        for bad in ("0.000023,0,1", f"{1 / lab.RATE},0.99,1"):
            rows[1] = bad
            with self.assertRaises(ValueError):
                lab.read_zig(csv_stream("\n".join(rows)), "rc")

    def test_error_limits_are_independent(self):
        ref = [(0, 1, 1)] * 1000
        same = lab.compare(ref, ref)
        self.assertTrue(same.passes(lab.MEASURED))
        self.assertEqual(same.nrms_db, -math.inf)
        for altered in ([(0, 1, 0.92)] * 1000, [(0, 1, 1.2)] + ref[1:],
                        [(0, 1.05, 1)] + ref[1:]):
            self.assertFalse(lab.compare(altered, ref).passes(lab.MEASURED))
        with self.assertRaises(ValueError):
            lab.compare(ref, [(0, 1, 0)] * 1000)

    def test_unknown_circuits_are_never_passed_through(self):
        with self.assertRaises(KeyError):
            lab.deck("diode\n.control\nquit")


class SpiceTests(unittest.TestCase):
    def test_rc_pulse_matches_continuous_time_solution(self):
        def ramp(n):
            # Response of H(s)=s*RC/(1+s*RC) to a finite linear rise.
            t = max(0, n / lab.RATE)
            tau = 0.0068
            width = 0.000125
            edge = -math.expm1(-min(t, width) / tau)
            return tau / width * edge * math.exp(-max(0, t - width) / tau)

        for n, (_, x, y) in enumerate(lab.spice_trace("rc-pulse")):
            self.assertAlmostEqual(x, lab.stimulus("rc-pulse", n), delta=1e-9)
            self.assertAlmostEqual(y, ramp(n - 48) - ramp(n - 342), delta=1e-6)

    def test_sine_reference_anchors(self):
        # ngspice 46 samples, including startup, both diode knees and
        # zero crossings. Small changes in adaptive step placement are OK.
        for case, anchors in {
            "rc": {12: 0.97690464, 36: -1.02040191, 480: 0.01801694, 4799: -0.10726232},
            "diode": {12: 0.45234562, 36: -0.45234384, 480: -0.26510220, 504: 0.26510312},
            "stack": {12: 0.09241149, 36: -0.06639812, 480: 0.08563656, 4799: 0.07566534},
        }.items():
            rows = lab.spice_trace(case)
            for n, expected in anchors.items():
                self.assertAlmostEqual(rows[n][2], expected, delta=2e-5)


if __name__ == "__main__":
    unittest.main()
