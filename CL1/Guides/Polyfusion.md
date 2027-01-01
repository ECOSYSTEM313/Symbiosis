# Polyfusion System 2000

[Open the instrument](../Open%20Polyfusion%202000.command) · [Panel view](../Preview/Polyfusion-Panels.png) · [Cabling](../Preview/Polyfusion-Rack.png) · [A3 test](../Preview/Polyfusion-A3.wav)

Choose **Instruments → Polyfusion 2000** on a MIDI track, open **Rack → 3U**, select the track and play a sustained chord. The starter has four voices and an empty clip. The top row shapes the sound over time. The lower row carries audio. Search for a module number to add individual units. Use the rack zoom controls to see both rows.

## A first patch

Hold a note. Touch **500** on the second 2004 to raise its register by two octaves from 125. The red light follows the selected range. Set **Core** to A-B for a bent ramp with a finite reset time, or D for a Curtis-style oscillator. Increase C on the mixer to bring up the ring product. Listen to the vowels on channel B of the 2010 by turning channel A down.

The 2040 controls the formants and pulse width. Raise Rate from 2400 to 4800 mHz to double the speed. Set a stage to **Skip** to bypass it or **Stop** to hold its value with the gate low. Retrigger Run or pulse Reset to restart. An external Clock advances on rising edges. With all stages skipped the outputs are zero. The sequencer runs independently per voice.

## Modules and signal path

| Unit | Controls and normal connections |
|---|---|
| 2002 Random | White and pink audio plus slow random Infra CV. Pink feeds mixer D. |
| 2004 VCO × 2 | Simultaneous sine, triangle, saw and pulse. A saw and B pulse feed mixer A and B. Lock resets phase on a rising audio zero crossing. |
| 2012 Ring | Two DC-coupled products with adjustable feedthrough. A sine times B triangle feeds mixer C. |
| 2080 Mixer | Four levels feeding a soft saturator. Output splits to both filters. |
| 2020 LPF | Four trapezoidal stages with a nonlinear feedback solve at twice the audio rate. Volt changes cutoff and Res adds to resonance. |
| 2030 Formant | Three parallel band-pass sections with center frequency, Q and level. Sweep moves all centers together. |
| 2040 Stage | Sixteen voltage knobs, stage selectors and indicators. Value drives Sweep, Gate clocks both sample circuits. |
| 2048 Hold | Captures Infra and sequencer Value at each rising edge. A varies resonance and B varies pulse width. Held CV drifts toward zero by up to 1 mV per 80 seconds in model units. |
| 2046 Contour | Two delay/attack/decay/sustain/release envelopes. Gate 2 follows Gate 1 until patched. B waits 65 ms before adding the vowel layer. Hold opens a gate manually. |
| 2010 VCA | Independent levels and CV inputs. A receives the low-pass signal and B the formants. Out sums them. Unpatched CV inputs default to unity. |

**Tuning.** The rack Pitch input takes octaves. The separate Volt input takes 0.1 model volts per octave and adds to Pitch. Connect a keyboard to Pitch only. A full unit at Volt shifts ten octaves. The 250 Hz range with Fine near +79 cents puts the base near middle C. Span sets the frequency knob's total travel to two or ten octaves. Low centers on 0.3 Hz. The oscillator caps frequency at the lower of 25 kHz and 44% of the sample rate.

## References and scope

The archived [2004 specification and panel](https://www.oldtech.com/synth/PolyMVCO.html) documents the six range centers, sensitivity, span and narrow pulse. The [2020](https://www.oldtech.com/synth/PolyMVCLPF.html), [2010](https://www.oldtech.com/synth/PolyMDVCA.html) and [2002](https://www.oldtech.com/synth/PolyMRandom.html) photos informed the dark faceplates, metal caps and dial markings. See the [Series 2000 list](https://www.oldtech.com/synth/PolyModPList1.html) for the original lineup.

This native Zig model uses behavioral approximations. The filter topology, oscillator revisions, voltage mapping outside the 2004 and leakage are design assumptions pending bench measurements. The 3U adaptation keeps host jacks along the bottom and adds controls for simulation parameters. DSP state is preallocated. No data collection or training is involved.

[Circuits](../../src/rack/fusion.zig) · [Panel drawing](../../src/app/ui/fusion.zig) · [Starter wiring](../../src/app/fusion_patch.zig)

Build from the Symbiosis root with `CL1/Tools/zig build install`.
