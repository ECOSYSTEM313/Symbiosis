# Fons4 • pin matrix studio

[Full panel · Fons4](../../Docs/RackPanels.md#fons4)

[Open Fons4](Open%20Fons4.command) · [See the 3U panel](Preview/Fons4.png) · [Hear four preset tests](Preview/Fons4-A3.wav)

Choose **Instruments → Modular → Fons4** on a MIDI track. Open **Rack → 3U** and scroll to the second row. Select the track, press **M** to play from your computer keyboard or use your controller. The project starts with an empty clip. **Wide** provides standard controls. Use **3U** to edit the board.

Hold a low note and press harder. The **Press** cable opens the filter by up to two octaves and raises the envelope output by up to 18%. Drag the stick sideways to sweep the filter. Move vertically to vary the spring mix. Double-click to center. For a slow wobble, select **Green** and click **N6**. The triangle from oscillator 3 now moves the cutoff. Turn **FREQ 3** to change the rate. Click N6 again to remove it.

## Read the board

Each row carries a signal. A pin sends it into the column above. Multiple pins in a column add together. Choose **White** for unity, **Green** for 32% or **Red** for inverted unity. Click an occupied hole with another color to replace the pin. **Erase** removes any pin. These color gains are Fons4 conventions. Pins are saved with the device and support undo.

| Rows | Source | Columns | Destination |
|---|---|---|---|
| 1, 2 | Channel returns after tone and level | A, B, C | Channel 1, meter, channel 2 |
| 3, 4 | Oscillator 1 sine/saw and oscillator 2 pulse/triangle | D | Envelope audio input |
| 5, 6 | Oscillator 3 pulse and triangle | E, F | Ring modulator inputs |
| 7 | Colored noise | G, H | Spring and filter inputs |
| 8, 9 | Pitch plus In 1, and In 2 | I, J, K | Oscillator frequencies 1–3 |
| 10 | Filter output | L | Decay time |
| 11, 12 | Trapezoid control and shaped audio | M, N | Spring mix and filter cutoff |
| 13, 14 | Ring and spring returns | O, P | Channel 1 and 2 levels |
| 15, 16 | Stick X and Y | | |

**Origin** sends the keyboard through **I8** and **J8**. Keep INPUT 1 at 100 for octave tracking. FREQ 1–3 are semitone offsets from middle C and FINE 1–3 adjust cents. Pull J8 for a fixed second oscillator. The rack Pitch socket accepts octaves and converts them internally at 0.32 V per octave. In 1 adds directly to this pitch row. For external audio, use In 2 and add H9.

**H3** and **H4** mix the first two oscillators into the filter. **D10** feeds the envelope. **N11** opens the filter with the trapezoid. **A12** and **C12** send shaped audio to both channels. **B12** meters it. **G12** excites the spring, and **A14** and **C14** return its output. Set METER to Control and move B12 to B15 to see bipolar stick motion.

Keep monitoring low when exploring. A direct pin such as A3 bypasses the envelope and can drone after key release. Feedback pins can sustain the sound. BLEED leaks signal to adjacent columns. Restore **Origin** to recover the starting routes.

## Timing and patches

**Gate** sustains until release. **Once** runs ATTACK, ON and DECAY on a rising edge. **Loop** repeats with OFF as the gap. Times are milliseconds. MANUAL Down holds a gate and Up releases it. A pulse at Strike with no gate plays a complete trapezoid. The lamp follows the first voice. The two channel outputs are pre-pan and Out is the stereo mix.

The preview plays the same A3 test note four times. Each example is peak matched for listening.

| Start | Preset | Try this |
|---|---|---|
| 0 s | Origin | Add a green pin at N6 for a gentle filter sweep. |
| 6 s | Shortwave | Sweep the stick horizontally to detune oscillator 2 against oscillator 1 through the ring modulator. |
| 12 s | Glass Tide | Raise FREQ 3 to accelerate the shifting stereo image. |
| 18 s | Relay | Change CYCLE from Once to Loop and shorten OFF. Return to Gate to stop. |

## Design and limits

The [historical panel photograph](https://commons.wikimedia.org/wiki/File:EMS_VCS_3.jpg) informed the dial groups, wood frame and meter. The [Mk II pinboard photograph](https://commons.wikimedia.org/wiki/File:EMS_VCS3_Mk_II_routing_matrix.jpg) supplies the row and column order. See also the [keyboard CV manual](https://www.synthi.co.uk/wp-content/uploads/sites/5/2017/01/VCS3_CV_unit_Manual.pdf#page=3). The horizontal layout unfolds the upright and desktop panels into one rack row.

This is an uncalibrated behavioral prototype. Each voice has drifting ramp oscillators, an asymmetric multiplier with DC removal, a nonlinear four-state filter with four integration steps per sample and a damped delay with all-pass dispersion. Each matrix crossing adds a sample of delay. Bleed approximates adjacent-column coupling. The model omits pin impedance networks and individual component measurements. There is no training, recording or upload.

[Signal path](../../src/rack/devices/fons4/dsp.zig) · [Panel](../../src/rack/devices/fons4/panel.zig) · [Keyboard wiring](../../src/rack/devices/fons4/patches.zig)

From the Symbiosis root run `zig build install` to build the app. On a second machine run `Rack/install_presets.sh` for the preset library. The installer preserves edited copies.
