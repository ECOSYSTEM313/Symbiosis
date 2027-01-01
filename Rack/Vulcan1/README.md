# Vulcan1 · a six-voice vector instrument

[Full panel · Vulcan1](../../Docs/RackPanels.md#vulcan1)

[Open Vulcan1](Open%20Vulcan1.command) · [Project](Vulcan1.symbiosis) · [Wired rack](Preview/Vulcan1-Rack.png)

Choose **Instruments → Vulcan1** on a MIDI track or open the project. Press **M** for computer keyboard input. Choose **Rack → 3U** to expose the panels. The starter clip is empty so you can play your own part.

![Vulcan1 with cables hidden for clarity](Preview/Vulcan1.png)

[Listen to the five patches](Preview/Vulcan1-A3.wav). Each plays the same A3 at velocity 100 for three seconds, followed by its release. The starter begins at 0 seconds, Cinder at 10, Sea Glass at 20, Wire Bell at 30 and Fault Line at 40. One gain adjustment applies to the entire comparison.

## Start with one held chord

1. Lower **Motion → Depth** to zero. On **Vector**, move X from left to right with Y at zero. You should hear the twin oscillators give way to a four-operator FM sound.
2. Raise Y. The lower corners contain a changing harmonic spectrum on the left and the sub oscillator on the right. Bring X and Y back near the middle.
3. Set **Motion → Length** to 4, **Cycle** to 7 and **Chance** to 100. Listen for the four timbres repeating against the longer vector sweep. Lower Chance to hold some steps while the sweep keeps moving.
4. Raise the wheel to move Y and scan the harmonic shape. Pressure adds drive to the folder. The eight small bars at the top of each module show the control positions.
5. On **Twin**, compare Series with Band. Reduce **Bloom → Attack** and **Memory** for a sharper strike. Raise **Halo → Width** to spread the chorus taps across the stereo field.

## Four more starting points

| Project | What to try |
| --- | --- |
| [Cinder](Variations/Vulcan1%20Cinder.symbiosis) | Play low, short notes. Raise the high-pass cutoff to clear the sub. |
| [Sea Glass](Variations/Vulcan1%20Sea%20Glass.symbiosis) | Hold a wide voicing. The long attack and random wave order reveal different partials. |
| [Wire Bell](Variations/Vulcan1%20Wire%20Bell.symbiosis) | Strike a single note. Move Phase from Stack to Pair to soften the attack. |
| [Fault Line](Variations/Vulcan1%20Fault%20Line.symbiosis) | A seven-step lane drives a five-step orbit. Pull down Fold Mix to hear the underlying ring tones. |

## Nine independent modules

Each panel exposes eight settings. Drag vertically to adjust a knob. Click the left or right half of a selector to change its value. The factory patch uses Voices plus the nine modules below. All the cables are editable.

| Module | Signal path | Useful alternative |
| --- | --- | --- |
| Motion | Per-note step clock, probability, random glide and orbit. Speed follows tempo. | Patch an external pulse to Clock. Reset restarts the lane. Step outputs the stage index divided by seven. |
| Core | Two detuned ramps, pulse width modulation, drift and a sine sub. | Route Pulse into Fold Ring for a stronger rhythm. |
| Phase | Four sine operators with a feedback path and Pair, Stack and Ring routing. | Feed audio into Mod or patch an envelope into Index. |
| Wave | A bank of up to 16 harmonics morphs between four settings. Steps above four wrap back through the shapes. | Route Position to another control so it follows the smoothed morph. |
| Vector | X and Y blend A, B, C and D. The Ring output multiplies the upper and lower blends. | Set X CV and Y CV to zero for manual blending. |
| Fold | Biased triangle folding, ring multiplication and a tone filter. A follower measures the input level. | Connect external audio and use Gate to trigger another envelope. |
| Twin | Resonant high-pass and low-pass stages with pitch tracking. Band taps the second stage's band-pass signal. | Take High and Low to separate mixer channels. |
| Bloom | Velocity-sensitive envelope with optical smoothing and linked brightness. | Patch Env to Phase Index for a percussive FM attack. |
| Halo | Modulated stereo delay with interpolated taps and damped cross-feedback. | Use Wet on a return and set the direct path independently. |

## Design and verification

The original panels use graphite with color-coded controls. The synthesis draws on the [dual-filter approach](https://www.korg.com/us/products/synthesizers/ms_20mini/), [folding, random control and low-pass gates](https://www.korg.com/us/products/dj/volca_modular/) and [independent sequencing lanes](https://www.korg.com/us/products/synthesizers/wavestate/). The oscillator bank generates its tones mathematically. There are no factory samples, imported firmware, GPU dependencies or in-app training.

The FM and folding stages can produce aliasing at high notes or extreme drive. Reduce Index, Feedback or Drive if the upper register gets brittle. A tempo change adjusts the running clock. Each gate starts its own sequence, so notes played at different times can be out of phase.

[Native DSP](../../src/rack/devices/vulcan1/dsp.zig) · [Factory wiring](../../src/rack/devices/vulcan1/patches.zig) · [Panel drawing](../../src/rack/devices/vulcan1/panel.zig) · [Tests](../../src/rack/devices/cabinet_tests.zig)

Build with `zig build install` in the Symbiosis repository. Run `zig build test-app -- Vulcan1` for the instrument checks.
