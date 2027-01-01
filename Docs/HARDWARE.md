# Standalone hardware

Start with the [hardware tools guide](HARDWARE_TOOLS.md) for the FM-1 editor, community build manager, Tracker+ tools and ARM64 Linux handheld player.

For single devices, the [modular guide](MODULAR.md) covers the Lab compiler, Daisy builds, the ESP32 toolchains and plug-in targets. The [offline Lab](Modular-Lab.html) lets you audition the portable starters first.

**Plan, 28 December 2026.** Which chips could run Symbiosis as its own instrument, what each needs from us, and in what order to build it. Prices and Linux support are from web searches on that date, and both change quickly. Check the maker's page before buying.

## M-VAVE FM-1 development builds

Open [FM-1 Studio](FM1.md) to design a patch in the DAW and export a single instrument with its controls. The [hardware guide](../hardware/fm1/README.md) covers the simulator, browser, RemoteFM1 host, PI32v2 toolchain and measured image sizes. All seven instruments compile for the FM-1. Audio deadlines and device compatibility still require a physical test.

## The answer in short

| Goal | Build on | Why |
| --- | --- | --- |
| **The first box** | An x86 mini PC with an Intel N150 and a USB audio interface | Nothing to adapt in the processor, sound works already, about $150 to $350 |
| **The DIY box we publish** | Raspberry Pi 5 or Compute Module 5, with an audio HAT | The best-known board, with room for our own case and front panel |
| **The strong box** | A Ryzen mini PC, such as with an 8845HS | Large songs and plug-ins |
| **Pedals and modules** | Daisy Seed (STM32H750) | One or a few of our devices, not the DAW |

A microcontroller cannot run the DAW. It can run pieces of it.

## What the DAW asks of a chip

Measured on the source of this date.

| | Measured | What it means |
| --- | --- | --- |
| Processor time | The greeting song (38 modules) takes 12 to 14 percent of one M3 Pro core on average, about 30 percent in the slowest 1 of 100 steps | **One fast core matters.** The whole rack is computed on one thread, so more cores do not help it |
| Memory | About 45 MB for that song without a window, 18 MB for a small one | Any Linux board has enough. Long recordings and large samples come on top |
| Program | About 38 MiB for the ReleaseSafe Linux performance player on ARM64 and x86-64 | No storage problem |
| State | 323 KB for the engine, 4.9 KB for each module, and more where a module has its own buffers: one filter is 16 KB per voice | Too much for most microcontrollers as it is |
| Screen | The window is at least 1000 × 640 points, painted at two pixels a point | The Mac editor needs 2000 × 1280 pixels at that scale. The separate Linux performance panel fits 800 × 480 and smaller displays down to 240 × 240 |

The timings were taken while the Mac was busy with other work. Single calls took longer now and then, which says more about the system than about the engine.

### What builds today

The player was built for each processor. "Builds" does not mean that it has run there.

| Target | Result |
| --- | --- |
| `x86_64-linux` | Builds. Never run |
| `aarch64-linux` | Builds, and has run in a virtual machine, see [PLATFORMS.md](PLATFORMS.md) |
| `riscv64-linux` | Builds. Never run |
| `arm-linux` (32-bit, ARMv7) | Builds since 2026-12-29, with `-Dcpu=cortex_a17` or another processor from ARMv7 on. Never run. A 64-bit system is still the better choice on a Pi 3, 4 or Zero 2 |

One voice (oscillator, filter and envelope) was also built alone, without a system:

| Target | Result | Code | Memory for the voice |
| --- | --- | --- | --- |
| Cortex-M7 (Daisy, Teensy) | Builds | 1.7 KB | 16 KB |
| Cortex-M33 (RP2350) | Builds | 1.7 KB | 16 KB |
| Cortex-M0+ (RP2040) | Builds, without a float unit, so too slow | 1.7 KB | 16 KB |
| RISC-V 32-bit with floats (ESP32-P4) | Builds | 1.7 KB | 16 KB |
| Xtensa (ESP32, ESP32-S3) | The direct object build lacks an Xtensa backend. The [S3 exporter](MODULAR.md#esp32-s3-and-scalar) emits C and uses ESP-IDF to build the instrument. | | |

## Linux computers: the DAW itself

The load column scales the Mac's 14 percent by Geekbench 6 single-core scores, taking about 3100 for the M3 Pro. **It is an estimate, not a measurement.** Real audio code can differ by a lot, and the first job on any board is to run the player there. Keep the average under 50 percent, so there is room for the slow moments.

| Board | Processor | Price | Single core | Greeting song, estimated | Verdict |
| --- | --- | --- | --- | --- | --- |
| Ryzen mini PC | 8845HS, 8 × Zen 4 | about $935 with 32 GB | about 2450 to 2630 | about 17 % | Very comfortable |
| Intel mini PC | N150, 4 cores | $150 to $350 | about 1000 to 1300 | 35 to 45 % | **Best value** |
| RK3588 board (Rock 5B+, Orange Pi 5 Plus) | 4 × A76 + 4 × A55 | $110 to $385, sellers differ widely | about 850 | about 50 % | Good, with more work on the system |
| Raspberry Pi 5 / CM5 | 4 × A76 | 2 GB $77.50, 16 GB $385 | about 765 to 805 | 55 to 60 % | Good for small and middle songs |
| Jetson Orin Nano Super | 6 × A78AE, GPU | $399 | not looked up | | Only if we want its GPU for models |
| Arduino VENTUNO Q | Qualcomm Dragonwing IQ8 | $299 | not looked up | | Interesting: a Linux chip and a microcontroller on one board |
| Raspberry Pi 4 | 4 × A72 | from about $45 to $70 for small ones | about 340 | about 125 % | Too slow for this song. Small ones only |
| Arduino UNO Q | Qualcomm QRB2210, 4 × A53 | not looked up | not looked up | | Slower than a Pi 5. A controller, not the DAW |
| SpacemiT K3 (RISC-V) | 8 cores | from $299 | not looked up | | For the curious. The kernel is still the vendor's |

**Raspberry Pi prices rose several times in 2026** because of memory. We need little memory, so the 2 or 4 GB models are the ones to plan with.

**Qualcomm Snapdragon X and X2:** wait. Linux sound is still patchy on X Elite laptops, and X2 is a developer preview, with certified Ubuntu planned for 2027. The mini PC development kit for X Elite was dropped.

## Microcontrollers: pieces of the DAW

| Chip | Where | Speed and floats | Memory | What could run there |
| --- | --- | --- | --- | --- |
| STM32H750 | Daisy Seed, about $24 to $35 | 480 MHz Cortex-M7, single and double | 1 MB inside, 64 MB outside on the large one | **An effect or a small synth of ours.** Audio codec on the board |
| i.MX RT1062 | Teensy 4.1 | 600 MHz Cortex-M7, single and double | 1 MB, more by soldering | The same, with a large audio library of its own |
| ESP32-P4 | Espressif boards | 2 × RISC-V up to 400 MHz, single only | 16 or 32 MB outside | Small effects, a screen and controls. No radio |
| RP2350 | Pico 2, about $5 | 2 × Cortex-M33 at 150 MHz, single only | 520 KB | Controllers, MIDI, a few simple voices |
| ESP32-S3 | many boards | 2 × Xtensa 240 MHz, single only | up to 16 MB | A wireless controller or a host for one instrument. The [host and Scalar builds](MODULAR.md#esp32-s3-and-scalar) need board tests. |
| Classic Arduino (AVR) | Uno, Mega | 8 bits | a few KB | Buttons and knobs only |

Data for Teensy, RP2350 and the AVR boards is from their data sheets as I know them, not looked up again.

**Before a device of ours fits a microcontroller:**

- Count the double-precision numbers. Effects and drum machines use many, and on chips with single precision each one is done in software.
- Give every buffer a size chosen by the board. A comb filter of 4096 samples in every voice does not fit many voices.
- Keep the engine out. The patch, the clips and the plug-in host stay on the big computer.

Ready-made ground for this, if we would rather not do all of it: **Bela Gem** (a low-latency audio cape for PocketBeagle 2) and **Elk Audio OS** (a real-time Linux for audio products, which lists Raspberry Pi 4, i.MX 8M and Intel).

## Sound and real time on Linux

- **Audio hardware:** a class-compliant USB interface is the simplest. An I2S HAT avoids the USB stack and should allow smaller buffers on a Pi. Neither has been tried by us.
- **Kernel:** real-time preemption is part of Linux since 6.12. It is worth having from about 128 frames down.
- **Settings:** processor governor on performance, USB power saving off, and the user allowed real-time priority.
- **Buffers:** choose multiples of 64 frames, which is what the engine works in. 128 frames at 48 kHz is 2.7 ms.

## What we have to build

The [Linux performance player](PLATFORMS.md#linux-performance-setup) now plays one project with or without a screen. The [control layer](../src/performance/control.zig) accepts timestamped actions and returns a display snapshot. A new board can translate its switches and encoders into these same actions without adding board code to the rack. See [the system overlay](Realtime_Scheduling.md#a-uefi-mini-pc-image) for boot configuration.

| # | Step | Why | Status or size |
| --- | --- | --- | --- |
| 1 | **Run the player on real hardware**: an N150 mini PC and a Pi 5. Record load, dropouts and the smallest buffer | Turns the estimates above into facts | Small |
| 2 | **Linux MIDI** | One input and output, virtual ports and optional controller mapping | Implemented and tested in a VM |
| 3 | **Linux audio input** | ALSA and JACK capture, rack monitoring and float WAV recording | Implemented and tested in a VM |
| 4 | **FLAC and AIFF readers** | Songs made on a Mac open complete | Implemented. Each file is compared with the decoders of macOS. MP3 is read too, and compared the same way. AAC in M4A remains |
| 5 | **Performance appliance** | Boot one project and control it with MIDI or a separate panel | Service and controls implemented. Board boot and set list changes remain |
| 6 | **Linux display** | Framebuffer performance controls and single-pointer touch work in a VM | Full editor remains |
| 7 | **One pixel a point, and a layout for small screens** | 1080p and 7 to 10 inch screens | Large, part of step 6 |
| 8 | **The audio thread across several cores** | Makes four slow cores as good as one fast one. The biggest gain for ARM boards | Large, and worth designing early |
| 9 | **Bench test a Daisy** with the Barnacle effect and Glass Reed instrument | The firmware builds. Check stereo levels, timing, pitch calibration and MIDI on hardware. | Medium |
| 10 | **Plug-ins on Linux** (CLAP, VST3) | Only those built for the box's processor will load | Large |

For the first physical test, play a held key while reconnecting the panel, sweep the level, launch scenes and check a recording for gaps. Measure round-trip latency with the same interface that will ship.

## A first build

Not tested by us. It is the list to try step 1 with.

| Part | x86 | Raspberry Pi |
| --- | --- | --- |
| Computer | N150 mini PC, 8 GB | Pi 5, 4 GB, with active cooler |
| Sound | USB interface, class compliant | The same, then an I2S HAT to compare |
| Playing | A MIDI keyboard or grid | The same |
| System | A Linux with a real-time kernel | 64-bit Raspberry Pi OS or similar |

## Open questions

- Is the first box for the stage (plays finished sets) or for the studio (writes songs)? The first needs no window, the second needs steps 6 and 7.
- Which boards, interfaces and controllers are already on the desk?
- Is it sold, or published for people to build? Symbiosis is under the MIT licence, which asks only that its notice goes along. Parts under other licences need a look before selling.
- Stem separation uses Core ML and stays on the Mac until we give it another runtime.

## Sources

Prices: [Tom's Hardware on Raspberry Pi](https://www.tomshardware.com/raspberry-pi/16gb-raspberry-pi-5-hiked-to-usd385-more-than-triple-its-launch-price-makers-are-already-shifting-to-pico-esp32-for-small-projects-mini-pcs-for-more-ambitious-tasks), [The Register on the small Pi models](https://assets.theregister.com/2026/10/02/20268/), [mini PC prices](https://computingforgeeks.com/mini-pc-prices/), [Daisy pricing](https://daisy.audio/blogs/seeds-n-circuits/an-update-on-pricing), [Arduino VENTUNO Q](https://www.cnx-software.com/2026/08/25/299-arduino-ventuno-q-sbc-combines-qualcomm-dragonwing-iq8-soc-and-stm32h5-mcu/), [SpacemiT K3](https://www.cnx-software.com/2026/05/11/rva23-pico-itx-sbc-spacemit-k3-octa-core-risc-v-ai-soc-up-to-32gb-ram-256gb-ufs/), [Jetson Orin Nano](https://physicalailab.io/en/nvidia-jetson-lineup-price-memory-tops-2026/).

Boards and systems: [Daisy Seed3](https://docs.daisy.audio/hardware/Seed3/), [ESP32-P4 data sheet](https://documentation.espressif.com/esp32-p4-chip-revision-v1.3_datasheet_en.pdf), [Arduino UNO Q](https://www.arduino.cc/product-uno-q/), [Bela Gem](https://www.crowdsupply.com/bela/bela-gem-stereo-and-multi), [Elk Audio OS](https://www.elk.audio/architecture), [Snapdragon X2 on Linux](https://www.infoq.com/news/2026/10/snapdragon-x2-linux/), [real-time Linux for audio](https://www.linuxdj.com/notes/linux-6-12-and-preempt-rt-in-2026-for-audio-workloads/), [I2S on Raspberry Pi](https://pip-assets.raspberrypi.com/categories/1259-audio-camera-and-display/documents/RP-009699-WP-1-Using%20the%20I2S%20peripherals%20on%20Raspberry%20Pi%20SBCs.pdf).

Scores: [Raspberry Pi's own benchmarks](https://www.raspberrypi.com/news/benchmarking-raspberry-pi-5/) and single submissions on the Geekbench browser, which are not like-for-like.
