# Working with Push 1 and Symbiosis

[Open the Push build on macOS](Open%20Push%201.command) · [Eight-track session](Push%201%20Session.symbiosis) · [Print the one-page control map](Push%201%20Quick%20Reference.pdf) · [Explore the Protein blocks](GUIDE.md#the-lab)

Use **Session** for clips and **Note** for the selected instrument. On melodic tracks, press **Note** again for the sequencer or **Shift + Note** for a split grid. Press **Session** to get back to the same bank of clips.

The [SH-4d hardware widget](SH-4D.md) uses a dedicated external drum lane. Push follows its 26 pad pitches over two banks. Custom labels on the first 16 pads also appear on the LCD.


## Connect and try a clip

1. Connect the original Push by USB and close any other app using it. On this Mac, double-click **Open Push 1.command** in Docs. It opens the separate Push build with the practice set. You can also open the eight-track session in an updated app. Save a working copy.
2. In the Symbiosis **MIDI** tab, find **Push User Port**. Enable **NOTES** and **MAP** on that input and **LIGHTS** on the matching output. The surface beside **NOTES** should read **Push**. If the port name differs, choose **Push** by hand.
3. Leave the **Live Port** out of this mapping. Symbiosis requests User mode on connection. If necessary press **User** on the controller. See [Ableton’s User Mode guide](https://help.ableton.com/hc/en-us/articles/209071249-Push-User-Mode-for-custom-MIDI-mappings).
4. Press **Session**, hold **Select** and tap the top-left pad to open the first drum clip. Press **Note**, play a drum in the lower left, then tap any step in the top half. Return to **Session**, tap the top-left pad and start **Play** if the transport is stopped. The clip should light up and play your hit.
5. Try **Stop + the first track button**. The other tracks keep playing. Hold **Shift** and press **Stop** to stop all clips.

**For clip launching only**, leave MAP and LIGHTS on. You can turn NOTES off to silence live pad playing, pressure and bend. Session launches still work. Keep NOTES on for the playing examples below.

## Make a two-bar loop

Start from a fresh copy of the practice set. It has eight playable tracks, 48 populated drum pads and three rows of named, empty two-bar clips. The clips start silent.

1. **Drums** — In Session, hold **Select** and tap the first pad in the top row. Press **Note**, then the right-hand **1/16** button. Play the bottom-left kick. On the top half, press the first and fifth pads of each row. That puts a kick on each beat for two bars. Tap any lit step again to erase it.
2. **Melody** — Press **Session**, hold **Select** and tap the second pad in the top row, **A Slide M3**. Press **Note** twice. Tap the bottom-left pad for the first step. Hold another pad on that row and touch a later column to stretch the note. Press **Right** for the next eight steps.
3. **Hear both** — Return to **Session** and press the top scene button on the right. If the transport is stopped, press **Play**. While it loops, hold **Select** and tap the second clip again. Use **Shift + Note** to try a different pitch in the lower half and enter more steps above it.
4. **Make a variation** — Press **Session**, hold **Duplicate** and tap the melody clip. In the untouched template the next free slot is row four, below the three named rows. Use **Select + pad** to edit the copy. Launch just that pad to change the melody over the same drums.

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
| Arrows | Move one track or scene. **Shift + arrows** moves eight tracks or scenes. |
| Octave − / Octave + | **Page down / up** eight scenes. From the top, − shows scenes 9–16 and + returns to 1–8. Track and Session share a bank. |
| In / Out | Page left or right eight tracks. In Device mode these change the encoder bank. Shift + Left / Right still pages tracks in Session. |
| Shift + Session | Open an overview. Each lit pad is an 8 × 8 bank. Each pad column is a track bank and each row is a scene bank. Tap a bank to return without launching, or press Session to leave. |
| Upper buttons below the screen, CC 20–27 | Select a track. Press the selected group again to fold or unfold it. |
| Lower buttons, CC 102–109 | Toggle mute. Hold Shift for solo. |
| Stop, Mute or Solo + track button or clip pad | Apply that command to one track without launching the clip. |
| Duplicate + pad | Copy to the next free slot in the same column. |
| Double | Double the selected MIDI loop in place, including played notes, expression and automation. Undo restores the original. Recording, linked or over-limit clips and partial sequencer patterns are protected. |
| Clip | Reveal the selected clip. On an audio clip, **Shift + Clip** runs Starling Melody and creates a MIDI result. Undo removes the result. |
| Master | Show the master strip. Press again to return. The master encoder still controls output level. |
| Delete + pad | Remove a clip that is not recording. |
| Quantize | Cycle the song’s clip launch timing. Individual clips can override it. |
| Play / Record / New | Start or stop transport, toggle recording on the open track, or create a clip. |
| Shift + Play during playback | Return tracks to timeline playback. |
| Shift + New | Preview recent MIDI on the selected Session track in Recall. Press **Shift + New** again in New Clip mode to keep it in an empty slot. Press Escape to dismiss the preview. |
| Undo / Shift + Undo | Undo / redo. |
| Automation | Toggle recording the performance to the timeline. |
| Tap Tempo / Metronome | Tap the tempo / toggle the click. |

A playing clip pulses green, a queued clip blinks and a recording clip pulses red. An occupied scene at rest is amber, or yellow if selected. Hold Stop, Mute or Solo to check both track button rows. A quantized stop can leave the previous green lamp on until the boundary. Paging leaves selection and playback alone. At the edge of a short bank the last page overlaps the previous one.

The four display lines show the selection, values, page and bank. Touch an encoder to see the full control name and its value.

## Note on a melodic MIDI track

| LCD | How to get there from Session | How to play |
| --- | --- | --- |
| **NOTES** | Press Note | All 64 pads play the clip scale. Start at bottom left. Each step right climbs one scale degree and the next row up starts three degrees higher. The track color marks the root. Use the strip for pitch bend. |
| **MELODY** | Press Note twice | Time goes left to right, eight steps per page. Pitch climbs from the lowest scale degree at the bottom. Stack notes in one column for chords. Another Note press returns to playing. |
| **SPLIT** | Press Shift + Note | Play any of the lower 32 pads to choose a pitch, or hold Select and tap one silently. White marks that pitch. The top 32 pads edit its rhythm, starting at top left. Press Note for the full playing grid. |

**Page by time** with Left and Right, or hold Shift to jump four pages. In MELODY, **Shift + a right-side button** jumps to pages 1–8 from top to bottom. Up and Down or Octave +/− change the pitch range. The LCD shows the page in steps. Changing tracks with the top row follows the instrument, so you can move from melody to drums and back.

**Set the key** by holding **Scales** on a melodic Note or Steps page. Choose a lit pad, watch the LCD, then release Scales. The change applies immediately to the selected MIDI clip. Existing recorded pitches stay in place. A scene-controlled key must be changed at the scene. Open or create a clip first.

| Pad row, counted from the top | Choices from left to right |
| --- | --- |
| 1 | Major, Natural minor, Dorian, Phrygian, Lydian, Mixolydian, Locrian, Harmonic minor |
| 2 | Melodic minor, Minor pentatonic, Major pentatonic, Whole-Half, Half-Whole, Whole Tone, Augmented, Hijaz |
| 3 | Hijazkar, Nikriz, Nawa Athar, Persian, Saba Zamzam, Hirajoshi, Iwato, In Sen |
| 4 | Kumoi, Kumoi Joshi, Chinese Penta, Pelog, Todi Thaat, Marwa Thaat, Poorvi Thaat, Malkauns |
| 5 | Durga, Hamsadhwani |
| 6 | Spacer |
| 7 | G♯, A, A♯, B |
| 8, bottom | C, C♯, D, D♯, E, F, F♯, G |

## Timing, rolls and step editing

- On Note layouts the eight buttons on the right choose the printed rhythm. From the top they are **1/32T, 1/32, 1/16T, 1/16, 1/8T, 1/8, 1/4T, 1/4**. T means triplet. The selection also changes the editor grid.
- Hold **Repeat** and one or more playable pads for a roll. You can also hold a pad first. Change divisions while holding. The first hit plays immediately. Further hits follow the song grid during playback or a local clock while stopped. Release Repeat to end the roll. Clip launches and step buttons stay single presses.
- Tap a step to add a note. Tap its start again to remove it. To tie steps, keep the start held and tap a later step of the same pitch. **Accent** uses full velocity, and **Swing** delays new offbeats. Use **Double** to extend a MIDI clip before editing beyond its end.
- **Fixed Length** opens the separate **STEPS** page. Each row is a pitch or drum, and the eight right buttons select time pages. Return to **Note** for the instrument layout.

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

## Mixer and Lab

- **Session** or **Volume** puts eight track levels on the encoders. **Pan & Send** selects pan, **Browse** selects send A and **Shift + Pan & Send** selects send B. The master and tempo encoders keep their jobs.
- **Track** shows the mixer on the pads. Use the right buttons from the top for level, pan, send A, send B, stop, mute, solo and arm. Each column addresses a track. Press Session to return.
- **Device** puts the selected device on the encoders. **In / Out** changes banks. **Add Effect / Add Track** steps to the previous or next device.
- **Shift + Device** opens an editable Protein for a device with **LAB+**. In drum Note mode it uses the selected sound. On the template, select **A13** for Clap K04 or **A16** for Hammerhead K24. Both are in the top row of the lower-left square, at opposite ends. Try changing **HANDS** in Rain Clap or **BEND** in Clay Pot. The original sound keeps its cables. Connect the new Protein in Rack to hear it in the song.

## Checking a controller

If only notes work, check **MAP** and the **Push** profile. If clips launch but melodic pads stay silent, check **NOTES** and the track selection. If the controller responds but stays dark, check **LIGHTS** on the matching User output. Manual MIDI mappings take priority over surface assignments. An encoder contact should show a value without playing a note. Returning to Session while holding a note should still let the note end on release.

Eight controls were checked on an original Push. The [mapping and test notes](PUSH_1_MAPPING.md) list the measured messages, differences from Ableton Live and the remaining checks. For a standalone light-guided check, close the DAW, select User mode and run [Check Push 1.command](Check%20Push%201.command).

### Rebuild the local macOS app

The launcher uses a separate build so you can keep your current app. From the repository root, run the following if the build is missing or after changing the source.

```sh
CL1/Tools/zig build install -Doptimize=ReleaseSafe -p zig-out/push1
```
