# Faraday 1X

[Full panel · Faraday 1X](../../Docs/RackPanels.md#faraday-1x)

[Open on macOS](Open%20Faraday%201X.command) · [Project](Faraday%201X.symbiosis) · [Track chain](Faraday%201X.symbiosis-chain) · [Vowel Ladder module](Vowel%20Ladder.premade)

![Faraday 1X fully wired in the rack](Preview/Faraday%201X.png)

In **Instruments → Modular**, load **Faraday 1X** and switch to **Rack → 3U**. Play a low note. Move the wheel to open the filter and press harder to raise the level. Set **Poles → Slope** to 6 dB and compare the top end with 24 dB. Turn **Vowels → Wet** up slowly to emphasize the moving formants.

## Inside the cabinet

The first row below the channel holds the keyboard and modulation. The next row carries audio from left to right. Amber jacks carry audio and mint jacks carry CV. Square surrounds mark outputs. Under **Modules → Vintage circuits**, search for Faraday to place a single module.

| Module | What it does | Try this |
| --- | --- | --- |
| Core | Exponential pitch, curved reset ramp, pulse, triangle and sine with individual taps | Connect Air Slow to PWM and turn up Pulse while lowering Saw. |
| Air | Three independently tuned LFOs with shared waveform, white noise and three-band pink approximation | Rates are in tenths of a hertz. Disconnect Reset to let the phases drift across notes. |
| Bridge | Three-input saturating mixer with an independent A × B product | Patch a second oscillator to B. Turn up Ring or take the Ring output directly. |
| Poles | Four saturating OTA-style stages with simultaneous slope taps | Patch Twelve to the next device while keeping Out available for another path. |
| Vowels | Three parallel resonators with shared tuning CV | Low, Mid and High tune frequencies. Bass, Body and Air mix bands. Low, Band, High and Notch outputs tap the middle filter. |
| Contour | RC attack, decay, sustain and release | Invert emits 1 − Env. End pulses once when release finishes. Retrig restarts attack while Gate is high. |
| Cell | Velocity and pressure sensitive amplifier with saturation | Use Env for notes. Bias opens the cell continuously, so lower it before testing release. |

## Build a reusable filter

[Vowel Ladder](Vowel%20Ladder.premade) connects Poles Out to Vowels In. Connect an oscillator to In, an envelope to Sweep and an LFO to Shift. Send Out to a gated amplifier. **Open → Panel** lets you add controls, including the individual slope taps. See [making a module](../Workshop.md) for installation and saving.

The supplied Formant notes informed the signal flow. This is a behavioral model using an exponential pitch law and an approximate feedback solution. It omits heater warm-up, measured component spread and transistor-level calibration.

[Descriptors](../../src/rack/devices/faraday1x/modules.zig) · [DSP](../../src/rack/devices/faraday1x/dsp.zig) · [Wiring](../../src/rack/devices/faraday1x/patch.zig)
