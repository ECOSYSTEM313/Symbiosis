"""Read a Symbiosis meter report and ask an optional local GGUF for listening ideas."""

import argparse
import json
import math
from pathlib import Path


LIMIT = 131072
MASTER = {
    "integrated_lufs", "short_lufs", "momentary_lufs", "true_peak_dbtp",
    "range_lu", "recent_correlation", "recent_crest_db", "bands_dbfs",
}
CONTROLS = {
    "fader_pct": (0, 125), "pan_pct": (-100, 100), "width_pct": (0, 200),
    "trim_db": (-36, 24), "offset_db": (-60, 12),
}


def require(condition, message="Expected a Symbiosis mix report, version 1."):
    if not condition:
        raise ValueError(message)


def unique(pairs):
    result = dict(pairs)
    require(len(result) == len(pairs))
    return result


def number(x, low=-200, high=200):
    require(type(x) in (int, float) and low <= x <= high and math.isfinite(x),
            "Invalid or out-of-range measurement or control.")


def read_report(path):
    """Only allow the recorder's numeric fields. Never put arbitrary JSON into a prompt."""
    require(path.is_file(), "Choose a local JSON report file.")
    with path.open("rb") as f:
        data = f.read(LIMIT + 1)
    require(len(data) <= LIMIT, "Report is too large.")
    report = json.loads(data, object_pairs_hook=unique)
    require(type(report) is dict and report.keys() == {"symbiosis_mix", "master", "channels"})
    require(type(report["symbiosis_mix"]) is int and report["symbiosis_mix"] == 1)
    master = report["master"]
    require(type(master) is dict and master.keys() == MASTER)
    for key in MASTER - {"bands_dbfs"}:
        number(master[key])
    require(master["integrated_lufs"] > -70, "Measure an audible section first.")
    number(master["recent_correlation"], -1.00001, 1.00001)
    number(master["range_lu"], 0)
    bands = master["bands_dbfs"]
    require(type(bands) is list and len(bands) == 3)
    for level in bands:
        number(level)
    channels = report["channels"]
    require(type(channels) is list and 1 <= len(channels) <= 256)
    for index, row in enumerate(channels, 1):
        require(type(row) is dict and row.keys() == CONTROLS.keys() | {"index", "mute", "solo"})
        require(type(row["index"]) is int and row["index"] == index)
        require(type(row["mute"]) is bool and type(row["solo"]) is bool)
        for key, bounds in CONTROLS.items():
            number(row[key], *bounds)
    return master, channels


def evidence(master, channels, target, ceiling):
    """Calculate gain headroom here so the model need not do arithmetic."""
    number(ceiling, -60, 0)
    peak = master["true_peak_dbtp"]
    loudness = master["integrated_lufs"]
    room = ceiling - peak
    facts = [
        f"Master before output ceiling, {loudness:.2f} LUFS integrated, {peak:.2f} dBTP peak.",
        f"Headroom to the comparison ceiling of {ceiling:.2f} dBTP is {room:+.2f} dB.",
        f"Measured loudness range {master['range_lu']:.2f} LU.",
    ]
    if target is not None:
        number(target, -70, 0)
        change = target - loudness
        facts.append(f"Gain to reach {target:.2f} LUFS would be {change:+.2f} dB. "
                     f"Estimated peak after that gain is {peak + change:.2f} dBTP.")
        if change > room:
            facts.append("A gain change alone would exceed the comparison ceiling.")
    for key, period in (("short_lufs", "3 s"), ("momentary_lufs", "400 ms")):
        if master[key] > -100:
            facts.append(f"Last {period} measured {master[key]:.2f} LUFS.")
    if master["momentary_lufs"] > -70:
        facts.append(f"Last 100 ms only, stereo correlation {master['recent_correlation']:.2f}, "
                     f"crest {master['recent_crest_db']:.2f} dB.")
    bands = ", ".join(f"{level:.1f}" for level in master["bands_dbfs"])
    facts.append(f"Approximate low, mid, high RMS in dBFS over active passages — {bands}.")
    facts.append(f"{len(channels)} mixer strips, {sum(c['mute'] for c in channels)} muted, "
                 f"{sum(c['solo'] for c in channels)} soloed at capture.")
    return "\n".join(facts)


def review(model, facts, channels):
    require(model.suffix.lower() == ".gguf" and model.is_file(), "Choose an existing local .gguf file.")
    with model.open("rb") as f:
        require(f.read(4) == b"GGUF", "The model lacks a GGUF header.")
    try:
        from llama_cpp import Llama
    except ImportError as exc:
        raise ValueError("Install llama-cpp-python locally or use --measurements-only.") from exc
    # No model registry, server, tools or project access. Only numeric fields
    # from the validated allowlist are included in this compact table.
    table = ["index fader% pan% width% trim_dB offset_dB mute solo"]
    # Keep the prompt inside a small model's context even on a full desk.
    if len(channels) > 48:
        table = ["Control ranges across all strips, minimum to maximum"]
        for key in CONTROLS:
            values = [row[key] for row in channels]
            table.append(f"{key} {min(values):.1f} to {max(values):.1f}")
    for row in channels if len(channels) <= 48 else ():
        values = [row["index"], *(row[k] for k in CONTROLS), int(row["mute"]), int(row["solo"])]
        table.append(" ".join(f"{n:.1f}" if type(n) is float else str(n) for n in values))
    prompt = (
        "Offer one mix listening test and one mastering comparison as questions. "
        "Cite a measured value for each. Distinguish observations from hypotheses. "
        "You have no audio or isolated track levels. The anonymous table shows control "
        "positions at one instant, including groups and returns. Do not infer instruments, "
        "clipping, masking, or phase faults from them. A short window does not describe "
        "the whole song. Avoid commands, preset recipes or claims of changing settings. "
        "Use fewer than 130 words.\n\n" + facts + "\n\n" + "\n".join(table)
    )
    try:
        llm = Llama(model_path=str(model.resolve()), n_ctx=4096, verbose=False)
        result = llm.create_chat_completion(messages=[{"role": "user", "content": prompt}],
                                            temperature=0.2, max_tokens=300)
        answer = result["choices"][0]["message"]["content"]
    except Exception as exc:
        raise ValueError("Local inference failed. Check the GGUF chat template and available memory.") from exc
    require(isinstance(answer, str) and answer.strip(), "The local model returned no advice.")
    return "".join(c for c in answer if c.isprintable() or c == "\n").strip()


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("report", type=Path)
    parser.add_argument("model", type=Path, nargs="?", help="Existing local GGUF chat model")
    parser.add_argument("--target-lufs", type=float, help="Optional integrated loudness comparison")
    parser.add_argument("--ceiling-dbtp", type=float, default=-1, help="Comparison ceiling, default -1")
    parser.add_argument("--measurements-only", action="store_true", help="Print facts without loading a model")
    args = parser.parse_args(argv)
    if args.measurements_only == (args.model is not None):
        parser.error("Supply a local GGUF path or use --measurements-only.")
    try:
        master, channels = read_report(args.report)
        facts = evidence(master, channels, args.target_lufs, args.ceiling_dbtp)
        print(facts)
        if args.model is not None:
            answer = review(args.model, facts, channels)
            print("\nLocal model suggestions to check by ear\n" + answer)
    except (OSError, ValueError, RecursionError) as exc:
        parser.error(str(exc))


if __name__ == "__main__":
    main()
