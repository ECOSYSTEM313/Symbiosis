# Minerva1

[Full panel · Minerva1](../../Docs/RackPanels.md#minerva1)

[Open the cabinet](Open%20Minerva1.command) · [Project](Minerva1.symbiosis) · [All instruments](../README.md)

Select **Rack → 3U**. Hold a chord, turn the wheel slowly and listen as the two oscillator pitches turn into sidebands. Raise pressure to open the filter. For a gentler sound, turn Relay’s Ring and Switch down and move each Arc’s Color toward zero.

![Minerva1 in the 3U rack](Preview/Minerva1-Rack.png)

[Lower panel detail](Preview/Minerva1.png)

## Variations

| Project | Try this |
| --- | --- |
| [Oxide](Variations/Minerva1%20Oxide.symbiosis) | Play short bass notes. Raise Skew on the upper oscillator and sweep Prism’s Hz. |
| [Glass Wire](Variations/Minerva1%20Glass%20Wire.symbiosis) | The second oscillator sits a twelfth up. Detune it while increasing Ring. |
| [Slow Current](Variations/Minerva1%20Slow%20Current.symbiosis) | Hold notes across several switches. Change A ms and B ms independently. |

## Follow the cables

- **Memory** supplies a four-stage voltage sequence, a triangle LFO and a sampled voltage. Gate restarts the sequence. An external clock advances it on rising edges. Source defaults to per-voice noise. Sample captures an edge, Track follows the input while the clock is high. Leak discharges the held value.
- **Arc** integrates the triangle through each comparator reversal and averages the waveform over the sample. Color moves from saw to triangle to pulse. Skew changes the relative ramp times. Age adds slow pitch drift. The starter uses two Arc instances.
- **Relay** blends the cores, switches between them with adjustable transition time and adds a nonlinear ring product. Product and Switch are available separately.
- **Prism** sweeps continuously from low-pass through band-pass to high-pass. The input is interpolated at twice the host rate. Each stereo channel has its own nonlinear filter integrators. The envelope opens both Prism and the final VCA.

To use the four steps for pitch, disconnect Step from Color and patch it to both Pitch inputs alongside the keyboard. Each slider adds its signed value divided by Division in octaves. Set Division to 12 for semitones or 19 for nineteen equal steps per octave.

## Model and checks

The [circuit notes](../../src/rack/devices/minerva1/Relay_EML.md) describe the supplied mono research model. The [rack implementation](../../src/rack/devices/minerva1/dsp.zig) uses its oscillator, control lag, sample memory, switch, ring and filter blocks. Its four-voice signal path and 2× filter differ from the standalone 4× reference voice. The CSV measures the filter core alone. Hardware calibration remains open.

Using Zig 0.17.1 from the repository root, run the following checks.

~~~sh
zig build test-app -- Minerva1
cd src/rack/devices/minerva1
zig test eml.zig
zig run bench.zig | diff - response.csv
~~~
