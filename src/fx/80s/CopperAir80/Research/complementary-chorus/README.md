# Complementary chorus

[Research index](../../../Research.md) · [Copper Air 80](../../copper_air.zig)

Can opposite delay sweeps widen the image while keeping bass centered and avoiding level changes when summed to mono?

## Setup

Choose `MODE` Float, `SPEED` 100, `DEPTH` 55, `WIDTH` 110, `BASS HZ` 140 and `NOISE` 0. Feed identical noise to both inputs. Compare `CROSS` 0 and 60 at `MIX` 40.

## Measure

Compute mid $(L+R)/2$ and side $(L-R)/2$ RMS below 100 Hz and above 1 kHz. Compare mono levels with bypass. Then vary `COMPAND` from 0 to 70 with two input levels to check whether stereo balance changes as the shared detector reacts.
