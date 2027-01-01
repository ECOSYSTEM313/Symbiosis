# Pluto1 · six mono racks

[Full panel · Pluto1](../../Docs/RackPanels.md#pluto1)

![Pluto1 Wire in the rack](Preview/Pluto1.png)

[Open the Wire patch alone](Variations/Pluto1%20Wire.symbiosis) or try all six below.

[Open Pluto1](Open%20Pluto1.command) in the main Symbiosis app. The project selects **Pluto1 Wire**. Click a track and play a MIDI keyboard or press **M**. Overlap keys to hear legato glide. Hold a key and move the wheel for pulse width, then add pressure to brighten the filter. The six clips are empty so you can record your own part.

To use just one sound, search **Instruments** for the patch name on a MIDI track. For a custom patch, add **Pluto1 VCO** and **Pluto1 VCF** from **Modules → Vintage circuits**. Both have a **Model** selector. Set them independently, preferably between notes. Changing filter families clears the stored capacitor voltages and may click on sustained audio.

| Track | Instrument | Start here |
|---|---|---|
| 1 | Pluto1 Glass | Turn Color up for five detuned ramps per oscillator. Change Slope from 12 to 24 dB. |
| 2 | Pluto1 Wire | Pull mixer B down to hear the first oscillator, then restore the second at −7 cents. |
| 3 | Pluto1 Reed | Sweep Width on the pulse-heavy oscillator. Mixer B adds white noise. |
| 4 | Pluto1 Weight | Play short low notes. The second oscillator is an octave below the first. |
| 5 | Pluto1 Ember | Raise Band Mix and move Band Hz while the ladder envelope decays. |
| 6 | Pluto1 Flick | Change Sub Type from one octave down to the narrow two-octave divider. |

Select **Rack → 3U** for the [custom panels and control layout](../Panels.md).

## Repatch the modules

**VCO** mixes saw, pulse, triangle and a divided sub. Each has a dedicated jack before Level. Pitch uses one unit per octave and zero at middle C. FM changes the exponential pitch. Cross takes audio for linear frequency modulation. Patch a second oscillator’s Saw to Sync and select Hard or Soft. Color controls ramp curvature and mixer saturation on the vintage models and spread on Glass. Age adds slow drift to the vintage oscillators.

**VCF** takes stereo In plus Cutoff, Pitch, Reso and Band CV. Low, High and Band taps can feed different destinations. Out follows Mode and Out dB. Series puts a one-pole high-pass before the resonant low-pass. Glass keeps that high-pass in the low-pass path too. Slope affects Glass only. Band Mix blends the independent band-pass into Low or Series. Tolerance varies capacitance across voice slots.

For a hybrid bass, start with **Weight**, select **Flick** on oscillator A and **Wire** on the filter, then lower mixer B until the divider is clear. Each module's **Rack** folder contains preset settings. The B suffix identifies the second oscillator of a dual-oscillator patch.

## Model scope

These six oscillator and filter settings share band-limited oscillators, nonlinear capacitor solvers, envelope stages and an amplifier. They are behavioral studies. Hardware calibration remains open.

## Build from the Symbiosis root

```sh
zig build install
Rack/install_presets.sh
zig build test-app -- Pluto1
```

Set `SYMBIOSIS_WRITE_PLUTO1=1` on the test command to regenerate the project. The source files are [dsp.zig](../../src/rack/devices/pluto1/dsp.zig) and [patches.zig](../../src/rack/devices/pluto1/patches.zig). All processing runs locally.
