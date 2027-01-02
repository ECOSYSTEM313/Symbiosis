# Saturation and repeat loss

[Research index](../../../Research.md) · [Horizon T14](../../horizon80.zig)

How can input-stage saturation be distinguished from cumulative filtering inside a feedback loop?

## Setup

Use `MODE` Clock Sweep, `COLOR` Fast IC, `SYNC` Off, `TIME MS` 250, `MOD DEPTH` 0 and `DUCK` 0. Try `DRIVE` 15 and 65 with `FEEDBACK` 0 first.

## Measure

Capture the first echo of a sine burst and compare harmonic levels after matching the fundamental. Next set `FEEDBACK` 50 and send a broadband pulse. Measure the high-to-low energy ratio of four successive echoes at `TONE` 30 and 75. Keep the drive fixed for this second comparison.
