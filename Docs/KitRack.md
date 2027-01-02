# Drum Station on two screens

Select the MIDI track in [Hybrid 16](../Instruments/Drums/Hybrid%2016.symbiosis). Open **DRUMS → MODULES → SEQ**. Each panel in this 4×4 bank is a pad in [Drum Station](DrumStation.md). Click the title on pad 1 to hear the kick. Click a few numbered keys and press Space. Switch to **STEPS** to see those same hits in the kick lane, or **CLIP** to edit the notes in the usual MIDI editor.

[![Retro module panels in the Rack window, with the selected kick and its signal path on the right](KitRack.png)](KitRack.png)

## Switch between sequencing and sound design

The buttons on the left switch the same 16 pads between three views. **SEQ** gives each voice a 4×4 step keyboard. **RACK** replaces the keyboards with voice controls on four rails. Select a title to audition the pad and show the full instrument, mixer and processor chain on the right.

**XOX** fills the panel with two columns of eight rainbow sequencers. Each horizontal row plays one pad. Scroll to see lower rows on a short display. The map changes banks and the arrows move through the clip in groups of 16 steps. [Edit individual hits](DrumStation.md#edit-individual-hits) or press **POP OUT** to put this layout on a second screen.

[![XOX with two columns of eight rainbow sequencers](KitXox.png)](KitXox.png)

[![Sixteen sequencers with a compact bank map](KitSeq.png)](KitSeq.png)

[![Sixteen instrument panels with a compact bank map](KitFaces.png)](KitFaces.png)

The four-column map stays on the left when the editor scrolls. Each square represents one of the 128 pad positions. Bank A starts at the bottom. Click or drag across the map to select a pad, or scroll over it to move between banks. The selected pad, pattern and routing stay together when switching layouts. **POP OUT** opens the same layout in the Rack window.

## See every loaded voice

In **DRUMS**, press **POP OUT** (**POP** in a narrow window), then **ROWS** in the Rack toolbar. Scroll vertically through the loaded voices across all eight banks. Empty pads are skipped. Click **A–H** to jump to the first loaded sound in a bank. Each row contains its step keys, sound controls, mute, solo and output. **INSERTS** switches that row from mixer controls to effects.

[![Drum Station with a separate row for each loaded voice](KitRows.png)](KitRows.png)

Use **MODULES** for 16 compact panels at once, or **STEPS** to compare rhythms across lanes. **PATCH** shows the cables.

## Pop out the current view

On macOS press **POP OUT** in the drum toolbar or device strip. From **STEPS** it opens the sequencer at the same row and page. From **MODULES** or the pad grid it opens the modular panels. Your current style, colors, edit field and playback follow setting come across. Change the look in either window independently. Try Chrono lanes on one screen and Retro keys on the other.

[![The same clip in the detached Chrono step editor](KitSteps.png)](KitSteps.png)

- **MODULES** shows one bank. Select a voice to use its two rows of [step keys](DrumKeys.md), synthesis controls, mixer and rack chain. Press **+ FX** on a panel to bring its chain into view.
- **STEPS** gives each sound a lane. Choose **HITS** to paint notes, then **VELOCITY** or **CHANCE** and drag vertically. The highlighted bank follows the first visible row when you scroll. On wider screens, **PAD … GO** brings the selected pad back into view without playing it. The scene and MIDI number appear beside it when space allows. The palette changes key colors. **RETRO** uses raised switches. **CHRONO** shows flat tiles with velocity bars.
- **ROWS** in the Rack window shows a wide panel per loaded sound. Click **INSERTS** for the three built-in effects or **MIXER** for the pad controls. Scroll horizontally to see a wide panel.
- **A–H** select banks across all 128 pads. **PATCH** opens the cable view. Press **POP OUT** in the project to refocus the window on the kit.

The [Rack window](RackWindow.md) can open on a single display. Use **Window → Move to Next Display** to move it. Both windows edit the same patch, notes and undo history. Selecting another scene on the track changes the clip. Select the owning track again before editing its notes if you switch tracks. Closing the window leaves playback running.

## Use the exported plug-in

In a host, put Drum Station on a MIDI track and write the pattern in the host’s editor. The stereo plug-in keeps the pads, mixer, built-in effects and selected voice in its window. Individual drum instruments have **PREVIEW** for auditioning without a clip. The sequencer, second Rack window and patch buses A–D live in the Symbiosis project.

## Add a rack processor to one pad

1. Load a voice or drop a sample onto a pad in the project. In **DRUMS → MODULES** drag an audio effect, a compatible rack processor, an effect plug-in, an effect Protein or a saved group onto that pad. A drum synth or sample replaces the sound. An effect extends the chain.
2. For an existing module, leave it unpatched on the same track. In **AVAILABLE IN RACK** use the arrows to choose it, then **ATTACH**. For a custom group, expose one audio input and one audio output with a connected path through the group.
3. Click the processor name to reach its controls in Rack. **DETACH** takes that processor out of the pad path and leaves it on the rack. The chain arrows select a processor. Edit complex splits and feedback in **PATCH**.
4. Choose **Main** or **A–D** on the selected pad. The signal passes through the voice, three built-in inserts, pad mixer and up to 32 rack processors, then reaches the chosen bus destinations. The rack processors use ordinary cables saved in the song. Swapping pads moves their chains. Copying a sound onto a wired pad keeps that pad’s existing chain and routing.

An unpatched bus falls back to Main. A cable to a muted mixer still counts as connected. Use the **OUTPUT** buttons or the **BUS** selector to change a chained pad’s destination. The app rewires the chain when you change routing or bus cables. Audio-rate automation of BUS cannot repatch a chain. If you customize the wiring by hand, continue editing those branches in **PATCH**.

## Choose the patch

| Start with | How the signal travels |
| --- | --- |
| [Hybrid 16](../Instruments/Drums/Hybrid%2016.symbiosis) | One Drum Station distributes notes by pad and runs the choke groups, inserts and mixer. A, B, C and D feed four inputs of a Tributary mixer. Main stays connected to the channel. |
| [Hybrid Patch](../Instruments/Drums/Hybrid%20Patch.symbiosis) | Sixteen independent rack modules each listen to one key from the track. Every group of four feeds a separate Tributary. The four mixers sum into the channel. Open **Rack** to move any of the 38 cables. The standalone modules ring independently. |
| [Foundry 16](../Instruments/Drums/Foundry%2016.symbiosis) | [Six new percussion circuits](Foundry.md) in sixteen tunings, including a choking hat set and three pitched toms. |
| [Studio 94](../Instruments/Drums/Studio%2094.symbiosis) | One instance of every drum synth. Use A–F to browse 94 voices. The last two banks are free. |
| [Sample 8](../Instruments/Drums/Sample%208.symbiosis) | Eight Wolf 16 samplers. Drop a sound onto a pad to replace its built-in hit. |

The **Hybrid 16** project includes the mixer and cables. Loading the device preset inside an existing track keeps that track's downstream routing. Its pads start on Main.

### Try a parallel mix

In Hybrid 16, the default groups are A for kicks, B for snare, rim, clap and wires, C for toms and ring percussion and D for hats and cymbals. Leave the drum channel running dry. In **PATCH**, connect another cable from B to a reverb at fully wet, then connect its output to the channel. The existing B cable to Tributary keeps the dry sound. Change the wet return level independently.

## Build from single modules

Open **Drums → Drum synths**. Add **Hybrid Kick X1**, **Hybrid Snare X1**, **Hybrid Tom X1** and **Hybrid Hat X1** individually. Connect the drum lane to **Notes** on all four. Set **KEY** to 36, 38, 41 and 42 respectively. Patch each **Out** to a different Tributary input and connect the mixer to the channel. The keys on each instrument now write its assigned pitch. A standalone **KEY** of zero accepts every note. Use separate lanes or assign keys to avoid triggering multiple voices at once.

Each new voice also accepts **Gate**, **Velo** and **Pitch** for modular control. In a kit the pad supplies the note and velocity. Use standalone modules when you want separate trigger or CV cables for each voice. [Browse all models and kits](../Instruments/Drums/README.md).
