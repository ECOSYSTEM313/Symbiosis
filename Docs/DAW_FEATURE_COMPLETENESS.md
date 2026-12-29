# Symbiosis DAW Feature Completeness and Next-Generation Roadmap

**29 December 2026**

## Human performance first

Symbiosis is for musicians playing, recording, editing, mixing and performing
their own material. Keep machine learning optional and local. Alongside stem
separation, [Chrono Players](../README.md#chrono-players) learns from a MIDI
performance selected by the musician and previews accompaniment for a new row.
The musician chooses which parts to write and can edit every note.

[Mix and mastering review](LOCAL_MIX.md) is an experiment with local small
language models. A separate helper reads anonymous measurements and offers
listening suggestions. It cannot edit a song. Cloud generation, automated
lyrics, performance scoring and autonomous mixing remain outside the scope.

Keep expressive detail by default. Timing correction, dynamics changes and
arrangement decisions belong to the player. Always show what will move, let
the player adjust the amount and keep a route back to the original take.
Traditional DSP, manual editing, notation, programmable sequencers and
musician-controlled modulation remain available. Starling's pitch, onset
and chord analysis uses signal processing.

## Current implementation pass

- [Window management](../README.md#windows-and-multiple-displays) lets the
  operator mix and performers see cues independently. The main performance
  lock guards project replacement. Set List and Stage Display share selection,
  count-in, queued repeat and CONTINUE behavior.
- [Settings](../README.md#settings) manages audio, MIDI and the folders for
  DJ tracks, plug-ins and drum samples. The DJ library retries failed analysis
  and protects saved preparation when relinking moved recordings.
- [Recall and timing](../README.md#recall-and-timing) now cover retrospective MIDI,
  reversible onset edits and copying timing between performances. The original
  playing is the default. No recording arm or model is needed.
- The [Audio panel](../README.md#audio-interfaces) shows callback time, missed
  deadlines, driver dropouts, rejected MIDI and invalid output samples.
- [Mixed meter](../README.md#changing-meter) now drives the ruler, bar
  snapping, metronome, count-in, launch quantization, Recall and export ranges.
  Timeline MIDI files carry supported changes across projects.
- [Warp edit](../README.md#warp-edit) compares the original and proposed
  waveforms and lets the player exclude individual attacks.
- [Song automation](../README.md#song-automation) follows the transport
  across clips and empty bars in the grid and timeline.
- [Track editing](../README.md#editing-a-performance-across-tracks) shares
  one selection across MIDI and audio. The player can preview, audition and
  keep trim, crop, ripple or insert edits. Timeline audio blocks have their
  own [fade handles and crossfades](../README.md#fades-between-audio-blocks).
- [DJ decks](../README.md#dj-decks) combine a shared local library, two to
  six deck strips, MIDI controller profiles, custom rack routing, editable
  slices and capture of the last eight complete beats of the master.
- [MPE](../README.md#mpe-and-per-note-expression) carries member identity
  and expressive gestures through recording, Recall, editing and playback.
  Hardware checks and commercial instrument compatibility remain open.
- [Missing audio](../README.md#audio-clips) can be located and collected.
  Broader dependency reporting and a portable verification manifest remain open.

### Checking the performance tools

Run the focused checks separately. The application test runner filters
on one phrase per invocation.

```sh
zig build test-app -Doptimize=ReleaseSafe -- 'recall MIDI'
zig build test-app -Doptimize=ReleaseSafe -- 'performance counters'
zig build test-app -Doptimize=ReleaseSafe -- 'mixed meter'
zig build test-app -Doptimize=ReleaseSafe -- 'warp edit'
zig build test-app -Doptimize=ReleaseSafe -- 'song lanes'
zig build test-app -Doptimize=ReleaseSafe -- 'timeline edit'
zig build test-app -Doptimize=ReleaseSafe -- 'MPE'
zig build test-app -Doptimize=ReleaseSafe -- 'DJ'
zig build test-midi
zig test src/DJ/tests.zig
```

The automated checks cover simulated input, held keys, pedal, bend, pressure,
channel filtering, wraparound, a full clip, cancelled previews, timing edits,
mapped controls, undo and redo. They also carry a take through timeline
duplication, a project version restore and the offline render copy. Timing
uses 960 ticks per quarter. The five buffer sizes exercise a 48 kHz engine.

The DJ tests check simulated controller messages, disconnects, six live
decks, dry cue isolation, key lock, library jobs, missing files, clip edits
and master capture across tempo changes. The MPE tests include overlapping
notes of the same pitch, cable changes, per-note release, plug-in return
routing and the project round trip.

A hardware rehearsal still needs a real interface and controller. For each
buffer size, note the device, sample rate, project and plug-ins. Reset the
Audio counters, play with sustain and pitch bend, and test Recall while stopped
and against a running loop. Compare the attack and release timing with the
input, then repeat under load. Log maximum callback time, late callbacks, driver
dropouts, rejected MIDI and invalid output separately. A simulated render
cannot establish a safe hardware latency.

## Implemented core

| Area | Evidence | State |
| --- | --- | --- |
| Clip grid and scene launching | README, [session.zig](../src/app/session.zig), [UI grid](../src/app/ui/grid.zig) | Complete core |
| Linear timeline | [timeline.zig](../src/app/timeline.zig), [timeline UI](../src/app/ui/timeline.zig) | Complete core |
| Performance capture to timeline | Timeline `Deed`, `addScene`, `mark`, punch/write/undo support | Complete core |
| Tracks and track groups | [groups.zig](../src/app/groups.zig), group UI/tests | Complete core |
| Audio and MIDI recording | [recorder.zig](../src/app/recorder.zig), input/audio/MIDI modules | Complete core |
| Audio take lanes and comping | [takes.zig](../src/app/takes.zig), comp tests | Complete core |
| Clip and lane automation | [automation UI](../src/app/ui/automation.zig), session automation fields | Complete core |
| Tempo map | [Steps and ramps](../README.md#tempo-ramps), [musical time](../src/rack/tempo.zig), recording and offline export | Complete core |
| Mixer, sends, VCA, mix scenes | [mix.zig](../src/app/mix.zig), mix UI | Complete core |
| Native rack and macros/zones | [rack/](../src/rack), [macros.zig](../src/rack/macros.zig), zones | Complete core |
| Audio instrument/effect library | Synth, analog, FX, drum, rack, and tape modules | Complete core |
| MIDI editing and generators | Piano roll, tracker, score, theory, and chrono engines | Complete core |
| CLAP, VST3, and Audio Unit hosting | [plugin.zig](../src/rack/plugin.zig) and format implementations | Complete core |
| Source separation | [Watershed](../src/watershed/root.zig): voice, drums, bass, rest | Complete core |
| Audio-to-note recognition | [Starling](../src/starling/root.zig): melody, chords, hits | Complete core |
| DAWproject 1.0 | [Converter](../src/app/dawproject.zig), [exchange guide](DAWPROJECT.md), [round-trip test](../tests/dawproject.py) | Portable subset, plug-in states in both directions |
| Project versions and recovery | [versions.zig](../src/app/versions.zig), archive/tests | Complete core |
| Rendering and stem export | [bounce.zig](../src/app/bounce.zig), writer/export UI | Complete core |
| Hardware control surfaces | [hands.zig](../src/app/hands.zig), 31 documented surface models | Complete core |
| Local-first text and lyrics | [words/](../src/words), [lyrics UI](../src/app/ui/verse.zig) | Complete core |

## Feature gaps and implementation priorities

### P0: stability and correctness before feature growth

1. **Automated crash and recovery validation**
   - Fault-inject audio-device, MIDI, plug-in, stem separation, file, and out-of-memory
     failures.
   - Verify save/reopen, last-good-session recovery, stale reference cleanup,
     and undo/redo after every failure.
   - Require repeatable test runs rather than only unit tests that pass once.

2. **Plug-in process isolation**
   - AU, VST3 and CLAP have an optional [isolated host](../README.md#isolated-playback-and-editor-windows-experimental).
     Tests cover lost workers, recovery and editor closure on removal, undo,
     redo and project changes. Extend rehearsal coverage to missing plug-ins,
     slow commercial editors and vendor-specific state.
   - Preserve state blobs and parameter/automation snapshots before and after
     crashes.
   - Provide retry, disable, remap, and “continue project” states. A song can be
     [opened without its plug-ins](../README.md#after-a-sudden-end) and wakes
     them one by one.

3. **Real-time safety and latency certification**
   - Define audio-thread allocation, locking, blocking-I/O, and callback limits.
   - Implemented [callback counters](../src/app/audio.zig), a final sample
     guard, MIDI queue rejection counts and reset controls. [Regression tests](../src/app/recall_tests.zig)
     exercise capture and playback at 32, 64, 128, 256 and 512 frames.
   - [Load monitoring](../README.md#performance-and-track-limits) checks audio
     deadlines and system CPU. New tracks pause at sustained 95% pressure.
     [Short tests](Optimization.md#graph-and-playback-benchmarks) cover 128 and
     256 strips. Sustained hardware runs and device event loss still need checks.

4. **Project portability and asset integrity**
   - Report missing recordings, plug-ins, separation weights, fonts, and external paths.
   - Extend the existing asset collection workflow with missing-file reports
     and a portable verification manifest.
   - Support stable IDs for tracks, clips, devices, automation lanes, and versions.

### P0: complete the editor

5. **Time signatures and structured notation**
   - Implemented the [meter map](../src/rack/meter.zig) with a 4/4 default,
     eight supported signatures and up to 128 tick-anchored changes. The
     timeline, keyboard and mapped buttons edit the same map. Existing
     recordings and automation retain their tick positions.
   - New clips inherit their starting signature. [Tests](../src/app/ui/timeline_tests.zig)
     cover undo, project persistence, snapping, click accents, launch timing,
     export ranges and MIDI signature events.
   - Open work includes changes within a single engraved clip or MusicXML
     file, custom beat grouping and additional signatures.

6. **Visual transient and warp editing**
   - [Warp edit](../src/app/warp.zig) builds an audition copy from detected
     attacks, hand-placed pins and the take boundaries. The waveform editor
     shows source frames and time, adjustable grid strength, swing, individual
     attack locks and an option to keep source pitch.
   - [Tests](../src/app/ui/pins_tests.zig) cover cancellation, stale takes,
     reverse playback, existing anchors, undo/redo, timeline duplication and
     the offline render copy. A pin map has room for 4,000 anchors.
   - Listening checks with recorded performances and multi-take comps remain
     open. The preview changes one take's timing at a time.

7. **Independent, persistent automation**
   - [Song lanes](../src/app/ui/automation.zig) target track, device and
     master controls. They follow absolute transport ticks across the grid
     and timeline. The engine receives a bounded copy between audio blocks.
   - Clip and song lanes share the drawing tools, snap, bends, parameter
     groups, Touch, Latch, T/L and explicit Write passes. A highlighted
     range can be copied, cut, reset, pasted at the cursor or smoothed.
   - [Tests](../src/app/ui/automation_tests.zig) cover empty tracks, scope
     priority, long projects, offline copies, undo, mode changes and edits
     inside a selected interval.
   - Remaining work includes foldable time ranges, gaps that hand control
     back to a clip within a song lane and multi-lane range editing. Reset
     currently writes a fixed value. The project limit is 64 song lanes
     sharing 4,096 points.

8. **Track-wide MIDI and audio event editing**
   - [Range edits](../src/app/timeline.zig) prepare the selected tracks on
     private copies. Track selection, trim, crop, ripple delete and insert
     time are available from the toolbar, keyboard and mapped buttons.
   - Trim leaves unrelated blocks in place. Crop removes everything outside
     the selection on those tracks. Neither writes over the source recording.
     Destructive file trimming and moving song automation with a range
     remain outside this implementation.
   - [Block fades](../src/rack/tape.zig) use tick-based equal-power curves.
     An incoming block can overlap one outgoing take at a contiguous cut.
     Separated blocks keep their individual fades. These edits use project
     format 14 when present.
   - [Interface tests](../src/app/ui/timeline_tests.zig) cover mixed selections,
     preview cancellation, stale edits, undo, copies and reloads. [Render
     tests](../src/rack/tape_tests.zig) measure each channel through the join
     and on a seek into it. Listening checks on real multi-take performances
     remain open.

### P1 — Expressive performance

9. **MPE and per-note expression**
   - Implemented [upper and lower zones](../src/midi/expression.zig) with manual
     member count and bend range. Member channels and note IDs follow recorded
     pitch, pressure, timbre, slide and release through playback and Recall.
   - [Piano roll lanes](../src/app/ui/notes.zig), Voices, external MIDI and
     the AU, VST3 and CLAP hosts carry expression. Each note has up to 16
     curve points with a pool of 4,096 per clip. Generated-note effects pass
     member notes through. A processor must preserve a usable ID or member
     channel for its output to be associated with the original performance.
   - Check real instruments with repeated notes, pressure before note-off
     and pitch bends on just one voice. Compare the controller and receiver
     ranges and verify releases through live effect changes.

10. **Retrospective MIDI capture**
    - Implemented [per-track history](../src/rack/performance.zig) for routed
      live notes and controllers, including bend, pressure and pedal. The
      buffer keeps up to 8,064 events available for recall in memory.
    - [Recall](../src/app/recall.zig) previews timing and supports new, merge,
      replace and duplicate. The [panel](../src/app/ui/recall.zig) also accepts
      a mapped button or pedal for a new clip.
    - Recall follows meter changes during playback and preserves MPE member
      identity and per-note gestures across copy and merge.

11. **Reusable modulation**
    - Motion provides LFOs, followers, routing, sample and hold, and CV capture.
      Keep expanding hands-on mapping, per-voice control and editable automation.
    - Make route depth and smoothing clear at both ends of every connection.

12. **Performance timing and phrasing**
    - Implemented swing, partial grid correction, a one-bar timing clipboard
      from the player's own notes, visual comparison and temporary playback.
      A single undo restores the original clip. The timing clipboard holds
      offsets only and leaves unplayed subdivisions alone.
    - Add saved timing templates, group timing, explicit push and pull,
      and rehearsal takes.

### P1: routing and hardware completeness

13. **Track bus and output routing**
    - Present a track as an instrument, audio, MIDI, group, or external-instrument
      role without duplicating signal graphs.
    - Add named buses, multi-output plug-ins, sidechain taps, and monitor-only
      buses.
    - Include routing matrix validation and export diagnostics.

14. **External instrument and hardware workflow**
    - Notes, MIDI CC/SysEx, channel routing, latency compensation, audio return,
      and patch librarian in one track type.
    - [MIDI hardware stacks](../README.md#midi-hardware-stacks) let a local
      instrument share notes with three external outputs and optional returns.
      MIDI Control and Homing Pigeon work on the same track. Hardware patch
      management and physical timing checks remain.

15. **Clock and synchronization**
    - [Ableton Link](../README.md#ableton-link) now shares tempo and beat phase
      with optional Start/Stop. Song position and tempo maps stay local.
      Incoming MIDI Clock and Link are mutually exclusive. MIDI Clock output
      remains available with either source.
    - Test across machines and add MIDI time code, MIDI Machine Control and
      sample-accurate position chase.

16. **Safe CV and DC-free physical outputs**
    - [CV Out](CV.md) implements eight buses, manual output verification,
      two-point calibration, limits, a return to zero and separate hardware
      routing for pitch, gate, modulation, clock, run and reset.
    - [CV In](CV.md#play-the-rack-from-an-external-sequencer) converts a named
      live input to pitch, gate, modulation, envelope and voltage.
    - [Oscillator tuning](CV.md#tune-an-oscillator) measures and verifies a
      pitch correction for each output. Hardware testing remains open.
      See [control hardware](CONTROL.md) for the design.

### P1: interoperability and workflow

17. **DAWproject interchange**
    - [Import and export](DAWPROJECT.md) cover tracks, scenes, clips, audio,
      notes, tempo, meter, markers, mixer automation, routing and fades.
      Both directions preview conversion losses. Export can include plug-in state,
      and import opens installed plug-ins with it.
    - [Exchange Check](Exchange%20Check.dawproject) and the automated
      round trip exercise native saves and the upstream XML schemas.
    - Still to verify in another DAW are actual playback and plug-in recall.

18. **ARA-style editing integrations**
    - Support compatible plug-in handoff for audio regions, tempo, note, pitch,
      and transient data.
    - Keep the host as source of truth and never silently mutate the original
      recording.

19. **Cross-project drag and copy**
    - [Tracks and devices](../README.md#taking-tracks-and-devices-into-another-song)
      can be copied between songs and from versions. Extend drag-and-drop
      between open projects and define how to handle missing and duplicate
      samples when collecting pasted material.

20. **Stem separation QA and workflow**
    - Add cancellation, retry, resume, batch work, labels, and clip-to-stem
      navigation.
    - Maintain model digest/provenance and explicit licensing/setup.
    - Build fixtures across speech, full bands, acoustic, electronic,
      quiet, and transient-heavy material.
    - Measure bleed, musical artifacts, and voice/drum/bass confusion.

### P2: next-generation differentiation

21. **Performer-authored set lists**
    - [Set List and Stage](STAGE.md) saves the running order, section keys,
      cues, count-ins, loop or stop boundaries and backup assignments on one
      project timeline. Mapped buttons follow sections through reordering.
    - [Stage Practice](Stage%20Practice.symbiosis) exercises the metronome
      and a repeated break. Rehearse the controls with a physical pedal and
      monitor outputs before relying on them live.

22. **Continuous project and patch search**
    - Search all text, clips, notes, devices, patches, chord changes, routing,
      automation, and measured sound characteristics.
    - Keep an optional local index and never upload project contents by default.
    - The [finder](../README.md#finding-a-command) searches the names of commands,
      tracks, clips, marks and devices. Notes, chords, lyrics, routing, automation
      and the sound itself are still open.

23. **Proof and explain mode**
    - Show exactly why a detected chord, split, separated stem, export level,
      tempo, or note match was chosen.
    - Offer editable alternatives and confidence/uncertainty information.

24. **Adaptive hardware surfaces**
    - Generate layouts from an open track, currently visible lane, and context.
    - Support control-surface profiles, bank switching, text labels, haptics,
      and value/scale metadata.

25. **Accessibility and visual operation**
    - Add complete keyboard navigation, spoken parameter values, high-contrast
      themes, scalable text, zoom-independent targets, and focus indicators.
    - Every mouse-only gesture needs an equivalent keyboard, MIDI, or script
      action.

26. **Collaboration and multiplayer sessions**
    - Add opt-in, encrypted, conflict-aware collaboration with per-track ownership,
      review comments, presence, history replay, and offline merge.
    - Use Git-like conflict resolution for project, automation, and rack changes.

27. **Remote stage and performance mode**
    - [Stage Display](STAGE.md#give-performers-a-separate-screen) shows lyrics,
      cues and timing on a local screen. Set List controls launches and the
      backup mix. Remote monitoring and stem controls remain open.
    - [Set List preflight](STAGE.md#check-the-set-before-a-show) checks audio
      routing, stage MIDI assignments, Mac power, section launches, backup
      coverage, missing audio and plug-in availability on request. Verify the
      physical outputs and stem mixes by ear during rehearsal.

28. **Reproducible sessions**
    - Bundle versions of native DSP, separation profiles, plug-in IDs/state, assets,
      settings, and export reports.
    - Add “same session tomorrow” verification that detects drift in separation weights,
      operating system, device, and plug-in environments.

## Design priorities

- Keep instruments, tracks, buses, plug-ins and hardware on a shared routing
  graph with validation before playback.
- Keep audio, MIDI, lyrics, markers, tempo, automation, stems and cues on a
  shared timeline. Preserve sync across edits and exports.
- Keep player-authored patches, set lists, monitor mixes and hardware layouts
  portable. Flag missing dependencies before rehearsal.
- Make a session reproducible from its source clips, settings and device
  versions. Include the separation model digest only for separated stems.

## Delivery phases

### Phase 1: no-regression foundation

- Crash isolation and recovery
- Real-time safety certification
- Asset packaging/reporting
- Verify the time-signature map in long hardware recording sessions
- Simultaneous editing across song automation lanes
- Multi-bus routing

Exit criteria:

- New projects pass save/load, undo/redo, version, export, and offline recovery.
- Callback stress tests stay within agreed thresholds.
- Missing plug-ins/assets are reported rather than silently discarded.

### Phase 2: complete editing and expression

- Rehearse warp edits with multi-take recordings
- Verify MPE and Recall with hardware and commercial instruments
- Reusable modulators
- Extend track-wide edits to move song automation with a range
- Check external instrument timing on physical hardware
- MIDI 2.0-ready event representation

Exit criteria:

- A full band/session can be recorded, expressed, edited, mixed, and exported
  entirely inside Symbiosis.

### Phase 3: interoperability

- Verify DAWproject playback and plug-in recall in other applications
- Extend cross-project reuse to asset collection on paste
- ARA integration
- MIDI time code and multi-machine Link rehearsal
- Validate CV input, output and tuning with a DC-coupled interface
- Stem separation quality suite

Exit criteria:

- Symbiosis can exchange essential session data without losing routing,
  automation, tempo, or asset evidence.

### Phase 4 — Rehearsal and live performance

- Rehearse set lists, queued repeats and backup mixes across physical displays
- Local search by names, player tags, track roles, routing and markers
- Provenance, reproducibility and collaboration
- Stage mode, accessible controls and hardware layouts

A player can rehearse, navigate and recover a set with the keyboard or
a mapped controller. No network connection is required to perform.

## Acceptance rules for every new feature

- Save/load, project versions, undo/redo, clip/timeline duplication, and export
  must preserve the feature.
- The audio thread must not block on files, networks, allocation, user I/O,
  plug-ins with known bad behavior, or stem separation.
- Missing state must remain visible and recoverable.
- Keyboard, MIDI, and mouse operations must reach the same controls.
- Tests must cover normal use, large sessions, failure, cancellation,
  restoration, and repeated operation.
- Documentation must identify stable behavior versus experimental behavior.
- Publish repeatable measurements for performance and reliability claims.
