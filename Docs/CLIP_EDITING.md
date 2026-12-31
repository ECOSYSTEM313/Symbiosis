# Upgrading clip editing

Written for: developers who will build the next clip-editing steps in Symbiosis.

This document takes the clip-editing feature list from Ableton Live, Bitwig Studio, FL Studio, Logic Pro, Cubase, Studio One, Pro Tools and Reason, and checks each item against this repository. For each one it says what is built, where it lives, and what is missing. The list is a source of ideas only. We build native Zig code and do not copy another product's code, names or assets, as with the other DAWs in [OPEN_SOURCE_DAWS.md](OPEN_SOURCE_DAWS.md).

The entries were checked against the code on 31 December 2026, and the first three steps of the list at the end were built that day.

The status words mean:

- **Built**: the behaviour exists and the guide describes it.
- **Partial**: part of the behaviour exists, or it exists only in one view.
- **Missing**: no code or guide entry found.

## Where clip editing lives today

| Part | File | Notes |
| --- | --- | --- |
| Clip data for an audio clip | [tape.zig](../src/rack/tape.zig) | `Tape.Clip`: `warp`, `gain`, `fade_in`, `fade_out`, `shape`, `transpose`, `cents`, `reverse`, `loop`, `steps`, `chop`, `stop`, `filter`. |
| Clip data for a MIDI clip | [track.zig](../src/rack/track.zig) | `Track.Clip` and `Track.Played`: notes with `start`, `length`, `lane`, `pitch`, `velocity`, `chance`, `condition`, `repeats`, `offset`, `touch`. |
| Saved clip data | [project.zig](../src/app/project.zig) | Grid clips keep `then`, `launch`, `link`, `arranged`. The version of a file follows from what the song uses. A new field raises it only for songs that use it, so that all others still open in older versions. |
| Clip menu commands | [menus.zig](../src/app/menus.zig) | Edit, Create and View menus. |
| Piano roll edits | [notes.zig](../src/app/ui/notes.zig) | Move, stretch, velocity, marquee, copy, paste, `shift`, `stabs`, `fitted` (scale). |
| Piano roll tools | [notes.zig](../src/app/ui/notes.zig) `Tool`, [note_tool_tests.zig](../src/app/ui/note_tool_tests.zig) | `shorter`, `longer`, `quarters`, `offbeats`, `tresillo`, `clave`, `legato`, `reverse`, `humanize`, `third`, `fifth`, `octave`. |
| Warp and pins | [warp.zig](../src/app/warp.zig), [pins.zig](../src/app/pins.zig), [align.zig](../src/app/align.zig) | Onset detection and warp markers. |
| Slicing | [slicer.zig](../src/app/slicer.zig) | Cuts an audio clip into pads of a drum rack. |
| Takes and comping | [takes.zig](../src/app/takes.zig) | Audio take lanes. |
| Linked clips | [linked.zig](../src/app/linked.zig) | Shared name, notes or sound, knobs and length. |
| Clip launch and follow | [session.zig](../src/app/session.zig) | Launch timing, `THEN` (follow actions). |
| Timeline edits | [timeline.zig](../src/app/timeline.zig), [ui/timeline.zig](../src/app/ui/timeline.zig) | Split, join, trim, crop, ripple, insert, crossfades. |
| Audio-to-notes | [starling.zig](../src/app/starling.zig) | Notes from a sound. |
| Clip export | [bounce.zig](../src/app/bounce.zig) | Exports a clip or a row. |

**Rules that matter when you change clip data.** The main thread edits its own copy of a clip, and `s.commit()` hands a new copy to the audio thread. Never write into what the audio thread plays. On the timeline, blocks share what they hold until one is edited, so change it through `Timeline.bench`. Anything a clip shares with other clips (linked clips) must be settled in the same undo step. The same clip must sound the same in playback and in export, so chance uses the pass number and not a random seed. Tests sit next to the code as `*_tests.zig`. When you run a single test, the filter takes one word, so pick a word that is unique to your test name.

## Feature by feature

### Core clip manipulation

| Feature from the list | Status | Where it is | What is missing |
| --- | --- | --- | --- |
| Split (razor cut) | Built | **⌘E** on the timeline, [guide](GUIDE.md#keys-on-the-timeline) | Grid clips are not cut. The command says so there. |
| Trim and resize | Built | Title ends of timeline blocks, [timeline UI](../src/app/ui/timeline.zig) | Grid clips change length with the ruler, not with their edges on the timeline. |
| Non-destructive editing | Built | Sample files never change. Edits live in `Tape.Clip` and are computed while playing. | None. Keep it this way. |
| Slide content inside a clip | Built | Drag the wave to begin elsewhere in the sound (`Take.from`). A timeline block has an offset of its own (`Block.from`). | An intro that plays once before the loop begins. |
| Ripple editing | Partial | Timeline ripple, insert, trim and crop, [GUIDE](GUIDE.md#the-timeline) | Dragging a clip edge does not shift the neighbours. Only the timeline commands do. |

### Slicing, warping and stretching

| Feature | Status | Where it is | What is missing |
| --- | --- | --- | --- |
| Slice by onsets (attacks) | Built | `SLICE` with **ATTACKS**, [slicer.zig](../src/app/slicer.zig), [guide](GUIDE.md#slices) | Slice to MIDI clips for editing in the piano roll is already there. Slice at a fixed grid is built too. |
| Slice at beat grid | Built | `1/16`, `1/8`, beat, bar in the slice dialog | None. |
| Warp markers | Built | Pins, `TO GRID`, double click on the wave, [warp.zig](../src/app/warp.zig) | Quantize all pins to a grid in one step. |
| Warp modes | Built | Off, Re-pitch, Beats, Tones, Texture, Mix in `Tape.Warp` | None. |
| Transpose and cents | Built | `transpose`, `cents` in `Tape.Clip` | None. |
| High-quality resampling | Built | `Head.read` in [tape.zig](../src/rack/tape.zig): 16 points, and the pitches that would fold back are filtered out | None. There is no choice, because there is no cheap mode. |
| Free scaling of content | Partial | Warp modes stretch content to the clip length | No way to scale content separately from the loop length. |

### Looping and instancing

| Feature | Status | Where it is | What is missing |
| --- | --- | --- | --- |
| Linked clips | Built | **Duplicate as Linked Clip**, [linked.zig](../src/app/linked.zig) | Timeline blocks are not linked. This is open in [FEATURE_PROPOSALS.md](FEATURE_PROPOSALS.md). |
| Loop length | Built | Ruler end on MIDI clips (one sixteenth to 64 bars), `steps` on audio | None. |
| Loop offset | Partial | The loop begins where the clip begins in the sound, see above | A loop that begins later than the clip. |
| Quick loop by dragging an edge | Built | Drag the end of a timeline block. What goes round is repeated as far as you drag. | None. |
| Auto-crossfade | Built | **Automatic Crossfades**, [menus.zig](../src/app/menus.zig), [guide](GUIDE.md#fades-between-audio-blocks) | Only timeline audio blocks, not grid clips. |

### MIDI clip editing

| Feature | Status | Where it is | What is missing |
| --- | --- | --- | --- |
| Scale-aware editing | Built | **KEY** in the piano roll, `fitted()` in [notes.zig](../src/app/ui/notes.zig) | None. |
| Stretch notes | Built | Resize grip (`How.stretch`), **LEN−** and **LEN+** (`Tool.shorter`, `Tool.longer`) | None. |
| Repeat a chord | Built | `stabs` in [notes.zig](../src/app/ui/notes.zig): quarters, offbeats, tresillo, clave | None. |
| Legato | Built | **LEGATO** or `5` | None. |
| Reverse notes | Built | **REVERSE** or `6`. On drums the hits trade places, elsewhere the ends become the starts. | Pressure and bends inside a note keep their direction. |
| Humanize | Built | **HUMANIZE** or `7`, half as much with Shift. It is written into the notes, so playback and export agree. | A choice of how much. |
| Add interval | Built | **3RD**, **5TH**, **OCT** or `8`, `9`, `0`, below with Shift. With **KEY** on, each note gets the interval of the scale. | Other intervals. |
| Generated notes | Built | Styles, **NEW SEED**, row key, [guide](GUIDE.md#midi-clips) | None. Generated notes follow the row key. |

### Clip automation

| Feature | Status | Where it is | What is missing |
| --- | --- | --- | --- |
| Clip automation | Built | Clip lanes, [guide](GUIDE.md#automation) | None. |
| Automation follows the clip | Built | Clip lanes move with their clip, and linked clips share them: `linked.zig` copies the whole clip with its curves | None. |
| Sample-accurate automation | Missing | A knob is set once for each audio block ([ride_tests.zig](../src/rack/ride_tests.zig)) | Find out whether anybody can hear it before you change that. |

### Clip launching

| Feature | Status | Where it is | What is missing |
| --- | --- | --- | --- |
| Session view | Built | [session.zig](../src/app/session.zig), [guide](GUIDE.md#the-window) | None. |
| Scene launching | Built | ▶ in the Master column launches a row | None. |
| Follow actions | Built | `THEN` above a clip: repeats, STOP, NEXT, PREVIOUS, FIRST, LAST, ANY, OTHER, with a chance | None. Launch timing is per clip and built. |

### Comping and takes

| Feature | Status | Where it is | What is missing |
| --- | --- | --- | --- |
| Take separation and audition | Built | Audio take lanes, [takes.zig](../src/app/takes.zig) | Audio and MIDI takes in one lane. |
| Healing separated clips | Built | **Join** in the Edit menu, or `J` on the timeline | Halves that were changed since the cut stay apart. |
| Clip looping for comping | Partial | **Loop This Part** (`L`) and segments in the piano roll | Partial loops in a take cannot be rearranged. |

### Specialised tools

| Feature | Status | Where it is | What is missing |
| --- | --- | --- | --- |
| Audio to MIDI | Built | [Notes from a sound](GUIDE.md#notes-from-a-sound), [starling.zig](../src/app/starling.zig) | None. |
| Clip gain | Built | `gain` in `Tape.Clip` | None. |
| Normalise a clip | Built | **NORMALIZE**, `Clip.loudest` in [tape.zig](../src/rack/tape.zig) | Gain moves in whole decibels, so the peak can end up to 1 dB low. Matching loudness instead of peaks. |
| External sample editor | Missing | Not in the guide | Open the clip's file in the user's editor and reload it on return. Check file-watching first. |
| Destructive editing | Built | **Turn Track into Sound** and **Freeze**, [freeze.zig](../src/app/freeze.zig) | Reverse in place is not offered. Use the sound commands instead. |
| Bounce a clip | Built | [bounce.zig](../src/app/bounce.zig) | None. |

## What to build next, by value for the effort

This order is a recommendation, ranked by value against effort. If it conflicts with the owner's order in [FEATURE_PROPOSALS.md](FEATURE_PROPOSALS.md), follow that one.

**Built on 31 December 2026:** the note commands, **Join** and **NORMALIZE**.

1. **An edge drag that ripples the neighbours.** Medium. Reuse the timeline ripple in [timeline.zig](../src/app/timeline.zig).
2. **Linked blocks on the timeline.** Medium to large. Blocks already share what they hold until one of them is edited (`Leaf`, `Bench`). What is missing is a link that survives the edit, is saved, and is shown.
3. **An intro before the loop.** Medium. It needs a saved field and a change in how playback counts rounds.
4. **Matching loudness across clips.** Small to medium. Normalize only looks at peaks.

Left out for now: an external sample editor. It needs file watching and a way to load a sound again, and most of what it is used for is in the clip already.

Other DAWs' designs are comparisons only. Where an item here matches a product's behaviour, the design, names and code stay ours.

## Before you call a step done

- Build the app as well as the tests. The window code is only checked by building it.
- Check that the change saves and loads, and that a project from the previous version still opens.
- Check that the change is in the [guide](GUIDE.md), and that the one-page [README](../README.md) still points to it.
- Note the result in [READINESS.md](READINESS.md) if the item was on its list.
