# Symbiosis Modular

[Open the offline Lab](Modular-Lab.html) in a browser with Web Audio and WebAssembly. If you are viewing this on GitHub, download the HTML file and open the local copy. It contains 27 instruments, effects and control devices. You can try them without installing a compiler or connecting hardware.

[![Glass Reed in the browser with four editable controls and a live waveform](../src/app/assets/modular-lab.png)](Modular-Lab.html)

## Make a first instrument

1. Choose **Glass Reed**, turn down the monitor level and press **Start**. Move **Bite** to change the initial brightness. Lengthen **Fall** to hear the brighter sound linger. Use **Stop** and **Start** to play another note.
2. Press **Save Protein**. The download includes the knob positions as new starting values. Test pitch, monitor level and local audio stay in the browser. **Reset panel** restores the original controls. Save before switching devices.
3. Give the file a unique name and change the title after `protein osc` on its first line to distinguish it in the Lab. Keep the `.protein` extension. Put it in `~/Music/Symbiosis/Proteins/` and reopen Symbiosis to find your device. You can also pass the download straight to the exporter.

For a stereo effect try **Barnacle**. Choose **Local audio** to loop your own recording through the effect. For a modulation source try **Moth**. Control signals appear on the scope with the speakers muted. Audio files stay on this computer.

## Take a saved device to a board

Use Zig 0.17.1 and Python 3.9 or newer. Run the following commands from the project root or the extracted source kit. Board SDKs are only needed for their own builds.

```sh
zig build modular -- list
zig build modular -- list --target daisy --all
zig build modular -- check "Glass Reed" --target esp32
zig build modular -- export "Glass Reed" --out zig-out/reed
cd zig-out/reed
zig build test
zig build
```

The default export is a Zig project. To preview your own Lab file and put the same patch on a panel, return to the project root. Substitute your file's path and knob names.

```sh
file="$HOME/Music/Symbiosis/Proteins/My Reed.protein"
zig build modular -- check "$file"
zig build modular -- export "$file" --target web --out zig-out/my-preview
zig build modular -- export "$file" --target daisy --knobs bite ratio fall edge --out zig-out/my-seed
```

Open `zig-out/my-preview/preview.html` to listen. Each export needs a new folder so that your hand edits stay intact. It contains the original program in `source.protein` and the panel description in `panel.json`. Up to four knobs follow the order you specify. By default the first four are mapped. Other knobs keep their declared starting values. Comments, layout and knob slots survive the trip. The export covers the device's own program. The surrounding song, automation, rack cables and external presets stay in the DAW.

## Choose a target

Click a name for the corresponding build instructions. These results are compiler and desktop checks. Hardware timing, signal levels, physical MIDI, calibration and on-device playback still need bench tests.

| Target | What you can build | What was checked |
| --- | --- | --- |
| [`zig`](../hardware/modular/targets/zig/README.md) | Editable voice, stereo processor or CV device with C interface | All 27 projects compiled. Nine were compared with the Lab interpreter. A C++ DaisySP filter ran after a Zig voice. |
| `web` | Portable HTML with an embedded Zig WebAssembly module | All 27 were exercised in Chrome, including start, stop, controls, reset and edited Protein files. |
| [`max`](../hardware/modular/targets/max/README.md) | Desktop Max/MSP external with a wired help patch and signal inputs for each Lab jack and mapped control | 27 starters and four signal test programs compiled as Apple Silicon `.mxo` bundles. DSP checks, local signatures and entry points passed. In-host playback is pending. |
| [`genexpr`](MAX_PUSH_MOVE.md) | Editable source for a `gen~` codebox with up to four controls | Glass Reed and Eel equations compared with portable DSP. Max compilation and checks on Push 3 and Move are pending. |
| [`daisy`](../hardware/modular/targets/daisy/README.md) | Daisy Seed voice or stereo effect, CV/gate and DIN input for the Zig voice | Native Cortex-M7 DSP and libDaisy firmware. Glass Reed and Barnacle ELF and BIN verified. |
| [`patch-init`](../hardware/modular/targets/patch-init/README.md) | Daisy patch.Init() voice, effect or control module | Glass Reed and Bloodhound firmware with panel checks and memory checks. |
| [`esp32`](../hardware/modular/targets/esp32/README.md) | ESP32-S3 host instrument, nine oscillator starters | Glass Reed and Orbit plug-ins, host images and separate Scalar firmware linked with ESP-IDF. |
| [`esp32-c3`, `esp32-c6`, `esp32-p4`](../hardware/modular/targets/riscv/README.md) | Native RISC-V Zig component and pin-free ESP-IDF diagnostic | Each board profile linked. The diagnostic processes samples in memory. A board-specific codec and I/O driver are still needed. |
| [`rack`](../hardware/modular/targets/rack/README.md) | One C++ project with vector and raster panels for VCV Rack and 4ms MetaModule | Glass Reed, Barnacle and Moth packaged as macOS arm64 VCV plug-ins and ARM MetaModule plug-ins. SDK symbol checks passed. |
| [`owl`](../hardware/modular/targets/owl/README.md) | OpenWare patches | Glass Reed and Barnacle built for OWL1, OWL2 and OWL3. |
| [`bela`](../hardware/modular/targets/bela/README.md) | Bela IDE project for Pepper | Desktop callback tests against SDK headers for Glass Reed and Barnacle. Build on Bela for deployment. |
| [`ctag`](../hardware/modular/targets/ctag/README.md) | CTAG TBD stereo processor overlay | Native simulation and original ESP32 component builds. Requires a CTAG host. |
| [`disting-nt`](../hardware/modular/targets/disting-nt/README.md) | Expert Sleepers algorithm | ARM plug-in objects and desktop bus tests for Glass Reed, Barnacle and Moth. |
| [`europi`](../hardware/modular/targets/europi/README.md) | MicroPython CV program with knob pickup and two pages | All 14 control starters compiled for ARMv6-M and ran against SDK mocks. |

### Daisy Seed and patch.Init()

In a generated project, run `zig build -Dlibdaisy=/absolute/path/to/libDaisy` with the built SDK and Arm GNU Toolchain 13.3.Rel1 on PATH. The SDK handles startup, clock, codec and DMA. The build checks the linked image and DMA placement. Add `-Dc=true` for a C DSP comparison. The Seed C build is CV-only.

**The two Daisy targets start at internal flash address `0x08000000`. Programming one would overwrite an installed bootloader.** Check the board and recovery method first. The [Seed pin map](https://github.com/daisyaudio/libDaisy/blob/d74d16d43e4b3079725552ea9bbabc0114292ce7/src/daisy_seed.h) uses D14/PB7 for USART1 RX. Use an [isolated DIN input circuit](https://midi.org/5-pin-din-electrical-specs) with a 3.3 V logic output. Raw DIN and Eurorack voltages must stay off the processor pins. Read the panel guide before wiring inputs.

### ESP32-S3 and Scalar

The [host v1 interface](https://github.com/deastrobooking/host/tree/daea5dbaabcaf4c78394b4f04d808f12a5a909d6) supplies notes and four controls. It has no stereo effect input. Use the [S3 guide](../hardware/modular/targets/esp32/README.md) to prepare the checkouts. Run these inside the exported `esp32` project.

```sh
python3 esp32.py preview --host "$SDK/host" --scalar "$SDK/Scalar"
# With ESP-IDF 5.2.3 active
zig build firmware -- --host "$SDK/host"
zig build firmware -- --scalar "$SDK/Scalar"
```

The Zig instrument emits C for the Xtensa target. ESP-IDF's GCC compiles that C, checks the plug-in ELF and packages the instrument with the host. Pass `--stage-only` to inspect the project before IDF runs. Use `--zig-voice orbit.zig` for a handwritten voice or `--c-voice` for the generated C implementation. [Scalar](https://github.com/deastrobooking/Scalar/tree/e69286e3e560f9388aae422a4a1d448ad30a8f89) retains its six C++ engines and separate partition layout. The Zig router implements its held-note priority, velocity, pitch bend and return to CV.

C3, C6 and P4 use native Zig machine code. Run `zig build` inside one of these exports for a reusable component. Use `zig build firmware` with IDF active to link its diagnostic. The scripts stop after building. None flash hardware.

## How the sound travels

The [compiler entry point](../src/protein/board.zig) calls the same [program compiler](../src/protein/code.zig) and [starter library](../src/protein/library.zig) as the Lab. The [exporter](../hardware/modular/emit.py) turns its register operations into a freestanding C header and uses Zig's C translator to produce `dsp.zig`. The Zig path preserves binary32 constants through translation. Edit `device.zig` to customize a voice or change the Protein and export it again. For a new host, use one Zig `Voice` per instance or link the single-instance `sym_zig.h` bridge. Existing C++ adapters can also include `sym_device.h` directly.

The portable profile supports 27 of 43 starters. Use `list --all` for the reason each remaining patch is unavailable. Large delay and granular programs need more work. The shared budget allows 7 KiB of state cells. Pitch is in octaves from middle C. Oscillator voices add a 4 ms attack and 30 ms release. Output is limited to ±1. The free-running clock assumes 120 BPM. In the shared audio engine, unconnected inputs such as FM and sidechain read as zero. EuroPi uses a separate control-rate translator.

### Reproduce the checks and the kit

```sh
zig build test-modular
zig build test-max
zig build test-genexpr
zig build modular -- gallery --out zig-out/Modular-Lab.html
zig build modular -- kit --out zig-out/Symbiosis-Modular.zip
```

The tests need no external SDK by default. The Max and GenExpr tests need a C++17 compiler. To build actual desktop Max externals as part of the tests, use `zig build test-max -- --sdk /path/to/max-sdk-base` with CMake 3.25 or newer. See the [Max, Push 3 and Move guide](MAX_PUSH_MOVE.md) for the separate hardware workflows. The kit contains the compiler sources, adapters, offline gallery and three editable Zig examples. It excludes external SDKs and firmware.

With Python Playwright and Chrome installed, run `zig build test-modular -- --browser chrome` to check the offline gallery at phone width. It downloads edited files into a temporary directory, recompiles them with the Lab and checks the resulting defaults.

### Using other DSP libraries

The [DaisySP example](../hardware/modular/targets/zig/daisysp.cpp) links the upstream state-variable filter from a local checkout. Run `zig build -Ddaisysp=/path/to/DaisySP` in a desktop export. The example copies the [DaisySP license](https://github.com/daisyaudio/DaisySP/blob/2c72eaf9eac5fc0dca1919d65d606da907832618/LICENSE) alongside the executable. The default build needs no external DSP library.

Keep [the Symbiosis notice](../LICENSE) and check every source and dependency before sharing a combined build. For future ports use the original [Mutable Instruments source and license split](https://github.com/pichenettes/eurorack#license) or [Airwindows source and license](https://github.com/airwindows/airwindows/blob/master/LICENSE). Check the exact files and revisions, including assets and dependencies. Review [Scalar's outstanding provenance notes](https://github.com/deastrobooking/Scalar/blob/e69286e3e560f9388aae422a4a1d448ad30a8f89/README.md#license) before distributing its engine firmware. Rack and MetaModule packages have their own SDK terms. Check the author and license fields in each generated manifest before publishing.
