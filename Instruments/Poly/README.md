# Native poly hub

[Browse full panels](../../Docs/PolyPanels.md)

Choose **Instruments → Poly**. Hover briefly over a model to see its voice capacity, oscillator architecture, sound types and design notes. Search for `vector pad`, `octavia arp` or `divide-down`. A model number describes the device and can differ from its voice count.

- [Keyboards](Keyboards/README.md) contains 17 standalone projects, including samplers and the external MIDI return. Press **Expand** for a four-octave keyboard and parameter pages. Click a page number to change controls. Specialized sample, spectral and modulation tools remain on their original device panels.
- [Ensembles](Ensembles/README.md) contains 36 earlier factory instruments as complete editable projects. For a multi-module design, click **Expand** on **Voices** and use the Part arrows to select each module.
- [Design notes and classifications](../../src/instruments/poly/catalog.zig) feed the browser cards and panel colors. Each view edits the same device. Press **Esc** to close the large view.

## FM instruments

[Helix F8](Helix/README.md) combines eight operators, 32 morphable routings and a six-operator converter mode. Open its panel to play Ivory, Crystal, Aurora, Halo, Copper, Reed, Grid or Carbon.

## Pianos and mallets

Choose **Keys** or **Mallet** for a fresh instrument. Open the **Pianos** or **Mallets** folder in Poly to start with a program. Click **Expand** for all 60 controls, or use the five pages on the device strip. Both instruments have 16 voice cards and accept pitch and cutoff CV.

| Instrument | Programs | Sound design |
| --- | --- | --- |
| [Keys](Keys/README.md) | Grand, Upright, Tine, Reed, Stage, FM, Combo, Felt | Hammer and pickup models, two FM pairs and a virtual analog piano |
| [Mallet](Mallet/README.md) | Wood, Bar, Wire, Skin, Plate, Pipe, Bell, Tine | Two resonators driven by a strike, a brush or both |

[Keys panel](Keys/Expanded.png) · [Mallet panel](Mallet/Expanded.png)

## Five vintage keyboards

[Artemis 16](Artemis/README.md), [Octavia 12](Octavia/README.md), [Traveler 01](Traveler/README.md), [LETO X Poly](LETO/README.md) and [CERES 01](CERES/README.md) each load as one stereo instrument. Choose a model under **Instruments → Poly** or open a sound folder there. To play an example from disk, build with `CL1/Tools/zig build install` at the Symbiosis root and use the launcher inside each model folder on macOS.

| Sound | LETO X Poly | CERES 01 | Traveler 01 | Octavia 12 | Artemis 16 |
| --- | --- | --- | --- | --- | --- |
| Lead | Scream, Brass | Wire, Volt | Spire, Torch | Flare, Orbit | Lance, Arc |
| Pad | Silk, Swell, Orbit | Glass, Film | Transit, Lagoon, Ivory | Halo, Aurora, Silica | Opal, Haze, Pearl |
| Arp | Stab, Cascade | Relay, Lattice | Steps, Flight | Rush, Mirror | Loom, Bit |
| Bass | Velvet | Carbon, Ember | Vapor | Floor | Rubber |

## Expanded panels

Choose **Devices** and click **Expand** on the instrument nameplate. The eight models above show the whole instrument, eight factory programs, voice activity lamps and four octaves of playable keys. On wider screens the two contour displays follow the filter and amplifier settings. Drag dials or faders vertically. Click the left or right half of a selector to step through its choices. Press **Esc** or **Close** to return.

The preset row loads a complete set of base values into the current device. Undo recalls your previous edits. The compact and expanded panels share the same parameters and automation. A changed preset reads **Edited** until its settings match a factory sound again.

[Artemis panel](Artemis/Expanded.png) · [Octavia panel](Octavia/Expanded.png) · [Traveler panel](Traveler/Expanded.png) · [LETO panel](LETO/Expanded.png) · [CERES panel](CERES/Expanded.png)

## Playing the panel

For phase distortion, pairing and clock controls see [Artemis 16](Artemis/README.md). The following controls describe the other four panels.

- **Voice** sets the card budget, assignment, engine, glide, tuning, stereo spread and chord intervals. With eight cards, Poly plays eight notes, Quad plays four and Dual plays four pairs. Chord stacks the root and three editable intervals. Solo plays one card. Unison spreads all available cards over one note. A smaller voice budget reduces those counts. Dual uses complete pairs when possible.
- **Osc** shapes the two oscillators. Fine is in cents and Semi is in semitones. Pulse widths respond to the PWM amount on Filter.
- **Filter** controls cutoff, resonance, drive, key tracking, the filter contour, touch, velocity and PWM. Negative Sweep inverts the contour. Try a high cutoff before turning Sweep negative.
- **Amp / FX** includes the volume envelope, LFO rate in tenths of a hertz, vibrato, ensemble and arpeggiator. Choose Up, Down or Bounce, then hold a chord. Clock divides the current tempo from quarter notes to thirty-seconds. The first held note starts the cycle. Chord and unison assignments repeat the stack at each step.

The mod wheel adds vibrato. Pressure follows the addressed note and changes cutoff and gain. Pitch and Cutoff accept octave offsets from external CV. The shared voice pool uses the session tuning and retains held keys when assignment changes.

## Implementation

[Ion P8](../../src/rack/ion_p8.zig), [Wave 16](../../src/rack/wave16.zig), [Mega Parsec](../../src/rack/parsec.zig), [Nimbus](../../src/rack/nimbus.zig) and [Coral Reef](../../src/rack/reef.zig) share the native rack code. Their launch projects live under Keyboards.

The new [engine](../../src/instruments/poly/engine.zig), [circuits](../../src/instruments/poly/circuits.zig), [settings](../../src/instruments/poly/params.zig) and [sound bank](../../src/instruments/poly/bank.zig) are native Zig. Circuit responses are design approximations derived from the supplied notes. No hardware measurements were available for calibration.
