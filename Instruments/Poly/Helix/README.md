# Helix F8

Choose **Instruments → Poly → Helix F8** and press **Expand**. Hold a chord, raise **MORPH** and increase **INDEX**. The left graph gives way to the right as the operators change which voices they drive. Use pressure to open the filter and brighten the attack. The device strip and expanded panel share the same 60 automation targets.

[Open Ivory on macOS](Open%20Helix.command) · [Poly hub](../README.md) · [Processor](../../../src/instruments/poly/helix.zig) · [Programs](../../../src/instruments/poly/bank.zig)

[Panel gallery](../../../Docs/PolyPanels.md#helix-f8) · [Compact panel](Panel.png) · [Browser card](Card.png)

[![Expanded Helix F8 with Halo loaded](Expanded.png)](Expanded.png)

| Program | Role | Try this |
|---|---|---|
| [Ivory](Sounds/F8%20Ivory.symbiosis) | Piano | Play softly, then strike harder. Change **FDEC** to lengthen the bright attack. |
| [Crystal](Sounds/F8%20Crystal.symbiosis) | Piano | Move **RATIO F** through negative values to place a fixed-frequency overtone. |
| [Aurora](Sounds/F8%20Aurora.symbiosis) | Pad | Change **ALGO B** to Cloud and sweep **MORPH**. Listen for the shifting vowels. |
| [Halo](Sounds/F8%20Halo.symbiosis) | Pad | Compare **PATCH IN** H and Off. H adds a cross-connection into A. |
| [Copper](Sounds/F8%20Copper.symbiosis) | Lead | Slide between notes and increase **INDEX** for stronger through-zero frequency modulation. |
| [Reed](Sounds/F8%20Reed.symbiosis) | Lead | Sweep **FEEDBACK** above 50 for extra edge. |
| [Grid](Sounds/F8%20Grid.symbiosis) | Arp | Hold three notes and set **CLOCK** to Eighth. Change **INDEX** to hear more ring modulation. |
| [Carbon](Sounds/F8%20Carbon.symbiosis) | Bass | Reduce **SWEEP** and push **DRIVE** to hear the filter saturate. |

## Wiring an operator

Start with **Phase**, **ALGO A** Pairs, **MORPH** 0 and **PATCH IN** Off. The expanded panel shows both graphs above the FM and operator controls. In a graph legend, **B>A** means B drives A. **OUT ACEG** means A, C, E and G feed the output. Pairs puts B into A, D into C, F into E and H into G. Lower C, E and G to hear A alone. Change B's level for modulation depth. Positive ratios use hundredths, so 100 follows the key, 200 is an octave up and 50 an octave down. Negative settings tune an operator to a fixed frequency in Hz. Zero stops phase advance.

Select a second graph with **ALGO B**. Morph changes both modulation inputs and carrier gains across 32 graphs. **PATCH IN** and **PATCH TO** add one wire to both graphs, including self-feedback or a direct output. Processing runs from H to A. A wire back to an operator already processed carries the previous synthesis tick. **FEEDBACK** averages the last two samples of each operator.

## Sound engines

**Phase** moves the read phase. **Linear** changes frequency through zero. **Ring** multiplies voices while retaining some carrier so feedback loops can start. **Fold** bends the result through another sine. **Vowel** adds a windowed formant. **Warp** bends each cycle. **AM** varies gain. These modes run eight operators at twice the host rate and filter before decimation.

**Chip 6** uses A–F only. It runs at 49,096 Hz with a logarithmic quarter-wave table, stepped levels, a five-range 12-bit converter and a held output. High ratios can fold audibly. This is an original digital model without hardware calibration or external patch import.

**PROFILE** changes the waveform and relative speed of the operator contours. Chip 6 keeps its sine table. The operators share the four filter envelope controls, with individual timing from the profile. **INDEX ENV** applies the same contour to the overall index. **MOTION** also lets the LFO move index and cutoff. Sixteen cards support Poly, Quad, Dual, Chord, Solo and Unison. The filter, amplifier, ensemble and arpeggiator follow the [shared Poly engine](../../../src/instruments/poly/engine.zig).
