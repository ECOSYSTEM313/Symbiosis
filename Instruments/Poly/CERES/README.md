# CERES 01

[Full panel · CERES 01](../../../Docs/PolyPanels.md#ceres-01)

[Open Glass](Open%20CERES.command) · [Compact](Panel.png) · [Expanded editor](Expanded.png) · [Poly hub](../README.md)

Open **Instruments → Poly → Pad → CERES Glass**. Hold a chord, select Osc and sweep Blend. At zero you hear the digital timing path. At 100 you hear the triangle-core path. Raise VCF FM and move back toward the middle for a sharper edge over a stable foundation.

Click **Expand** in Devices for all 48 controls and the playable keyboard. **Esc** returns to the strip.

![Expanded CERES panel](Expanded.png)

## Sound bank

| Program | Play it |
| --- | --- |
| [Glass](Sounds/CERES%20Glass.symbiosis) | Layered pad with a long filter attack |
| [Film](Sounds/CERES%20Film.symbiosis) | Detuned pairs and a deliberately coarse filter contour |
| [Wire](Sounds/CERES%20Wire.symbiosis) | Solo VCO lead with pressure and audio-rate cutoff modulation |
| [Volt](Sounds/CERES%20Volt.symbiosis) | DCO unison lead with an upper octave |
| [Relay](Sounds/CERES%20Relay.symbiosis) | Descending sixteenths with a short pluck |
| [Lattice](Sounds/CERES%20Lattice.symbiosis) | Bouncing thirty-seconds with smooth envelope movement |
| [Carbon](Sounds/CERES%20Carbon.symbiosis) | Solo bass with a sub oscillator |
| [Ember](Sounds/CERES%20Ember.symbiosis) | Narrow VCO unison bass |

## Voice design

The Akai notes inspired two parallel signal paths. **DCO** uses two curved charging ramps, adjustable pulses and a sub divider. Its diode-style filter compensates for level loss as resonance rises. **VCO** combines a triangle, saw and pulse before a separate OTA-style filter. Tri and VCF FM control that path. Both engines run during Layer blending. Saw1, Pulse1 and Width1 affect both paths. The oscillator-two controls and Sub affect the DCO path.

Under Amp / FX, DAC controls the filter envelope's update rate. Smooth updates every sample. The three stepped modes quantize to eight bits at 600, 1200 or 2400 updates per second, then soften the steps with an RC response. Try Relay at 600 and Smooth with resonance turned up to hear the difference.
