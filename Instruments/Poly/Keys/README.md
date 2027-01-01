# Keys

[Full panel · Keys](../../../Docs/PolyPanels.md#keys)

[Open Keys on macOS](Open%20Keys.command) · [Eight projects](Sounds) · [Compact panel](Panel.png) · [Source](../../../src/instruments/poly/keys.zig)

Choose **Instruments → Poly → Keys** for the instrument, or **Poly → Pianos** for a sound. Click **Expand** in Devices. Choose a program along the top and play the keyboard at the bottom. Each project opens with an empty clip for your own performance.

![Keys with all sixty controls](Expanded.png)

## Find a starting sound

| Program | What makes the sound | First edit |
| --- | --- | --- |
| [Grand](Sounds/Keys%20Grand.symbiosis) | A felt hammer excites stretched string modes. Slightly detuned partners ring longer. | Play an octave in the bass and then in the treble. Raise **Unison** to hear more beating. |
| [Upright](Sounds/Keys%20Upright.symbiosis) | A shorter decay, more dispersion and a different cabinet response. | Reduce **Stiff** for cleaner octaves or raise **Body** to emphasize the box. |
| [Tine](Sounds/Keys%20Tine.symbiosis) | A Rhodes-inspired tine and tonebar pass through a biased, saturating magnetic pickup. | Play softly and then firmly. Increase **Bark**, then adjust **Pickup** for a different balance of harmonics. **Trem** pans across the stereo field. |
| [Reed](Sounds/Keys%20Reed.symbiosis) | Wurlitzer-inspired reed, brief pitch sag and nonlinear capacitive pickup. | Change the pickup gap with **Pickup**. Turn down **Trem** to isolate the bite. |
| [Stage](Sounds/Keys%20Stage.symbiosis) | CP-inspired short string pairs, a bright bridge pickup and ensemble. | Change **Pickup** for more or less attack. Lower **Wet** for a dry stage sound. |
| [FM](Sounds/Keys%20FM.symbiosis) | A sustained body and a bright, faster-decaying bell each have a carrier and a modulator. | Keep **Body R** at 1. Try **Bell R** at 7, then 14. Tune the bell in cents with **Fine**. |
| [Combo](Sounds/Keys%20Combo.symbiosis) | A virtual analog piano uses saw, pulse, an octave divider, a decaying brightness contour and a triple ensemble. | Change **Width**, then compare the Ladder and OTA filter settings. |
| [Felt](Sounds/Keys%20Felt.symbiosis) | A soft Grand variation with damped highs and longer release. | Raise **Noise** to hear the mechanism or open **Cutoff** to recover detail. |

## Playing and editing

The program strip recalls all 60 settings. **Engine** changes just the sound generator. Strike another note to hear changes to hardness, strike position, dispersion, decay and damping. In the compact panel choose **Action** for the mechanism and **FM + VA** for oscillator settings. The FM and analog sections light up when their engine is active.

- **Dynamics** controls how velocity changes the mechanism. **Velocity** controls how much velocity changes the final level. Turn Velocity down while adjusting Dynamics to compare tone at similar volumes.
- **Life** sets the natural ring time while you hold a note. **Release** sets the amplifier fade after the gate closes. **Key Off** adds a damped mechanical sound. CC64 holds notes until pedal release.
- **Body FM** and **Bell FM** control modulation depth. **Bell Dec** changes how quickly the bright attack settles. Try turning **Bell Mix** down before adding **Feedback**. The engine tapers modulation near the high-frequency limit.
- **Filter** starts off on Grand. Choose Low, Band, High or Notch for state-variable filtering, or Ladder, OTA or Diode for nonlinear color. **Touch** addresses filter cutoff. Pressure also affects the mechanism and gain. **Rate** sets the shared LFO in tenths of a hertz. The ensemble follows the stereo mix.
- Up to 16 cards are available. Dual pairs two cards per note. Unison stacks the whole budget. The **Unison** tone control changes the string spacing independently of that assignment.

## Design references and limits

The acoustic model uses up to 14 partials plus six extra modes for beating, with a smaller partner contribution in the bass. The normalized frequency ratio for partial n is `n × sqrt((1 + B n²) / (1 + B))`. Changing stiffness B keeps the first mode on pitch. The body uses a compact set of resonances. The physical motivation comes from [Chabassier, Chaigne and Joly on piano coupling](https://researchportal.ip-paris.fr/en/publications/modeling-and-simulation-of-a-grand-piano/).

The electric models use different pickup responses for tine displacement, reed clearance and bridge motion. See [the DAFx electric piano study](https://www.dafx.de/paper-archive/details/W0D0fMDJBUxiacAi_398wg) and [Yamaha's CP design history](https://ca.yamaha.com/en/musical-instruments/keyboards/explore/synth-40th/history/column/cp-series/). The FM engine uses a four-operator design informed by [Yamaha's introduction to modulation](https://yamahasynth.com/learn/synth-programming/fm101-part-three-the-magic-of-modulation/). Combo adapts the divide-down idea from [Traveler 01](../Traveler/README.md) with a separate divider for each voice.

These are original behavioral models. They use no piano samples or factory patches from the reference instruments. The cabinet, pickups and time constants have not been calibrated to measured hardware. Sympathetic vibration between different keys and a full soundboard simulation are outside this version.
