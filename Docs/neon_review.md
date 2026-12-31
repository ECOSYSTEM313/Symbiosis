# Symbiosis DAW — Architectural & Product Review (`neon_review.md`)

**Date:** 29 December 2026  
**Scope:** Full-stack codebase review of Symbiosis (`src/`, `Docs/`, `README.md`, `build.zig`, project schema v25).

---

## 1. Executive Summary

Symbiosis has evolved well beyond an experimental modular DAW. Its current codebase (~147k lines of Zig across `src/app`, `src/rack`, DSP, analysis, and drivers) already delivers a remarkably cohesive workstation:

- **Unified, lock-free real-time engine** (`src/rack/engine.zig`, `src/rack/patch.zig`) with zero-allocation `render()`, compile-to-plan graph publication, 1-sample feedback loops, automatic latency compensation (`Line` delay rings), and real-time deadline/denormal telemetry (`src/app/audio.zig`, `src/app/headroom.zig`).
- **Dual-workflow composition & performance**: 256-track Grid + Linear Timeline, Track Groups, VCA/Mix Scenes, DJ Decks, Set Lists & Secondary Stage/Mixer Windows (`src/app/ui/stage_window.zig`, `src/app/ui/mixer_window.zig`), Tempo Ramps, Time Signatures (`Meter`), SynQ network sync, MPE, Retrospective Capture (`Retro`), and Track Freezing (`src/app/freeze.zig`).
- **Deep native sound design & local intelligence**: 139 instruments/effects (also exported as AU/CLAP/VST3 via `src/plug/`), circuit-modeled analog chips (`src/analog/`), sandboxed Protein DSP scripting (`src/protein/`), Homing Pigeon external instruments (`src/rack/pigeon.zig`), CV I/O with calibration (`src/app/cv_output.zig`, `src/rack/cv_input.zig`), Watershed local Core ML stem separation (`src/watershed/`), Starling audio-to-MIDI (`src/starling/`), and DAWproject exchange (`src/app/dawproject.zig`).
- **Cleanly decoupled UI**: Immediate-mode shape/pixel renderer (`src/app/screen.zig`, `src/app/ui.zig`) with Metal GPU acceleration (`src/app/layers.zig`) and CPU fallback, plus a cross-platform `symbiosis-player` (`src/drivers/`) for Windows and Linux.

**Core Verdict:** Symbiosis no longer suffers from a lack of features. The highest-leverage improvements now fall into six areas:
1. **Multi-core audio graph scaling** so 256-track sessions actually utilize modern CPUs.
2. **Graduating plug-in crash isolation from experimental to default** (and bringing it to Windows).
3. **Removing key musician-workflow ceilings** (fixed automation limits, vocal pitch-shift quality, global-only chord loops, MIDI routing ergonomics).
4. **Unlocking the full desktop editor on Windows and Linux** by leveraging the already-decoupled `Screen` renderer.
5. **Upgrading project storage & accessibility** for large real-world studio sessions.
6. **Taming monolith file sizes and syncing stale documentation** with the rapidly advancing codebase.

---

## 2. Audio Engine, Performance & DSP

### 2.1 Multi-core Parallel Graph Execution (High Impact)
- **Observation:** `Plan.run` in `src/rack/patch.zig` executes every `Group` sequentially on the single audio callback thread. While a silent rack rests and individual voices are skipped, a heavy project (e.g., 60+ tracks with 4× oversampled `src/analog/` circuits, `Confluence` console summing, and third-party plug-ins) is strictly single-core bound.
- **Improvement:**
  - Introduce a lock-free, real-time-priority worker pool that dispatches independent DAG `Group`s (tracks/chains with no mutual cable dependencies) in topological waves prior to group-bus and master summation.
  - Keep feedback loops (`g.loop == true`) and trivial chains inline on the main audio thread to avoid thread wake-up jitter; gate parallel dispatch using measured per-node CPU cost (building on `src/app/headroom.zig` and `src/bench_graph.zig`).

### 2.2 Bit-Identical Framing Across Non-Multiple-of-64 Buffers
- **Observation:** As documented in `Docs/PLATFORMS.md`, the engine processes in `sig.block` (64-frame) slices starting from each hardware callback. When an OS driver requests a non-multiple-of-64 buffer (such as 480 frames on Windows WASAPI), the short trailing block causes minor DSP divergence (~0.0002 average delta).
- **Improvement:**
  - Add an optional 64-frame FIFO adapter at the driver boundary when `frames % 64 != 0` (at the cost of a bounded sub-millisecond alignment buffer) or audit block-rate modulation/smoothing ramps so sample-accurate output is invariant to hardware buffer size across macOS, Windows, and Linux.

### 2.3 Formant-Preserving Vocal Stretching & Automatic Warp Pins
- **Observation:** `Tape.Warp` (`src/rack/tape.zig`) provides `off`, `repitch`, `beats`, `tones`, and `texture`, and `README.md` notes that `Mockingbird`'s two-head pitch shifting introduces shimmer and does not preserve vocal formants. Additionally, audio recorded across tempo changes does not receive automatic warp pins.
- **Improvement:**
  - Add a formant-preserving vocal/monophonic stretch mode (e.g., PSOLA or cepstral/spectral-envelope-preserving phase vocoder) for `Tape` and `Mockingbird`.
  - Automatically drop transient-aligned warp pins when recording audio across timeline tempo changes or importing rhythmic loops.

### 2.4 Per-Voice Effects & Soft Zone Crossfades
- **Observation:** Effects currently operate on summed stereo voices rather than per-voice, and `Zones` (`src/rack/zones.zig`) have hard key boundaries with no crossfade edges (`README.md`).
- **Improvement:**
  - Allow selected lightweight effects (filters, wavefolders, drive, EQ) to run polyphonically across `sig.voices` (8 voices) when placed directly inside a polyphonic instrument chain.
  - Add key-range and velocity-range crossfade ramps to `Zones` for natural multi-sampled instruments and smooth keyboard splits.

---

## 3. Plug-in Hosting, Reliability & Ecosystem

### 3.1 Promote Isolated Live Plug-in Hosting to Default (High Impact)
- **Observation:** `src/rack/plugin/live.zig` and `src/rack/plugin/worker.zig` already implement an impressive shared-memory, lock-free out-of-process host with hang detection (`slots = 256`) and decoupled editor placement (`Windows`). However, in-process hosting remains the default, meaning a buggy third-party AU/VST3/CLAP can still crash the entire DAW, and Windows currently lacks process isolation (`worker.zig`: `possible = os != .windows`).
- **Improvement:**
  - Harden `live.zig` and make out-of-process hosting the default on macOS and Linux (with an opt-out "Ultra-Low-Latency In-Process" toggle per plug-in for trusted low-latency FX).
  - Add a clear crash-recovery banner per failed plug-in slot: **Reload**, **Keep Bypassed (State Preserved)**, and a persistent crash-quarantine list so reopening a session never loops into crashes.
  - Implement Windows IPC (`CreateFileMapping` + named pipes / events) so `worker.zig` and `live.zig` work on Windows as well.

### 3.2 Native Plug-in GUI Automation Takeover
- **Observation:** `README.md` notes that while a clip automates a plug-in parameter, turning that control inside the plug-in's own native GUI is overwritten on the next block instead of triggering Touch/Latch takeover.
- **Improvement:**
  - Wire host parameter-gesture callbacks (`beginEdit` / `performEdit` / `endEdit` in AU/VST3/CLAP) into Symbiosis's `r.hand` takeover state so native plug-in GUIs record and override automation seamlessly alongside built-in knobs.

### 3.3 Expand Exported Symbiosis Plug-ins (`src/plug/`)
- **Observation:** 139 instruments and audio effects export as AU/CLAP/VST3, but MIDI effects, standalone rack modules, and Proteins are excluded, and exported plug-in windows still render on the CPU.
- **Improvement:**
  - Export MIDI effects (as CLAP/VST3/AU MIDI FX) and a "Symbiosis Protein" container plug-in.
  - Share the Metal (`Layers.Glass`) renderer with `src/plug/` windows on Apple silicon to cut UI CPU overhead when hosting Symbiosis plug-ins in other DAWs.

---

## 4. Musician Workflow, Editing & Composition

### 4.1 Lift Fixed Automation Ceilings & Expand Automatable Targets
- **Observation:** `src/rack/curves.zig` enforces fixed compile-time arrays of `room = 64` knobs and `most = 4096` points per `Curves` struct. Furthermore, audio-clip parameters (gain, transpose, fades) and device power switches cannot be automated (`README.md`).
- **Improvement:**
  - Move `Curves` point storage to an immutable, atomically swapped heap slice (matching `Tempo.Map`'s `Relay` pattern in `src/rack/tempo.zig`) so long timeline song-lanes and dense MPE/CC performances never hit a hard 4,096-point wall.
  - Support automation for audio-clip gain/pitch and clickless (short-crossfaded) device bypass switches.

### 4.2 Section-Aware Chords & Multi-Meter Score / MusicXML
- **Observation:** Chords currently loop globally across the entire song (no independent verse/chorus progressions). Meanwhile, although timeline `Meter` changes exist (`src/rack/meter.zig`), `Score` (`src/app/ui/score.zig`) remains single-meter per clip and single-line (no pagination/printing/tablature), and MusicXML export writes one meter per file.
- **Improvement:**
  - Associate chord progressions with timeline sections/markers (e.g., Verse, Chorus, Bridge chord banks) so harmonic followers adapt across the arrangement.
  - Propagate timeline `Meter` changes into `Score` rendering and MusicXML import/export, and add paginated PDF/print export for lead sheets.

### 4.3 Per-Track MIDI Output Routing & Tracker Polish
- **Observation:** While `Homing Pigeon` (`src/rack/pigeon.zig`) routes notes to a chosen device/channel with latency compensation, ordinary MIDI tracks still broadcast to all `NOTES`-enabled MIDI outputs (`README.md`). In the Tracker, there are no pattern effect commands, copy/paste is single-cell only, and MIDI effects strip sampler per-note `offset`/`backwards` metadata.
- **Improvement:**
  - Add per-track MIDI output port and channel selection (mirroring input `Ears.Source`).
  - Preserve per-note sampler metadata (`offset`, `backwards`, `expression`) through `src/midi/` effects.
  - Add rectangular block selection/copy-paste and essential tracker effect columns (portamento, vibrato, retrig, probability).

### 4.4 Hardware-in-the-Loop Validation & Studio Sync (MTC / MMC)
- **Observation:** `README.md` and `Docs/PLATFORMS.md` candidly note that control surfaces, large multi-channel interfaces, CV calibration, and Windows/Linux drivers have been validated primarily via software mocks/VMs rather than physical hardware. MIDI Time Code (MTC) and MIDI Machine Control (MMC) are also missing.
- **Improvement:**
  - Add MTC/MMC transport sync for film/video scoring and tape/hardware-recorder integration.
  - Build a built-in **Hardware Verification & Loopback Calibration** utility (measuring physical audio round-trip latency for `Homing Pigeon`, verifying CV DAC voltage linearity, and logging real control-surface SysEx/CC handshakes).

### 4.5 Real-World Evaluation & Batch Workflows for Watershed & Starling
- **Observation:** Watershed (Core ML stem separation) and Starling (audio-to-MIDI) were tuned/measured on synthetic Symbiosis audio; Watershed processes one clip at a time and exhibits kick/bass bleed; Starling struggles with ringing instruments and vocal pitch glides.
- **Improvement:**
  - Add queued batch separation with cancel/resume in Watershed and establish a repeatable real-world acoustic/vocal benchmark suite to measure SDR/bleed regressions.
  - Expose per-note confidence overlays and interactive pitch-snap/quantize previews in Starling's UI (`src/app/ui/starling.zig`).

---

## 5. Cross-Platform Desktop & Appliance Strategy

### 5.1 Bring the Full Editor to Windows & Linux (High Strategic Impact)
- **Observation:** `src/app/ui.zig` and `src/app/screen.zig` are completely decoupled from AppKit—they render to a shape list / pixel buffer and consume platform-agnostic events. Only `src/app/window.zig`, `src/app/layers.zig`, `src/app/cocoa.zig`, and macOS audio/MIDI glue tie the full editor to macOS.
- **Improvement:**
  - Extract a clean ~300-line platform window/input/surface backend interface from `src/app/window.zig`.
  - Implement Win32 (D3D11/Vulkan or CPU blit) and Linux Wayland/X11 backends so the exact same desktop editor runs natively on all three platforms.
  - Complete the Windows driver stack (`Docs/PLATFORMS.md` next steps): WASAPI capture, WinMM MIDI, and ASIO (feasible under GPL since October 2025), plus CLAP/VST3 hosting on Windows/Linux.

### 5.2 Linux Performance Appliance Polish (`src/player.zig`, `src/drivers/`)
- **Observation:** In `symbiosis-player` on Linux, the control loop shares framebuffer/disk I/O with MIDI polling, risking MIDI timing jitter on slow displays/storage, and dual-clock ALSA setups lack drift correction.
- **Improvement:**
  - Move ALSA sequencer MIDI polling to a dedicated high-priority thread (matching macOS `src/app/midi.zig`).
  - Add an adaptive sample-rate drift compensator (mirroring macOS `src/app/input.zig`) for independent ALSA input/output clocks.

---

## 6. UI/UX, Accessibility & Project Storage

### 6.1 Accessibility, Arbitrary UI Scaling & Keyboard Parity
- **Observation:** `src/app/screen.zig` hardcodes `scale = 2` (Retina 2×) and `least = 1000×640`, lacks OS accessibility hooks (VoiceOver/NSAccessibility), and several modules (`Caterpillar`, `Orb Weaver`, `Undertow`, `Rainbow`, `Beehive`, `Bowerbird`) have mouse-only editors (`README.md`).
- **Improvement:**
  - Support dynamic UI scaling (75%–200%) for 1080p laptops, ultrawides, and accessibility needs, plus a high-contrast / colorblind-safe theme option.
  - Add keyboard and MIDI-mapping parity for all mouse-only module editors.
  - Expose focused-control metadata (name, value, unit, bounds) via a lightweight accessibility bridge so screen readers can announce active controls.

### 6.2 Content-Addressed Project Bundles & Version Asset Retention
- **Observation:** `.symbiosis` is currently a single JSON file (`src/app/project.zig`, up to 320 MiB) carrying 25 schema versions. Serializing/parsing large JSON files with embedded samples and curves adds main-thread overhead during auto-versions (`src/app/versions.zig`), and older project versions can break if external recordings are moved or deleted.
- **Improvement:**
  - Introduce an optional bundle format (directory or uncompressed ZIP container) keeping human-readable JSON for song structure/patching while storing audio recordings, plug-in state blobs, and version snapshots as content-addressed (SHA-256 deduplicated) binary chunks. This makes auto-versioning near-instant and guarantees historical versions never lose audio assets.

---

## 7. Codebase Health, Maintainability & Docs

### 7.1 Modularize Largest Monolith Files
- **Observation:** Line counts across core files show heavy concentration:
  - `src/app/ui.zig`: **3,819 lines**
  - `src/app/project.zig`: **2,703 lines**
  - `src/app/session.zig`: **1,991 lines**
  - `src/rack/module.zig`: **1,951 lines**
  - `src/rack/plugin.zig`: **1,665 lines**
  - `src/app/window.zig`: **1,541 lines**
- **Improvement:**
  - Split `src/app/project.zig` into `schema.zig`, `migrate.zig` (v5–v25 compatibility), and `codec.zig`.
  - Split `src/app/ui.zig` `Action` handling into domain dispatchers (`dispatch_transport.zig`, `dispatch_rack.zig`, `dispatch_mix.zig`, etc.).
  - Separate AppKit/Objective-C bindings in `src/app/window.zig` from platform-neutral window lifecycle logic (also directly enabling Section 5.1).

### 7.2 Synchronize Documentation with the Live Codebase
- **Observation:** Rapid feature development has left `README.md` `## Limits` and earlier roadmap docs partially out of sync with actual v25 capabilities:
  - `README.md` still states *"Automation belongs to clips, on the timeline too, so nothing moves without one"*, even though independent song automation (`automated = 13`, `ctx.arrangement` in `src/rack/patch.zig`) is already implemented.
  - `README.md` still states *"The stage is in the main window and not on a second screen"*, even though `src/app/ui/stage_window.zig` and `src/app/windows.zig` now support secondary stage/mixer windows.
- **Improvement:**
  - Audit and update `README.md` `## Limits` and consolidate overlapping roadmap docs (`FEATURE_PROPOSALS.md`, `DAW_FEATURE_COMPLETENESS.md`) so there is one accurate, current source of truth.

### 7.3 Fast Developer Test Loops & Audio-Regression CI
- **Observation:** `zig build test-app` compiles and executes 24 sharded test processes, which is thorough but slow for tight inner-loop iteration.
- **Improvement:**
  - Add a `zig build test-smoke` target covering core engine/session/project invariants in <10 seconds.
  - Wire `src/bench_graph.zig` into CI to fail on real-time callback p99 regressions, non-finite audio outputs, or unexpected audio-thread allocations.

---

## 8. Prioritized Execution Roadmap

| Priority | Initiative | Impact | Effort | Primary Starting Points |
| --- | --- | --- | --- | --- |
| **P0** | Graduate isolated plug-in hosting to default + crash recovery UI | Eliminates #1 DAW crash vector | Medium | `src/rack/plugin/live.zig`, `src/rack/plugin.zig` |
| **P0** | Multi-core parallel `Plan.run` DAG execution | Unlocks true 256-track scalability | Large | `src/rack/patch.zig`, `src/bench_graph.zig` |
| **P0** | Sync `README.md` Limits & roadmap docs with v25 codebase | Removes user/contributor confusion | Small | `README.md`, `Docs/` |
| **P1** | Lift fixed `Curves` limits + automate clip gain/pitch & bypass | Removes major mixing/MPE ceiling | Medium | `src/rack/curves.zig`, `src/rack/patch.zig` |
| **P1** | Native plug-in GUI Touch/Latch automation takeover | Fixes friction with 3rd-party plug-ins | Small | `src/rack/plugin/{clap,vst3,unit}.zig` |
| **P1** | Formant-preserving vocal stretch + auto warp pins | Major audio-editing quality leap | Medium | `src/rack/tape.zig`, `src/fx/mockingbird.zig` |
| **P1** | Per-track MIDI output routing + preserve note metadata in MIDI FX | Completes MIDI/Tracker workflow | Small–Med | `src/app/midi.zig`, `src/midi/` |
| **P1** | Cross-platform desktop editor backend (Win32 / Wayland) + ASIO | Expands DAW beyond macOS | Large | `src/app/window.zig`, `src/drivers/` |
| **P2** | Content-addressed project bundle + version asset retention | Fast auto-saves & bulletproof history | Medium | `src/app/project.zig`, `src/app/versions.zig` |
| **P2** | Section-aware chords + multi-meter `Score` / MusicXML | Elevates composition & scoring | Medium | `src/theory/`, `src/app/ui/score.zig` |
| **P2** | UI scaling (75–200%), high-contrast, keyboard parity & accessibility | Professional usability & inclusion | Medium | `src/app/screen.zig`, `src/app/ui.zig` |
| **P2** | Modularize monoliths (`ui.zig`, `project.zig`, `window.zig`) | Faster builds & safer contributions | Medium | `src/app/{ui,project,window}.zig` |
