# Artemis 16

[Full panel · Artemis 16](../../../Docs/PolyPanels.md#artemis-16)

[Open Opal](Open%20Artemis.command) · [Compact panel](Panel.png) · [Expanded panel](Expanded.png) · [Browser card](Card.png) · [Poly collection](../README.md)

Start in **Instruments → Poly → Pad → Artemis Opal**. Click **Expand** in Devices. Hold a chord and move **DCW** to change the wave shape. Reduce **Analog** to hear the digital source. On the **Pairs** page turn down B, C and D and switch Pair A between Mix, Phase and Ring. Bring the other pairs back one by one. Press **Esc** to close the keyboard.

![Artemis 16 expanded panel](Expanded.png)

## Eight programs

| Program | Role | Try this |
| --- | --- | --- |
| [Opal](Sounds/Artemis%20Opal.symbiosis) | Pad | Increase Stages and lower Rate for a slowly changing spectrum. |
| [Haze](Sounds/Artemis%20Haze.symbiosis) | Pad | Sweep the analog filter over the resonant triangle. |
| [Pearl](Sounds/Artemis%20Pearl.symbiosis) | Pad | Use pressure to add a glassy edge to the decaying keys. |
| [Lance](Sounds/Artemis%20Lance.symbiosis) | Lead | Sweep Ratio A with Phase selected. Listen for the upper partials. |
| [Arc](Sounds/Artemis%20Arc.symbiosis) | Lead | Toggle Alt to hear the cycle exchange on four stacked voices. |
| [Loom](Sounds/Artemis%20Loom.symbiosis) | Arp | Hold three notes and adjust the short filter decay. |
| [Bit](Sounds/Artemis%20Bit.symbiosis) | Arp | Compare Host and 40 kHz clocks. Raise Jump for rougher pitch motion. |
| [Rubber](Sounds/Artemis%20Rubber.symbiosis) | Bass | Turn down Analog to hear the lower oscillator underneath the filter sweep. |

## Building a sound

Each of sixteen voice cards has eight independent phase accumulators arranged in four pairs. Dual pairs cards for eight notes. Chord, Solo, Quad and Unison share the [Poly assignment rules](../README.md).

**Classic** applies cosine-table phase distortion to both oscillators in a pair. **Hybrid** combines a distorted modulator with a moving harmonic carrier. **Matrix** uses a phase-modulated cosine as the first oscillator. The four pair routings and the filter remain available in all three engines.

**Wave A and B** select saw, square, pulse, double, half or three resonant windows. Alt swaps their assignments on alternate cycles of the first oscillator. DCW sets distortion depth. DCW Env follows the filter contour, DCW LFO follows the vibrato LFO and Stages blends in an eight-point looping shape. Rate controls both modulation speeds. Jump occasionally doubles the modulator increment.

**Pairs A–D** each have a routing, ratio and level. Ratio 100 means unison, 50 means an octave down and 200 means an octave up. Fine offsets the carriers in cents. Mix adds the pair, Phase feeds the first oscillator into the second's phase, and Ring multiplies them. Cascade sends the preceding active pair into the next modulator. A zero gain skips that pair in the cascade.

**Chip** selects host-rate synthesis or a 40 kHz sample-and-hold clock. The 32-bit counters retain fractional tuning and the cosine ROM has 4,096 addresses. **DAC** selects clean output or a signed 12-bit conversion with five gain ranges. **Analog** blends in a saturating four-pole filter. Ensemble adds stereo motion after the voices are summed.

The supplied CZ, HT and VZ notes informed this design. It is a new hybrid with a shared contour, fixed eight-point modulation path and common wave selectors. It does not reproduce the original chips, individual eight-stage operator envelopes or factory patches. The 40 kHz path deliberately retains clock images.

[Oscillators and conversion](../../../src/instruments/poly/artemis.zig) · [Voice engine](../../../src/instruments/poly/engine.zig) · [Programs](../../../src/instruments/poly/bank.zig)
