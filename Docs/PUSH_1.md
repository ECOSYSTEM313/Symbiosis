# Ableton Push 1 in Symbiosis

[Open the eight-track session](Push%201%20Session.symbiosis) · [Print the one-page control map](Push%201%20Quick%20Reference.pdf) · [Explore the Protein blocks](GUIDE.md#the-lab)

## Connect and try a clip

1. Connect the original Push by USB. In the **MIDI** tab, find **Push User Port**. Enable **NOTES** and **MAP** on that input and **LIGHTS** on the matching output. The surface beside **NOTES** should read **Push**. If the port name differs, choose **Push** by hand.
2. Leave the **Live Port** out of this mapping. Symbiosis requests User mode on connection. If necessary press **User** on the controller. For the port names and mode see [Ableton’s User Mode guide](https://help.ableton.com/hc/en-us/articles/209071249-Push-User-Mode-for-custom-MIDI-mappings).
3. Open the session above and save a working copy. There are eight playable tracks, 48 populated Drum Canyon pads and three rows of named, empty two-bar clips. The clips start silent so you can record your own parts.
4. Press **Session**, hold **Select** and tap the top-left pad to open the first drum clip. Press **Note**, play a drum in the lower left, then tap any step in the top half. Return to **Session**, tap the top-left pad and start **Play** if the transport is stopped. The clip should light up and play your hit.
5. Try **Stop + the first track button**. The other tracks keep playing. Hold **Shift** and press **Stop** to stop all clips.

## What’s in the session

The first column is **Canyon 48**. Select any of the other seven columns and press **Note** to play Slide M3, Vela 08, FM Trio, Drift V8, Glass Reed, Wavetable or Grain. Glass Reed is already a Protein. Click **EDIT** on its panel to see its patch.

| Drum bank | What to try |
| --- | --- |
| A | Start with the kick and snare on pads 1 and 2. Pads 3 and 4 share a choke group. The clap on 13 and Hammerhead on 16 have **LAB+** starters. |
| B | Sixteen Wolf 16 pads use built-in sounds. Select one and turn encoders 6–8 for tune, decay and cutoff. |
| C | Try percussion and effects including Basalt K11 on 5, Scorpion K17 on 8 and Starfall K28 on 15. |

## Session

Columns are tracks. Rows are scenes, starting at the top. The frame in Grid shows the part of the song covered by the pads.

| Control | Action |
| --- | --- |
| Pad | Launch a clip. An empty slot stops that track or starts recording if armed. Tap a recording clip to finish the take. |
| Select + pad or Shift + pad | Open the clip without launching it. |
| Right-side button | Launch the whole scene. Hold Select to choose the row silently. |
| Arrows | Move the frame one track or scene. Hold Shift to move eight. |
| Upper buttons below the screen, CC 20–27 | Select a track. Press the selected group again to fold or unfold it. |
| Lower buttons, CC 102–109 | Toggle mute. Hold Shift for solo. |
| Stop, Mute or Solo + track button or clip pad | Apply that command to one track without launching the clip. |
| Duplicate + pad | Copy to the next free slot in the same column. |
| Delete + pad | Remove a clip that is not recording. |
| Quantize | Cycle the song’s clip launch timing. Individual clips can override it. |
| Play, Record, New, Undo, Tap Tempo, Metronome | Use the corresponding Symbiosis commands. |

A playing clip is green, a queued clip blinks and a recording clip is red. The four display lines show the selection, values, page and bank. Touch an encoder to see the full control name and its value.

## Note on a drum track

| Area | Action |
| --- | --- |
| Bottom left, 4 × 4 | Play and select a drum. The first pad is at the bottom left. **Select + pad** chooses silently. **Mute + pad** and **Solo + pad** change that drum alone. |
| Bottom right, 4 × 4 | Play the selected drum at 16 fixed velocities, from 7 at the bottom left to 127 at the top right. |
| Upper half, 4 × 8 | Toggle steps 1–32 for the selected drum. Read left to right from the top. Use Left and Right for other pages. |
| Right-side buttons, bottom to top | Choose 1/4, 1/4T, 1/8, 1/8T, 1/16, 1/16T, 1/32 or 1/32T. At 1/16 the 32 steps cover two bars of 4/4. |
| Octave, Up/Down or touch strip | Change banks A, B and C. Each contains 16 pads. |
| Accent | Toggle full velocity for the playing pads and new steps. The fixed velocities stay available. |
| Swing | Delay new offbeat steps by up to half a step. Existing hits keep their timing. |

The selection follows Drum Canyon in both directions. White marks the chosen drum, red marks mute, blue marks solo and unused pads stay dark. On older kits with GM aliases, use the original pad for each sound.

**Note** on a drum track selects device controls. The first five encoders adjust level, pan, attack, sustain and choke. The remaining three follow the sound, preferring tuning, decay and tone where available. **In / Out** pages through the rest of its controls. The screen names each one.

On a melodic track **Note** follows the clip’s key and scale. Use the strip for pitch bend, the pads for velocity and pressure, and Octave to transpose the layout.

## Mixer and Lab

- **Session** or **Volume** puts eight track levels on the encoders. **Pan & Send** selects pan, **Browse** selects send A and **Shift + Pan & Send** selects send B. The master and tempo encoders keep their jobs.
- **Track** shows the mixer on the pads. **Fixed Length** opens the separate multi-row steps page.
- **Device** puts the selected device on the encoders. **In / Out** changes banks. **Add Effect / Add Track** steps to the previous or next device.
- **Shift + Device** opens an editable Protein for a device with **LAB+**. In drum Note mode it uses the selected sound. On the template, select **A13** for Clap K04 or **A16** for Hammerhead K24. Both are in the top row of the lower-left square, at opposite ends. Try changing **HANDS** in Rain Clap or **BEND** in Clay Pot. The original sound keeps its cables. Connect the new Protein in Rack to hear it in the song.

## Checking a controller

If only notes work, check **MAP** and the **Push** profile. If the controller responds but stays dark, check **LIGHTS** on the matching User output. Manual MIDI mappings take priority over surface assignments. An encoder contact should show a value without playing a note. Returning to Session while holding a note should still let the note end on release.

The software tests exercise incoming MIDI packets, pad routing, clip and drum edits, changed display rows and disconnects. Physical hardware testing is still open. The mapping uses the [Push 1 MIDI message reference](https://chor.ist/push/midi.html) and [button CC chart](https://chor.ist/push/button-ccs.txt). These assignments are specific to Symbiosis.
