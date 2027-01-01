# Cardea6

[Full panel · Cardea6](../../Docs/RackPanels.md#cardea6)

[Open Matrix](Open%20Cardea6%20Matrix.command) · [Open Wire](Open%20Cardea6%20Wire.command) · [Listen to the three paths](Preview/Cardea6-A3.wav)

Search **Instruments → Cardea6** on a MIDI track. Open **Rack → 3U** and scroll to the second row. Select the track and press **M** or use a controller. Hold a note, then click **Matrix** or **Wire** beside the Cardea6 name. Both starter projects have the same settings and wiring apart from the system selection. Both clips are empty.

The switch keeps both engines running and crossfades their outputs over 16 ms. A reversal starts from the current blend. The rack panel changes immediately. Automate **SYSTEM** as a two-position control. Choose **Wide** to use the standard Symbiosis layout.

**Listening test.** The file plays a single held A3 three times at the same velocity. At 0 seconds you hear the Matrix low-pass response, at 6 seconds the Wire with the early Amber path, and at 12 seconds the Wire with the later Silver path. A single gain adjustment preserves their relative levels. The comparison uses the assembled instrument with its spring return.

## Matrix · resonator and matrix

![Cardea6 Matrix native panel, shown without the rack cables](Preview/Cardea6-Matrix.png)

1. Click **multimode** to step through Low, Band, High and Notch. Drag **Reso** up and turn **Ping** up to hear the filter ring. **End Q** sets the target resonance after key release, with the filter contour controlling the transition.
2. Click any dot in the right-hand matrix. Each column chooses one source for B FM, pulse width, cutoff sweep or resonance. The four knobs below set signed amounts. Choose **Off** to clear a route. An external CV cable takes priority over that column.
3. Try **Matrix Copper Bell** to hear the trigger excite the band integrator. Set **Ping** to zero to hear how much comes from the oscillators alone.

## Wire · normalled modulation

![Cardea6 Wire native panel, shown without the rack cables](Preview/Cardea6-Wire.png)

1. Click **Wire VCF** to switch between Amber and Silver. The two four-pole models differ in their feedback gain, saturation and tuning limits. Select Silver and sweep above 12 kHz to hear its tuning ceiling.
2. Each **Source** switch on the right selects the internal signal feeding the fader underneath. Patch a cable to **B FM**, **PWM**, **Sweep** or **Q** to interrupt that internal connection. The panel shows **EXT**. Unplug the cable to restore the selection.
3. Choose **Wire Black Lead** and listen to B synchronizing to A. Switch **Sync** to Free, then change B Tune. **FM** in the mixer is oscillator C modulating B. The B FM column adds a separate modulation source.

Grey labels indicate controls for the other system. You can set those values before switching. Drag vertically for continuous changes and click the left or right half of a selector to step backward or forward.

## Performance and patching

![Assembled Cardea6 instrument with Voices, spring and mixer](Preview/Cardea6-Rack.png)

The starter uses four keyboard voices. Each voice has three oscillators in each system, a ring modulator, noise, external audio input, two contours, an LFO and sample-and-hold. **Wheel** adds LFO to pulse width and **Press** raises cutoff. To reduce CPU use or play a solo line, set **Voices** to 1. The unselected system runs continuously to preserve phase, filter state and the current note.

| Connection | Behavior |
| --- | --- |
| Pitch, Gate, Velo, Wheel, Press | Prewired to Voices. Pitch uses octaves relative to middle C. |
| Ext | Stereo input is averaged to mono per voice before the mixer. Open the gate and raise Ext to process audio. |
| Clock | Rising edges sample noise. Patching Clock replaces the internal hold clock. S/H Lag slews the held value. LFO and S/H rates are in millihertz. |
| Trigger | Retriggers the contours with a held gate and injects the Matrix ping. Gate controls sustain and release. |
| A, B, C, Ring, Filter | Raw audio taps before the main VCA. These can keep sounding after you release the key. |
| Env, LFO, Hold, Amp | Filter envelope, triangle LFO, slewed sample-and-hold and VCA envelope outputs. |
| Out | Final voice signal. Mix A carries the dry output and Mix B carries the spring return. Lower Mix B for a dry comparison. |

## Eight device presets

Open the preset list on **Cardea6** and look in **Rack**. The presets change the core and leave the surrounding keyboard, spring and mixer in place.

| Matrix | Wire |
| --- | --- |
| **Origin** · starting low-pass patch | **Origin** · same controls through the early filter |
| **Copper Bell** · resonant strike | **Black Lead** · envelope-driven oscillator sync |
| **Hollow Choir** · slow notch sweep | **Amber Bass** · short Silver sweep with a low octave |
| **Switching Yard** · stepped pitch and cutoff | **Radio Glass** · ring modulation and audio-rate FM |

## Model scope and references


Cardea6 uses circuit-inspired approximations. Capacitance is represented by integrator state, with exponential charging and discharge in the envelopes. The Matrix uses a triangle-based oscillator approximation, two-integrator filter and a four-destination modulation matrix. The Wire uses ramp oscillators with finite retrace and a four-section feedback filter with a nonlinear input stage. The ring path includes adjustable carrier leakage. **Tolerance** introduces repeatable differences between voices and **Drift** varies oscillator pitch over time.

The designs have no calibration against measured hardware. The matrix covers four modulation destinations, and patch sockets follow the Symbiosis rack standard. The native panels use original drawing code. Shared contours, polyphony and a continuous live switch are modern extensions.

[Signal path](../../src/rack/devices/cardea6/dsp.zig) · [3U panels](../../src/rack/devices/cardea6/panel.zig) · [Factory wiring](../../src/rack/devices/cardea6/patches.zig)

Build with `zig build install` from the Symbiosis root. Run `Rack/install_presets.sh` on a second installation to copy the device presets without replacing edits.
