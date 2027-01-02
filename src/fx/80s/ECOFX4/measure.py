"""Offline impulse measurements from the source-built renderer, standard library only."""
import json
import math
from pathlib import Path
import struct
import tempfile
import wave

from verify import HERE, OUT, check, render

FS = 48000
KINDS = ("room", "large_room", "hall", "plate", "large_plate", "expert", "ambience")


def decay(db, first, top, bottom):
    """Extrapolate a 60 dB decay from the specified portion of the energy curve."""
    if db[-1] > bottom:
        return "NA"
    points = [(i / FS, db[i]) for i in range(first, len(db)) if bottom <= db[i] <= top]
    if len(points) < 2:
        return "NA"
    tx = sum(t for t, _ in points) / len(points)
    ty = sum(y for _, y in points) / len(points)
    slope = sum((t - tx) * (y - ty) for t, y in points) / sum((t - tx) ** 2 for t, _ in points)
    return f"{-60 / slope:.3f}" if slope < 0 else "NA"


def measure(dest):
    with wave.open(str(dest)) as w:
        check(w.getparams()[:4] == (2, 3, FS, 1024 + FS * 5), f"Bad format: {dest}")
        raw = w.readframes(w.getnframes())
    x = [int.from_bytes(raw[i:i + 3], "little", signed=True) for i in range(0, len(raw), 3)]
    energy = [l * l + r * r for l, r in zip(x[::2], x[1::2])]
    total = sum(energy)
    check(total > 0, f"Silent output: {dest}")
    right = sum(z * z for z in x[1::2]) / total
    first = next(i for i, v in enumerate(energy) if v)
    cumulative = 0
    db = []
    for v in reversed(energy):
        cumulative += v
        if cumulative:
            db.append(10 * math.log10(cumulative / total))
    db.reverse()
    estimates = [decay(db, first, high, low) for high, low in ((0, -10), (-5, -25), (-5, -35))]
    print(dest.stem, f"{1000 * first / FS:.3f}", *estimates, f"{100 * right:.2f}", sep=",")


def run(work):
    source = work / "impulse.wav"
    with wave.open(str(source), "wb") as w:
        w.setparams((2, 2, FS, 0, "NONE", ""))
        w.writeframes(struct.pack("<hh", 8192, 0) + bytes(4092))
    preset = json.loads((HERE / "presets/13_Bench_Hall.json").read_text())
    config = work / "config.json"
    print("algorithm,first_ms,edt_s,t20_s,t30_s,right_energy_pct")
    for kind in KINDS:
        preset["patches"][0]["kind"] = kind
        config.write_text(json.dumps(preset))
        dest = work / f"{kind}.wav"
        render(config, source, dest, "5")
        measure(dest)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(dir=OUT) as work:
        run(Path(work))
