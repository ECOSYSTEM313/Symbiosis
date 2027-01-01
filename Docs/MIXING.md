# Symbiosis mixing review

The [operator guide](GUIDE.md#mixing) covers the MIX tab and the [Mixer Window](GUIDE.md#mixer-window). This review maps the feature ideas to the implementation and identifies the boundaries that still matter for a studio session.

## What the review found

| Area | Existing implementation | Changes in this pass |
| --- | --- | --- |
| Audio graph | The rack compiles cables into a processing plan. It compensates reported latency at joins outside feedback loops. Tracks, groups and returns already use the same channel module. | Extended the channel and output modules in the existing graph so playback and offline rendering share the gain calculations. |
| Console | Four send jacks, summing groups, effects, sidechains and direct hardware outputs already existed. The sends all followed the fader. | Added separate tap switches, mono panning, stereo width, trim, polarity, solo safe, relative level and four shared VCAs. The existing device chain supplies EQ, dynamics and analog modeling. |
| Automation | Clip lanes, MIDI input, Read, Touch, Latch and Off already shared the same parameter addresses. | Added Touch/Latch, an explicit write pass, a separate preview value, range punch and three project scenes with A/B blending. |
| Clip editing | Takes, comping, gain, transposition, warp and pins already worked against the original sound. | Added independent polarity and fade shapes in musical time. The waveform and playback use the same envelope. |
| Monitoring | A track could leave by a hardware pair. The browser and metronome already had an output selector. | Two cue mixes can tap a channel while it continues through the mix. Talkback joins the cue outputs. Main monitor controls run after hardware routing. |
| Analysis | The Tidemark meter and loudness-aware export already measured audio. | Added a live master view, correlation, crest factor, three approximate bands, reference measurements and an auditionable trim suggestion. A later pass added the [reference track](GUIDE.md#reference-track): heard in place of the mix at its loudness, and compared as a whole and by instrument. |
| Recall | Undo, project versions, device settings by name and offline project copies already existed. | Scenes participate in history and project files. New settings have neutral defaults. Version 12 marks projects that use the new mix or clip features. |

## Signal flow

1. Each clip plays through its track’s instruments and devices. Audio clip polarity and fades are applied to the clip before track processing. The channel then applies drive, optional transformer and preamp stages with gain compensation, and EQ.
2. Each channel has 16 stereo sends, A–P, with independent pre/post switches. The channel applies width or mono fold-down, trim, polarity, mute and pan. Pre-fader sends and both cues tap here. Solo and group mute also affect these taps.
3. The output gain is the linear fader gain multiplied by the gain corresponding to the sum of OFFSET and the linked VCA values in dB. Post-fader sends tap here. A group applies its own channel controls to the sum it receives.
4. The master fader and trim precede measurement. The live output ceiling follows measurement. The monitor controls affect the physical main pair after the click, browser and direct outputs have been routed.

The audio callback uses the existing block schedule and gain smoothing. The meter publishes readings every 100 ms. It starts when MIX opens and continues while the song plays. The editor builds scenes and automation edits outside the callback. A punch constructs a draft and commits it only when the edits fit. Previews leave stored parameter values alone until KEEP.

## Native channel processing

The [strip](../src/rack/strip.zig) keeps the original 25 parameter addresses. The next 20 cover preamp, drive, iron and EQ. Version 24 stores projects using the new controls, including links and captured mix settings. A project with untouched strips and no references to them can keep its earlier format. Recalling a scene from before version 24 leaves the new controls alone. The next four choose an old equalizer, its amplifier, its drive and the place of its dip. Version 27 stores projects that use them, that link to them or that have a captured mix. A project with only the desk EQ still gets version 24.

The [processor](../src/rack/desk_eq.zig) shares the native Glowworm X02 circuit curves. It runs at the session sample rate without oversampling or added latency. The models are creative voicings. They have not been calibrated against specific hardware. Changing models fades through dry. The EQ interpolates filter settings over 5 ms. A clean, flat channel skips per-sample processing for both stages.

High-pass, low-pass, four tone bands and a low-frequency dip share one stereo filter cascade. Both plots evaluate the target response using the same coefficients. They show the combined EQ response before trim, independent of preamp harmonics. Dragging a dot edits one band's frequency and gain, including when other bands overlap it.

## Old equalizers

[heirloom.zig](../src/fx/heirloom.zig) holds nine models after the notes in [EQS](EQS). Eight of them come down to one form: a node with branches of a coil and a capacitor, or one of them, whose currents add to the output and load the node. Bands with a node of their own are independent. Fern A has one node for the shelves and one for the middle bands. Basalt MP has one for all lifts and one for all cuts. Clay M5 has a single one. Each node is solved within the sample. Clay P1 is a ladder of its own and solved the same way.

| Compared with the notes at 192 kHz | Largest difference allowed by the tests |
| --- | --- |
| Bells and shelves of both Oaks, Brown E and Black E, and their high passes | 0.02 dB, 0.05 dB at 12 kHz |
| Fern A with all bands and with an idle neighbor | 0.05 dB |
| Clay M5 with three bands, and with a peak and a dip at the same place | 0.03 dB |
| Clay P1 with lift, cut and both, its peak and its top | 0.05 dB, 0.1 dB at 16 kHz |
| Basalt MP with four bands, set by gain instead of its own amount knob | 0.35 dB |

For Flint 55 the tests only check that a larger gain makes a narrower bell. The rendered sound follows the drawn curve within 0.03 dB at 44.1 and 96 kHz. The notes run at four times the rate to keep overtones from folding back. Here the filters and amplifiers run at the session rate so that a channel adds no latency. Close to the top the bells get narrower than in the notes, and a hard drive on bright sounds folds back some overtones. A session at 96 kHz has less of both.

The amplifiers are the Glowworm stages with their own drive, not the circuits of the notes. The transformers stay even down to a few hertz until they fill up. Class AB has feedback around it.

On one Mac with an optimized build, a model took 15 to 23 ns per stereo frame without its amplifier and 33 to 65 ns with it. That is at most 0.32% of one core per channel at 48 kHz.

Run `zig build test-fx -- heirloom` for the models and both devices, `zig build test-app -- 'mix desk'` for the channel, and `zig build test-app -- equalizers` for the project format.

## Verification

Run `zig build test-app -- 'detached mixer'` for window gestures, scrolling, inserts and preview, and `zig build test-app -- 'mixer inserts'` for editor dispatch with simulated devices. Run `zig build test-app -- 'channel desk'` for project compatibility, links, offline copies and scene recall. The mix desk tests compare the EQ response with rendered sine waves and exercise bypass and model changes.

For the channel EQ change, a one-bar render of a version 6 session at 48 kHz matched the earlier build across all 369,230 sample values in a stereo 16-bit WAV with a two-second tail. A 32-bit float render with no tail matched across all 177,230 values. A version 24 copy with nonzero EQ settings, EQ bypassed and no active preamp or transformer gave the same samples in both comparisons. Enabling the EQ or selecting Class A with Nickel changed the output in separate renders.

An offline check loaded and rendered a 48-track project with 167 modules and 13 inserts on one channel. A 1600 × 960 mixer showed eight faders alongside the master and inspector, and six of the 13 inserts. Live deadline margin at that load still needs measurement.

Run `zig build test-app -- 'mix desk'` for the focused tests and `zig build test-app -Doptimize=ReleaseSafe` for the application suite. The focused tests cover gain and tap placement, cue separation, talkback, solo safe, group mute, meter readings, master suggestions, preview cancellation, range punch, automation ownership, scene recall, undo, project reload and clip envelopes.

A two-bar render of the bundled session saved by the earlier Symbiosis build matched its render in the new build across all 354,460 sample values. The earlier build also read the new session with the extra controls left at their defaults.

A one-bar offline check used the bundled session, 32-bit floating-point WAV output, no dither and no tail. Removing the new mix fields to model a legacy session produced identical samples. Setting both cues to 100 on every channel also produced identical master samples. With MASTER DB at −6 dB, the largest absolute difference from the expected scaled output was below 0.00000004 across 177,230 sample values.

The interface tests use simulated hardware. Before using the cues in a session, check pair assignments at low volume, confirm talkback drops out when released, route a click and a direct output separately, and compare a live capture with the monitor controls on and off. Disconnect and reconnect the interface to check that an unavailable cue remains silent.

## Current mixer and remaining work

The [Mixer Window](GUIDE.md#mixer-window) shares the project's channels, automation and undo history. Channel inspection and scrolling are local to that window. Inserts include the serial chain and audio processors on parallel rack branches. View lock protects the main window when an insert needs the Devices or Rack view. With Set List open, Space follows the selected section's launch and stop rules. Run `zig build test-app -- 'Mixer Space'` to check that path.

- The existing host supports CLAP, VST3 and Audio Units. The graph processes stereo pairs. Multichannel buses, immersive panning, binaural monitoring, calibrated hardware inserts, speaker profiles and separate cue latency alignment remain open.
- Groups have one level. VCAs can overlap. Record safe, nested summing folders and motorized controller feedback need further work.
- [Song automation](GUIDE.md#song-automation) spans clips and empty bars. Editing several lanes together, sample-anchored lanes, timed scene transitions and recall of plug-in state and routing in mix scenes remain open.
- [Freeze and commit](GUIDE.md#freezing-a-track) are available. An audio clip has a chopper, a tape stop and a filter of its own, and the Timeline can crossfade neighbouring clips by itself. Whole device chains for one clip, spectral repair and editable processing renders remain open.
- The master meter's three bands are a broad view. The [reference track](GUIDE.md#reference-track) compares whole songs, so a verse of yours is held against all of theirs. Comparing one section with one section, advice on masking between your own tracks (Emerald only marks it) and independent standards validation require further work.
- [Isolated hosting](GUIDE.md#isolated-playback-and-editor-windows-experimental) is optional. Worker restart, state recovery and editor closure have automated coverage. Commercial plug-in compatibility, AAF and broadcast metadata still need work.
- Projects support 256 tracks including groups and returns. [MIDI hardware stacks](GUIDE.md#instruments-outside-the-computer) share their parent strip. Each layer consumes one rack module. The rack holds 2,048 modules, so complex patches can run out before the track limit. [Measurements](Optimization.md#graph-and-playback-benchmarks) cover representative clip playback and synth loads on one Mac. Check the target audio interface, plug-ins and buffer size before performing.
