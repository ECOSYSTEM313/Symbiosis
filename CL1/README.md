# CL1 for Symbiosis

[Open Vulcan1](Open%20Vulcan1.command) · [Nine-module guide](Guides/Vulcan1.md) · [Rack](Preview/Vulcan1.png) · [Listen to all five patches](Preview/Vulcan1-A3.wav)

[Studio and Live monitoring · latency inspector](Guides/PDC.md)

[Open Consus7](Open%20Consus7.command) · [Module guide](Guides/Consus7.md) · [Panels](Preview/Consus7-Panels.png) · [Listen](Preview/Consus7-A3.wav)

[Open Fons4](Open%20Fons4.command) · [Fons4 pinboard guide](Guides/Fons4.md) · [See the panel](Preview/Fons4.png) · [Hear four patches](Preview/Fons4-A3.wav)

[Cardea6 Matrix](Open%20Cardea6%20Matrix.command) · [Cardea6 Wire](Open%20Cardea6%20Wire.command) · [Two front panels and eight presets](Guides/Cardea6.md) · [Compare the filters](Preview/Cardea6-A3.wav)

[Open Pales3](Open%20Pales3.command) · [West Coast modular guide](Guides/Pales3.md) · [Listen to A3](Preview/Pales3-A3.wav)

[Pluto1 and Vesta1 panels](Guides/Classic%20Panels.md) · [Pluto1 close-up](Preview/Pluto1-Panels.png) · [Vesta1 close-up](Preview/Vesta1-Panels.png)

[Open Pluto1](Open%20Pluto1.command) · [Six mono patches and two switchable circuit modules](Guides/Pluto1.md)

[Open Vesta1 Orbit](Open%20Vesta1%20Orbit.command) · [Six oscillators, sequencing and spring routing](Guides/Vesta1%20Orbit.md)

[Open Vesta1 Brass](Open%20Vesta1%20Brass.command) · [Modular cabinet patch and controls](Guides/Vesta1%20Brass.md)

[Launch the S5 → C4 → D1 rack](Open%20CL1%20Signal%20Chain.command) · [Signal chain guide](Guides/Signal%20Chain.md)

[Launch S5.5 Stack](Open%20S5%20Stack.command) · [Mono, unison, fine tuning and warmth](Guides/S5%20Stack.md)

[Launch S5.4 Vector](Open%20S5%20Vector.command) · [Pad engines, motion and eight sounds](Guides/S5%20Vector.md)

[Launch S5.3 Color](Open%20S5%20Color.command) · [Six new patches and Color controls](Guides/S5%20Color.md)

[Open the S5.2 Spectral Workstation guide](Guides/S5%20Workstation.md) for the native two-layer editor and Prismatic starter.

**[Open C3 Dynamics](Open%20C3%20Dynamics.command)** to compare static saturation with capacitor memory, power-supply sag and thermal drift. [Five-row listening guide](Guides/C3%20Dynamics.md).

**[Open C2 Saturation](Open%20C2%20Saturation.command)** to compare dry, transistor and diode responses. [Controls and presets](Guides/C2%20Saturation.md).

**[Open Rev and Great Basin](Open%20Rev%20and%20Great%20Basin.command)** to compare dry, Rev and Basin R03 on the same test note. [Material and room controls](Guides/Rev%20and%20Great%20Basin.md).

**[Open Motion and Circuit](Open%20Motion%20and%20Circuit.command)** to compare two Morph sweeps and an IR3109 voice profile. The [preview guide](Guides/Motion%20and%20Circuit.md) covers audition, Keep, Cancel, Character and Spread. This preview uses its own app build.

**[Open R1 and R2 together](Open%20R1%20and%20R2.command)** to compare them with the same four-second test loop. Press the numbered **ROW** buttons on the right of the grid or use the scene buttons on Push. Each row starts a single clip. The effects process the audio live.

| Row | What to listen for |
|---|---|
| 1 · Dry | The original low tones and short bursts |
| 2 · R1 Repeat | **Accent Catch** picks a band and repeats an accent |
| 3 · R2 Memory | **Three Clocks** loops lows, mids and highs at different rates |

The [comparison project](R1%20and%20R2.symbiosis) uses the dry opening of [R2.wav](Memory/R2.wav). Let each row run for two bars. To hear a clean start without the previous effect's tail, stop the transport between rows. Use Save As to keep your changes separately.

[CL1 Memory · R2](Memory/README.md) loops lows, mids and highs on separate beat grids. [Open the wired starter](Memory/Open%20CL1%20Memory.command), [try the offline editor](Memory/R2.html) or [listen to the comparison](Memory/R2.wav).

[CL1 Repeat · R1](Repeater/README.md) captures recent audio and repeats individual frequency bands. [Launch its starter](Repeater/Open%20CL1%20Repeat.command) for the synth and effect together.

## Clip analysis

**Double-click [Open CL1 Analysis.command](Open%20CL1%20Analysis.command)** for a six-second A3 test clip and an empty CL1 Morph track. The [starter](CL1%20Analysis.symbiosis) uses the existing S5 comparison recording. Use Save As to keep the starter unchanged.

Open an audio clip and choose **CL1 DRUMS** to split out drums. For editable MIDI, choose **CL1** in the audio-to-MIDI row, then **CL1 PITCH** for one instrument or **CL1 VOICE** for one singer. [Read the workflow and model review](Guides/Analysis.md).

## CL1 Morph

**Double-click [Open CL1 Morph.command](Open%20CL1%20Morph.command)** in Finder to open the local preview build with [CL1 Morph.symbiosis](CL1%20Morph.symbiosis). Use Save As to keep the starter blank. If you moved this folder to another Mac, [build the app first](Guides/Integration.md).

![CL1 Morph in the native rack](Preview/CL1-Morph.png)

## Play the instrument

1. Play a note on the first track with a MIDI keyboard or draw notes in a new clip. The starter has no sequence and stays silent until it receives notes.
2. Hold a note and turn **Morph** from zero to 100. Scene A is Amber, a warm analog sound. Scene B is Cedar, a plucked string. Select Alloy for a metallic FM sound.
3. Turn **Open** to raise the filter cutoff and **Drive** for saturation. **Body** brings out resonances and **String** adds plucked harmonics. Lower **Level** when stacking chords.
4. Open the device preset browser and look under **CL1**. The six native presets include the three starting scenes, Amber and Cedar, Glass String and Wide Ember.

To add it to an existing song in this build, search Instruments for **CL1 Morph**. Connect your track's note lane to **Notes**, then connect **Out** to the channel. Save a separate copy for use with this build. Older versions lack this module.

## Explore offline

- [Browser editor](Preview/S5.html) has 21 sounds, the oscillator triangle, eight modulation routes and A/B capture. Open the local HTML file in Chrome.
- [Six-second audio comparison](Preview/S5-A3.wav) demonstrates the same held note through the different stages.
- [Sound design](Guides/Sound-design.md) explains the DSP, controls and patch exploration.
- [Integration and checks](Guides/Integration.md) explains how to rebuild from Symbiosis alone.

The rack and browser use the same frozen controller and three S5 scenes. The rack stores its eight controls in the song. Browser patch JSON is specific to the editor. CL1 performs inference locally, with no training or collection of music, projects or MIDI.

[See the wired starter in the compiled Symbiosis rack](Preview/Rack.png)

**[Calibrate Rev](Calibrate%20Rev.command)** creates an editable Rev preset from a local room impulse response. [Instructions and comparison](Guides/Rev%202.md).

**[Open A2 Motion](Open%20A2%20Motion.command)** to rank editable OPEN and MORPH curves from the selected MIDI phrase. [A2 listening guide](Guides/A2%20Motion.md).

**[Open A3 Motion](Open%20A3%20Motion.command)** to audition a coordinated six-lane Morph gesture and keep it in one undo step. [A3 listening guide](Guides/A3%20Motion.md).

**[Open S5 Studio](Open%20S5%20Studio.command)** for the Afterglow starter and eight original Studio presets. [Open S5 Workstation](Open%20S5%20Workstation.command) starts on Prismatic with all 140 settings available. [Listening guide](Guides/S5%20Studio.md) · [Analyze a note](Analyze%20S5%20Note.command) · [Draw harmonic gains](S5%20Spectrum.html).
