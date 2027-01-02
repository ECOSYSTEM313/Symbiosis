"""Exercise only the freshly built CLI under zig-out/ecofx4."""
import json
import math
from pathlib import Path
import struct
import subprocess
import tempfile
import wave

HERE = Path(__file__).resolve().parent
OUT = HERE.parents[3] / "zig-out" / "ecofx4"
EXE = OUT / "ecofx"


def check(condition, description):
    if not condition:
        raise RuntimeError(description)


def render(config, source, dest, *options, reject=None):
    check(EXE.is_file() and not EXE.is_symlink(), "Run sh build.sh build first")
    cmd = [EXE, config, source, dest, *options]
    proc = subprocess.run(cmd, stderr=subprocess.PIPE, text=True, timeout=60)
    if reject:
        check(proc.returncode > 0 and reject in proc.stderr,
              f"Expected {reject} for {source.name}, got {proc.returncode} {proc.stderr}")
    else:
        check(proc.returncode == 0, f"{config.name}: {proc.stderr}")


def bank(root):
    paths = sorted((HERE / "presets").glob("*.json"))
    check(len(paths) == 14, "Expected fourteen programs")
    for path in paths:
        config = json.loads(path.read_text())
        channels = 4 if config.get("sources", 1) in (2, 3, 4) else 2
        source = root / "in.wav"
        with wave.open(str(source), "wb") as w:
            w.setparams((channels, 2, 48000, 0, "NONE", ""))
            samples = (int(6000 * math.sin(2 * math.pi * (i + 1) * 300 * j / 48000))
                       for j in range(720) for i in range(channels))
            w.writeframes(b"".join(struct.pack("<h", v) for v in samples) + bytes(1680 * channels * 2))
        dest = root / path.with_suffix(".wav").name
        render(path, source, dest, "0.8")
        with wave.open(str(dest)) as w:
            check(w.getparams()[:4] == (channels, 3, 48000, 40800), f"{path}: wrong WAV format")
            data = w.readframes(40800)
            for c in range(channels):
                check(any(data[i:i + 3] != bytes(3) for i in range(3 * c, len(data), channels * 3)),
                      f"{path}: silent channel {c}")
        print(f"{path.stem} passed")


def mono(fmt, bits, data, fs=44100):
    step = bits // 8
    # Exercise an unknown, odd-sized chunk and its pad byte.
    chunks = (b"WAVEJUNK" + struct.pack("<I", 1) + b"!\x00fmt " +
              struct.pack("<IHHIIHH", 16, fmt, 1, fs, fs * step, step, bits) +
              b"data" + struct.pack("<I", len(data)) + data + bytes(len(data) % 2))
    return b"RIFF" + struct.pack("<I", len(chunks)) + chunks


def formats(root):
    config = root / "identity.json"
    config.write_text('{"colour":0}')
    source = root / "mono.wav"
    expected = (1 << 21).to_bytes(3, "little") * 2 + (-(1 << 21)).to_bytes(3, "little", signed=True) * 2
    for fmt, bits, rate in [(1, 16, 8000), (1, 24, 44100), (1, 32, 384000), (3, 32, 96000)]:
        if fmt == 1:
            data = b"".join((sign << (bits - 3)).to_bytes(bits // 8, "little", signed=True)
                            for sign in (1, -1))
        else:
            data = struct.pack("<ff", 0.25, -0.25)
        source.write_bytes(mono(fmt, bits, data, rate))
        dest = root / f"{fmt}-{bits}.wav"
        render(config, source, dest, "0", "-1", "1")
        with wave.open(str(dest)) as w:
            check(w.getparams()[:4] == (2, 3, rate, 2) and w.readframes(2) == expected,
                  f"{fmt}/{bits}: mono conversion mismatch")

    dest = root / "reject.wav"
    good = mono(1, 16, bytes(64))
    source.write_bytes(good)
    render(config, source, source, "0", reject="PathAlreadyExists")
    check(source.read_bytes() == good, "Input file changed")
    render(config, source, dest, "nan", reject="BadTail")
    render(config, source, dest, "0", "1.1", reject="BadModulation")
    render(HERE / "presets/05_Sixteen_Bands.json", source, dest, reject="ExpectedModulatorAndCarrier")
    render(HERE / "presets/06_Quad_Desk.json", source, dest, reject="ExpectedFourChannels")
    for raw, error in [
        (good[:-1], "InvalidRiffSize"),
        (good[:16] + bytes([255]) * 4 + good[20:], "TruncatedChunk"),
        (mono(1, 8, bytes(32)), "UseMonoStereoOrQuadPCM"),
        (mono(1, 16, bytes(64), 7999), "BadSampleRate"),
        (mono(1, 16, bytes(1)), "InvalidFrames"),
        (mono(3, 32, struct.pack("<f", math.nan)), "NonFiniteInput"),
    ]:
        source.write_bytes(raw)
        render(config, source, dest, "0", reject=error)
        check(not dest.exists(), f"Partial render left after {error}")
    print("PCM, float, rate bounds, mono duplication and rejection checks passed")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(dir=OUT) as work:
        bank(Path(work))
        formats(Path(work))
