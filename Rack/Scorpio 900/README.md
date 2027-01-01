# Scorpio 900

[Full panel · Scorpio 900](../../Docs/RackPanels.md#scorpio-900)

[Open on macOS](Open%20Scorpio%20900.command) · [Project](Scorpio%20900.symbiosis) · [Track chain](Scorpio%20900.symbiosis-chain) · [Stellar Cross panel](Stellar%20Cross.premade)

![Scorpio 900 cabinet](Preview/Scorpio%20900.png)

Load **Instruments → Modular → Scorpio 900** and choose **Rack → 3U**. The starter uses one keyboard voice. Search **Modules → Vintage circuits** for individual panels.

Hold a note and turn **Compass → Wet** up to hear the sample-and-hold moving the notch. Change **Tides → RateB** to set the clock, then reduce **Amber → Leak** to hear the held value fade sooner. For metallic intervals, turn down X and Y on Cross and retune the lower-row Helix.

| Panel | Patch notes |
| --- | --- |
| Helix | Two instances in the cabinet. Purity and Sym reshape triangle into a rounded sine. The upper oscillator supplies saw and the lower supplies sine. Patch Pulse instead of Saw to hear the prewired PWM. |
| Tides | RateA drives triangle and pulse. RateB drives saw and a wrap clock. Both rates are in tenths of a hertz. |
| Amber | Samples on rising Clock edges. In replaces the internal noise source. Leak is the decay time constant in milliseconds. Slew smooths the output separately. |
| Bow | The RC envelope opens both gain paths and sweeps Ember. |
| Cross | A four-quadrant multiplier with direct X and Y levels, a noise input and a separate XY output. |
| Ember | Two-pole OTA-style filter with input and output bandwidth limits. The wheel sweeps cutoff. |
| Compass | A second filter with independent low, band, high and notch outputs. Sweep takes Amber Hold. |
| Twin | Linear and exponential gain paths add in parallel. Each has its own CV input, level control and output tap. |

**Stellar Cross** connects Cross to Compass. Use two Helix oscillators for X and Y. Patch a clocked Amber into Sweep. Follow Out with Twin and drive its Lin and Exp inputs with different contours.

The supplied Aries notes inspired these circuits. The rack represents nominal ten-volt signals in normalized units. This software has no calibrated hardware voltage output.

This is a behavioral model without hardware calibration. Audio is mono per lane. Pitch follows one octave per unit around middle C. [Build a device](../Workshop.md) explains how to expose controls and keep a custom panel.

[Modules](../../src/rack/devices/scorpio900/modules.zig) · [DSP](../../src/rack/devices/scorpio900/dsp.zig) · [Patch](../../src/rack/devices/scorpio900/patch.zig)
