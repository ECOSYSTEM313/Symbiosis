# Stereo width and the mono sum

[Research index](../../../Research.md) · [Velvet Sky 80](../../README.md)

## Setup

Make a stereo test signal with identical channels. Use two seconds of broadband noise at a modest level. Repeat with different left and right inputs. Leave the master at unity with its processing off. Choose Hybrid, CENTER Lock, WIDTH 100, BASS HZ 180 and MIX 100.

## Measure

Save the stereo output before downmixing. For every frame calculate the center error and the change in the side signal.

$$
e_m = ((L_o + R_o) - (L_i + R_i))/2, \qquad
e_s = ((L_o - R_o) - (L_i - R_i))/2
$$

A useful widening effect has nonzero side energy. With Lock engaged the two widening contributions cancel in the center. The native test checks the left-plus-right sum to an absolute tolerance of 0.000002 in all sixteen modes at 44.1 kHz. Compare floating-point samples before limiting, dithering or changing gain.

Switch to Blend. Listen to the movement that remains in the center. For a bass check, compare the RMS of the added side below 100 Hz with BASS HZ at its minimum and again at 260. A bass cut acts on the new side contribution. A stereo recording can still have bass on its original sides.

[See the processor and tests](../../velvet_sky.zig)
