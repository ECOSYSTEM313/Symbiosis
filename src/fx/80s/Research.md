# 80s rack research

Choose one of the 25 studies below to explore a specific sound or signal path. Each study gives rack settings, a repeatable input and a way to measure the result. All settings refer to native Symbiosis effects.

## A repeatable first pass

1. Start from a fresh instance at 48 kHz with `MIX` 100 unless the study specifies a different setting. Leave unspecified controls at their defaults. Disconnect CV and disable master processing.
2. Use a reproducible test signal. For a pulse, use one sample at −18 dBFS, duplicated to both channels unless specified. Save the input along with the wet stereo output and allow the tail to finish.
3. Change one variable per comparison. Preserve unnormalized levels for analysis and use level-matched copies for listening. For routing comparisons, keep the dry path out of both returns.
4. Record the build, sample rate, controls, routing, stimulus and measurement window. Check promising settings at a second rate. Keep a dry reference alongside each take.

## Which device to use

| Signal path | What you can test now | Outside the current model |
| --- | --- | --- |
| Halls and reflections | [Lattice 80](Space80/Lattice.md) has ten early taps, eight feedback lines, periodic or random motion, frequency-dependent decay and hold. | Measured room geometry, independent spectral tanks and a coupled dual-machine engine. |
| Plate and chords | Plate adds eight inharmonic modes. Chords tunes the bank to a root note and one of five voicings. | Calibrated plate materials, movable pickups and a bank of tuned delay combs. |
| Wet conversion | [Studio, Float 12 and SAR 16](Space80/converter.zig) color the wet output. Set `COLOR` to 100 to compare them. | Reduced-rate tank memory, transformer calibration and measured comparator errors. |
| Finite reverb | [Contour 80](Contour80/README.md) shapes 32 taps through five feed-forward scatter stages. Six contours include two reverse variants. Tempo sync sets the window. | Independent editing of every arrival and partitioned convolution. |
| Reflection arithmetic | [Range 12 and Fixed 28](Contour80/words.zig) explore input gain switching, delay quantization and saturating reflection sums. | Adjustable component tolerances and measured filter responses. |
| Capture and playback | [Latch 80](Contour80/Latch.md) combines stereo delay, loop capture, one-shot playback, reverse, overdub and independent pitch and duration in Stretch. | Multiple simultaneous captures and waveform-matched overlap-add. |

For an evolving tail, put Lattice 80 after a short Contour 80 return. To replay a fixed burst, put Contour 80 before Latch 80. Record the intermediate signal as well as the final return so you can hear which stage changes the envelope.

## Listening and measurement studies

| Device | Study | What to check |
| --- | --- | --- |
| [Lattice 80](Space80/Lattice.md) · [Vesper R12](Space80/vesper80.zig) | [Hall motion and converter color](Space80/Research/hall-motion/README.md) | Separate pitch movement from high-frequency loss. |
| [Lattice 80](Space80/Lattice.md) · [Vesper R12](Space80/vesper80.zig) | [Ambience and plate density](Space80/Research/ambience-and-plate/README.md) | Compare early energy at matched tank decay. |
| [Lattice 80](Space80/Lattice.md) · [Vesper R12](Space80/vesper80.zig) | [Tuned resonances](Space80/Research/tuned-resonances/README.md) | Track resonator peaks through root and converter changes. |
| [Lattice 80](Space80/Lattice.md) · [Vesper R12](Space80/vesper80.zig) | [Bass decay and hold](Space80/Research/bass-decay-and-hold/README.md) | Compare decay slopes and test input rejection during hold. |
| [Vesper R12](Space80/vesper80.zig) | [Predelay and room size](Space80/Research/predelay-and-size/README.md) | Compare first arrivals with reflection density. |
| [Vesper R12](Space80/vesper80.zig) | [Converter bandwidth and quiet tails](Space80/Research/converter-bandwidth/README.md) | Measure high-frequency loss and residual noise. |
| [Horizon T14](Dynamic80/horizon80.zig) | [Modulated delay](Dynamic80/Research/modulated-delay/README.md) | Measure pitch excursions at three modulation depths. |
| [Horizon T14](Dynamic80/horizon80.zig) | [Saturation and repeat loss](Dynamic80/Research/saturation-and-repeat-loss/README.md) | Separate input distortion from feedback filtering. |
| [Horizon T14](Dynamic80/horizon80.zig) | [Ducking recovery](Dynamic80/Research/ducking-recovery/README.md) | Time the return to the unducked level. |
| [Harmonize 80](Harmonize80/harmonize.zig) | [Pitch-shift splices](Harmonize80/Research/pitch-shift-splices/README.md) | Compare sidebands, clicks and transient spread. |
| [Harmonize 80](Harmonize80/harmonize.zig) | [Two-voice pitch routing](Harmonize80/Research/pitch-routing/README.md) | Compare intervals and timing in parallel and cascade. |
| [Contour 80](Contour80/contour.zig) | [Reflection contours and timing](Contour80/Research/reflection-contours/README.md) | Test gate release, reverse swells, sync and quantization. |
| [Latch 80](Contour80/Latch.md) | [Stereo capture and time stretching](Contour80/Research/capture-and-stretch/README.md) | Trace crossed repeats and vary pitch and duration separately. |
| [Contour 80](Contour80/contour.zig) | [Sparse ambience](Contour80/Research/sparse-ambience/README.md) | Count gaps as reflection density falls. |
| [Contour 80](Contour80/contour.zig) | [Bloom timing](Contour80/Research/bloom-timing/README.md) | Compare peak time and energy centroid. |
| [Parallax 80](Parallax80/parallax.zig) | [Complementary chorus](Parallax80/Research/complementary-chorus/README.md) | Check bass centering and mono level. |
| [Afterglow 80](Afterglow80/afterglow.zig) | [Room layers](Afterglow80/Research/room-layers/README.md) | Separate the early field from the tail. |
| [Afterglow 80](Afterglow80/afterglow.zig) | [Early-reflection spacing](Afterglow80/Research/reflection-spacing/README.md) | Isolate arrival times by subtracting two returns. |
| [Afterglow 80](Afterglow80/afterglow.zig) | [Ensemble motion](Afterglow80/Research/ensemble-motion/README.md) | Measure detuning and mono level dips. |
| [Afterglow 80](Afterglow80/afterglow.zig) | [Effects order](Afterglow80/Research/effects-order/README.md) | Swap the pitch and ensemble stages under automation. |
| [Afterglow 80](Afterglow80/afterglow.zig) | [Chorus and room motion](Afterglow80/Research/chorus-and-room/README.md) | Find moving and stationary arrivals in a click train. |
| [Afterglow 80](Afterglow80/afterglow.zig) | [Parallel and serial processing](Afterglow80/Research/parallel-and-serial/README.md) | Compare attack times and stereo width. |
| [Afterglow 80](Afterglow80/afterglow.zig) | [Gain staging](Afterglow80/Research/gain-staging/README.md) | Locate peak changes between two effects. |
| [Backspin 80](Backspin80/backspin.zig) | [Loop seams and reverse playback](Backspin80/Research/loop-seams/README.md) | Check wrap points as speed and direction change. |
| [Backspin 80](Backspin80/backspin.zig) | [Stereo tap distribution](Backspin80/Research/stereo-taps/README.md) | Map channel crossings and feedback echoes. |
