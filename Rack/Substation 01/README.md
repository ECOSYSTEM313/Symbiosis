# Substation 01

[Full panel · Substation 01](../../Docs/RackPanels.md#substation-01)

[Open on macOS](Open%20Substation%2001.command) · [Project](Substation%2001.symbiosis) · [Track chain](Substation%2001.symbiosis-chain) · [Copper Sub panel](Copper%20Sub.premade)

![Substation 01 cabinet](Preview/Substation%2001.png)

Load **Instruments → Modular → Substation 01** and choose **Rack → 3U**. The starter uses one keyboard voice. Search **Modules → Vintage circuits** for individual panels.

Start on a low note and turn down Saw and Pulse on **Rail**. The remaining pitched sound is a divider running one octave below Ramp. Bring the saw back and raise **Weight → Reso**. Compare Bass at zero and 70 in LP mode. Increase Glide and play alternating notes for sliding bass.

| Panel | Patch notes |
| --- | --- |
| Ramp | One exponential oscillator with a curved ramp, variable pulse, divide-by-two sub and triangle. Glide smooths pitch in octaves. Cycle marks each wrap. |
| Motor | Triangle, square, white noise and a blend toward pink noise. Rate is in tenths of a hertz. Color affects the Pink jack. |
| Strike | A short RC contour drives Weight and Valve. Gate starts it. Trig repeats the attack under a held gate. |
| Rail | Four independent levels mix the three pitched taps and noise into a saturating bus. |
| Weight | A two-pole filter with a band feedback path. Bass returns low frequencies as resonance increases. Mode selects the boosted output. The other sockets provide direct taps. |
| Valve | Bias opens the gain cell without a key. Skew offsets the saturation curve. Touch and Velo control level. |

**Copper Sub** connects three Ramp taps to Rail, then Rail to Weight. Feed Voices Pitch to Pitch, a slow LFO to PWM and Strike Env to Env. Connect Out through Valve and cable Strike Env to Valve Env before monitoring.

The later Powertran audit in the supplied notes guided the single oscillator, sub divider and bass compensation. The compensation amount and saturation curve are ear-adjustable design choices.

This is a behavioral model without hardware calibration. Audio is mono per lane. Pitch follows one octave per unit around middle C. [Build a device](../Workshop.md) explains how to expose controls and keep a custom panel.

[Modules](../../src/rack/devices/substation01/modules.zig) · [DSP](../../src/rack/devices/substation01/dsp.zig) · [Patch](../../src/rack/devices/substation01/patch.zig)
