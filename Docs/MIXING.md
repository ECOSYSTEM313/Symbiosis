# Symbiosis mixing review

The [operator guide](../README.md#mixing) covers the MIX tab. This review maps the feature ideas to the implementation and identifies the boundaries that still matter for a studio session.

## What the review found

| Area | Existing implementation | Changes in this pass |
| --- | --- | --- |
| Audio graph | The rack compiles cables into a processing plan. It compensates reported latency at joins outside feedback loops. Tracks, groups and returns already use the same channel module. | Extended the channel and output modules in the existing graph so playback and offline rendering share the gain calculations. |
| Console | Four send jacks, summing groups, effects, sidechains and direct hardware outputs already existed. The sends all followed the fader. | Added separate tap switches, mono panning, stereo width, trim, polarity, solo safe, relative level and four shared VCAs. The existing device chain supplies EQ, dynamics and analog modeling. |
| Automation | Clip lanes, MIDI input, Read, Touch, Latch and Off already shared the same parameter addresses. | Added Touch/Latch, an explicit write pass, a separate preview value, range punch and three project scenes with A/B blending. |
| Clip editing | Takes, comping, gain, transposition, warp and pins already worked against the original sound. | Added independent polarity and fade shapes in musical time. The waveform and playback use the same envelope. |
| Monitoring | A track could leave by a hardware pair. The browser and metronome already had an output selector. | Two cue mixes can tap a channel while it continues through the mix. Talkback joins the cue outputs. Main monitor controls run after hardware routing. |
| Analysis | The Tidemark meter and loudness-aware export already measured audio. | Added a live master view, correlation, crest factor, three approximate bands, reference measurements and an auditionable trim suggestion. |
| Recall | Undo, project versions, device settings by name and offline project copies already existed. | Scenes participate in history and project files. New settings have neutral defaults. Version 12 marks projects that use the new mix or clip features. |

## Signal flow

1. Each clip plays through its track’s instruments and devices. Audio clip polarity and fades are applied to the clip before track processing.
2. The channel applies width or mono fold-down, trim, polarity, mute and pan. Pre-fader sends and both cues tap here. Solo and group mute also affect these taps.
3. The output gain is the linear fader gain multiplied by the gain corresponding to the sum of OFFSET and the linked VCA values in dB. Post-fader sends tap here. A group applies its own channel controls to the sum it receives.
4. The master fader and trim precede measurement. The live output ceiling follows measurement. The monitor controls affect the physical main pair after the click, browser and direct outputs have been routed.

The audio callback uses the existing block schedule and gain smoothing. The meter publishes readings every 100 ms. It starts when MIX opens and continues while the song plays. The editor builds scenes and automation edits outside the callback. A punch constructs a draft and commits it only when the edits fit. Previews leave stored parameter values alone until KEEP.

## Verification

Run `zig build test-app -- 'mix desk'` for the focused tests and `zig build test-app -Doptimize=ReleaseSafe` for the application suite. The focused tests cover gain and tap placement, cue separation, talkback, solo safe, group mute, meter readings, master suggestions, preview cancellation, range punch, automation ownership, scene recall, undo, project reload and clip envelopes.

A two-bar render of the bundled session saved by the earlier Symbiosis build matched its render in the new build across all 354,460 sample values. The earlier build also read the new session with the extra controls left at their defaults.

A one-bar offline check used the bundled session, 32-bit floating-point WAV output, no dither and no tail. Removing the new mix fields to model a legacy session produced identical samples. Setting both cues to 100 on every channel also produced identical master samples. With MASTER DB at −6 dB, the largest absolute difference from the expected scaled output was below 0.00000004 across 177,230 sample values.

The interface tests use simulated hardware. Before using the cues in a session, check pair assignments at low volume, confirm talkback drops out when released, route a click and a direct output separately, and compare a live capture with the monitor controls on and off. Disconnect and reconnect the interface to check that an unavailable cue remains silent.

## Current mixer and remaining work

The [Mixer Window](../README.md#windows-and-multiple-displays) shares the project's channels, automation and undo history. Channel inspection and scrolling are local to that window. With Set List open, Space follows the selected section's launch and stop rules. Run `zig build test-app -- 'Mixer Space'` to check that path.

- The existing host supports CLAP, VST3 and Audio Units. The graph processes stereo pairs. Multichannel buses, immersive panning, binaural monitoring, calibrated hardware inserts, speaker profiles and separate cue latency alignment remain open.
- Groups have one level. VCAs can overlap. Record safe, nested summing folders and motorized controller feedback need further work.
- [Song automation](../README.md#song-automation) spans clips and empty bars. Editing several lanes together, sample-anchored lanes, timed scene transitions and recall of plug-in state and routing in mix scenes remain open.
- [Freeze and commit](../README.md#freezing-a-track) are available. Clip-specific effect chains, spectral repair, editable processing renders and automatic transitions between adjacent clips remain open.
- The three bands are a broad comparison. The reference stores measurements. Cross-track masking detection, automatic reference alignment and independent standards validation require further work.
- [Isolated hosting](../README.md#isolated-playback-and-editor-windows-experimental) is optional. Worker restart, state recovery and editor closure have automated coverage. Commercial plug-in compatibility, AAF and broadcast metadata still need work.
- The project limit remains 48 tracks, including returns and groups. The proposed 64–1,024 track benchmarks, cross-platform parity and audio-thread performance targets have not been established by this pass.
