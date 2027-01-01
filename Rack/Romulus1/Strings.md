# Romulus1 Strings

[Full panel · Romulus1 Strings](../../Docs/RackPanels.md#romulus1-strings)

[Analog cabinet](README.md) · [Strings project](Variations/Romulus1%20Strings.symbiosis) · [All instruments](../README.md)

Choose **Instruments → Romulus1 Strings** for a separate physical model of paired strings and a resonant soundboard. Select **Rack → 3U**, hold a note and raise the wheel to move from the strings toward the body. Pressure increases friction and shifts the body resonances.

![Romulus1 in the 3U rack](Preview/Strings-Rack.png)

[Lower panel detail](Preview/Strings.png)

## Variations

| Project | Try this |
| --- | --- |
| [Fir](Variations/Romulus1%20Fir.symbiosis) | Two courses an octave apart. Both drivers are off, so the strings decay while the key is held. |
| [Bell Metal](Variations/Romulus1%20Bell%20Metal.symbiosis) | A hard strike excites a fifth and a bright plate. Change Base Hz to move the metallic peaks independently of pitch. |
| [Kiln](Variations/Romulus1%20Kiln.symbiosis) | Lean into pressure for a grainy sustained texture. Bring down Width to hear how the strings combine in mono. |

## Follow the cables

- **Hammer** sends a decaying burst of filtered noise to both strings. Velocity sets the impact. Bow adds a sustained friction signal. Impact is a separate CV envelope.
- **String** models a vibrating loop with a fractional delay, dissipative feedback and a second read point for the pickup. Bend accepts ±1 for ±2 semitones. Force accepts external audio. Unplug Force to use the internal pluck. Driver adds a continuous sinusoidal force. Turn it off to hear free decay.
- **Bridge** mixes the courses, sends their difference to the sides and adds contact nonlinearity. Route Side separately for parallel processing.
- **Body** excites six damped modes per channel. Wood, Brass and Clay select designed frequency ratios. Spread separates the left and right resonances. Wet carries only the body response.

T60 is the nominal low-frequency decay time. The feedback gain per period is exp(−6.907755 / (T60 × frequency)), with time in seconds. Additional high-frequency loss, interpolation, saturation and the output envelope shorten the observed decay. The waveguide compensates approximately for the loop filter’s delay. Each String reserves its delay line when the device is created.

[Model source](../../src/rack/devices/romulus1/dsp.zig) · [Wiring](../../src/rack/devices/romulus1/strings.zig)

Run the cabinet and panel checks from the repository root with Zig 0.17.1.

~~~sh
zig build test-app -- Romulus1
~~~
