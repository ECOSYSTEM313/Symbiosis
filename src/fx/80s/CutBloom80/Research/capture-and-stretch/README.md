# Stereo capture and time stretching

[Research index](../../../Research.md) · [Canal Loop 80](../../CanalLoop.md) · [Sampler source](../../canal_loop.zig)

## Trace the stereo echo

Load **Digital Dub** in Canal Loop 80. Set `MIX` 100, `DEPTH` 0 and `CROSS` 100. Send a pulse to the left channel only. Look for the first wet arrival on the left around 375 ms. The right delay is 443 ms, so the first cross-fed return should arrive on the right around 818 ms from the input. Set `CROSS` to 0 and repeat. Check which channel now carries the second echo.

## Capture a sound and separate pitch from duration

Start with a fresh **Canal Loop 80** at `MIX` 100. Set `MODE` Delay, `TIME MS` 600, `FEEDBACK` 0 and `DEPTH` 0. Leave `TRIGGER DB` and `OVERDUB` at 0. Send 300 ms of silence, a 100 ms burst at 440 Hz and 200 ms of silence. Automate the switch to Loop at the end of that window. This captures the preceding input, including the silence around the burst. Keep `START` 0 and `END` 100. Use the same capture timing for each pass.

| MODE | PITCH | DURATION | What to check |
| --- | --- | --- | --- |
| Loop | 0 | 100 | Measure the spacing between attacks and locate the 440 Hz peak. |
| Loop | +12 | 100 | Look for an octave rise and a 300 ms loop period. |
| Stretch | +12 | 100 | Check whether the octave rise keeps the original attack spacing. |
| Stretch | 0 | 150 | Check for a roughly 900 ms interval at the original pitch. Listen for smeared attacks. |

Use three or more repeats for each interval estimate. Repeat with `REVERSE` on. A short attack followed by a fade makes the playback direction easier to identify.

## Capture a shaped reflection

Put [Cut Bloom 80](../../README.md) **before** Canal Loop 80. Set `SHAPE` Gate, `SYNC` Free, `LENGTH MS` 120, `PRE MS` 0 and `MIX` 100. Put the burst early enough in the 600 ms capture to include all the reflections. Compare Reverse on Nonlinear with `REVERSE` on Canal Loop. The first changes the buildup of the reflections. The second reads the captured sound backward.

For a rolling-buffer comparison, substitute [Reel Mist 80](../../../ReelMist80/reel_mist.zig) for Canal Loop. Set `PLAY` Tape, `TAPS` 0, `FEEDBACK` 0 and `LENGTH MS` 600, then engage `STATE` Hold after the burst. Compare `PITCH` 0 and +12.
