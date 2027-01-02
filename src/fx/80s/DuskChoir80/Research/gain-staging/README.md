# Gain staging

[Research index](../../../Research.md) · [Dusk Choir 80](../../dusk_choir.zig)

Where does headroom disappear when a bright ensemble feeds a dense ambience?

## Setup

Route Dusk Choir 80 in Rotor mode at `RATE HZ` 0.25, `DEPTH` 40 and `ROOM` 50 into [Cut Bloom 80](../../../CutBloom80/cut_bloom.zig) with `SHAPE` Decay, `LENGTH MS` 420 and `DRIVE` 20. Capture the signal between devices as well as the final return.

## Measure

Send three identical noise bursts at −24, −12 and −6 dBFS. Report peak and RMS changes at each stage. Repeat with 6 dB attenuation between the stages and restore 6 dB after the second processor. Compare transient shape to determine where gain staging matters most.
