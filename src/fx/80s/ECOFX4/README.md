# ECOFX 4

In Symbiosis, open **Audio effects → 80s FX → ECOFX 4**. Use **PATCH** to choose any of 14 programs. The [native device](native.zig) runs directly in the rack. It shares [the DSP and program bank](ecofx.zig) with an optional four-program [CLAP plugin](#play-the-clap-programs) and a [file renderer](#render-files) that accepts all [14 JSON programs](presets/) and custom patches. The programs and algorithms in this rack are independent designs.

## Play the native rack

Start with **Glass Works**. Leave **MIX at 100** and the other knobs at **50**, with no CV or Aux cable. This recalls the program’s own blend of direct and processed sound. Turn **BALANCE** toward the delay pair, then sweep **MOTION** to move its taps. Reduce **MIX** to blend the original input back in. To check levels, choose **Stereo Control** with **OUTPUT at 50**.

The panel has 18 parameters. Changing **PATCH** keeps the other panel settings. Return them to their starting positions to hear each program as designed.

| Control | What changes |
| --- | --- |
| MOTION and Motion CV | Move assigned delay times, rotor speed or vocoder response. **CV AMT** ranges from −100 to +100, defaults to +50 and reverses direction below zero. At +100, a bipolar −1 to +1 CV sweeps the full range around a centered MOTION knob. |
| FEEDBACK | Adjust regeneration and feedback returns. On vocoders it changes envelope drive. |
| BALANCE | Blend parallel paths or adjust the feedback blend. On Folded Room it changes rotor depth. On vocoders it changes sibilance. |
| A MIX through D MIX | Trim the active slots’ wet levels, with the exceptions in the program guide below. Center restores each slot’s own setting. |
| TIME | Scale delay time and reverb pre-delay from ¼× to 4×. Tempo delays follow the project clock, limited to 30–300 BPM. |
| RATE and DEPTH | Scale modulation rate from ⅛× to 8× and offset depth by up to ±0.5. |
| DECAY, TONE and DRIVE | Scale decay time, tone frequency and drive independently from ¼× to 4×. |
| AUX | Blend the two returns in multi-input programs, or set carrier level on vocoders. |
| OUTPUT and MIX | OUTPUT scales the processed return from silence to 2×, with unity at 50. MIX crossfades from the original input at 0 to the program output at 100. |

These are relative adjustments. Each algorithm uses only its relevant controls and clamps parameters to supported ranges. For example, changing RATE has no effect on Stereo Control. A program’s internal wet mix and the rack’s final MIX are separate.

### Program guide

| PATCH | Signal path | Performance controls |
| --- | --- | --- |
| 01 Glass Works | Chorus → plate in parallel with phaser → dual delay | MOTION changes delay time. BALANCE blends the pairs. |
| 02 Return Path | Modulated delay and flange in a feedback loop → drive → hall | A and B adjust modulation depths. C and D trim drive and hall wet levels. |
| 03 Folded Room | Rotary → room | MOTION changes speed. BALANCE adjusts depth. C and D trim tone and decay. |
| 04 Moving Walls | Formant delay in parallel with spatial reverb | MOTION shifts delay time. BALANCE blends the two paths. C and D trim tone and decay. |
| 05 Sixteen Bands | 16-band vocoder with the Plus input and output stages | A through D control wet level, drive, attack and release. |
| 06 Quad Desk | Main left and right feed gate and plate. Aux left and right feed chorus and tempo delay. | A through D trim the four mono slots. AUX blends the returns. |
| 07 Reverse Field | Reverse → pitch in parallel with gated reverb → plate | MOTION changes reverse time. BALANCE blends the pairs. |
| 08 Paired Sends | Main feeds compressor → EQ. Aux feeds ping-pong delay → hall. | AUX blends the two stereo returns. |
| 09 Infinite Glass | Multitap and pitch shift in a feedback loop | A sets tap time, B pitch, C tone and D pitch feedback. MOTION also scales tap time. |
| 10 Twin Mono | Left feeds fuzz. Right feeds plate. | A and B trim the two slots. C and D trim tone and decay. |
| 11 Computer Voice | 16-band vocoder with a different input stage, drive and envelope | Same controls as Sixteen Bands. |
| 12 Split Drums | Main feeds multiband processing → room. Aux left feeds nonlinear reverb and Aux right feeds a tuned filter. | AUX blends the main and split returns. |
| 13 Bench Hall | Single wet hall with input and output coloration disabled | Use A for hall mix, TIME for pre-delay and DECAY for the tail. |
| 14 Stereo Control | Direct stereo reference with coloration disabled | OUTPUT sets return gain. |

### Patch Aux and Motion

**Vocoders** — Connect a voice to the main input and a sustained synth to **Aux**. The rack sums each stereo pair to mono, using main as the modulator and Aux as the carrier. With no Aux cable, feed the modulator on the left and the carrier on the right. **AUX** gives zero, unity or twice the carrier level at 0, 50 or 100. Raising **MOTION** shortens attack and lengthens release.

**Quad Desk, Paired Sends and Split Drums** — Feed a second stereo signal to **Aux**, or leave it disconnected to send the main input to both paths. **AUX** at 0 selects the main return, 50 averages both pairs and 100 selects the second return. The native output stays stereo. Use the renderer with a four-channel input for four separate output channels.

**Motion CV** — Patch an LFO into the Motion jack and use **CV AMT** to set its range. The sample-rate CV is added after the knob’s smoothing. Only the mapped programs respond. The other stock stereo programs leave AUX unused.

### Performance and limits

Each instance allocates one DSP rack at initialization, about **15 MiB** for four blocks of delay lines, reverb tanks and all-pass buffers, plus control state. The same storage serves every program, including two-slot patches. No second rack is allocated when switching. The native device accepts 8–384 kHz. Each main delay line holds 360,000 samples and reserves two for interpolation, so a tap can reach roughly 1.87 seconds at 192 kHz or 0.94 seconds at 384 kHz. The patch time parameter itself tops out at 3.6 seconds.

Continuous native trims smooth with a 15 ms time constant. During a PATCH change the effect fades to the direct signal over 4 ms, resets the old history, then fades back over 4 ms. Old tails end at the change. For overlapping tails, use a second instance and crossfade the returns. The rack reports zero processing latency. An audible delay or pre-delay is part of the sound.

## Build from source

Run these commands from the Symbiosis root on macOS or Linux with the pinned Zig 0.17.1 toolchain. The checks also require Python 3 with its standard library.

```sh
sh src/fx/80s/ECOFX4/build.sh build
CL1/Tools/zig build test-ecofx-c
sh src/fx/80s/ECOFX4/build.sh measure
```

The first command builds the renderer, CLAP library and test host in `zig-out/ecofx4/`. The second rebuilds and runs the standalone DSP, CLAP and renderer checks. It also works directly as `sh src/fx/80s/ECOFX4/build.sh test`. The third rebuilds the renderer and writes seven impulse measurements to `zig-out/ecofx4/response.csv`. Run one build at a time. Nothing is installed, and the supplied prebuilt files in `Mac/` and `Linux/` are unused.

## Play the CLAP programs

For an external host with a configurable scan folder, point it at `zig-out/ecofx4/` and rescan. The product is `ECOFX4.clap`, a bundle on macOS and a shared library on Linux. Use the host’s generic controls. This local development build has no custom editor or notarization.

The four CLAP entries correspond to programs **01–04** in the [program guide](#program-guide). Each is a separate stereo effect with a fixed program and eight normalized controls. **Rack mix** starts fully wet at 1. The seven trims start at 0.5. In order they correspond to native MOTION, FEEDBACK, BALANCE and A through D. The host labels use **Time CV** or **Rotor speed** for MOTION and **Return trim** for FEEDBACK. CLAP uses parameter automation with one stereo input and one stereo output. The extra native trims, cable inputs and program selector are exclusive to the rack.

Automation targets change at the event sample with 15 ms smoothing. Activation and reset start directly at the current controls. Project state stores eight values and a program identifier. It excludes audio history and rejects the earlier experimental 0.1 state layout.

The plugin accepts stereo float32 at 8–384 kHz and supports in-place processing. It allocates the same DSP storage on activation. The audio callback reads controls once per block, applies timed changes and runs the shared rack.

### Embed the C bridge

[ecofx.h](ecofx.h) declares the C and C++ interface implemented by [bridge.zig](bridge.zig) and used by [clap.c](clap.c). Allocate `fx_size()` bytes per instance with `malloc` outside the audio callback. Call `fx_init(state, sample_rate, program)` with a zero-based index from 0 to 3 and check for success. Process each stereo sample pair on one audio thread with `fx_sample`, passing eight finite doubles in the range 0–1 and space for two output floats. The starting control vector is `{1, .5, .5, .5, .5, .5, .5, .5}`. Call `fx_reset` to discard history on a seek. Free storage after processing stops.

## Render files

```sh
programs=src/fx/80s/ECOFX4/presets
zig-out/ecofx4/ecofx "$programs/01_Glass_Works.json" input.wav glass.wav 6
zig-out/ecofx4/ecofx "$programs/02_Return_Path.json" input.wav returns.wav 8 -0.35
zig-out/ecofx4/ecofx "$programs/05_Sixteen_Bands.json" voice-left_carrier-right.wav robot.wav 1
zig-out/ecofx4/ecofx "$programs/06_Quad_Desk.json" four-channel.wav result.wav 4
```

Arguments are the patch, input, new output, optional tail in seconds (0–300, default 4), time CV and wet CV (each −1 through 1). Run without arguments to list modes. Output paths must be new. A failed render removes its partial output.

Use ordinary RIFF/WAVE at 8–384 kHz with 16/24/32-bit integer PCM or float32. The reader accepts mono, stereo or four channels and skips padded metadata. Extensible WAV, RF64 and compressed files are unsupported. Output is 24-bit PCM.

- For a single stereo source, mono duplicates to stereo. Channels 3–4 can supply a separate key.
- Source layouts 2–4 require four input channels and produce four outputs.
- Layout 5 uses a left modulator and right carrier. Its output is stereo.

The renderer feeds silence after the input for the requested tail. Generators continue to run. Use zero tail for a final tuner estimate. The peak report counts samples at or beyond unity before clipping to the output format.

## Verification

The local [response.csv](response.csv) and [verification.txt](verification.txt) are original research snapshots. For the current implementation, use the commands above and read the freshly generated `zig-out/ecofx4/response.csv`.

- `CL1/Tools/zig build test-fx` covers the [native wrapper](native.zig), including neutral settings for all 14 programs, stereo folds, external carriers, tempo, CV, program changes and high-rate automation.
- The Zig tests compare the static bank with the JSON files and check DSP behavior, routing, control audibility and resets.
- [The C host](smoke.c) loads the freshly built CLAP library, checks all four entries, applies automation at a known frame, measures in-place impulse tails, changes sample rate and tests partial state streams and corrupt data. This exercises the ABI. A separate DAW audition is still useful for host scanning, monitoring and recall.
- [The renderer checks](verify.py) test all programs, exact PCM and float conversions, channel layouts, sample-rate limits, malformed files and overwrite refusal.
- [Impulse measurements](measure.py) use a 48 kHz left impulse, the wet Bench Hall routing and five seconds of tail. The CSV reports first output, extrapolated 60 dB decays from 0 to −10, −5 to −25 and −5 to −35 dB, plus right-channel energy share. An insufficient decay range yields `NA`. These are finite-window software measurements.

The supplied [CLAP 1.2.6 headers](clap-1.2.6/include/clap/) retain their [MIT license](clap-1.2.6/LICENSE). See [the original research notes](ECOFX4_Research.md) for background. Use the commands here for the current toolchain and measurements.
