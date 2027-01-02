# Ensemble motion

[Research index](../../../Research.md) · [Dusk Choir 80](../../dusk_choir.zig)

How much stereo detuning can an ensemble produce before a plain sustained tone starts to waver too far?

## Setup

Use `MODE` Strings, `DELAY MS` 17, `RATE HZ` 0.43, `ROOM` 0 and `WANDER` 0. Feed a 440 Hz sine to both channels. Record 15 seconds each with `DEPTH` 20, 50 and 80.

## Measure

Measure the spread of spectral sidebands around the carrier and the minimum level after mono summing. Repeat the preferred setting at `WANDER` 40 for 40 seconds and listen for recurring dips. Reserve separate tests for pitch-shift and freeze stages.
