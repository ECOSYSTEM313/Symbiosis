# Predelay and room size

[Research index](../../../Research.md) · [Vesper R12](../../vesper80.zig)

Can the dry attack stay distinct as the apparent size of the space increases?

## Setup

Use `MODE` Grand Hall, `DECAY MS` 1600 and `MOD` 0. Test all four combinations of `PRE DELAY` 0 or 35 and `SIZE` 25 or 80.

## Measure

For each impulse response, mark the first arrival and count distinct energy peaks during the next 60 ms. Compare first-arrival shifts at a fixed size, then align by onset before comparing density across sizes. This separates the input delay from the tank geometry.
