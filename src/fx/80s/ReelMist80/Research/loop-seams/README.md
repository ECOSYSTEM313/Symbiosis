# Loop seams and reverse playback

[Research index](../../../Research.md) · [Reel Mist 80](../../reel_mist.zig)

What happens at the loop seam when a held sound changes speed and direction?

## Setup

Use `STATE` Roll, `LENGTH MS` 480, `PLAY` Tape, `PITCH` 0, `TAPS` 0 and `FEEDBACK` 0. Record a short upward sine sweep followed by a click. Switch to Hold before the oldest part leaves the selected region.

## Measure

While held, compare Tape, Reverse and Half. Check the order of the click and sweep, the loop period and the largest sample jump near each wrap. Inject a second click at the input during Hold to test that capture is isolated from new input.
