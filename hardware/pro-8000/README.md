# Symbiosis firmware for the PRO-800

The [track guide](../../Docs/PRO-800.md) covers three setups. A stock Behringer can use the factory panel without modifying the synth. The [Klaine 0.10+ firmware](https://github.com/klaine/pro-8000/blob/8e007450674e835f56824b70f57b86ef09c093db/MANUAL.md#playing) accepts fixed NRPN controls for both layers. This development branch adds a read-only USB request for both layers. It also lets a player introduce repeatable, independent oscillator and filter offsets on the eight voices.

**This is a development build tested in a simulator.** No flashable update is included. Changing firmware can replace stored patches. Before considering a hardware trial, preserve the stock programs, settings and recovery materials and verify that they can be restored. Read the [upstream warning](https://github.com/klaine/pro-8000/tree/8e007450674e835f56824b70f57b86ef09c093db#pro-8000).

## Source

| Item | Value |
| --- | --- |
| Parent | [klaine/pro-8000 at 8e00745](https://github.com/klaine/pro-8000/tree/8e007450674e835f56824b70f57b86ef09c093db), version 0.10.5 |
| Local checkout | `../Symbiosis-PRO-8000` relative to the DAW repository |
| Local branch | `symbiosis/pro-8000`, commit `d01d2e025024574376729d5344b1d644581d483f` |
| Reproducible change | [symbiosis.patch](symbiosis.patch) adds both firmware extensions, protocol notes and simulator tests |
| License | [Upstream MIT notice](LICENSE.klaine) |
| DAW integration | [Packet and widget handling](../../src/app/pro800.zig) and [capture and blending](../../src/app/ui/pro800.zig) |

The device reports its original numeric version. Only a valid reply to a new request confirms support for this extension. The shared USB name and version alone cannot distinguish the firmware. Snapshot-only commit `f9456e0` also answers READ. Voice variation requires the later commit listed above.

## Run the checks without a synth

From the DAW repository root, run the following command. It accepts an optional path to a local Git checkout containing the parent commit. It extracts a fresh source tree in a temporary directory, applies the patch, builds with Zig, runs nine extension tests, compares all 164 reply bytes to the [DAW fixture](../../src/app/ui/pro800_snapshot.bin) and checks all 24 simulated CV offsets against the [DAW preview](../../src/app/ui/pro800_voices.zig) within one DAC step. If a local `build/pro800.bin` exists, the script checks that too.

```sh
hardware/pro-8000/verify.sh
CL1/Tools/zig build test-app -- PRO-800
```

If the sibling checkout is missing, create it locally with the following commands from the DAW repository root. These commands only prepare source files and build an unpacked image.

```sh
git clone -o upstream https://github.com/klaine/pro-8000.git ../Symbiosis-PRO-8000
git -C ../Symbiosis-PRO-8000 switch -c symbiosis/pro-8000 8e007450674e835f56824b70f57b86ef09c093db
git -C ../Symbiosis-PRO-8000 apply "$PWD/hardware/pro-8000/symbiosis.patch"
ZIG="$PWD/CL1/Tools/zig" ../Symbiosis-PRO-8000/scripts/build.sh --no-pack
hardware/pro-8000/verify.sh
```

Zig 0.17.1 built the parent image at 109,892 bytes and this one at 110,508 bytes. Snapshots add 232 bytes and the voice extension adds another 384 bytes, leaving 20,564 bytes within the 128 KiB image limit. This measures flash space. CPU timing and analog sound still need bench tests.

## Capture behavior

The player chooses **PRO-8000** and presses **READ A** or **READ B**. Nothing queries the synth on connect. The host sends one request to the unique PRO 800 USB destination. It checks the input port, endpoint, transaction token, layout, seven-bit data, shared values and time window. The firmware reports both layers in the same request, including the effective values of linked controls. The old single-layer command still reports raw settings for patch editing.

Each capture holds 28 knobs per layer and seven shared knobs. The blend uses 14-bit control positions, with each side available separately when versions or link masks differ. Switches, routes, tuning, sequencer data and the active program stay on the synth. To retain the mapped positions, save named A/B sounds and blends in **LIBRARY** or apply the desired values to a track and save the DAW session.

## Voice variation

The firmware adds two global controls. On a receiving MIDI channel, each accepts the four standard NRPN controller messages in the order CC 99, CC 98, CC 6, CC 38. The final two values are the high and low seven bits of the amount.

| Parameter | NRPN | CC 99 | CC 98 | Maximum variation |
| --- | ---: | ---: | ---: | --- |
| VCO A and B | 10624 | 83 | 0 | ±6 cents |
| Filter cutoff | 10625 | 83 | 1 | ±75 cents |

The offsets have a zero mean per bank of four voices and slew over 10 ms for a full-range adjustment. Zero bypasses the variation. Both trims reset on power-up and survive program changes in RAM. No stored calibration or patch bytes are modified.

A live snapshot on the current USB connection enables **SEND BOTH TRIMS**. Changing channels or USB devices cancels that eligibility. Reading a file never enables it. The DAW sends both trims in one endpoint-bound event only after a deliberate press. The preview and the last queued values do not confirm reception on hardware.

## Hardware tests still open

1. After verifying backups and recovery, check analog tuning and filter offsets on sustained unison notes, including a return to zero. Confirm the voice order and listening levels before testing held chords.
2. Compare the parent and branch with all eight voices, MIDI clock, controller automation and occasional snapshots. Record peak loop time, missed messages and note timing against the [upstream timing measurements](https://github.com/klaine/pro-8000/blob/8e007450674e835f56824b70f57b86ef09c093db/NOTES.md#timing-on-0105-2026-11-17).
