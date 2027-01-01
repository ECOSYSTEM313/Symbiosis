"""Optional offline checks of the packaged bytes on an emulated Cortex-M4."""
import json
import struct
import sys
from pathlib import Path
from zipfile import ZipFile

import unicorn as uc
from unicorn import arm_const as arm

from package import validate

BASE = 0x20000000
END = BASE + 32768
INPUT = END - 4096
OUTPUT = INPUT + 64
RETURN = INPUT + 512
HERE = Path(__file__).resolve().parent


class Unit:
    def __init__(self, path):
        with ZipFile(path) as archive:
            manifest = archive.read(path.stem + "/manifest.json")
            payload = archive.read(path.stem + "/payload.bin")
        validate(manifest, payload)
        self.header = json.loads(manifest)["header"]
        self.hooks = struct.unpack_from("<7I", payload, 16)
        mcu = self.mcu = uc.Uc(uc.UC_ARCH_ARM, uc.UC_MODE_THUMB | uc.UC_MODE_MCLASS)
        mcu.ctl_set_cpu_model(arm.UC_CPU_ARM_CORTEX_M4)
        mcu.mem_map(BASE, END - BASE)
        mcu.mem_write(BASE, payload)
        # Warm load into nonzero memory to catch missing initialization.
        mcu.mem_write(BASE + len(payload), bytes([0x55]) * (32768 - len(payload)))
        mcu.reg_write(arm.UC_ARM_REG_C1_C0_2, 0xF << 20)
        mcu.reg_write(arm.UC_ARM_REG_FPEXC, 1 << 30)

    def call(self, index, *args):
        mcu = self.mcu
        for register, value in zip([arm.UC_ARM_REG_R0, arm.UC_ARM_REG_R1, arm.UC_ARM_REG_R2], args):
            mcu.reg_write(register, value)
        mcu.reg_write(arm.UC_ARM_REG_SP, END)
        mcu.reg_write(arm.UC_ARM_REG_LR, RETURN | 1)
        mcu.emu_start(self.hooks[index], RETURN, count=100000)
        assert mcu.reg_read(arm.UC_ARM_REG_PC) == RETURN
        assert mcu.reg_read(arm.UC_ARM_REG_SP) == END

    def start(self, pitch, controls):
        self.mcu.mem_write(INPUT, struct.pack("<iH10x", 0, pitch << 8))
        self.call(0, 0x204, 0x10100)
        for i, x in enumerate(controls):
            self.call(6, i, x)
        self.call(2, INPUT)

    def render(self, frames):
        assert 0 <= frames <= 64
        mcu = self.mcu
        mcu.mem_write(OUTPUT - 4, bytes([0x55]) * 264)
        self.call(1, INPUT, OUTPUT, frames)
        assert mcu.mem_read(OUTPUT - 4, 4) == bytes([0x55]) * 4
        assert mcu.mem_read(OUTPUT + frames * 4, 4) == bytes([0x55]) * 4
        return struct.unpack(f"<{frames}i", mcu.mem_read(OUTPUT, frames * 4))

    def samples(self, blocks):
        return [y for _ in range(blocks) for y in self.render(64)]


def check(path):
    unit = Unit(path)
    if unit.header["name"] == "Tide Pool":
        # Isolate one saw at MIDI 69 and count rising crossings in half a second.
        unit.start(69, [23, 100, 0, 0, 0, 0, 0, 512])
        samples = unit.samples(375)
        crossings = sum(a < 0 <= b for a, b in zip(samples, samples[1:]))
        assert abs(crossings - 220) <= 1, crossings
        assert 0.65 < max(samples) / (1 << 31) < 0.81
    for pitch, value in [(60, 0), (69, 50), (0, 100), (127, 100)]:
        unit.start(pitch, [value] * 6 + [1023 * value // 100] * 2)
        samples = unit.samples(40)
        if pitch in (60, 69):
            assert max(map(abs, samples)) > 1000000, (path, pitch, "silence")
        for size in range(65):
            unit.render(size)
        unit.call(3, INPUT)
        unit.call(4, INPUT)
        unit.call(5, 0)
    print(unit.header["name"], "passed 7 ARM hooks and 0-64 frame bounds")


if __name__ == "__main__":
    for filename in sys.argv[1:] or [HERE / "Symbiosis.mnlgxdunit"]:
        check(Path(filename))
