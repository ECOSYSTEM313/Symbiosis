# Daisy patch.Init()

Build an instrument, effect or control processor for [patch.Init()](https://docs.daisy.audio/product/Daisy-Patch-Init/) with the Daisy Patch Submodule. This adapter uses the module's stereo audio converters, physical CV output, gates, switches and LED. The bare Daisy Seed uses a separate build.

## Play

The four knobs follow `sym_control_names` in `sym_device.h`, in reading order. A bipolar CV jack adds to its corresponding knob position and the result stays between zero and full scale. The first jack on a voice is reserved for pitch. Press the button or send a gate to Gate In 1.

| Device | CV jacks, left to right | Toggle switch | CV Out and LED |
| --- | --- | --- | --- |
| Voice | Pitch, then modulation for knobs 2–4 | Hold a drone | Stereo peak follower |
| Effect | Modulation for knobs 1–4 | Bypass with a 2 ms fade | Stereo peak follower |
| Control | Modulation for knobs 1–4 | Shift a bipolar signal into the output range | Left control signal |

Pitch uses libDaisy’s `CV_5` input with a nominal 55 Hz at 0 V and one octave per volt. Check tuning on the actual module. Gate Out 1 turns on above 2.6 V on CV Out and turns off below 2.4 V. Gate Out 2 mirrors the combined gate.

### Control examples

With Bloodhound, route a drum signal through the stereo inputs and use CV Out to animate a filter. Leave the toggle off to get 0–5 V from a 0–1 envelope. For Moth, turn it on to map −1 through +1 to 0–5 V. Both modes pass stereo audio through unchanged. The DAC holds the latest control sample each 1 ms block. Fast pulses can be missed. See the [hardware diagram](https://daisy.nyc3.cdn.digitaloceanspaces.com/products/patch-init/patch_init_databrief.pdf) for the panel layout.

## Build

Use Zig 0.17.1, Arm GNU Toolchain 13.3.Rel1 (`arm-none-eabi-g++` on PATH), GNU Make, a host C++17 compiler and Python 3. If you have already built the pinned [libDaisy](https://github.com/daisyaudio/libDaisy/tree/d74d16d43e4b3079725552ea9bbabc0114292ce7) for Seed, reuse that checkout. Otherwise build it once. Keep spaces out of SDK and project paths.

```sh
export LIBDAISY_DIR="$HOME/libDaisy"
git clone https://github.com/daisyaudio/libDaisy.git "$LIBDAISY_DIR"
git -C "$LIBDAISY_DIR" checkout --detach d74d16d43e4b3079725552ea9bbabc0114292ce7
git -C "$LIBDAISY_DIR" submodule update --init --recursive --depth 1
make -C "$LIBDAISY_DIR" -j4
```

In the exported directory with `sym_device.h`, `verify_seed.py` and this Makefile, run

```sh
make -j4 verify
```

This builds `build/sym-patch.elf` and `build/sym-patch.bin` with freestanding Cortex-M7 Zig DSP and a C++ hardware adapter. Set `ZIG=/path/to/zig` if Zig is outside PATH. The module uses its CV and gate jacks for note input. To use the generated C DSP, run `make -j4 verify DSP=c` and look in `build-c/`.

Verification runs a native panel test with the same device, then checks the firmware's hard-float ABI, interrupt vectors and non-cacheable DMA layout, including both DAC streams. The audio callback processes 48 stereo frames at 48 kHz. The ADC, DAC and stereo audio buffers belong to [libDaisy](https://github.com/daisyaudio/libDaisy/blob/d74d16d43e4b3079725552ea9bbabc0114292ce7/src/daisy_patch_sm.cpp).

**Internal flash only.** Programming this 128 KiB profile at `0x08000000` would overwrite any bootloader there. Keep a recovery copy and use the correct firmware for the board. The build performs no flashing. Verify pitch, jack routing, gate polarity, CV levels and timing on hardware before a show.
