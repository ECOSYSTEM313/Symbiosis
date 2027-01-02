# Stereo tap distribution

[Research index](../../../Research.md) · [Reel Mist 80](../../reel_mist.zig)

How much spatial spread can two cross-fed read positions provide before an expanded tap network is needed?

## Setup

Use `STATE` Roll, `PLAY` Tape, `PITCH` 0, `LENGTH MS` 320, `WIDTH` 100 and `FEEDBACK` 0. Send a left-only impulse at `TAPS` 0 and 100 in separate passes.

## Measure

Map the time, gain and channel of each peak. Separate cross-channel arrivals from the paired reads used to smooth a wrap. Repeat with `FEEDBACK` 35 and identify the new peaks caused by recirculation. Use the largest empty time intervals to choose candidate locations for additional taps.
