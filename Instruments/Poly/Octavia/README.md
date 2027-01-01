# Octavia 12

[Full panel · Octavia 12](../../../Docs/PolyPanels.md#octavia-12)

[Open Halo](Open%20Octavia.command) · [Compact strip](Panel.png) · [Expanded panel](Expanded.png) · [Browser card](Card.png) · [Poly collection](../README.md)

Load **Instruments → Poly → Pad → Octavia Halo**. In Devices, press **Expand**. Hold a chord, sweep **Cross** from zero to 100, then change **Route** and repeat the sweep. The row of lamps shows the gated cards. Two lamps per key is normal in Halo. Press **Esc** to go back.

![Octavia 12 panel](Expanded.png)

## Eight starting sounds

| Project | Role | Try this |
| --- | --- | --- |
| [Halo](Sounds/Octavia%20Halo.symbiosis) | Pad | Increase Detune to widen the eight pairs. Spread sets stereo position. |
| [Aurora](Sounds/Octavia%20Aurora.symbiosis) | Pad | Move Offset to tune the band-pass layer against the low-pass. |
| [Silica](Sounds/Octavia%20Silica.symbiosis) | Pad | Play a six-note chord and turn Res slowly. Compare Eight with Free on Q Step. |
| [Flare](Sounds/Octavia%20Flare.symbiosis) | Lead | Sweep Semi on oscillator II with hard sync engaged. Reduce Slew for brighter filter FM. |
| [Orbit](Sounds/Octavia%20Orbit.symbiosis) | Lead | Move the high-pass above the low-pass for a thin, nasal line. |
| [Rush](Sounds/Octavia%20Rush.symbiosis) | Arp | Open Cutoff and compare the Stock and Wide ladder ranges. |
| [Mirror](Sounds/Octavia%20Mirror.symbiosis) | Arp | Raise Ring and let the bounce pattern move between octaves. |
| [Floor](Sounds/Octavia%20Floor.symbiosis) | Bass | Turn down Sub, raise Drive, then blend the octave back in. |

## What the circuits do

**12** is the model name. **Voices** sets a budget of one to sixteen cards. Poly uses one card per note, Dual uses pairs and Unison stacks the budget on one key. Quad caps the budget at four. Chord adds up to three interval voices. Solo uses one. Each card has two oscillators, independent contour states and drift.

- **Oscillators.** The supplied Polaris notes inspired the paired VCOs. Saw and pulse use polynomial edge correction. Hard sync transfers the master's fractional wrap time to oscillator II and adds a short reset transient. Ring multiplies the first saw by the second pulse. VCF FM uses oscillator II's triangle.
- **Curtis.** The four-pole path compensates for passband loss as feedback rises. Q Step selects continuous control or eight resonance levels with a pronounced final jump. Slew smooths cutoff changes in milliseconds. Fast takes the initial target immediately at note onset.
- **State.** Two state-variable stages each select low-pass, high-pass, band-pass or notch. Route uses A alone, passes A through B, or averages both in parallel. Offset is in semitones relative to A. Q B sets the second resonance. Higher resonance shifts tuning down slightly.
- **Ladder.** The 4075-inspired path saturates inside a four-stage feedback solve. Stock caps the requested frequency at 12 kHz. Wide removes that cap. Both retain the sample-rate limit.
- **Cross.** In State, move from the state filters toward Curtis. In Curtis or Ladder, move from that filter toward the state filters. Both paths keep running.
- **Trio.** Three 256-stage delay lines use independent modulator rates of 0.54, 0.71 and 0.83 Hz. Depth changes the clock motion and Wet blends the stereo taps.

The [voice model](../../../src/instruments/poly/octavia.zig) and [shared signal path](../../../src/instruments/poly/engine.zig) are native Zig. The supplied research informed the behavior. The design uses normalized filters, digital oscillators and a fixed card pool. No hardware or SPICE comparison was performed. Quad limits polyphony to four notes and does not implement the Quadra's independent bass, lead and paraphonic sections.
