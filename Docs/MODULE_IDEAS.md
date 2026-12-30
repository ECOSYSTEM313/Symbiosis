# Ideas from open-source modules

Looked at on 2026-12-30 to find what the rack of Symbiosis lacks. We take ideas from this list, never code, panels or names. Every module is written in Zig, for our own interface. Loading VCV modules was considered in [VCV_RACK.md](VCV_RACK.md) and rejected.

This compares what the modules are said to do with what our rack has. The other modules were not run, and their code was not read.

## What the rack covers already

| Known elsewhere | What it does | In Symbiosis |
| --- | --- | --- |
| Plaits | Many sound engines behind three knobs | Chameleon |
| Rings, Elements | Struck and bowed resonators | Driftwood, Gossamer, Wind Harp |
| Clouds | Grains of what comes in | Pollen, Spectral Freeze |
| Marbles | Random gates and voltages that repeat | Dandelion, Centipede, Melody Walker |
| Tides, Stages | Slopes and envelopes of several stages | Foothills, Switchback, Quad Phase LFO |
| Warps | Two sounds that shape each other | Ring mod, Amethyst, Magpie |
| Clock modules | Swing, divisions, rhythms | Cicada, Euclid Seq |
| Sequential switches | One of several, step by step | Crossroads |
| Drum voices and step sequencers | Circuits of drum machines, rows of steps | [Drum modules](DRUM_MODULES.md) |
| Mixers with CV, split and merge | Levels by voltage, single voices of a cable | Tributary, River Delta, Confluence |
| Blocks that are ready to use | Small instruments with a chosen panel | [Premade modules](../README.md#premade-modules) |

## What was missing

The first four were built on 2026-12-30, in [bench.zig](../src/rack/bench.zig). Nobody has tried them by hand yet.

| Idea | Module | What is left |
| --- | --- | --- |
| A scope with jacks | Dual Scope | |
| A gate that tosses a coin | Coin Gate | |
| A recorder for voltages | Volt Recorder | |
| A clock that listens | Clock Multiplier | |

Still open: **a map of drum patterns.** Two knobs move between rhythms that resemble each other, and three more say how full kick, snare and hat are. The patterns must be our own, and they need to sound good, which is work for ears.

## Sources

- Mutable Instruments: [list of the open-source modules](https://pichenette.readthedocs.io/en/latest/modules/shelves/open_source/), [Grids](https://www.perfectcircuit.com/mutable-instruments-grids.html), [Marbles](https://www.musicradar.com/reviews/mutable-instruments-marbles)
- [Bogaudio](https://library.vcvrack.com/Bogaudio), [Impromptu Modular](https://library.vcvrack.com/ImpromptuModular) and [Befaco](https://library.vcvrack.com/Befaco) in the VCV library
- [Blocks Base](https://www.native-instruments.com/es/products/komplete/synths/reaktor-6-player/blocks-base/) and [Euro Reakt](https://www.behance.net/gallery/30075303/Euro-Reakt-for-Reaktor-6) for Reaktor
