# 70s pedals

[Assemble a board](../README.md) · [Boost701, Fuzz702, Fuzz703 and Drive701](Drive.md) · [Vibe701 and Chorus701](Modulation.md)

## Original pair

[Pedal gallery](../../../../Docs/EffectPanels.md#70s-pedals) · [Fuzz701 source](fuzz701.zig) · [Wah701 source](wah701.zig)

In **Audio effects → Pedalboard → 70s**, drop a pedal onto a track. The silver footswitch toggles the same bypass as the header. The orange lamp means processing is on. Use the triangle to choose a preset.

[Play both on Witch King](../README.md#play-both-pedals) with a dynamic stereo delay. Try **Wah701 → Fuzz701** for a pick-sensitive sweep that drives the distortion. Reverse the order for a stronger resonant peak. Distorted notes often have less variation in level, so lower SENS until the filter moves again.

## Fuzz701

Start with [Velvet Pair](Presets/Velvet%20Pair.symbiosis-preset) and turn down the instrument volume to hear the pick attack clean up. [Starved Stack](Presets/Starved%20Stack.symbiosis-preset) dips under sustained playing. [Twin Clippers](Presets/Twin%20Clippers.symbiosis-preset) has a rounder knee and blends in some clean signal.

| Control | What changes |
| --- | --- |
| CORE | Pair uses unequal collector limits. Triple adds an AC-coupled third stage with opposite clipping asymmetry. Diodes rounds both sides of the waveform. |
| FUZZ | Raises the gain of both input stages. The Fuzz CV jack adds to this setting. |
| BIAS | Shifts the input operating point. Zero centers the first stage. The Pair output still has unequal limits. |
| TONE | Sweeps the output low-pass from 1.125 to 18 kHz, centered at 4.5 kHz. Low sample rates limit its top end. |
| SAG | Sets the amount of battery droop. Zero holds the supply steady. High values let loud attacks pull down the rails and reduce gain until the battery recovers. |
| LEVEL DB | Sets processed output gain from −30 to +6 dB. |

The input coupling corner is 150 Hz. With SAG at zero and FUZZ represented by a fraction `f`, Pair uses `tanh(x × (1 + 40f) + bias) − tanh(bias)`, followed by gain `3 + 6f` and limits of −0.7 and +1. The supply follows the larger collector demand with 9 ms discharge and 190 ms recovery. At full SAG the minimum supply is 34% of nominal. A final DC blocker follows the tone network.

## Wah701

[Amber Bloom](Presets/Amber%20Bloom.symbiosis-preset) follows playing dynamics with a long optical release. [Brass Sweep](Presets/Brass%20Sweep.symbiosis-preset) combines the coil response with a free-running 1.75 Hz sweep. [Downstroke](Presets/Downstroke.symbiosis-preset) closes quickly on accented notes. For a manual treadle, set SWEEP and LFO to zero, then automate BASE HZ or patch the Sweep CV input.

| Control | What changes |
| --- | --- |
| CORE | Opto and OTA each offer band-pass, low-pass and high-pass. Coil has its own band-pass response with a little direct signal. |
| BASE HZ | Sets the lower endpoint from 70 to 2400 Hz before LFO and CV. |
| SENS | Sets how strongly playing dynamics open or close the filter. |
| SWEEP | Sets up to five octaves. Positive settings open on attack. Negative settings start high and sweep down on attack. |
| PEAK | Raises resonance. Large settings emphasize the selected harmonic. |
| LFO | Adds a sine sweep up to one octave either side of the envelope, from 0.01 to 10 Hz. Zero switches it off. |

A 140 Hz high-pass in the detector keeps rumble from steering the sweep. Both channels follow the stronger rectified input, so opposite-polarity audio still triggers it. The fast detector uses 1.3 ms attack and 75 ms release. Opto adds 4 ms illumination and slows the recovery as the photocell goes dark. Coil combines both detectors, an asymmetric transistor stage and a normalized 0.5 H resonator with a saturating current state. OTA follows the fast detector directly. The sweep stops at 65 Hz and the lower of 14 kHz or 43% of the host rate.

## Fuzz701 and Wah701 controls and timing

**CV AMT** scales the incoming control signal and reverses it at negative settings. At full amount a unit input adds the full FUZZ range or raises the wah by three octaves. **MIX** blends processed audio with a time-aligned copy of the input.

Both pedals use behavioral models. The component values and time constants are design choices, with no calibration against measured hardware. Each audio channel keeps its own filter and coupling states. Only the control signals are linked.

[Fourfold processing](four.zig) cascades two stereo half-band interpolators and matching decimators around the nonlinear stages. Their round trip takes 15 + 7.5 host frames. One extra sample at double rate brings this to **23 host frames** for rack delay compensation and the dry mix. That is about 0.48 ms at 48 kHz. All histories have fixed capacity and survive block boundaries.

The inline tests cover the filter response and timing, folded harmonics, battery recovery, detector behavior, control sweeps and stereo isolation. Run them from the repository root with `CL1/Tools/zig build test-fx -- 70s.`.
