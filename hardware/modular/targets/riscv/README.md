# Native Zig on Espressif RISC-V

Export an artist-editable Lab program from the Symbiosis checkout. Choose the exact chip. The three builds supply a reusable DSP component with a C ABI for ESP-IDF. For the ESP32-S3 plug-in loader, use the separate `esp32` target.

```sh
python3 tools/modular.py export "Glass Reed" --target esp32-c3 --out zig-out/reed-c3
cd zig-out/reed-c3
zig test bridge.zig
python3 riscv.py
```

Zig 0.17.1 emits native RISC-V machine code directly from `bridge.zig`, `device.zig`, `dsp.zig` and `router.zig`. Python 3.9+ drives the build. Set `ZIG` to the compiler path if needed. Edit `device.zig` and rerun the checks after changing the sound. `panel.json` records the knob names, ranges and normalized defaults. See `ZIG.md` in the export for the voice interface.

| Export target | Chip in chip.txt | CPU extensions | Float calling convention |
| --- | --- | --- | --- |
| `esp32-c3` | esp32c3 | RV32IMC | ILP32, software float |
| `esp32-c6` | esp32c6 | RV32IMAC | ILP32, software float |
| `esp32-p4` | esp32p4 | RV32IMAFC | ILP32F, hardware single precision |

Each profile also enables Zicsr and Zifencei. The build checks the actual ELF headers of the object and any linked firmware. The chip-specific IDF component restricts the allowed target. C3 and C6 share a calling convention but have different instruction sets.

## Integrate with a board

Copy `build/<chip>/components/symbiosis` into your ESP-IDF project's `components` directory. Add `symbiosis` to the consuming component's `PRIV_REQUIRES`. Include `sym_zig.h` and link with the board's normal runtime libraries for math and memory operations. The component directory contains the generated Zig object, header and CMake registration. Keep the editable export for future rebuilds.

- Initialize once with `sym_zig_init(sample_rate)`. One audio owner controls one instance.
- Send already decoded USB MIDI packets through `sym_zig_midi` or serial MIDI bytes through `sym_zig_midi_byte` in time order. Keep driver interrupts separate from DSP calls.
- Pass four normalized controls, exact pitch in Hz, gate and stereo inputs to `sym_zig_sample` for each frame. The caller supplies the output pointers.
- Call `sym_zig_panic()` after input loss to clear the notes and parser. A held CV gate can reopen the voice on the next sample.

Select your own codec, pin map, clock, buffers and input conditioning. Check task stack use and processing deadlines with your patch on that board, particularly on software-float parts.

## Link the diagnostic application

With an activated ESP-IDF 5.2.3 environment including the selected RISC-V toolchain, run this from the export.

```sh
python3 riscv.py --firmware
```

This creates an ESP-IDF project in `build/<chip>` and links `build/<chip>/build/sym_smoke.elf` and its binary. P4 uses IDF 5.2.3's preview option. The command never flashes hardware.

On the board, `smoke.c` renders 1,024 stereo frames in memory, with test impulses, CV and gate changes, USB MIDI, serial MIDI and a reset. It reports non-finite output or prints peak level and elapsed time to the IDF console. A finite result can be silent. This is an interface check. It does not initialize an external codec, drive CV pins or establish a real-time audio budget.
