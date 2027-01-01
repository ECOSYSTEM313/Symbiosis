# Primo1

[Full panel · Primo1](../../Docs/RackPanels.md#primo1)

Try the second Flint in **Raw** mode and turn Reset up while playing high notes. The capacitor spends longer discharging and the tuning flattens. **Trim** compensates for that time at 25 °C. Move Temp C on just one oscillator for slow beating. The wheel changes pulse width and ring mix. Pressure opens the filter and lifts the contour.

Build with `CL1/Tools/zig build install` from the Symbiosis repository on macOS. Double-click [Open Primo1](Open%20Primo1.command) or load **Primo1** from Instruments on a MIDI track. Select **Rack → 3U**. The [starter](Primo1.symbiosis) has four note lanes and an empty clip.

![Wired Primo1 cabinet](Preview/Primo1.png)

## Starting sounds

- [Solder](Variations/Primo1%20Solder.symbiosis) pairs a lower triangle blend with a quick resonant sweep. Set Voices to Mono for bass.
- [Copper Rain](Variations/Primo1%20Copper%20Rain.symbiosis) uses raw timing, a fifth and a noisy ring product. Try the Band output directly into Lift.
- [Moss](Variations/Primo1%20Moss.symbiosis) spreads a triangle and a narrow pulse across the stereo field with a slower attack.

## Repatching

| Card | What to try |
| --- | --- |
| Flint ×2 | Shape moves from triangle through saw to pulse. Width and PWM control the pulse comparator. Pitch is exponential in octaves. The linear FM jack adds a fraction of the tuned frequency. Reset sets discharge resistance in ohms. |
| Forge | Spread pans the two sources oppositely. Color sets noise bandwidth. Product gives the raw multiplication before the drive stage. |
| Flux | Mode sweeps from low through band to high pass. All three taps are also available together. Sweep controls bipolar envelope depth. Wear reduces the input amplifier's bandwidth and slew rate. |
| Charge | Adjust RC times in milliseconds. Curve reshapes the output. Inv provides negative modulation and Gate passes a clean on/off signal. |
| Lift | One full CV unit corresponds to 5 V. Set Drive to zero for linear gain. Law selects unity or +3 dB. Bias can hold the amplifier open after release. |

## Engineering scope

The [notebook](primo1.md) supplied the timing and gain models. The [native cards](../../src/rack/devices/primo1/) integrate the charging ramp and exponential reset across sample boundaries and remove their cycle mean. The state-variable filter uses two interpolated substeps, a trapezoidal solve and a matched amplifier pole. The temperature coefficient, wear and rail limits are simulation parameters without hardware calibration. Run `CL1/Tools/zig test src/rack/devices/primo1/circuits.zig` for standalone checks.
