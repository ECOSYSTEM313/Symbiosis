# Beta checks

Use the [release guide](RELEASE.md) to check the build, generated reference and platform coverage before recording a release decision.

Run from the repository root on macOS with Zig 0.17.1. Record the commit, local changes, macOS version, audio device, sample rate and buffer size with the results. The [readiness list](READINESS.md#needs-hardware) tracks the equipment still to try.

## Build and regression tests

```sh
zig build -Doptimize=ReleaseSafe
zig build test -j4 --summary all
python3 -B tools/test_local_mix.py
app=zig-out/Symbiosis.app/Contents/MacOS/Symbiosis
python3 -B tests/dawproject.py --app "$app"
```

The build summary counts build steps. The test runner splits some modules across processes. Use `TIMES=1` to see each successful test name. Run one copy of the network tests at a time. The Bonjour test registers a local tablet service. If it fails, record the error and run `zig build test-control -- 'Bonjour finds'` independently.

The plug-in isolation checks require the built executable. The second variable enables a native Audio Unit window that opens and closes during the test. Run from a logged-in desktop with no other test run in progress.

```sh
worker="$PWD/zig-out/Symbiosis.app/Contents/MacOS/Symbiosis"
SYMBIOSIS_TEST_WORKER="$worker" SYMBIOSIS_TEST_EDITOR_WORKER="$worker" \
  TIMES=1 zig build test-app -j1 -- isolated
```

## Audio editing

- Open a recording on the timeline with warp off. Put a loud hit just beyond a trimmed block. Change tempo halfway through the block, then try a ramp and a repeat. **Normalize** should count the hit only if a pass reaches it. Repeat with a reversed take and warp pins. Check the gain after undo and redo.
- Turn on **SPEC** for a long recording with an isolated click. Wait for the picture to fill in, zoom around the click and compare its time to the waveform. Change gain and fades, then switch clips during a redraw. The old picture should disappear. Stop playback and confirm that the new picture still finishes.
- Normalization measures source samples. Check the final output meter separately after mixing, crossfades and effects.

## Real-time playback

```sh
zig build bench-realtime
zig build bench-graph -- mode=all frames=128 rate=48000 blocks=3000 warmup=256
zig build bench-graph -- mode=tracks tracks=64 midi=8 frames=128 rate=48000 blocks=3000 warmup=256
"$app" device 10
"$app" device 10 decks
"$app" device 10 tracks 64 8
```

The first command times an offline scheduler experiment. The graph benchmarks time the rack engine without device I/O. The last three commands render silently through the selected output device. Check the callback count, peak, maximum duration, late runs, invalid samples and driver overloads. Repeat a miss both at idle and while editing a busy session. In the editor, switch clips, add and remove cables, seek, scroll and change zoom while watching the performance counters. Log any gaps and the action that triggered them. A short silent run cannot establish live reliability.

## Save and recovery

- Open a copy of a project made when Hush used **REDUCE DB**. Verify the setting, controller mapping, mix memory and automation under **CUT DB** after saving and reopening.
- Move an MP3, save while it is missing, then reconnect it. Check start, reverse and gain after undo, redo and reopening. Repeat with a separated stem whose source returns at its original path.
- Exchange the DAWproject fixture with another DAW. Compare track count, timing, fades and first audible samples after the round trip. The Python check above tests the local importer and exporter.

## Listening

```sh
SYMBIOSIS_LISTEN="$PWD/zig-out/listen-$(date +%s)" zig build test-app -- 'listening checks'
```

The [test](../src/app/listening_tests.zig) creates a new directory and writes twelve 48 kHz stereo WAV files at 24 bits. With the variable unset, it runs the same numerical checks without writing files.

- Compare **01-reference**, **02-noisy** and **03-hush** at the same gain. Listen through the lead-in, the sustained synthetic vowel and the end. Check residual hiss, flutter and loss of brightness. Processing latency is already removed.
- Compare **04-voice-up-four** to **01-reference**. Check the four-semitone rise, vowel character and transitions to silence. Follow with a dry vocal recording that has breaths and consonants.
- The eight named instrument files use the same held A3 at velocity 100, with one second held and two seconds of release. Check attacks, clicks, uneven levels and tails. Then try chords and velocity changes on the actual instruments. Record the filename and time of any problem.

## Synchronization

Run `zig build test-control` for loopback and simulated clocks. Run `zig build test-app -- rack.sync_tests` for the MIDI transport. Then rehearse with two computers that have different uptimes, a physical MIDI clock and a recorder.

1. Start the leader before joining the second machine. Record both clicks on separate channels. Measure their offset at the first shared downbeat and again after several minutes.
2. Change tempo on each side, stop and restart with shared transport enabled, then disconnect and rejoin. Check for missed launches and drift.
3. With MIDI time code enabled, seek while playing and cross a ramp and an off-grid loop boundary. Compare clock timestamps with recorded audio. Note any duplicated ticks, skipped time code or persistent offset and the receiving device.

## Packaging

Verify the app bundle with `codesign --verify --deep --strict zig-out/Symbiosis.app`. The local build uses an ad hoc signature. Distribution still needs a Developer ID signature, notarization and a clean-machine launch check.

## Measurements on 31 December 2026

Apple M3 Pro, macOS 26.5.1, native ReleaseSafe build. The timings below describe this machine during the review. They are not guarantees for a live set.

At 48 kHz and 128 frames the engine had 2.667 ms per block. Each run used 256 warm-up blocks and 3,000 measured blocks.

| Offline engine workload | Median | 99th percentile | Worst | Late blocks |
| --- | ---: | ---: | ---: | ---: |
| 56 audio tracks and 8 MIDI synths | 0.608 ms | 0.831 ms | 1.499 ms | 0 |
| Six decks | 0.071 ms | 0.094 ms | 0.243 ms | 0 |
| Six decks with key lock | 0.065 ms | 0.551 ms | 1.063 ms | 0 |

The separate scheduler experiment had three late serial blocks out of 10,000 at 96 kHz and 32 frames during compilation. The helper modes met that deadline on this run. All four modes met the 48 kHz, 64-frame deadline.

A 150-second noise sample at 48 kHz across 1,200 columns took 61 ms to analyze in the previous sampled view. The progressive version processed all 7,200 windows in 38 redraws, with 90 ms total analysis time and 3.7 ms for the slowest batch. All 115,200 cells matched a single pass of the new algorithm. Compared with the old algorithm run without sampling, 10,983 low-frequency cells were up to 7 brightness steps darker out of 255. The new calculation interpolates within each window before taking the maximum, so adjacent bins from different moments no longer combine into one peak. These measurements isolate the spectrum calculation and exclude painting the window.

On the listening fixture, Hush reduced mean squared error against the clean signal by 7.87 dB. The quiet lead-in from 0.50 to 0.75 seconds was 11.98 dB quieter. A four-semitone pitch shift moved the strongest component from 180.0 Hz to 226.8 Hz. The reference and shifted files both peaked at −15.4 dBFS. The eight instrument files peaked between −23.5 and −11.3 dBFS. These measurements leave tone quality and real-vocal behavior for an ear check.

The built-in Mac output ran at 48 kHz with 512-frame buffers. One driver overload occurred on the starter song during the first check under build load. None of the measured callbacks exceeded its deadline. After compilation, three ten-second runs gave 938 timed callbacks each with no overloads, late callbacks or invalid samples. The longest callback took 6.111 ms for the starter song, 2.122 ms for six decks and 5.755 ms for 64 tracks. The offline scheduler repeat had zero late blocks across all eight configurations. Longer tests under load and an external interface rehearsal remain open.

The combined ReleaseSafe build and test run passed all 190 steps across the app build and 19 test targets. The seven additional worker tests passed with the same app, including a deliberate stall, a crash, cancellation of an export and undo with an Audio Unit window. macOS reported duplicate Objective-C classes in Apple's CoreAudioKit and CoreAudioAUUI during that window check. The seven mixer tests, rendered DAWproject round trip, seven MP3 comparisons, device reference comparison and local signature verification passed. Bonjour registration failed once with overlapping runs and then passed separately and in the full run.

The MPC test covers the supported subset. It lists 27 effects outside that build, including Hush. No hardware MPC, external MIDI clock, second SynQ computer or independent DAW was used.
