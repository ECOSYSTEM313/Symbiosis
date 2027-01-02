# Bloom timing

[Research index](../../../Research.md) · [Cut Bloom 80](../../cut_bloom.zig)

How much do two rising envelopes differ once the duration and peak level match?

## Setup

Start at `SHAPE` Bloom, `LENGTH MS` 700, `PRE MS` 0, `DENSITY` 100 and `CONTOUR` 100. Repeat with Reverse. Use a short noise pulse to expose the evolving energy.

## Measure

Record the peak time and energy centroid $t_c = \sum_n t_n E_n / \sum_n E_n$, where each $E_n$ is stereo energy in a 10 ms window centered at $t_n$. Compare both positions relative to the selected length. Use the separation to decide where a second attack can fit.
