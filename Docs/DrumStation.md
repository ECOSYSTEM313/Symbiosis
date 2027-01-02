# Drum Station

Use **DRUMS** in the clip editor or **STEPS** on a Drum Station rack to open the familiar step lanes. **PAD GRID** puts the kit and the sound inspector side by side. **TOUCH** opens the performance controls. All three views and **BOX** share the same kit and MIDI clip.

![Drum Station rack strip with compact pads, a bank map, three inserts and Wolf 16 controls](DrumStationStrip.png)

The small map on the left shows all 128 pads. The outline marks the visible range. Click or drag there to select a pad silently, or scroll over the pads to move one bank at a time. The rack shows 16 pads. The expanded grid fits two adjacent banks in eight rows when the window is tall enough.

Tap a pad’s name to select and play it. Tap **▶** to hear a different pad while keeping the one you’re editing selected. **M** mutes the pad and **S** solos it. Empty pads show their assigned note.

![Drum Station in Symbiosis with Wolf 16 selected on pad 8, showing its envelope, filter and three insert effects](DrumStation.png)

## Build a kit

Choose **Studio 46**, **Circuit 16** or **Empty 128** from Drum Station’s preset menu. [The drum library](../Instruments/Drums/README.md) lists each pad, its MIDI key and a link to the sound model. Save your kit before replacing it.

For guided composition, open [Chrono’s drum editor](ChronoDrums.md). On drum-only tracks the clip controls focus on rhythm and groove. You can also sequence pads from the [hardware grid](PUSH_1.md).

Double-click **Drum Station** under **Drums** or open [the original starter kit](Canyon48.symbiosis). Its 40 sounds occupy banks A–C. [See the kit map and step controls](DRUM_CANYON.md).

1. Pick **A–H** or scroll in the pad grid to change banks. Within each bank the lowest pad sits at bottom left. In **BOX**, use A–D directly and press **SHIFT** then A–D for E–H.
2. Open **SAMPLES** and drag a recording onto an empty pad or a step row. Symbiosis creates a Wolf 16 sampler there. Double-click a sample to load the selected pad. Dropping several files places them on consecutive pads up to pad 128. Dropping on an occupied pad replaces its sound.
3. Open **SYNTHS** to drag in a native drum voice. Try combining a synthesized kick with a sampled snare. **PAD SOUND** opens the rack controls for the selected voice. Wolf 16 is also available separately in a modular patch.
4. Choose **STEPS** to write hits, edit velocity or add repeats. **COPY** and **SWAP** carry the voice, mixer and insert settings together. The destination selector appears along the bottom.

Trim a sample, choose **EQUAL** or **ATTACKS** and check the slice markers. With pad 1 selected, **128** and **SLICE** fill all eight banks. The editor asks before replacing occupied neighbors. A shorter cut can start on any pad with enough space after it.

## Sequence by touch

Select a pad and press **TOUCH** on the rack or in the editor. In **Controls → Steps**, choose a bank on the left and tap the sound you want to sequence. The 16 numbered buttons on the right toggle hits for that pad, reading left to right from the top row. The arrows below them move between pages of the clip. The arrows next to **SCENE** switch clips.

![Drum Station touch page with four rows of pads beside a sixteen-step pattern for pad 8](DrumStationTouch.png)

Use **LAUNCH** to hear the clip. **DRUM GRID** returns to the step lanes for detailed editing. **PAD SOUND** opens the rack controls for the selected pad. The compact step layout stays available on small screens and on tracks without Drum Station.

On a track with multiple drum racks, the performance controls follow the first connected kit. Use **STEPS** on another rack to reach that kit’s own grid. The racks share the clip.

## Play and shape Wolf 16

**Attack**, **Decay**, **Sustain** and **Release** shape the sampler's amplitude. Set **ONE SHOT** to **Off** to hear release when the MIDI note ends. For held sounds, turn up sustain and set a loop on the full sampler. With one-shot playback enabled a non-looping sample can finish after the key comes up. The separate pad attack and sustain knobs shape transients after the voice.

**FILTER** offers low-pass, band-pass, high-pass, notch, peak and bypass. **CUTOFF** and **RESO** set its response. **FILT ENV** applies the amplitude envelope to cutoff. Positive amounts brighten the attack of a low-pass patch, negative amounts darken it. Try a cutoff of 40, envelope of +35 and a short decay. The default low-pass mode and zero envelope depth retain the existing sampler response.

The expanded grid shows as many controls as there is room for. Use **PAD SOUND** to access the full set in a smaller window.

## Shape one pad with effects

Three stereo insert slots run from top to bottom after the transient shaper and before pad level and pan. Click an effect name to step forward or **<** to step back. Drag its percentage vertically. The arrow at the left moves that effect and its amount to the adjacent slot. **Off** bypasses a slot. Three small bars on a tile indicate enabled slots.

| Effect | Amount controls |
| --- | --- |
| Drive, Fold | Input gain into soft saturation or sine folding |
| Crush | Reduction in bit depth and sample rate |
| Low pass, High pass, Band pass | Filter frequency |
| Punch | Transient emphasis |
| Squash | Envelope-dependent compression |
| Ring | Modulator frequency |

For example, try **Drive → High pass → Punch** on a snare, then move Punch before Drive to soften its peak. Each pad owns its processor state. These slots hold the nine built-in processors. Use the track chain for general rack devices and hosted plug-ins. Automation for an insert stays with its slot when you reorder the settings. Physical CV cabling reaches the first 128 rack parameters. Use clip automation, MIDI mapping or macros for later controls.

## MIDI notes

| Bank | Pads | MIDI notes |
| --- | --- | --- |
| A | 1–16 | 36–51 |
| B | 17–32 | 52–67 |
| C | 33–48 | 68–83 |
| D | 49–64 | 84–99 |
| E | 65–80 | 100–115 |
| F | 81–96 | 116–127, then 0–3 |
| G | 97–112 | 4–19 |
| H | 113–128 | 20–35 |

The first 48 pads keep their original note numbers. Notes outside 36–83 now address their own pads, including note 35 on pad 128. If an older performance used one of these keys as a fallback, check the assignment. In a legacy GM kit, unassigned keys may still trigger a mapped percussion sound. Loading a sound into one of those slots gives that key its own voice.
