# Cut Bloom 80

[80s FX](../README.md) · [Rack panel](../../../../Docs/EffectPanels.md#cut_bloom80) · [Zig source](cut_bloom.zig) · [Converter study](Words.md)

Give each drum hit its own short reflection pattern. A second hit can sound while the first is still ringing. **Gate** has no threshold or retrigger. Both reverse shapes play the source forward and build the reflected sound toward the end of the window. To capture the result and play it backward, put [Canal Loop 80](CanalLoop.md) after Cut Bloom, switch from **Delay** to **Loop** and turn on **REVERSE**.

## Try it on a snare

Set **SHAPE** to Gate, **PRE MS** to 18, **LENGTH MS** to 280, **CONTOUR** to 100 and **MIX** to 30. Start with **ATTACK MS** at 4, **PLATEAU** at 90 and **RELEASE MS** at 24. Shorten the release for a sharper cutoff. Lower the plateau to make the room lose energy as it holds.

For a stereo swell, switch to **Reverse**, raise **IMAGE** to 100 and listen to the two channels separately. The left has a denser field and the right has more distinct arrivals. **Reverse 2** swaps those roles and pushes the buildup later. With **SYNC** at 1/8, the reflection window lasts 250 ms at 120 BPM. The pre-delay is extra.

## Shape and time

| SHAPE | Reflection envelope |
| --- | --- |
| Gate | Rapid exponential buildup, a sustained plateau and a raised-cosine release. |
| Reverse | Quadratic swell with a denser left channel. |
| Bloom | Rounded rise and fall around the middle of the main envelope. |
| Decay | Strong early reflections that fall away quickly. |
| Ambience | A denser minimum tap pattern, a short early peak and a quieter bed. Try 100–180 ms for a small space. |
| Reverse 2 | A steeper fourth-power swell with more late arrivals and a denser right channel. |

- **CONTOUR** blends from flat tap levels at 0 to the full shape at 100. **ATTACK MS** controls initial buildup. **PLATEAU** sets the slope of Gate’s sustained section, with an even hold at 100.
- **RELEASE MS** reserves up to 70% of the window for the final fade. At 0 the envelope ends abruptly. The attack fits within the remaining time. Bloom and Decay already reach zero at the release boundary.
- **PRE MS** adds 0–140 ms before the reflection window. **SYNC** follows the song tempo for sixteenth, triplet eighth, eighth, dotted eighth, quarter and half notes. Free uses **LENGTH MS**. Both timing modes stay within 60–1,200 ms. Timing changes glide, and sync never retriggers a gate.
- **Shape CV** emphasizes late reflections with positive values and early reflections with negative values. **CV AMT** sets depth and polarity.

## Texture and stereo

**DENSITY** brings more taps into the same time span. **DIFFUSION** turns each tap into a cluster of quieter arrivals. **IMAGE** separates the channels’ tap positions, polarities and moving level contours. At zero both sides use matching patterns. **SKEW** shifts the stereo motion through the response and biases the two reverse swells. **WIDTH** adjusts the final stereo spread.

**DRIVE** rounds peaks before the input converter. **TONE** rolls off wet treble. **WORD** selects the [converter and arithmetic model](Words.md). Float uses floating-point audio throughout. Range 12 models a gain-ranging input with a 12-bit mantissa. Fixed 28 adds 16-bit delay writes and saturating 28-bit reflection accumulation. These are experimental approximations.

## How the reflection field works

The engine distributes 32 stereo taps over a finite window and normalizes their energy separately per channel. Five short feed-forward stages generate up to 32 paths per tap, or 1,024 arrivals per channel before coincidences. The longest scatter path takes about 9.8 ms, reserved inside the window. A final low-pass filter can ring briefly past its end. The response uses no recursive reverb tank or input level detector.

The model is an independent design informed by the supplied notes. The impulse tests in [cut_bloom.zig](cut_bloom.zig) cover the six shapes, stereo asymmetry, tempo divisions, overlapping strikes and all three word modes.
