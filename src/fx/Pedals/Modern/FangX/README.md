# Fang X

A stereo high-gain pedal for short muted attacks, sustained leads and heavily clipped textures. Start with the threshold low enough to preserve your quietest intentional note. Raise THRESH until hum stops opening the gate, then adjust REL MS to keep the decay you want.

| Starting sound | CORE | Circuit behavior |
| --- | --- | --- |
| [Iron Thorn](Presets/Iron%20Thorn.symbiosis-preset) | Saw | Two offset clipping stages followed by fixed resonant emphasis at 105 Hz and 1.3 kHz. LOW DB and HIGH DB add to that emphasis. |
| [Rift Valley](Presets/Rift%20Valley.symbiosis-preset) | Scoop | A high-gain amplifier, 180 Hz coupling and a silicon diode pair. Move MID HZ with MID DB below zero to locate the hollow center. |
| [Cold Ember](Presets/Cold%20Ember.symbiosis-preset) | Lead | Two triode-like stages with independent grid charge, an asymmetrically biased third stage and a recovery stage. |
| [Quartz Teeth](Presets/Quartz%20Teeth.symbiosis-preset) | Tight | A 720 Hz pre-emphasis network pushes fast asymmetric clipping for precise low-string attacks. |

## Controls

- **GATE** links the detector across both channels. Off leaves it open. Soft opens in about 2.5 ms and Fast in about 0.5 ms. The detector follows unprocessed input. A lower closing threshold reduces chatter around quiet notes.
- **GAIN** controls the nonlinear stages. **TIGHT** raises a high-pass corner *before* distortion. Add low end back with LOW DB if the attack feels right but the sound is too thin.
- **MID HZ** sweeps from 200 Hz to 5 kHz on every core. **MID DB** cuts or boosts up to 15 dB. **HIGH DB** adjusts the upper resonance and **PRESENCE** shapes the high shelf.
- **VOICE** sets the high-frequency roll-off. Open is 11.5 kHz, Cab is 6.8 kHz and Dark is 3.6 kHz. Cab is a filter voicing. Add a separate cabinet processor if you need a speaker and microphone response.
- **LEVEL DB** sets the wet gain into the soft output stage. **CV AMT** scales modulation at the Gain jack. **MIX** blends with the aligned original signal. That dry path bypasses the gate, so set MIX to 100 to silence a noisy input between notes.

The [processor](fang_x.zig) uses the [fourfold FIR path](../../70s/four.zig) and [nonlinear diode solver](../../70s/drive701.zig). The nonlinear stages and resonant filters run at four times the host rate with fixed-capacity state. The dry tap and reported rack latency are both 23 host frames. These are behavioral circuit models without calibration from measured hardware.

Run `CL1/Tools/zig build test-fx -- "Fang X"` from the repository root to check gate opening, hum rejection and channel isolation.
