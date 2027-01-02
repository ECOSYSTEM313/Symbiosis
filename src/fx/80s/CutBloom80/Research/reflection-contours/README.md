# Reflection contours and timing

[Research index](../../../Research.md) · [Cut Bloom 80](../../README.md) · [Reflection engine](../../cut_bloom.zig)

## Gate and reverse contours

Use one pulse at `MIX` 100. Set `SYNC` Free, `LENGTH MS` 350, `PRE MS` 15, `DENSITY` 90 and `CONTOUR` 100. Compare `SHAPE` Gate, Reverse and Reverse 2. Keep `TONE`, `IMAGE` and `WIDTH` fixed. Reverse shapes the arrival levels while the input plays forward. Use [Canal Loop 80](../../CanalLoop.md) for actual backward playback.

1. Sum stereo energy in 10 ms bins starting after predelay. Mark the loudest bin, the share of energy in the final quarter and any signal 30 ms beyond the window. Repeat at `CONTOUR` 25.
2. In Gate, compare `RELEASE MS` 15 and 95. Repeat with two strikes 100 ms apart. Listen for the first reflection cloud continuing under the second hit.
3. Keep the tempo at 120 BPM and choose `SYNC` 1/8. Check the 250 ms window against Free with `LENGTH MS` 250, holding predelay constant. Change the tempo to 100 BPM and check for 300 ms in sync.

For a stereo comparison, load **Reverse Factory** at 120 BPM and reset `MIX` to 100. Its quarter-note sync gives a 500 ms window. Compare the left and right energy curves with `IMAGE` at 0 and 100, then change `SKEW` with `IMAGE` still at 100. Reverse 2 clusters more taps toward the end and thins out the left side. Reverse thins out the right.

## Isolate the arithmetic

Use one saved noise burst at two levels, −12 and −48 dBFS peak. Compare `WORD` Float, Range 12 and Fixed 28 on fresh instances. Subtract each aligned return from Float at the same input level before doing any listening normalization.

[Range 12](../../words.zig) models four input gain ranges, finite settling and a 12-bit mantissa. Fixed 28 adds 16-bit delay-write quantization and saturating 28-bit reflection sums. Compare Range 12 directly with Fixed 28 to isolate the extra arithmetic. These formats and component constants are native modeling choices.
