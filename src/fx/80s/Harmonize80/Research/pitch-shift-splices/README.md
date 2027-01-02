# Pitch-shift splices

[Research index](../../../Research.md) · [Harmonize 80](../../harmonize.zig)

How much do complementary read-head windows suppress clicks when the pitch ratio moves away from unity?

## Setup

Choose `MODE` Parallel, `SHIFT L` and `SHIFT R` at +7, `FINE L` and `FINE R` at 0, `DEPTH` 0 and `FEEDBACK` 0. Compare `WINDOW` 20, 45 and 100 with a steady 440 Hz sine, then repeat with isolated clicks.

## Measure

Check the main peak against $440 \times 2^{7/12}$ Hz. Track the largest unexpected sideband and the peak sample-to-sample jump during the sustained section. Measure transient spread separately so a long window cannot score well just by smearing attacks.
