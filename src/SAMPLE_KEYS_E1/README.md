# Relay Sample Keys 01

Open Relay_Keys.html in desktop Chrome and click Start audio. The file contains the compiled Zig engine, interface and three synthesized single-note samples. It works offline. If your browser restricts local audio worklets, run `python3 -m http.server 8080 --bind 127.0.0.1` from this directory and open http://127.0.0.1:8080/Relay_Keys.html.

## A first patch

1. Try Glass tine. Play A, D and G together. Hold Space, release the keys, then release Space. Use octave buttons to shift the two-octave display. Press lower on a virtual key for higher velocity.
2. Import a short, dry single note. PCM WAV is a good starting point. Set Root to the note you recorded. Middle C is C4. The waveform shows channel one. Drag the left marker to remove silence and the right marker to shorten the note.
3. For a pad, choose a steady portion of the recording, enable Loop, set Attack to 240 ms, Sustain to 85%, Release to 1600 ms and Cutoff to 3500 Hz. Try the lower octave. Both markers define playback and loop boundaries. The attack of the recording repeats if it lies inside the loop.
4. MIDI requests browser permission. All input channels share the instrument. CC64 holds notes, pitch wheel spans ±2 semitones, and CC120 or CC123 clears voices. Switching windows also clears notes. Physical MIDI hardware has not been tested.

Imports stay in memory and disappear on reload. The decoded limit is 1,500,000 frames per channel at the audio context rate, or 31.25 seconds at 48 kHz. Mono duplicates to stereo. Only the first two channels are used. Decoding happens before size validation, so use short files. Loading a new source resets trim, root and active notes. No recording or project persistence yet.

## Build and test

Use Zig 0.14.1 and Python 3. Run `zig test keys.zig` for native tests. Run `python3 build.py` to compile wasm32-freestanding and embed keys.wasm in the HTML template keyboard.in. The HTML has no server dependency. The optional smoke test uses Python Playwright with a local Chromium executable. Set CHROMIUM to its path and run `python3 test.py` on Linux.

## DSP and integration

The source exports one fixed-capacity instance. An AudioWorklet owns WebAssembly memory. Send commands between 128-frame blocks. A native host should allocate per-instance state, validate commands, and split blocks at event offsets. Preconvert PCM to the engine rate. Write left and right planes using source(0) and source(1), then call load, region, params and note. Read render(n) output from buffer(0) and buffer(1) for n ≤ 128. All exported arguments are trusted internal values. Do not send nonfinite parameters or invalid frame counts.

Playback advances by 2^((key − root + bend)/12) frames per output sample. Linear interpolation reads adjacent frames. A forward loop blends the last min(12 ms, one quarter region) with the head, then jumps past the blended head. Effective repeat length is region length minus overlap. This can affect tuning on very short cycles. The one-shot tail fades for up to 3 ms. Each voice has linear ADSR, velocity scaling and a one-pole low-pass. The final bus uses x/sqrt(1+x²) for peak softening.

Voice stealing prefers the oldest releasing voice, then the oldest active voice. Abrupt steals and live region changes can click. The DSP has fixed storage but browser message transfers, including copying samples on the worklet thread, can interrupt playback. Linear interpolation can alias on upward transposition. Sample speed and pitch are linked. There is no claim of production latency or CPU performance.

## Next build for Relay

Prioritize a multisample map. Give each zone an immutable sample ID, key and velocity ranges, tuned root in cents, independent trim and sustain-loop markers, round-robin group and gain. Precompute candidate lists per MIDI note. Select one take per group and crossfade adjacent velocity layers. Retain sample references until every dependent voice finishes. Verify zone boundaries with a 128 × 127 note/velocity sweep.

Then add band-limited resampling, short steal fades, sample-accurate parameter events, asynchronous sample bank swaps and persistent patch files. Move the engine into a per-instance Zig struct before writing a CLAP adapter. Place Relay saturation after the stereo sum for bus coloration, or inside the voice for independent harmonics. Delay any parallel path to match the selected effect latency.
