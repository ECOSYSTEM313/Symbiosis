# Upgrading clip editing

Written for: developers who will build the next clip-editing steps in Symbiosis.

This document takes the clip-editing feature list from Ableton Live, Bitwig Studio, FL Studio, Logic Pro, Cubase, Studio One, Pro Tools and Reason, and checks each item against this repository. For each one it says what is built, where it lives, and what is missing. The list is a source of ideas only. We build native Zig code and do not copy another product's code, names or assets, in line with [outside projects are inspiration](GUIDE.md) and [OPEN_SOURCE_DAWS.md](OPEN_SOURCE_DAWS.md).

The status words mean:

- **Built**: the behaviour exists and the guide describes it.
- **Partial**: part of the behaviour exists, or it exists only in one view.
- **Missing**: no code or guide entry found.

## Where clip editing lives today

| Part | File | Notes |
| --- | --- | --- |
| Clip data for an audio clip | [tape.zig](../src/rack/tape.zig) | `Tape.Clip`: `warp`, `gain`, `fade_in`, `fade_out`, `shape`, `transpose`, `cents`, `reverse`, `loop`, `steps`, `chop`, `stop`, `filter`. |
| Clip data for a MIDI clip | [track.zig](../src/rack/track.zig) | `Track.Clip` and `Track.Played`: notes with `start`, `length`, `lane`, `pitch`, `velocity`, `chance`, `condition`, `repeats`, `offset`, `touch`. |
| Saved clip data | [project.zig](../src/app/project.zig) | Grid clips keep `then`, `launch`, `link`, `arranged`. Saved fields are versioned, so add new fields with a version bump. |
| Clip menu commands | [menus.zig](../src/app/menus.zig) | Edit, Create and View menus. |
| Piano roll edits | [notes.zig](../src/app/ui/notes.zig) | Move, stretch, velocity, marquee, copy, paste, `shift`, `stabs`, `fitted` (scale). |
| Piano roll tools | [notes.zig](../src/app/ui/notes.zig) `Tool`, [note_tool_tests.zig](../src/app/ui/note_tool_tests.zig) | `shorter`, `longer`, `quarters`, `offbeats`, `tresillo`, `clave`. |
| Warp and pins | [warp.zig](../src/app/warp.zig), [pins.zig](../src/app/pins.zig), [align.zig](../src/app/align.zig) | Onset detection and warp markers. |
| Slicing | [slicer.zig](../src/app/slicer.zig) | Cuts an audio clip into pads of a drum rack. |
| Takes and comping | [takes.zig](../src/app/takes.zig) | Audio take lanes. |
| Linked clips | [linked.zig](../src/app/linked.zig) | Shared name, notes or sound, knobs and length. |
| Clip launch and follow | [session.zig](../src/app/session.zig) | Launch timing, `THEN` (follow actions). |
| Timeline edits | [timeline.zig](../src/app/timeline.zig), [ui/timeline.zig](../src/app/ui/timeline.zig) | Trim, crop, ripple, insert, crossfades. |
| Audio-to-notes | [starling.zig](../src/app/starling.zig) | Notes from a sound. |
| Clip export | [bounce.zig](../src/app/bounce.zig) | Exports a clip or a row. |

**Rules that matter when you change clip data.** The audio thread owns the clip data in [track.zig](../src/rack/track.zig) except where a comment says otherwise. Anything a clip shares with other clips (linked clips) must be settled in the same undo step. The same clip must sound the same in playback and in export, so chance uses the pass number and not a random seed. Tests sit next to the code as `*_tests.zig`. When you run a single test, the filter takes one word, so pick a word that is unique to your test name.

## Feature by feature

### Core clip manipulation

| Feature from the list | Status | Where it is | What is missing |
| --- | --- | --- | --- |
| Split (razor cut) | Partial | `Split`, key E, in [menus.zig](../src/app/menus.zig) | Check its handler before you rely on it for grid clips. Document the behaviour in the [guide](GUIDE.md#clips-and-tracks). |
| Trim and resize | Built | Title ends of timeline blocks, [timeline UI](../src/app/ui/timeline.zig) | Grid clips change length with the ruler, not with their edges on the timeline. |
| Non-destructive editing | Built | Sample files never change. Edits live in `Tape.Clip` and are computed while playing. | None. Keep it this way. |
| Slide content inside a clip | Partial | Start offset of a take (`from`), sampler offset per hit (`offset`) | No clip-level loop offset in the clip editor. This is the first item in the next step. |
| Ripple editing | Partial | Timeline ripple, insert, trim and crop, [GUIDE](GUIDE.md#the-timeline) | Dragging a clip edge does not shift the neighbours. Only the timeline commands do. |

### Slicing, warping and stretching

| Feature | Status | Where it is | What is missing |
| --- | --- | --- | --- |
| Slice by onsets (attacks) | Built | `SLICE` with **ATTACKS**, [slicer.zig](../src/app/slicer.zig), [guide](GUIDE.md#slices) | Slice to MIDI clips for editing in the piano roll is already there. Slice at a fixed grid is built too. |
| Slice at beat grid | Built | `1/16`, `1/8`, beat, bar in the slice dialog | None. |
| Warp markers | Built | Pins, `TO GRID`, double click on the wave, [warp.zig](../src/app/warp.zig) | Quantize all pins to a grid in one step. |
| Warp modes | Built | Off, Re-pitch, Beats, Tones, Texture, Mix in `Tape.Warp` | None. |
| Transpose and cents | Built | `transpose`, `cents` in `Tape.Clip` | None. |
| High-quality resampling mode | Missing | Re-pitch and the warp modes are the only choices | A quality choice is open. [OPEN_SOURCE_DAWS.md](OPEN_SOURCE_DAWS.md) item 10 covers better stretching. |
| Free scaling of content | Partial | Warp modes stretch content to the clip length | No way to scale content separately from the loop length. |

### Looping and instancing

| Feature | Status | Where it is | What is missing |
| --- | --- | --- | --- |
| Linked clips | Built | **Duplicate as Linked Clip**, [linked.zig](../src/app/linked.zig) | Timeline blocks are not linked. This is open in [READINESS](READINESS.md). |
| Loop length | Built | Ruler end on MIDI clips (one sixteenth to 64 bars), `steps` on audio | None. |
| Loop offset | Missing | Partial, see above | A clip-level offset that moves where the loop starts in the source. |
| Quick loop by dragging an edge | Missing | Not in the guide | Drag the top edge of a clip to create repeats. |
| Auto-crossfade | Built | **Automatic Crossfades**, [menus.zig](../src/app/menus.zig), [guide](GUIDE.md#fades-between-audio-blocks) | Only timeline audio blocks, not grid clips. |

### MIDI clip editing

| Feature | Status | Where it is | What is missing |
| --- | --- | --- | --- |
| Scale-aware editing | Built | **KEY** in the piano roll, `fitted()` in [notes.zig](../src/app/ui/notes.zig) | None. |
| Stretch notes | Built | Resize grip (`How.stretch`), **LEN−** and **LEN+** (`Tool.shorter`, `Tool.longer`) | None. |
| Repeat a chord | Built | `stabs` in [notes.zig](../src/app/ui/notes.zig): quarters, offbeats, tresillo, clave | None. |
| Legato | Missing | Notes can be resized, but no command joins them | A command that lengthens each note to the next start in the same voice. `Track.Played` has `length`, so the change is local. |
| Reverse notes | Missing | None | A reverse in time for the marked notes. |
| Humanize | Partial | Tracker has `LATE` per hit, and `chance` on notes | No randomised timing or velocity command for a selection. |
| Add interval | Missing | The chord repeat tools are fixed patterns | A command that adds a note at a set number of semitones or scale steps. |
| Generated notes | Built | Styles, **NEW SEED**, row key, [guide](GUIDE.md#midi-clips) | None. Generated notes follow the row key. |

### Clip automation

| Feature | Status | Where it is | What is missing |
| --- | --- | --- | --- |
| Clip automation | Built | Clip lanes, [guide](GUIDE.md#automation) | None. |
| Automation follows the clip | Built | Clip lanes move with their clip | Not checked whether an automation edit reaches linked copies. Check before you rely on it. |
| Sample-accurate automation | Unknown | Not documented, not measured | Measure before you claim it. |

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
| Healing separated clips | Missing | Edit commands have no rejoin | A command that joins audio blocks that were cut from one take, with the fades kept. |
| Clip looping for comping | Partial | **Loop This Part** (`L`) and segments in the piano roll | Partial loops in a take cannot be rearranged. |

### Specialised tools

| Feature | Status | Where it is | What is missing |
| --- | --- | --- | --- |
| Audio to MIDI | Built | [Notes from a sound](GUIDE.md#notes-from-a-sound), [starling.zig](../src/app/starling.zig) | None. |
| Clip gain | Built | `gain` in `Tape.Clip` | None. |
| Normalise a clip | Missing | Not found for audio clips | One command that sets `gain` from the peak of the clip, undoable. |
| External sample editor | Missing | Not in the guide | Open the clip's file in the user's editor and reload it on return. Check file-watching first. |
| Destructive editing | Built | **Turn Track into Sound** and **Freeze**, [freeze.zig](../src/app/freeze.zig) | Reverse in place is not offered. Use the sound commands instead. |
| Bounce a clip | Built | [bounce.zig](../src/app/bounce.zig) | None. |

## What to build next, by value for the effort

This order is a recommendation, ranked by value against effort. It is not yet in [FEATURE_PROPOSALS.md](FEATURE_PROPOSALS.md). If the owner's order there conflicts with it, follow the owner's order.

1. **Note commands for the piano roll: legato, reverse, humanize, add interval.** Small. Add to the `Tool` enum in [notes.zig](../src/app/ui/notes.zig) and test them in [note_tool_tests.zig](../src/app/ui/note_tool_tests.zig). Each command is one undo step, like the chord repeat.
2. **Normalise a clip.** Small. One command that sets `gain` from the peak. Measure the peak on the audio thread's copy, or on the file when it is loaded.
3. **Clip-level loop offset.** Small to medium. A field in `Tape.Clip` and in the saved project. This needs a version bump in [project.zig](../src/app/project.zig).
4. **Heal separated audio blocks.** Medium. Reuse the take lanes in [takes.zig](../src/app/takes.zig).
5. **Edge drag that ripples the neighbours.** Medium. Reuse the timeline ripple in [timeline.zig](../src/app/timeline.zig).
6. **Quick loop by dragging an edge.** Medium. Creates linked copies, so it depends on [linked.zig](../src/app/linked.zig).
7. **Clip edit in an external editor.** Large. Needs file watching and a reload path. Keep it behind a setting.

Other DAWs' designs are comparisons only. Where an item here matches a product's behaviour, the design, names and code stay ours.

## Before you call a step done

- Build the app as well as the tests. The window code is only checked by building it.
- Check that the change saves and loads, and that a project from the previous version still opens.
- Check that the change is in the [guide](GUIDE.md), and that the one-page [README](../README.md) still points to it.
- Note the result in [READINESS.md](READINESS.md) if the item was on its list.
