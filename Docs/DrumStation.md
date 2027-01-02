# Drum Station

[SEQ, RACK and XOX layouts](KitRack.md#switch-between-sequencing-and-sound-design) · [See every loaded voice](KitRack.md#see-every-loaded-voice) · [Use the same pattern on a second screen](KitRack.md#pop-out-the-current-view) · [Sequence in a plug-in host](KitRack.md#use-the-exported-plug-in)

Select a MIDI track with Drum Station and open **DRUMS** in the clip editor. Choose **STEPS** for lanes, **PAD GRID** for a kit with a sound inspector or **MODULES** for the same drums as individual panels. These views share the selected pad and clip. **TOUCH** opens the performance controls.

![Drum Station rack strip with compact pads, a bank map, three inserts and Wolf 16 controls](DrumStationStrip.png)

In the device strip, **4x4 PADS** pairs a bank of pads with one row of sixteen steps. Choose **32 STEPS** for a second editable row. The pads, mixer and inserts stay in place. The arrows move 16 steps at a time, so the lower row becomes the next upper row. The numbers above the keys show the clip range on this page.

![Thirty-two editable steps for one pad, grouped into fours across two rows](DrumStationPair.png)

The small map on the left shows all 128 pads. The outline marks the visible range. Click or drag there to select a pad silently, or scroll over the pads to move one bank at a time. The rack shows 16 pads. The expanded grid fits two adjacent banks in eight rows when the window is tall enough.

Tap a pad’s name to select and play it. Tap **▶** to hear a different pad while keeping the one you’re editing selected. **M** mutes the pad and **S** solos it. Empty pads show their assigned note.

![Drum Station in Symbiosis with Wolf 16 selected on pad 8, showing its envelope, filter and three insert effects](DrumStation.png)

## Move several sounds together

In **PAD GRID**, Shift-click the names of loaded samples or drum synths. Shift-click again to remove a sound from the selection. Release Shift and drag any selected name to its new pad. The others move by the same distance, keeping gaps. Drop onto the small pad map to reach another bank.

Occupied destinations exchange places with the moved sounds. Mixer settings, inserts and connected pad chains travel with the voices. MIDI notes stay on their original keys. A move past pad 1 or 128 leaves the kit unchanged. Undo restores the whole move.

## Edit individual hits

Choose **DRUMS → MODULES → XOX** for two columns of eight horizontal sequencers. Paint a rhythm in **HITS**, then choose a layer and drag a lit key up or down. Double-click a lit key to reset that value. Return to **HITS** to add or remove notes. The device strip has the same layers with short labels.

| Layer | What changes |
| --- | --- |
| VEL | Strike strength from 1 to 127 |
| PITCH / TUNE | Up to an octave either way on tunable voices and Wolf 16. The note stays on its original pad. |
| FILTER / LPF | Low-pass cutoff after the inserts. At 127 the filter is bypassed. |
| POS | Wolf 16 sample start percentage. Zero follows the instrument setting. |
| SEND A–D | Four independent amounts from 0 to 31. Connect the corresponding outputs to hear them. |

Sends copy the signal after pad gain and pan, before any external rack chain. A send skips the current direct output to avoid doubling it. The next strike sets the new values for the pad, including any ringing tail.

## Open the kit as modules

Use **A–H** to change banks in the 4×4 rack. Tap the [step keys](DrumKeys.md) on any voice to edit its clip lane. The selected panel also has two rows of keys on the right. Choose **STEPS** for timing, repeats or velocity. On macOS, **[POP OUT](KitRack.md)** opens the current sequencer or kit in a [second window](RackWindow.md). Leave **CLIP** visible on the main screen.

[![Foundry 16 modular panels and selected kick in Chrono style](Foundry16.png)](KitRack.md)

Drag a processor from the project browser onto a loaded pad or press **+ FX** to [attach a custom rack chain](KitRack.md#add-a-rack-processor-to-one-pad). Try [Foundry 16](Foundry.md) for original percussion built from existing rack circuits.

## Switch sequencer styles

**RETRO** lights the step keys and **CHRONO** shows flat tiles with per-hit bars. The switch changes how the keys and the **STEPS** table look. In either style, choose **VELOCITY** and drag a hit vertically to change its strength. The ordinary MIDI clip editor still opens from **CLIP**.

![Drum Station in Chrono style showing the editable velocities of a pattern](DrumStationChrono.png)

## Build a kit

Choose **Studio 94** to try every voice, **Hybrid 16** for a smaller kit or **Empty 128** for a fresh start. [The drum library](../Instruments/Drums/README.md) lists each pad, its MIDI key and a link to the sound model. Save your kit before replacing it.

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

Three stereo insert slots run from top to bottom after the transient shaper and before pad level and pan. The small stacked arrows change the effect. Press its name to switch it off or recall it during this session. Drag its percentage vertically. The arrow at the left moves that effect and its amount to the adjacent slot. **Off** bypasses a slot. Three small bars on a tile indicate enabled slots.

| Effect | Amount controls |
| --- | --- |
| Drive, Fold | Input gain into soft saturation or sine folding |
| Crush | Reduction in bit depth and sample rate |
| Low pass, High pass, Band pass | Filter frequency |
| Punch | Transient emphasis |
| Squash | Envelope-dependent compression |
| Ring | Modulator frequency |

For example, try **Drive → High pass → Punch** on a snare, then move Punch before Drive to soften its peak. Each pad owns its processor state. These slots hold the nine built-in processors. For more processing on this pad, [attach rack effects, plug-ins or custom modules](KitRack.md#add-a-rack-processor-to-one-pad) after its mixer. Use the track chain for effects that should process the combined kit. Automation for an insert stays with its slot when you reorder the settings. Physical CV cabling reaches the first 128 rack parameters. Use clip automation, MIDI mapping or macros for later controls.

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
