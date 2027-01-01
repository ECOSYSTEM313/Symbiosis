# CL1 Repeat · R1

**Grab the last beat, repeat one part of its spectrum and let the rest of the track through.** Double-click [Open CL1 Repeat.command](Open%20CL1%20Repeat.command) in Finder for the local Symbiosis preview. The [blank project](CL1%20Repeat.symbiosis) routes CL1 Morph through CL1 Repeat into the channel. Play notes or add a clip. The project has no recorded music.

## First listen

- [Compare Dry, Repeat and Memory](../Open%20R1%20and%20R2.command) using the first three row buttons in the shared build. The second row plays R1 with Accent Catch.
- For a quick test, use **Manual Grab**. Play a note in Listen for at least one grid interval. Change Mode to Hold, release the note and hear that fragment loop. Switch to Listen for another take. Stop immediately returns dry sound and invalidates the capture.
- On an existing audio track, add **CL1 Repeat** in the space effects section after the sound source and before the channel. Play the transport and select **Accent Catch**. Increase Sense for more frequent repeats.
- For percussion, try High Shards. For an alternating stereo effect, try Band Carousel. Bass Mirror reverses the lows. Slow Glass stretches the mids over two grid intervals.
- [R1.wav](R1.wav) compares dry input, automatic Smart selection and Cycle. Each two-second pass uses the same synthetic bursts over a steady 90 Hz tone. Listen for the tone continuing under the high repeats.

## Controls

| Control | What it does |
|---|---|
| Mode | Stop passes the input and disables capture. Listen records a rolling history in RAM. Hold loops the most recent complete interval. Auto detects accents while the transport plays. |
| Grid | Sets capture length from a quarter to a sixty-fourth note, including eighth-note triplets. Hold waits for a full interval if necessary. |
| Band | Smart ranks the three ranges. All replaces the full signal. Low, Mid or High replaces that band alone. Cycle advances one band each pass. |
| Play | Forward, Reverse, alternating Bounce, Half or Double. Speed changes also change pitch. |
| Repeats | One to eight automatic passes. Manual Hold continues until released. |
| Sense | Higher values lower the detector threshold. |
| Decay | Returns more of the live signal each automatic pass. |
| Swap | Trades left and right on alternating passes. |
| Mix | Crossfades the selected live band with the captured band. Zero mix still listens. |
| Hold jack | In the rack, a control signal at or above 0.5 holds the buffer. Stop takes priority. |

Transport stops and seeks invalidate history. Selecting Stop and releasing Hold can abruptly cut a waveform. Use Mix for a gradual exit. The ring keeps up to two seconds of stereo audio in memory and only records when unfrozen. Stop makes older frames unreadable until overwritten. It does not securely wipe RAM. No captured samples go into project files, plug-in state, datasets or network requests.

## What the model learned

R1 is a small logistic classifier, independent of S4. The offline [fit script](fit.py) uses 6,000 procedurally generated amplitude envelopes over noise and evaluates 2,000 different examples. It distinguishes an added decaying burst from the background. Its 87.75% accuracy at a 0.5 threshold measures this synthetic task only. No DAW recordings were used.

The [Zig effect](../../src/fx/cl1_repeat.zig) splits stereo input using two one-pole filters around 240 Hz and 3.4 kHz. The differences sum back to the original input. Every band gets eight RMS measurements per grid window. The model scores peak concentration, largest rise, largest fall and level range. The selector weights that score by relative energy and ignores very quiet windows. Reversal, looping and band changes are DSP.

This is a three-band prototype. Overlap between the filter bands is audible. Double speed can alias, and the frozen slice keeps its original duration if the tempo changes. Dense sustained material may need manual capture. Validate on your own sessions by listening locally.

## Rebuild from the Symbiosis root

```sh
CL1/Tools/zig build install plugins -p zig-out/cl1
CL1/Repeater/install_presets.sh
CL1/Tools/zig build test-fx -Doptimize=Debug -- "CL1 Repeat"
CL1/Tools/zig build test-plug -Doptimize=Debug -- "CL1 Repeat"
CL1/Tools/verify.sh --plugins
```

The probe loads the local CLAP binary, sends parameter events and audio blocks, verifies Listen, Hold, Auto and Stop, then checks the six-second output against R1.wav. The [starter test](starter_test.zig) uses the same temporary UI test import procedure as the [Morph guide](../Guides/Integration.md) with the filter CL1 Repeat. The six native presets are installed under `~/Music/Symbiosis/Presets/CL1 Repeat/CL1/`.

The [shared preview bundles](../../zig-out/cl1/) contain Symbiosis's full device collection. Standalone Symbiosis uses its built-in rack. CLAP, Audio Unit and VST3 bundles are staged here for testing. No system plug-in bundles are replaced.
