# Symbiosis Feature Review and Roadmap

**Reviewed: 25 December 2026**

This review uses the current Symbiosis README and worktree as the product
baseline, and compares capability areas with Bitwig Studio and Ableton Live
using their official feature pages. The comparison covers the major production,
editing, sound-design, performance, plug-in, and interchange workflows; it is
not a device-by-device inventory of bundled sounds, presets, or third-party
ecosystems.

## Executive summary

Symbiosis already has a distinctive combination of a clip-launch grid, a
patchable instrument rack, circuit-model instruments, extensive clip
automation, audio take comping, project versions, render/stem export, and
Watershed source separation. Several ideas in earlier versions of this
roadmap—export, take comping, automation, and project backups—are now present
and should not be treated as unbuilt headline features.

The clearest remaining gaps, also visible in the current README's limits, are:

1. A linear arrangement and transport that can move between arrangement and
   clip launching.
2. Track groups and a richer stem/mix workflow.
3. Audio warp markers and a tempo map.
4. Per-note expression (MPE), plus more flexible MIDI routing.
5. Plug-in crash isolation and multi-output routing.
6. Audio-to-MIDI, capture-after-playing, and cross-DAW project interchange.

These are opportunity areas, not a feature-count contest. Symbiosis should
build on what already sets it apart: its rack graph, circuit models,
deterministic sequencer, project history, and local Watershed processing.

## Current Symbiosis progress

| Area | Current capability | Remaining opportunity |
| --- | --- | --- |
| Clip launching | Grid of scenes and clips, row launch, choice of launch timing, follow choices, linked clips; writing a performance onto the Timeline | Gate launch (play while held); linked blocks on the Timeline |
| Automation | Clip lanes for instrument, effect, plug-in, rack, mixer, send, mute, and MIDI-wheel parameters; Read, Touch, Latch, and Off | Automation independent of a clip; more lanes and event automation in an arrangement |
| Audio takes | Multiple takes, audition/mute/keep, section comping, fades, flattening, and MIDI controls | Compare/recover comp states and improve take organization |
| Export | Master, stems, scenes, clips, and live capture; multiple formats, tails, fades, normalization, tags, and command-line rendering | Stem categories and batch workflows; preserve the current signal-path semantics |
| Project versions | Timed and named versions, look/restore, recovery after an unexpected exit, and copy/paste of selected content | Copy tracks/devices and preserve referenced recordings across old versions |
| Source separation | Watershed makes voice, drums, bass, and residual streams; local inference after model setup, with output tracks routed through the original track | Broader musical validation, batch processing, stem categories, and easier reruns |
| Sound and synthesis | Patchable rack, broad effects, drum synths, samplers, and modeled Roland, Korg, Sequential/Oberheim, and Moog circuits | Keep adding focused capabilities only where they improve the workflow, rather than duplicating device catalogs |
| MIDI | Sequencer, piano roll, MIDI effects, device mapping, sync, clock, and controller feedback | MPE/per-note expression and track-specific output routing |
| Plug-ins | Audio Units, CLAP, and VST3 with parameter, notes, CV, and sidechain connections | Loaded plug-ins are in-process and only their first output is used; improve fault containment and bus support |

## Feature-domain comparison

The competitor columns summarize advertised capabilities in official product
materials, not a claim that every feature is available in every edition or
stable release. See [Research sources](#research-sources) for current-version
notes.

| Capability area | Symbiosis | Bitwig Studio | Ableton Live | Product implication |
| --- | --- | --- | --- | --- |
| Nonlinear clip performance | Clip/scene grid, launch timing, follow choices, linked clips, MIDI mapping | Clip Launcher integrated with Arranger | Session View integrated with Arrangement | The grid and Timeline work together; gate launch is the gap |
| Linear arrangement | Timeline with blocks, takes, fades, automatic crossfades, tempo and meter changes, recording and writing from the grid | Arranger timeline and audio comping | Arrangement View, recording Session performances into the timeline, audio/MIDI comping | Polish from real use rather than new views |
| Audio comping | Audio take lanes and section comping | Comping in Arranger and Clip Launcher | Audio and MIDI take comping | Current audio workflow is competitive; preserve non-destructive takes |
| Audio timing/editing | Warp modes (Off, Re-pitch, Beats, Tones, Texture, Mix), loop, reverse, transpose | Multiple stretching algorithms, clip-level audio editing, onset splitting, aliases | Real-time warping, warp markers, tempo changes, and clip editing | Add visual warp points and project tempo changes before adding more stretch algorithms |
| Source separation | Watershed separates voice, drums, bass, and rest; processing is local once the model is installed | Official materials advertise integrated stem separation and stem-oriented workflows; 6.2 beta notes describe up to six stems | Live 13 page does not list source separation among its launch highlights | Watershed is a strong feature, but quality validation and stem workflow matter as much as the model |
| Tracks and mixing | MIDI/audio tracks, groups, returns, mixer, rack routing | Audio, instrument, hybrid and group tracks; groups can nest | Audio/MIDI tracks, Group tracks, mixer routing | Nested groups are the remaining difference |
| MIDI editing and generation | Piano roll, deterministic sequencer, scale-aware generators, MIDI effects including chance/random/ratchet | Dynamic notes, per-note data, Operators, note editing and modulation | MIDI transformations/generators, scale-aware tools, Capture MIDI, audio-to-MIDI | Preserve Symbiosis's deterministic generator; add capture-after-playing and audio-to-MIDI where useful |
| Expression | Pitch bend, modulation, pressure, pedal, and rack CV; MPE currently bends voices together | MPE/CV and per-note pitch, pressure, pan, and other note data | MPE input/editing and MPE-capable instruments | MPE/per-note expression is a high-value gap for modern controllers |
| Automation and modulation | Clip-based lanes across rack, mixer, plug-ins, and MIDI wheels; rack CV/LFO | Clip and track automation plus an extensive audio-rate modulation system | Automation, MIDI mapping, Max for Live device ecosystem; Live 13 advertises Capture Automation | Add independent automation and reusable modulators; do not rebuild clip automation |
| Modular sound design | Native cable-based rack and modeled circuits | The Grid for instruments, effects, and note devices; extensive modulators | Racks, macros, and Max for Live in Suite | Symbiosis has a strong native modular identity; improve patch reuse and modulation reach |
| Plug-in reliability and routing | AU/CLAP/VST3; in-process load; first output only | VST/CLAP crash protection, sidechain, multi-out and 32/64-bit bridging | Plug-in ecosystem; Live 13 advertises ARA 2 | Process isolation, multi-bus routing, and ARA are concrete compatibility opportunities |
| Hardware synchronization | [Ableton Link](GUIDE.md#ableton-link), MIDI clock and time code in and out, remote maps, device feedback, CV | MIDI/CV, MIDI Clock, MIDI Timecode, Ableton Link, and broad I/O support | Ableton Link, external hardware, tempo following | Test Link and time code against real devices |
| Projects and portability | Project files, collecting sounds, full project versions | Multiple open projects, drag-and-drop between projects, DAWproject interchange | Sets, Packs, and project collection workflows | DAWproject and safe cross-project reuse can lower migration friction |
| Export | Master/stems, selected scenes/clips, live capture, formats and delivery controls | Multi-track audio export and stem workflows | Audio/video export and Live 13 tempo/time-signature export improvements | Export is already broad; next work should improve stem selection and handoff, not reimplement bounce |
| Interface and browsing | Browser, grid, rack, clip/editor panels, keyboard shortcuts | Context-aware browser, flexible display profiles, multi-screen and touch support | Contextual browsing; Push hardware workflow | Favor focused browser actions, configurable layouts, and controller access over copying proprietary hardware |

## Proposed features

### 1. Arrangement view with performance capture

Add a linear timeline that coexists with the clip grid. Users should be able
to place clips, edit their boundaries, set loop and punch ranges, and record
scene launches into the arrangement. The same transport and rack should serve
both views.

**MVP:** Timeline playback of clips, move/copy/duplicate, loop range, and
recording a launched scene sequence into the timeline.

**Why first:** This is the largest workflow gap relative to both competitors
and makes composition, automation, and export ranges easier to manage.

### 2. Track groups and stem mixer

Add named groups with shared routing, effects, mute/solo, and level controls.
Add optional stem types (for example voice, drums, bass, and other) so
Watershed-created tracks can be managed as a coordinated set rather than only
as independent tracks.

**MVP:** One-level groups with shared mute, solo, level, and group export;
Watershed outputs can be assigned a stem type automatically.

**Design rule:** A track that routes through a group must be represented once
in the exported signal path. Group effects and sends must not be double-counted
in stems.

### 3. Audio warp markers and tempo map

Show audio transients and editable beat/bar anchors in the clip waveform. Add
tempo-map points and ramps so one project can change tempo without flattening
clips or losing their source timing.

Manual warp markers, bar/beat alignment, stepwise tempo points and
[linear tempo ramps](GUIDE.md#tempo-ramps) are available. Songs from files are
[warped by themselves](GUIDE.md#in-time-by-itself), and clips can be
[sliced to drum pads](GUIDE.md#slices).

### 4. Per-note expression and MPE

Extend notes and the event pipeline to carry per-note pitch, pressure,
timbre, and note identity through MIDI input, piano-roll editing, plug-ins,
and compatible rack voices.

**MVP:** MPE input with per-note pitch and pressure recorded into a clip and
played back through compatible instruments; then add timbre mapping and
per-note editing.

### 5. Plug-in isolation, multiple buses, and ARA

Move loaded plug-ins into a fault-contained host process, report crashes, and
allow projects to reopen with the failed plug-in state intact. Discover and
route supported audio/MIDI buses instead of silently limiting a module to
its first output. Evaluate ARA 2 support for compatible audio-editing
plug-ins.

**MVP:** Process isolation for one plug-in instance, clear crash recovery,
and user-selectable input/output buses; ARA is a separate compatibility
milestone.

### 6. Reusable modulation sources

Complement clip automation and rack CV with reusable modulators that can
target multiple parameters at audio or control rates. Include per-voice and
project/track scopes, visualization, smoothing, and modulation depth controls.

**MVP:** Reusable LFO and envelope-follower sources assignable to rack
parameters and supported plug-in parameters, with per-voice operation where
the target supports it.

### 7. Capture MIDI and audio-to-MIDI

Provide a retrospective MIDI buffer so a performance can be committed after
the player stops, plus audio-to-MIDI extraction for rhythmic, monophonic, and
harmonic material.

**MVP:** Capture the last played MIDI phrase into the open or a new clip.
Audio-to-MIDI should follow as a separate project, with confidence display,
editable results, and explicit local-processing/privacy choices.

### 8. DAWproject and cross-project reuse

[DAWproject 1.0 exchange](DAWPROJECT.md) now includes an import and export
preview, a [practice file](Exchange%20Check.dawproject), and round-trip tests.
The interchange file can carry plug-in state. Import opens the plug-ins that are
installed and lists the others. Check playback and recall in a second DAW before
extending plug-in support.

For native songs, see [taking tracks and devices into another song](GUIDE.md#taking-tracks-and-devices-into-another-song).

### 9. Stem separation quality and workflow

Watershed is implemented; the next work is not simply to add a second
separator. Create a repeatable evaluation set across speech, bands, acoustic
recordings, electronic tracks, quiet sources, and transient-heavy material.
Track artifact rates and bleed, particularly the known kick/bass confusion.

Then add cancellation/retry/resume, batch processing, stem labels, source
clip-to-stem navigation, and separated-stem export. Keep inference local and
make model setup, provenance, and licensing explicit.

**MVP:** Automated quality checks for representative local fixtures and
batch processing of selected clips with predictable output naming.

### 10. Improve project-version recovery and reuse

Project versions and crash recovery now exist. Improve them by preserving
audio assets referenced only by older versions and allowing a user to copy a
whole track or rack device from a prior version into the current project.
Show a concise diff for tracks, routing, clips, and plug-in state before
restoring.

**MVP:** Version asset retention and copy-track-from-version with a clear
missing-plug-in report.

### 11. Controller and layout profiles

Make the existing keyboard/MIDI-first UI easier to adapt to different
controllers, screens, and performance contexts. Save named layouts, controller
assignments, and browser/detail visibility with the project or as reusable
profiles.

**MVP:** Named interface profiles plus import/export of MIDI maps. Keep
hardware-specific support optional.

## Delivery order

### Foundation: composition and routing

1. Arrangement view and performance capture
2. Track groups, routing, and stem mixer
3. Audio warp markers and tempo map

### Expression and interoperability

4. MPE/per-note expression
5. Plug-in isolation and multi-bus routing
6. Reusable modulation sources
7. DAWproject and cross-project reuse

### Workflow differentiators

8. Capture MIDI and audio-to-MIDI
9. Watershed quality, batch, and stem workflows
10. Version asset retention and track/device reuse
11. Controller and layout profiles

The sequence is a recommendation, not a dependency graph. Each item should
ship only after project save/load, undo/redo, playback, export, and MIDI
control have been checked for the data it changes.

## Research sources

Official product pages reviewed on 25 December 2026:

- [Bitwig Studio overview](https://www.bitwig.com/overview/) — editing,
  comping, hybrid tracks, audio events, modulation, The Grid, hardware, and
  project workflow.
- [Bitwig Studio feature list](https://www.bitwig.com/feature-list/) —
  track types, groups, plug-in formats, audio I/O, stretching, MPE, export,
  and edition differences.
- [Bitwig Studio What's New](https://www.bitwig.com/whats-new/) — describes
  Bitwig 6.2 as public beta and advertises stem separation/workflows, ARA,
  track presets, and modulation updates. Beta features are not treated here
  as established stable-release parity.
- [Ableton Live](https://www.ableton.com/en/live/) — Live 13 feature list
  and release status. The official page says Live 13 is forthcoming in early
  2027; its announced Step Sequencer, ARA 2, Capture Automation, and related
  features are therefore identified as upcoming, not generally released.
- [What is Live?](https://www.ableton.com/en/live/what-is-live/) — Session
  and Arrangement workflows, comping, Capture MIDI, audio-to-MIDI, warping,
  instruments, effects, performance, and tempo following.
- [Compare Live editions](https://www.ableton.com/en/live/compare-editions/)
  — edition-dependent capabilities such as Max for Live and included
  instruments/effects.

## Cross-feature requirements

- New session data must survive project save/load, project versions,
  undo/redo, crash recovery, and cross-project copying where applicable.
- Do not block or allocate on the audio thread; keep timing deterministic
  across playback, recording, and export.
- Routing and stem exports must reflect the signal graph exactly once.
- Preserve unsupported or missing plug-in state rather than silently
  deleting devices, automation, or cables.
- Make network use and model requirements visible; keep user audio local
  unless the user explicitly chooses otherwise.
- Validate accessibility through keyboard and MIDI mapping for performance
  controls, without making mouse gestures the only workflow.
