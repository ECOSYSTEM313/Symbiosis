# CL1 Memory · R2

[Launch the starter](Open%20CL1%20Memory.command) from Finder to open a separate Symbiosis build with [CL1 Morph already connected to CL1 Memory](CL1%20Memory.symbiosis). Play a note or make a clip. The starter contains no recorded music. Use Save As to keep a clean starting point.

[Open the offline browser editor](R2.html) in Chrome. Click Play for a built-in test loop or Open audio for a local file. Pick a preset and watch each band alternate between Listening and Repeating. Set BPM to match the source. The editor loops the file in memory, keeps the original unchanged and makes no network requests. Dry clears the repeat history while playback continues. Stop or the space bar stops playback.

![CL1 Memory wired in the Symbiosis rack](Rack.png)

**Try Three Clocks first.** Hold a note and move the synth's Morph control. The bass repeats forward in quarter notes. The mids alternate direction in eighth-note triplets. The highs run backwards in sixteenths. Set Low Grid to Live to keep the bass performance intact. Switch Mode to Stop to return to the dry signal immediately.

[Listen to the 12-second comparison](R2.wav). The same diagnostic input plays three times through the compiled stereo CLAP effect. The first four seconds are dry. Auto starts at 4 seconds and Weave starts at 8 seconds. Listen for the midrange tone and noise bursts coming back at different times. This uses synthesized test signals.

## Use it on a track

[Compare Dry, Repeat and Memory](../Open%20R1%20and%20R2.command) using the first three row buttons in the shared build. The third row plays R2 with Three Clocks.

Search for **CL1 Memory** in the space effects section and insert it between your sound source and channel. Start the transport for Auto. Keep the [original CL1 Repeat](../Repeater/README.md) for single-band captures. Older builds that lack CL1 Memory cannot open the new device.

| Mode | What happens |
|---|---|
| Stop | The effect stops listening and immediately returns the live input. All three captured slices become inaccessible. |
| Listen | The effect keeps a rolling history without playing repeats. |
| Hold | Each enabled band loops its latest interval. A band without enough history records until it has one. In the rack, a Hold CV of at least 0.5 temporarily latches all enabled bands. |
| Auto | Each band independently asks the accent detector whether to repeat its last complete interval. Raise Sense for more triggers. |
| Weave | Each band alternates one capture interval with a run of repeats. It works on sustained sounds and does not require the transport to be playing initially. |

Every band has **Grid**, **Play** and **Mix**. Live disables just that band's memory. Choose a quarter, dotted eighth, eighth, eighth-note triplet, sixteenth, thirty-second or sixty-fourth note. Forward and Reverse read one slice per pass. Bounce alternates direction. Half drops the pitch an octave and reads a slice over two passes. Use an even Repeats count to hear its full duration.

**Repeats** sets the number of passes per automatic capture, from one to eight. Decay reduces the contribution of each successive automatic pass. Swap exchanges left and right on alternating passes. Mix scales the combined effect. Zero mix still listens. Use Stop to clear the history. If the transport stops, switch to Listen for a fresh manual grab or restart playback.

## Presets

| Name | Use |
|---|---|
| Three Clocks | Hear all three rates continuously |
| Accent Scatter | Let each band respond to its own accents |
| Top Stitch | Bounce the highs while the lows and mids stay live |
| Triplet Mirror | Alternate outer bands around a reversed middle |
| Slow Motion | Pitch the low and mid loops down |
| Glass Orbit | Keep live bass beneath slow mids and reversed highs |
| Manual Layers | Start in Listen and latch three rates together with Hold |
| Low Anchor | Repeat bass accents only |

## Engine and privacy

The [native effect](../../src/fx/cl1_memory.zig) splits the stereo input into three overlapping bands with complementary filters at 240 Hz and 3.4 kHz. It mixes each replay as a difference from that band's current signal. The dry path has no lookahead. Each band has a separate read position, write position, grid countdown and repeat counter. At 48 kHz the three two-second stereo rings occupy 2,304,000 bytes together.

Auto calls the existing [R1 classifier](../Repeater/fit.py) once per eligible band window. R2 changes how the decisions are used. It does not train a model or collect recordings. Only settings are serialized. Stop, seeks and host resets discard access to old ring contents without a large memory clear on the audio thread. The storage is reused, not securely erased.

The bands overlap and cannot isolate instruments. Changing a band's grid clears its slice. Existing loops retain their captured sample length across tempo changes. Abrupt Stop and manual release may click. A short Mix fade helps. For long half-speed repeats, reduce the band mix to keep transients clear.

## Build and verify on macOS

From the Symbiosis repository root with the pinned Zig toolchain, run the following commands. The first command creates a separate local app and the full Symbiosis plug-in bundles under [zig-out/cl1](../../zig-out/cl1). It does not replace system plug-ins.

```sh
CL1/Tools/zig build install plugins -p zig-out/cl1
CL1/Memory/install_presets.sh
CL1/Tools/zig build test-fx test-plug -Doptimize=Debug -- 'CL1'
CL1/Tools/verify.sh --plugins
```

The installer keeps edited copies under `~/Music/Symbiosis/Presets/CL1 Memory/CL1/`. The shared verifier compares the output of [the CLAP probe](probe.zig) with R2.wav. To deliberately regenerate the rack image, comparison WAV and browser editor, run `CL1/Memory/verify.sh` followed by `python3 CL1/Memory/build_preview.py`. Use [the starter test](starter_test.zig) in a temporary source copy following the [Morph procedure](../Guides/Integration.md), with the filter CL1 Memory, to regenerate the project and presets.
