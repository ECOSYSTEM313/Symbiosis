#!/usr/bin/env python3
"""Sign the tablet app for an iPad or iPhone of your own, and put it there.

Needs Xcode. Your certificate and a provisioning profile that names your device
come from Xcode; Docs/TABLETS.md says how to get them without a paid account.
"""
import argparse
from datetime import datetime, timezone
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[2]
NAME = "Symbiosis Tablet.app"
PROFILES = [Path.home() / x for x in (
    "Library/Developer/Xcode/UserData/Provisioning Profiles",
    "Library/MobileDevice/Provisioning Profiles",
)]


def run(*args, **more):
    return subprocess.run([str(x) for x in args], check=True, **more)


def read(profile: Path) -> dict:
    said = run("/usr/bin/security", "cms", "-D", "-i", profile, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
    return plistlib.loads(said.stdout)


def fits(profile: dict, bundle: str) -> bool:
    """A profile is for one app or, with a star at the end, for several."""
    wanted = profile["Entitlements"]["application-identifier"].split(".", 1)[1]
    if profile["ExpirationDate"].replace(tzinfo=timezone.utc) < datetime.now(timezone.utc):
        return False
    return bundle.startswith(wanted[:-1]) if wanted.endswith("*") else wanted == bundle


def rights(profile: dict, bundle: str) -> dict:
    """What the app may do. A star is allowed in the profile, but not in the app."""
    out = dict(profile["Entitlements"])
    team = out["application-identifier"].split(".", 1)[0]
    out["application-identifier"] = f"{team}.{bundle}"
    if "keychain-access-groups" in out:
        out["keychain-access-groups"] = [f"{team}.{bundle}"]
    return out


def find(bundle: str) -> Path:
    for folder in PROFILES:
        for p in sorted(folder.glob("*.mobileprovision"), key=lambda p: -p.stat().st_mtime):
            if fits(read(p), bundle):
                return p
    sys.exit(f"No valid provisioning profile for {bundle}. See Docs/TABLETS.md.")


def build(target: str) -> Path:
    run("zig", "build", "tablet", f"-Dtarget={target}", "-Doptimize=ReleaseFast", cwd=ROOT)
    return ROOT / "zig-out" / NAME


def main():
    say = argparse.ArgumentParser(description=__doc__)
    say.add_argument("--device", help="name or identifier, as xcrun devicectl list devices shows it")
    say.add_argument("--simulator", action="store_true", help="use the simulator that is open now")
    say.add_argument("--identity", default="Apple Development", help="certificate for codesign")
    say.add_argument("--profile", type=Path, help="without it: the newest one that fits")
    say.add_argument("--bundle", help="another bundle identifier, if your profile has one")
    a = say.parse_args()
    if not a.simulator and not a.device:
        say.error("say --device NAME or --simulator")

    built = build("aarch64-ios-simulator" if a.simulator else "aarch64-ios")
    with TemporaryDirectory() as t:
        app = Path(t) / NAME
        shutil.copytree(built, app)
        plist = app / "Info.plist"
        about = plistlib.loads(plist.read_bytes())
        about["CFBundleSupportedPlatforms"] = ["iPhoneSimulator" if a.simulator else "iPhoneOS"]
        bundle = about["CFBundleIdentifier"] = a.bundle or about["CFBundleIdentifier"]
        plist.write_bytes(plistlib.dumps(about))
        if a.simulator:
            run("/usr/bin/codesign", "--force", "--sign", "-", app)
            run("/usr/bin/xcrun", "simctl", "install", "booted", app)
            run("/usr/bin/xcrun", "simctl", "launch", "booted", bundle)
            return
        profile = a.profile or find(bundle)
        about = read(profile)
        if not fits(about, bundle):
            sys.exit(f"{profile} is not for {bundle}, or it has expired.")
        shutil.copy(profile, app / "embedded.mobileprovision")
        allowed = Path(t) / "rights.plist"
        allowed.write_bytes(plistlib.dumps(rights(about, bundle)))
        run("/usr/bin/codesign", "--force", "--sign", a.identity, "--entitlements", allowed,
            "--generate-entitlement-der", app)
        run("/usr/bin/xcrun", "devicectl", "device", "install", "app", "--device", a.device, app)


if __name__ == "__main__":
    main()
