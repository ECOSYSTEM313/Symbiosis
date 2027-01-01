# Calibrating Rev from a room

Use **Calibrate Rev.command** in the CL1 folder on macOS. It writes an editable preset for **Rev**. Great Basin stays available as **Basin R03**.

1. Select a mono or stereo room impulse response you have permission to use. Use a deconvolved WAV with the direct arrival and the full tail. A sweep recording, a song or a wet-only reverb export will give misleading results.
2. Enter width, depth and height in metres, separated by spaces. For example, enter `5.7 7.35 2.5`. Rev rounds to tenths of a metre. Width spans 2–60 m, depth 2–100 m and height 2–30 m.
3. Give the preset a fresh name. The command saves it in `~/Music/Symbiosis/Presets/Rev/CL1` and refuses to overwrite existing files.
4. Open Rev under **Space** and load the preset from **CL1**. Reopen the browser if necessary. Audition on short, dry hits at the saved 35% Mix. Use 100% on a dedicated return. Compare **Early** for distance and **Decay** for sustain. Switch **Floor** and **Ceiling** to compare reflections with similar tail lengths.

The command opens one file locally. The preset contains controls only. There is no background listening, uploading, training or recording into the project. You can move the impulse response after calibration.

## Build or run in Terminal

From the Symbiosis repository run the following commands. Substitute your file and room measurements. The second command saves in the current directory for inspection.

```sh
CL1/Tools/zig build install -p zig-out/cl1-rev2
zig-out/cl1-rev2/Symbiosis.app/Contents/MacOS/Symbiosis fit-rev \
  "/path/to/room.wav" "My room.symbiosis-preset" 5.7 7.35 2.5
```

## Reading the comparison

Each frequency row estimates seconds to decay by 60 dB. **Echo ms** estimates the first strong reflection relative to direct sound. The detector skips the first 2.5 ms after direct arrival and uses roughly 1 ms windows. The displayed hundredths reflect sample timing and rounding. Treat small differences cautiously.

**Rev base** uses the supplied dimensions and default materials. **Rev fit** is the saved choice. **Basin fit** is Great Basin independently tuned to the same capture. The measurements use the wet signal before Mix. A dash means insufficient evidence for a decay estimate. The fitter can keep the baseline when it scores best. Material names describe a sound and cannot identify the actual surfaces in the recording.

If calibration fails, check for a complete tail, low background noise and an unclipped direct sound. The tool accepts decoded rates from 22.05 to 192 kHz and durations from 0.2 to 60 seconds. It needs at least three measurable decay bands. Keep room ID, capture position, microphone and rights information separately if using a capture for evaluation.

## Try a measured example

Run `CL1/Tools/install_presets.sh` from the repository root to install the bundled presets while preserving edits. Load **Rev Listening Room** from Rev's CL1 folder. It uses Curtain walls, Glass floor and ceiling, Decay 56% and 2 ms pre-delay. Its strongest mismatch is the longer 250 Hz tail. Compare with Great Basin if matching measured decay is the priority.

The preset was fitted from the first loudspeaker at 0° in Jon Francombe's [IoSR Listening Room Multichannel BRIR dataset](https://github.com/IoSR-Surrey/IoSR_ListeningRoom_BRIRs), Institute of Sound Recording, University of Surrey, UK, 2017, [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). The stereo measurement was converted to a control preset. No audio is bundled.
