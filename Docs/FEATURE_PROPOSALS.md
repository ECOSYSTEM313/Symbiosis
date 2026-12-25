# Symbiosis Feature Proposals

This document proposes the next features for Symbiosis. The recommendations are
based on the current clip-grid, rack, MIDI, audio, recording, plug-in, history,
and device workflows already implemented in the application.

## Current progress

Recent implementation work has completed or substantially advanced several
items from the original proposal:

| Area | Progress |
| --- | --- |
| Bounce and stem export | Implemented. The application exports the master and stems, including live export, tails, formats, rates, dither, fades, metadata, and command-line rendering |
| Automation | Implemented. Clips can automate knobs, faders, sends, mutes, plug-ins, rack modules and MIDI wheels, with drawing, recording and MIDI mapping |
| Audio takes and comping | Implemented. Audio clips support multiple takes, audible selections, section seams, fades, muting, tidy, flatten and MIDI take controls |
| Patch and export engine | Improved. Plans, module reintegration and outlet taps now support synchronized stem capture and export without changing the live patch |
| Analog modules | Expanded. The rack now includes additional Prophet and Oberheim circuits, including SSM oscillators and filters, CEM devices, vector mixing and vector paths |

## 1. Arrangement timeline

**Description:** Add an optional linear arrangement view beneath or alongside
the clip grid. Clips from the grid become movable blocks on a beat timeline,
with copy, move, duplicate, split, and repeat operations.

**Why it fits:** Symbiosis already has deterministic clip timing and a modular
session model, so an arrangement can be a view over existing clips rather than
a separate playback engine.

**Requirements:**
- Per-track or all-track timeline view
- Scenes or grid clips can be placed at bar and beat positions
- Loop region, punch, count-in, and pre-roll controls
- Clip follow actions and return to the grid view
- Arrangement state included in project saving and undo history
- Timeline playback must preserve rack audio and MIDI timing

**MVP:** Bar-grid blocks, clip move/copy/duplicate, timeline loop, and
solo/mute during playback.

## 2. Bounce and stem export

**Status: Implemented in the current build, with opportunities for further
improvement.**

**Description:** Render the master, individual tracks, or the selected
arrangement range to audio files.

**Why it fits:** Symbiosis has mature audio effects and a 32-bit recording
pipeline, but it does not expose a complete offline export workflow.

**Requirements:**
- WAV, AIFF, FLAC, and M4A where supported by macOS
- 16, 24, and 32-bit formats with selectable sample rates
- Real-time or offline render modes
- Normalize, tail, and fade controls
- Stem export with file names derived from track and clip names
- Optional embed of tempo, marker, and loop metadata
- Export progress and cancellation

**Next improvements:** Per-track export presets, batch scene presets,
project/clip marker round-trip, and louder/darker file-name collision
handling.

## 3. Audio take lanes and comping

**Status: Implemented in the current build.**

**Description:** Record multiple passes for an audio clip and keep them in
take lanes. Users can audition takes and create a comp from the best sections.

**Why it fits:** Audio recording is already bar-aligned and quantized. Reusing
the current recording and sound-clip system allows take lanes to remain
non-destructive.

**Requirements:**
- Automatic take numbering for repeated recordings
- Take lanes that appear inside a clip
- Audition, mute, and favorite actions
- Split and drag boundaries to build a comp
- Export or flatten the comp to a new sound clip
- Crossfade control for comp boundaries
- Recorded takes retained in project bundles

**Next improvements:** Pool-level comp history, crossfade-envelope editing,
take colour labels, and comp versions that can be recalled or compared.

## 4. Automation lanes

**Status: Implemented as clip automation in the current build.**

**Description:** Add clip and timeline lanes for parameter, mixer, send, and
MIDI automation with drawable curves.

**Why it fits:** The piano-roll curve editor and the existing parameter system
already establish a strong interaction model. Automation should share those
curve, undo, and MIDI-recording foundations.

**Requirements:**
- Reveal automation by device, mixer channel, rack module, or clip
- Step, ramp, curve, and freehand drawing
- Snap to bar, beat, or nearest step
- Parameter-value readout and click-to-set initial value
- Automation modes: read, touch, latch, and off
- Preserve automation in project files and arrangement playback

**Next improvements:** Automation independent of a clip, range/lane groups,
curve preset libraries, and MIDI or keyboard assisted curve editing.

## 5. Session snapshots and variation banks

**Description:** Let users capture named snapshots of the entire session,
including mixer levels, sends, MIDI patterns, rack settings, and scene state.
Snapshots can be recalled live or morphed into longer transitions.

**Why it fits:** Symbiosis already stores performance macros and scenes, and
projects already have a complete history and undo model.

**Requirements:**
- Capture, recall, rename, and delete snapshots
- Per-snapshot inclusion filters
- Morph time and optional snap-to-beat recall
- Compare snapshots visually
- Keyboard and MIDI remote recall
- Snapshot history integration for undo and redo

**MVP:** Four named snapshots containing all mixer and rack parameter values.

## 6. Project templates and quick starts

**Description:** Add reusable session templates for common workflows such as
beat making, live performance, score sketching, podcasting, and sound design.

**Why it fits:** Projects are modular from creation onward, making templates
especially useful for quickly establishing tracks, devices, routing, and
recording sources.

**Requirements:**
- Built-in templates with a preview
- User-created templates
- Template options for tempo, track count, rack setup, and I/O
- Templates that retain sample and plug-in settings
- Missing plug-ins retained as placeholders
- Optional template folders in the browser

**MVP:** A template picker on startup and save/reuse of the current session
as a template.

## 7. Live performance cues and section control

**Description:** Expand scene launching into a performance mode with named
song sections, cue counts, follow actions, and hands-off playback.

**Why it fits:** Session clips, scenes, macros, pads, and external clock
controls already support performance workflows.

**Requirements:**
- Named sections containing scenes and arrangement markers
- Cue points, count-in, and pre-roll
- Clip and scene follow actions
- Next, previous, and loop-current-section commands
- Safety guards for stop and destructive commands
- Large performance display
- MIDI mapping for all section controls

**MVP:** Named sections, next-section launch, and section repeat.

## 8. Device and plug-in health dashboard

**Description:** Show a consolidated diagnostics panel for audio devices,
external MIDI, plug-ins, CPU load, memory use, sample latency, and dropped
callbacks.

**Why it fits:** Symbiosis already reports audio callback load and plug-in
scan or process state. A unified view would make those systems easier to
troubleshoot.

**Requirements:**
- Live CPU and audio callback meters
- Input and output device information
- Current sample rate and buffer size
- Plug-in state and process health
- MIDI clock source and synchronization offset
- Exportable diagnostics summary
- Warning thresholds without interrupting playback

**MVP:** CPU meter, callback overload indicator, current I/O sample rate,
buffer size, and plug-in missing/crashed state.

## 9. Versioned project backups

**Description:** Keep automatic local backups and a project-side version
timeline so users can compare or recover a previous save.

**Why it fits:** The undo system protects the current session within memory,
but on-disk project recovery is limited to the last saved file.

**Requirements:**
- Automatic timed snapshots
- Labelled manual milestones
- Preview and restore a project backup
- Configurable backup count and interval
- Preserve embedded audio and plug-in state
- Never block saving or playback

**MVP:** Automatic backups beside the project and restore from a backup
browser.

## 10. AI-assisted pattern and arrangement tools

**Description:** Add opt-in generative actions to create or refine patterns
without replacing the deterministic sequencer.

**Why it fits:** The sequencer already has seeds, styles, song parts,
deterministic random generation, and lane-level densities.

**Requirements:**
- Generate or vary melody, bass, chords, drums, and velocities
- Keep the same seed and settings for deterministic reproduction
- Humanize, thin, intensify, or reharmonize selected regions
- Preview before applying
- Apply as a normal editable gesture that supports undo
- Optional on-device processing with no automatic network upload

**MVP:** Generate a new variation from a selected pattern and undo in one
gesture.

## 11. Track groups and nested buses

**Description:** Add track groups that own a shared mixer strip and can route
drums, vocals, instruments, buses, or VCA-style control together.

**Why it fits:** The rack already models mixer channels and returns, and the
grid has up to sixteen tracks. A group would expose that existing graph more
clearly and reduce repeated routing.

**Requirements:**
- Group creation and colour assignment
- Nested group routing with clear cycle prevention
- Shared mute, solo, level and pan controls
- Optional VCA-style control that does not change signal routing
- Group effects inserted before the output bus
- Group state included in clips, projects and undo history
- MIDI mapping for group controls

**MVP:** One level of named groups with shared mute, solo and volume.

## 12. Audio warp markers and tempo maps

**Description:** Extend audio clips with beat and bar warp markers and allow
the project to follow a tempo map with gradual or discrete tempo changes.

**Why it fits:** Audio clips already support several warp modes, pitch,
reverse and loop behaviour. The main missing production layer is a visual
map of where sound events align to the song.

**Requirements:**
- Add, move and remove warp markers in the audio editor
- Beat, bar and transient alignment modes
- Tempo-map points at bar or tick positions
- Smooth tempo ramps and hard tempo changes
- Automatic transient detection
- Clips update from the tempo map without replacing their sound files
- Preserve marker and tempo-map state in project files

**MVP:** Manual warp markers plus editable tempo points.

## 13. Ableton Link and MTC

**Description:** Add Ableton Link as a synchronization source and add MIDI
Time Code as an input/output mode.

**Why it fits:** Symbiosis already has a clock line, external MIDI clock
support and precise audio/MIDI timing compensation.

**Requirements:**
- Enable or disable Link discovery and session participation
- Quantized launch and configurable Link quantum
- Show peer count and shared tempo
- MTC input with start, stop and seek
- MTC output synchronized to export and playback
- Smooth handoff between Link, MTC and MIDI clock

**MVP:** Ableton Link as a tempo source with bar-launch quantization.

## 14. MPE and per-note expression

**Description:** Add MIDI Polyphonic Expression support for pitch, pressure,
timbre and slide on compatible devices.

**Why it fits:** The rack already represents pitch, gate and pressure for
polyphonic voices, while MIDI and the SH-101 have a foundation for wheels
and expression.

**Requirements:**
- Configurable MPE member and master channels
- Per-note pitch bend and pressure
- Timbre routed to modulation or an assignable rack jack
- Per-note expression visible in the piano roll
- MPE pass-through to compatible plug-ins
- Record and automation support for per-note expression

**MVP:** MPE pitch and pressure with a selectable Timbre destination.

## 15. Plug-in process isolation and multi-output routing

**Description:** Run loaded plug-ins in isolated processes and expose multiple
audio, MIDI and sidechain buses when the plug-in format supports them.

**Why it fits:** Plug-in scanning already uses a separate process, but loaded
instruments and effects currently share Symbiosis's process. A consistent
isolation and routing model would improve reliability.

**Requirements:**
- Separate plug-in audio and UI processes
- Crash and timeout reporting
- Reload and safe project reopening after a crashed plug-in
- Multiple plug-in output buses
- MIDI routing by channel or device
- Sidechain port discovery
- Offline export support for all plug-in outputs

**MVP:** Process isolation for instruments and effects with one sidechain
input and up to four auxiliary outputs.

## 16. Per-track MIDI destinations

**Description:** Let each MIDI track choose a destination device or plug-in
and select channels, instead of broadcasting every track to every MIDI output.

**Why it fits:** MIDI routing already exists for devices and tracks, and the
same track identity is used by the rack and grid. Destination routing is the
missing edge for both hardware and software MIDI workflows.

**Requirements:**
- Device and channel picker per MIDI track
- Multiple destinations for splitting parts or duplicating events
- Destination state included in project saving
- Monitor and mute behaviour that matches the track
- MIDI map and live-performance controls
- Clear fallback when a destination is disconnected

**MVP:** One destination device plus 16 selectable channels per track.

## 17. Track notes and session changelog

**Description:** Attach notes, timestamps and user markers to tracks, clips,
mix changes and project milestones.

**Why it fits:** Symbiosis now has many evolving audio and MIDI workflows,
but long sessions lack in-project collaboration and decision history.

**Requirements:**
- Rich text or plain-text notes in the clip and track editor
- Session timeline entries for recordings, exports and mix milestones
- File and clip attachment links
- Optional author and timestamp metadata
- Search across project notes
- Export a changelog with the project

**MVP:** Plain-text project notes and track/clip notes with search.

## Recommended delivery order

### Phase 1: Production workflow

1. Arrange improvements for project/clip marker and export metadata round-trip
2. Automation independent of a clip
3. Track groups and nested buses
4. Versioned project backups
5. MPE and per-track MIDI destinations

### Phase 2: Composition and time

1. Arrangement timeline
2. Audio warp markers and tempo maps
3. Live performance cues and section control
4. Session snapshots
5. Project templates
6. Track notes and session changelog

### Phase 3: Connectivity and reliability

1. Device and plug-in health dashboard
2. Ableton Link and MTC
3. Plug-in process isolation and multi-output routing
4. AI-assisted pattern tools

## Cross-feature implementation rules

- New project data must be part of project save/load, undo history, and
  session copying.
- User-facing changes should have mouse, keyboard, and MIDI-mapping paths.
- Playback and audio-thread code must remain deterministic and lock-free.
- Previewing generated or live changes must never commit edits without
  confirmation.
- Export and offline processing must preserve 32-bit internal audio until
  the output format requires conversion.
- Missing plug-ins and sounds must remain recoverable and must not prevent a
  project from opening.
