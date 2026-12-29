# Symbiosis on the M-VAVE FM-1

Each export is one playable instrument and its eight initial knob positions. It has a keyboard, two pages on the 240 × 240 display, MIDI, stereo audio and parameter discovery. The standalone DAW keeps the cables, effects, plug-in host, clips and automation. The board reads its startup sound from `sym_patch.h`. Editing a patch on the hardware leaves the saved source unchanged.

**Start in the host simulator.** These development tools never probe, erase or flash a device. The PI32v2 builds passed compiler checks, but the actual audio deadline, stability, controls and hardware revisions still need testing. Different FM-1 firmwares can use the same flash space for different things. Back up data using the currently installed firmware before changing it.

## Play and control

| Input | Action |
| --- | --- |
| 27 keys | Play F3 through G5 with velocity. A held key retains its original pitch until release. |
| OCT− and OCT+ | Shift the next keys by up to two octaves either way. |
| SEL | Switch between pages A and B. |
| K1–K4 | Turn controls 1–4 on A or 5–8 on B. |
| MASTER | Set stereo output level with a short gain ramp. |
| HOME | Restore the eight exported values and return to page A. |
| PLAY | Silence the instrument and send All Notes Off on USB MIDI channel 1. |

For Pulsar 8, page A holds cutoff, resonance, envelope amount and decay. Page B holds accent, wave, drive and slide. The other six instruments use their own labels.

Receive notes and CC 20–27 on any USB or TRS MIDI channel. The keyboard and K1–K4 transmit on USB MIDI channel 1. Incoming MIDI does not echo. Disable MIDI Thru on a returning DAW track if local notes play twice. The USB audio interface runs at 44.1 kHz. Bluetooth, Wi-Fi, removable storage and the USB host role are disabled.

A [Companion](https://github.com/tidelands/fm1-base/blob/7bc43d485ee4bc3e2735f05beab88d5e897e4940/docs/COMPANION.md) client can enumerate, read and change the same eight parameters. IDs match the CC numbers. Each description reports the engine's label, group A or B, range 0–127 and exported default. No project files or calibration data are exposed through this service.

## Prepare a project

From the Symbiosis repository root, use Zig 0.17.1 to create a fresh directory. An existing instrument export from Symbiosis also works. Substitute its path for `$APP` below.

```sh
zig build fm1-kit -- zig-out/fm1-kit
export APP="$PWD/zig-out/fm1-kit/pocket"
```

The kit has `pocket` for Pulsar 8 and `analog`, `lofi`, `noise`, `phase`, `trio` and `wheel` for the six community voices. For only the freestanding Pulsar core, run `zig build fm1-core`. Then `python3 hardware/fm1/build.py stage` combines `zig-out/fm1-core` with this board application in `zig-out/fm1`. Use `--out` for a new location. Staging refuses to overwrite edits.

The board layer targets [fm1-base](https://github.com/tidelands/fm1-base/tree/7bc43d485ee4bc3e2735f05beab88d5e897e4940) with its [felucca-bsp](https://github.com/hugelton/felucca-bsp/tree/e2b245b032017b5978aca1dcdffe2be7933d0f48) submodule. Use a trusted source checkout. The build compiles the app and runs upstream Python tools. The host test runs the resulting native program.

```sh
git clone https://github.com/tidelands/fm1-base.git ../fm1-base
export FM1_BASE="$(cd ../fm1-base && pwd)"
git -C "$FM1_BASE" checkout --detach 7bc43d485ee4bc3e2735f05beab88d5e897e4940
git -C "$FM1_BASE" submodule update --init --recursive
```

Use Python 3 with Pillow and a C99 compiler. The wrapper sets the Terminus bitmap font so the builds here do not require the optional text shaping libraries. Host tests use the selected simulator's standard input and output. They exercise physical key and knob events, transposition, overlapping MIDI sources, release, panic, CC changes, no echo, signal level and the complete Companion parameter table. They assume an audible startup sound. Find the two screen captures under `$APP/build/host/`.

```sh
python3 hardware/fm1/build.py host --app "$APP"
```

## Try the portable builds

With Zig on PATH, build the browser emulator and a [RemoteFM1](https://github.com/Quixotic7/RemoteFM1IOS/blob/main/docs/RFM1-FORMAT.md) module. Both run the application and its DSP in WebAssembly. Neither needs JieLi's SDK. Use Node 24 for the optional comparison. It checks ABI 6 allocation and release, sends a single test note and a control change, then compares 28,672 stereo frames sample for sample. Select the matching .rfm1 file if the build folder contains multiple versions.

```sh
python3 hardware/fm1/build.py web --app "$APP"
python3 hardware/fm1/build.py rfm1 --app "$APP"
node hardware/fm1/tests/wasm.mjs "$APP/build/emu/app.wasm" "$APP"/build/rfm1/*.rfm1
```

To play the browser preview, serve only the web assets over loopback. The optional voiced reader needs a separate fm1-reader build.

```sh
PREVIEW="$(mktemp -d)"
cp -R "$APP/build/emu" "$PREVIEW/emu"
cp -R "$APP/web/words" "$PREVIEW/words"
cp -R "$FM1_BASE/web/fonts" "$PREVIEW/fonts"
python3 -m http.server 8080 --bind 127.0.0.1 --directory "$PREVIEW"
```

Open [the local emulator](http://127.0.0.1:8080/emu/) while the server runs. Stop the server with Control-C.

The `.rfm1` file is the host-oriented Wasm build. It has no direct hardware access. Its ABI fixes both the initial and maximum memory at 8 MiB. Zig 0.17's WASI allocator tries to grow memory, so the RemoteFM1 build alone reserves a 2 MiB arena inside that limit for the host's buffers. The browser, native DAW and hardware builds omit this arena.

## Build a hardware image

The target uses [pi32v2-llvm 23.1.8-6](https://github.com/tidelands/pi32v2-llvm/releases/tag/pi32v2-23.1.8-6), an experimental compiler. Extract the release for your machine and verify it against the published checksums. Set `FM1B_OPEN_TC` to its `bin` directory. Set `AC79_SDK` to a local checkout of the [AC79 SDK](https://gitee.com/Jieli-Tech/fw-AC79_AIoT_SDK/tree/d179b4484759423312073f5fbb232501aa491047) or use the upstream setup helper for just the three package inputs.

```sh
# If AC79_SDK is not already available
sh "$FM1_BASE/tools/setup_toolchain.sh" --only ac79-sdk
export FM1B_OPEN_TC="/path/to/pi32v2-llvm/bin"
python3 hardware/fm1/build.py device --app "$APP"
```

The upstream packager reads `uboot.boot`, `cfg_tool.bin` and `cfg/eq_cfg_hw.bin` from the SDK. It writes the development package, ELF, disassembly and `sizes.json` under `$APP/build`. Review its diagnostics, including the [multiply/load erratum](https://github.com/hugelton/felucca-bsp/blob/e2b245b032017b5978aca1dcdffe2be7933d0f48/docs/CPU.md). An unsafe pattern can appear as a note even on a successful build. The tested optimization level for the DSP is `-Os`. The board shares the engine via C99 because stock Zig does not provide a PI32v2 code generator.

### Measurements on the development builds

All seven default exports passed the native simulator, Companion, browser, RemoteFM1, sample comparison and PI32v2 build checks on Apple silicon. The tests used the compiler and platform revisions above. These figures describe the linked image and static allocations. Live throughput and stack headroom remain unmeasured.

| Resource | Pulsar 8 | Six Felucca exports, each | Available |
| --- | ---: | ---: | ---: |
| Application bytes | 98,708 | 121,232–121,256 | 581,564 |
| Data and BSS bytes | 36,808 | 36,808 | 98,304 |
| Pool bytes | 21,048 | 21,048 | 344,064 |
| RAM code bytes | 3,428 | 3,428 | 32,768 |

The interrupt consumes up to 64 incoming MIDI packets per block. Each block holds 128 stereo frames, about 2.90 ms at 44.1 kHz. The UI publishes panel keys and parameter values for the interrupt. The interrupt owns the DSP state. Start with one voice until you measure the target. A clean compile does not establish that a higher count runs in time.

## Adapt and share

* Edit `sym_patch.h` for startup values. `sym_fm1.h` defines the board-independent C interface and state budget. Replace `sym_fm1.c` with a compatible engine to try a different voice. See the [community importer](../../tools/fm1-community/README.md).
* Change `app.c` for the panel, display, parameter descriptions or note handling. `app.h` configures the platform. Avoid changing the panel calibration layout.
* Use distinct identifiers, product names and a firmware prefix in `fm1.toml` for each fork. Before a public release, set your own source and installer addresses, screenshot, credits and published words URL in `words.tsv`. The development setup intentionally leaves installer and screenshot unset. The upstream release build requires both.
* Include the matching source and build instructions. Check the [Symbiosis license](../../LICENSE), guest MIT notice and [upstream licensing guide](https://github.com/tidelands/fm1-base/blob/7bc43d485ee4bc3e2735f05beab88d5e897e4940/LICENSING.md). Keep platform, BSP, font and WASI notices alongside web previews. The wrapper also inserts the app, Terminus font and applicable guest notices into the RemoteFM1 package. Verify its source URL before publication, especially outside a Git checkout.
* The app does not interpret encrypted firmware images or read a third-party OS from the instrument. A different board needs its own hardware adapter, memory budget and compiler validation.
