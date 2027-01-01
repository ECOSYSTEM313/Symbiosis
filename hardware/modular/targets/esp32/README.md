# ESP32-S3 voice studio

Edit [orbit.zig](orbit.zig) to make a stereo Zig instrument, or export an oscillator Protein from the Symbiosis project root.

```sh
python3 tools/modular.py export "Glass Reed" --target esp32 --out zig-out/reed-s3
cd zig-out/reed-s3
```

The generated `device.zig` and Orbit both play through [host's v1 instrument ABI](https://github.com/deastrobooking/host/blob/daea5dbaabcaf4c78394b4f04d808f12a5a909d6/docs/PLUGINS.md). The ABI takes pitch, note edges and four knobs. It supplies no audio input for effects. [Scalar](https://github.com/deastrobooking/Scalar/tree/e69286e3e560f9388aae422a4a1d448ad30a8f89) is a separate six-engine reference synth with its own firmware.

## Hear a change

Use Zig 0.17.1, Python 3.9+, CMake 3.22+ and a C11/C++20 toolchain on macOS or Linux. Set `ZIG` to the executable path if needed. From this directory, use existing checkouts or prepare the tested revisions once.

```sh
SDK="$HOME/symbiosis-sdks"
mkdir -p "$SDK"
git clone https://github.com/deastrobooking/host.git "$SDK/host"
git -C "$SDK/host" checkout --detach daea5dbaabcaf4c78394b4f04d808f12a5a909d6
git clone https://github.com/deastrobooking/Scalar.git "$SDK/Scalar"
git -C "$SDK/Scalar" checkout --detach e69286e3e560f9388aae422a4a1d448ad30a8f89
```

```sh
# Compare Orbit with all six Scalar engines. Omit --scalar for Orbit alone.
python3 esp32.py preview --host "$SDK/host" --zig-voice orbit.zig \
  --scalar "$SDK/Scalar" --hz 220 --seconds 1 --timbre-to 0.7 --morph-to 0.8

# The default is the exported device.zig. Use --c-voice for sym_device.h.
python3 esp32.py preview --host "$SDK/host" --out build/protein

# Scalar can also run on its own.
python3 esp32.py scalar --scalar "$SDK/Scalar"
```

Open `build/esp32/voice.wav` and `scalar_*.wav`, or use `--out DIR` to keep versions. Each run builds and tests its SDKs first. With Zig available and `router.zig` present, the Scalar build compares both routers across CV changes, USB MIDI note priority, pitch bend, invalid packets and disconnects.

The host renderer and Scalar share the pitch, duration, velocity, timbre and morph gestures. Files are 48 kHz stereo with a 250 ms release window. Scalar uses its own LP24 filter at 9 kHz and 0.25 resonance. Levels differ by engine. The previews use developer-machine binaries.

## Make your own Zig voice

Copy `orbit.zig` to a new file. Change its short `id`, display `name` and `defaults`, then edit `Voice.sample`. Pass the new file to `--zig-voice`. In Orbit, try changing the detune factor from `0.018` to `0.006` and sweeping Morph. Keep all state inside `Voice`. The panel and voice together must fit in 8192 bytes with alignment at most 16.

| Voice interface | Role |
| --- | --- |
| `init(rate: f32) Voice` | Initialize state or silence the instrument on reset |
| `sample(*Voice, [4]f32, f32, bool) [2]f32` | Return one stereo sample for the knob positions, exact pitch in Hz and note gate |
| `active(*const Voice) bool` | Remain active through release |

| Knob index | Hardware | Orbit | Preview |
| --- | --- | --- | --- |
| 0 | Timbre | Octave blend | `--timbre`, `--timbre-to` |
| 1 | Morph | Detune and width | `--morph`, `--morph-to` |
| 2 | Cutoff | Attack | Voice default |
| 3 | Resonance | Release | Voice default |

All four travel from 0 to 1. The adapter reverses the board's exponential cutoff conversion. The host supplies note velocity and output gain. The firmware renders one frame at a time, and desktop previews process blocks of up to 64. Avoid allocation, locks, logging, system calls and external runtime imports. Run a preview after each change to check registration and block handling.

## Build firmware

The tested upstream profile is **ESP32-S3 with octal PSRAM**, 8 MB flash and a PCM5102A output. Review the [host board definition](https://github.com/deastrobooking/host/blob/daea5dbaabcaf4c78394b4f04d808f12a5a909d6/firmware/main/board.h) and [Scalar board definition](https://github.com/deastrobooking/Scalar/blob/e69286e3e560f9388aae422a4a1d448ad30a8f89/firmware/main/board.h) for your revision and signal conditioning. Physical audio, CV calibration and timing need bench testing.

Activate the ESP-IDF 5.2.3 environment for ESP32-S3 first. Install the dependency pins in that environment. Use the Python interpreter from that environment.

```sh
python -m pip install -r "$SDK/host/firmware/requirements-build.txt" \
  -r "$SDK/Scalar/firmware/requirements-build.txt"
python esp32.py firmware --host "$SDK/host" --zig-voice orbit.zig
python esp32.py firmware --host "$SDK/host"     # exported Protein
python esp32.py firmware --scalar "$SDK/Scalar"
```

Each command stages a fresh copy of the required source directories under the output directory and prints its path. Add `--stage-only` to inspect the project before running ESP-IDF. The original checkouts stay clean. These commands build only and never flash hardware.

For Zig, the script translates the SDK header for the target, emits C for `xtensa-freestanding-none`, then lets ESP-IDF's GCC compile that output with Zig's runtime header. The staged SDK retains its `plugins/bleep` project name, entry point and compiler runtime linkage. The selected instrument replaces the example source there. The SDK's ELF inspector checks imports before the script stages `plugins/files/boot.elf` and builds `firmware/build/host_firmware.bin` plus `plugins.bin`. Only use trusted plug-ins. The loader executes native code.

Scalar builds `firmware/build/scalar_firmware.bin` using its separate partition layout. Keep each image with its matching bootloader, partition table and IDF build instructions. Check [Scalar's provenance note](https://github.com/deastrobooking/Scalar/blob/e69286e3e560f9388aae422a4a1d448ad30a8f89/README.md#license) and the upstream licenses before redistributing anything.
