# Key placement in a delay loop

[Research index](../../../Research.md) · [Tide Relay 80](../../README.md)

## Setup

Select Dynamic, SYNC off, TIME MS 10, FEEDBACK 70, CROSS 0, CENTS 0, DRIVE 0, DUCK 100 and THRESH DB −36. Use MIX 100. Feed a steady key for at least 10 ms before the test pulse and keep it high through both repeats.

## Measure

At 48 kHz the first return falls 480 frames after the pulse and the second falls 960 frames after it. Record their peak levels with the key disconnected and DUCK 0 for a reference. Restore the key and DUCK 100. Repeat with a fresh instance in each route.

| ROUTE | First repeat | Later repeats |
| --- | --- | --- |
| Input | Reduced as it enters the memory | Start from the reduced input |
| Loop | Remains audible | Fall as the return to memory closes |
| Output | Reduced on playback | Continue inside memory under the quiet output |

To distinguish Input and Output by ear, increase TIME MS to 300, keep the key active for the first repeat and release it before the second. Use a short RELEASE MS. Listen for the stored echo coming back in Output. Measure the same window in Input.

[See the processor and tests](../../tide_relay.zig)
