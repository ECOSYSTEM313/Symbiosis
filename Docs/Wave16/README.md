# Wave 16

Wave 16 plays up to 16 notes at once. Each note has two wavetable oscillators, a sine sub one octave below the key, noise, a filter and two envelopes. A wavetable is a set of single-cycle waveforms. Moving through its **frames** changes the tone while you hold a note.

Open [Wave 16](Wave%2016.symbiosis) for Solar Flare on an empty MIDI track or [Prism Sweep](Prism%20Sweep.symbiosis) for an imported wavetable already set up with modulation. Both projects are ready to play. Neither contains a sequence.

![Solar Flare playing a held A with the modulated frames illuminated](Panel.png)

## Play your first sound

1. If starting from another song, select an empty MIDI track, search the browser for **Wave 16** and double-click the instrument. Choose **EXPAND** on its rack panel.
2. Play a chord on **Solar Flare**. You can use MIDI, click the piano at the bottom, or switch **KEYS** on and play the computer keyboard. **A** through **L** play the white keys, **Z** and **X** shift octaves, and **C** and **V** adjust velocity. Drag vertically in the orange **A** display or the pink **B** display to scan the table. Double-click the display to reset its frame control.
3. Tap **VIEW** on either oscillator to cycle through the 3D stack, a single 2D cycle and the partials. The bright trace follows the modulated frame. These views show the individual oscillator before mixing and filtering.
4. Click the patch name to browse **36 factory programs**. Select a bank, then a card to load its sound. The arrows beside the name step through all three banks. Changing patches replaces the controls and modulation routes. Save your project to keep edits. **RACK** or **Escape** closes the editor.

## Find a sound

**Core** keeps the original 12 sounds in order, including Init Sine. Try **Strike** for bass, plucks, leads and percussion, or **Swell** for pads, keys and winds. Each card previews oscillator A and suggests a playing gesture. On **Matrix**, use Macro 1 and Macro 2 to hear what each new patch can do.

![The three factory banks with Core selected and twelve waveform previews](Programs.png)

| Try this patch | While playing |
| --- | --- |
| Vector Bass | Hold a low note. Turn Macro 1 to move from saw toward pulse, then Macro 2 to bring out filter resonance. |
| Alloy Keys | Play softly, then strike the same key harder. Raise Macro 2 for a stronger metallic attack. |
| Silk Choir | Sustain a chord. Move the wheel to open the filter as the two tables drift apart. |
| Ice Chime | Raise Macro 2 to bring in the upper voice. Listen to how it falls away after each strike. |
| Strike · Rosewood | Play softly for a bass sound, then hit the key harder to bring out the mallet. |
| Strike · Voltage Tom | Lower the pitch with Macro 1 and add snap with Macro 2. |
| Swell · Lantern Choir | Hold a chord. Change the vowel with Macro 1, then add shimmer with Macro 2. |
| Swell · Wire Bow | Increase pressure over a sustained note to bring out the friction of the bow. |

## Sweep an imported table

For the finished patch, open [Prism Sweep](Prism%20Sweep.symbiosis) and hold a note for four seconds. Move the mod wheel to deepen the comb effect. Pressure opens the filter. Macro 1 brings in Glass Bell on B and Macro 2 adds drive.

To build the sweep yourself, follow these steps.

1. Choose **Init Sine** for a clean starting point. In the footer, leave normalization at **Peak** for this example.
2. On **SYNTH**, use **LOAD WAV** on A and select [Prism.wav](Prism.wav). You can also drop one WAV on the left half of the editor for A or the right half for B. Each side holds its own **User** table. Prism has 24 frames.
3. Hold a note and drag to the middle of A. On **MATRIX**, set the first row to **LFO 1 → A frame** with depth **+35**. On that same page, set LFO 1 to a sine at **0.25 Hz**. Return to **SYNTH**. The scan takes four seconds to go out and back.
4. Set A's warp to **Comb** and slowly raise its amount. Add a second route from **Wheel** to **A warp** to move the notches by hand.

![The modulation matrix with two LFOs and performance controls](Matrix.png)

There are 32 routes across four pages of eight. Click either half of a source or destination to step backward or forward. Drag depth from the center in either direction. The **X** at the end of a row clears that route. Depth can be positive or negative. Multiple routes to one destination add together. If a sweep pauses at one end, move the frame closer to the center or reduce the depth. In the rack, connect modulation to **X** or **Y** and choose **CV X** or **CV Y** as a matrix source.

All 32 rows accept **CV X** or **CV Y**. Direct rack cables to individual depth knobs reach rows 1–28 because the rack reserves 128 parameter addresses per device. For rows 29–32, use the X or Y jacks to bring in external modulation.

Use **Slide** for CC73 and **Timbre** for CC74. The two sources respond independently to per-note expression. The **Env** and **LFO** output jacks carry the strongest current amplitude envelope and LFO 1 from the most recent sounding note.

The B-to-A connection runs at audio rate with 2× oversampling. Matrix destinations update every 64 samples. Use the oscillator connection for audio-rate FM or phase modulation. Use the matrix for changes such as pressure controlling FM depth.

## Shape the sound

**Stretch** spreads or compresses harmonic spacing. **Shift** moves the harmonics together by the same number of bins. **Comb** cuts repeating groups of harmonics. **Disperse** changes their relative phases. Try Disperse on a bright table and compare the 2D cycle with the partials.

For a second experiment, start on **Init Sine** and tune B up **12 semitones**. Keep **B level** at zero. B can still modulate A. Choose one of these **B TO A** modes and raise the cross depth slowly.

- **Phase** moves where A reads its waveform. Start here for electric keys.
- **TZFM** changes A's speed and can run it backward through zero. Try a low note with a sine on B.
- **Ring** multiplies A by B at full depth. Detune B a few cents for a moving, metallic sound.

**Unison** stacks up to four copies per note. Increase **Detune** for thickness and **Spread** for width. If a dense chord strains the audio engine, lower unison or the voice count. For a smoother top octave with deep phase modulation or FM, use a simpler wave on B and reduce cross depth.

## Prepare your own WAV

Use a standard RIFF/WAVE file up to 32 MiB with **1–256 complete cycles of 2,048 samples each**. Supported formats are 16-, 24- and 32-bit integer PCM and 32-bit IEEE float. Wave 16 reads the first channel and uses the cycles at their original length. A recording needs to be cut into cycles first. Complete third-party synth presets are unsupported.

Choose normalization **before loading**. **Peak** matches each frame's maximum level. **RMS** matches average power and can produce higher peaks. **Raw** preserves differences in level between frames. All modes remove DC and the Nyquist component. Load the file again to change normalization.

Saving the project embeds both user tables. The **Custom** header means the current settings differ from all 36 factory programs. Loading a new WAV replaces only that side's user table. Switching to a factory table leaves the imported one available under **User**. Selecting **User (empty)** plays Analog Arc until you load a file.
