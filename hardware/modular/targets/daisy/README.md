# Daisy Seed

Build a stereo instrument or effect for the STM32H750 Seed. Play a voice from pitch CV and gate or send notes on MIDI channel 1. An effect receives both line inputs. The four knobs follow `sym_control_names` in `sym_device.h`.

## Build the exported device

Use Zig 0.17.1, Arm GNU Toolchain 13.3.Rel1 (`arm-none-eabi-g++` on PATH), GNU Make, a host C++17 compiler and Python 3. Use paths without spaces for the SDK and project. Build [libDaisy](https://github.com/daisyaudio/libDaisy/tree/d74d16d43e4b3079725552ea9bbabc0114292ce7) once in a separate directory.

```sh
export LIBDAISY_DIR="$HOME/libDaisy"
git clone https://github.com/daisyaudio/libDaisy.git "$LIBDAISY_DIR"
git -C "$LIBDAISY_DIR" checkout --detach d74d16d43e4b3079725552ea9bbabc0114292ce7
git -C "$LIBDAISY_DIR" submodule update --init --recursive --depth 1
make -C "$LIBDAISY_DIR" -j4
```

In the exported directory containing this file, the Makefile and `sym_device.h`, run

```sh
make -j4 verify
```

This creates `build/sym-seed.elf`, `build/sym-seed.bin` and a link map. The default build compiles `bridge.zig` and the generated DSP for a freestanding Cortex-M7 with hard float. Set `ZIG=/path/to/zig` if Zig is outside PATH. The C++ host handles the hardware. For a CV-only build with the generated C DSP, run `make -j4 verify DSP=c` and look in `build-c/`.

The host test checks pitch calibration, gate attack, smoothing, limiting, MIDI queue overflow and the audio produced by raw MIDI bytes versus equivalent packets. The image check compares the binary with the ELF and checks the ABI, stack, interrupt vectors, flash capacity and DMA placement. These checks do not flash the board.

**Internal flash only.** The binary starts at `0x08000000` and must fit in 128 KiB. Writing it would overwrite any Daisy bootloader there. Do not deploy this image as a bootloader application or use it on a different board. Keep a recovery image before programming.

## Panel

| Seed | STM32 | Function |
| --- | --- | --- |
| A1 | PA3 | Control 1 |
| A2 | PB1 | Control 2 |
| A3 | PA7 | Control 3 |
| A4 | PA6 | Control 4 |
| A0 | PC0 | Conditioned pitch CV |
| D0 | PB12 | Active-high gate, internal pull-down |
| D14 | PB7 | USART1 RX, AF7, 31,250 baud 8N1, internal pull-up |

**Use a protected interface for Eurorack signals.** Keep [ADC inputs](https://docs.daisy.audio/tutorials/_a4_Getting-Started-ADCs/) within 0–3.3 V, condition the gate to 3.3 V logic and interface [audio](https://docs.daisy.audio/tutorials/_a3_Getting-Started-Audio/) at line level. Avoid floating analog inputs. A pot between analog ground and the analog 3.3 V supply can drive a control. Pin names follow [the Seed header](https://github.com/daisyaudio/libDaisy/blob/d74d16d43e4b3079725552ea9bbabc0114292ce7/src/daisy_seed.h).

The pitch circuit should scale five octaves into the ADC range. In `panel.h`, set the two calibration constants to the ADC codes measured with 0 V and +5 V **at the protected jack**. Both polarities work. The end points correspond to 55 and 1760 Hz. Pitch snaps at gate onset. The four control values smooth over about 5 ms. The audio callback samples gate and controls once per 48-frame block, so a pulse shorter than 1 ms can be missed.

## DIN MIDI input

Use a [MIDI input circuit](https://midi.org/5-pin-din-electrical-specs) with optical isolation and a 3.3 V logic output that idles high. Connect its logic output to D14. Never connect DIN pins directly to the Seed. Leave D14 open when the interface is absent. The default build leaves TX free. A USB controller needs a separate USB host or MIDI interface.

On channel 1, the most recent held key wins. Velocity sets instrument gain and the bend wheel covers approximately two semitones each way. Releasing a key restores the previous held note. Releasing all keys hands control back to the current CV and gate. CC 120 and 123 release held keys. CC 121 centers pitch bend. Running status works across clock and active-sensing bytes. If a cable is unplugged during a held note, reconnect and send CC 123.

[libDaisy's USART1 driver](https://github.com/daisyaudio/libDaisy/blob/d74d16d43e4b3079725552ea9bbabc0114292ce7/src/per/uart.cpp#L252-L255) divides the 120 MHz peripheral clock by two before the baud calculation. With the 480 MHz board profile, expect a baud register value of 1920. Let the SDK program it.

The driver receives into an eight-byte circular DMA buffer. Idle and half/full interrupts pass bytes to a 256-byte lock-free queue. At the start of each 1 ms block the audio callback consumes up to 16 bytes. Only this callback feeds the running-status parser and renders the Zig voice. An overflow or UART fault discards pending bytes and resets the parser and voice to prevent stuck notes. The main loop restarts a stopped listener.

## Run Rust Dragon instead

From the Symbiosis repository, build the hard-float object with Zig 0.17.1 and point this Makefile at the resulting prefix. This option does not require an exported header.

```sh
zig build pedal -Doptimize=ReleaseSmall -Dtarget=thumb-freestanding-eabihf \
  -Dcpu=cortex_m7+fp_armv8d16 --prefix zig-out/pedal-m7
make -C hardware/modular/targets/daisy -j4 verify PEDAL_DIR="$PWD/zig-out/pedal-m7"
```

`build-dragon/sym-dragon.bin` uses A1 through A4 for gain, bass, treble and wet level. Pitch, gate and DIN MIDI have no effect. The bridge passes one stereo block to Zig and silences the block on rejection.

## Board bring-up

[libDaisy](https://github.com/daisyaudio/libDaisy/blob/d74d16d43e4b3079725552ea9bbabc0114292ce7/src/daisy_seed.cpp) handles startup, the 480 MHz boost configuration, board revision detection, codec setup, 24-bit SAI and half-buffer interrupts. It presents stereo floats to the device at 48 kHz. The stack is in DTCM. The SDK places SAI and ADC DMA buffers in `.sram1_bss`, in the first 32 KiB of [non-cacheable D2 SRAM](https://github.com/daisyaudio/libDaisy/blob/d74d16d43e4b3079725552ea9bbabc0114292ce7/src/sys/system.cpp) at `0x30000000`. The [internal-flash linker script](https://github.com/daisyaudio/libDaisy/blob/d74d16d43e4b3079725552ea9bbabc0114292ce7/core/STM32H750IB_flash.lds) and SDK own these settings. No second vector table, MPU setup or raw DMA handler is needed.

The onboard LED latches on if audio or MIDI startup fails or a callback takes a full block period. With an SWD debugger, watch `seed_meter.pitch_code` for calibration. Check `seed_meter.late_blocks` and divide `seed_meter.slowest_ticks` by `seed_meter.block_ticks` for the peak fraction of the 1 ms block spent inside the callback. Allow headroom for interrupts and conversion outside the callback.

Before performing, verify both output channels at a low level, pitch tracking, gate edges, pot direction and stable playback for the exact board revision. Hold a gated CV note, play two overlapping MIDI notes and release them in reverse order. Check that the original CV note returns. A successful build cannot establish electrical compatibility, timing or end-to-end latency.
