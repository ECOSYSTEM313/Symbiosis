# Compare a Studio bench test with a scope capture

[check_report.py](check_report.py) compares one saved [Circuit Bench](../../Docs/CircuitBench.md) test with a two-channel CSV. It handles custom passive R/C drawings, the diode pair and the tone stack. It reads local files only. It uses Python 3.9+ and the neighboring Python modules, with no packages, hardware access, Zig build or SPICE process.

## Run a comparison

1. In Studio’s Circuit Bench, open the test page. Choose **Drawing**, **Diode Pair** or **Tone Stack**, set the frequency and peak voltage, then select **Stop + Test**.
2. Select **Save** twice to write `Bench-N.test.json` to the local Proteins folder. The second click replaces any earlier test report for that slot. A `.circuit.json` file contains a drawing only.
3. Use a capture of the corresponding circuit at the same settings. The report’s `job.hz` and `job.peak` describe a sine starting at a rising zero crossing from rest. The CSV clock must use that onset as time zero, even if the file only contains the later samples.
4. Run from the Symbiosis repository root.

```sh
python3 -B tools/circuit_lab/check_report.py /path/to/Bench-1.test.json /path/to/scope.csv
```

The UTF-8 CSV must have this exact header. Each following row contains three finite numbers in seconds and volts, with strictly increasing timestamps. Voltages above one million volts in magnitude are rejected as out of range. The two voltage channels share each timestamp.

```csv
time_s,input_v,output_v
```

**Full comparison** requires coverage from 0.200000 s through sample 14399 at 14399/48000 s. Export through 0.300 s or later to avoid rounding the last timestamp short. Earlier rows, including negative pretrigger times, are fine. Use at least 48 kSa/s per channel. A faster export, such as 192 kSa/s, reduces interpolation error at high frequencies.

**Short captures** require an explicit option. The last required trace point is 9791/48000 s, just before 0.204 s.

```sh
python3 -B tools/circuit_lab/check_report.py Bench-1.test.json short.csv --trace-only
```

The checker linearly interpolates both channels at Studio’s fixed 48 kHz times. It rejects gaps above 1.1 sample intervals in the comparison window and never extrapolates. It checks the CSV structure through the final row. It does not search for a better time offset, scale either signal, remove DC or correct clock drift. A periodic signal cannot establish its absolute start time by itself. Check the trigger reference separately.

## What the numbers mean

[Studio](../../src/app/ui/circuit_meter.zig) saves a version-1 report with the electrical job and the results of [Lab.measure](../../src/analog/lab.zig). The solver settles for 200 ms. It saves the first **192 output samples** of the measurement window as a 4 ms waveform and summarizes **4,800 samples** over 100 ms. The checker cannot compare individual samples beyond that first 4 ms. A full check can still catch a later change in level, phase or distortion.

| Limit option | Default | Maximum permitted error |
| --- | ---: | --- |
| `--max-source-pct` | 3 | Largest input difference from the prescribed sine, as a percentage of its peak |
| `--max-trace-v` | 0.100 | Largest absolute output difference in the saved trace, in volts |
| `--max-trace-pct` | 6 | RMS of the trace difference divided by RMS of the saved trace, in percent |
| `--max-peak-v` | 0.050 | Difference between maximum absolute output voltages |
| `--max-rms-v` | 0.020 | Difference in output RMS, including DC, in volts |
| `--max-dc-v` | 0.010 | Difference in mean output voltage |
| `--max-gain-db` | 0.5 | Difference in fundamental gain, in dB |
| `--max-phase-deg` | 3 | Shortest angular difference in degrees |
| `--max-residual-pct` | 2 | Difference in residual energy expressed as RMS percentages, in percentage points |

The first three checks run in both modes. Input error uses the entire requested window. The last six checks use the full 100 ms and their options are invalid with `--trace-only`. All limits are inclusive, finite and nonnegative. Values within a relative 1e−12 of a nonzero limit compare equal to absorb floating-point roundoff. Defaults are screening choices. Select limits for your signal level, instrument uncertainty and component tolerances before evaluating a result.

```sh
python3 -B tools/circuit_lab/check_report.py Bench-1.test.json scope.csv \
    --max-source-pct 1 --max-trace-v 0.005 --max-phase-deg 1
```

For the 100 ms checks, let `p = 2π × job.hz × sample_index / 48000` and let `y` be the interpolated output voltage. The checker uses the same reference as Studio.

- `I = 2 mean(y sin(p))`, `Q = 2 mean(y cos(p))`, `A = sqrt(I² + Q²)`.
- Gain is `20 log10(max(1e-12, A / job.peak))`. Phase is `atan2(Q, I)` in degrees. Both refer to the nominal sine. The input channel independently tests how closely that sine was reproduced.
- Residual is `100 sqrt(max(0, RMS² − DC² − A² / 2)) / RMS` with Studio’s silence guard. It includes noise, harmonics and settling. Phase is unreliable at very low fundamental levels.

The saved trace uses single-precision samples. The 100 ms statistics use double precision. A silent saved trace has no normalized reference and is rejected. Solver iteration counts, electrical residuals and the optional wave-digital cross-check are simulation diagnostics. A voltage CSV cannot verify them.

| Exit code | Meaning |
| ---: | --- |
| 0 | Every requested check passed. A trace-only result is labeled separately. |
| 1 | At least one limit failed, including possible disagreement with the prescribed input. Inspect that first. |
| 2 | Invalid arguments, report, CSV or time coverage. |

## Reproducible synthetic example

From the repository root, use a new output directory. This helper writes an analytic 1 kHz, 1 V peak test for two equal resistors, plus two synthetic captures. It does not need a saved project.

```sh
python3 -B -c 'from tools.circuit_lab.test_check_report import example; example("divider-demo")'
python3 -B tools/circuit_lab/check_report.py divider-demo/divider.test.json divider-demo/matched.csv
python3 -B tools/circuit_lab/check_report.py divider-demo/divider.test.json divider-demo/late-offset.csv
```

The first comparison passes with 0.5 V peak, about 0.353553 V RMS and −6.0206 dB gain. The second intentionally exits 1. It adds 50 mV after the first 10 ms of the measurement, so the 192 samples still match but the measured DC changes by 45 mV.

Run the [unit tests](test_check_report.py) with `python3 -B -m unittest discover -s tools/circuit_lab -p test_check_report.py -v`. For startup traces and separate ngspice comparisons of fixed circuits, see [Circuit Lab verification](README.md).
