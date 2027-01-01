# C3 Dynamics

Double-click **Open C3 Dynamics.command**. Five eight-second scenes repeat the same A3. A first held note loads the circuit. The next two hits arrive after 50 ms and 1.5 seconds of rest. Listen to the attack and the change in level between the two hits.

| Row | What to listen for |
|---|---|
| C2 static | The reference curve with all three dynamic controls at zero |
| Memory | A change in low-end shape and the beginning of the note |
| Sag | Reduced headroom under load, followed by recovery |
| Heat | Tone and gain that change over several seconds |
| C3 fitted | The combined response with Memory 59, Sag 83 and Heat 86 |

The synth has its own release. The scenes play continuously, so the circuit can still be warm when you change rows. The calibration lab uses matched initial conditions for numerical comparisons.

## Using it on a track

Find **C3 Dynamics** under **Drive** and load **CL1 → C3 Dynamics**. The preset starts at +12 dB drive and −8 dB output. The quieter demo instrument uses +24 and −20 dB. Adjust output as you turn up drive. The starter automates Memory, Sag and Heat. Use a fresh instance to explore those knobs freely.

- **Memory** subtracts a little of the recent signed signal from each channel before clipping. Listen on bass or an asymmetric waveform. The charge time is 12 ms.
- **Sag** lowers headroom when either side draws power. It reacts in 8 ms and recovers with a 165 ms time constant.
- **Heat** changes gain and clipping headroom over 2.4 seconds. Try a sustained chord followed by a quiet note.
- **Character** still controls the static junction tolerances. Circuit selects transistor or diode. The fitted dynamic preset was calibrated with the transistor setting.
- **Mix** blends with the dry path. Both paths have 15 samples of delay.

Zero the three dynamic controls to hear the equivalent C2 settings. Their internal state keeps following the signal, so bringing them back in restores the recent playing history. Each channel has its own capacitor. Sag and Heat share the stereo load without mixing audio across channels.

## Build

From the Symbiosis root on macOS, run the following.

```sh
CL1/Tools/zig build install -p zig-out/cl1-c3
CL1/Tools/install_presets.sh
CL1/Tools/zig build test-fx -Doptimize=Debug -- 'C3 Dynamics'
CL1/Tools/zig build test-app -Doptimize=Debug -- 'C3 Dynamics'
```

The [offline calibration notes](../../../CL1/docs/symbiosis/C3.md) live in the sibling CL1 repository. There is no recording or training in the device.
