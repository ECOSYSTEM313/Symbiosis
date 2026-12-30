# Ideas from open-source modules

Looked at on 2026-12-30 to find what the rack of Symbiosis lacks. We take ideas from this list, never code, panels or names. Every module is written in Zig, for our own interface. Loading VCV modules was considered in [VCV_RACK.md](VCV_RACK.md) and rejected.

This compares what the modules are said to do with what our rack has. The other modules were not run, and their code was not read.

## What the rack covers already

| Known elsewhere | What it does | In Symbiosis |
| --- | --- | --- |
| Plaits | Many sound engines behind three knobs | Chameleon |
| Rings, Elements | Struck and bowed resonators | Driftwood, Gossamer, Wind Harp |
| Clouds | Grains of what comes in | Pollen, Hoarfrost |
| Marbles | Random gates and voltages that repeat | Dandelion, Centipede, Bowerbird |
| Tides, Stages | Slopes and envelopes of several stages | Foothills, Switchback, Water Strider |
| Warps | Two sounds that shape each other | Ring mod, Amethyst, Magpie |
| Clock modules | Swing, divisions, rhythms | Cicada, Euclid Seq |
| Sequential switches | One of several, step by step | Crossroads |
| Drum voices and step sequencers | Circuits of drum machines, rows of steps | [Drum modules](DRUM_MODULES.md) |
| Mixers with CV, split and merge | Levels by voltage, single voices of a cable | Tributary, River Delta, Confluence |
| Blocks that are ready to use | Small instruments with a chosen panel | [Premade modules](../README.md#premade-modules) |

## What is missing, in this order

1. **A scope with jacks.** There is no module that shows a voltage. Two traces, a trigger, a tuner for pitch and the value as a number would help with every patch. Emerald only shows the spectra of tracks.
2. **A gate that tosses a coin.** One gate goes in and comes out at one of two jacks, by chance or by voltage. Dandelion makes random gates of its own, but cannot sort those of others.
3. **A recorder for voltages.** Turn a knob, and the module repeats the movement in time with the song, forward, backward or at another speed. Curve Lab and Crawler are drawn, not played.
4. **A clock that listens.** It measures the gates that come in, multiplies them and delays each output. Cicada only divides an incoming clock.
5. **A map of drum patterns.** Two knobs move between rhythms that resemble each other, and three more say how full kick, snare and hat are. The patterns must be our own.

The first four are small. The map needs patterns that sound good, which is work for ears.

## Sources

- Mutable Instruments: [list of the open-source modules](https://pichenette.readthedocs.io/en/latest/modules/shelves/open_source/), [Grids](https://www.perfectcircuit.com/mutable-instruments-grids.html), [Marbles](https://www.musicradar.com/reviews/mutable-instruments-marbles)
- [Bogaudio](https://library.vcvrack.com/Bogaudio), [Impromptu Modular](https://library.vcvrack.com/ImpromptuModular) and [Befaco](https://library.vcvrack.com/Befaco) in the VCV library
- [Blocks Base](https://www.native-instruments.com/es/products/komplete/synths/reaktor-6-player/blocks-base/) and [Euro Reakt](https://www.behance.net/gallery/30075303/Euro-Reakt-for-Reaktor-6) for Reaktor
