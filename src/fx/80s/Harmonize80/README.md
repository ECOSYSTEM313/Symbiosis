# Harmonize 80

Find **Harmonize 80** under **Audio effects → 80s FX**. Insert it on a stereo track for widening, pitched echoes or backward grains. The dry signal stays at its original timing. On a parallel send, set **MIX** to 100% and use the return fader for level.

Start with **Micro** and play a sustained note. Bring **FINE L** and **FINE R** closer together for slower beating. Check the result with **WIDTH** at zero to hear the wet signal in mono.

## Starting points

These are settings to dial in by hand. Delay and window values are milliseconds. For exact intervals, set both fine controls and **DEPTH** to zero.

| Sound | Mode | L / R semitones | L / R cents | L / R delay | Window | Feedback / Cross | Mix |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Narrow double | Micro | Ignored | −5 / +7 | 5 / 11 | 24 | 6 / 15 | 22 |
| Fifth and octave | Parallel | +7 / +12 | 0 / 0 | 8 / 24 | 72 | 0 / 0 | 28 |
| Backward percussion | Reverse | 0 / −12 | 0 / 0 | 25 / 90 | 150 | 28 / 70 | 38 |
| Rising returns | Cascade | +7 / +5 | 0 / 0 | 90 / 150 | 96 | 45 / 100 | 24 |

## Routing

- **Micro** uses cents, modulation and the Shift CV input. The coarse controls keep their settings for the other modes.
- **Parallel** shifts left and right independently. Feed the same signal to both inputs to hear two intervals of a mono source.
- **Reverse** reads overlapping grains backward on each channel. At unity pitch the duration of one pass is half the window.
- **Cascade** sums the input to mono, plays the first shifter on the left, then feeds that voice into the right shifter. The second interval adds to the first. At **CROSS** 0 the left voice returns to the loop. At 100 the right voice returns, so each repeat traverses both shifters. An out-of-phase stereo source can cancel at the input to this mode.

## Controls

| Control | Range and effect |
| --- | --- |
| SHIFT L / R | −24 to +24 semitones per voice |
| FINE L / R | −100 to +100 cents per voice |
| DELAY L / R | 0–750 ms minimum tap delay, with two samples of interpolation clearance at zero |
| WINDOW | 12–160 ms of additional delay travel. Longer windows space out the splices and soften the timing of a shifted attack |
| FEEDBACK / CROSS | Up to 95% return level. Cross blends direct and opposite-channel returns in the stereo modes |
| TONE | 300–20,000 Hz wet low-pass, fully open at the top. Each repeat passes through it again |
| WIDTH | 0% mono, 100% original stereo, 150% expanded side level. Changes only the output |
| RATE / DEPTH | 0.01–8 Hz sine motion, 0–100 cents, opposite directions on the two channels |
| COLOR / DRIVE | Clean adds soft limiting as drive increases. Digital truncates to signed 16-bit steps. Analog rounds peaks and rolls off highs. Higher drive lowers the clipping threshold |
| Shift CV / CV AMT | One octave per unit at 100% CV amount. Negative amounts invert the modulation. The sum of tuning, CV and LFO is limited to ±2 octaves per voice |
| MIX | Dry to wet, initially 32% |

## DSP and limits

The implementation uses a continuous stereo ring buffer, cubic interpolation and two read heads per channel. For a ratio `r` and window length `W` in samples, delay phase advances by `(1 − r) / W` per frame, or `(1 + r) / W` in reverse. The heads are half a cycle apart. Complementary Hann weights fade each head to zero at its splice. At unison without modulation a single tap avoids stationary two-tap comb filtering.

Changing delay or window crossfades independently moving readers over 15 ms. During a fade the most recent request is kept for the next transition. Pitch modulation updates every eight samples. An independent six-pole low-pass on each write channel reduces aliasing when pitching up. Material already buffered retains its previous bandwidth. DC removal and soft limiting act on the return path. The only delay allocation occurs at initialization.

The effect shifts by fixed intervals. It does not detect a key or preserve vocal formants. Large shifts and short windows may make the splice rhythm audible. The converter colors are design choices inspired by the supplied research. There is no original firmware, preset data or hardware calibration.

## Verification

From the Symbiosis root run `CL1/Tools/zig build test-fx`. The focused tests in [harmonize.zig](harmonize.zig) check cents and octave movement, CV polarity, cascaded transposition, reverse direction, feedback decay, folded high-frequency energy, retiming, coloration and automated changes at multiple sample rates.
