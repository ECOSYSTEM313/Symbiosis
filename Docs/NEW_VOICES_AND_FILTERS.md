# Voices, odd filters and faceplates

What was built on 2026-12-30 from [EXP/research.md](EXP/research.md), [EXP/filter.md](EXP/filter.md) and a pasted design for a choir. The code in those notes was written for an interface that Symbiosis does not have, so none of it was used. The ideas and the published figures were. **Nobody has tuned any of this by ear or compared it with hardware.**

## New modules

| Module | Sort | What it is | Code |
| --- | --- | --- | --- |
| Tumbleweed 27 | Oscillator | Rössler and driven Duffing, held at the pitch | [chaos.zig](../src/synth/chaos.zig) |
| Lark 25 | Oscillator | A choir voice: glottis, breath, four resonators, a path of four vowels | [choir.zig](../src/synth/choir.zig) |
| Ammonite 26 | Oscillator | Diode sine, ramp to pulse, triangle over square to saw, flattened triangle with spikes, a stepped eight-bit table | [early.zig](../src/synth/early.zig) |
| Icicle F55 | Filter | All-pass lattice, Möbius orbit, Volterra and Duffing | [odd.zig](../src/synth/odd.zig) |
| Resin F56 | Filter | A coil and capacitor with diodes, or four tuned bells | [odd.zig](../src/synth/odd.zig) |
| Mangrove F57 | Filter | Variable Q with four outputs and held gain | [odd.zig](../src/synth/odd.zig) |
| Toad F58 | Filter | A vactrol gate with a resonant peak | [odd.zig](../src/synth/odd.zig) |
| Walrus F59 | Filter | A state-variable filter with its drive in the loop, or a pair | [odd.zig](../src/synth/odd.zig) |
| Shale F60 | Filter | An early four-stage ladder, or diodes with a band pass beside them | [odd.zig](../src/synth/odd.zig) |
| Lamprey F61 | Filter | A diode ladder that whistles | [odd.zig](../src/synth/odd.zig) |
| Rainfall T12 | Effect | A delay of sixteen bands | [quarry.zig](../src/rack/quarry.zig) |
| Butte | Control | Attack, on, decay, off, once or round and round | [quarry.zig](../src/rack/quarry.zig) |
| Metal Fold X2 | Drum | Six oscillators, spread, shaped and folded | [boar.zig](../src/drums/boar.zig) |

## What the rack had already

| In the notes | Module |
| --- | --- |
| Pulsar and FOF | Katydid |
| Scanned synthesis | Opal |
| Wave folder into a resonating body | Fiddlehead into Driftwood |
| CD4069 inverter filters | the filters Zorya F51 and Mimosa F52, and Flux |
| Diode bridge | Nunki F53 |
| Multimode OTA | Mira F45 |
| Diode ladder | Pluto1 Diode |
| Two-pole with resonant feedback | Rhea F48 |
| IR3109 four-pole | Pluto1 OTA |
| Transistor ladder | Vesta1 Ladder |
| Modal resonator | Driftwood |
| Double scroll | Whirlpool, as a voltage |
| Vactrol low-pass gate | Lumen E19 |
| Complex oscillator | Lyrebird |
| Pin matrix | Braided River |
| Stepped wavetables | the wavetable synth, with Pollux F44 behind it |

Shale switches between a four-stage ladder and diodes with a parallel band pass. Lamprey models a resonant diode ladder. For eight-bit table stepping, use the fifth model of Ammonite.

## Faceplates

**FACEPLATES** above the rack stands the modules as hardware does: all of one height, the knobs above each other, the inputs below them and the outputs on their own plate at the foot, between rails. It is remembered for the next start. Modules with a picture or a layout of their own keep their two lines of knobs. The drawings are ours.

## Poly synths

The voice engines in [poly/polymodel.md](poly/polymodel.md) are built as eight patches of rack modules, in [polys.zig](../src/app/polys.zig): Hornbill, Stork, Fjord, Monsoon, Tidepool, Baobab, Firefly and Lantern. The layered one of them was there already, as Condor. They are patches, so they sound as close as the modules we have allow, and they are no models of single circuits. Nobody has tuned them by ear.
