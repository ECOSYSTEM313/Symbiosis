# Apollo1

[Full panel · Apollo1](../../Docs/RackPanels.md#apollo1)

Hold a chord and bring up pressure. The two filter bands open around their moving centers. Turn up **Sine B** on Meridian to keep the lower octave present as the upper layer changes. The wheel speeds up Orbit and brings in Halo's swept ring modulator.

Build with `CL1/Tools/zig build install` from the Symbiosis repository on macOS. Double-click [Open Apollo1](Open%20Apollo1.command) or load **Apollo1** from Instruments on a MIDI track. Use **Rack → 3U** to see the panels. The [starter](Apollo1.symbiosis) opens with an empty clip ready to play.

![Wired Apollo1 cabinet](Preview/Apollo1.png)

## Starting sounds

- [Sun Dogs](Variations/Apollo1%20Sun%20Dogs.symbiosis) opens quickly with pulse waves and a parallel filter path. Try short chords.
- [Parallax](Variations/Apollo1%20Parallax.symbiosis) raises the second oscillator by a fifth and sweeps the carrier downward. Pull Halo's Ring back for a softer attack.
- [Blue Hour](Variations/Apollo1%20Blue%20Hour.symbiosis) pairs two slow, detuned layers in wide stereo. Let the second attack finish before releasing.

## Repatching

| Card | What to try |
| --- | --- |
| Solar ×2 | Sweep Pulse between saw and pulse. Patch PWM to change duty cycle. FM is exponential in octaves. Sine leaves the diode shaper on a separate jack. |
| Corona ×2 | Set Initial below zero and Peak above zero to sweep across the center pitch. Amp follows the unipolar contour. Impact is transient and Pressure lasts while held. |
| Eclipse ×2 | Set HP and LP independently. Sweep moves the pair, Touch changes their separation via Width and Open adds a second width CV. Parallel blends the series path toward the average of two separately fed filters. |
| Meridian | Each layer adds its sine after filtering, then passes through a current-steering amplifier. Blend and pan place the two layers. Offset changes the symmetry of the amplifiers. |
| Orbit | Edit the eight voltages. A gate starts at I. The internal sequence makes one cycle every 4.17 seconds at zero Rate CV. One positive Rate unit doubles the speed. An external rising clock advances the steps independently of the LFO. |
| Halo | Carrier sets the ring frequency. Sweep is in tenths of an octave. Rate x10 sets the ensemble speed in tenths of a hertz. Spread offsets the right delay clock. |

## Engineering scope

The [notebook](apollo1.md) supplied the circuit equations and reference tests. The [native cards](../../src/rack/devices/apollo1/) use the rack's eight live note lanes with two oscillator, contour and filter paths per note. The independent 16-note reference renders internally at four times the host rate. The live cards run at host rate and share the nonlinear solve while left and right have identical input histories. The live filter adds frequency-dependent damping and a matched 18 kHz pole. Noise is bandwidth-limited and saturated. Halo allocates delay memory when created.

This is a numerical interpretation. Component values and voicing have not been calibrated against a measured instrument. The reference's separate scanner and modulation experiments do not set the DAW's voice allocation. Run `CL1/Tools/zig test src/rack/devices/apollo1/circuits.zig` for the standalone checks.
