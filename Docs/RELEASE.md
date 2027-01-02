# Developer release guide

Use this checklist from the Symbiosis repository root. Start with the [user manual](USER_MANUAL.md) for expected behavior, the [detailed guide](GUIDE.md) for the controls, and [readiness](READINESS.md) for known gaps. Research notes describe possible designs. Only document a feature as available after checking the shipping target.

## Build a candidate

Use a Mac with the Apple Command Line Tools, Python 3 and Zig 0.17.1. The [build instructions](../README.md#build-it) describe first-run dependencies. The repository wrapper finds a matching Zig on PATH or in the editor installation. Record any local changes and build options, including optional model assets. Keep the same checkout through verification.

```sh
set -eu
git rev-parse HEAD
git status --short
CL1/Tools/zig version
TIMES=1 CL1/Tools/zig build test -j4 --summary all
CL1/Tools/zig build -Doptimize=ReleaseFast --summary all
CL1/Tools/zig build plugins -Doptimize=ReleaseFast --summary all
codesign --verify --strict --deep zig-out/Symbiosis.app
for ext in vst3 clap component
do
    codesign --verify --strict "zig-out/Symbiosis.$ext"
done
```

The [beta checks](BETA_CHECKS.md) also cover ReleaseSafe, exchange, isolated plug-in windows, timing, save and recovery. Record each build mode separately. An ad hoc signature is sufficient for local testing. Public Mac distribution still requires Developer ID signing, notarization and a clean-machine launch check.

## Check the documentation against the binary

Run these commands after building. The reference check reads the device list from the candidate and compares it with the checked-in Markdown without rewriting it. The link checker covers selected manuals, release instructions and galleries. It checks local paths and headings. It does not inspect external websites or text inside screenshots.

```sh
set -eu
app=zig-out/Symbiosis.app/Contents/MacOS/Symbiosis
"$app" modules > zig-out/modules.txt
python3 tools/device_reference.py --check < zig-out/modules.txt
python3 tools/check_native_names.py --modules zig-out/modules.txt
python3 tools/check_panels.py
git diff --check
```

If a device changed, run `python3 tools/device_reference.py < zig-out/modules.txt` and review the [generated reference](DEVICE_REFERENCE.md). The generator groups devices by browser shelf. The internal track, tape, channel, output and plug-in container are excluded. Investigate a missing shelf before publishing. For a changed effects gallery, use `python3 tools/check_panels.py --update`, review the README and rerun the checks.

## Match the controls to the guides

| User workflow | Implementation and software check | Hands-on acceptance |
| --- | --- | --- |
| [Hardware Synth](GUIDE.md#instruments-outside-the-computer) | [Device](../src/rack/pigeon.zig) and [route tests](../src/app/pigeons_tests.zig). Keep the saved kind `pigeon` when changing the display name. | Open the [starter project](../Instruments/Poly/Keyboards/Hardware%20Synth.symbiosis), choose a MIDI output and return, save and reopen. Check the round trip with the intended interface. |
| [Helix F8](../Instruments/Poly/Helix/README.md) | [FM processor and tests](../src/instruments/poly/helix.zig). Run `CL1/Tools/zig build test-app -- 'Helix F8'`. | Play Aurora, sweep MORPH and compare the strip and expanded panel. Check automation recall. [FM-1 Studio](FM1.md) has its own instrument set. |
| [Drum Station](DrumStation.md) and [Kit Rack](KitRack.md) | [Detached view](../src/app/ui/rack_window.zig), [insert routing](../src/app/pad_chain.zig) and [host editor](../src/plug/face.zig). | Edit the same clip in STEPS and CLIP. Move the rack to a second display and change scenes. Check mute on every routed output. Verify Preview and host sequencing in an external DAW. |
| [Tablets](TABLETS.md) | [Shared touch handling](../src/tablet/tablet.zig) and [Nearby](../src/control/station.zig). Run `CL1/Tools/zig build test-tablet test-control`. | Follow the [device checks](TABLETS.md#check-a-real-device) on each target. Record OS, connection, note release on disconnect, playback latency and dropouts. |
| [WING USB DAW](CONSOLES.md#control-symbiosis-from-the-wing) | [USB matching](../src/app/wing_usb.zig) and [MCU mapping](../src/app/wing_daw.zig). Run `CL1/Tools/zig build test-app -- WING`. | Start with input only. Verify bank, fader, mute and transport on the desk and tablet. Check feedback separately on the correct desk. |

## Decide what can ship

Keep a record for each artifact with the commit, platform, CPU, SDK, build mode, test exit status, signature status and hardware actually used. Record untested steps explicitly. A loopback test verifies software routing only. A mobile source check does not produce an installable app. Use the [platform guide](PLATFORMS.md) and [tablet build instructions](TABLETS.md) for packaging.

Before tagging, rerun the checks on the final source, compare the exact binaries to the archives, and attach the results to the release record. Resolve failures or exclude the affected feature from the release claims. Keep pairing codes, private projects and hardware identifiers out of published logs.
