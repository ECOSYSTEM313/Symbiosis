# Moving a song between DAWs

Use a `.dawproject` file to exchange the editable parts of a song. Keep your
`.symbiosis` project for the full rack, recordings, controller mappings and
versions. The converter reads and writes a subset of
[DAWproject 1.0](https://github.com/bitwig/dawproject#format-specification).

## Bring a song into Symbiosis

1. In the source DAW, export a DAWproject file with the recordings embedded.
   Print any instrument or effect whose exact sound matters to an audio track.
2. Choose **File → Import DAWproject…** or **File → Open…**. You can also
   drop one archive anywhere in the window.
3. Review the track, clip, note and file counts. The report lists missing audio,
   substitutions and unsupported parts by name or track. It also tells which
   plug-ins open with their saved state, which open with their own defaults and
   which are not installed. You can select and copy the text. **Cancel** leaves the current song open.
4. Choose **Import**. If the current song has edits, Symbiosis asks what to
   do with them. Once the media is ready the new song opens. Use **Save**
   to give it its own native project file.

If an instrument plug-in does not start, the track keeps Coral Reef 12 or DRUM
CANYON, and the line at the bottom of the window names the plug-in.
Unloaded devices stay unloaded. A bypassed effect stays bypassed. When the
only instrument is inactive or bypassed, the replacement track opens muted.
A conflicting VST3 preset cannot select another instrument. The named
plug-in opens with defaults when its state belongs to a different device.

Imported audio lives in `~/Music/Symbiosis/Imports` as stereo floating-point
WAV files. Repeated references share the same recording. An identical copy
already in the library can be reused. If that recording has been edited, the
new one gets a separate file. Keep this folder with your projects or use
**File → Collect Sounds** before moving a native project to another machine.

## Send a song to another DAW

Choose **File → Export DAWproject…**. Review the conversion and choose a
destination. The archive contains the arrangement, occupied scenes, mix,
embedded source recordings and any supported plug-in states. The active
song keeps its name, save location and edits.

For an exact instrument sound, [freeze the track](../README.md#freezing-a-track)
before exporting. The playback track travels as audio. For an exact final mix,
also send a [master or stems](../README.md#export). An exchange file can include
the **whole recording**, including material outside the visible edit, and
plug-in state can reference other files. Check the material before sharing.

## What transfers

| Area | What travels | What to check |
| --- | --- | --- |
| Timeline | Clip positions, lengths, trims, whole loops, audio edge fades and markers | A track has one row of clips. Later overlaps replace earlier material. Crossfades become incoming fades. Nested loops transfer their first pass. |
| Clock | Tempo, steps, linear ramps, supported time signatures and changes | Positions use 960 ticks per quarter note. Meter changes snap to sixteenths. The transport loop, punch range, set order, stage cues and backup assignments stay local. Markers transfer. |
| Grid | Clips at their scene and track positions, including gaps before later scenes | Scenes use numbers. Each cell takes one clip, starting at the beginning. Launch behavior stays local. |
| Notes | Start, duration, pitch, velocity and four native lanes | MIDI channel 10 maps to the drum lane. Other channels fold into four lanes. Without a compatible instrument, drum-only tracks use DRUM CANYON and other note tracks use Coral Reef 12. Reassign the instrument to change the sound. |
| Performance | Sequencer patterns export as notes from the first pass | Note expressions, release velocity, conditional playback, sampler controls, lyrics, chord lanes and controller mappings stay in the original song. |
| Audio | Embedded WAV, AIFF, FLAC and CAF on import. Export writes stereo 32-bit float WAV. Simple warp maps retain their start and rate. | External, missing or unsupported recordings are skipped and listed. Intermediate warp pins, clip processing and alternate takes stay local. Flatten a comp first to include its edits. |
| Mixer | Levels, pan, mute, solo, master level, single-level groups, returns and pre/post sends | Group members must follow their group. Complex routing can fall back to the master. Cue mixes, independent send pan, VCAs and arbitrary patch cables do not transfer. |
| Automation | Track volume, pan and mute on the timeline | Curved fader moves use fitted segments. Clip curves, device automation and modulation assignments stay local. |
| Plug-ins | Export can carry current VST3, CLAP and Audio Unit state when the plug-in supplies it | The receiving host needs a compatible installation. Audio Unit identifiers may differ. Import loads VST3, CLAP and Audio Unit plug-ins that are installed on this computer. It reads VST3 and Audio Unit presets and plain CLAP state. Others are listed and stay out. A plug-in without a state that can be read opens with its own defaults. Snapshots and built-in rack patches stay local. |

The preview checks structure and media headers. Decoding happens after
confirmation, so a damaged recording can still prevent import. A failed
conversion leaves the original archive intact. Audio already copied to the
import library may remain there.

The current limits include 256 tracks including groups and up to four returns,
16 scenes, 1,024 notes per clip, 512 tempo changes and 128 markers. MIDI clips
can span 256 quarter notes and audio clips 2,048 quarter notes. Longer blocks
can repeat shorter clips. Loop periods round up to a sixteenth. Individual
recordings can be up to 12 minutes. For larger projects, split the material
before exchange. The reader limits archive contents to 4,096 entries, 1 GiB
uncompressed in total, 512 MiB per member and 32 MiB per XML document. It also
bounds XML depth, expanded clip references and memory for clip slots.

## Try the example

Open [Exchange Check](Exchange%20Check.dawproject). The preview should show
four tracks, four clips, two notes and one audio file. The master is separate.
The **Band** group contains **Keys & pads** and **Mic**, with a pre-fader send
from the keys to **Room**. The keys have a volume fade and a clip in scene 1.
The **Change** marker marks the end of the ramp from 120 to 90 BPM and the
switch to 3/4. Listen for short clicks on the audio track.

Save the song, export another DAWproject copy and reopen it. To check a second
DAW, open the copy there too. Compare the marker, note positions, loop, two
audio regions, send routing and volume fade. Assign an instrument if the note
track opens silent. Schema checks verify the file structure. They cannot
verify another DAW's playback or plug-in recall.

## Command line and verification

Omit the destination to print the preview. With a destination, the command
prints the report and converts in one pass. The command refuses an existing
output file. Command-line import leaves plug-ins unloaded. Use the File menu
for installed plug-in recall. Export opens the native project with its devices.

```sh
app=zig-out/Symbiosis.app/Contents/MacOS/Symbiosis
"$app" dawproject import "Docs/Exchange Check.dawproject"
"$app" dawproject import "Docs/Exchange Check.dawproject" Check.symbiosis
"$app" dawproject export Check.symbiosis Copy.dawproject
```

Run `zig build test-app -- DAWproject` for the converter tests. After building the
app, run `python3 tests/dawproject.py` for an independent compressed fixture,
native save and reopen, re-export, second import and a comparison of both
rendered timelines in a temporary home folder.
For validation, put Bitwig’s [Project.xsd](https://github.com/bitwig/dawproject/blob/main/Project.xsd)
and [MetaData.xsd](https://github.com/bitwig/dawproject/blob/main/MetaData.xsd)
in one folder and run `python3 tests/dawproject.py --schemas /path/to/folder`.
