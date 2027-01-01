# C2 Saturation

Double-click **Open C2 Saturation.command** in the CL1 folder. Play Dry, Transistor and Diode in turn. All three rows use the same sustained A3, velocity and instrument settings. Transistor rounds off at a nearly fixed ceiling. Diode lets the peaks keep rising with drive. The starter automates Circuit and Mix, so insert a fresh device to turn those knobs freely.

## In a project

1. Find **C2 Saturation** under **Drive**. Load either CL1 preset from its preset browser.
2. Begin with **Drive DB** at 0 and increase it while matching the level with **Out DB**. Compare at similar loudness. The presets start at +12 dB drive and −8 dB output. The quieter test note in the starter uses +24 dB drive and −22 dB output to bring out the different curves at a similar RMS level.
3. Turn **Character** down to hear the nominal symmetric circuit. Raise it to apply the fitted component differences. **Mix** at zero gives you the dry signal.
4. **Pos Start** and **Neg Start** move the clipping threshold of each polarity. **Pos Knee** and **Neg Knee** control how gradually the curve turns. The numbers represent thousandths of the allowed component deviation. For a symmetrical transfer, match the two Start settings and the two Knee settings.
5. Listen to a steady bass note while changing one Start knob. Unequal thresholds produce even harmonics. The wet path removes DC after saturation.

The two modes share the same fitted component settings to make comparison easier. Both use 2× oversampling and report 15 samples of latency. The dry path has the same delay. The neural estimator runs during offline calibration only. The presets were made from simulated junctions. They do not model thermal drift or power-supply recovery.

## Build and check

From Symbiosis, run the following on macOS.

```sh
CL1/Tools/zig build install -p zig-out/cl1-c2
CL1/Tools/install_presets.sh
CL1/Tools/zig build test-fx -Doptimize=Debug -- 'C2 Saturation'
CL1/Tools/zig build test-app -Doptimize=Debug -- 'C2 Saturation'
```

The CL1 repository contains the [offline lab and profile format](../../../CL1/docs/symbiosis/C2.md) when both repositories share a parent directory.
