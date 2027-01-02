# Sparse ambience

[Research index](../../../Research.md) · [Cut Bloom 80](../../cut_bloom.zig)

How few arrivals can still suggest a coherent short space? Treat the tap count as a design variable for a light native effect.

## Setup

Set `SHAPE` Decay, `LENGTH MS` 280, `CONTOUR` 70, `PRE MS` 5 and `WIDTH` 100. Record one impulse at each of `DENSITY` 0, 35 and 100.

## Measure

Plot return energy in 5 ms windows. Count gaps more than 20 dB below the strongest window in the first half of the response. Compare total energy and the sound of the gaps after level matching. Choose the lowest useful density for a compact ambience preset.
