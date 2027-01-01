# R Series · six mono racks

![System 100 Wire in the rack](../Preview/R-Series.png)

[Open the System 100 patch alone](System%20100%20Wire.symbiosis) or try all six below.

[Open R Series](../Open%20R%20Series.command) in the main Symbiosis app. The project selects **System 100 Wire**. Click a track and play a MIDI keyboard or press **M**. Overlap keys to hear legato glide. Hold a key and move the wheel for pulse width, then add pressure to brighten the filter. The six clips are empty so you can record your own part.

To use just one sound, search **Instruments** for the patch name on a MIDI track. For a custom patch, add **R Series VCO** and **R Series VCF** from **Modules → Vintage circuits**. Both have a **Model** selector. Set them independently, preferably between notes. Changing filter families clears the stored capacitor voltages and may click on sustained audio.

| Track | Instrument | Start here |
|---|---|---|
| 1 | R System 1 Glass | Turn Color up for five detuned ramps per oscillator. Change Slope from 12 to 24 dB. |
| 2 | R System 100 Wire | Pull mixer B down to hear the first oscillator, then restore the second at −7 cents. |
| 3 | R SH-1 Reed | Sweep Width on the pulse-heavy oscillator. Mixer B adds white noise. |
| 4 | R SH-2 Weight | Play short low notes. The second oscillator is an octave below the first. |
| 5 | R SH-5 Ember | Raise Band Mix and move Band Hz while the ladder envelope decays. |
| 6 | R SH-101 Flick | Change Sub Type from one octave down to the narrow two-octave divider. |

Select **Rack → 3U** for the [hardware-style panels and control layout](Classic%20Panels.md).

## Repatch the modules

**VCO** mixes saw, pulse, triangle and a divided sub. Each has a dedicated jack before Level. Pitch uses one unit per octave and zero at middle C. FM changes the exponential pitch. Cross takes audio for linear frequency modulation. Patch a second oscillator’s Saw to Sync and select Hard or Soft. Color controls ramp curvature and mixer saturation on the vintage models and spread on SYSTEM-1. Age adds slow drift to the vintage oscillators.

**VCF** takes stereo In plus Cutoff, Pitch, Reso and Band CV. Low, High and Band taps can feed different destinations. Out follows Mode and Out dB. Series puts a one-pole high-pass before the resonant low-pass. SYSTEM-1 keeps that high-pass in the low-pass path too. Slope affects SYSTEM-1 only. Band Mix blends the independent band-pass into Low or Series. Tolerance varies capacitance across voice slots.

For a hybrid bass, start with **Weight**, select **SH-101** on oscillator A and **System 100** on the filter, then lower mixer B until the divider is clear. Each module's **CL1** folder contains preset settings. The B suffix identifies the second oscillator of a dual-oscillator patch.

## Model scope and references

The software shares Symbiosis’s band-limited oscillator, nonlinear capacitor solvers, RC envelopes and BA662 amplifier. Component ratios, retrace times, drive and feedback are provisional. The six designs are listening prototypes without hardware calibration. The existing standalone SH-101 remains available.

- [Roland SYSTEM-1](https://www.roland.com/US/products/rc_system-1/) informed the stacked oscillator and high-pass / low-pass design. This prototype implements a subset of the waveform options.
- [Roland SH-2](https://www.roland.com/us/company/press_releases/2014/30023/) and [SH-101 manual](https://cdn.roland.com/assets/media/pdf/SH-101_PlugoutSoftSynth_OM.pdf) informed the oscillator, divider and mixer layouts.
- [Florian Anwander’s filter survey](https://www.florian-anwander.de/roland_filters/) informed the diode family for System 100 and SH-5, and the OTA family for SH-1, SH-2 and SH-101. SH-1 and SH-2 use different parameter sets in the shared OTA solver. SH-5 adds an independent resonant band. System 100 here refers to the 101/102 family.

## Build from the Symbiosis root

```sh
CL1/Tools/zig build install
CL1/Tools/install_presets.sh
CL1/Tools/zig build test-app -- 'R Series'
```

Set `SYMBIOSIS_WRITE_R_SERIES=1` on the test command to regenerate the project. The source files are [r_series.zig](../../src/rack/r_series.zig) and [r_patches.zig](../../src/app/r_patches.zig). All processing runs locally.
