# Relay Native • offline DJ toolkit
All implementation and tests use Zig 0.14.1 and the standard library. No JavaScript, browser, server, WebAssembly or external codec dependency. This is a command-line DSP milestone. The previous browser player, library and MIDI hardware adapter are outside this package.

## Build and run
From the extracted directory with Zig 0.14.1 on PATH, run the following on Linux or macOS. On Windows use relay.exe for the executable.

    zig test tests.zig
    zig build-exe main.zig -O ReleaseFast -femit-bin=relay
    ./relay analyze input.wav > analysis.json
    ./relay grid input.wav 128 0.137 > corrected.json
    ./relay stretch input.wav slower.wav 1.25

Use standard mono/stereo RIFF PCM16 WAV, 8–96 kHz on little-endian machines, up to 1 GiB input. Files are held in memory. Supply a new output path. The WAV writer refuses to replace an existing file. JSON goes to standard output. Null estimates indicate insufficient evidence. The manual grid starts at the supplied beat in seconds. It only changes the JSON. No audio is moved.

## Algorithm notes
- beats.zig measures positive changes in short-window RMS across both channels. It folds detected attacks over candidate periods from 60 to 180 BPM, refines a short-window estimate on the full track and fits aligned attacks to reduce drift. The grid extrapolates through intros. It assumes steady tempo and does not determine bar downbeats. Syncopation and half/double tempo can fool it. Grid.nearest supports future cue snapping.
- key.zig summarizes up to 64 half-second windows with a Hann window and Goertzel bank across MIDI frequencies 36–95, folds magnitudes into pitch classes, then ranks 24 weighted major/minor triads. It emits a name and Camelot code when the match is clear. This simple heuristic favors the dominant chord. Tuning drift, anti-phase stereo, relative keys and modulations can mislead it.
- stretch.zig uses waveform similarity overlap-add (WSOLA), 20 ms hops, a shared stereo lag and raised-cosine crossfades. Duration ratio = original BPM / target BPM. To go from 120 to 128 use 0.9375. Range 0.5–2, minimum about 80 ms for non-unity ratios. It aims to preserve pitch. Expect possible transient doubling, smearing or tail artifacts. For cue migration multiply time by the ratio then check transients manually.
- controls.zig preserves the previous Zig cue, MIDI message and PCM primitives as a separately tested module. No MIDI port or playback backend is attached. The CLI calls the analyzer and stretcher directly.
- wav.zig reads and writes PCM samples. Extra metadata chunks are not carried into the exported WAV.

## Validation and next steps
Zig tests cover synthetic clicks at 83, 120, 127.5 and 155 BPM, two isolated triads, silence, malformed input, duration and zero-crossing pitch on opposite-polarity stereo tones, and the controls module. The 440 Hz test allows 3 Hz of counting error. No full-track accuracy or subjective quality benchmark yet. A native DAW should run analysis on background workers, persist manual grid edits alongside hot cues, and use preallocated streaming buffers for live stretch.

Mixxx reference interfaces consulted for module separation
- https://github.com/mixxxdj/mixxx/blob/main/src/analyzer/analyzerbeats.h
- https://github.com/mixxxdj/mixxx/blob/main/src/analyzer/analyzerkey.h
