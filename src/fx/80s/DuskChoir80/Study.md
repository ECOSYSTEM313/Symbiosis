# Dusk Choir 80 · Ensemble and converter study

[Panel and settings](README.md) · [Signal path](dusk_choir.zig) · [Listening studies](../Research.md) · [Wet conversion in Glass Nave](../Space80/Conversion.md)

A moving delay changes pitch in proportion to its speed. Increasing **DELAY MS** moves the voices later. It only increases their pitch excursion while the short-delay limit is active. **RATE HZ** and **DEPTH** give more direct control of the pitch movement.

## Calculating pitch travel

For a sinusoid at frequency $f_0$, the delayed phase in radians is $2\pi f_0(t-D(t))$. Differentiating it gives the local playback ratio $r=1-D'(t)$. With delay $D$ and time $t$ in seconds and $D(t)=B+A\sin(2\pi f_m t)$, the extreme ratios are $1\pm 2\pi f_m A$. Convert each ratio to cents with $1200\log_2(r)$. This predicts the travel of one isolated tap under continuous interpolation. The mixed return has several overlapping pitch components.

For example, choose Strings, 17 ms, depth 54%, 0.43 Hz, wander zero and no CV. The second pair travels 1.512 ms either side of its 18.615 ms center. Its maximum delay slope is 0.004085. That gives approximately −7.09 and +7.06 cents. A 440 Hz test tone moves about 1.80 Hz in either direction on this tap. The sign reverses because a lengthening delay plays the source more slowly.

## What the rack actually runs

Four stereo pairs read one shared stereo history. The delay centers in milliseconds are $B_i=B(1+0.095i)$ for $i=0,1,2,3$. The common excursion in milliseconds is

$$A=(\mathrm{DEPTH}/100)\min(0.42B,2.8s)\,\mathrm{clamp}(1+c,0,1.7).$$

Here $c$ is the signed depth CV after attenuation. The implementation smooths base and excursion before applying CV. A 14 Hz control pole softens parameter changes. The [delay reader](../../dsp.zig) interpolates linearly between adjacent samples. Its high-frequency loss depends on fractional position.

| Mode | Spread $s$ | Right offset in cycles | Rate multipliers |
| --- | ---: | ---: | --- |
| Glass | 0.46 | 0.125 | 0.77, 1, 1.31, 1.63 |
| Strings | 1.00 | 0.32 | 0.77, 1, 1.31, 1.63 |
| Cloud | 1.66 | 0.50 | 0.77, 1, 1.31, 1.63 |
| Rotor | 0.65 | 0.25 | 3.7 on every pair |

The starting phases are 0.04, 0.24, 0.46 and 0.74 cycles. **WANDER** bends the rates with a 0.061 Hz triangle. Even and odd pairs bend in opposite directions by up to 30% at maximum. With the knob at zero the phase velocities stay fixed.

The four pairs sum with gain 0.31 per pair. A second path reads the left and right channels at base plus 21 and 32 ms, exchanges the channels, then subtracts 0.65 times the direct-channel taps at base plus 47 and 58 ms. Multiply that path by $0.33\,\mathrm{ROOM}/100$. A one-pole tone filter precedes mid/side width control. **WIDTH** scales the side signal and leaves the mid signal intact. The reflections are feed-forward. A sustained tail needs a second processor.

## Bench protocol

1. At 48 kHz, start fresh with **MIX** 100, **WIDTH** 100, **ROOM**, **WANDER** and **DEPTH** at zero. Feed a left-only pulse at −18 dBFS. Look for arrivals near 17, 18.615, 20.23 and 21.845 ms and check the unused right channel. A fractional tap can spread across two frames before tone filtering.
2. Repeat with **ROOM** 100. The first added right arrival from the left input should be near 38 ms. A later negative left reflection should appear near 64 ms. Compare the difference against the first take.
3. Run the [motion study](Research/ensemble-motion/README.md). Add the test point above and log the second tap alone in a bench build if checking instantaneous pitch. Compare the full mix in mono and stereo. Keep gain fixed and measure the lowest mono level as well as the sideband spread.
4. Repeat at 44.1 and 96 kHz. Report times in milliseconds, the sample rate, peak output, settings and the dry stimulus. The figures above are analytical predictions. No hardware captures were used.

## Separate experiment for clock and converter color

These are proposed bench settings. Dusk Choir currently runs at the host rate.

- Try an input shelf $H(s)=(1+s/(2\pi\,1000))/(1+s/(2\pi\,2511.9))$ and its inverse after reconstruction. The shelf approaches +8 dB. Check inverse cancellation first, then add one source of error at a time.
- Low-pass before a 31.25 kHz sampling clock. Its Nyquist limit is 15.625 kHz. Track acquisition phase at noninteger host-rate ratios. Compare an ideal 16-bit quantizer against a finite-settling comparator using the same filtered input.
- For a held voltage, fit $V(t)=V_0\exp(-t/(RC))$ from repeated captures. Test stereo skew independently by delaying one channel by a fraction of a period. Compare a dual-mono sine with its mono sum.
- Measure level response, residual noise, folded energy, channel phase and impulse timing. Log assumed and fitted constants separately. A converter experiment can reuse the [clocked wet path](../Space80/converter.zig) without changing the ensemble or its preset format.
