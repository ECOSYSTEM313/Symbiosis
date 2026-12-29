#!/usr/bin/env python3
"""Pack the tablet app into an APK, sign it, and put it on a tablet if asked.

Needs the Android SDK with build-tools 35 or newer and one platform, and the NDK.
Nothing is downloaded, and no Gradle or Java source is involved.
"""
import argparse
import os
from pathlib import Path
import re
import subprocess
import sys
from tempfile import TemporaryDirectory
from zipfile import ZIP_STORED, ZipFile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
OUT = ROOT / "zig-out" / "android"


def number(p: Path):
    return tuple(int(x) for x in re.findall(r"\d+", p.name))


def newest(folder: Path, pattern: str, what: str) -> Path:
    found = sorted(folder.glob(pattern), key=number)
    if not found:
        sys.exit(f"The Android SDK has no {what} in {folder}. Install it with sdkmanager.")
    return found[-1]


def run(*args):
    subprocess.run([str(x) for x in args], check=True)


def check(library: Path):
    """Another processor's library would only fail on the tablet."""
    head = library.open("rb").read(20)
    if head[:5] != b"\x7fELF\x02" or head[18:20] != b"\xb7\x00":
        sys.exit(f"{library} is no library for 64-bit ARM.")


def main():
    say = argparse.ArgumentParser(description=__doc__)
    home = os.environ.get("ANDROID_HOME") or Path.home() / "Library/Android/sdk"
    say.add_argument("--sdk", type=Path, default=Path(home), help="Android SDK (ANDROID_HOME)")
    say.add_argument("--ndk", type=Path, help="Android NDK. Without it: the newest one in the SDK")
    say.add_argument("--library", type=Path, help="a libsymbiosis.so that is already built")
    say.add_argument("--key", type=Path, help="keystore. Without it: the debug key of Android")
    say.add_argument("--out", type=Path, default=OUT / "Symbiosis.apk")
    say.add_argument("--install", action="store_true", help="put it on the connected tablet with adb")
    a = say.parse_args()

    tools = newest(a.sdk / "build-tools", "[0-9]*", "build-tools")
    if number(tools)[0] < 35:
        sys.exit("zipalign knows pages of 16 KB only since build-tools 35.")
    platform = newest(a.sdk / "platforms", "android-[0-9]*", "platform") / "android.jar"
    library = a.library
    if not library:
        ndk = a.ndk or newest(a.sdk / "ndk", "[0-9]*", "NDK")
        subprocess.run(["zig", "build", "tablet", "-Dtarget=aarch64-linux-android",
                        "-Doptimize=ReleaseFast", f"-Dsdk={ndk}"], cwd=ROOT, check=True)
        library = OUT / "lib/arm64-v8a/libsymbiosis.so"
    check(library)

    key = a.key
    if not key:
        key = Path.home() / ".android/debug.keystore"
        if not key.exists():
            key.parent.mkdir(exist_ok=True)
            run("keytool", "-genkeypair", "-keystore", key, "-storepass", "android", "-keypass",
                "android", "-alias", "androiddebugkey", "-keyalg", "RSA", "-keysize", "2048",
                "-validity", "10000", "-dname", "CN=Android Debug,O=Android,C=US")
    # Only the debug key has a password that everybody knows. apksigner asks for any other.
    secret = [] if a.key else ["--ks-pass", "pass:android"]

    a.out.parent.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory() as t:
        raw, flat = Path(t) / "raw.apk", Path(t) / "flat.apk"
        run(tools / "aapt2", "link", "-o", raw, "--manifest", HERE / "AndroidManifest.xml", "-I", platform)
        # Not packed: the system maps the library right out of the APK.
        with ZipFile(raw, "a", ZIP_STORED) as z:
            z.write(library, "lib/arm64-v8a/libsymbiosis.so")
        run(tools / "zipalign", "-P", "16", "-f", "4", raw, flat)
        run(tools / "apksigner", "sign", "--ks", key, *secret, "--out", a.out, flat)
    print(a.out)
    if a.install:
        run(a.sdk / "platform-tools/adb", "install", "-r", a.out)


if __name__ == "__main__":
    main()
