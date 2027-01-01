# Digitalis X

[Full panel · Digitalis X](../../Docs/RackPanels.md#digitalis-x)

[Open on macOS](Open%20Digitalis%20X.command) · [Project](Digitalis%20X.symbiosis) · [Track chain](Digitalis%20X.symbiosis-chain) · [Iris Stack panel](Iris%20Stack.premade)

![Digitalis X cabinet](Preview/Digitalis%20X.png)

Load **Instruments → Modular → Digitalis X** and choose **Rack → 3U**. The starter uses one keyboard voice. Search **Modules → Vintage circuits** for individual panels.

Hold a key and sweep **Tune** on the second Apex. Compare Free, Soft and Hard sync. In Hard the first oscillator restarts the second at each wrap. In Soft it pulls the phase toward the nearest boundary. Turn down A and C on Alloy to hear the synchronized saw by itself. Use the mod wheel to brighten the result.

| Panel | Patch notes |
| --- | --- |
| Apex | Triangle, saw, pulse and sine share a phase accumulator. Cycle sends a pulse at each wrap. Sync accepts that pulse, PWM takes bipolar CV and FM takes audio. |
| Rotor | Sine and cosine outputs move pulse width and oscillator balance a quarter-cycle apart. Rate is in tenths of a hertz. Tri controls Product. |
| Arc | Gate starts the ADSR. Trig can repeat the attack while the key is down. End pulses after release. |
| Alloy | A, B and C are audio inputs. Balance steers A against B. Ring is the A × B product. |
| Iris | Four saturating stages with feedback derived from the second and fourth taps. Each slope has a separate output. |
| Product | Lin opens the gain cell. Exp scales that gain exponentially. Even strong Exp modulation leaves the output silent when Lin and Bias are zero. |

**Iris Stack** connects Alloy to Iris. Patch two oscillators into A and B, a slow CV into Balance and an envelope into Env. Follow Out with a gated amplifier.

The Digisound notes informed the phase relationships, band feedback and gain law. Sync resets are sample-aligned. High slave pitches and hard resets can alias.

This is a behavioral model without hardware calibration. Audio is mono per lane. Pitch follows one octave per unit around middle C. [Build a device](../Workshop.md) explains how to expose controls and keep a custom panel.

[Modules](../../src/rack/devices/digitalis_x/modules.zig) · [DSP](../../src/rack/devices/digitalis_x/dsp.zig) · [Patch](../../src/rack/devices/digitalis_x/patch.zig)
