#!/usr/bin/env python3
"""Build portable Windows tablet ZIPs with pairing instructions and notices."""
import argparse
from pathlib import Path
import subprocess
from zipfile import ZIP_DEFLATED, ZipFile

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "zig-out"
TARGETS = {
    "x64": ("x86_64-windows", 0x8664, OUT),
    "Arm64": ("aarch64-windows", 0xAA64, OUT / "windows-arm64"),
}
NOTICES = {
    "LICENSE.txt": "LICENSE",
    "CL1-LICENSE.txt": "src/cl1/LICENSE.txt",
    "FELUCCA-LICENSE.txt": "src/fm1/felucca/LICENSE",
    "GRAIN-LICENSE.txt": "src/grain/LICENSE",
    "FONT-LICENSE.txt": "src/app/assets/FONT-LICENSE.txt",
    "SIGNS-LICENSE.txt": "src/app/assets/SIGNS-LICENSE.txt",
    "WORDS-LICENSE.txt": "src/words/WORDS-LICENSE.txt",
    "CLAP-LICENSE.txt": "src/rack/plugin/CLAP-LICENSE.txt",
    "VST3-LICENSE.txt": "src/rack/plugin/VST3-LICENSE.txt",
}
START = """Symbiosis Tablet for Windows {cpu}
Local test build, unsigned

1. Extract the folder and open SymbiosisTablet.exe. Try THIS TABLET and KEYS
   with the volume down. Touch, pen and mouse use the same controls.
2. Connect the Windows tablet and Mac to the same private network. If prompted,
   allow the Windows app on the private network. Keep the tablet app open.
3. On the Mac, open MIDI > NEARBY. Turn on NETWORK, choose CONNECT beside the
   tablet, then enter the code shown on the tablet. Keep the code private.
4. On the tablet, tap the computer name. Test Play, Stop, Mixer and Steps.
   KEYS plays the local instrument until you tap PLAYS TABLET to switch it.
   The Mac plays the project through its own outputs.
5. Hold two keys, lift one, then switch away. Check that all notes release.
   If local audio disconnects, set the Windows default output and reopen.

Nearby announces the tablet on the local network while running. The pairing
code authenticates control messages. The connection is unencrypted. Use a
trusted private network. Windows uses Wi-Fi or Ethernet for pairing.
"""


def package(cpu, zig):
    target, machine, prefix = TARGETS[cpu]
    subprocess.run([zig, "build", "tablet", "-Dtarget=" + target,
                    "-Doptimize=ReleaseFast", "-p", str(prefix)], cwd=ROOT, check=True)
    exe = prefix / "bin/SymbiosisTablet.exe"
    with exe.open("rb") as f:
        f.seek(0x3C)
        f.seek(int.from_bytes(f.read(4), "little"))
        if f.read(6) != b"PE\0\0" + machine.to_bytes(2, "little"):
            raise SystemExit(f"Unexpected executable architecture for {cpu} in {exe}")
    name = f"SymbiosisTablet-Windows-{cpu}"
    dest = OUT / (name + ".zip")
    with ZipFile(dest, "w", compression=ZIP_DEFLATED) as archive:
        archive.write(exe, f"{name}/{exe.name}")
        archive.writestr(f"{name}/START-HERE.txt", START.format(cpu=cpu).replace("\n", "\r\n"))
        for label, path in NOTICES.items():
            archive.write(ROOT / path, f"{name}/Notices/{label}")
        mp3 = prefix / "share/doc/symbiosis/ZIG-MP3-LICENSE.txt"
        archive.write(mp3, f"{name}/Notices/{mp3.name}")
    with ZipFile(dest) as archive:
        bad = archive.testzip()
        if bad:
            raise SystemExit(f"Archive check failed for {bad}")
    print(dest)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--zig", default="zig", help="Path to the Zig executable")
    parser.add_argument("--cpu", choices=TARGETS, help="Build a single architecture")
    args = parser.parse_args()
    for cpu in ([args.cpu] if args.cpu else TARGETS):
        package(cpu, args.zig)
