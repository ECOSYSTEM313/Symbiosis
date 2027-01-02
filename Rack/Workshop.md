# Build a device from rack modules

Open [Faraday 1X](Faraday%201X/README.md) or [VIDAR E1](VIDAR%20E1/README.md) under **Instruments → Modular**. Both open as ordinary wired modules. For a blank design, use **Modules → Vintage circuits** and search for either family. The oscillator and gain stages are independent. Connect a gated amplifier before monitoring a free-running oscillator.

## Start with a small panel

Run [Install Workshop.command](Install%20Workshop.command) on macOS and reopen Symbiosis. The installer adds twenty-six files and skips names already in use. You can also copy them individually.

| Browser location | Files | Use |
| --- | --- | --- |
| Premade modules | Formant Loom, Moving Glass, Charge Wheel, Fourfold, Ink Reader, Reel Room, Iris Stack, Copper Sub, Stellar Cross, Vowel Ladder, Folded Halo and Folded Ramp in `~/Music/Symbiosis/Premade` | Drag one into a rack and cable its exposed jacks. |
| Track preset arrow → Chain | All fourteen cabinet chains in `~/Music/Symbiosis/Presets/Chains` | Select the chain and press **Add** for a playable new track. |

To try the hybrid, choose Folded Ramp and click **Open**. A curved saw oscillator runs through a triple wavefolder and a four-stage filter. Pitch uses one octave per unit around middle C. Modulation can be bipolar. Feed the Filter Sweep input from Contour Env. Send Out into Cell In and branch the same Env to Cell Env. Cable Voices Gate to Contour Gate and Voices Pitch to Core Pitch. Route Cell Out to the channel.

## Mono bass and circuit modeling

[Witch King](Witch%20King/README.md) includes five playable Mono chains. Combine Source, Strike and Forge with BODE 21 patches. Hive shows how Colony and Crossbar control pitch, accent and waveform routing. Set `WRITE_WITCH_KING=1` in the cabinet tests to generate the projects and chains. [Circuit Bench](../Docs/CircuitBench.md) in Studio turns connected resistors and capacitors into a Protein effect.

## Spectral processing and clocked voltages

[BODE 21](BODE%2021/README.md) includes Formant Loom for vocoding, Moving Glass for shifting and phasing, Charge Wheel for switched filtering and Fourfold for four delayed pitches. Patch Fourfold to a gated amplifier. Set `WRITE_BODE=1` in the cabinet tests to regenerate all four panels and three cabinets with their chains.

## Optical controls and tape

[Daphne EX](Daphne%20EX/README.md) supplies Ink Reader for control signals and Reel Room for audio. Connect Ink Reader Shape to Reel Room Speed for changing delays. Open the panels to see their internal connections.

## DIY collection

[Digitalis X](Digitalis%20X/README.md) · [Substation 01](Substation%2001/README.md) · [Scorpio 900](Scorpio%20900/README.md)

| Premade | Internal wiring | First input |
| --- | --- | --- |
| Iris Stack | Alloy → Iris | Audio |
| Copper Sub | Ramp → Rail → Weight | Pitch CV |
| Stellar Cross | Cross → Compass | Audio |

These three cabinets add 20 individually patchable modules. Choose **Open** on a premade to see its wiring. Send Copper Sub through an envelope-controlled amplifier because the oscillator runs continuously.

## Make one of your own

1. In the VIDAR E1 project select **Rack → 3U → Make a Module**. Click Mirrors, Orbit and Halo, then **Join**.
2. Click **Panel** and select Drive, Bias, Stage, Freq, Q, Mode, Center and Wet. Include Mirrors In and Fold, Orbit Freq and Ping, Halo Sweep and Halo Out. The framed controls and sockets will be on the front.
3. Click the name, give it a new title and choose **Fold**. Test the wheel and confirm the cables still work. **Open → Keep** saves the panel for future songs. **Split** separates its parts again.
4. For the whole MIDI track, open a device preset arrow, select **Chain**, enter a name and press **Keep**. This saves internal wiring and macro links. Use a project for clips and cross-track connections.

## Extend the Zig modules

[Shared primitives](../src/rack/devices/workbench/primitives.zig) expose oscillator, random, filter and gain functions. The eight families each have a descriptor file, a per-lane DSP file and a named patch. The [adapter](../src/rack/devices/workbench/dsp.zig) smooths parameters, converts logarithmic values to physical units, and sums stereo inputs to mono at half gain per channel. It supplies up to five signals in each direction and eight standard controls per module. Prism and Voiceprint add sixteen band controls each. State is allocated at creation. Rewiring resets the affected circuit.

Use `Part.row_offset` to position a row relative to the track channel. The cabinets use offsets 1 and 2. Use [the panel renderer](../src/rack/devices/workbench/panel.zig) for socket colors and control hit areas. Keep parameter order stable because saved automation and the front panels address it by index. The [cabinet tests](../src/rack/devices/cabinet_tests.zig) exercise project recall, control hit areas, chain playback, premade panel recall, slope behavior and finite output at three sample rates. Set `WRITE_BENCH=1` when running those tests to regenerate Faraday and VIDAR. Use `WRITE_DIY=1` for Digitalis, Substation and Scorpio.

Set `WRITE_DAPHNE=1` for the Daphne EX cabinet, track chain and two premade panels.
