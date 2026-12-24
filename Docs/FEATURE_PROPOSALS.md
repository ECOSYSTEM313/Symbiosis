# Symbiosis Feature Proposals

This document proposes the next features for Symbiosis. The recommendations are
based on the current clip-grid, rack, MIDI, audio, recording, plug-in, history,
and device workflows already implemented in the application.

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

**MVP:** Selected-range WAV export through the master with tail and filename
options.

## 3. Audio take lanes and comping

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

**MVP:** Sequential audio takes, take mute/audition, and one selected
best take.

## 4. Automation lanes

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

**MVP:** Read and write automation for any exposed module parameter with ramp,
curve, and clear operations.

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

## Recommended delivery order

### Phase 1: Complete core production

1. Bounce and stem export
2. Automation lanes
3. Audio take lanes and comping
4. Versioned project backups

### Phase 2: Expand composition and performance

1. Arrangement timeline
2. Live performance cues
3. Session snapshots
4. Project templates

### Phase 3: Diagnostics and assistance

1. Device and plug-in health dashboard
2. AI-assisted pattern tools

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
