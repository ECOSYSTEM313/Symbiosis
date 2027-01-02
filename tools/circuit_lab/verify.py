#!/usr/bin/env python3
"""Compare Circuit Lab's actual Zig transient output against ngspice or a scope."""

import argparse
import csv
from dataclasses import dataclass
import math
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]
RATE = 48000
COUNT = 4800
HEADER = ("time_s", "input_v", "output_v")
RC = """C1 in out 100n
R1 out 0 68k"""
DIODE = """R1 in out 10k
C1 out 0 10n
D1 out 0 clip
D2 0 out clip
.model clip D(IS=2.52e-9 N=1.752 RS=0 CJO=0 TT=0)"""
STACK = """Rsource in 3 38k
Rslope 3 6 100k
Ctreble 3 4 250p
Cbass 6 5 100n
Cmid 6 7 47n
RtrebleTop 4 out 125k
RtrebleBottom out 5 125k
Rbass 5 7 62.5k
Rmid 7 0 5k
Rload out 0 1Meg"""
SINE = "SIN(0 1 1000)"
PULSE = "PWL(0 0 1m 0 1.125m 1 7.125m 1 7.25m 0 100m 0)"


@dataclass(frozen=True)
class Limits:
    nrms_db: float
    peak_v: float
    source_v: float


@dataclass(frozen=True)
class Fixture:
    circuit: str
    stimulus: str
    limits: Limits


FIXTURES = {
    "rc": Fixture(RC, SINE, Limits(-75, 0.0002, 1e-5)),
    "rc-pulse": Fixture(RC, PULSE, Limits(-90, 0.00001, 1e-5)),
    "diode": Fixture(DIODE, SINE, Limits(-40, 0.010, 1e-5)),
    "stack": Fixture(STACK, SINE, Limits(-55, 0.0005, 1e-5)),
}
MEASURED = Limits(-24, 0.100, 0.030)


def stimulus(case, index):
    if case == "rc-pulse":
        # Each ramp lasts exactly six sample intervals.
        return max(0, min(1, (index - 48) / 6, (348 - index) / 6))
    return math.sin(math.tau * 1000 * index / RATE)


def deck(case):
    # Only the immutable fixtures above reach ngspice. Never interpolate a
    # board, library entry, filename, CSV field or user-provided deck here.
    fixture = FIXTURES[case]
    return f"""Symbiosis Circuit Lab transient
Vin in 0 DC 0 {fixture.stimulus}
{fixture.circuit}
.temp 27
.options tnom=27 method=trap reltol=1e-7 abstol=1e-13 vntol=1e-9
.control
set wr_singlescale
set numdgt=17
tran 1u 100m 0 1u
wrdata trace.dat v(in) v(out)
quit
.endc
.end
"""


def points(stream, label, spice=False):
    if spice:
        rows = (line.split() for line in stream)
    else:
        rows = csv.reader(stream, strict=True)
        if tuple(next(rows, ())) != HEADER:
            raise ValueError(f"{label}: expected header {','.join(HEADER)}")
    last = -math.inf
    for line, row in enumerate(rows, 1 if spice else 2):
        try:
            t, x, y = map(float, row)
        except ValueError as exc:
            raise ValueError(f"{label}:{line}: expected three numbers") from exc
        if not all(map(math.isfinite, (t, x, y))) or t <= last:
            raise ValueError(f"{label}:{line}: need finite values and increasing time")
        last = t
        yield t, x, y


def align(rows, label):
    """Interpolate an adaptive or independently clocked trace without extrapolation."""
    result = []
    prev = None
    for t, x, y in rows:
        if prev is None:
            if t > 0:
                raise ValueError(f"{label}: missing the start at t=0")
        else:
            t0, x0, y0 = prev
            dt = t - t0
            if t > 0 and len(result) < COUNT and dt > 1.1 / RATE:
                raise ValueError(f"{label}: excessive gap at {t0:.9g} s")
            while len(result) < COUNT:
                target = len(result) / RATE
                if target > t:
                    break
                f = (target - t0) / dt
                aligned = (target, x0 + f * (x - x0), y0 + f * (y - y0))
                if not all(map(math.isfinite, aligned)):
                    raise ValueError(f"{label}: invalid interpolated voltage")
                result.append(aligned)
        prev = t, x, y
    if len(result) != COUNT:
        raise ValueError(f"{label}: trace covers {len(result)}/{COUNT} samples")
    return result


def run(command, cwd, output):
    completed = subprocess.run(
        command, cwd=cwd, stdin=subprocess.DEVNULL, stdout=output,
        stderr=subprocess.PIPE, timeout=120, env={**os.environ, "LC_ALL": "C"},
    )
    if completed.returncode:
        error = completed.stderr.decode("utf-8", errors="replace")
        raise RuntimeError(f"{command[0]} exited {completed.returncode}: {error[-1000:]}")


def spice_trace(case):
    spice = Path("/opt/homebrew/bin/ngspice")
    if not spice.is_file():
        spice = Path(shutil.which("ngspice") or "")
        if not spice.is_file():
            raise RuntimeError("ngspice not found in /opt/homebrew/bin or PATH")
    with tempfile.TemporaryDirectory(prefix="circuit-lab-") as tmp:
        directory = Path(tmp)
        (directory / "bench.cir").write_text(deck(case), encoding="ascii")
        with (directory / "spice.log").open("wb") as log:
            run([str(spice.resolve()), "-n", "-b", "bench.cir"], directory, log)
        path = directory / "trace.dat"
        if not path.is_file():
            raise RuntimeError("ngspice did not write its transient trace")
        with path.open(encoding="ascii") as data:
            return align(points(data, "ngspice", spice=True), "ngspice")


def read_zig(stream, case):
    data = list(points(stream, "Zig"))
    if len(data) != COUNT:
        raise ValueError(f"Zig: expected {COUNT} samples, got {len(data)}")
    for n, (t, x, _) in enumerate(data):
        if abs(t - n / RATE) > 1e-9 or abs(x - stimulus(case, n)) > 1e-7:
            raise ValueError(f"Zig: wrong sample grid or stimulus at sample {n}")
    return data


def zig_trace(case, simulator):
    command = ([str(simulator.resolve())] if simulator else
               ["CL1/Tools/zig", "run", "src/analog/lab.zig", "--"])
    with tempfile.TemporaryFile(mode="w+", encoding="ascii") as data:
        run(command + ["trace", case, str(RATE), str(COUNT), "1000", "1"], ROOT, data)
        data.seek(0)
        return read_zig(data, case)


@dataclass(frozen=True)
class Error:
    nrms_db: float
    peak_v: float
    source_v: float
    worst: int

    def passes(self, limits):
        return (self.nrms_db <= limits.nrms_db and self.peak_v <= limits.peak_v
                and self.source_v <= limits.source_v)


def compare(zig, reference):
    if len(zig) != len(reference) or not reference:
        raise ValueError("missing samples in comparison")
    diff = [a[2] - b[2] for a, b in zip(zig, reference)]
    source = max(abs(a[1] - b[1]) for a, b in zip(zig, reference))
    power = math.fsum(y * y for _, _, y in reference)
    residual = math.fsum(d * d for d in diff)
    if not all(map(math.isfinite, (power, residual, source))) or power <= 1e-20:
        raise ValueError("invalid or silent reference")
    worst = max(range(len(diff)), key=lambda n: abs(diff[n]))
    db = 10 * (math.log10(residual) - math.log10(power)) if residual else -math.inf
    return Error(db, abs(diff[worst]), source, worst)


def report(case, label, zig, reference, limits):
    error = compare(zig, reference)
    ok = error.passes(limits)
    print(f"{'PASS' if ok else 'FAIL'} {case} vs {label} ({COUNT} samples, {RATE} Hz)  "
          f"NRMS {error.nrms_db:.2f} dB (max {limits.nrms_db})  "
          f"peak {error.peak_v:.6g} V at #{error.worst} (max {limits.peak_v:g})  "
          f"input Δ {error.source_v:.4g} V (max {limits.source_v:g})")
    return ok


def save(folder, name, data):
    if folder:
        with (folder / name).open("x", encoding="ascii", newline="") as dest:
            writer = csv.writer(dest)
            writer.writerow(HEADER)
            writer.writerows(data)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--case", choices=FIXTURES, help="run just this fixture")
    parser.add_argument("--simulator", type=Path, help="trusted built Circuit Lab executable")
    parser.add_argument("--measured", type=Path, help="also compare with a scope CSV")
    parser.add_argument("--save", type=Path, help="new directory for aligned traces")
    args = parser.parse_args()
    if args.measured and not args.case:
        parser.error("--measured requires --case")
    try:
        if args.save:
            args.save.mkdir()
        ok = True
        for case in ([args.case] if args.case else FIXTURES):
            zig = zig_trace(case, args.simulator)
            reference = spice_trace(case)
            save(args.save, f"{case}.zig.csv", zig)
            save(args.save, f"{case}.spice.csv", reference)
            ok &= report(case, "ngspice", zig, reference, FIXTURES[case].limits)
            if args.measured:
                with args.measured.open(encoding="utf-8-sig", newline="") as stream:
                    measured = align(points(stream, "scope"), "scope")
                save(args.save, f"{case}.scope.csv", measured)
                ok &= report(case, "scope", zig, measured, MEASURED)
        return 0 if ok else 1
    except (OSError, RuntimeError, ValueError, csv.Error, subprocess.TimeoutExpired) as exc:
        print(f"ERROR {exc}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
