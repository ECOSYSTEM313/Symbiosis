# Build a device from rack modules

Open [Faraday 1X](Faraday%201X/README.md) or [VIDAR E1](VIDAR%20E1/README.md) under **Instruments → Modular**. Both open as ordinary wired modules. For a blank design, use **Modules → Vintage circuits** and search for either family. The oscillator and gain stages are independent. Connect a gated amplifier before monitoring a free-running oscillator.

## Start with a small panel

Run [Install Workshop.command](Install%20Workshop.command) on macOS and reopen Symbiosis. The installer adds five files and skips names already in use. You can also copy them individually.

| Browser location | Files | Use |
| --- | --- | --- |
| Premade modules | Vowel Ladder, Folded Halo, Folded Ramp in `~/Music/Symbiosis/Premade` | Drag one into a rack and cable its exposed jacks. |
| Track preset arrow → Chain | Faraday 1X and VIDAR E1 in `~/Music/Symbiosis/Presets/Chains` | Select the chain and press **Add** for a playable new track. |

To try the hybrid, choose Folded Ramp and click **Open**. A curved saw oscillator runs through a triple wavefolder and a four-stage filter. Pitch uses one octave per unit around middle C. Modulation can be bipolar. Feed the Filter Sweep input from Contour Env. Send Out into Cell In and branch the same Env to Cell Env. Cable Voices Gate to Contour Gate and Voices Pitch to Core Pitch. Route Cell Out to the channel.

## Make one of your own

1. In the VIDAR E1 project select **Rack → 3U → Make a Module**. Click Mirrors, Orbit and Halo, then **Join**.
2. Click **Panel** and select Drive, Bias, Stage, Freq, Q, Mode, Center and Wet. Include Mirrors In and Fold, Orbit Freq and Ping, Halo Sweep and Halo Out. The framed controls and sockets will be on the front.
3. Click the name, give it a new title and choose **Fold**. Test the wheel and confirm the cables still work. **Open → Keep** saves the panel for future songs. **Split** separates its parts again.
4. For the whole MIDI track, open a device preset arrow, select **Chain**, enter a name and press **Keep**. This saves internal wiring and macro links. Use a project for clips and cross-track connections.

## Extend the Zig modules

[Shared primitives](../src/rack/devices/workbench/primitives.zig) expose oscillator, random, filter and gain functions. The two families each have a descriptor file, a per-lane DSP file and a named patch. The [adapter](../src/rack/devices/workbench/dsp.zig) smooths parameters, converts logarithmic values to physical units, and sums stereo inputs to mono at half gain per channel. It supplies up to five signals in each direction and eight controls per module. State is allocated at creation. Rewiring resets the affected circuit.

Use `Part.row_offset` to position a row relative to the track channel. Both cabinets use offsets 1 and 2. Use [the panel renderer](../src/rack/devices/workbench/panel.zig) for socket colors and control hit areas. Keep parameter order stable because saved automation and the front panels address it by index. The [cabinet tests](../src/rack/devices/cabinet_tests.zig) exercise project recall, control hit areas, chain playback, premade panel recall, slope behavior and finite output at three sample rates. Set `WRITE_BENCH=1` when running those tests to regenerate the example files.
