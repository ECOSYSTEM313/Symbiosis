# Two-voice pitch routing

[Research index](../../../Research.md) · [Harmonize 80](../../harmonize.zig)

How do parallel shifts differ from sending one shifted voice through a second shifter? This experiment uses fixed intervals. Key tracking would need a separate pitch and harmony stage.

## Setup

Set `SHIFT L` +7, `SHIFT R` +5, `FINE L` and `FINE R` 0, `FEEDBACK` 0 and `DEPTH` 0. Feed the same 220 Hz sine to both inputs in Parallel and Cascade modes.

## Measure

Record the largest spectral peak in each channel. Compare the right channel against $220 \times 2^{5/12}$ Hz for Parallel and $220 \times 2^{(7+5)/12}$ Hz for Cascade. Recheck with a short pulse to document the extra timing cost of the second pass.
