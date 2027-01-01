# Mallet

[Full panel · Mallet](../../../Docs/PolyPanels.md#mallet)

[Open Mallet on macOS](Open%20Mallet.command) · [Eight projects](Sounds) · [Compact panel](Panel.png) · [Source](../../../src/instruments/poly/mallet.zig)

Choose **Instruments → Poly → Mallet**, or browse **Poly → Mallets**. Click **Expand** in Devices. Play the bars at the bottom of the panel. The two position markers above the resonators follow the **A Hit** and **B Hit** settings.

![Mallet with two resonators, an impact and a brush](Expanded.png)

## Start with two bodies

In **Wood**, play a short note. Turn **Mix** fully left to hear the wooden bar. Turn it fully right for the tube. Bring it back to 30 and reduce **Open** to take even harmonics out of the tube. Now choose **Series**. A drives B, so a long-lived bar can keep the tube ringing after the strike.

| Program | Resonator A | Resonator B | Try this |
| --- | --- | --- | --- |
| [Wood](Sounds/Mallet%20Wood.symbiosis) | Marimba | Tube | Move **A Hit** towards a quarter of the bar and listen for a thinning fundamental. |
| [Bar](Sounds/Mallet%20Bar.symbiosis) | Beam | Plate | Slow down the tremolo and raise **A Life** for a suspended metal sound. |
| [Wire](Sounds/Mallet%20Wire.symbiosis) | String | String | Bring **B Tune** down an octave, then stretch the upper modes with **B Warp**. |
| [Skin](Sounds/Mallet%20Skin.symbiosis) | Skin | Skin | Move one strike to the center and the other to the edge. Compare the attacks. |
| [Plate](Sounds/Mallet%20Plate.symbiosis) | Plate | String | Lower **Strike** to zero, raise **Brush** to 65 and **Rise** to 350 ms. Hold a key and press harder. |
| [Pipe](Sounds/Mallet%20Pipe.symbiosis) | Tube | Tube | Move **Mix** towards B, then change **Open** and **B Tune** together. |
| [Bell](Sounds/Mallet%20Bell.symbiosis) | Bell | Tube | Lower **Hardness** for a softer attack. Negative **A Warp** compresses the high partials. |
| [Tine](Sounds/Mallet%20Tine.symbiosis) | Tine | Marimba | Use **Hit LFO** with some brush for changing tone while the key is down. |

## Controls

- **Strike** controls impact strength. **Hardness** shortens contact and admits higher modes. **Grain** adds a noisy edge and **Color** changes the contact filter. These are easiest to hear on repeated notes.
- **Brush** feeds sustained, filtered noise into the bodies. **Center** and **Focus** select the band. **Rise** and **Fall** set the response to the gate. Let the amp release last long enough to hear the brush die away.
- **Life** sets the fundamental decay time in milliseconds. Higher **Mat** values let high modes ring longer. **Bright** changes the initial spectral balance. **Warp** bends mode spacing around a fixed root. **B Tune** transposes B by up to two octaves either way.
- **Parallel** strikes both banks directly. **Series** feeds motion from A to B. **Mix** blends the two outputs in both modes. If B is quiet in series, try bringing its pitch closer to a ringing mode of A.
- **Filter** bypasses the color stage at Off. Low, Band, High and Notch use a state-variable circuit. Ladder, OTA and Diode use the nonlinear four-stage models. **Rate** sets the LFO in tenths of a hertz. **Trem** changes the level of the summed voices.

The compact panel has **Voice**, **Strike**, **Filter**, **Amp / FX** and **Bodies** pages. Use the full panel for the two resonators side by side. Press **Esc** to close it. Try the arpeggiator in the lower right with a long release for overlapping tails.

## Design notes

Each of 16 voices has two banks of 16 damped modes. Each group of four modes rotates its own displacement and velocity vector. For a fundamental T60 in seconds at sample rate Fs, the per-sample radius is `exp(−ln(1000)/(Fs × T60))`. The material law adds frequency-dependent damping. Modes at or above 48% of sample rate are omitted. A half-sine contact pulse and a band-limited noise branch supply the force. Brush textures approximate continuous excitation without a friction or bow simulation.

The undercut bar uses an upper mode at four times the fundamental. The beam and cantilever use separate bending solutions. Skin uses circular membrane modes, while Plate uses a rectangular model. For the background see [Jim Woodhouse on marimba tuning](https://euphonics.org/3-3-marimbas-and-xylophones/), [circular membranes](https://euphonics.org/3-6-1-vibration-modes-of-a-circular-drum/) and [acoustic resonators](https://euphonics.org/4-2-acoustic-resonators/). The split between impact, noise and two resonant bodies also draws on the [Collision instrument reference](https://www.ableton.com/en/manual/live-instrument-reference/#collision). The tuning tables and interface are original to Symbiosis.
