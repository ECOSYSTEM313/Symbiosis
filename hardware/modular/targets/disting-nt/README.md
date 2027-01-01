# disting NT

The **Controls** page exposes the four exported macros in percent. Each
displayed default recalls the exact Lab setting, even when its value falls
between whole percentages. The
**Routing** page selects buses and an add or replace mode for each output.
When both outputs share a bus, it receives the stereo average and uses the
left mode. A normalized sample of 1 corresponds to 5 V on the bus.

| Device | Inputs | Default outputs |
| --- | --- | --- |
| Voice | Pitch on 1 and gate on 2 | Audio buses 13 and 14 |
| Effect | Left and right audio on 1 and 2 | Audio buses 13 and 14 |
| Control | CV on 1 and 2, pitch on 3, gate or reset on 4 | Internal CV buses 21 and 22 |

Pitch uses 55 Hz at 0 V and one octave per volt, limited to −1 to +7 octaves.
Gate opens at 2 V and closes below 1 V. Set the gate source to 0 for a held
gate. Route control outputs to the input of a second algorithm to hear their
effect. Keep DC signals away from your monitors.

## Build

Use GNU Arm Toolchain, GNU Make and the
[disting NT API](https://github.com/expertsleepersltd/distingNT_API/tree/33dc69f075e6a052e67a19d8be417174ee69735a).
The verified build used Arm GCC 13.3.Rel1 and API 17.

```sh
git clone https://github.com/expertsleepersltd/distingNT_API.git ../distingNT_API
git -C ../distingNT_API checkout 33dc69f075e6a052e67a19d8be417174ee69735a
make
```

For an existing SDK, run `make NT_API_PATH=/path/to/distingNT_API`. The
loadable object is `plugins/<device_id>.o`. Use compatible firmware and
follow its plug-in installation instructions. No installation happens
during the build.

The NT identifies algorithms by a four-character GUID derived from the
device ID. Keep the ID stable when updating a device. Give different
devices different IDs. If two exports produce the same GUID, assign one
its own four-character `NT_MULTICHAR` value in `plugin.cpp` before saving
presets. Check timing and available SRAM on your own module.

## Verification and source

Glass Reed, Tide Pool, Barnacle, Moth and Bloodhound were built as ARM
objects. A desktop callback test compared 7,680 stereo frames per algorithm
with its generated DSP. It used the SDK headers with the ARM memory-section
attribute disabled on macOS. Additional checks covered mono routing, in-place
buffers, gate thresholds and output modes. Module timing remains unmeasured.
The [Expert Sleepers API license](https://github.com/expertsleepersltd/distingNT_API/blob/33dc69f075e6a052e67a19d8be417174ee69735a/LICENSE)
lists MIT.
