# Native poly hub

[Traveler 01](Traveler/README.md), [LETO X Poly](LETO/README.md) and [CERES 01](CERES/README.md) each load as one stereo instrument. Choose a model under **Instruments → Poly** or open a sound folder there. To play an example from disk, build with `CL1/Tools/zig build install` at the Symbiosis root and use the launcher inside each model folder on macOS.

| Sound | LETO X Poly | CERES 01 | Traveler 01 |
| --- | --- | --- | --- |
| Lead | Scream, Brass | Wire, Volt | Spire, Torch |
| Pad | Silk, Swell, Orbit | Glass, Film | Transit, Lagoon, Ivory |
| Arp | Stab, Cascade | Relay, Lattice | Steps, Flight |
| Bass | Velvet | Carbon, Ember | Vapor |

## Expanded panels

Choose **Devices** and click **Expand** on the instrument nameplate. Each editor shows the whole instrument, eight factory programs, voice activity lamps and four octaves of playable keys. On wider screens the two contour displays follow the filter and amplifier settings. Drag dials or faders vertically. Click the left or right half of a selector to step through its choices. Press **Esc** or **Close** to return.

The preset row loads a complete set of base values into the current device. Undo recalls your previous edits. The compact and expanded panels share the same parameters and automation. A changed preset reads **Edited** until its settings match a factory sound again.

[Traveler panel](Traveler/Expanded.png) · [LETO panel](LETO/Expanded.png) · [CERES panel](CERES/Expanded.png)

## Playing the panel

- **Voice** sets the card budget, assignment, engine, glide, tuning, stereo spread and chord intervals. With eight cards, Poly plays eight notes, Quad plays four and Dual plays four pairs. Chord stacks the root and three editable intervals. Solo plays one card. Unison spreads all available cards over one note. A smaller voice budget reduces those counts. Dual uses complete pairs when possible.
- **Osc** shapes the two oscillators. Fine is in cents and Semi is in semitones. Pulse widths respond to the PWM amount on Filter.
- **Filter** controls cutoff, resonance, drive, key tracking, the filter contour, touch, velocity and PWM. Negative Sweep inverts the contour. Try a high cutoff before turning Sweep negative.
- **Amp / FX** includes the volume envelope, LFO rate in tenths of a hertz, vibrato, ensemble and arpeggiator. Choose Up, Down or Bounce, then hold a chord. Clock divides the current tempo from quarter notes to thirty-seconds. The first held note starts the cycle. Chord and unison assignments repeat the stack at each step.

The mod wheel adds vibrato. Pressure follows the addressed note and changes cutoff and gain. Pitch and Cutoff accept octave offsets from external CV. The shared voice pool uses the session tuning and retains held keys when assignment changes.

## More native models

[Ion P8](../../src/rack/ion_p8.zig), [Wave 16](../../src/rack/wave16.zig), [Mega Parsec](../../src/rack/parsec.zig), [Nimbus](../../src/rack/nimbus.zig) and [Coral Reef](../../src/rack/reef.zig) are also indexed under Poly. Their existing source paths remain intact.

The new [engine](../../src/instruments/poly/engine.zig), [circuits](../../src/instruments/poly/circuits.zig), [settings](../../src/instruments/poly/params.zig) and [sound bank](../../src/instruments/poly/bank.zig) are native Zig. Circuit responses are design approximations derived from the supplied notes. No hardware measurements were available for calibration.
