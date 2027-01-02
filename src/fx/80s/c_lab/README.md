# Testing a parallel C implementation

[80s FX](../README.md) · [C interface](edge.h) · [C11 model](edge.c) · [Comparison](../parallel.zig) · [Plug-in bridge](../ECOFX4/ecofx.h)

A C programmer can prototype one stage independently and compare it sample for sample with the native Zig implementation. The first fixture is the input and output electronics of the four-slot Plus profile with all four slots bypassed.

From the Symbiosis root, run `CL1/Tools/zig build test-ecofx-c`. This generates Zig bindings from the C header under `zig-out/ecofx4`, compiles the comparison and separately tests the source-built plug-in. The DAW needs neither the test executable nor the C reference path.

## Contract

1. Own one `EdgePair` per stereo stream. Before playback call `edge_init` with a supported rate (8–384 kHz), nonnegative source impedance and load impedance in ohms. A load of zero selects an open circuit.
2. Call `edge_run` with interleaved stereo doubles. The count is stereo frames. Use separate buffers or exactly the same pointer. Partial overlap is unsupported. State persists until reinitialization.
3. For a new circuit, add its C header, independent implementation and matching deterministic Zig fixture. Include impulse, steady-state, overload, silence and malformed-input tests. Change block boundaries without resetting history. Keep heap allocation and file access outside the process function.
4. Keep differences from the electrical model separate from errors at the plug-in boundary. A passing C/Zig comparison says nothing about calibration against a physical unit.

The reference compares 4,096 stereo frames at 32, 44.1, 48, 96 and 192 kHz. It cycles through 1, 17, 64 and 127 frames, alternating in-place and separate output. Three source/load pairs cover the open input test, 600 Ω into 100 kΩ and 10 kΩ into 10 kΩ. The peak tolerance is 1.01 signed 16-bit steps and RMS must remain below 0.000001 full scale.

For a complete external effect use the [C host example](../ECOFX4/smoke.c). The independent C converter and the plug-in ABI serve different purposes. The plug-in calls the Zig engine through its C interface.
