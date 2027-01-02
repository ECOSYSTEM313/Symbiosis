# Circuit Bench in Studio

Choose **Studio → Lab → Circuit Bench**. In a Protein editor choose **Bench**. From Pure Data, return to the Lab start page with **New**. **Back** returns to the previous Lab view. The circuit drawing is a separate local workspace. Save the drawing before closing Symbiosis.

[![Circuit Bench](../Rack/Witch%20King/Preview/Bench.png)](../Rack/Witch%20King/Preview/Bench.png)

## Try the pulse coupling circuit

The starting circuit uses the same nominal 100 nF capacitor and 68 kΩ resistor as [Witch King](../Rack/Witch%20King/README.md). The capacitor goes from **IN** to **OUT** and the resistor from **OUT** to **GND**. Its analog high-pass corner is about 23.4 Hz.

1. Select the capacitor. Change its value with **/10**, **−1**, **+1** or **×10**. **Reset** restores the catalog value. R means ohms and nF means nanofarads.
2. Drag a resistor from the left into empty space. Click its left pin, then **OUT** below the drawing. Choose **GND** for the right pin. With a 10 kΩ load the corner rises to about 183 Hz because both resistors draw current.
3. Click the trace for gain and phase. The tolerance readings at the left show the effect of substituting the selected part at its low and high limits, with all other parts fixed. They are two evaluations at the cursor frequency. The nominal plot covers 20 Hz to 20 kHz and 0 to −64 dB.
4. Click **Slot** to choose one of eight local drawings, then **Save**. A second press confirms replacement. **Load**, **Clear** and **Pulse RC** also ask again before replacing the drawing.
5. Choose **Make Protein** to build a stereo effect on the current track. Use the usual Lab tools to inspect its code, test it, save a Protein and give it a panel. The generated coefficients are fixed at the session sample rate. **Rebuild from the drawing when the sample rate changes.**

## Nets, values and references

Every pin has a label. Matching labels are electrically connected. A crossing has no meaning by itself. Drag the middle of a symbol to move it. **Del** removes the selected component. While the bench has focus, Delete, Undo and Redo edit the drawing. It has its own twelve-step history. Use nodes **N3–N9** for junctions. The source is an ideal voltage at node 1 and the output is a high-impedance probe at node 2. GND is node 0. The limit is 16 two-terminal parts. Invalid pin assignments, disconnected output and floating islands produce a diagnostic.

Click **My Parts** to create or read `~/Music/Symbiosis/Proteins/Parts.json`. Studio creates a local starter file with seven factory entries if the file is missing. Add your own rows or copy entries from the [14-part example library](../tools/circuit_lab/Parts.example.json). Toggle **Factory Parts** and **My Parts** to reload. The numbered arrow pages through seven parts at a time. A dropped part carries its original entry into the saved drawing, so later library changes leave past experiments reproducible.

A library holds 1–112 parts in up to 64 KiB. Use a printable ASCII reference up to ten characters and a source up to 128 bytes. The editor never follows a URL. Values are in **ohms or nF**, from 0.001 through 10,000,000. Tolerance is an integer percentage from 0 to 99.

| Origin | Value used at reset | What to record |
| --- | --- | --- |
| `nominal` (default) | `amount` | Schematic revision or manufacturer part number |
| `simulated` | `amount` | Model and its assumptions in `source` |
| `measured` | `measured` | Physical part ID and measurement conditions in `source`, plus the nominal `amount` |

The example below demonstrates the schema with an **illustrative reading**. Substitute a value from your own meter before using it for validation.

```json
[
  {"ref":"Rload","kind":"resistor","amount":68000,"tolerance":1,"origin":"nominal","source":"Panasonic ERJ3EKF6802V"},
  {"ref":"Ctrial","kind":"capacitor","amount":0.25,"tolerance":5,"origin":"simulated","source":"Classic tone bridge / treble"},
  {"ref":"C7","kind":"capacitor","amount":100,"tolerance":5,"origin":"measured","measured":98.625,"source":"Example only / replace with board, meter, frequency and date"}
]
```

For a measured part, changing the trial value preserves its relative deviation. Halving the 100 nF trial above yields 49.3125 nF. **Reset** returns to 98.625 nF. The tolerance plot varies the effective value, one part at a time. It cannot estimate a production yield.

Drawings live in `Bench-1.circuit.json` through `Bench-8.circuit.json`. Saved songs contain the generated effect. Keep the JSON drawing for further editing. To bring in an existing small schematic, [convert passive R/C netlist lines](../tools/circuit_lab/NETLIST.md). The importer rejects unsupported directives and occupied slots. The [classic bridge example](../tools/circuit_lab/classic.cir) includes a 250 pF capacitor and a 1 MΩ load.

## Offline tests

[![The diode test with input and output on one voltage scale](CircuitTest.png)](CircuitTest.png)

1. Choose **Test Bench**. Opening the page or changing a control leaves the audio interface alone.
2. Choose **Drawing**, **Diode Pair** or **Tone Stack**. Click frequency and peak voltage to cycle the stimulus. The first run defaults to 1 kHz at 1 V peak.
3. Select **Stop + Test**. Studio stops transport, waits for the audio input and output callbacks to finish and runs a separate local copy of the Symbiosis executable. The electrical job contains component values, connections, model settings and the stimulus. Song data, audio buffers and source notes stay out of the request.
4. Compare the yellow input and teal output on one voltage scale. **Save** twice writes the job, results and trace to `Bench-N.test.json` in the Proteins folder. The test and drawing have separate files. **Design** returns to the circuit. Changes to the circuit or test settings clear the displayed result.
5. Press **Play** to resume when ready. The test attempts to reopen only the previously active interfaces, even after a worker failure. If reopening fails, check **Settings** before playing.

A recording, punch, automation write, bounce, external transport, active CV or reserved CV output can block a run. Finish the take or release the relevant assignment first. A disconnected drawing fails validation before Studio stops playback. The [host](../src/app/circuit_run.zig) waits on the main thread for one child with a 1.5 s communication deadline. Audio shutdown and device discovery may take additional time. The worker has no audio I/O path. It is a separate process running with the user's permissions.

| Fixture | What changes | How to interpret the result |
| --- | --- | --- |
| Drawing | The current pins and effective R/C values | The transient solver includes loading at every junction. For a two-part series C and shunt R, an independent [wave digital filter](../src/analog/wdf.zig) checks every sample. **WDF agrees** means the peak disagreement stayed below 10 nV. |
| Diode Pair | Series R, shunt C, temperature, 1×/2×/4× | Opposing Shockley diodes use a safeguarded Newton solve. The report gives the largest iteration count and current imbalance in amperes. Oversampling adds filtering and phase shift. Use 1× for the supplied ngspice comparison. |
| Tone Stack | Classic, British or Bright profile plus bass, mid and treble | The [bridge](../src/analog/tone_stack.zig) includes the source resistance, interacting pots and output load. Compare Classic at 50/50/50 with the imported example. |

[Lab](../src/analog/lab.zig) runs a sine from rest at 48 kHz. It allows 200 ms to settle, measures 100 ms and keeps the first 192 samples of that window for the 4 ms trace. Gain and phase use the fundamental. Residual is the RMS fraction remaining after removing DC and the fundamental. It includes harmonics, settling and numerical noise. Long RC time constants can still be settling during this window.

### Reproduce a measurement

From the Symbiosis repository root, the following runs with no open audio interface. The standalone CLI never controls a running DAW. The second command needs a local ngspice installation.

```sh
zig-out/Symbiosis.app/Contents/MacOS/Symbiosis circuit-lab measure '{"fixture":"diodes","factor":4,"hz":1000,"peak":1}'
CL1/Tools/zig build test-analog test-spice
```

To validate a **physical prototype**, capture input and output externally with a common clock and retain the stimulus start time. Export seconds and volts in CSV columns `time_s,input_v,output_v`. [Compare a capture with your Studio test](../tools/circuit_lab/CHECK_REPORT.md), or [run the four fixed ngspice cases](../tools/circuit_lab/README.md). The fixed verification cases include startup. The Studio comparison uses the window beginning at 200 ms. These tools read local data and send no test voltages to external equipment.

The [component library](../tools/circuit_lab/README.md#starter-parts) includes manufacturer specifications and simulated examples. The regression suite uses generated signals. No physical prototype has been characterized in this repository.


## Synth and hardware review

Four fixes came out of trying to use the same building blocks across the rack.

- **Control units.** Automation smooths curved controls in log₂ space. A stored 880 Hz can read as 9.78 inside a processor if conversion is skipped. Minerva1, Romulus1, Primo1, Apollo1 and the Workshop adapter now use [panelValues](../src/rack/vintage.zig) before interpreting hertz and milliseconds.
- **Voice lifetime.** The shared allocator has room for sixteen cards. Drift V8 still uses eight. Its test checks the eight keys and every unused card. Morph exposes a host-controllable one-to-six voice limit in poly mode. Stack behavior remains separate.
- **Pressure and idle paths.** Fons4, Consus7 and Romulus1 now give pressure an audible destination. The graph follows known same-lane oscillator paths through closed amplifiers. [Sleep tests](../src/rack/devices/cabinet_sleep_tests.zig) cover parallel audio taps, separate amplifier inputs, bias, tails and ongoing modulation. This change does not put arbitrary effects to sleep.
- **Pitch checks.** A period test needs to include the lowest divider. On MIDI 57 the lowest Witch King sub is 55 Hz. For a pattern such as Hive, the [voice tests](../src/rack/vintage_tests.zig) measure the actual steps across two different keys and compare against neighboring semitones.

| Finding | Implemented | Next check |
| --- | --- | --- |
| Rack cables carry directed signals. Electrical connections share voltage and load their neighbors. | [Board](../src/analog/board.zig) records nets independently of layout. [Network](../src/analog/network.zig) solves the complete small passive circuit. | Compare the bridge’s modeled source and load with measurements from a physical build. |
| Useful analog cells existed in several places. Their nominal part values were hard to discover. | [Parts](../src/analog/parts.zig) supplies the bench and Witch King. [Forge](../src/rack/devices/witch_king/filters.zig) uses the existing diode, ladder, OTA and 3320 code. | Migrate other instruments incrementally with before/after transfer and timing tests. |
| A feedback cable can add a sample. Inserting one between every simulated part changes a network. | [Transfer](../src/analog/transfer.zig) reduces the loaded network to stable first-order recurrences in one Protein. | Add automatic sample-rate recompilation and include the editable netlist in project exports. |
| The original DAW review identified missing load visibility. | [LOAD](Load.md) shows sampled track and device costs. | Measure idle transitions on each family before extending effect sleep or parallel scheduling. |

The analog plot solves the continuous-frequency admittance matrix. The transient model uses a trapezoidal capacitor companion. The generated digital filter has frequency warping near Nyquist. The exporter can reject a network if rounding its poles or gains to 32 bits loses too much precision. The [Protein runtime regression](../src/protein/tests.zig) compares the actual generated effect to the double-precision transient solver at 32, 44.1, 48 and 96 kHz.

Drawing and Protein export handle linear resistors and capacitors. The diode and tone controls are separate test fixtures. Inductors are available to Zig developers in the WDF library. There is no PCB layout, footprint management, KiCad file interchange or general SPICE simulation. The existing Pure Data editor remains available as a separate Lab workflow. See the [hardware export guide](MODULAR.md) for Protein targets and platform constraints.
