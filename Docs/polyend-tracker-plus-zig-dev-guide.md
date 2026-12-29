# Polyend Tracker+ for Zig DAW developers

**How to port the Tracker engine, read and write its files, build plugins for it, and make developer tools, in Zig 0.17.**

| | |
|---|---|
| Written | 2026-12-29 |
| Firmware read | [polyend/tracker-ce](https://github.com/polyend/tracker-ce) commit `24e7d40` (2026-12-16). Latest stable 1.1.1, beta 1.2.0b |
| Zig | 0.17.1 |
| Host platform tested | Linux x86-64 |
| Tested on real hardware | **No.** Section 16 lists what was tested and how |

## Contents

0. [Start here](#0-start-here)
1. [What the Tracker+ is](#1-what-the-tracker-is)
2. [Licence: what you may ship](#2-licence-what-you-may-ship)
3. [Hardware and memory](#3-hardware-and-memory)
4. [Firmware architecture](#4-firmware-architecture)
5. [Choosing a porting route](#5-choosing-a-porting-route)
6. [Porting the C++ core behind a C ABI](#6-porting-the-c-core-behind-a-c-abi)
7. [Sequencer and effects](#7-sequencer-and-effects)
8. [File formats](#8-file-formats)
9. [Mapping the audio engine to a DAW](#9-mapping-the-audio-engine-to-a-daw)
10. [Writing device plugins in Zig](#10-writing-device-plugins-in-zig)
11. [Hosting synth engines inside the DAW](#11-hosting-synth-engines-inside-the-daw)
12. [USB audio and MIDI](#12-usb-audio-and-midi)
13. [Dev console, flashing and recovery](#13-dev-console-flashing-and-recovery)
14. [Developer tools to build](#14-developer-tools-to-build)
15. [Toolkit source](#15-toolkit-source)
16. [Testing: what was and was not proved](#16-testing-what-was-and-was-not-proved)
17. [Gotchas](#17-gotchas)
18. [Milestones](#18-milestones)
19. [References](#19-references)

---

## 0. Start here

**Do not start by porting the firmware.** It is a complete standalone app: its own UI, file manager and transport, about 270 C++ files. A DAW needs four smaller things from it, in this order:

1. **Project import and export.** Read and write `.mt`, `.mtp` and `.pti` in pure Zig. Section 8, with code.
2. **A timing and effects model** that plays patterns as the device does. Section 7.
3. **A device companion**: 28-channel USB audio in, MIDI out, a console client. Sections 12 and 13.
4. **Plugins from one Zig source** that run on the device and in your DAW. Sections 10 and 11, with code.

Embedding the real C++ core (section 6) is possible and useful as a reference renderer. The licence does not let you sell the result as a Tracker clone.

Section 15 holds a working toolkit called `trackerkit`, with a command-line tool, `ptk`. To use it, save each listing under the path in its heading, then:

```bash
zig build test
```

```bash
zig build
```

```bash
zig-out/bin/ptk info path/to/project.mt path/to/pattern_01.mtp
```

The build also cross-compiles two device plugins, `drive.ptfx` and `sine.psyn`, with no ARM GCC and no Python.

---

## 1. What the Tracker+ is

The product blurb is mostly right. These details matter to you:

| Blurb | What it means for a port |
|---|---|
| 16 tracks | 8 tracks can play samples. The other 8 play MIDI or synths. |
| Open-source Community Edition firmware | The source is public, under a modified MIT licence with a clone restriction (section 2). Seven factory synth engines ship as proprietary binaries. |
| Kits for custom synth engines | `.psyn` plugins. They run on the Tracker+ and Tracker Mini, not on the original Tracker. |
| Kits for custom effects | `.ptfx` plugins. They process audio **offline in the Sample Editor**. They are not realtime track inserts. |
| USB audio and MIDI | 28 channels from device to computer and 2 back, 16-bit, 44.1 kHz. |
| Built-in recovery mode | A bootloader that installs a `.ptf` from the SD card when you hold a recessed button (section 13). |

Engine limits:

| Item | Limit |
|---|---|
| Sample rate, block | 44,100 Hz, 128 samples, `int16` between nodes |
| Sample instruments | 48 (index 0–47) |
| MIDI instruments | 16 (index 48–63) |
| Synth parts | 3 (index 64–66), sharing 8 voices |
| Steps per pattern | 128, length set per track |
| Patterns, song slots | 255, 255 |
| Slices per instrument | 48 |
| Effect columns per step | 2 |
| Tempo | 40–800 BPM, default 130 |

---

## 2. Licence: what you may ship

This is a reading of [the licence](https://github.com/polyend/tracker-ce/blob/24e7d401c815c6336936ddaae8dbd4f7a5e30388/LICENSE) by a developer, not legal advice. The title is "MIT License with Wholesale Commercial Clone Restriction".

| You want to | Allowed? |
|---|---|
| Sell a DAW that reads and writes Tracker files | Yes |
| Reuse single drivers, DSP modules, UI helpers or the SDKs in a commercial desktop app | Yes. The licence names VST, AU, CLAP and desktop apps. Keep the notices. |
| Reuse the open synth engines, CHIP and OXIDE | Yes |
| Sell your own `.ptfx` and `.psyn` plugins | Yes |
| Sell the complete Tracker app, or a direct or barely changed port, as an app or plugin | **No** |
| Sell hardware clones, or charge for the `.ptf` or the source | **No** |
| Use Polyend's names or look in a commercial product | **No** |
| Bundle the factory engines (ACD, DIRT, FAT, PERC, PHZ, VAP, WTFM) | **No.** They are free on Polyend hardware and for personal, non-commercial use. |
| Decompile or disassemble those engines | **No.** Reading the header, as `ptk info` does, is not disassembly. |

Two traps:

- **Third-party code has its own terms.** Read [NOTICE.md](https://github.com/polyend/tracker-ce/blob/24e7d401c815c6336936ddaae8dbd4f7a5e30388/NOTICE.md) before you copy a file. Some audio files come from PJRC, NXP, Mutable Instruments, FatFs and CMSIS. Some PJRC code carries a clause about target devices.
- **A pure-Zig reimplementation is the cleanest commercial route.** A file format reader and a step clock written from the documented behaviour do not carry the whole app with them.

If your DAW is commercial and embeds the ported core, ask Polyend or a lawyer first.

---

## 3. Hardware and memory

| | Tracker+ and Tracker Mini | Original Tracker |
|---|---|---|
| MCU | NXP i.MX RT1051/1064, Cortex-M7, 600 MHz | NXP MK66, Cortex-M4F, 180 MHz |
| FPU | Single precision | Single precision |
| SDRAM | 64 MB at `0x80000000` | 16 MB at `0x70000000` |
| Display | FT81x display-list chip | Same family |
| `.psyn` synths | Yes | No |
| `.ptfx` effects | Yes | Yes, up to 32 KB of code and data |

i.MX memory plan, from [memory_map.md](https://github.com/polyend/tracker-ce/blob/24e7d401c815c6336936ddaae8dbd4f7a5e30388/docs/memory_map.md):

| Region | Size | Use |
|---|---|---|
| ITCM | 128 KB | Hot code |
| DTCM | 352 KB | Fast data; only about 13–15 KB is free |
| OCRAM | 32 KB | DMA and misc |
| SDRAM, samples | about 53.8 MB | Sample memory |
| SDRAM, synths | 6 MB | 1,920 KB code arena, 4 MB sample pool, 128 KB effects |
| SDRAM, delay | 1.5 MB | Delay line |
| SDRAM, scratch | 768 KB | Shared, also used by `.ptfx` |

**Never change the application's flash origin.** The bootloader sits at `0x60000000`–`0x6002FFFF`. The Tracker+ app starts at `0x60030000`. Overwriting the bootloader removes your recovery path.

---

## 4. Firmware architecture

```text
tracker-ce/
├── core/                 application, portable except for the Platform interface
│   ├── include/          Platform.h, Tracker.h: the port boundary
│   ├── source/           sequencer, project structs, config
│   ├── AudioEngine/      voices, mixer, sends
│   ├── FileManager/      SD card project operations
│   ├── interface/        screens and input
│   └── libs/             audio graph, FT812 display, fonts, FAT
├── synth/                PolySynth host, voices, patches; prebuilt/ is proprietary
├── synth-plugin-sdk/     .psyn SDK
├── editor-fx-sdk/        .ptfx SDK
├── platforms/imx, mk66   drivers and startup code
└── sd-card/              stock card content
```

The audio path, once per 128 frames:

```text
audio interrupt
  └─ Tracker::updateAudioBuffers(l, r, 128)
       ├─ Sequencer::tick(interval)      fires steps, notes, effects
       ├─ 8 sample voices                play → bit depth → filter → amp → pan
       ├─ 3 synth parts                  8 shared voices
       ├─ mixer + delay + reverb sends
       └─ limiter → master → codec and USB
main loop
  └─ Tracker::update()                   UI, SD card, MIDI, display
```

The graph is derived from the Teensy Audio Library. A missing block (`nullptr`) means silence.

The main loop protects shared state by turning off the audio interrupt. On a desktop there is no such interrupt, and that is the hardest part of a port (section 6.3).

---

## 5. Choosing a porting route

| Route | You get | Cost | Licence risk | Verdict |
|---|---|---|---|---|
| **A. Pure Zig file I/O and playback model** | Import, export, pattern editor, playback in your own engine | Low to medium | Low | **Do first** |
| **B. Device companion** | Multitrack capture, sync, deploy, console | Low | Low | **Do second** |
| **C. C++ core behind a C ABI** | Bit-close reference playback; the real UI if you want it | High | High if sold | Offline test oracle only |
| **D. Plugins from Zig** | One synth source for device and DAW | Low, toolkit included | Low | **Do third** |

How the parts fit in a DAW:

```text
            ┌──────────────── Zig DAW ────────────────┐
 SD card ──▶│ trackerkit.project/pattern/instrument   │
            │        ▼                                │
            │ your timeline model ──▶ your audio engine│◀── trackerkit.host (synths)
            │        ▲                                │
 USB audio ▶│ trackerkit.usb  (28 ch → tracks)        │
 USB CDC ──▶│ trackerkit.console (log, flash, fault)  │
            └─────────────────────────────────────────┘
```

Two rules keep this healthy:

- **Keep the imported project next to your own model.** Fields you do not understand must survive a save. `project.zig` edits bytes in place for this reason.
- **Never let device types leak into your engine.** Convert `int16`, zero-based steps and 0–100 pans at the import boundary.

---

## 6. Porting the C++ core behind a C ABI

Use this route for a reference renderer: load a project, render WAV, compare with your own engine.

### 6.1 Someone has done most of it

[PolyPI](https://github.com/modulatix/PolyPI) (MIT) runs the firmware on Raspberry Pi, Linux and macOS. It uses the original source and applies 10 patches at build time. Start from it, not from zero. The patches fall into these groups:

| Patches | Problem they solve |
|---|---|
| 0001 | Linker sections such as external RAM do not exist on a host |
| 0002–0004 | Code that assumes 32-bit pointers |
| 0005–0006 | Bare-metal runtime against a real OS and libc++ |
| 0007–0008 | `.psyn` and `.ptfx` hold ARM code, so a host needs native plugin files |
| 0009–0010 | Two null-pointer bugs that only crash where address 0 is protected |

**Tested here:** with those patches on tag v1.1.1, `zig c++ -target x86_64-linux-gnu` compiled all 275 firmware source files and 37 platform and shim files, with no failures. **Not tested here:** linking them and running the result. PolyPI's own CMake build does link and run, by its documentation.

Flags that matter:

```text
-std=gnu++20 -fno-exceptions -fno-rtti -Wno-enum-constexpr-conversion
-DPLATFORM_RPI=1 -DPLATFORM_IMX=1 -DFEATURE_SYNTH=1 -DPRODUCT_TRACKER_PLUS=1
-DAUDIO_NULL_IS_SILENCE=1
-include src/core/compat/polypi_prefix.h
```

- `PLATFORM_IMX` in the core mostly means "Tracker+ features on". PolyPI fences the real hardware spots with `PLATFORM_RPI`.
- **`synth/` and `core/` each have their own `config.h`.** Give them separate include paths, so compile them as separate modules.
- Do not pass `-fshort-enums` on the host. The ARM build has short enums, but structs on disk already use fixed-width fields.

### 6.2 What `Platform` must provide

[`core/include/Platform.h`](https://github.com/polyend/tracker-ce/blob/24e7d401c815c6336936ddaae8dbd4f7a5e30388/core/include/Platform.h) is the port boundary. Every getter must return a working object, even if it does nothing.

| Getter | Host implementation | May be a stub? |
|---|---|---|
| `getTimer` | Monotonic clock: `millis`, `micros`, `delay`, MIDI clock scheduling | No |
| `getFileSystem` | A folder that acts as the SD card. Lookups must ignore case, as FAT does. | No |
| `getButtons`, `getPads`, `getEncoder` | Your UI events | No, if you want control |
| `getDisplayDriver` | A null driver, or an FT81x renderer (PolyPI has one in software) | Null is fine for rendering |
| `getCrcCalculator` | See section 8 before you pick real or zero | No |
| `getConfigManager` | A file that holds `config.bin` | No |
| `getUsbAudio` | `beginFillData`, `fillChannelData`, `finishFillData`: **your tap for per-track stems** | Yes |
| `getUartMidi`, `getUsbMidi` | Host MIDI ports | Yes |
| `getCodecAudio`, `getRadio`, `getLeds`, `getBattery`, `getUsb` | Nothing | Yes |
| `getSystemInfo` | A build id string | No |

The core also needs free functions: `disableAudioInterrupt`, `enableAudioInterrupt`, `isAudioOutMuted`, `muteAudioOutByKey`, `unmuteAudioOutByKey` and `sin_q15`. Functions that reset or power off the MCU must not return.

### 6.3 Boot order and threads

Boot in this order. PolyPI found that other orders fail:

1. `Tracker::getInstance()`
2. `getStartDisplayFunc()(platform)`
3. `platform.init()`
4. `tracker.init(&platform)`
5. Start the audio thread
6. Call `platform.update()` and `tracker.update()` in a loop, about once a millisecond

Replace "disable the audio interrupt" with **one recursive lock**:

- The render thread holds it for the whole 128-frame block.
- Each "disable" in the main loop takes it. Each "enable" releases it.
- Ignore an "enable" with no matching "disable". The exporter does this at the end of each export.
- Clear the left and right buffers before each render call.

**Never call the core from your device callback.** The lock can be held by the UI thread. Render on a separate thread into a single-producer, single-consumer ring, and let the callback only read the ring.

### 6.4 A C ABI for Zig

The core is C++ with globals, so there is **one instance per process**. Run it in a child process if you want several, or if a crash must not take the DAW down.

This shim compiles against PolyPI's platform classes. It was not linked or run.

```cpp
// C ABI around the ported firmware, for a Zig caller. Uses PolyPI's Platform implementation.
#include "platform/HardwareGlue.h"
#include "platform/Log.h"
#include "platform/PlatformImpl.h"
#include "polypi_irq.h"
#include "Tracker.h"
#include "fileManager.h"
#include "mtStructs.h"
#include "mtSequencer.h"
#include <chrono>
#include <mutex>
#include <string>

static PlatformImpl* g_platform;
static Tracker* g_tracker;
static uint32_t nowMs() {
    using namespace std::chrono;
    return (uint32_t)duration_cast<milliseconds>(steady_clock::now().time_since_epoch()).count();
}
extern "C" {
int te_boot(const char* card, const char* config) {
    polypi::logSetLevel(polypi::LogLevel::kWarn);
    PlatformImpl::Options o;
    o.display = PlatformImpl::DisplayKind::kNull;
    o.sdRoot = card;
    o.configBinPath = config;
    g_platform = new PlatformImpl(o);
    polypi::setGluePlatform(g_platform);
    g_tracker = Tracker::getInstance();
    if (auto f = g_tracker->getStartDisplayFunc()) f(g_platform);
    g_platform->init();
    g_tracker->init(g_platform);
    return g_platform->getFileSystem()->isSdCardInserted() ? 0 : -1;
}
void te_update(void) { g_platform->update(); g_tracker->update(); }
void te_render(int16_t* l, int16_t* r) {           // 128 frames
    alignas(16) static uint32_t input[128];
    std::lock_guard<polypi::IrqLock> lock(polypi::globalInterruptLock());
    g_tracker->updateInputAudioBuffers(input, nullptr, 128);
    g_tracker->updateAudioBuffers(l, r, 128);
}
int te_open(const char* dir, const char* name) { return newFileManager.openProject((char*)dir, (char*)name); }
int te_fm_status(void) { int s = newFileManager.getStatus(); if (s >= fmLoadEnd) newFileManager.clearStatus(); return s; }
void te_button(int idx, int down) { down ? g_platform->buttonsImpl().press(idx, nowMs()) : g_platform->buttonsImpl().release(idx, nowMs()); }
float te_tempo(void) { return mtProject.values.globalTempo; }
int te_instrument_frames(int i) { return mtProject.instrument[i].isActive ? (int)mtProject.instrument[i].sample.length : -1; }
int te_is_playing(void) { return sequencer.isPlay(); }
void te_exit(int code) { std::_Exit(code); }
}
```

The Zig side:

```zig
extern fn te_boot(card: [*:0]const u8, config: [*:0]const u8) c_int;
extern fn te_update() void;
extern fn te_render(l: *align(16) [128]i16, r: *align(16) [128]i16) void;
extern fn te_open(dir: [*:0]const u8, name: [*:0]const u8) c_int;
extern fn te_button(index: c_int, down: c_int) void;
```

Loading a project is asynchronous. Keep calling `te_update` until `te_fm_status` reports a finished state. Play is button index 23.

---

## 7. Sequencer and effects

### 7.1 Time

```text
1 beat = 4 steps
1 step = 48 microsteps
1 microstep = 12 nanosteps
1 step = 576 ticks
```

| Quantity | Formula |
|---|---|
| Tick period, straight | `312500 / tempo / 12` µs |
| Tick period, swing `v` | `3125 × c / tempo / 12` µs, where `c` alternates between `v + 50` and `(100 − v) + 50` on successive steps |
| Swing range | 25–75, 50 is straight |
| Micromove `m` (0–100) | Delays the note to microstep `map(m + 1, 0..100 → 1..48)` |
| Gate `g` (0–100) | Ends the note at microstep `map(g, 0..100 → 0..47)` |
| External clock | 24 pulses per beat, 96 ticks per pulse, plus compensation pulses |

The firmware calls `Sequencer::tick()` once per audio block. An accumulator decides how many ticks run. **Audio events therefore start on block edges**: up to 2.9 ms of quantisation. You have two choices:

- **Sample-accurate** (best for a DAW). Use the frame that `TickClock.advance` gives you.
- **Device-accurate** (best for null tests). Ignore the frame and start at the block edge.

A comment in the firmware's `InternalTickClock` describes the offset as running from the tick to the end of the block. The code computes it from the start of the block. Follow the code.

### 7.2 Note codes

| Value | Meaning |
|---|---|
| 0–127 | MIDI note |
| −1 | Empty |
| −2 | Fade |
| −3 | Cut |
| −4 | Off |
| below −4 | Treated as empty |

**A zeroed step is not empty.** It plays note 0. Fill new steps with −1.

### 7.3 Effect ids

The id is the byte on disk. The device lists effects in a different order. "Shown as" is what the user sees.

| Id | Key | Effect | Stored range | Shown as |
|---|---|---|---|---|
| 0 | – | None | 0 | |
| 1 | `!` | Effect off | 0 | |
| 2 | `m` | Micromove | 0–100 | |
| 3 | `R` | Roll | 0–53 | See 7.4 |
| 4 | `C` | Chance | 0–174 | See 7.5 |
| 5 | `n` | Random note | 0–100 | |
| 6 | `i` | Random instrument | 0–47 | |
| 7 | `v` | Random volume | 0–100 | |
| 8–12 | `a`–`e` | MIDI CC A–E, or synth macro 1–5 | 0–127 | |
| 13 | `x` | Break pattern | 1 | |
| 14 | `0` | MIDI chord | 0–67 | Chord name |
| 15 | `T` | Tempo | 4–200 | value × 2 BPM; 4 or less stops |
| 16 | `x` | Random effect value | 0–255 | |
| 17 | `I` | Swing | 25–75 | |
| 18 | `V` | Volume | 0–100 | |
| 19 | `G` | Glide | 0–100 | |
| 20 | `q` | Gate length | 0–100 | |
| 21 | `A` | Arpeggio | 0–33 | Direction and rate |
| 22 | `p` | Sample position | 0–100 | |
| 23 | `g` | Volume LFO | 0–23 | Rate |
| 24 | `h` | Panning LFO | 0–28 | Rate |
| 25 | `S` | Slice | 0–47 | value + 1 |
| 26 | `r` | Reverse | 0–1 | |
| 27 | `L` | Low-pass | 0–100 | |
| 28 | `H` | High-pass | 0–100 | |
| 29 | `B` | Band-pass | 0–100 | |
| 30 | `s` | Delay send | 0–100 | |
| 31 | `P` | Panning | 0–100 | value − 50 |
| 32 | `t` | Reverb send | 0–100 | |
| 33 | `l` | Finetune LFO | 0–28 | Rate |
| 34 | `M` | Microtune, or pitch bend on MIDI | 0–198 | value − 99 |
| 35 | `j` | Filter LFO | 0–28 | Rate |
| 36 | `k` | Position LFO | 0–28 | Rate |
| 37 | `f` | MIDI CC F, or synth macro 6 | 0–127 | |
| 38 | `D` | Overdrive | 0–100 | |
| 39 | `E` | Bit depth | 4–16 | |
| 40 | `U` | Tune | 0–48 | value − 24 semitones |
| 41 | `F` | Slide up | 0–255 | |
| 42 | `J` | Slide down | 0–255 | |
| 43 | `w` | Wavetable or volume envelope | 0–255 | |
| 44 | `y` | Wavetable or filter envelope | 0–255 | |
| 45 | `z` | Granular length | 0–100 | |

Ranges come from `Sequencer::getFxMin` and `getFxMax` in [`mtSequencer_patternEdit.cpp`](https://github.com/polyend/tracker-ce/blob/24e7d401c815c6336936ddaae8dbd4f7a5e30388/core/source/mtSequencer_patternEdit.cpp). Accept wider values on import: older files and other tools may hold them.

**Order matters.** The firmware applies the second slot (index 1) first, then the first slot. If both set the same value, the first slot wins because it runs last. Chance is the exception: only one chance is evaluated per step, and that is the one the firmware meets first, in the second slot.

LFO rates in steps, slowest to fastest:

```text
other LFOs (0–28): 128 96 64 48 32 24 16 12 8 6 4 3 2 3/2 1 3/4 1/2 3/8 1/3 1/4 3/16 1/6 1/8 1/12 1/16 1/24 1/32 1/48 1/64
volume LFO (0–23): the same list from 24 on
```

### 7.4 Roll

`period = value % 9` and `shape = value / 9`.

| Period | 0 | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 |
|---|---|---|---|---|---|---|---|---|---|
| Rate | none | 1/1 | 1/2 | 1/3 | 1/4 | 1/6 | 1/8 | 1/12 | 1/16 |
| Microsteps | – | 48 | 24 | 16 | 12 | 8 | 6 | 4 | 3 |

| Shape | 0 | 1 | 2 | 3 | 4 | 5 |
|---|---|---|---|---|---|---|
| | constant | volume down | volume up | note down | note up | note random |

### 7.5 Chance

| Value | Meaning |
|---|---|
| 0–100 | Percent |
| 101 | Same result as the last chance |
| 102 | Opposite of the last chance |
| 103–138 | Play N, skip M: 6 × 6 combinations |
| 139–174 | Skip N, play M: 6 × 6 combinations |

Random effects make two renders differ. For tests, seed your own generator and compare only files without ids 4–7, 16, roll shape 5 or random arpeggios.

---

## 8. File formats

All values are little-endian. Every file starts with the same 16 bytes:

| Offset | Type | Field |
|---|---|---|
| 0 | `[2]u8` | Id: `MT` project, `TI` instrument, `KS` pattern (`PM` also seen) |
| 2 | `u16` | Type: 0 project, 1 instrument, 2 pattern |
| 4 | `[4]u8` | Firmware version that wrote it |
| 8 | `[4]u8` | File version, the same byte four times |
| 12 | `u16` | Size field |
| 14 | `[2]u8` | Padding |

Current file versions are **project 18, instrument 9, pattern 6**.

**Checksum.** The last word of the metadata is CRC-32/ISO-HDLC (`std.hash.Crc32`) over everything before it. The Tracker+ firmware's own CRC routine is a stub that writes 0. So treat 0 as "absent", never as "corrupt". The firmware logs a project mismatch and loads the file anyway. Your importer should warn, not refuse.

### 8.1 Instrument: `.pti`

16-byte header, 372-byte `strInstrument`, CRC at 388, PCM from **392**. Offsets here are relative to the struct; add 16 for the file.

| Offset | Type | Field | Default |
|---|---|---|---|
| 0 | `u8` | Active | 0 |
| 4 | `u8` | Sample type | 0 |
| 5 | `[32]u8` | File name | |
| 40 | `u32` | Runtime pointer; ignore | |
| 44 | `u32` | Length in frames | |
| 48 | `u16` | Wavetable window size | 2048 |
| 52 | `u32` | Wavetable window count | 0 |
| 56 | `[4]u8` | Name; byte 3 = `'S'` means prefer streaming | |
| 60 | `u8` | Play mode | 0 |
| 62, 64, 66, 68 | `u16` | Start, loop start, loop end, end, as 0–65535 of the length | 0, 1, 65534, 65535 |
| 72 | `u32` | Current wavetable window | 0 |
| 76 | `[6]Env` | 20 bytes each | |
| 196 | `[6]Lfo` | 8 bytes each | |
| 244 | `f32` | Cutoff, 0–1 | 1.0 |
| 248 | `f32` | Resonance, up to 4.3 | 0 |
| 252 | `u8` | Filter type: 0 low-pass, 1 high-pass, 2 band-pass | 0 |
| 253 | `u8` | Filter on | 0 |
| 254 | `i8` | Tune, semitones | 0 |
| 255 | `i8` | Finetune, cents | 0 |
| 256 | `u8` | Volume | 50 |
| 258 | `u16` | Glide | 0 |
| 260 | `i16` | Panning, 50 = centre | 50 |
| 262 | `u8` | Delay send | 0 |
| 263 | `u8` | Slice plays through to the end | 0 |
| 264 | `[48]u16` | Slice positions | |
| 360, 361 | `u8` | Slice count, selected slice | 0 |
| 362, 364 | `u16` | Grain length, position | 441, 0 |
| 366, 367 | `u8` | Grain shape, loop type | 0 |
| 368 | `u8` | Reverb send | 0 |
| 369 | `u8` | Overdrive | 0 |
| 370 | `u8` | Bit depth | 16 |
| 371 | `i8` | Resample tune | 0 |

- **Play modes:** 0 one-shot, 1 forward loop, 2 backward loop, 3 ping-pong, 4 slice, 5 beat slice, 6 wavetable, 7 granular.
- **Envelope and LFO slots:** 0 amp, 1 panning, 2 cutoff, 3 wavetable position or grain length, 4 granular position, 5 finetune.
- **LFO shapes:** 0 reverse saw, 1 saw, 2 triangle, 3 square, 4 random.
- **PCM** is 16-bit at 44.1 kHz. Stereo is **planar**: all left samples, then all right. No field says "stereo". Compare the file size with the frame count.
- Versions before 8 use a struct 4 bytes smaller, so PCM starts at 388. The toolkit reads version 9.

### 8.2 Pattern: `.mtp`

| Offset | Content |
|---|---|
| 0 | Header |
| 16, 20 | Two unused `f32` |
| 24 | 4 reserved bytes |
| 28 | Tracks. Each is one byte (last step, **zero-based**) and 128 steps |
| end − 4 | CRC |

| | Version 6 (Community Edition) | Version 5 and older |
|---|---|---|
| Step size | **8 bytes** | 6 bytes |
| Step | `note i8, instrument u8, fx[2]{type, value}, volume i8, micromove i8` | The same without the last two |
| 16 tracks | 16,432 bytes | 12,336 |
| 12 tracks | 12,332 bytes | 9,260 |
| 8 tracks | 8,232 bytes | 6,184 |

- Volume −1 means the instrument's own volume. Micromove −1 means none.
- Older firmware cannot open version 6. Offer "export for older firmware" only if you also write version 5 and turn volume and micromove into effects.
- [tracker-lib](https://github.com/polyend/tracker-lib), Polyend's TypeScript library, uses 6-byte steps at commit `79eef16`. **It misreads version 6 patterns.** It also swaps the effect slots compared with disk order. Do not use it as an oracle for Community Edition files.

### 8.3 Folders on the card

```text
Projects/<name>/project.mt
Projects/<name>/patterns/pattern_01.mtp       numbers start at 1
Projects/<name>/instruments/1 Kick.pti        slot + 1, a space, the name
Projects/<name>/1.patch                       synth part 1, protobuf
Workspace/…                                   the open project
Export/                                       rendered audio
System/{Effects,Synths,Themes,Fonts,…}        or /.system
Firmware/*.ptf
```

- **Do not write to `Workspace/`.** The device owns it. Create a folder in `Projects/` and open it on the device.
- `System/Themes`: JSON with `#RRGGBB` colours, up to 8 KB, up to 29 custom themes. Up to 30 `.ptfont` files. Keep names to 31 characters.
- `patternsMetadata` starts with `PAMD` and holds 50-byte records after a 16-byte header.

### 8.4 Project: `project.mt`

2,324 bytes for versions 17 and 18: header, 2,304-byte struct, CRC at `0x910`. Some old demo projects are 1,572 bytes. The toolkit refuses those.

| File offset | Type | Field |
|---|---|---|
| `0x010` | `[255]u8` | Song: pattern numbers from 1; 0 ends it |
| `0x10F` | `u8` | Song position |
| `0x11A` | `u8` | Delay feedback |
| `0x11C` | `u16` | Delay time |
| `0x11E` | `u8` | Delay flags: bit 7 ping-pong, bit 6 sync, bits 5–0 rate |
| `0x12C` | `[8]u8` | Track mute |
| `0x1C0` | `f32` | Tempo |
| `0x1C4` | | Pattern length |
| `0x418` | `[4]f32` | Reverb size, damp, predelay, diffusion |
| `0x428` | `[8][21]u8` | Track names 1–8 |
| `0x4D0` | `[8]u8` | Track volume |
| `0x4D8`, `0x4D9` | `u8` | Reverb volume, delay volume |
| `0x4DA`, `0x4DB`, `0x4DC` | `u8` | Mute: reverb, delay, dry mix |
| `0x4DD` | `u8` | Dry mix volume |
| `0x4E0` | `[5]f32` | Master EQ |
| `0x4FD` | `[16][16]u8` | MIDI instruments: channel, velocity, 6 CC numbers, offset, 7 reserved |
| `0x5EE` | `u16` | Delay filter frequency |
| `0x603` | `[8][8]u8` | Track names 9–16 |
| `0x742` | `[8]u8` | Mute, tracks 9–16 |
| `0x74C` | `[3][64]u8` | Synth parts, below |
| `0x80C`, `0x80D` | `u8` | Recorder USB gain, max tracks mode |
| `0x810` | `[33]u8` | Project name |
| `0x831` | `[222]u8` | Project path |
| `0x910` | `u32` | CRC |

Synth part, 64 bytes: `f32` gain in dB, `i32` voices, `i32` engine index, `f32` pan, `[32]u8` patch name, `f32` reverb send, `f32` delay send, `[6]u8` macros, padding.

**The engine index is not a stable identity.** Match by the patch file, not by the number.

**Always edit an existing `project.mt`.** It has many fields this table leaves out. Save an empty project on the device and ship your own template from that.

### 8.5 How these offsets were checked

The project, instrument, config and envelope layouts were dumped by the compiler from the firmware's headers for `arm-linux-gnueabihf` with `-fshort-enums`, not counted by hand. The project reader was run on three version 17 files and the pattern reader on version 5 files. **No version 6 pattern and no `.pti` from a real device was available.** Test those two against your own unit first.

### 8.6 Example: write a playable project from Zig

This is `examples/blip.zig` in the toolkit. It writes one instrument and one 16-step pattern.

```zig
//! blip TEMPLATE.mt OUT_DIR: writes a playable one-pattern project.
//! TEMPLATE.mt is any v17/v18 project.mt, e.g. an empty project saved on the device.
const std = @import("std");
const tk = @import("trackerkit");

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const a = init.arena.allocator();
    const args = try init.minimal.args.toSlice(a);
    if (args.len != 3) {
        std.debug.print("usage: blip TEMPLATE.mt OUT_DIR\n", .{});
        std.process.exit(2);
    }
    const mt = try std.Io.Dir.cwd().readFileAlloc(io, args[1], a, .limited(1 << 20));
    const project = try tk.project.Project.init(mt);
    project.setTempo(150);
    project.seal();

    var dir = try std.Io.Dir.cwd().createDirPathOpen(io, args[2], .{});
    defer dir.close(io);
    try dir.createDirPath(io, "patterns");
    try dir.createDirPath(io, "instruments");
    try dir.writeFile(io, .{ .sub_path = "project.mt", .data = mt });

    var pcm: [2205]i16 = undefined; // 50 ms of 1 kHz
    for (&pcm, 0..) |*s, i| {
        const t = @as(f64, @floatFromInt(i)) / 44100.0;
        s.* = @intFromFloat(20000.0 * @sin(t * 2.0 * std.math.pi * 1000.0));
    }
    const pti = try tk.instrument.File.write(a, .init("Blip", pcm.len), &pcm, null);
    try dir.writeFile(io, .{ .sub_path = "instruments/1 Blip.pti", .data = pti });

    var pat: tk.pattern.Pattern = .{};
    for (&pat.track) |*t| t.last_step = 15; // 16 steps
    for ([_]usize{ 0, 4, 8, 12 }) |s| pat.track[0].step[s] = .{ .note = 60, .instrument = 0 };
    var out: [tk.pattern.v6_size]u8 = undefined;
    pat.write(&out);
    try dir.writeFile(io, .{ .sub_path = "patterns/pattern_01.mtp", .data = &out });
}
```

`ptk info` reads the result back correctly. It has not been opened on a device.

---

## 9. Mapping the audio engine to a DAW

Voice chain per sample track:

```text
sample read → bit depth → state-variable filter → amp envelope → pan → track volume → mix
                                                                     ├→ delay send
                                                                     └→ reverb send
```

| Tracker | DAW model | Watch out for |
|---|---|---|
| Track 1–8 | Audio track with one monophonic sampler | A new note cuts the old one on that track |
| Track 9–16 | MIDI or instrument track | |
| Instrument 0–47 | Shared sampler preset | One instrument can play on many tracks |
| Pattern | Clip per track | **Each track has its own length** |
| Song list | Scene arrangement | One pattern plays for all tracks at once |
| Effect columns | Per-note modulation, then automation | Many effects last until the next note |
| Volume column | Note velocity | −1 means "no value", not 0 |
| Pan 0–100 | −1..+1 | Centre is 50 |
| Loop points 0–65535 | Frames | `frame = point × length / 65535` |
| Tempo effect | Tempo map | The step's value is half the BPM |
| Swing effect | Groove | Changes tick length, not note offset |

- **Interpolation and saturation** decide whether you sound like the device. Start clean, then compare with a USB capture (section 12).
- Samples of 256 KB or more may stream from the card, with a 32,768-frame cache at the start. A DAW can ignore this.
- The device's pipeline is `int16` between nodes. A float engine will sound cleaner and will not null against it.

### Offline render as a test

1. Export stems on the device, or capture over USB.
2. Render the same project in the DAW.
3. Align by the first onset, then compare **onset times** first. They should match within one 128-frame block.
4. Compare level and spectrum after that. Do not expect a bit-exact null.

---

## 10. Writing device plugins in Zig

| | `.ptfx` effect | `.psyn` synth |
|---|---|---|
| Runs in | Sample Editor, offline | Realtime, synth parts 1–3 |
| Devices | All three | Tracker+ and Mini |
| Audio | `int16`, planar, up to 8,192 frames per call | `f32`, 128 frames per call |
| Code model | **Position-independent; the loader applies no relocations** | Relocated by the loader |
| Header | 472 bytes | 128 bytes |
| Install in | `/System/Effects/` | `/System/Synths/` |
| Exports | `plugin_init`, `plugin_set_param`, `plugin_process_block`, `ptfx_meta` | `psyn_plugin_entry`, `psyn_meta` |
| Official docs | [modular_effects_system.md](https://github.com/polyend/tracker-ce/blob/24e7d401c815c6336936ddaae8dbd4f7a5e30388/docs/modular_effects_system.md) | [custom_synth_sdk.md](https://github.com/polyend/tracker-ce/blob/24e7d401c815c6336936ddaae8dbd4f7a5e30388/docs/custom_synth_sdk.md) |

### 10.1 The build pipeline

```text
plugin.zig ──zig (thumb-freestanding-eabihf)──▶ plugin.elf ──ptk pack──▶ plugin.ptfx / .psyn
```

`build.zig` in section 15 does all of it. Four settings are easy to miss:

| Setting | Why |
|---|---|
| `link_emit_relocs = true` | The packer needs the relocations after linking |
| `link_function_sections = true` | The linker script keeps entry points by section name |
| `entry = .{ .symbol_name = … }` | Otherwise the linker looks for `_start` |
| `cortex_m4 + vfp4d16sp` for effects | One effect file then runs on all three devices |

To add a plugin, put `plugins/name.zig` in place and add one line to `build.zig`:

```zig
addPlugin(b, ptk, "name", .ptfx); // or .psyn
```

### 10.2 `.ptfx` rules

- **No absolute pointers in data.** Function pointer tables, slices of strings in globals and jump tables all need relocations that nobody applies. `ptk pack` stops with `AbsoluteRelocation` if it finds one. Use `if` chains instead of `switch`.
- **Set every global in `plugin_init`.** The host calls it again before each render.
- After `plugin_init`, the host calls `plugin_set_param` for **all 12 indices**, with 0 for unused ones. Ignore indices you do not own.
- `in` can be null: for generators, and for parts of a render that lie outside the source. Channel pointers can be null too.
- Return the frames written. Zero or less ends the render early.
- Memory: 128 KB for code and data (32 KB on the original Tracker), 384 KB of scratch, 232 KB for a second WAV.
- `@min` and `@max` on floats become calls to `fminf` and `fmaxf` on the M4. Plain comparisons are faster and smaller.

A minimal effect:

```zig
//! Soft-clip drive: a .ptfx Sample Editor effect.
const ptfx = @import("ptfx");

export const ptfx_meta: ptfx.Meta linksection(".ptfx_meta") = .init("Zig Drive", "you", .{ .stereo = true }, 0, &.{
    .float("Drive", 1, 20, 4, 0.1, "x"),
    .float("Level", 0, 1, 0.8, 0.01, ""),
});

var host: *const ptfx.HostApi = undefined;
var drive: f32 = 4;
var level: f32 = 0.8;

export fn plugin_init(_: ?*anyopaque, _: u32, api: *const ptfx.HostApi) callconv(.c) void {
    host = api;
    drive = 4; // the code buffer is reused, so set every global here
    level = 0.8;
}

export fn plugin_set_param(index: u8, value: f32) callconv(.c) void {
    // An if chain, not a switch: a jump table could need relocations.
    if (index == 0) drive = value;
    if (index == 1) level = value;
}

export fn plugin_process_block(in: ptfx.In, out: ptfx.Out, n: u32, channels: u8) callconv(.c) i32 {
    const src = in orelse return 0;
    for (0..@min(channels, 2)) |ch| {
        const i = src[ch] orelse continue;
        const o = out[ch] orelse continue;
        for (0..n) |k| {
            const x = @as(f32, @floatFromInt(i[k])) * (drive / 32768.0);
            const y = x / (1.0 + @abs(x)) * level;
            // |y| < 1 because level <= 1, so no clamp is needed. On the M4, @min and
            // @max become calls to fminf and fmaxf; prefer plain comparisons.
            o[k] = @intFromFloat(y * 32767.0);
        }
    }
    return @intCast(n);
}

pub const panic = @import("std").debug.no_panic;
```

### 10.3 `.psyn` rules

- **Add to the output buffers. Do not overwrite them.** Voices share them.
- `psyn_plugin_entry` runs **before** C++ static constructors. Zig has none, so this only matters if you link C++.
- Allocate only through `slot_alloc`. The realtime render must not allocate.
- Set the optional callbacks `tick_idle` and `randomize` only with their header flags. The host reads them only when the flag is set.
- **Type id 0 means "assign one".** The device gives out numbers from 100 in name order, so they change when a plugin is added. Pick your own number. Used by the factory: 1, 2, 4, 5, 6, 7, 8, 10.
- Up to 6 editor sections. Parameter values must stay within ±65,500.
- The loader evicts unused engines from its 1,920 KB arena. Keep no state outside your voices.

Relocation words in the file, for your own tools:

| Tag | Meaning | Words used |
|---|---|---|
| `0x0…` | Add the load address to a 32-bit word | 1 |
| `0x4…` | Patch a `MOVW` | 2 |
| `0x8…` | Patch a `MOVT` | 2 |

**`reloc_count` counts words, not relocations.**

### 10.4 Install

1. Turn on USB storage on the device, or use the SD card.
2. Copy `drive.ptfx` to `/System/Effects/` and `sine.psyn` to `/System/Synths/`.
3. Eject. Restart the device.

Test on a card you can lose. A plugin runs with full access to memory, and a bad pointer stops the device until you restart it.

---

## 11. Hosting synth engines inside the DAW

`src/host.zig` implements the host side of the `.psyn` ABI. It runs engines **compiled for your computer from source**. It cannot load `.psyn` files, because they hold Cortex-M7 machine code.

```zig
const std = @import("std");
const tk = @import("trackerkit");
extern fn psyn_plugin_entry(host: *const tk.psyn.HostApi) callconv(.c) ?*const tk.psyn.PluginApi;

var synth: tk.host.Synth = undefined;

fn setup(gpa: std.mem.Allocator) !void {
    try synth.init(gpa, psyn_plugin_entry, 8); // not on the audio thread
}

fn audioBlock(l: *[128]f32, r: *[128]f32) void {
    synth.render(l, r);
}
```

What works with it:

- Your Zig engines, such as `plugins/sine.zig`.
- C engines from the SDK. The `simple_sine.c` example from Polyend's SDK README ran in this host.
- CHIP and OXIDE should work, but were not tried. They use a C++ bridge with a bare-metal runtime, which you must turn off on a host. PolyPI shows how.

Realtime rules for the DAW:

| Rule | Reason |
|---|---|
| Create and destroy voices off the audio thread | They allocate |
| Send notes and parameter changes through a lock-free queue | The engine is not thread-safe |
| Always render 128 frames; put a FIFO in front for other buffer sizes | Engines may assume the block size |
| Run at 44.1 kHz and resample, or check that the engine reads `sample_rate` | Many constants are tuned for 44.1 kHz |
| Turn on flush-to-zero for the audio thread | Decaying filters create denormals |
| Do not copy a `Synth` after `init` | Voices keep a pointer to its patch |

The example host leaves out sample slots, editor layout, macros and file access. Add those callbacks when an engine needs them.

---

## 12. USB audio and MIDI

| Item | Value |
|---|---|
| Vendor id | `0x16D0` |
| Product id | `0x1119` Tracker+, `0x1118` Mini |
| Device to computer | 28 channels |
| Computer to device | 2 channels |
| Format | 16-bit, 44.1 kHz, USB Audio Class 2 |
| Speed | 28 channels need High Speed. Beta 1.2 adds Full Speed and 2-channel modes |

Channel map, checked in the firmware's `UsbOutput.h` and `AudioOutput.cpp`:

| Channels (from 0) | Source |
|---|---|
| 0–1 | Master |
| 2–17 | Tracks 1–8, stereo pairs |
| 18–19 | Reverb |
| 20–21 | Delay |
| 22–27 | Synth parts 1–3, stereo pairs |

In the DAW:

- **Find the device by name or by vendor and product id.** Never by index.
- Check the channel count when you open it. Users can pick a smaller mode in Config.
- Open it at 44.1 kHz. If your session runs at another rate, resample. The device's clock and your interface's clock also drift, so use an adaptive resampler when you mix both.
- Do not record master and tracks into the same mix. You would hear everything twice.
- On Linux use ALSA or PipeWire, on macOS Core Audio, on Windows WASAPI or an ASIO driver. No vendor protocol is involved.

`usb.deinterleave` in the toolkit pulls one stereo pair out of an interleaved buffer into two float buffers.

**MIDI.** The device is a class-compliant port. Clock and transport are set separately for input and output in Config. As clock master, send 24 pulses per beat with timestamps from your audio clock, not from a UI timer. Send Start, then the first clock pulse.

---

## 13. Dev console, flashing and recovery

> Community Edition firmware is outside Polyend's warranty. Keep a known-good `.ptf` on the card before you flash anything.

### 13.1 Build the firmware

It needs GNU Arm Embedded 10.3-2021.10. This step was not run for this guide.

```bash
make plus CUSTOM_DEFINES="-DENABLE_DEV_CONSOLE -DENABLE_LOG"
```

The output is `build/TrackerPlus_CE_<version>.ptf`. Run `make clean` when you change `CUSTOM_DEFINES`: the makefiles do not notice.

### 13.2 Console

The port appears only if the firmware has the flag **and** the card has an empty file `/.develop` in its root. It is a plain serial port. Baud rate does not matter. Send one command per line.

| Command | Reply or effect |
|---|---|
| `ping` | `@tracker-dev plus <build>` |
| `storage on`, `storage off` | Shows or hides the SD card as a USB drive |
| `flash <name>` | Starts the update from `/Firmware/<name>` |
| `reboot` | Restarts |
| `help` | Lists commands |

Lines that start with `@` are replies. Everything else is log output. Errors start with `@err`.

**Deploy loop for your tool:**

1. `ping` and note the build id.
2. `storage on`, then close the port. The device re-enumerates.
3. Wait for the drive. Copy the `.ptf` to `/Firmware/`. Flush and eject.
4. Reopen the port. Send `flash <name>`.
5. Wait for the port to return. `ping` again and compare the build id.

Give every wait a timeout. Never flash if the eject failed. `console.validFirmwareName` checks the file name for the product, which stops you sending Mini firmware to a Tracker+.

### 13.3 Crash reports

After a fault, every command answers with one `@fault` line and one `@fault stack` line. Only a power cycle clears it. Decode an address with:

```bash
arm-none-eabi-addr2line -f -C -e platforms/imx/build-PLUS/TrackerPlus.axf 0x60045678
```

Keep the `.axf` of every build you flash. Match it with the `build=` field, or the lines will be wrong. Some stack entries are stale values, not callers.

### 13.4 Flash without the console

Copy the `.ptf` to `/Firmware/`, then on the device choose **Config > Firmware > Firmware update**.

### 13.5 Recovery

1. Put one known-good `.ptf` in `/Firmware/`. Ideally it is the only one there.
2. Insert the card and turn the device on.
3. Press the recessed button with a pin. It is on the bottom of the Tracker+ and original, and next to USB-C on the Mini. The bootloader finds the `.ptf` and flashes it.

Read [Polyend's own instructions](https://github.com/polyend/tracker-ce/blob/24e7d401c815c6336936ddaae8dbd4f7a5e30388/README.md) before you need them.

---

## 14. Developer tools to build

| # | Tool | Built on | Status |
|---|---|---|---|
| 1 | `ptk info`: inspect any Tracker file | `project`, `pattern`, `instrument`, `ptfx`, `psyn` | In the toolkit |
| 2 | `ptk pack`: ELF to plugin | `pack` | In the toolkit |
| 3 | Plugin auditioner: play a synth from a MIDI keyboard | `host` + your audio device | Host is in the toolkit |
| 4 | Plugin emulator check | `test/emulate.py` | In the toolkit |
| 5 | Project diff: compare two projects by step | `pattern`, `project` | To write |
| 6 | Batch sample converter: WAV to `.pti` | `instrument.File.write` | Writer is in the toolkit |
| 7 | Console client: log view, deploy, crash decode | `console` + serial | Parser is in the toolkit |
| 8 | Stem recorder: 28 channels to 14 files | `usb` + your audio device | Channel map is in the toolkit |
| 9 | Reference renderer | Section 6 | To write |

Notes for the ones you write:

- **Project diff.** Compare parsed values, not bytes. Padding and paths change on every save.
- **Hot reload for synths.** Build the engine as a shared library. Load the new copy, create voices, swap a pointer at a block edge, then free the old copy off the audio thread.
- **Sample converter.** Resample to 44.1 kHz, dither to 16-bit, write planar stereo. Limit names to 31 bytes and avoid characters that FAT rejects.
- **Console client.** One reader thread, one line buffer. Handle a port that vanishes mid-line: it does so at every reboot.
- **Theme editor.** [Polyend has one](https://polyend.github.io/tracker-theme-editor/) on the web already.

---

## 15. Toolkit source

```text
trackerkit/
├── build.zig, build.zig.zon
├── src/       library, and main.zig for the ptk tool
├── plugins/   drive.zig, sine.zig and two linker scripts
├── examples/  blip.zig (listed in section 8.6)
└── test/      host_test.zig, emulate.py
```

| Module | Purpose |
|---|---|
| `header` | The shared 16-byte header and the CRC |
| `project`, `pattern`, `instrument` | File formats |
| `clock` | Step clock |
| `ptfx`, `psyn` | Plugin ABIs; plugins import these too |
| `pack` | ELF to `.ptfx` or `.psyn` |
| `host` | Runs synth engines natively |
| `usb`, `console` | Device channel map and console protocol |

`plugins/drive.zig` is in section 10.2. Everything else follows.

### `build.zig`

```zig
const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const kit = b.addModule("trackerkit", .{ .root_source_file = b.path("src/root.zig"), .target = target, .optimize = optimize });
    const ptk = b.addExecutable(.{ .name = "ptk", .root_module = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "trackerkit", .module = kit }},
    }) });
    b.installArtifact(ptk);
    b.installArtifact(b.addExecutable(.{ .name = "blip", .root_module = b.createModule(.{
        .root_source_file = b.path("examples/blip.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "trackerkit", .module = kit }},
    }) }));

    const tests = b.addTest(.{ .root_module = kit });
    const test_step = b.step("test", "Run the unit tests");
    test_step.dependOn(&b.addRunArtifact(tests).step);

    // The same synth source, built for this machine and hosted by src/host.zig.
    const native_plugin = b.createModule(.{ .root_source_file = b.path("plugins/sine.zig"), .target = target, .optimize = optimize });
    addAbi(b, native_plugin);
    const host_test = b.createModule(.{
        .root_source_file = b.path("test/host_test.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "trackerkit", .module = kit }},
    });
    host_test.addObject(b.addObject(.{ .name = "sine", .root_module = native_plugin }));
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = host_test })).step);

    addPlugin(b, ptk, "drive", .ptfx);
    addPlugin(b, ptk, "sine", .psyn);
}

const Kind = enum { ptfx, psyn };

fn addPlugin(b: *std.Build, ptk: *std.Build.Step.Compile, name: []const u8, kind: Kind) void {
    const arm = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        // M4 code runs on all three devices; .psyn exists on the M7 ones only.
        .cpu_model = .{ .explicit = if (kind == .ptfx) &std.Target.arm.cpu.cortex_m4 else &std.Target.arm.cpu.cortex_m7 },
        .cpu_features_add = std.Target.arm.featureSet(if (kind == .ptfx) &.{.vfp4d16sp} else &.{.fp_armv8d16sp}),
    });
    const mod = b.createModule(.{
        .root_source_file = b.path(b.fmt("plugins/{s}.zig", .{name})),
        .target = arm,
        .optimize = .ReleaseFast,
        .pic = kind == .ptfx,
        .single_threaded = true,
        .unwind_tables = .none,
        .strip = false,
    });
    addAbi(b, mod);
    const elf = b.addExecutable(.{ .name = name, .root_module = mod, .use_lld = true });
    elf.entry = .{ .symbol_name = if (kind == .ptfx) "plugin_init" else "psyn_plugin_entry" };
    elf.link_function_sections = true; // the linker script keeps the entry points by section name
    elf.link_data_sections = true;
    elf.link_emit_relocs = true;
    elf.setLinkerScript(b.path(b.fmt("plugins/{t}.ld", .{kind})));

    const run = b.addRunArtifact(ptk);
    run.addArg("pack");
    run.addArtifactArg(elf);
    const file = b.fmt("{s}.{t}", .{ name, kind });
    const out = run.addOutputFileArg(file);
    b.getInstallStep().dependOn(&b.addInstallFile(out, b.fmt("plugins/{s}", .{file})).step);
}

fn addAbi(b: *std.Build, m: *std.Build.Module) void {
    for ([_][]const u8{ "ptfx", "psyn" }) |abi| {
        m.addAnonymousImport(abi, .{ .root_source_file = b.path(b.fmt("src/{s}.zig", .{abi})) });
    }
}
```

### `build.zig.zon`

```zig
.{
    .name = .trackerkit,
    .version = "0.1.0",
    .fingerprint = 0x31607e23f8aa5608,
    .minimum_zig_version = "0.17.1",
    .paths = .{""},
}
```

### `src/root.zig`

```zig
pub const header = @import("header.zig");
pub const pattern = @import("pattern.zig");
pub const instrument = @import("instrument.zig");
pub const project = @import("project.zig");
pub const clock = @import("clock.zig");
pub const ptfx = @import("ptfx.zig");
pub const psyn = @import("psyn.zig");
pub const pack = @import("pack.zig");
pub const usb = @import("usb.zig");
pub const host = @import("host.zig");
pub const console = @import("console.zig");

test {
    @import("std").testing.refAllDecls(@This());
}
```

### `src/header.zig`

```zig
//! The 14-byte header (+2 bytes of padding) shared by .mt, .mtp and .pti,
//! and the trailing CRC-32.
const std = @import("std");

pub const size = 16;

pub const FileType = enum(u16) { project = 0, instrument = 1, pattern = 2, _ };

pub const Header = struct {
    id: [2]u8,
    type: FileType,
    fw: [4]u8, // major, minor, patch, beta (255 = release)
    version: u8, // file structure version; the file stores it four times
    size: u16,

    pub fn parse(b: []const u8) error{TooShort}!Header {
        if (b.len < size) return error.TooShort;
        return .{
            .id = b[0..2].*,
            .type = @fromBackingInt(@intCast(std.mem.readInt(u16, b[2..4], .little))),
            .fw = b[4..8].*,
            .version = b[8],
            .size = std.mem.readInt(u16, b[12..14], .little),
        };
    }

    pub fn write(h: Header, b: *[size]u8) void {
        b[0..2].* = h.id;
        std.mem.writeInt(u16, b[2..4], @backingInt(h.type), .little);
        b[4..8].* = h.fw;
        @memset(b[8..12], h.version);
        std.mem.writeInt(u16, b[12..14], h.size, .little);
        b[14] = 0;
        b[15] = 0;
    }
};

pub const Crc = enum { absent, ok, bad };

/// Tracker+ and Mini firmware writes 0 here (its CRC unit is a stub), so 0
/// means "not present", never "wrong".
pub fn checkCrc(b: []const u8) Crc {
    if (b.len < 4) return .absent;
    const stored = std.mem.readInt(u32, b[b.len - 4 ..][0..4], .little);
    if (stored == 0) return .absent;
    return if (stored == std.hash.Crc32.hash(b[0 .. b.len - 4])) .ok else .bad;
}

pub fn writeCrc(b: []u8) void {
    std.mem.writeInt(u32, b[b.len - 4 ..][0..4], std.hash.Crc32.hash(b[0 .. b.len - 4]), .little);
}

test "crc32 check value" {
    try std.testing.expectEqual(@as(u32, 0xcbf43926), std.hash.Crc32.hash("123456789"));
}
```

### `src/project.zig`

```zig
//! project.mt. Edits in place: a DAW must not drop fields it does not know.
const std = @import("std");
const header = @import("header.zig");

pub const size = 2324; // 16 header + 2304 strMtProjectRemote + 4 CRC, for v17 and v18

/// File offsets, from the firmware's strMtProjectRemote (section 8.4).
pub const Off = struct {
    pub const playlist = 0x010; // 255 x u8, 0 = end, pattern numbers from 1
    pub const playlist_pos = 0x10f;
    pub const values = 0x110; // strMtValues starts here
    pub const track_mute = 0x12c; // 8 x u8
    pub const delay_feedback = 0x11a;
    pub const delay_time = 0x11c; // u16
    pub const delay_params = 0x11e;
    pub const tempo = 0x1c0; // f32
    pub const reverb = 0x418; // f32 size, damp, predelay, diffusion
    pub const track_names = 0x428; // 8 x 21
    pub const track_volume = 0x4d0; // 8 x u8
    pub const midi_instrument = 0x4fd; // 16 x 16 bytes
    pub const midi_track_names = 0x603; // 8 x 8
    pub const midi_track_mute = 0x742; // 8 x u8
    pub const synth_part = 0x74c; // 3 x 64 bytes
    pub const name = 0x810; // 33 bytes
    pub const path = 0x831; // 222 bytes
};

pub const Project = struct {
    b: *[size]u8,

    pub const Error = error{ TooShort, BadMagic, UnknownVersion };

    pub fn init(bytes: []u8) Error!Project {
        const h = try header.Header.parse(bytes);
        if (!std.mem.eql(u8, &h.id, "MT")) return error.BadMagic;
        if (h.version != 17 and h.version != 18) return error.UnknownVersion;
        if (bytes.len < size) return error.TooShort;
        return .{ .b = bytes[0..size] };
    }
    pub fn tempo(p: Project) f32 {
        return @bitCast(std.mem.readInt(u32, p.b[Off.tempo..][0..4], .little));
    }
    pub fn setTempo(p: Project, bpm: f32) void {
        std.mem.writeInt(u32, p.b[Off.tempo..][0..4], @bitCast(std.math.clamp(bpm, 40, 800)), .little);
    }
    pub fn name(p: Project) []const u8 {
        return std.mem.sliceTo(p.b[Off.name..][0..33], 0);
    }
    pub fn trackName(p: Project, t: u4) []const u8 {
        const f = if (t < 8)
            p.b[Off.track_names + @as(usize, t) * 21 ..][0..21]
        else
            p.b[Off.midi_track_names + (@as(usize, t) - 8) * 8 ..][0..8];
        return std.mem.sliceTo(f, 0);
    }
    /// Pattern numbers in play order; the first 0 ends the song.
    pub fn song(p: Project) []const u8 {
        return std.mem.sliceTo(p.b[Off.playlist..][0..255], 0);
    }
    /// Call after any change.
    pub fn seal(p: Project) void {
        header.writeCrc(p.b);
    }
};
```

### `src/pattern.zig`

```zig
//! .mtp patterns. Reads v1..v6 (6- and 8-byte steps; 8, 12 or 16 tracks), writes v6.
const std = @import("std");
const header = @import("header.zig");

pub const tracks = 16;
pub const steps = 128;
pub const v6_size = 28 + tracks * (1 + steps * 8) + 4;
comptime {
    std.debug.assert(v6_size == 16432); // k16TracksPatternSize in mtSequencer.h
}

pub const Note = struct {
    pub const empty: i8 = -1;
    pub const fade: i8 = -2;
    pub const cut: i8 = -3;
    pub const off: i8 = -4;
};

pub const Fx = extern struct { type: u8 = 0, value: u8 = 0 };

/// Exactly the 8 bytes on disk.
pub const Step = extern struct {
    note: i8 = Note.empty,
    instrument: u8 = 0,
    fx: [2]Fx = .{ .{}, .{} },
    volume: i8 = -1, // -1 = use the instrument's volume
    micromove: i8 = -1, // -1 = none, 0..100 otherwise
    comptime {
        std.debug.assert(@sizeOf(Step) == 8);
    }
};

pub const Track = struct {
    last_step: u8 = 31, // stored zero-based: 31 = 32 steps
    step: [steps]Step = @splat(.{}),
};

pub const Pattern = struct {
    fw: [4]u8 = .{ 1, 1, 1, 255 },
    track: [tracks]Track = @splat(.{}),

    pub const Error = error{ TooShort, BadMagic, UnknownVersion, BadSize };

    pub fn parse(p: *Pattern, b: []const u8) Error!void {
        const h = try header.Header.parse(b);
        // KS is what the firmware writes; tracker-lib also accepts PM.
        if (!std.mem.eql(u8, &h.id, "KS") and !std.mem.eql(u8, &h.id, "PM")) return error.BadMagic;
        if (h.version == 0 or h.version > 6) return error.UnknownVersion;
        const step_size: usize = if (h.version >= 6) 8 else 6;
        const track_size = 1 + steps * step_size;
        if (b.len < 28 + 8 * track_size) return error.BadSize;
        const n = @min(tracks, (b.len - 28) / track_size); // a trailing CRC is < one track
        if (n != 8 and n != 12 and n != 16) return error.BadSize;
        p.* = .{ .fw = h.fw };
        for (p.track[0..n], 0..) |*t, ti| {
            const raw = b[28 + ti * track_size ..][0..track_size];
            t.last_step = @min(raw[0], steps - 1);
            for (&t.step, 0..) |*s, si| {
                const r = raw[1 + si * step_size ..][0..step_size];
                s.* = .{
                    .note = @bitCast(r[0]),
                    .instrument = r[1],
                    .fx = .{ .{ .type = r[2], .value = r[3] }, .{ .type = r[4], .value = r[5] } },
                };
                if (step_size == 8) {
                    s.volume = @bitCast(r[6]);
                    s.micromove = @bitCast(r[7]);
                }
            }
        }
    }

    pub fn write(p: *const Pattern, out: *[v6_size]u8) void {
        @memset(out, 0);
        const h: header.Header = .{ .id = "KS".*, .type = .pattern, .fw = p.fw, .version = 6, .size = v6_size };
        h.write(out[0..16]);
        for (&p.track, 0..) |*t, ti| {
            const raw = out[28 + ti * 1025 ..][0..1025];
            raw[0] = t.last_step;
            @memcpy(raw[1..], std.mem.sliceAsBytes(&t.step));
        }
        header.writeCrc(out);
    }
};

test "v6 round trip" {
    var a: Pattern = .{};
    a.track[0].step[4] = .{ .note = 60, .instrument = 3, .fx = .{ .{ .type = 15, .value = 65 }, .{} }, .volume = 90, .micromove = 12 };
    a.track[15].last_step = 127;
    a.track[15].step[127] = .{ .note = Note.off, .instrument = 64 };
    var buf: [v6_size]u8 = undefined;
    a.write(&buf);
    try std.testing.expectEqual(header.Crc.ok, header.checkCrc(&buf));
    var b: Pattern = undefined;
    try b.parse(&buf);
    var buf2: [v6_size]u8 = undefined;
    b.write(&buf2);
    try std.testing.expectEqualSlices(u8, &buf, &buf2);
}

test "a zeroed step is a real note, the default step is empty" {
    const zero = std.mem.zeroes(Step);
    try std.testing.expectEqual(@as(i8, 0), zero.note);
    try std.testing.expectEqual(Note.empty, (Step{}).note);
}

test "never crashes on garbage" {
    var prng = std.Random.DefaultPrng.init(1);
    var buf: [v6_size]u8 = undefined;
    var p: Pattern = undefined;
    for (0..2000) |_| {
        prng.random().bytes(&buf);
        buf[0..2].* = "KS".*;
        const len = prng.random().uintLessThan(usize, buf.len);
        p.parse(buf[0..len]) catch continue;
    }
}
```

### `src/instrument.zig`

```zig
//! .pti instruments: 16-byte header, 372-byte strInstrument, CRC-32, PCM at 392.
const std = @import("std");
const header = @import("header.zig");
const native = @import("builtin").cpu.arch.endian();

pub const pcm_offset = 392;

pub const PlayMode = enum(u8) { one_shot, forward_loop, backward_loop, ping_pong, slice, beat_slice, wavetable, granular, _ };

pub const Env = extern struct {
    amount: f32,
    delay: u16,
    attack: u16,
    hold: u16,
    decay: u16,
    sustain: f32,
    release: u16,
    loop: u8,
    enable: u8,
};

pub const Lfo = extern struct { shape: u8, speed: u8, wt_bend: u8, wt_sustain: u8, amount: f32 };
pub const EnvSlot = enum(u8) { amp, panning, cutoff, position, granular_position, finetune };

/// strInstrument as the ARM firmware lays it out. The firmware's `int16_t*`
/// is a u32 here: on a 64-bit host a real pointer would shift every field.
pub const Instrument = extern struct {
    is_active: u8,
    sample_type: u8 align(4),
    file_name: [32]u8,
    ram_address: u32 align(4), // meaningless in a file
    frames: u32,
    wt_window_size: u16,
    wt_windows: u32,
    name: [4]u8,
    play_mode: PlayMode,
    start: u16, // all points are 0..65535 fractions of the sample
    loop1: u16,
    loop2: u16,
    end: u16,
    wt_current_window: u32,
    env: [6]Env,
    lfo: [6]Lfo,
    cutoff: f32,
    resonance: f32,
    filter_type: u8,
    filter_enable: u8,
    tune: i8,
    finetune: i8,
    volume: u8,
    glide: u16,
    panning: i16,
    delay_send: u8,
    slice_play_thru: u8,
    slices: [48]u16,
    slice_count: u8,
    selected_slice: u8,
    grain_length: u16,
    grain_position: u16,
    grain_shape: u8,
    grain_type: u8,
    reverb_send: u8,
    overdrive: u8,
    bit_depth: u8,
    tune_resample: i8,

    // Offsets below were dumped from the firmware's own headers (section 8.1).
    comptime {
        std.debug.assert(@sizeOf(Instrument) == 372);
        for (.{
            .{ "sample_type", 4 },   .{ "ram_address", 40 },   .{ "wt_windows", 52 },
            .{ "name", 56 },         .{ "start", 62 },         .{ "wt_current_window", 72 },
            .{ "env", 76 },          .{ "lfo", 196 },          .{ "cutoff", 244 },
            .{ "volume", 256 },      .{ "glide", 258 },        .{ "slices", 264 },
            .{ "slice_count", 360 }, .{ "grain_length", 362 }, .{ "reverb_send", 368 },
        }) |f| std.debug.assert(@offsetOf(Instrument, f[0]) == f[1]);
    }

    /// The firmware's defaultInstrumentParams: one-shot, volume 50, centred, filter off.
    pub fn init(display_name: []const u8, frames: u32) Instrument {
        var i = std.mem.zeroes(Instrument);
        i.is_active = 1;
        const n = @min(display_name.len, 31);
        @memcpy(i.file_name[0..n], display_name[0..n]);
        i.frames = frames;
        i.wt_window_size = 2048;
        i.loop1 = 1;
        i.loop2 = 65534;
        i.end = 65535;
        for (&i.env, 0..) |*e, k| e.* = .{ .amount = 1, .delay = 0, .attack = if (k == 0) 10 else 3000, .hold = 0, .decay = 0, .sustain = 1, .release = 1000, .loop = 0, .enable = @intFromBool(k == 0) };
        for (&i.lfo) |*l| l.amount = 0.5;
        i.cutoff = 1;
        i.volume = 50;
        i.panning = 50;
        i.grain_length = 441;
        i.bit_depth = 16;
        return i;
    }

    /// The file does not keep a name in `name`; the UI name is `file_name`.
    pub fn displayName(i: *const Instrument) []const u8 {
        return std.mem.sliceTo(&i.file_name, 0);
    }
    pub fn prefersStreaming(i: *const Instrument) bool {
        return i.name[3] == 'S';
    }
};

pub const File = struct {
    head: header.Header,
    inst: Instrument,
    channels: u8,
    pcm: []align(1) const i16, // stereo is planar: all left, then all right

    pub const Error = error{ TooShort, BadMagic, UnknownVersion };

    pub fn parse(b: []const u8) Error!File {
        comptime std.debug.assert(native == .little);
        const h = try header.Header.parse(b);
        if (!std.mem.eql(u8, &h.id, "TI")) return error.BadMagic;
        if (h.version != 9) return error.UnknownVersion; // migrate older ones first
        if (b.len < 16 + 372) return error.TooShort;
        const inst = std.mem.bytesToValue(Instrument, b[16..][0..372]);
        const bytes = if (b.len > pcm_offset) b[pcm_offset..] else b[0..0];
        const pcm = std.mem.bytesAsSlice(i16, bytes[0 .. bytes.len & ~@as(usize, 1)]);
        // There is no channel field: the file is stereo when it holds twice the frames.
        const stereo = inst.frames > 0 and pcm.len >= @as(usize, inst.frames) * 2;
        return .{ .head = h, .inst = inst, .channels = if (stereo) 2 else 1, .pcm = pcm };
    }

    /// `right` is null for mono. Both slices must hold inst.frames samples.
    pub fn write(arena: std.mem.Allocator, inst: Instrument, left: []const i16, right: ?[]const i16) error{OutOfMemory}![]u8 {
        std.debug.assert(left.len == inst.frames and (right == null or right.?.len == left.len));
        const head = try arena.alloc(u8, pcm_offset);
        const h: header.Header = .{ .id = "TI".*, .type = .instrument, .fw = .{ 1, 1, 1, 255 }, .version = 9, .size = 372 };
        h.write(head[0..16]);
        @memcpy(head[16..][0..372], std.mem.asBytes(&inst));
        header.writeCrc(head); // covers the metadata only, not the PCM
        return std.mem.concat(arena, u8, &.{ head, std.mem.sliceAsBytes(left), if (right) |r| std.mem.sliceAsBytes(r) else &.{} });
    }

    pub fn channel(f: File, ch: u1) []align(1) const i16 {
        const n: usize = @min(f.inst.frames, f.pcm.len);
        if (ch == 0 or f.channels == 1) return f.pcm[0..n];
        return f.pcm[n..][0..n];
    }
};

test "planar stereo round trip" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const b = try File.write(arena.allocator(), .init("Tone", 2), &.{ 1, 2 }, &.{ -1, -2 });
    try std.testing.expectEqual(@as(usize, pcm_offset + 8), b.len);
    const f = try File.parse(b);
    try std.testing.expectEqual(@as(u8, 2), f.channels);
    try std.testing.expectEqualStrings("Tone", f.inst.displayName());
    try std.testing.expectEqual(@as(i16, 2), f.channel(0)[1]);
    try std.testing.expectEqual(@as(i16, -2), f.channel(1)[1]);
}
```

### `src/clock.zig`

```zig
//! The firmware's internal sequencer clock (core/source/internalTickClock.h):
//! 576 ticks per step, 4 steps per beat, driven once per 128-frame block.
const std = @import("std");

pub const ticks_per_step = 576; // 48 microsteps x 12 nanosteps
pub const steps_per_beat = 4;

pub const TickClock = struct {
    acc: i64 = 0, // microseconds in Q38.26
    const one: f64 = 1 << 26;

    /// Swing 25..75, 50 = straight. The factor alternates between steps.
    pub fn periodUs(tempo: f64, swing: f64, odd_step: bool) f64 {
        const corr = if (swing == 50) 100 else if (odd_step) (100 - swing) + 50 else swing + 50;
        return 3125.0 * corr / tempo / 12.0;
    }

    /// Calls onTick(ctx, frame) for each tick in the block. `frame` is where in
    /// the block the tick falls; the firmware itself quantises audio events to the
    /// block and uses the offset for MIDI clock only.
    pub fn advance(c: *TickClock, frames: u32, rate: u32, period_us: f64, ctx: anytype, comptime onTick: fn (@TypeOf(ctx), u32) void) void {
        const block: i64 = @intFromFloat(@as(f64, @floatFromInt(frames)) / @as(f64, @floatFromInt(rate)) * 1e6 * one);
        const period: i64 = @max(1, @as(i64, @intFromFloat(period_us * one)));
        c.acc += block;
        while (c.acc >= period) {
            c.acc -= period;
            const from_start: f64 = @floatFromInt(@max(0, block - c.acc));
            const f = from_start / @as(f64, @floatFromInt(block)) * @as(f64, @floatFromInt(frames));
            onTick(ctx, @min(frames - 1, @as(u32, @intFromFloat(f))));
        }
    }
};

test "one minute at 130 BPM gives 130 * 4 * 576 ticks" {
    const Count = struct {
        n: u32 = 0,
        fn hit(s: *@This(), _: u32) void {
            s.n += 1;
        }
    };
    var c: TickClock = .{};
    var count: Count = .{};
    const blocks = 60 * 44100 / 128;
    for (0..blocks) |_| c.advance(128, 44100, TickClock.periodUs(130, 50, false), &count, Count.hit);
    const expect: f64 = 130.0 * 4 * 576 * (blocks * 128.0 / 44100.0) / 60.0;
    try std.testing.expect(@abs(@as(f64, @floatFromInt(count.n)) - expect) <= 1);
}
```

### `src/usb.zig`

```zig
//! What the device looks like on USB.
const std = @import("std");

pub const vid = 0x16d0;
pub const pid_plus = 0x1119;
pub const pid_mini = 0x1118;
pub const sample_rate = 44100;
pub const block = 128;

/// 28 channels in 14 stereo pairs. The order comes from UsbOutputStream::AudioSource
/// and AudioOutput.cpp: master first, then the sources in enum order.
pub const Pair = enum(u8) {
    master,
    track1,
    track2,
    track3,
    track4,
    track5,
    track6,
    track7,
    track8,
    reverb,
    delay,
    synth1,
    synth2,
    synth3,

    pub fn left(p: Pair) u8 {
        return @backingInt(p) * 2;
    }
};

/// Splits interleaved i16 frames into per-pair planar f32.
pub fn deinterleave(in: []const i16, channels: usize, p: Pair, l: []f32, r: []f32) void {
    for (l, r, 0..) |*a, *b, i| {
        a.* = @as(f32, @floatFromInt(in[i * channels + p.left()])) / 32768;
        b.* = @as(f32, @floatFromInt(in[i * channels + p.left() + 1])) / 32768;
    }
}

test "channel map" {
    try std.testing.expectEqual(@as(usize, 14), @typeInfo(Pair).@"enum".field_names.len);
    try std.testing.expectEqual(@as(u8, 2), Pair.track1.left());
    try std.testing.expectEqual(@as(u8, 18), Pair.reverb.left());
    try std.testing.expectEqual(@as(u8, 26), Pair.synth3.left());
}
```

### `src/console.zig`

```zig
//! The development console of an ENABLE_DEV_CONSOLE build (USB CDC-ACM).
//! This file is the protocol only; the serial port belongs to the caller.
const std = @import("std");

pub const Fault = struct { pc: u32 = 0, lr: u32 = 0, cfsr: u32 = 0, hfsr: u32 = 0, mmfar: u32 = 0, bfar: u32 = 0, build: []const u8 = "" };

pub const Line = union(enum) {
    log: []const u8, // anything that does not start with '@'
    ping: struct { product: []const u8, build: []const u8 },
    ok: []const u8,
    err: []const u8,
    fault: Fault,
    fault_stack: []const u8, // hex return addresses, newest first, some stale
    unknown: []const u8,
};

/// `raw` is one line without its newline. The result points into it.
pub fn parse(raw: []const u8) Line {
    const line = std.mem.trimEnd(u8, raw, "\r");
    if (line.len == 0 or line[0] != '@') return .{ .log = line };
    const s = line[1..];
    if (rest(s, "tracker-dev ")) |r| {
        const sp = std.mem.findScalar(u8, r, ' ') orelse r.len;
        return .{ .ping = .{ .product = r[0..sp], .build = std.mem.trim(u8, r[sp..], " ") } };
    }
    if (rest(s, "ok ")) |r| return .{ .ok = r };
    if (rest(s, "err ")) |r| return .{ .err = r };
    if (rest(s, "fault stack")) |r| return .{ .fault_stack = std.mem.trim(u8, r, " ") };
    if (rest(s, "fault ")) |r| {
        var f: Fault = .{};
        var it = std.mem.tokenizeAny(u8, r, " ,");
        while (it.next()) |tok| {
            const eq = std.mem.findScalar(u8, tok, '=') orelse continue;
            const val = tok[eq + 1 ..];
            if (std.mem.eql(u8, tok[0..eq], "build")) f.build = val;
            inline for (.{ "pc", "lr", "cfsr", "hfsr", "mmfar", "bfar" }) |n| {
                if (std.mem.eql(u8, tok[0..eq], n)) @field(f, n) = std.fmt.parseInt(u32, val, 16) catch 0;
            }
        }
        return .{ .fault = f };
    }
    return .{ .unknown = s };
}

fn rest(s: []const u8, prefix: []const u8) ?[]const u8 {
    return if (std.mem.startsWith(u8, s, prefix)) s[prefix.len..] else null;
}

/// The firmware refuses names with these characters; its own file list also wants
/// 15 to 31 characters that start with the product name and end in .ptf.
pub fn validFirmwareName(name: []const u8, product: []const u8) bool {
    return name.len >= 15 and name.len <= 31 and std.mem.startsWith(u8, name, product) and
        std.mem.endsWith(u8, name, ".ptf") and std.mem.findAny(u8, name, "/\\: ") == null;
}

test parse {
    try std.testing.expectEqualStrings("plus", parse("@tracker-dev plus my-build-7\r").ping.product);
    try std.testing.expectEqualStrings("storage on", parse("@ok storage on").ok);
    try std.testing.expectEqualStrings("hello", parse("hello").log);
    const f = parse("@fault pc=60031234 lr=60035679 xpsr=21000000 cfsr=00000400 hfsr=40000000 mmfar=0 bfar=0 sp=2004ff00 handler=3 build=b7").fault;
    try std.testing.expectEqual(@as(u32, 0x60031234), f.pc);
    try std.testing.expectEqualStrings("b7", f.build);
    try std.testing.expect(validFirmwareName("TrackerPlus_b7.ptf", "TrackerPlus"));
    try std.testing.expect(!validFirmwareName("Tracker Plus.ptf", "Tracker"));
}
```

### `src/ptfx.zig`

```zig
//! .ptfx Sample Editor plugin ABI, version 1 (editor-fx-sdk/tracker_plugin.h).
const std = @import("std");

pub const magic: u32 = 0x58465450; // "PTFX"

pub const Flags = packed struct(u16) {
    generator: bool = false,
    stereo: bool = false,
    wavetable: bool = false,
    convert_to_mono: bool = false,
    imx_only: bool = false, // needs Cortex-M7 or more than 32 KB of code
    _: u11 = 0,
};

pub const Param = extern struct {
    label: [8]u8 = @splat(0),
    min: f32 = 0,
    max: f32 = 1,
    default: f32 = 0,
    step: f32 = 0.01,
    unit: [6]u8 = @splat(0),
    kind: u8 = 'f', // f float, d int, l list, w file, s save file, t text
    pad: u8 = 0,

    pub fn float(comptime label: []const u8, min: f32, max: f32, default: f32, step: f32, comptime unit: []const u8) Param {
        return .{ .label = pad0(8, label), .min = min, .max = max, .default = default, .step = step, .unit = pad0(6, unit) };
    }
};

pub const Header = extern struct {
    magic: u32 = magic,
    version: u16 = 1,
    flags: Flags = .{},
    name: [32]u8 = @splat(0),
    author: [16]u8 = @splat(0),
    num_params: u8 = 0,
    reserved: [3]u8 = @splat(0),
    scratch_size: u32 = 0,
    code_offset: u32 = @sizeOf(Header),
    code_size: u32 = 0,
    bss_size: u32 = 0,
    init_offset: u32 = 0, // these three have no Thumb bit; the loader adds it
    set_param_offset: u32 = 0,
    process_offset: u32 = 0,
    params: [12]Param = @splat(.{ .max = 0, .step = 0, .kind = 0 }),
    comptime {
        std.debug.assert(@sizeOf(Param) == 32 and @sizeOf(Header) == 472);
    }
};

/// What a plugin says about itself. It lives in the ELF section `.ptfx_meta`,
/// which the packer reads and the device never sees.
pub const Meta = extern struct {
    name: [32]u8,
    author: [16]u8,
    flags: Flags,
    num_params: u16,
    scratch_size: u32,
    params: [12]Param,

    pub fn init(comptime name: []const u8, comptime author: []const u8, flags: Flags, scratch: u32, comptime params: []const Param) Meta {
        var m: Meta = .{ .name = pad0(32, name), .author = pad0(16, author), .flags = flags, .num_params = params.len, .scratch_size = scratch, .params = @splat(.{ .max = 0, .step = 0, .kind = 0 }) };
        for (params, 0..) |p, i| m.params[i] = p;
        return m;
    }
};

pub const HostApi = extern struct {
    sample_rate: u32,
    sinf: *const fn (f32) callconv(.c) f32,
    cosf: *const fn (f32) callconv(.c) f32,
    tanf: *const fn (f32) callconv(.c) f32,
    tanhf: *const fn (f32) callconv(.c) f32,
    powf: *const fn (f32, f32) callconv(.c) f32,
    expf: *const fn (f32) callconv(.c) f32,
    sqrtf: *const fn (f32) callconv(.c) f32,
    logf: *const fn (f32) callconv(.c) f32,
    log10f: *const fn (f32) callconv(.c) f32,
    fminf: *const fn (f32, f32) callconv(.c) f32,
    fmaxf: *const fn (f32, f32) callconv(.c) f32,
    fabsf: *const fn (f32) callconv(.c) f32,
    memcpy: *const fn (*anyopaque, *const anyopaque, usize) callconv(.c) *anyopaque,
    memset: *const fn (*anyopaque, c_int, usize) callconv(.c) *anyopaque,
    rand: *const fn () callconv(.c) c_int,
    set_extra_samples: *const fn (u32, u32) callconv(.c) void,
    read_file: *const fn ([*:0]const u8, *anyopaque, u32) callconv(.c) i32,
    write_file: *const fn ([*:0]const u8, *const anyopaque, u32) callconv(.c) i32,
    get_secondary_sample: *const fn (*u32, *u8) callconv(.c) ?[*]const i16,
    get_selected_file_path: *const fn (u8) callconv(.c) ?[*:0]const u8,
    get_text_param: *const fn (u8) callconv(.c) ?[*:0]const u8,
};

/// `in` is null for generators and for prepended or appended regions.
pub const In = ?[*]const ?[*]const i16;
pub const Out = [*]const ?[*]i16;

pub fn pad0(comptime n: usize, comptime s: []const u8) [n]u8 {
    if (s.len >= n) @compileError("too long, needs room for a NUL: " ++ s);
    var r: [n]u8 = @splat(0);
    @memcpy(r[0..s.len], s);
    return r;
}
```

### `src/psyn.zig`

```zig
//! .psyn synth plugin ABI, version 1 (synth-plugin-sdk/include/psyn/psyn_plugin.h).
//! The same declarations serve a plugin (thumb) and a host (your DAW, 64-bit).
const std = @import("std");

pub const magic: u32 = 0x4E595350; // "PSYN"

pub const Flags = packed struct(u16) {
    sample_slots: bool = false,
    idle_sleep: bool = false,
    voice_tick_idle: bool = false, // PluginApi.voice_tick_idle may be read
    randomize_patch: bool = false, // PluginApi.randomize_patch may be read
    _: u12 = 0,
};

pub const Header = extern struct {
    magic: u32 = magic,
    api_version: u16 = 1,
    flags: Flags = .{},
    type_id_wave: u16 = 0,
    type_id_tracker: u16 = 0, // 0 = the device picks one from 100 up, by name order
    code_name: [8]u8 = @splat(0),
    display_name: [24]u8 = @splat(0),
    patch_folder: [16]u8 = @splat(0),
    default_voices: u8 = 8,
    max_voices: u8 = 8,
    output_channels: u8 = 2,
    renders_aux_sends: u8 = 0,
    code_size: u32 = 0,
    rodata_size: u32 = 0,
    data_size: u32 = 0,
    bss_size: u32 = 0,
    entry_offset: u32 = 0, // Thumb bit set
    init_array_offset: u32 = 0,
    init_array_count: u32 = 0,
    reloc_count: u32 = 0, // in u32 words, not in relocations
    reserved: [8]u32 = @splat(0),
    comptime {
        std.debug.assert(@sizeOf(Header) == 128);
    }
};

pub const Meta = extern struct {
    code_name: [8]u8,
    display_name: [24]u8,
    patch_folder: [16]u8,
    voices: u8 = 8,
    output_channels: u8 = 2,
    flags: Flags = .{},
};

pub const Reloc = enum(u2) { abs32 = 0, movw = 1, movt = 2, _ };

pub const MidiType = enum(u8) { clock, start, stop, cont, note_on, note_off, cc, program, pitch_bend, poly_at, channel_at, _ };
pub const MidiEvent = extern struct { type: MidiType, channel: u8 = 0, data1: u8 = 0, data2: u8 = 0, pitch_bend: i16 = 0, reserved: u16 = 0 };
pub const VoiceContext = extern struct { tempo: f32 = 130, pitchbend_range: f32 = 2 };
pub const SampleData = extern struct { data: ?[*]const i16, size: u32, channels: u8, ready: u8, wave_size: u16, sample_rate: u32 };

pub const ParamDesc = extern struct {
    name: [*:0]const u8,
    default: f32,
    min: f32,
    max: f32,
    has_default: u8 = 1,
    curve: u8 = 0, // linear, exponential, steep exponential, power
    macro_op: u8 = 0, // add, multiply
    is_enum: u8 = 0,
    midi_cc: u8 = 0xff,
    invalidates_metadata: u8 = 0,
    reserved: u16 = 0,
};
pub const LayoutElement = extern struct {
    type: enum(u8) { empty, param, sample_slot },
    reserved: u8 = 0,
    id: i16,
};
pub const MacroMod = extern struct { param_id: i16, reserved: u16 = 0, amount: f32 };
pub const MacroDesc = extern struct { name: [*:0]const u8, bipolar: u8, modifier_count: u8, reserved: u16 = 0, modifiers: [8]MacroMod };
pub const SampleSlotDesc = extern struct { name: [*:0]const u8, default_path: ?[*:0]const u8, type: u8, section: u8, subsection: u8, reserved: u8 = 0 };

pub const HostPatch = opaque {};
pub const MetaBuilder = opaque {};
pub const Voice = opaque {};
pub const Path = [*:0]const u8;

pub const HostApi = extern struct {
    api_version: u32 = 1,
    sample_rate: f32,
    block_size: u32,
    slot_alloc: *const fn (usize, usize) callconv(.c) ?*anyopaque,
    slot_free: *const fn (?*anyopaque) callconv(.c) void,
    patch_get_param_value: *const fn (*const HostPatch, c_int, *f32) callconv(.c) bool,
    patch_get_param_final_value: *const fn (*const HostPatch, c_int, *f32) callconv(.c) bool,
    patch_set_param_value: *const fn (*HostPatch, c_int, bool, f32, c_int) callconv(.c) void,
    patch_get_sample: *const fn (*const HostPatch, c_int, *SampleData) callconv(.c) bool,
    meta_set_info: *const fn (*MetaBuilder, c_int, bool, bool, c_int) callconv(.c) void,
    meta_set_param_count: *const fn (*MetaBuilder, c_int) callconv(.c) void,
    meta_set_param: *const fn (*MetaBuilder, c_int, *const ParamDesc) callconv(.c) void,
    meta_add_sample_slot: *const fn (*MetaBuilder, *const SampleSlotDesc) callconv(.c) void,
    meta_add_flat_section: *const fn (*MetaBuilder, Path, Path, [*]const LayoutElement, c_int) callconv(.c) void,
    meta_add_33_section: *const fn (*MetaBuilder, Path, Path, [*]const LayoutElement, c_int) callconv(.c) c_int,
    meta_add_33_subsection: *const fn (*MetaBuilder, c_int, Path, [*]const LayoutElement, c_int) callconv(.c) void,
    meta_set_default_macro: *const fn (*MetaBuilder, c_int, *const MacroDesc) callconv(.c) void,
    read_file: *const fn (Path, *anyopaque, u32) callconv(.c) i32,
    write_file: *const fn (Path, *const anyopaque, u32) callconv(.c) i32,
    load_wav_file: *const fn (Path, *?[*]i16, *u32, *u8, *u32) callconv(.c) bool,
    free_wav_file: *const fn (?[*]i16) callconv(.c) void,
};

pub const PluginApi = extern struct {
    create_metadata: ?*const fn (?*const HostPatch, *MetaBuilder) callconv(.c) void = null,
    format_param: ?*const fn (?*const HostPatch, c_int, f32, [*]u8, c_int) callconv(.c) c_int = null,
    create_voice: ?*const fn (c_int) callconv(.c) ?*Voice = null,
    destroy_voice: ?*const fn (*Voice) callconv(.c) void = null,
    voice_set_patch: ?*const fn (*Voice, *HostPatch) callconv(.c) void = null,
    voice_on_midi_event: ?*const fn (*Voice, *const VoiceContext, *const MidiEvent) callconv(.c) void = null,
    voice_on_param_change: ?*const fn (*Voice, c_int, bool, f32) callconv(.c) void = null,
    /// Adds block_size frames to left/right; it does not overwrite them.
    voice_render_audio: ?*const fn (*Voice, *const VoiceContext, [*]f32, [*]f32, ?[*]const [*]f32, c_int) callconv(.c) void = null,
    voice_render_post_process: ?*const fn (*Voice, *const VoiceContext, [*]f32, [*]f32) callconv(.c) void = null,
    voice_render_graph: ?*const fn (*Voice, [*]f32, c_int) callconv(.c) void = null,
    voice_is_active: ?*const fn (*Voice) callconv(.c) bool = null,
    voice_handles_note: ?*const fn (*Voice, u8) callconv(.c) bool = null,
    voice_handles_any_note: ?*const fn (*Voice) callconv(.c) bool = null,
    voice_get_last_note: ?*const fn (*Voice) callconv(.c) c_int = null,
    voice_get_current_velocity: ?*const fn (*Voice, *f32) callconv(.c) bool = null,
    voice_clear_previous_notes: ?*const fn (*Voice) callconv(.c) void = null,
    voice_reset: ?*const fn (*Voice) callconv(.c) void = null,
    voice_tick_idle: ?*const fn (*Voice, *const VoiceContext) callconv(.c) void = null, // only with Flags.voice_tick_idle
    randomize_patch: ?*const fn (*HostPatch, u32) callconv(.c) void = null, // only with Flags.randomize_patch
};

pub const EntryFn = *const fn (*const HostApi) callconv(.c) ?*const PluginApi;
```

### `src/pack.zig`

```zig
//! Turns a linked ARM ELF into a .ptfx or .psyn file. Replaces ptfx_builder.py,
//! psyn_builder.py, nm and objcopy. Link with --emit-relocs and the matching script.
const std = @import("std");
const ptfx = @import("ptfx.zig");
const psyn = @import("psyn.zig");

const Section = struct { name: []const u8, type: u32, flags: u32, addr: u32, data: []const u8, size: u32, link: u32, info: u32 };
const Symbol = struct { name: []const u8, value: u32, shndx: u16 };

const sht_progbits = 1;
const sht_symtab = 2;
const sht_rel = 9;
const shf_alloc = 2;

pub const Error = error{ NotArmElf, Truncated, TooManySections, NoSymbolTable, MissingSymbol, MissingMeta, AbsoluteRelocation, UnsupportedRelocation, OutOfMemory, BadLayout };

fn rd(comptime T: type, b: []const u8, off: usize) Error!T {
    if (off > b.len or b.len - off < @sizeOf(T)) return error.Truncated;
    return std.mem.readInt(T, b[off..][0..@sizeOf(T)], .little);
}
fn cut(b: []const u8, off: usize, len: usize) Error![]const u8 {
    if (off > b.len or b.len - off < len) return error.Truncated;
    return b[off..][0..len];
}
fn str(tab: []const u8, off: usize) Error![]const u8 {
    if (off >= tab.len) return error.Truncated;
    return std.mem.sliceTo(tab[off..], 0);
}

pub const Elf = struct {
    sections: []Section,
    symbols: []Symbol,

    pub fn parse(arena: std.mem.Allocator, b: []const u8) Error!Elf {
        if (b.len < 52 or !std.mem.eql(u8, b[0..6], "\x7fELF\x01\x01") or try rd(u16, b, 18) != 40) return error.NotArmElf;
        const shoff = try rd(u32, b, 32);
        const n = try rd(u16, b, 48);
        const secs = try arena.alloc(Section, n);
        const names = blk: {
            const h = shoff + @as(usize, try rd(u16, b, 50)) * 40;
            break :blk try cut(b, try rd(u32, b, h + 16), try rd(u32, b, h + 20));
        };
        for (secs, 0..) |*s, i| {
            const h = shoff + i * 40;
            const ty = try rd(u32, b, h + 4);
            const size = try rd(u32, b, h + 20);
            s.* = .{
                .name = try str(names, try rd(u32, b, h)),
                .type = ty,
                .flags = try rd(u32, b, h + 8),
                .addr = try rd(u32, b, h + 12),
                .data = if (ty == 8 or ty == 0) &.{} else try cut(b, try rd(u32, b, h + 16), size), // 8 = NOBITS
                .size = size,
                .link = try rd(u32, b, h + 24),
                .info = try rd(u32, b, h + 28),
            };
        }
        const symtab = for (secs) |s| {
            if (s.type == sht_symtab) break s;
        } else return error.NoSymbolTable;
        if (symtab.link >= n) return error.Truncated;
        const syms = try arena.alloc(Symbol, symtab.size / 16);
        for (syms, 0..) |*s, i| s.* = .{
            .name = try str(secs[symtab.link].data, try rd(u32, symtab.data, i * 16)),
            .value = try rd(u32, symtab.data, i * 16 + 4),
            .shndx = try rd(u16, symtab.data, i * 16 + 14),
        };
        return .{ .sections = secs, .symbols = syms };
    }
    fn section(e: Elf, name: []const u8) ?Section {
        for (e.sections) |s| if (std.mem.eql(u8, s.name, name)) return s;
        return null;
    }
    fn symbol(e: Elf, name: []const u8) Error!u32 {
        for (e.symbols) |s| if (std.mem.eql(u8, s.name, name)) return s.value;
        std.log.err("the ELF has no symbol {s}", .{name});
        return error.MissingSymbol;
    }
    fn end(e: Elf, name: []const u8) u32 {
        return if (e.section(name)) |s| std.mem.alignForward(u32, s.addr + s.size, 8) else 0;
    }
    fn inImage(s: Section) bool {
        return s.flags & shf_alloc != 0 and s.size > 0 and !std.mem.endsWith(u8, s.name, "_meta");
    }
    fn image(e: Elf, arena: std.mem.Allocator, len: u32) Error![]u8 {
        const out = try arena.alloc(u8, len);
        @memset(out, 0);
        for (e.sections) |s| if (inImage(s) and s.data.len > 0) {
            if (s.addr > len or len - s.addr < s.size) return error.BadLayout;
            @memcpy(out[s.addr..][0..s.size], s.data);
        };
        return out;
    }
};

const Relocation = enum(u8) {
    none = 0,
    abs32 = 2,
    rel32 = 3,
    thm_call = 10,
    base_prel = 25,
    thm_jump24 = 30,
    target1 = 38,
    v4bx = 40,
    prel31 = 42,
    movw_abs = 47,
    movt_abs = 48,
    movw_prel = 49,
    movt_prel = 50,
    thm_jump19 = 51,
    _,
};

pub fn pack(arena: std.mem.Allocator, elf_bytes: []const u8) Error![]u8 {
    const e = try Elf.parse(arena, elf_bytes);
    if (e.section(".psyn_meta")) |m| return packPsyn(arena, e, m.data);
    if (e.section(".ptfx_meta")) |m| return packPtfx(arena, e, m.data);
    return error.MissingMeta;
}

fn packPtfx(arena: std.mem.Allocator, e: Elf, meta_bytes: []const u8) Error![]u8 {
    if (meta_bytes.len < @sizeOf(ptfx.Meta)) return error.MissingMeta;
    const m = std.mem.bytesToValue(ptfx.Meta, meta_bytes[0..@sizeOf(ptfx.Meta)]);
    // The loader applies no relocations, so an absolute address in the code
    // would crash the device. Refuse it here.
    var it: RelocIterator = .{ .elf = e };
    while (try it.next()) |r| switch (r.type) {
        .abs32, .target1, .movw_abs, .movt_abs => {
            std.log.err("absolute relocation at 0x{x} to {s}: .ptfx code must be position-independent", .{ r.offset, r.symbol.name });
            return error.AbsoluteRelocation;
        },
        else => {},
    };
    const data_end = @max(e.end(".text"), e.end(".data"));
    var flags = m.flags;
    if (data_end > 32 * 1024) flags.imx_only = true;
    const h: ptfx.Header = .{
        .flags = flags,
        .name = m.name,
        .author = m.author,
        .num_params = @intCast(m.num_params),
        .scratch_size = m.scratch_size,
        .code_size = data_end,
        .bss_size = @max(data_end, e.end(".bss")) - data_end,
        .init_offset = try e.symbol("plugin_init") & ~@as(u32, 1),
        .set_param_offset = try e.symbol("plugin_set_param") & ~@as(u32, 1),
        .process_offset = try e.symbol("plugin_process_block") & ~@as(u32, 1),
        .params = m.params,
    };
    return std.mem.concat(arena, u8, &.{ std.mem.asBytes(&h), try e.image(arena, data_end) });
}

fn packPsyn(arena: std.mem.Allocator, e: Elf, meta_bytes: []const u8) Error![]u8 {
    if (meta_bytes.len < @sizeOf(psyn.Meta)) return error.MissingMeta;
    const m = std.mem.bytesToValue(psyn.Meta, meta_bytes[0..@sizeOf(psyn.Meta)]);
    const code = e.end(".text");
    const ro = @max(code, e.end(".rodata"));
    const data = @max(ro, @max(e.end(".init_array"), e.end(".data")));
    const image = try e.image(arena, data);

    var words: std.ArrayList(u32) = .empty;
    var it: RelocIterator = .{ .elf = e };
    while (try it.next()) |r| {
        const tag: psyn.Reloc = switch (r.type) {
            .none, .rel32, .prel31, .v4bx, .thm_call, .thm_jump24, .thm_jump19, .base_prel, .movw_prel, .movt_prel => continue,
            .abs32, .target1 => .abs32,
            .movw_abs => .movw,
            .movt_abs => .movt,
            else => {
                std.log.err("relocation type {d} at 0x{x} is not supported", .{ @backingInt(r.type), r.offset });
                return error.UnsupportedRelocation;
            },
        };
        if (r.symbol.shndx == 0) continue; // weak undefined: stays null
        try words.append(arena, @as(u32, @backingInt(tag)) << 30 | r.offset);
        if (tag == .abs32) continue; // the image already holds the target, linked at 0
        // MOVW and MOVT carry the whole 32-bit target in a second word.
        const imm = try movImm16(image, r.offset);
        const target = if (tag == .movw) (r.symbol.value & 0xffff0000) | imm else r.symbol.value;
        try words.append(arena, target);
    }
    const init_array = e.section(".init_array");
    const h: psyn.Header = .{
        .flags = m.flags,
        .code_name = m.code_name,
        .display_name = m.display_name,
        .patch_folder = m.patch_folder,
        .default_voices = m.voices,
        .max_voices = m.voices,
        .output_channels = m.output_channels,
        .code_size = code,
        .rodata_size = ro - code,
        .data_size = data - ro,
        .bss_size = @max(data, e.end(".bss")) - data,
        .entry_offset = try e.symbol("psyn_plugin_entry") | 1,
        .init_array_offset = if (init_array) |s| if (s.size > 0) s.addr else 0 else 0,
        .init_array_count = if (init_array) |s| s.size / 4 else 0,
        .reloc_count = @intCast(words.items.len),
    };
    return std.mem.concat(arena, u8, &.{ std.mem.asBytes(&h), image, std.mem.sliceAsBytes(words.items) });
}

const RelocIterator = struct {
    elf: Elf,
    sec: usize = 0,
    i: usize = 0,
    const Item = struct { type: Relocation, offset: u32, symbol: Symbol };

    fn next(it: *RelocIterator) Error!?Item {
        while (it.sec < it.elf.sections.len) {
            const s = it.elf.sections[it.sec];
            const used = s.type == sht_rel and s.info < it.elf.sections.len and Elf.inImage(it.elf.sections[s.info]);
            if (!used or it.i >= s.size / 8) {
                it.sec += 1;
                it.i = 0;
                continue;
            }
            const off = try rd(u32, s.data, it.i * 8);
            const info = try rd(u32, s.data, it.i * 8 + 4);
            it.i += 1;
            if (info >> 8 >= it.elf.symbols.len) return error.Truncated;
            return .{ .type = @fromBackingInt(@intCast(info & 0xff)), .offset = off, .symbol = it.elf.symbols[info >> 8] };
        }
        return null;
    }
};

/// The 16-bit immediate of a Thumb-2 MOVW/MOVT: imm4:i:imm3:imm8.
fn movImm16(image: []const u8, off: u32) Error!u32 {
    const hi: u32 = try rd(u16, image, off);
    const lo: u32 = try rd(u16, image, off + 2);
    return (hi & 0xf) << 12 | (hi >> 10 & 1) << 11 | (lo >> 12 & 7) << 8 | (lo & 0xff);
}

test "garbage is refused, not crashed on" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    var prng = std.Random.DefaultPrng.init(7);
    var b: [512]u8 = undefined;
    for (0..500) |_| {
        prng.random().bytes(&b);
        b[0..6].* = "\x7fELF\x01\x01".*;
        std.mem.writeInt(u16, b[18..20], 40, .little);
        try std.testing.expect(std.meta.isError(pack(arena.allocator(), &b)));
        _ = arena.reset(.retain_capacity);
    }
}
```

### `src/host.zig`

```zig
//! Runs a synth engine built from .psyn SDK sources natively, inside the DAW.
//! It cannot load .psyn files: those hold Cortex-M7 machine code.
const std = @import("std");
const psyn = @import("psyn.zig");

pub const max_block = 128;

/// Stands behind the opaque host_patch pointer.
pub const Patch = struct {
    count: usize = 0,
    names: [64][*:0]const u8 = undefined,
    desc: [64]psyn.ParamDesc = undefined,
    value: [64]f32 = @splat(0),
    /// Filled from macros or automation; added to `value` on the way out.
    mod: [64]f32 = @splat(0),

    fn from(p: *const psyn.HostPatch) *const Patch {
        return @ptrCast(@alignCast(p));
    }
    pub fn handle(p: *Patch) *psyn.HostPatch {
        return @ptrCast(p);
    }
};

/// The API passes no context to slot_alloc, so the allocator has to be global.
/// Each block carries its length and offset in a header, for slot_free.
var gpa: std.mem.Allocator = undefined;
const Slot = extern struct { len: usize, offset: usize };

fn slotAlloc(size: usize, alignment: usize) callconv(.c) ?*anyopaque {
    const a = @max(alignment, @alignOf(Slot));
    const total = size + @sizeOf(Slot) + a;
    const raw = gpa.alignedAlloc(u8, .of(Slot), total) catch return null;
    const base = @intFromPtr(raw.ptr);
    const user = std.mem.alignForward(usize, base + @sizeOf(Slot), a);
    const s: *Slot = @ptrFromInt(user - @sizeOf(Slot));
    s.* = .{ .len = total, .offset = user - base };
    return @ptrFromInt(user);
}
fn slotFree(p: ?*anyopaque) callconv(.c) void {
    const user = @intFromPtr(p orelse return);
    const s: *const Slot = @ptrFromInt(user - @sizeOf(Slot));
    const raw: [*]align(@alignOf(Slot)) u8 = @ptrFromInt(user - s.offset);
    gpa.free(raw[0..s.len]);
}
fn getValue(hp: *const psyn.HostPatch, id: c_int, out: *f32) callconv(.c) bool {
    const p = Patch.from(hp);
    if (id < 0 or id >= p.count) return false;
    out.* = p.value[@intCast(id)];
    return true;
}
fn getFinal(hp: *const psyn.HostPatch, id: c_int, out: *f32) callconv(.c) bool {
    const p = Patch.from(hp);
    if (id < 0 or id >= p.count) return false;
    const i: usize = @intCast(id);
    out.* = std.math.clamp(p.value[i] + p.mod[i], p.desc[i].min, p.desc[i].max);
    return true;
}
fn setValue(hp: *psyn.HostPatch, id: c_int, has: bool, v: f32, _: c_int) callconv(.c) void {
    const p: *Patch = @ptrCast(@alignCast(hp));
    if (id < 0 or id >= p.count) return;
    const i: usize = @intCast(id);
    p.value[i] = if (has) std.math.clamp(v, p.desc[i].min, p.desc[i].max) else p.desc[i].default;
}
fn getSample(_: *const psyn.HostPatch, _: c_int, _: *psyn.SampleData) callconv(.c) bool {
    return false;
}
fn setInfo(_: *psyn.MetaBuilder, _: c_int, _: bool, _: bool, _: c_int) callconv(.c) void {}
fn setCount(m: *psyn.MetaBuilder, n: c_int) callconv(.c) void {
    const p: *Patch = @ptrCast(@alignCast(m));
    p.count = @intCast(std.math.clamp(n, 0, 64));
}
fn setParam(m: *psyn.MetaBuilder, id: c_int, d: *const psyn.ParamDesc) callconv(.c) void {
    const p: *Patch = @ptrCast(@alignCast(m));
    if (id < 0 or id >= p.count) return;
    const i: usize = @intCast(id);
    p.desc[i] = d.*;
    p.names[i] = d.name;
    p.value[i] = d.default;
}
fn addSlot(_: *psyn.MetaBuilder, _: *const psyn.SampleSlotDesc) callconv(.c) void {}
fn addFlat(_: *psyn.MetaBuilder, _: psyn.Path, _: psyn.Path, _: [*]const psyn.LayoutElement, _: c_int) callconv(.c) void {}
fn add33(_: *psyn.MetaBuilder, _: psyn.Path, _: psyn.Path, _: [*]const psyn.LayoutElement, _: c_int) callconv(.c) c_int {
    return 0;
}
fn addSub(_: *psyn.MetaBuilder, _: c_int, _: psyn.Path, _: [*]const psyn.LayoutElement, _: c_int) callconv(.c) void {}
fn setMacro(_: *psyn.MetaBuilder, _: c_int, _: *const psyn.MacroDesc) callconv(.c) void {}
fn readFile(_: psyn.Path, _: *anyopaque, _: u32) callconv(.c) i32 {
    return -1;
}
fn writeFile(_: psyn.Path, _: *const anyopaque, _: u32) callconv(.c) i32 {
    return -1;
}
fn loadWav(_: psyn.Path, _: *?[*]i16, _: *u32, _: *u8, _: *u32) callconv(.c) bool {
    return false;
}
fn freeWav(_: ?[*]i16) callconv(.c) void {}

var host_api: psyn.HostApi = .{
    .sample_rate = 44100,
    .block_size = max_block,
    .slot_alloc = slotAlloc,
    .slot_free = slotFree,
    .patch_get_param_value = getValue,
    .patch_get_param_final_value = getFinal,
    .patch_set_param_value = setValue,
    .patch_get_sample = getSample,
    .meta_set_info = setInfo,
    .meta_set_param_count = setCount,
    .meta_set_param = setParam,
    .meta_add_sample_slot = addSlot,
    .meta_add_flat_section = addFlat,
    .meta_add_33_section = add33,
    .meta_add_33_subsection = addSub,
    .meta_set_default_macro = setMacro,
    .read_file = readFile,
    .write_file = writeFile,
    .load_wav_file = loadWav,
    .free_wav_file = freeWav,
};

pub const Synth = struct {
    api: *const psyn.PluginApi,
    patch: Patch = .{},
    voices: [8]*psyn.Voice = undefined,
    n: usize = 0,
    next: usize = 0,

    /// Not for the audio thread: it allocates. `s` must not move afterwards.
    pub fn init(s: *Synth, allocator: std.mem.Allocator, entry: psyn.EntryFn, voices: usize) error{ PluginFailed, OutOfMemory }!void {
        gpa = allocator;
        s.* = .{ .api = entry(&host_api) orelse return error.PluginFailed };
        s.api.create_metadata.?(null, @ptrCast(&s.patch));
        for (0..@min(voices, 8)) |i| {
            s.voices[i] = s.api.create_voice.?(@intCast(i)) orelse return error.OutOfMemory;
            s.n += 1;
            s.api.voice_set_patch.?(s.voices[i], s.patch.handle());
        }
    }
    pub fn deinit(s: *Synth) void {
        for (s.voices[0..s.n]) |v| s.api.destroy_voice.?(v);
    }
    fn active(s: *Synth, v: *psyn.Voice) bool {
        return if (s.api.voice_is_active) |f| f(v) else true;
    }
    pub fn noteOn(s: *Synth, note: u8, velocity: u8) void {
        const v = for (s.voices[0..s.n]) |v| {
            if (!s.active(v)) break v;
        } else blk: { // steal in rotation
            s.next = (s.next + 1) % s.n;
            break :blk s.voices[s.next];
        };
        s.api.voice_on_midi_event.?(v, &.{}, &.{ .type = .note_on, .data1 = note, .data2 = velocity });
    }
    pub fn noteOff(s: *Synth, note: u8) void {
        for (s.voices[0..s.n]) |v| s.api.voice_on_midi_event.?(v, &.{}, &.{ .type = .note_off, .data1 = note });
    }
    /// One whole block of 128 frames. A DAW with other buffer sizes puts a FIFO in between.
    pub fn render(s: *Synth, l: *[max_block]f32, r: *[max_block]f32) void {
        @memset(l, 0);
        @memset(r, 0);
        const ctx: psyn.VoiceContext = .{};
        for (s.voices[0..s.n]) |v| {
            if (!s.active(v)) continue;
            s.api.voice_render_audio.?(v, &ctx, l, r, null, 0);
            if (s.api.voice_render_post_process) |f| f(v, &ctx, l, r);
        }
    }
};
```

### `src/main.zig`

```zig
//! ptk: inspect Tracker files and pack plugins.
//!   ptk info FILE...
//!   ptk pack plugin.elf out.ptfx|out.psyn
const std = @import("std");
const tk = @import("trackerkit");

const usage = "usage: ptk info FILE...\n       ptk pack IN.elf OUT\n";

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    var buf: [4096]u8 = undefined;
    var fw: std.Io.File.Writer = .init(.stdout(), init.io, &buf);
    const w = &fw.interface;
    defer w.flush() catch {};
    const cwd: std.Io.Dir = .cwd();

    if (args.len >= 3 and std.mem.eql(u8, args[1], "info")) {
        for (args[2..]) |path| {
            const b = try cwd.readFileAlloc(init.io, path, arena, .limited(256 << 20));
            try w.print("{s}: ", .{path});
            info(w, b) catch |e| switch (e) {
                error.WriteFailed => return, // e.g. piped into head
                else => try w.print("not readable: {t}\n", .{e}),
            };
        }
    } else if (args.len == 4 and std.mem.eql(u8, args[1], "pack")) {
        const elf = try cwd.readFileAlloc(init.io, args[2], arena, .limited(16 << 20));
        try cwd.writeFile(init.io, .{ .sub_path = args[3], .data = try tk.pack.pack(arena, elf) });
    } else {
        try w.writeAll(usage);
    }
}

fn cstr(b: []const u8) []const u8 {
    return std.mem.sliceTo(b, 0);
}

fn info(w: *std.Io.Writer, b: []u8) !void {
    if (b.len < 16) return error.TooShort;
    switch (std.mem.readInt(u32, b[0..4], .little)) {
        tk.ptfx.magic => {
            if (b.len < @sizeOf(tk.ptfx.Header)) return error.TooShort;
            const h = std.mem.bytesToValue(tk.ptfx.Header, b[0..@sizeOf(tk.ptfx.Header)]);
            try w.print("effect \"{s}\", code {d}, bss {d}, scratch {d}, stereo {}, M7 only {}\n", .{ cstr(&h.name), h.code_size, h.bss_size, h.scratch_size, h.flags.stereo, h.flags.imx_only });
            for (h.params[0..@min(12, h.num_params)]) |p| try w.print("  {s}: {d} .. {d}, default {d}\n", .{ cstr(&p.label), p.min, p.max, p.default });
            return;
        },
        tk.psyn.magic => {
            if (b.len < 128) return error.TooShort;
            const h = std.mem.bytesToValue(tk.psyn.Header, b[0..128]);
            try w.print("synth {s} \"{s}\", type {d}, voices {d}, code {d}, rodata {d}, data {d}, bss {d}, reloc words {d}\n", .{ cstr(&h.code_name), cstr(&h.display_name), h.type_id_tracker, h.max_voices, h.code_size, h.rodata_size, h.data_size, h.bss_size, h.reloc_count });
            const want = 128 + @as(u64, h.code_size) + h.rodata_size + h.data_size + @as(u64, h.reloc_count) * 4;
            if (want != b.len) try w.print("  WARNING: the header describes {d} bytes, the file has {d}\n", .{ want, b.len });
            return;
        },
        else => {},
    }
    const h = try tk.header.Header.parse(b);
    const crc = @tagName(tk.header.checkCrc(b));
    if (std.mem.eql(u8, &h.id, "MT")) {
        const p = try tk.project.Project.init(b);
        try w.print("project v{d} \"{s}\", {d} BPM, song {any}, crc {s}\n", .{ h.version, p.name(), p.tempo(), p.song(), crc });
        for (0..16) |t| try w.print("  track {d}: {s}\n", .{ t + 1, p.trackName(@intCast(t)) });
    } else if (std.mem.eql(u8, &h.id, "TI")) {
        const f = try tk.instrument.File.parse(b);
        try w.print("instrument v{d} \"{s}\", {d} frames, {d} ch, {t}\n", .{ h.version, f.inst.displayName(), f.inst.frames, f.channels, f.inst.play_mode });
    } else {
        var p: tk.pattern.Pattern = undefined;
        try p.parse(b);
        try w.print("pattern v{d}, crc {s}\n", .{ h.version, crc });
        for (&p.track, 1..) |*t, n| for (t.step[0 .. @as(usize, t.last_step) + 1], 0..) |s, i| {
            if (s.note == tk.pattern.Note.empty and s.fx[0].type == 0 and s.fx[1].type == 0) continue;
            try w.print("  t{d:0>2} s{d:0>3} note {d} instr {d} vol {d} mm {d} fx {d}:{d} {d}:{d}\n", .{ n, i, s.note, s.instrument, s.volume, s.micromove, s.fx[0].type, s.fx[0].value, s.fx[1].type, s.fx[1].value });
        };
    }
}
```

### `plugins/sine.zig`

```zig
//! One-oscillator decaying sine: a .psyn synth engine.
const psyn = @import("psyn");
const Host = psyn.HostPatch;

export const psyn_meta: psyn.Meta linksection(".psyn_meta") = .{
    .code_name = pad0(8, "ZSINE"),
    .display_name = pad0(24, "Zig Sine"),
    .patch_folder = pad0(16, "ZSine"),
};
const pad0 = @import("ptfx").pad0;

var host: *const psyn.HostApi = undefined;

const P = enum(c_int) { pitch, decay };
const params = [_]psyn.ParamDesc{
    .{ .name = "Pitch", .default = 0, .min = -24, .max = 24, .midi_cc = 20 },
    .{ .name = "Decay", .default = 0.5, .min = 0.01, .max = 4, .curve = 1, .midi_cc = 21 },
};
const layout = [_]psyn.LayoutElement{ .{ .type = .param, .id = 0 }, .{ .type = .param, .id = 1 } };

const Voice = struct {
    patch: ?*Host = null,
    phase: f32 = 0,
    env: f32 = 0,
    velocity: f32 = 0,
    note: i32 = -1,
    gate: bool = false,

    fn of(v: *psyn.Voice) *Voice {
        return @ptrCast(@alignCast(v));
    }
    fn param(v: *Voice, id: P) f32 {
        var x = params[@intCast(@backingInt(id))].default;
        if (v.patch) |p| _ = host.patch_get_param_final_value(p, @backingInt(id), &x);
        return x;
    }
};

fn createMetadata(_: ?*const Host, m: *psyn.MetaBuilder) callconv(.c) void {
    host.meta_set_info(m, 2, true, false, 8);
    host.meta_set_param_count(m, params.len);
    for (&params, 0..) |*p, i| host.meta_set_param(m, @intCast(i), p);
    host.meta_add_flat_section(m, "Oscillator", "Osc", &layout, layout.len);
}
fn formatParam(_: ?*const Host, _: c_int, value: f32, out: [*]u8, len: c_int) callconv(.c) c_int {
    if (len < 8) return 0;
    const n: u32 = @intFromFloat(@min(999, @abs(value) * 10 + 0.5));
    const text = [_]u8{ if (value < 0) '-' else '+', digit(n / 100), digit(n / 10), '.', digit(n), 0 };
    for (text, 0..) |c, i| out[i] = c;
    return text.len - 1;
}
fn digit(n: u32) u8 {
    return '0' + @as(u8, @intCast(n % 10));
}
fn createVoice(_: c_int) callconv(.c) ?*psyn.Voice {
    const v: *Voice = @ptrCast(@alignCast(host.slot_alloc(@sizeOf(Voice), 8) orelse return null));
    v.* = .{};
    return @ptrCast(v);
}
fn destroyVoice(v: *psyn.Voice) callconv(.c) void {
    host.slot_free(v);
}
fn setPatch(v: *psyn.Voice, p: *Host) callconv(.c) void {
    Voice.of(v).patch = p;
}
fn onMidi(vp: *psyn.Voice, _: *const psyn.VoiceContext, e: *const psyn.MidiEvent) callconv(.c) void {
    const v = Voice.of(vp);
    if (e.type == .note_on and e.data2 > 0) {
        v.* = .{ .patch = v.patch, .env = 1, .velocity = @as(f32, @floatFromInt(e.data2)) / 127, .note = e.data1, .gate = true };
    } else if ((e.type == .note_off or e.type == .note_on) and v.note == e.data1) v.gate = false;
}
fn onParam(_: *psyn.Voice, _: c_int, _: bool, _: f32) callconv(.c) void {}

fn render(vp: *psyn.Voice, _: *const psyn.VoiceContext, l: [*]f32, r: [*]f32, _: ?[*]const [*]f32, _: c_int) callconv(.c) void {
    const v = Voice.of(vp);
    if (v.env <= 0.0001) return;
    const freq = 440 * @exp2((@as(f32, @floatFromInt(v.note)) + v.param(.pitch) - 69) / 12);
    const inc = freq / host.sample_rate;
    const mul = @exp(-1 / (@max(0.01, v.param(.decay)) * host.sample_rate));
    for (0..host.block_size) |i| {
        const s = @sin(v.phase * 6.2831853) * v.env * v.velocity * 0.25;
        v.phase += inc;
        if (v.phase >= 1) v.phase -= 1;
        if (!v.gate) v.env *= mul;
        l[i] += s; // add, do not overwrite: the buffer is shared
        r[i] += s;
    }
}
fn postProcess(_: *psyn.Voice, _: *const psyn.VoiceContext, _: [*]f32, _: [*]f32) callconv(.c) void {}
fn graph(_: *psyn.Voice, out: [*]f32, n: c_int) callconv(.c) void {
    for (0..@intCast(n)) |i| out[i] = @sin(@as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(n)) * 6.2831853);
}
fn isActive(v: *psyn.Voice) callconv(.c) bool {
    return Voice.of(v).env > 0.0001;
}
fn handlesNote(v: *psyn.Voice, note: u8) callconv(.c) bool {
    return isActive(v) and Voice.of(v).note == note;
}
fn lastNote(v: *psyn.Voice) callconv(.c) c_int {
    return Voice.of(v).note;
}
fn velocity(v: *psyn.Voice, out: *f32) callconv(.c) bool {
    if (!isActive(v)) return false;
    out.* = Voice.of(v).velocity;
    return true;
}
fn clearPrevious(_: *psyn.Voice) callconv(.c) void {}
fn reset(v: *psyn.Voice) callconv(.c) void {
    Voice.of(v).env = 0;
    Voice.of(v).gate = false;
}

const api: psyn.PluginApi = .{
    .create_metadata = createMetadata,
    .format_param = formatParam,
    .create_voice = createVoice,
    .destroy_voice = destroyVoice,
    .voice_set_patch = setPatch,
    .voice_on_midi_event = onMidi,
    .voice_on_param_change = onParam,
    .voice_render_audio = render,
    .voice_render_post_process = postProcess,
    .voice_render_graph = graph,
    .voice_is_active = isActive,
    .voice_handles_note = handlesNote,
    .voice_handles_any_note = isActive,
    .voice_get_last_note = lastNote,
    .voice_get_current_velocity = velocity,
    .voice_clear_previous_notes = clearPrevious,
    .voice_reset = reset,
};

export fn psyn_plugin_entry(h: *const psyn.HostApi) callconv(.c) ?*const psyn.PluginApi {
    host = h;
    return &api;
}

pub const panic = @import("std").debug.no_panic;
```

### `plugins/ptfx.ld`

```ld
SECTIONS
{
    . = 0;
    .text   : { KEEP(*(.text.*plugin_*)) *(.text*) *(.rodata*) }
    . = ALIGN(8);
    .data   : { *(.data*) }
    . = ALIGN(8);
    .bss (NOLOAD) : { *(.bss*) *(COMMON) }
    .ptfx_meta 0x10000000 : { KEEP(*(.ptfx_meta)) }
    /DISCARD/ : { *(.ARM.exidx*) *(.ARM.extab*) *(.comment) *(.note*) }
}
```

### `plugins/psyn.ld`

```ld
SECTIONS
{
    . = 0;
    .text ALIGN(8)       : { KEEP(*(.text.*psyn_plugin_entry)) *(.text*) . = ALIGN(8); }
    .rodata ALIGN(8)     : { *(.rodata*) . = ALIGN(8); }
    .init_array ALIGN(8) : { KEEP(*(.init_array*)) . = ALIGN(8); }
    .data ALIGN(8)       : { *(.data*) . = ALIGN(8); }
    .bss ALIGN(8) (NOLOAD) : { *(.bss*) *(COMMON) . = ALIGN(8); }
    .psyn_meta 0x10000000 : { KEEP(*(.psyn_meta)) }
    /DISCARD/ : { *(.ARM.exidx*) *(.ARM.extab*) *(.comment) *(.note*) }
}
```

### `test/host_test.zig`

```zig
const std = @import("std");
const host = @import("trackerkit").host;
const psyn = @import("trackerkit").psyn;

extern fn psyn_plugin_entry(*const psyn.HostApi) callconv(.c) ?*const psyn.PluginApi;

test "a synth engine plays natively at the right pitch" {
    var s: host.Synth = undefined;
    try s.init(std.testing.allocator, psyn_plugin_entry, 8);
    defer s.deinit();
    try std.testing.expectEqualStrings("Pitch", std.mem.span(s.patch.names[0]));
    s.noteOn(69, 127);
    var l: [128]f32 = undefined;
    var r: [128]f32 = undefined;
    var prev: f32 = 0;
    var first: ?usize = null;
    var last: usize = 0;
    var cycles: usize = 0;
    var peak: f32 = 0;
    for (0..344) |b| {
        s.render(&l, &r);
        for (l, 0..) |x, i| {
            if (prev < 0 and x >= 0) {
                last = b * 128 + i;
                if (first == null) first = last else cycles += 1;
            }
            prev = x;
            peak = @max(peak, x);
        }
    }
    const hz = @as(f64, @floatFromInt(cycles)) * 44100 / @as(f64, @floatFromInt(last - first.?));
    try std.testing.expectApproxEqAbs(@as(f64, 440), hz, 0.5);
    try std.testing.expect(peak > 0.2 and peak <= 0.2501);
    s.noteOff(69);
    for (0..4000) |_| s.render(&l, &r);
    try std.testing.expect(!s.api.voice_is_active.?(s.voices[0]));
}
```

### `test/emulate.py`

```python
"""Runs a packed .ptfx or .psyn on an emulated Cortex-M: python emulate.py FILE
Needs: pip install unicorn. Does what the device's loaders do, and checks the result."""
import math, struct, sys
from unicorn import *
from unicorn.arm_const import *

IMG, STACK, HEAP, API, BUF, RET = 0x80000000, 0x20050000, 0x81000000, 0x82000000, 0x83000000, 0x84000000
f = open(sys.argv[1], "rb").read()
u32 = lambda b, o: struct.unpack_from("<I", b, o)[0]
uc = Uc(UC_ARCH_ARM, UC_MODE_THUMB | UC_MODE_MCLASS)
uc.ctl_set_cpu_model(UC_CPU_ARM_CORTEX_M4 if f[:4] == b"PTFX" else UC_CPU_ARM_CORTEX_M7)
for base, size in ((IMG, 0x200000), (0x20000000, 0x60000), (HEAP, 0x100000), (API, 0x1000), (BUF, 0x100000), (RET, 0x1000)):
    uc.mem_map(base, size)
uc.mem_write(RET, b"\x00\xbf" * 512)
uc.reg_write(UC_ARM_REG_FPEXC, 0x40000000)
f32 = lambda reg: struct.unpack("<f", struct.pack("<I", uc.reg_read(reg)))[0]
setf = lambda reg, v: uc.reg_write(reg, struct.unpack("<I", struct.pack("<f", v))[0])

heap = [HEAP]
def slot_alloc():
    p = heap[0]; heap[0] += (uc.reg_read(UC_ARM_REG_R0) + 31) & ~31
    uc.reg_write(UC_ARM_REG_R0, p)

calls = {}
def host_call(uc, addr, size, user):
    fn = calls.get(addr)
    if fn: fn()
    if addr in calls: uc.reg_write(UC_ARM_REG_PC, uc.reg_read(UC_ARM_REG_LR) | 1)
uc.hook_add(UC_HOOK_CODE, host_call, begin=API + 0x800, end=API + 0xfff)

def call(addr, *args, s0=None):
    for reg, a in zip((UC_ARM_REG_R0, UC_ARM_REG_R1, UC_ARM_REG_R2, UC_ARM_REG_R3), args): uc.reg_write(reg, a)
    sp = STACK
    if args[4:]:
        sp -= (len(args[4:]) * 4 + 7) & ~7
        uc.mem_write(sp, struct.pack(f"<{len(args[4:])}I", *args[4:]))
    if s0 is not None: setf(UC_ARM_REG_S0, s0)
    uc.reg_write(UC_ARM_REG_SP, sp); uc.reg_write(UC_ARM_REG_LR, RET | 1)
    uc.emu_start(addr | 1, RET, count=50_000_000)
    assert uc.reg_read(UC_ARM_REG_PC) == RET, "did not return"
    return uc.reg_read(UC_ARM_REG_R0)

def host_table(head, names, impl):
    for i, n in enumerate(names):
        a = API + 0x800 + i * 4
        uc.mem_write(a, b"\x70\x47\x00\xbf")  # bx lr; nop
        def missing(n=n): raise RuntimeError("the plugin called " + n + ", which this test does not provide")
        calls[a] = impl.get(n, missing)
        head += struct.pack("<I", a | 1)
    uc.mem_write(API, head)

if f[:4] == b"PTFX":
    code, bss, init, setp, proc = struct.unpack_from("<5I", f, 0x44)
    uc.mem_write(IMG, f[472:472 + code] + bytes(bss))
    host_table(struct.pack("<I", 44100), ["host%d" % i for i in range(21)], {})
    call(IMG + init, BUF, 0, API)
    call(IMG + setp, 0, s0=4.0); call(IMG + setp, 1, s0=0.8)
    n = 256
    src = [int(20000 * math.sin(i / 9)) for i in range(n)]
    uc.mem_write(BUF + 0x1000, struct.pack(f"<{n}h", *src))
    uc.mem_write(BUF, struct.pack("<4I", BUF + 0x1000, BUF + 0x1000, BUF + 0x3000, BUF + 0x4000))
    assert call(IMG + proc, BUF, BUF + 8, n, 2) == n
    out = struct.unpack(f"<{n}h", uc.mem_read(BUF + 0x3000, n * 2))
    for a, b in zip(src, out):
        x = a / 32768 * 4; assert abs(x / (1 + abs(x)) * .8 * 32767 - b) <= 1.5, (a, b)
    assert call(IMG + proc, 0, BUF + 8, n, 2) == 0  # `in` may be null
    print("ptfx ok: output matches the formula, peak", max(out))
else:
    code, ro, data, bss, entry, ia_off, ia_n, nrel = struct.unpack_from("<8I", f, 0x40)
    n = code + ro + data
    img = bytearray(f[128:128 + n]) + bytes(bss)
    words = list(struct.unpack_from(f"<{nrel}I", f, 128 + n))
    while words:  # the same three cases as PsynLoader.cpp
        w = words.pop(0); off = w & 0x3fffffff
        if w >> 30 == 0:
            struct.pack_into("<I", img, off, u32(img, off) + IMG & 0xffffffff); continue
        t = words.pop(0) + IMG; t = (t & 0xffff) if w >> 30 == 1 else (t >> 16 & 0xffff)
        hi, lo = struct.unpack_from("<HH", img, off)
        struct.pack_into("<HH", img, off, hi & 0xfbf0 | t >> 12 | (t >> 11 & 1) << 10, lo & 0x8f00 | (t >> 8 & 7) << 12 | t & 0xff)
    uc.mem_write(IMG, bytes(img))
    meta = []
    names = """slot_alloc slot_free get_param get_param_final set_param get_sample set_info set_param_count meta_set_param
        add_sample_slot add_flat_section add_33 add_33_sub set_macro read_file write_file load_wav free_wav""".split()
    cstr = lambda p: bytes(uc.mem_read(p, 32)).split(b"\0")[0].decode()
    host_table(struct.pack("<IfI", 1, 44100.0, 128), names, {
        "slot_alloc": slot_alloc, "slot_free": lambda: None, "set_info": lambda: None, "set_param_count": lambda: None,
        "meta_set_param": lambda: meta.append(cstr(u32(uc.mem_read(uc.reg_read(UC_ARM_REG_R2), 4), 0))),
        "add_flat_section": lambda: meta.append(cstr(uc.reg_read(UC_ARM_REG_R1))),
        "get_param_final": lambda: uc.reg_write(UC_ARM_REG_R0, 0)})
    api = struct.unpack("<17I", uc.mem_read(call(IMG + entry, API), 68))
    call(api[0], 0, BUF)
    voice = call(api[2], 0)
    assert HEAP <= voice < heap[0]
    ctx, ev, L, R = BUF, BUF + 0x20, BUF + 0x1000, BUF + 0x2000
    uc.mem_write(ctx, struct.pack("<ff", 130, 2)); uc.mem_write(ev, struct.pack("<4BhH", 4, 0, 69, 127, 0, 0))
    call(api[5], voice, ctx, ev)
    pcm = []
    for _ in range(100):
        uc.mem_write(L, bytes(512)); uc.mem_write(R, bytes(512))
        call(api[7], voice, ctx, L, R, 0, 0)
        pcm += struct.unpack("<128f", uc.mem_read(L, 512))
    ups = [i for i, (a, b) in enumerate(zip(pcm, pcm[1:])) if a < 0 <= b]
    hz = (len(ups) - 1) * 44100 / (ups[-1] - ups[0])
    assert call(api[10], voice) & 1 == 1
    m = call(api[1], 0, 0, BUF + 0x40, 16, s0=-12.5)
    print("psyn ok:", meta, "A4 =", round(hz, 1), "Hz, peak", round(max(pcm), 3), "text", bytes(uc.mem_read(BUF + 0x40, m)))
    assert abs(hz - 440) < 1 and 0.2 < max(pcm) <= 0.2501
```

---

## 16. Testing: what was and was not proved

| Check | Result |
|---|---|
| `zig build install test` | 11 of 11 tests pass on Linux x86-64 |
| Code in this document | Extracted from this file into an empty folder, then built and tested |
| `ptk info` on 3 version 17 projects and version 5 patterns from public test data | Read correctly, checksums as expected |
| `ptk info` on the 7 factory `.psyn` headers | Sizes add up to the exact file sizes. Headers only; no code was read |
| `ptk pack` against Polyend's `psyn_builder.py`, same ELF | **Byte-identical** for `sine.psyn` |
| `drive.ptfx` in a Cortex-M emulator | Output matches the formula; null input handled |
| `sine.psyn` in the emulator, with relocations applied | A4 plays at 440.0 Hz, peak 0.25 |
| Polyend's C example `simple_sine.c` in `host.zig` | Runs |
| Patched firmware v1.1.1 with `zig c++` | 275 of 275 firmware files compile |

**Not proved:**

- Nothing ran on a real Tracker+, Mini or original Tracker.
- No firmware image was built, and no `.ptf` was flashed.
- The desktop build of the firmware core was not linked or run.
- No version 6 pattern and no `.pti` from a device was available. Those writers were checked against the firmware's own struct layouts and by reading files back.
- The `.ptfx` packer was not compared with `ptfx_builder.py`.
- USB audio and the console were not tried. That code comes from reading the firmware.
- macOS and Windows were not tried.

Run the emulator check yourself:

```bash
pip install unicorn
```

```bash
python3 test/emulate.py zig-out/plugins/drive.ptfx
```

```bash
python3 test/emulate.py zig-out/plugins/sine.psyn
```

**First hour with your own device**, in this order:

1. Save a small project on the device. Copy the card folder to your computer.
2. Run `ptk info` on every file. Compare names, tempo and steps with the screen.
3. Parse and rewrite a pattern without changes. Compare the bytes. Unused header fields may differ; steps must not.
4. Run `blip` with your own `project.mt` as template. Copy the folder to `Projects/`, open it, press play.
5. Only then install the two plugins.

---

## 17. Gotchas

**Files**

- A zeroed step plays note 0. Empty is −1.
- Last step is zero-based: 15 means 16 steps.
- Pattern files count from 1, and so do instrument file names. Instrument indices in steps count from 0.
- CRC 0 means absent.
- `.pti` stereo is planar and nothing in the header says so.
- tracker-lib does not support version 6 patterns.

**Plugins**

- `.ptfx` gets no relocations. `.psyn` gets them, and counts them in words.
- `.psyn` render adds to the buffer. It does not replace it.
- Set globals again in `plugin_init`.
- Plugin names: 31 characters at most.

**Firmware changes**

- `__MK66FX1M0__` is defined on both platforms. Test `PLATFORM_IMX`, `TRACKER_MINI` or `FEATURE_SYNTH` instead.
- Memory marked `__NOINIT(EXTERNAL_RAM)` is not zeroed at start.
- SD reads of 512 bytes or more go straight to your buffer by DMA. Use aligned buffers, or read 256 bytes at a time.
- Never reorder a stored enum or struct field.
- Do not format floats in the audio interrupt: the C library allocates.
- For pull requests: one change each, and `make all` must pass for all three devices. See [CONTRIBUTING.md](https://github.com/polyend/tracker-ce/blob/24e7d401c815c6336936ddaae8dbd4f7a5e30388/CONTRIBUTING.md), which also has rules on commit trailers.

**Desktop port**

- One instance per process.
- Unmatched interrupt enables are normal. Ignore them.
- `.psyn` and `.ptfx` files hold ARM code. A desktop needs native builds.

**Zig 0.17**

- `main` takes `std.process.Init`. Files go through `std.Io`.
- C callbacks are spelled `callconv(.c)`.
- Use `extern struct` with `comptime` size checks for each disk or ABI struct. The toolkit does.
- Zig names sections `.text.<module>.<function>`, so linker scripts need wildcards.

---

## 18. Milestones

| # | Milestone | Done when |
|---|---|---|
| 1 | Toolkit in your repo | `zig build test` passes in your CI |
| 2 | Import | Your own project shows the right tracks, tempo, song order and samples |
| 3 | Playback | Note onsets match a device recording within 128 frames |
| 4 | Export | The device opens and plays a project your DAW wrote |
| 5 | Effects | Roll, chance, micromove, gate, slides and swing match by ear and by onset |
| 6 | Capture | 14 stereo stems record for 30 minutes with no drops |
| 7 | Synths | One Zig engine plays in the DAW and on the device |
| 8 | Dev loop | One command builds, deploys and reopens the log |
| 9 | Optional: reference renderer | The C++ core renders the same project offline |

Milestone 4 is the one to reach early. It proves the formats on real hardware, and all later work rests on it.

---

## 19. References

**Official**

- Firmware: [polyend/tracker-ce](https://github.com/polyend/tracker-ce), and its [developer guide](https://github.com/polyend/tracker-ce/blob/24e7d401c815c6336936ddaae8dbd4f7a5e30388/docs/developer_guide.md), [memory map](https://github.com/polyend/tracker-ce/blob/24e7d401c815c6336936ddaae8dbd4f7a5e30388/docs/memory_map.md), [effects SDK](https://github.com/polyend/tracker-ce/blob/24e7d401c815c6336936ddaae8dbd4f7a5e30388/docs/modular_effects_system.md), [synth SDK](https://github.com/polyend/tracker-ce/blob/24e7d401c815c6336936ddaae8dbd4f7a5e30388/docs/custom_synth_sdk.md), [themes and fonts](https://github.com/polyend/tracker-ce/blob/24e7d401c815c6336936ddaae8dbd4f7a5e30388/docs/custom_themes_and_fonts.md) and [licence](https://github.com/polyend/tracker-ce/blob/24e7d401c815c6336936ddaae8dbd4f7a5e30388/LICENSE)
- TypeScript file library: [polyend/tracker-lib](https://github.com/polyend/tracker-lib) (MIT; behind on version 6 patterns)
- [Theme editor](https://polyend.github.io/tracker-theme-editor/)
- [Polyend Backstage forum](https://backstage.polyend.com/)

**Community**

- [modulatix/PolyPI](https://github.com/modulatix/PolyPI): the firmware on Raspberry Pi, Linux and macOS (MIT)
- [sandlbn/polyend-tracker-re](https://github.com/sandlbn/polyend-tracker-re): independent firmware work for the original Tracker (Apache-2.0)
- [littlejackal/yiphop](https://github.com/littlejackal/yiphop) and [gucasbot/tracker](https://github.com/gucasbot/tracker) ([live](https://gucasbot.github.io/tracker/)): other tools that handle Tracker files

**Key firmware files**

| Topic | File |
|---|---|
| Port boundary | [`core/include/Platform.h`](https://github.com/polyend/tracker-ce/blob/24e7d401c815c6336936ddaae8dbd4f7a5e30388/core/include/Platform.h) |
| All stored structs | [`core/source/mtStructs.h`](https://github.com/polyend/tracker-ce/blob/24e7d401c815c6336936ddaae8dbd4f7a5e30388/core/source/mtStructs.h) |
| Sequencer | [`core/source/mtSequencer.h`](https://github.com/polyend/tracker-ce/blob/24e7d401c815c6336936ddaae8dbd4f7a5e30388/core/source/mtSequencer.h), [`mtSequencer.cpp`](https://github.com/polyend/tracker-ce/blob/24e7d401c815c6336936ddaae8dbd4f7a5e30388/core/source/mtSequencer.cpp) |
| Clock | [`core/source/internalTickClock.h`](https://github.com/polyend/tracker-ce/blob/24e7d401c815c6336936ddaae8dbd4f7a5e30388/core/source/internalTickClock.h) |
| Instrument checks | [`core/FileManager/instrumentFileValidation.cpp`](https://github.com/polyend/tracker-ce/blob/24e7d401c815c6336936ddaae8dbd4f7a5e30388/core/FileManager/instrumentFileValidation.cpp) |
| File paths | [`core/FileManager/fileManagerDefs.h`](https://github.com/polyend/tracker-ce/blob/24e7d401c815c6336936ddaae8dbd4f7a5e30388/core/FileManager/fileManagerDefs.h) |
| Console | [`platforms/imx/source/DevConsole.cpp`](https://github.com/polyend/tracker-ce/blob/24e7d401c815c6336936ddaae8dbd4f7a5e30388/platforms/imx/source/DevConsole.cpp) |
