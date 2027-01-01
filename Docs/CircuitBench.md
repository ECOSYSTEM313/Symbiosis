# Circuit Bench in Studio

Choose **Studio → Lab → Circuit Bench**. In a Protein editor choose **Bench**. From Pure Data, return to the Lab start page with **New**. **Back** returns to the previous Lab view. The circuit drawing is a separate local workspace. Save the drawing before closing Symbiosis.

![Circuit Bench](../Rack/Dark%20Lord/Preview/Bench.png)

## Try the pulse coupling circuit

The starting circuit uses the same nominal 100 nF capacitor and 68 kΩ resistor as [Dark Lord](../Rack/Dark%20Lord/README.md). The capacitor goes from **IN** to **OUT** and the resistor from **OUT** to **GND**. Its analog high-pass corner is about 23.4 Hz.

1. Select the capacitor. Change its value with **/10**, **−1**, **+1** or **×10**. **Reset** restores the catalog value. R means ohms and nF means nanofarads.
2. Drag a resistor from the left into empty space. Click its left pin, then **OUT** below the drawing. Choose **GND** for the right pin. With a 10 kΩ load the corner rises to about 183 Hz because both resistors draw current.
3. Click the trace for gain and phase. The tolerance readings at the left show the effect of substituting the selected part at its low and high limits, with all other parts fixed. They are two evaluations at the cursor frequency. The nominal plot covers 20 Hz to 20 kHz and 0 to −64 dB.
4. Click **Slot** to choose one of eight local drawings, then **Save**. A second press confirms replacement. **Load**, **Clear** and **Pulse RC** also ask again before replacing the drawing.
5. Choose **Make Protein** to build a stereo effect on the current track. Use the usual Lab tools to inspect its code, test it, save a Protein and give it a panel. The generated coefficients are fixed at the session sample rate. **Rebuild from the drawing when the sample rate changes.**

## Nets, values and references

Every pin has a label. Matching labels are electrically connected. A crossing has no meaning by itself. Drag the middle of a symbol to move it. **Del** removes the selected component. While the bench has focus, Delete, Undo and Redo edit the drawing. It has its own twelve-step history. Use nodes **N3–N9** for junctions. The source is an ideal voltage at node 1 and the output is a high-impedance probe at node 2. GND is node 0. The limit is 16 two-terminal parts. Invalid pin assignments, disconnected output and floating islands produce a diagnostic.

Click **My Parts** to create or read `Parts.json` in the local Proteins folder. Edit that file in a text editor. Toggle **Factory Parts** and **My Parts** to reload. Supply one to seven definitions. A custom definition travels with the dropped component, so previously saved drawings keep their nominal values, tolerances and sources after library edits.

```json
[
  {"ref":"R12","kind":"resistor","amount":47000,"tolerance":1,"source":"Prototype A / output load"},
  {"ref":"C7","kind":"capacitor","amount":47,"tolerance":5,"source":"Prototype A / coupling film"}
]
```

Use printable ASCII references up to ten characters, sources up to 128 bytes, positive integer amounts up to 10,000,000 in ohms or nF, and integer percent tolerances from 0 to 99. The source can record a schematic revision, notebook reference or datasheet URL. The editor does not fetch it. Drawings live in `Bench-1.circuit.json` through `Bench-8.circuit.json`. Saved songs contain the generated effect. Keep the JSON drawing for further circuit editing.

## Synth and hardware review

Four fixes came out of trying to use the same building blocks across the rack.

- **Control units.** Automation smooths curved controls in log₂ space. A stored 880 Hz can read as 9.78 inside a processor if conversion is skipped. Minerva1, Romulus1, Primo1, Apollo1 and the Workshop adapter now use [panelValues](../src/rack/vintage.zig) before interpreting hertz and milliseconds.
- **Voice lifetime.** The shared allocator has room for sixteen cards. Drift V8 still uses eight. Its test checks the eight keys and every unused card. Morph exposes a host-controllable one-to-six voice limit in poly mode. Stack behavior remains separate.
- **Pressure and idle paths.** Fons4, Consus7 and Romulus1 now give pressure an audible destination. The graph follows known same-lane oscillator paths through closed amplifiers. [Sleep tests](../src/rack/devices/cabinet_sleep_tests.zig) cover parallel audio taps, separate amplifier inputs, bias, tails and ongoing modulation. This change does not put arbitrary effects to sleep.
- **Pitch checks.** A period test needs to include the lowest divider. On MIDI 57 the lowest Dark Lord sub is 55 Hz. For a pattern such as Hive, the [voice tests](../src/rack/vintage_tests.zig) measure the actual steps across two different keys and compare against neighboring semitones.

| Finding | Implemented | Next check |
| --- | --- | --- |
| Rack cables carry directed signals. Electrical connections share voltage and load their neighbors. | [Board](../src/analog/board.zig) records nets independently of layout. [Network](../src/analog/network.zig) solves the complete small passive circuit. | Add finite source resistance, measured loading and validation fixtures from hardware. |
| Useful analog cells existed in several places. Their nominal part values were hard to discover. | [Parts](../src/analog/parts.zig) supplies the bench and Dark Lord. [Forge](../src/rack/devices/dark_lord/filters.zig) uses the existing diode, ladder, OTA and 3320 code. | Migrate other instruments incrementally with before/after transfer and timing tests. |
| A feedback cable can add a sample. Inserting one between every simulated part changes a network. | [Transfer](../src/analog/transfer.zig) reduces the loaded network to stable first-order recurrences in one Protein. | Add automatic sample-rate recompilation and include the editable netlist in project exports. |
| The original DAW review identified missing load visibility. | [LOAD](Load.md) shows sampled track and device costs. | Measure idle transitions on each family before extending effect sleep or parallel scheduling. |

The analog plot solves the continuous-frequency admittance matrix. The transient model uses a trapezoidal capacitor companion. The generated digital filter has frequency warping near Nyquist. The exporter can reject a network if rounding its poles or gains to 32 bits loses too much precision. The [Protein runtime regression](../src/protein/tests.zig) compares the actual generated effect to the double-precision transient solver at 32, 44.1, 48 and 96 kHz.

The bench currently handles ideal linear resistors and capacitors. Active and nonlinear circuits continue to use the specialized device models. There is no PCB layout, footprint management, KiCad file interchange or general SPICE simulation. The existing Pure Data editor remains available as a separate Lab workflow. See the [hardware export guide](MODULAR.md) for Protein targets and platform constraints.
