# Romulus1

[Full panel · Romulus1](../../Docs/RackPanels.md#romulus1)

[Open the cabinet](Open%20Romulus1.command) · [Project](Romulus1.symbiosis) · [Strings](Strings.md) · [All instruments](../README.md)

Choose **Instruments → Modular → Romulus1** and switch to **Rack → 3U**. Hold a chord, move the wheel, then press harder. The two filters run in parallel. **Cell → Blend** moves between the four-pole low-pass on A and the state-variable filter on B. Set Mix CV to zero to audition each filter in isolation.

![Wired Romulus1 cabinet](Preview/Romulus1-Rack.png)

[Lower panel detail](Preview/Romulus1.png)

## Three starting points

| Project | Try this |
| --- | --- |
| [Alloy](Variations/Romulus1%20Alloy.symbiosis) | Play low staccato notes. Switch Cell between Linear and Exp to hear how the same envelope shapes the tail. |
| [Aperture](Variations/Romulus1%20Aperture.symbiosis) | Both Ramp modules stop at cycle boundaries. Raise DX on the second Cross for audio-rate modulation of the two filter cutoffs. |
| [Night Bloom](Variations/Romulus1%20Night%20Bloom.symbiosis) | Hold a chord for three seconds. The second contour waits 330 ms before opening the filter. Change AY on the first Cross to reverse the second pulse-width sweep. |

## Patch map

The factory instrument uses four voices. You can patch each of the seven analog module types independently.

| Module | Signal path |
| --- | --- |
| Ramp × 2 | A phase ramp generates a descending saw, pulse, triangle and shaped sine. The four level controls mix the main output. Cycle mode restarts on a rising gate and stops at the end of the current cycle. Free mode keeps oscillating through release. |
| Contour × 2 | Each delayed ADSR has its own gate, velocity scaling and time CV. Times are in milliseconds. The first contour drives Cell. The second changes timbre. |
| Cross × 2 | Each board mixes four CV inputs into two outputs. Every slider is a signed gain in percent. Each column letter names the input and the second letter names its destination. |
| Sum | Mix both oscillators and the first sine tap. Add noise, ring product, soft drive and stereo separation before filtering. |
| Pole | Four nonlinear integrators with implicit resonance feedback. Use Drive to change saturation and Reso to approach self-oscillation. |
| Mode | A state-variable filter with separate low, band and high gains. For a notch, mute Band and set Low and High equally. |
| Cell | Blend the parallel filters into a saturating stereo VCA. Its exponential curve spans an 80 dB control range and reaches zero at zero control. Leave Bias at zero for silence after release. |

**Cross routing**

| Board | A | B | C | D | X | Y |
| --- | --- | --- | --- | --- | --- | --- |
| Upper | Contour 2 | Wheel | Velocity | Pressure | Ramp 1 PWM | Ramp 2 PWM |
| Lower | Contour 2 | Wheel | Pressure | Ramp 2 triangle | Both filter sweeps | Pole resonance and Cell blend |

The upper **DY** control starts at 46. Turn it down to soften how pressure widens the second oscillator’s pulse. These 16 depths use native rack cables. To change a destination, move the output cable. For vibrato, patch an LFO to a Ramp FM input through Cross and keep the gain low. One unit at FM shifts the pitch by one octave.

## Implementation

The [research notes](../../src/rack/devices/romulus1/romulus1.md) informed the [circuit cores](../../src/rack/devices/romulus1/circuits.zig), [per-voice processing](../../src/rack/devices/romulus1/dsp.zig) and [wiring](../../src/rack/devices/romulus1/patches.zig). These are circuit-informed models. Calibration against a measured instrument remains open.

Pole oversamples 2× using two all-pass branches and performs two Newton corrections per internal sample. For the clipped rational saturator f(x) = x(27 + x²)/(27 + 9x²), the solver uses f′(x) = ((9 − x²)/(9 + 3x²))² inside ±3 and zero outside. The filter and its resampler maintain separate state for both channels. A delayed retrigger continues discharging the previous contour until the new attack starts.

The self-oscillation test allows half a second for a small impulse to build at 48 kHz and checks the final 4,000 samples. It checks sustained output and bounded amplitude. It does not measure stopband rejection or hardware accuracy.

### Filter measurements

The [measurement program](../../src/rack/devices/romulus1/bench.zig) injects steady sines and measures the fundamental after 100 ms of settling. The [48 readings](../../src/rack/devices/romulus1/response.csv) cover eight frequencies, two input amplitudes and three sample rates. Pole uses unity drive and zero resonance. Mode uses its low-pass output at Q = 1/√2. Both are set to 1 kHz.

| Input amplitude | Pole at 1 kHz | Mode at 1 kHz |
| --- | --- | --- |
| 0.001 | −12.0412 dB | −3.0103 dB |
| 1.0 | −14.7346 dB | −4.6745 dB |

The small-signal readings match four cascaded one-pole stages and one second-order Butterworth low-pass. The stronger input shows gain compression. These are model measurements before the output amplifier.

Run from the Symbiosis root with Zig 0.17.1.

~~~sh
zig test src/rack/devices/romulus1/bench.zig
zig run src/rack/devices/romulus1/bench.zig | diff - src/rack/devices/romulus1/response.csv
zig build test-app -- Romulus1
~~~
