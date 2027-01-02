# Ducking recovery

[Research index](../../../Research.md) · [Horizon T14](../../horizon80.zig)

How quickly should a repeat return to the foreground when the input stops?

## Setup

Set `MODE` Duck Echo, `SYNC` Off, `TIME MS` 300, `FEEDBACK` 50 and `MOD DEPTH` 0. Send a one-second 500 Hz tone burst followed by two seconds of silence. Record takes at `DUCK` 0 and 75.

## Measure

Divide the wet RMS of the ducked take by the baseline in matching 10 ms windows. Ignore windows where the baseline falls below the noise floor. Report attenuation during the tone and the first sustained return to within 1 dB of baseline after cutoff.
