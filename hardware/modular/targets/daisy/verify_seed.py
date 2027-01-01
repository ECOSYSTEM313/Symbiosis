"""Check a Seed or patch.Init() flash image and the pinned BSP's DMA layout."""

import argparse
import struct
import subprocess
from pathlib import Path
from tempfile import TemporaryDirectory


def check(condition, message):
    if not condition:
        raise SystemExit(f"Invalid Daisy image: {message}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("elf", type=Path)
    parser.add_argument("--zig", action="store_true", help="require the Zig DSP and Seed MIDI bridge")
    parser.add_argument("--prefix", default="arm-none-eabi-")
    args = parser.parse_args()

    def tool(name, *flags):
        return subprocess.check_output([args.prefix + name, *flags, args.elf], text=True)

    image = args.elf.with_suffix(".bin").read_bytes()
    check(296 <= len(image) <= 128 * 1024, "expected a 128 KiB internal-flash application")
    with TemporaryDirectory() as temp:
        copy = Path(temp) / "reference.bin"
        subprocess.run([args.prefix + "objcopy", "-O", "binary", "-S", args.elf, copy], check=True)
        check(copy.read_bytes() == image, "binary and ELF differ")
    abi = tool("readelf", "-A")
    for tag in ("v7E-M", "Thumb-2", "FPv5", "Tag_ABI_VFP_args: VFP registers"):
        check(tag in abi, f"missing {tag}")

    symbols = {}
    for line in tool("nm", "--defined-only", "-C").splitlines():
        parts = line.split(maxsplit=2)
        if len(parts) == 3:
            symbols[parts[2]] = (int(parts[0], 16), parts[1])

    def address(name, kind=None):
        check(name in symbols, f"missing symbol {name}")
        addr, symbol_type = symbols[name]
        check(kind is None or symbol_type == kind, f"unexpected symbol type for {name}")
        return addr

    # Stack pointer, Thumb reset vector, SAI and ADC, plus the Patch SM DAC.
    vectors = struct.unpack_from("<74I", image)
    check(vectors[0] == address("_estack") == 0x20020000, "unexpected DTCM stack")
    handlers = [(1, "Reset_Handler"), (27, "DMA1_Stream0_IRQHandler"),
                (28, "DMA1_Stream1_IRQHandler"), (29, "DMA1_Stream2_IRQHandler")]
    buffers = ["daisy::dsy_audio_rx_buffer", "daisy::dsy_audio_tx_buffer", "adc1_dma_buffer"]
    if args.zig:
        address("sym_zig_init", "T")
        address("sym_zig_sample", "T")
        if args.elf.stem == "sym-seed":
            address("sym_zig_midi_byte", "T")
            address("sym_zig_panic", "T")
            handlers += [(32, "DMA1_Stream5_IRQHandler"), (53, "USART1_IRQHandler")]
            buffers.append("midi_dma")
    if args.elf.stem == "sym-patch":
        handlers += [(72, "DMA2_Stream0_IRQHandler"), (73, "DMA2_Stream1_IRQHandler")]
        buffers.append("daisy::patch_sm::dsy_patch_sm_dac_buffer")
    for index, name in handlers:
        target = address(name, "T")
        check(0x08000000 <= target < 0x08000000 + len(image), f"{name} outside flash")
        check(vectors[index] == target | 1, f"incorrect vector for {name}")

    # libDaisy maps only the first 32 KiB of D2 as non-cacheable.
    start, end = address("_ssram1_bss"), address("_esram1_bss")
    check(0x30000000 <= start < end <= 0x30008000, "DMA section outside MPU region")
    for name in buffers:
        check(start <= address(name) < end, f"{name} outside DMA section")
    if "midi_dma" in buffers:
        midi = address("midi_dma")
        check(midi % 32 == 0 and midi + 32 <= end, "invalid MIDI DMA cache line")
    if args.elf.stem == "sym-dragon":
        address("symbiosis_pedal_process", "T")
        address("symbiosis_pedal_reset", "T")

    print(f"{args.elf.stem} passed. Flash {len(image)}/131072 B, DMA {end - start}/32768 B.")


if __name__ == "__main__":
    main()
