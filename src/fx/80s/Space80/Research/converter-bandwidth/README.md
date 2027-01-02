# Converter bandwidth and quiet tails

[Research index](../../../Research.md) · [Vesper R12](../../vesper80.zig)

How much high-frequency energy does the converter remove?

## Setup

Set `MODE` Grand Hall, `COLOR` Clean, `MOD` 0, `BITS` Float and `DECAY MS` 2500. Compare `ERA` Modern and 1984. Repeat the latter setting with `BITS` 14-bit.

## Measure

Run identical short noise bursts at −18 and −54 dBFS. Compare energy above 8 kHz during the first 200 ms and measure the noise floor after the tail fades. Repeat with silent input to distinguish low-level noise from residual reverb.
