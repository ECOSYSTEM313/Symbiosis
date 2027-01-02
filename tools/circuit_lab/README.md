# Circuit Lab verification

Start with the [Studio test guide](../../Docs/CircuitBench.md#offline-tests), [compare a Studio report to a capture](CHECK_REPORT.md) or [import an RC drawing](NETLIST.md). The tools run locally without starting the DAW.

## Starter parts

[Parts.example.json](Parts.example.json) contains 14 entries for **Studio → Lab → Circuit Bench → My Parts**. Copy the entries you need into `~/Music/Symbiosis/Proteins/Parts.json`. Leave existing custom rows intact. Switch back to Factory Parts, then My Parts to reload. See [the schema and measurement workflow](../../Docs/CircuitBench.md#nets-values-and-references).

Five rows identify physical catalog parts. The model uses each nominal value and tolerance. It omits parasitics, voltage dependence, aging and thermal drift. Follow each part number for the manufacturer's specification.

| Ref | Manufacturer part | Nominal | Tolerance |
| --- | --- | ---: | ---: |
| Rin | [Panasonic ERJ3EKF1002V](https://industrial.panasonic.com/ww/products/pt/general-purpose-chip-resistors/models/ERJ3EKF1002V) | 10 kΩ | 1% |
| Rload | [Panasonic ERJ3EKF6802V](https://industrial.panasonic.com/ww/products/pt/general-purpose-chip-resistors/models/ERJ3EKF6802V) | 68 kΩ | 1% |
| C1 | [TDK C1608C0G1H102J080AA](https://product.tdk.com/en/search/capacitor/ceramic/mlcc/info?part_no=C1608C0G1H102J080AA) | 1 nF | 5% |
| C10 | [TDK C1608C0G1H103J080AA](https://product.tdk.com/en/search/capacitor/ceramic/mlcc/info?part_no=C1608C0G1H103J080AA) | 10 nF | 5% |
| C100 | [TDK C1608X7R1H104K080AA](https://product.tdk.com/en/search/capacitor/ceramic/mlcc/info?part_no=C1608X7R1H104K080AA) | 100 nF | 10% |

The other nine rows are simulated values for clipper and tone-stack experiments. Keep a separate measured row for each real part you test. Record the part number, board identifier, instrument and test conditions in the source field. The software never marks the example rows as measurements.

The [passive importer](NETLIST.md) can load [classic.cir](classic.cir) as an editable copy of the centered Classic tone stack. The following writes a new file in the current directory. To load it in Studio, choose a free slot and move the resulting file into your Proteins folder.

```sh
python3 -B tools/circuit_lab/netlist.py tools/circuit_lab/classic.cir --slot 3
```

## Reuse the native components

- [parts.zig](../../src/analog/parts.zig) and [board.zig](../../src/analog/board.zig) hold nominal, simulated and measured data. A board translates Ω and nF to Ω and F for the solver.
- [network.zig](../../src/analog/network.zig) solves loaded linear RC networks at a frequency or compiles them into fixed-size transient state. [transfer.zig](../../src/analog/transfer.zig) exports the linear response as one Protein at a specified sample rate.
- [wdf.zig](../../src/analog/wdf.zig) provides resistors, capacitors, inductors, resistive voltage sources and series/parallel adaptors. The application detects a simple high-pass drawing for an independent check. More complicated trees are assembled in Zig.
- [diode_bench.zig](../../src/analog/diode_bench.zig) supplies the opposed pair termination and a standalone clipper with 1×, 2× and 4× operation. The interpolator and decimator use separate polyphase all-pass states. The temperature parameter changes thermal voltage with saturation current specified at the test temperature.

For example, this high-pass model takes volts at the input and returns volts across the load. Call `init` once per channel outside the processing loop.

```zig
const analog = @import("analog");
var coupling = try analog.wdf.HighPass.init(68e3, 100e-9, 48_000);
for (input, output) |vin, *vout| vout.* = coupling.tick(vin);
```

## Verification from the repository


Run from the Symbiosis root with Python 3.9+, ngspice and the project's Zig toolchain. No Python packages, DAW session, network or audio hardware are needed.

```sh
CL1/Tools/zig build test-spice
python3 -B tools/circuit_lab/verify.py --case rc-pulse --save /tmp/circuit-run-01
python3 -B -m unittest discover -s tools/circuit_lab -v
```

To also exercise the installed macOS worker, use the following after building Symbiosis. This checks library values through the RC solver, compares the imported bridge sample by sample with the native model, exercises all oversampling factors and rejects invalid jobs.

```sh
SYMBIOSIS_APP="$PWD/zig-out/Symbiosis.app/Contents/MacOS/Symbiosis" python3 -B tools/circuit_lab/test_worker.py -v
```

The verifier runs [the Zig circuit simulator](../../src/analog/lab.zig) and a separate ngspice batch process for every selected fixture. For a built executable, pass `--simulator /path/to/trusted/binary`. It must accept the same arguments as this example.

```sh
CL1/Tools/zig run src/analog/lab.zig -- trace diode 48000 4800 1000 1
```

The simulator writes CSV to stdout with one row per sample. The verifier checks the prescribed times and source voltage before comparing the output. It uses ngspice at `/opt/homebrew/bin/ngspice` or on PATH. Only hardcoded fixtures from [verify.py](verify.py) enter a temporary deck. No schematic, part metadata, external netlist or measured CSV is interpreted as SPICE. Batch mode uses `-n` to skip user startup files. Runs are local. The optional `--save` directory must be new and receives aligned CSV files for inspection.

## Reference fixtures

All cases start at rest. The grid is 4,800 samples from index 0 at 48 kHz. The sine source is 1 V peak, 1 kHz, rising from 0 V. The pulse rises linearly from 0 to 1 V over 1.000–1.125 ms, holds through 7.125 ms, then falls linearly to 0 V at 7.250 ms.

| Case | Source and circuit | Maximum normalized error | Maximum absolute error |
| --- | --- | ---: | ---: |
| `rc` | Sine into 100 nF in series, 68 kΩ from output to ground | −75 dB | 200 µV |
| `rc-pulse` | Pulse into the same high pass, including both edges and their tails | −90 dB | 10 µV |
| `diode` | Sine through 10 kΩ with 10 nF and two opposite diodes from output to ground | −40 dB | 10 mV |
| `stack` | Sine into the passive three-band tone stack with all controls centered | −55 dB | 500 µV |

The clipper uses a 1× trapezoidal solve. Both simulators use the same ideal diode model at 27 °C with 2.52 nA saturation current and ideality 1.752. Series resistance, junction capacitance and transit time are zero. For the tone stack the source and slope resistances are 38 kΩ and 100 kΩ. The capacitors are 250 pF, 100 nF and 47 nF. The two treble sections are 125 kΩ each, bass is 62.5 kΩ, mid is 5 kΩ, and load is 1 MΩ.

ngspice takes adaptive steps with a 1 µs maximum. The verifier linearly interpolates input and output to the exact Zig grid. It includes startup and requires peak input disagreement ≤10 µV. It applies no time shift, scaling, offset removal or frequency correction. For Zig output `y` and reference `r`, normalized error is `10 log10(sum((y-r)²) / sum(r²))`. A perfect match is −∞ dB. Each comparison must also pass its peak voltage limit. The separate tests check sample anchors from ngspice 46 and the analytical RC pulse response over the full trace.

### Reference run

The 48 kHz run against ngspice 46 gave the following results. These are simulation differences from the full 4,800-sample comparison, including startup.

| Fixture | Normalized error | Peak absolute error |
| --- | ---: | ---: |
| RC sine | −89.19 dB | 64.73 µV |
| RC pulse | −123.02 dB | 0.766 µV |
| Opposed diodes | −54.69 dB | 2.507 mV |
| Tone bridge | −56.71 dB | 0.430 mV |

A separate Studio check used simulated input and output devices with the release worker. It saved the default RC drawing at 1 kHz and 1 V peak. Extending the same ngspice sine run to 300 ms gave a maximum difference of 33.61 µV across the saved 192 output samples. Gain differed by 0.000035 dB and phase by 0.00191° over the full 100 ms measurement window.

## Check a physical capture

Connect both channels to the fixture's common reference and capture input and output together. Reproduce the selected waveform and initial conditions, including the quiet interval before the first edge. For the sine test, start at a rising zero crossing from rest. A steady sine already running at trigger time has different capacitor voltages. Record loading, component values, probe ratios and temperature with the experiment.

Export a UTF-8 CSV with this exact header and three numeric columns. Times are seconds relative to source start, both voltages are in volts, and rows must be finite and strictly increasing in time. Include t = 0 or a pretrigger sample, and cover through at least 4799/48000 seconds. Use at least 48 kSa/s per channel, preferably 192 kSa/s or faster. Gaps above 1.1 sample intervals of the 48 kHz grid are rejected. The verifier never fills in missing endpoints.

```csv
time_s,input_v,output_v
```

```sh
python3 -B tools/circuit_lab/verify.py --case diode --measured /path/to/capture.csv
```

This runs the ordinary ngspice comparison and a separate Zig vs capture comparison. The initial scope acceptance limits are −24 dB normalized error, 100 mV peak output error and 30 mV peak input error. These are screening thresholds. Real device tolerances, source impedance and probe loading can account for disagreement. The reference fixtures are simulated and do not establish a match to physical hardware.

| Exit code | Meaning |
| --- | --- |
| 0 | Every requested comparison passed. |
| 1 | A valid trace exceeded at least one limit. The report includes the worst output sample index. |
| 2 | A command, CSV, source grid or reference failed validation. |
