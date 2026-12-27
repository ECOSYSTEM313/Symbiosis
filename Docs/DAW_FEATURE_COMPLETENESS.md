# Symbiosis DAW Feature Completeness and Next-Generation Roadmap

**Date:** 26 December 2026

## Purpose

This document is an implementation-grounded audit of the current Symbiosis
workstation and a prioritized plan for making it a complete, differentiated,
professional DAW. It does not treat advertised, similar, or planned features
as complete. A feature is marked **Complete** only when its core implementation
and tests exist in this repository.

## Executive assessment

Symbiosis is not a feature-minimal prototype. It already has a sizable
professional production system: clip and timeline arrangement, track grouping,
tempo maps, automation, take comping, source separation, note recognition,
mix control, project history, rendering, hardware mappings, native devices,
rack modulation, and plug-in hosting. Its most important strategic advantage is
that these systems share one session, rack, undo model, and deterministic engine
rather than being separate applications connected by scripts.

The primary missing class is not “more modules.” It is production and
interop completion: stronger audio editing, external synchronization,
time-signature support, expressive MIDI, plug-in fault isolation, open project
interchange, professional collaboration, accessibility, and automated quality.

## Implemented core

| Area | Evidence | State |
| --- | --- | --- |
| Clip grid and scene launching | README, [session.zig](/Users/home/Developer/Symbiosis/src/app/session.zig), [UI grid](/Users/home/Developer/Symbiosis/src/app/ui/grid.zig) | Complete core |
| Linear timeline | [timeline.zig](/Users/home/Developer/Symbiosis/src/app/timeline.zig), [timeline UI](/Users/home/Developer/Symbiosis/src/app/ui/timeline.zig) | Complete core |
| Performance capture to timeline | Timeline `Deed`, `addScene`, `mark`, punch/write/undo support | Complete core |
| Tracks and track groups | [groups.zig](/Users/home/Developer/Symbiosis/src/app/groups.zig), group UI/tests | Complete core |
| Audio and MIDI recording | [recorder.zig](/Users/home/Developer/Symbiosis/src/app/recorder.zig), input/audio/MIDI modules | Complete core |
| Audio take lanes and comping | [takes.zig](/Users/home/Developer/Symbiosis/src/app/takes.zig), comp tests | Complete core |
| Clip and lane automation | [automation UI](/Users/home/Developer/Symbiosis/src/app/ui/automation.zig), session automation fields | Complete core |
| Step tempo map | [tempo.zig](/Users/home/Developer/Symbiosis/src/rack/tempo.zig), timeline tempo operations | Complete core |
| Mixer, sends, VCA, mix scenes | [mix.zig](/Users/home/Developer/Symbiosis/src/app/mix.zig), mix UI | Complete core |
| Native rack and macros/zones | [rack/](/Users/home/Developer/Symbiosis/src/rack), [macros.zig](/Users/home/Developer/Symbiosis/src/rack/macros.zig), zones | Complete core |
| Audio instrument/effect library | Synth, analog, FX, drum, rack, and tape modules | Complete core |
| MIDI editing and generators | Piano roll, tracker, score, theory, and chrono engines | Complete core |
| CLAP, VST3, and Audio Unit hosting | [plugin.zig](/Users/home/Developer/Symbiosis/src/rack/plugin.zig) and format implementations | Complete core |
| Source separation | [Watershed](/Users/home/Developer/Symbiosis/src/watershed/root.zig): voice, drums, bass, rest | Complete core |
| Audio-to-note recognition | [Starling](/Users/home/Developer/Symbiosis/src/starling/root.zig): melody, chords, hits | Complete core |
| Project versions and recovery | [versions.zig](/Users/home/Developer/Symbiosis/src/app/versions.zig), archive/tests | Complete core |
| Rendering and stem export | [bounce.zig](/Users/home/Developer/Symbiosis/src/app/bounce.zig), writer/export UI | Complete core |
| Hardware control surfaces | [hands.zig](/Users/home/Developer/Symbiosis/src/app/hands.zig), 31 documented surface models | Complete core |
| Local-first text and lyrics | [words/](/Users/home/Developer/Symbiosis/src/words), [lyrics UI](/Users/home/Developer/Symbiosis/src/app/ui/verse.zig) | Complete core |

## Feature gaps and implementation priorities

### P0: stability and correctness before feature growth

1. **Automated crash and recovery validation**
   - Fault-inject audio-device, MIDI, plug-in, model, file, and out-of-memory
     failures.
   - Verify save/reopen, last-good-session recovery, stale reference cleanup,
     and undo/redo after every failure.
   - Require repeatable test runs rather than only unit tests that pass once.

2. **Plug-in process isolation**
   - The present plug-in cores run in the host process. Add an out-of-process
     option for each format so a plug-in crash cannot terminate playback.
   - Preserve state blobs and parameter/automation snapshots before and after
     crashes.
   - Provide retry, disable, remap, and “continue project” states.

3. **Real-time safety and latency certification**
   - Define audio-thread allocation, locking, blocking-I/O, and callback limits.
   - Track worst callback time, underruns, dropped MIDI, and denormal/NaN events.
   - Add CI-style stress runs for 32/64/128/256/512-frame buffers.

4. **Project portability and asset integrity**
   - Report missing recordings, plug-ins, model files, fonts, and external paths.
   - Package project assets without destructive path rewriting.
   - Support stable IDs for tracks, clips, devices, automation lanes, and versions.

### P0: complete the editor

5. **Time signatures and structured notation**
   - Add timeline time-signature/rhythm map points.
   - Derive bar grids, loop quantization, score meter, and notation from the map.
   - Preserve a 4/4 default while allowing mixed-meter projects.

6. **Visual transient and warp editing**
   - Add waveform transient detection and draggable warp/beat anchors.
   - Implement clip-relative stretch modes and source-position display.
   - Preserve clip edits in undo, copy/paste, versions, and export.
   - Add keep-source-pitch, transient, and monotonic time guarantees.

7. **Independent, persistent automation**
   - Keep current clip automation while adding track, arrangement, and session
     automation that is not owned by a clip.
   - Support copy/move, snap, smoothing, range folds, automation breaks,
     envelopes, Touch/Latch/Write modes, and parameter grouping.

8. **Track-wide MIDI and audio event editing**
   - Add unified selection across clips, track commands, selection ripple,
     crossfade editing, and clip/fade handles.
   - Add destructive and non-destructive trim with preview.

### P1: expressive, intelligent performance

9. **MPE and per-note expression**
   - Carry note ID, channel, per-note pitch, pressure, timbre, slide, and
     release value through clips, piano roll, routing, plug-ins, and rack voices.
   - Show per-note lanes and add MPE zone configuration.
   - MPE is already identified as a gap in [CONTROL.md](/Users/home/Developer/Symbiosis/Docs/CONTROL.md).

10. **Retrospective MIDI capture**
    - Record all incoming MIDI to a bounded low-latency buffer.
    - Add “capture after playing” for the active track or a selected clip.
    - Include quantization preview and merge/replace/duplicate options.

11. **Reusable modulation**
    - Add envelope followers, LFOs, random/sample-and-hold, follower, step,
      and cross-modulator sources.
    - Support track, clip, voice, and rack scopes.
    - Provide per-target bipolar depth, smoothing, and visual modulation maps.

12. **Model-assisted editing**
    - Extend Starling to confidence-aware audio-to-MIDI, polyphonic separation,
      beat/downbeat extraction, tempo estimation, and editable humanization.
    - Make all processing local-only by default and expose model provenance,
      license, hardware use, and cancel/resume controls.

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
    - The host already has MIDI out templates and SysEx foundations; this should
      be completed as an integrated hardware track.

15. **Clock and synchronization**
    - Preserve MIDI Clock input/output and add Ableton Link, MTC/MIDI Machine
      Control, sample-accurate chase, and external tempo/position following.
    - Define master/slave authority for tempo, start, stop, bar position,
      and timecode.

16. **Safe CV and DC-free physical outputs**
    - Follow [CONTROL.md](/Users/home/Developer/Symbiosis/Docs/CONTROL.md): dedicated
      CV device selection, explicit channel arming, voltage limits, 0 V stop
      state, calibration, and master/phone/export isolation.
    - Add gate, pitch, clock/run/reset, CV input, and calibration listening.

### P1: interoperability and workflow

17. **DAWproject-style interchange**
    - Import/export a documented open subset: tempo, time signature, tracks,
      clips, notes, audio references, automation, routing, fades, and plug-ins.
    - Report exact lossy/unsupported items before writing.
    - Add round-trip fixture projects and third-party validation tests.

18. **ARA-style editing integrations**
    - Support compatible plug-in handoff for audio regions, tempo, note, pitch,
      and transient data.
    - Keep the host as source of truth and never silently mutate the original
      recording.

19. **Cross-project drag and copy**
    - Copy tracks, racks, devices, clips, automation, groups, presets, and
      referenced samples between open projects.
    - Include missing/duplicated asset policy and collect-on-paste behavior.

20. **Stem separation QA and workflow**
    - Add cancellation, retry, resume, batch work, labels, and clip-to-stem
      navigation.
    - Maintain model digest/provenance and explicit licensing/setup.
    - Build fixtures across speech, full bands, acoustic, electronic,
      quiet, and transient-heavy material.
    - Measure bleed, musical artifacts, and voice/drum/bass confusion.

### P2: next-generation differentiation

21. **Semantic live set memories**
    - Add AI-assisted set maps of parts, stems, tension, density, key, energy,
      and mix characteristics.
    - Let performers launch arrangements by intent rather than only by clip
      coordinates.

22. **Continuous project and patch search**
    - Search all text, clips, notes, devices, patches, chord changes, routing,
      automation, and measured sound characteristics.
    - Keep an optional local index and never upload project contents by default.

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
    - Provide a dedicated monitor, lyrics, cue, click, stems, and emergency
      fallback view for rehearsals and live shows.
    - Preflight audio, MIDI, power, model, and plug-in readiness before going live.

28. **Reproducible sessions**
    - Bundle versions of native DSP, model profiles, plug-in IDs/state, assets,
      settings, and export reports.
    - Add “same session tomorrow” verification that detects drift in model,
      operating system, device, and plug-in environments.

## Proposed “greatest DAW ever” features

These are not ordinary feature-count additions. Each makes Symbiosis’s existing
architecture more powerful:

- **Universal patch graph:** tracks, instruments, effects, busses, hardware,
  AI analyzers, and plug-ins on one typed graph with compile-time validation.
- **One timeline for all modalities:** audio, MIDI, lyrics, tempo, cameras,
  markers, automation, metering, stem roles, and machine control.
- **Deterministic DAW engine:** exact recall and export replay for native
  devices and recorded plug-in state.
- **Local creative copilot:** context-aware chord, arrangement, lyric,
  separation, and mixing assistance that exposes its edits and never uploads
  project content without consent.
- **Track DNA:** style, space, dynamics, timbre, and role templates that
  transfer non-destructively between sessions.
- **Adaptive quality:** automatically switch DSP, model, and oversampling levels
  based on editing, export, live, and thermal constraints.
- **Comprehensive provenance:** every rendered stem records source clips,
  devices, plug-in/state versions, model digest, and export settings.
- **A real song-performance data model:** arrangement, orchestration,
  musicianship, score, lyrics, live cues, and broadcast output remain connected.

## Delivery phases

### Phase 1: no-regression foundation

- Crash isolation and recovery
- Real-time safety certification
- Asset packaging/reporting
- Time-signature map
- Independent automation
- Multi-bus routing

Exit criteria:

- New projects pass save/load, undo/redo, version, export, and offline recovery.
- Callback stress tests stay within agreed thresholds.
- Missing plug-ins/assets are reported rather than silently discarded.

### Phase 2: complete editing and expression

- Warp anchors
- MPE
- Capture MIDI
- Reusable modulators
- Track-wide editing
- External hardware track
- MIDI 2.0-ready event representation

Exit criteria:

- A full band/session can be recorded, expressed, edited, mixed, and exported
  entirely inside Symbiosis.

### Phase 3: interoperability

- Open project interchange
- Cross-project reuse
- ARA integration
- MTC/Link/synchronized devices
- Safe CV
- Stem separation quality suite

Exit criteria:

- Symbiosis can exchange essential session data without losing routing,
  automation, tempo, or asset evidence.

### Phase 4: differentiating intelligence

- Local-aware AI editing
- Continuous semantic search
- Provenance and reproducibility
- Collaboration
- Stage mode
- Adaptive surfaces

Exit criteria:

- AI and automation are deterministic, cancellable, reversible, visible, and
  local by default.

## Acceptance rules for every new feature

- Save/load, project versions, undo/redo, clip/timeline duplication, and export
  must preserve the feature.
- The audio thread must not block on files, networks, allocation, user I/O,
  plug-ins with known bad behavior, or model inference.
- Missing state must remain visible and recoverable.
- Keyboard, MIDI, and mouse operations must reach the same controls.
- Tests must cover normal use, large sessions, failure, cancellation,
  restoration, and repeated operation.
- Documentation must identify stable behavior versus experimental behavior.
- “Greatest DAW” claims require measured, repeatable quality, not feature count.
