# Traveler 01

[Full panel · Traveler 01](../../../Docs/PolyPanels.md#traveler-01)

[Open Transit](Open%20Traveler.command) · [Compact](Panel.png) · [Full panel](Expanded.png) · [Poly hub](../README.md)

Search **Traveler** under Instruments or double-click **Traveler Transit** in **Poly → Pad**. Click **Expand** at the top left of the device. Hold a chord and move the four Orchestra faders. Turn Violin and Cello down to hear the oscillator pair in isolation. Press Escape to return to the compact device.

![Traveler 01 expanded editor](Expanded.png)

## Three starting points

1. **Digital strings.** Load Transit. Switch Engine between Bit and Steps. Bit averages a 32-step ramp over each sample. Steps uses 15 ramp levels and a stepped triangle. Timer selects continuous tuning or an integer counter. In Count mode the modeled divider is rounded from 125000 divided by the target frequency. Try slowly turning Fine in an upper octave.
2. **Dual-filter lead.** Load Spire. Cutoff sets the upper low-pass filter. Slope selects one or two two-pole stages. Lower sets the second filter's starting frequency. Mode chooses high-pass, band-pass or saturated band-pass. Set Route to LP > X, X > LP or Split to hear the two orders and the parallel blend. Q controls the second filter's resonance. The Bit route uses a separate four-pole filter with Warm and Clear chip settings.
3. **Electric piano and orchestra.** Load Ivory. Strike sets the piano decay in milliseconds. Apply pressure to bring out the piano overtones and swell the orchestra. Touch sets the direction and depth. Raise Brass for a separate ladder-filtered layer and Shade for more upper harmonics. Switch Ensemble to Dual for a second modulation rate. Use the ORCH page in compact view to reach both routing and orchestra controls.

## Programs

| Program | Role | Character |
| --- | --- | --- |
| [Transit](Sounds/Traveler%20Transit.symbiosis) | Pad | Broad violin and cello ensemble, slow attack |
| [Lagoon](Sounds/Traveler%20Lagoon.symbiosis) | Pad | Parallel low-pass and band-pass with stepped oscillators |
| [Ivory](Sounds/Traveler%20Ivory.symbiosis) | Pad | Struck piano with a quiet string sustain |
| [Spire](Sounds/Traveler%20Spire.symbiosis) | Lead | Solo glide into a driven band-pass |
| [Torch](Sounds/Traveler%20Torch.symbiosis) | Lead | Eight-card brass unison |
| [Steps](Sounds/Traveler%20Steps.symbiosis) | Arp | Bouncing pairs and short piano accents |
| [Flight](Sounds/Traveler%20Flight.symbiosis) | Arp | Fast ascending fifths with high-pass first |
| [Vapor](Sounds/Traveler%20Vapor.symbiosis) | Bass | Sub oscillator and low brass |

## Modeling scope

The [Traveler voice](../../../src/instruments/poly/traveler.zig) combines ideas from the supplied Crumar Bit, DS, Spirit, Performer and Orchestrator notes. It uses the shared [eight-card allocator and controls](../../../src/instruments/poly/engine.zig) and [ensemble](../../../src/instruments/poly/circuits.zig). The oscillator pair follows pitch bend and glide. The orchestra follows the nearest tuned key at note onset, with shared vibrato. Its twelve continuously running pitch-class clocks feed octave-related taps for the entire instrument. Each layer uses the active voice's amplifier envelope. The piano is a decaying harmonic model.

This interpretation has eight voice cards and has not been calibrated against original hardware. The split routing is a parallel filter blend. The upper and lower filters share the contour, with a limited sweep on the lower section.
