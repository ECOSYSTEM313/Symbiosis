# Timing across the dry reference

[Research index](../../../Research.md) · [Arc Flange 80](../../README.md)

## Setup

At 48 kHz select Stereo, ZERO on, DEPTH 0, FEEDBACK 0, DRIVE DB −12, LOSS 0, LEAK 0 and COMPAND Off. Feed a single stereo impulse. Work with a fresh instance for each pass.

## Measure

Capture the dry path at MIX 0 and the wet path at MIX 100, first with CENTER MS 2 and then at 6. Compare passes recorded with the same compensation settings. The direct path has 192 samples of delay inside the processor. A host can move the whole result earlier during export.

| CENTER MS | Expected wet peak at 48 kHz | Relative to dry |
| --- | ---: | ---: |
| 2 | About frame 96 | 96 frames early |
| 6 | About frame 288 | 96 frames late |

The reconstruction filters spread a pulse. Measure the largest absolute sample on each side. The native check allows 0.15 ms of peak displacement and repeats the comparison at 96 and 192 kHz. Turn MIX to 50, invert the wet outputs and sweep around 4 ms to hear the cancellation. Differences in bandwidth and level limit the depth of that dip.

[See the processor and tests](../../arc_flange.zig)
