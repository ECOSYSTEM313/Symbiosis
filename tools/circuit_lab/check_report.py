#!/usr/bin/env python3
"""Check a saved Studio Circuit Bench test against a timestamped scope CSV."""

import argparse
import csv
import json
import math
from pathlib import Path
import sys

if __package__:
    from .netlist import check_network
    from .verify import COUNT, RATE, points
else:
    from netlist import check_network
    from verify import COUNT, RATE, points

# lab.zig takes 100 ms after 200 ms of settling, storing only the first 4 ms.
START = 2 * COUNT
TRACE = 192
MAX_JSON = 65536
METRICS = {
    "peak_v": (0.050, "V"),
    "rms_v": (0.020, "V"),
    "dc_v": (0.010, "V"),
    "gain_db": (0.5, "dB"),
    "phase_deg": (3.0, "deg"),
    "residual_pct": (2.0, "percentage points"),
}
LIMITS = {
    "source_pct": (3.0, "% of input peak"),
    "trace_v": (0.100, "V"),
    "trace_pct": (6.0, "% of saved trace RMS"),
    **METRICS,
}


def unique(pairs):
    obj = {}
    for key, val in pairs:
        if key in obj:
            raise ValueError(f"duplicate JSON field {key!r}")
        obj[key] = val
    return obj


def fields(value, name, keys):
    if not isinstance(value, dict) or set(value) != set(keys.split()):
        raise ValueError(f"{name} requires exactly these fields: {keys}")


def number(value, name, low=-math.inf, high=math.inf, integer=False):
    if (type(value) not in (int, float) or (integer and type(value) is not int)
            or not math.isfinite(value) or not low <= value <= high):
        raise ValueError(f"invalid {name}")
    return value


def validate_job(job):
    fields(job, "job", "fixture parts clipper bridge factor hz peak")
    if job["fixture"] not in ("drawing", "diodes", "stack"):
        raise ValueError("unknown fixture")
    if number(job["hz"], "hz", 20, 12000, integer=True) % 10:
        raise ValueError("hz must be a multiple of 10")
    if number(job["peak"], "peak", 0, 24) == 0:
        raise ValueError("source peak must be positive")
    factor = number(job["factor"], "factor", integer=True)
    if factor not in (1, 2, 4) or (factor != 1 and job["fixture"] != "diodes"):
        raise ValueError("invalid oversampling factor for fixture")
    parts = job["parts"]
    if not isinstance(parts, list) or len(parts) > 16 or (parts and job["fixture"] != "drawing"):
        raise ValueError("unexpected parts for fixture")
    for part in parts:
        fields(part, "part", "kind a b value")
        if part["kind"] not in ("resistor", "capacitor") or number(part["value"], "part value") <= 0:
            raise ValueError("expected a positive resistor or capacitor")
        for pin in ("a", "b"):
            number(part[pin], "node", 0, 9, integer=True)
        if part["a"] == part["b"]:
            raise ValueError("shorted component")
    if job["fixture"] == "drawing":
        check_network(parts)
    clip = job["clipper"]
    fields(clip, "clipper", "resistance capacitance saturation ideality temperature_c")
    for name in ("resistance", "capacitance", "saturation"):
        number(clip[name], name, 0)
    if number(clip["ideality"], "ideality") <= 0 or number(clip["temperature_c"], "temperature_c") <= -273.15:
        raise ValueError("invalid diode operating point")
    bridge = job["bridge"]
    fields(bridge, "bridge", "profile bass mid treble")
    if bridge["profile"] not in ("classic", "british", "bright"):
        raise ValueError("unknown tone stack profile")
    for name in ("bass", "mid", "treble"):
        number(bridge[name], name, 0, 1)


def load_report(path):
    with path.open("rb") as source:
        raw = source.read(MAX_JSON + 1)
    if len(raw) > MAX_JSON:
        raise ValueError("report exceeds 65536 bytes")
    record = json.loads(raw.decode("utf-8"), object_pairs_hook=unique)
    fields(record, "Studio report", "version rate_hz job report")
    number(record["version"], "report version (need 1)", 1, 1, integer=True)
    number(record["rate_hz"], "rate_hz (need 48000)", RATE, RATE, integer=True)
    job, report = record["job"], record["report"]
    validate_job(job)
    fields(report, "report", " ".join(METRICS) + " trace max_iterations residual_a wdf_error_v")
    peak = number(report["peak_v"], "peak_v", 0, 1e6)
    rms = number(report["rms_v"], "rms_v", 0, peak * (1 + 1e-10))
    number(report["dc_v"], "dc_v", -rms * (1 + 1e-10), rms * (1 + 1e-10))
    number(report["gain_db"], "gain_db", -240)
    number(report["phase_deg"], "phase_deg", -180, 180)
    number(report["residual_pct"], "residual_pct", 0, 100)
    number(report["max_iterations"], "max_iterations", 0, 32, integer=True)
    number(report["residual_a"], "residual_a", 0)
    if report["wdf_error_v"] is not None:
        number(report["wdf_error_v"], "wdf_error_v", 0)
    trace = report["trace"]
    if not isinstance(trace, list) or len(trace) != TRACE:
        raise ValueError("report requires exactly 192 trace samples")
    # Stored trace is f32, whereas peak_v is measured before rounding.
    bound = peak * (1 + 1e-6) + 1e-45
    for v in trace:
        number(v, "trace voltage", -bound, bound)
    if not any(trace):
        raise ValueError("silent saved trace has no normalized reference")
    return job, report


def sample_window(stream, count):
    """Stream the entire file, interpolating only inside the comparison window."""
    result = []
    previous = None
    for row in points(stream, "scope"):
        t, x, y = row
        if max(abs(x), abs(y)) > 1e6:
            raise ValueError("scope voltage out of range")
        if previous is None:
            if t > START / RATE:
                raise ValueError("capture starts after 0.200 s")
        elif len(result) < count and t >= START / RATE:
            t0, x0, y0 = previous
            if t - t0 > 1.1 / RATE and t > START / RATE:
                raise ValueError(f"excessive scope gap after {t0:.12g} s")
            while len(result) < count:
                target = (START + len(result)) / RATE
                if target > t:
                    break
                f = (target - t0) / (t - t0)
                result.append((x0 + f * (x - x0), y0 + f * (y - y0)))
        previous = row
    if len(result) != count:
        raise ValueError(f"capture covers {len(result)}/{count} samples from 0.200 s")
    return result


def measure(output, phases, peak):
    """Mirror Lab.measure, including the nominal source and residual definition."""
    n = len(output)
    dc = math.fsum(output) / n
    energy = math.fsum(y * y for y in output)
    sine = 2 * math.fsum(y * math.sin(p) for y, p in zip(output, phases)) / n
    cosine = 2 * math.fsum(y * math.cos(p) for y, p in zip(output, phases)) / n
    fundamental = sine * sine + cosine * cosine
    residual = max(0, energy / n - dc * dc - 0.5 * fundamental)
    return {
        "peak_v": max(map(abs, output)),
        "rms_v": math.sqrt(energy / n),
        "dc_v": dc,
        "gain_db": 20 * math.log10(max(1e-12, math.sqrt(fundamental) / peak)),
        "phase_deg": math.degrees(math.atan2(cosine, sine)),
        "residual_pct": 100 * math.sqrt(residual * n / energy) if energy > 1e-18 else 0,
    }


def compare(job, report, rows):
    """Yield metric, absolute error and supporting details in saved-report units."""
    step = math.tau * job["hz"] / RATE
    phases = [step * (START + i) for i in range(len(rows))]
    peak = job["peak"]
    source = max(abs(x - peak * math.sin(p)) for (x, _), p in zip(rows, phases))
    yield "source_pct", 100 * source / peak, f"max input error {source:.6g} V"
    output = [y for _, y in rows]
    trace = report["trace"]
    delta = [abs(y - ref) for y, ref in zip(output, trace)]
    worst = max(range(TRACE), key=delta.__getitem__)
    yield "trace_v", delta[worst], f"trace[{worst}] at {(START + worst) / RATE:.12g} s"
    norm = math.sqrt(math.fsum(y * y for y in trace))
    yield "trace_pct", 100 * math.sqrt(math.fsum(d * d for d in delta)) / norm, "192 samples"
    if len(rows) == COUNT:
        for name, value in measure(output, phases, peak).items():
            diff = value - report[name]
            if name == "phase_deg":
                diff = math.remainder(diff, 360)
            yield name, abs(diff), f"saved {report[name]:.8g}, measured {value:.8g}"


def tolerance(value):
    number_value = float(value)
    if not math.isfinite(number_value) or number_value < 0:
        raise argparse.ArgumentTypeError("expected a finite nonnegative limit")
    return number_value


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, allow_abbrev=False)
    parser.add_argument("report", type=Path, help="Bench-N.test.json saved by Studio")
    parser.add_argument("capture", type=Path, help="time_s,input_v,output_v CSV")
    parser.add_argument("--trace-only", action="store_true", help="check 192 points only, skip 100 ms metrics")
    for name, (default, unit) in LIMITS.items():
        parser.add_argument("--max-" + name.replace("_", "-"), type=tolerance,
                            help=f"maximum error in {unit} (default {default:g})")
    args = parser.parse_args(argv)
    if args.trace_only and any(getattr(args, "max_" + k) is not None for k in METRICS):
        parser.error("100 ms limits cannot be used with --trace-only")
    try:
        job, report = load_report(args.report)
        with args.capture.open(encoding="utf-8", newline="") as stream:
            rows = sample_window(stream, TRACE if args.trace_only else COUNT)
        checks = list(compare(job, report, rows))
    except (OSError, ValueError, csv.Error, ArithmeticError, RecursionError) as exc:
        print(f"INVALID: {exc}", file=sys.stderr)
        return 2
    mode = "TRACE ONLY (100 ms metrics skipped)" if args.trace_only else "FULL"
    print(f"{mode}  {job['fixture']}  {job['hz']} Hz  {job['peak']:g} V peak  "
          f"{job['factor']}x  {len(rows)} samples from 0.200 s at {RATE} Hz")
    passed = True
    for name, diff, details in checks:
        default, unit = LIMITS[name]
        limit = getattr(args, "max_" + name)
        if limit is None:
            limit = default
        # A 0.55 V reading minus 0.50 V should meet a 0.05 V limit.
        ok = diff <= limit or math.isclose(diff, limit, rel_tol=1e-12)
        passed &= ok
        print(f"{'PASS' if ok else 'FAIL'} {name}  {diff:.6g} {'<=' if ok else '>'} "
              f"{limit:g} {unit}  ({details})")
    return 0 if passed else 1


if __name__ == "__main__":
    sys.exit(main())
