# 80s rack research

Choose one of the 28 studies below to explore a specific sound or signal path. Each study gives rack settings, a repeatable input and a way to measure the result. All settings refer to native Symbiosis effects.

## A repeatable first pass

1. Start from a fresh instance at 48 kHz with `MIX` 100 unless the study specifies a different setting. Leave unspecified controls at their defaults. Disconnect CV and disable master processing.
2. Use a reproducible test signal. For a pulse, use one sample at −18 dBFS, duplicated to both channels unless specified. Save the input along with the wet stereo output and allow the tail to finish.
3. Change one variable per comparison. Preserve unnormalized levels for analysis and use level-matched copies for listening. For routing comparisons, keep the dry path out of both returns.
4. Record the build, sample rate, controls, routing, stimulus and measurement window. Check promising settings at a second rate. Keep a dry reference alongside each take.

## Which device to use

| Signal path | What you can test now | Outside the current model |
| --- | --- | --- |
| Stereo width | [Velvet Sky 80](VelvetSky80/README.md) adds eight charge lines, eight digital taps and four pitch voices around a protected center. | Measured clock jitter, analog part tolerances and a user-defined modulation matrix. |
| Through-zero sweep | [Arc Flange 80](ArcFlange80/README.md) moves two clocked delay lines around a fixed 4 ms dry reference with ZERO enabled. | Measured charge-transfer losses and chip-specific clock feedthrough. |
| Dynamic repeats | [Tide Relay 80](TideRelay80/README.md) can attenuate new input, feedback or the audible return from a separate key. | Hardware measurements of detector behavior and individual converter errors. |
| Halls and reflections | [Glass Nave 80](Space80/GlassNave.md) has ten early taps, eight feedback lines, periodic or random motion, frequency-dependent decay and hold. | Measured room geometry, independent spectral tanks and a coupled dual-machine engine. |
| Plate and chords | Plate adds eight inharmonic modes. Chords tunes the bank to a root note and one of five voicings. | Calibrated plate materials, movable pickups and a bank of tuned delay combs. |
| Wet conversion | [Studio, Float 12 and SAR 16](Space80/converter.zig) color the wet output. Set `COLOR` to 100 to compare them. | Reduced-rate tank memory, transformer calibration and measured comparator errors. |
| Finite reverb | [Cut Bloom 80](CutBloom80/README.md) shapes 32 taps through five feed-forward scatter stages. Six contours include two reverse variants. Tempo sync sets the window. | Independent editing of every arrival and partitioned convolution. |
| Reflection arithmetic | [Range 12 and Fixed 28](CutBloom80/words.zig) explore input gain switching, delay quantization and saturating reflection sums. | Adjustable component tolerances and measured filter responses. |
| Capture and playback | [Canal Loop 80](CutBloom80/CanalLoop.md) combines stereo delay, loop capture, one-shot playback, reverse, overdub and independent pitch and duration in Stretch. | Multiple simultaneous captures and waveform-matched overlap-add. |

For an evolving tail, put Glass Nave 80 after a short Cut Bloom 80 return. To replay a fixed burst, put Cut Bloom 80 before Canal Loop 80. Record the intermediate signal as well as the final return so you can hear which stage changes the envelope.

See the [ensemble study](DuskChoir80/Study.md) for the pitch calculations, impulse tests and proposed converter comparison.

## Listening and measurement studies

| Device | Study | What to check |
| --- | --- | --- |
| [Glass Nave 80](Space80/GlassNave.md) · [Vesper R12](Space80/vesper80.zig) | [Hall motion and converter color](Space80/Research/hall-motion/README.md) | Separate pitch movement from high-frequency loss. |
| [Glass Nave 80](Space80/GlassNave.md) · [Vesper R12](Space80/vesper80.zig) | [Ambience and plate density](Space80/Research/ambience-and-plate/README.md) | Compare early energy at matched tank decay. |
| [Glass Nave 80](Space80/GlassNave.md) · [Vesper R12](Space80/vesper80.zig) | [Tuned resonances](Space80/Research/tuned-resonances/README.md) | Track resonator peaks through root and converter changes. |
| [Glass Nave 80](Space80/GlassNave.md) · [Vesper R12](Space80/vesper80.zig) | [Bass decay and hold](Space80/Research/bass-decay-and-hold/README.md) | Compare decay slopes and test input rejection during hold. |
| [Vesper R12](Space80/vesper80.zig) | [Predelay and room size](Space80/Research/predelay-and-size/README.md) | Compare first arrivals with reflection density. |
| [Vesper R12](Space80/vesper80.zig) | [Converter bandwidth and quiet tails](Space80/Research/converter-bandwidth/README.md) | Measure high-frequency loss and residual noise. |
| [Horizon T14](Dynamic80/horizon80.zig) | [Modulated delay](Dynamic80/Research/modulated-delay/README.md) | Measure pitch excursions at three modulation depths. |
| [Horizon T14](Dynamic80/horizon80.zig) | [Saturation and repeat loss](Dynamic80/Research/saturation-and-repeat-loss/README.md) | Separate input distortion from feedback filtering. |
| [Horizon T14](Dynamic80/horizon80.zig) | [Ducking recovery](Dynamic80/Research/ducking-recovery/README.md) | Time the return to the unducked level. |
| [Harmonize 80](Harmonize80/harmonize.zig) | [Pitch-shift splices](Harmonize80/Research/pitch-shift-splices/README.md) | Compare sidebands, clicks and transient spread. |
| [Harmonize 80](Harmonize80/harmonize.zig) | [Two-voice pitch routing](Harmonize80/Research/pitch-routing/README.md) | Compare intervals and timing in parallel and cascade. |
| [Cut Bloom 80](CutBloom80/cut_bloom.zig) | [Reflection contours and timing](CutBloom80/Research/reflection-contours/README.md) | Test gate release, reverse swells, sync and quantization. |
| [Canal Loop 80](CutBloom80/CanalLoop.md) | [Stereo capture and time stretching](CutBloom80/Research/capture-and-stretch/README.md) | Trace crossed repeats and vary pitch and duration separately. |
| [Cut Bloom 80](CutBloom80/cut_bloom.zig) | [Sparse ambience](CutBloom80/Research/sparse-ambience/README.md) | Count gaps as reflection density falls. |
| [Cut Bloom 80](CutBloom80/cut_bloom.zig) | [Bloom timing](CutBloom80/Research/bloom-timing/README.md) | Compare peak time and energy centroid. |
| [Copper Air 80](CopperAir80/copper_air.zig) | [Complementary chorus](CopperAir80/Research/complementary-chorus/README.md) | Check bass centering and mono level. |
| [Dusk Choir 80](DuskChoir80/dusk_choir.zig) | [Room layers](DuskChoir80/Research/room-layers/README.md) | Separate the early field from the tail. |
| [Dusk Choir 80](DuskChoir80/dusk_choir.zig) | [Early-reflection spacing](DuskChoir80/Research/reflection-spacing/README.md) | Isolate arrival times by subtracting two returns. |
| [Dusk Choir 80](DuskChoir80/dusk_choir.zig) | [Ensemble motion](DuskChoir80/Research/ensemble-motion/README.md) | Measure detuning and mono level dips. |
| [Dusk Choir 80](DuskChoir80/dusk_choir.zig) | [Effects order](DuskChoir80/Research/effects-order/README.md) | Swap the pitch and ensemble stages under automation. |
| [Dusk Choir 80](DuskChoir80/dusk_choir.zig) | [Chorus and room motion](DuskChoir80/Research/chorus-and-room/README.md) | Find moving and stationary arrivals in a click train. |
| [Dusk Choir 80](DuskChoir80/dusk_choir.zig) | [Parallel and serial processing](DuskChoir80/Research/parallel-and-serial/README.md) | Compare attack times and stereo width. |
| [Dusk Choir 80](DuskChoir80/dusk_choir.zig) | [Gain staging](DuskChoir80/Research/gain-staging/README.md) | Locate peak changes between two effects. |
| [Reel Mist 80](ReelMist80/reel_mist.zig) | [Loop seams and reverse playback](ReelMist80/Research/loop-seams/README.md) | Check wrap points as speed and direction change. |
| [Reel Mist 80](ReelMist80/reel_mist.zig) | [Stereo tap distribution](ReelMist80/Research/stereo-taps/README.md) | Map channel crossings and feedback echoes. |
| [Velvet Sky 80](VelvetSky80/README.md) | [Stereo width and the mono sum](VelvetSky80/Research/center-and-width/README.md) | Measure the untouched center and the new side signal. |
| [Arc Flange 80](ArcFlange80/README.md) | [Timing across the dry reference](ArcFlange80/Research/dry-crossing/README.md) | Find the moving peak before and after the compensated dry path. |
| [Tide Relay 80](TideRelay80/README.md) | [Key placement in a delay loop](TideRelay80/Research/key-placement/README.md) | Separate input ducking, feedback reduction and return ducking. |
