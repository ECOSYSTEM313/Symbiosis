# Spiral D2

[Pedals](../../README.md) · [Native DSP and tests](spiral_d2.zig)

Spiral D2 runs two stereo delays. Each has its own clock, processing type, feedback, tone and pitch movement. To hear the routing clearly, start with [Echo Lace](Presets/Echo%20Lace.symbiosis-preset), play one short note and turn **BALANCE** from A to B as it decays. The cross-feedback keeps running while you listen to either side.

## Factory settings

| Preset | Signal path | What to try |
| --- | --- | --- |
| [Polar Stair](Presets/Polar%20Stair.symbiosis-preset) | Tape into Prism | Let a slow chord decay. Turn SHIFT from +12 to +7 and raise SMEAR to soften the octave steps. |
| [Bronze Wheel](Presets/Bronze%20Wheel.symbiosis-preset) | Disc beside Bucket | A 310 ms rotating pattern plays against a darker 465 ms echo. Raise A MOTION to bend the first three heads against the fourth. |
| [Echo Lace](Presets/Echo%20Lace.symbiosis-preset) | Pattern and Clean in Ping Pong | Play a centered sound. A scatters the first echoes on the left. B answers on the right an eighth note later. |
| [Ribbon Return](Presets/Ribbon%20Return.symbiosis-preset) | Reverse into Tape | Play short staccato sounds and move BALANCE toward B for a softer forward echo of the reversed phrase. |
| [Radio Tide](Presets/Radio%20Tide.symbiosis-preset) | Crush left, Disc right | Send a centered signal. Raise A MOTION to hear the left channel lose resolution. |
| [Twin Lanterns](Presets/Twin%20Lanterns.symbiosis-preset) | Clean beside Prism | A short triplet plays over a lower octave. Connect a separate rhythm track to **Key** to open the repeats between beats. |

## Routes and level

| ROUTE | Connections | At BALANCE 50 |
| --- | --- | --- |
| Parallel | A and B receive the stereo input and feed themselves. | The output averages both returns. |
| Series | A receives the input. B receives A’s processed output. Both have their own feedback loops. | Hear A’s first return plus the later A → B echoes. At 100 only the cascade is audible. |
| Split | A takes the left input. B takes the right input. | Each side returns at unity. Turning to one end raises that side by 6 dB and mutes the other. |
| Ping Pong | A receives mid on the left and side on the right. A FEED crosses into B and B FEED crosses back into A. | A centered sound starts on the left, then alternates. The stereo difference starts on the right. |

**BALANCE** changes the return levels after the delay loops. A unit signal at the **Balance** jack moves through the full range with **CV AMT** at 100. Negative amounts reverse the movement. **MIX** blends the final return with the direct stereo input. Use 100 on a send.

**DUCK** lowers both audible returns while a key signal is present. Without a cable the input acts as the key. A linked detector follows the stronger channel with 4 ms attack and 220 ms release. At full DUCK and a sustained key above one third of full scale, 6% of the return remains. The memories continue to collect repeats while the key is active.

## Times, tone and hold

Each side has five controls alongside its CORE selector.

- **SYNC** chooses a musical division from 1/32 through 1/2. A dot means dotted and T means triplet. Each side follows the song tempo independently.
- **MS** sets 10–2000 ms when that side’s SYNC is Off. At 120 BPM a dotted eighth lasts 375 ms and a quarter lasts 500 ms. At extreme tempos the same 10–2000 ms limits apply.
- **FEED** runs from 0 to 99% feedback. **100 captures a loop** on that side. Set it after playing, since an empty line holds silence. Lower the control to resume input and follow pending time changes.
- **TONE** moves the two-pole low-pass in the return loop from 450 Hz to about 19 kHz, limited to 43% of the sample rate. A 32 Hz high-pass and soft saturation keep very low frequencies and repeated peaks under control.
- **MOTION** adds independent slow sweeps at 0.43 and 0.71 Hz with a smaller flutter component. Left and right use different phases. At zero, Clean gives a fixed tap.

When FEED reaches 100, the line latches the current period to the nearest whole frame. A 12 ms transition closes the input, then each sample is copied exactly one period later. The machine, movement and diffusion continue to shape playback. The stored loop bypasses the feedback filters during hold. The two engines can be held and released separately.

## Delay types

| CORE | Processing |
| --- | --- |
| Clean | One stereo tap with four-point interpolation. |
| Tape | A rounded high end and asymmetric soft saturation on every pass. |
| Bucket | Level compression and a low-pass that darkens as the clock slows. |
| Prism | Two overlapping pitch grains and a quieter unshifted tap. The shifted signal feeds the next repeat. |
| Reverse | Overlapping backward reads fade across splice boundaries. The reverse window grows with the delay up to 380 ms. |
| Disc | Four moving taps at 31%, 58%, 83% and 100% of the time, with a 4.3 kHz upper corner. |
| Crush | Sample hold and quantization followed by a narrow low-pass. MOTION lowers the sample clock from 14.5 to 3.5 kHz and coarsens the steps. |
| Pattern | Four weighted taps at 3/8, 2/3, 3/4 and the full time. The final tap remains on the grid. |

**SHIFT** sets the Prism interval in semitones from −12 to +12. If both engines use Prism they share the interval. **SMEAR** blends each return with its own four-stage all-pass network before feedback. High settings spread transients over successive repeats.

## Engineering notes

The [implementation](spiral_d2.zig) reads both engines before writing either. This lets the cross-feedback use the same sample clock in both directions. A tap of age N reads index N−1 because the newest available frame is one sample old. Processing adds no fixed latency to the direct path. Delay times and the grain spread are part of the effect.

For a read-speed ratio $r$, the grain age advances by $1-r$ samples per frame. Reverse uses $r=-1$. Prism uses $r=2^{\mathrm{SHIFT}/12}$. Two Hann weights separated by half a cycle add to one, hiding the discontinuity when a head wraps. Very short settings shorten the grains, which can add sidebands.

The two main stereo rings and eight diffuser rings allocate once at initialization. At 48 kHz the two main rings together use 2 MiB. There are no allocations in the sample loop. A 12 ms crossfade handles timing, core and pitch changes. At most two read configurations are active per engine. During a fade the most recent new target waits for the transition to finish. Controls and route changes use a separate 3 ms smoothing time.

Run `CL1/Tools/zig build test-fx -- "Spiral D2"` from the repository root. Tests cover impulse timing, stereo routing, tempo changes, key ducking, balance CV, held-loop identity, reverse direction, octave shift, stress across sample rates and cleanup after partial allocation failures. The tape, bucket and rotating-head responses are behavioral models. Hardware calibration remains open.
