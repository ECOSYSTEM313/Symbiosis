# VIDAR E1

[Full panel · VIDAR E1](../../Docs/RackPanels.md#vidar-e1)

[Open on macOS](Open%20VIDAR%20E1.command) · [Project](VIDAR%20E1.symbiosis) · [Track chain](VIDAR%20E1.symbiosis-chain) · [Folded Halo](Folded%20Halo.premade) · [Folded Ramp](Folded%20Ramp.premade)

![VIDAR E1 fully wired in the rack](Preview/VIDAR%20E1.png)

Load **Instruments → Modular → VIDAR E1**, then **Rack → 3U**. Hold a note through a few cycles. Slope B clocks Steps at the end of each fall. Vector combines the ramp and smoothed random values, so each cycle moves Prism and Halo a little differently. The wheel increases folding and opens Orbit. Pressure adds level.

Below the channel, the first row controls modulation and the second carries audio. Blue sockets carry audio, red sockets carry CV and square surrounds mark outputs. Find the individual panels in **Modules → Vintage circuits** by searching for VIDAR.

## Eight patchable parts

| Module | What it does | Try this |
| --- | --- | --- |
| Prism | Variable sine-to-saw oscillator with linear FM and four individual outputs | Patch Tri into Mirrors instead of Out for smoother folds. |
| Slope | Two independent ramp generators with a shared Rate input | Gate follows the gate, Cycle repeats, Slew follows voltage and Trig makes a one-shot. A uses Gate and B uses Trig for gate or trigger. A and B inputs supply slew targets. EndA and EndB are single-sample pulses. |
| Steps | Sample and hold, staircase quantizer and slew limiter | Without In it samples internal noise. Disconnect Clock to use Rate in tenths of a hertz. Steps at zero bypasses quantization. Hold freezes new samples. |
| Vector | Two bipolar attenuating mixers with offsets, sum and difference | Reverse B to subtract the random voltage from the repeating slope. |
| Mirrors | Three cascaded folding stages with alternating bias and ring modulation | Patch a second oscillator into Carrier. Turn up Ring and compare First and Second with Out. |
| Orbit | Voltage-controlled state-variable filter with edge excitation | Disconnect In and feed Gate to Ping. Raise Q to hear the ring decay. |
| Halo | Six staggered all-pass stages with signed feedback | Feed a slow CV to Sweep. Wet near halfway produces notches against the dry sound. |
| Gate | Envelope-controlled brightness and amplitude | A longer FallA keeps both the tone and its high end alive. |

## Two devices to take apart

- [Folded Halo](Folded%20Halo.premade) wires Mirrors → Orbit → Halo. Patch an audio source into In and a cycling slope into Sweep.
- [Folded Ramp](Folded%20Ramp.premade) wires Faraday Core → VIDAR Mirrors → Faraday Poles. Feed keyboard Pitch to Pitch and connect Out through a gated amplifier. This oscillator runs continuously.

See [making a module](../Workshop.md) to install these, expose different controls and save your own versions.

The supplied Serge notes informed the slopes, fold stages and pingable filter. The circuits use bounded digital transfer functions and mono audio per lane. They have no measured hardware calibration. High drive on high notes can alias.

[Descriptors](../../src/rack/devices/vidar_e1/modules.zig) · [DSP](../../src/rack/devices/vidar_e1/dsp.zig) · [Wiring](../../src/rack/devices/vidar_e1/patch.zig)
