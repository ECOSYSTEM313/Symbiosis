# Symbiosis

A clip-based music workstation in which every track is a modular rack. Written in Zig for macOS.

It has one MIDI track with a built-in sequencer, clips of any length, MIDI in and out, and a rack of modules that you patch with cables. The clip grid, more tracks, audio clips, the timeline and saving come next.

```sh
zig build -Doptimize=ReleaseSafe   # zig-out/Symbiosis.app, needs Zig 0.17.1
zig build run                      # open the window
zig build test                     # every test
zig build run -- render out.wav 8 house
```

## The rack

- **Cables:** drag from jack to jack. Pull a cable out at its input. Jacks where it fits light up.
- **Knobs:** drag up or right. Double-click for the initial value.
- **Modules:** add them with **+ MODULE**, move them by their title, remove them with **×**. Scroll or drag the background to see the rest of the rack.

| Module | What it does |
| --- | --- |
| MIDI track | The clip's notes and the keys you play, on one jack for each lane and one for all |
| Voices | Turns notes into pitch, gate and velocity, for up to 8 voices with glide |
| Analog, FM, 3D, Wavetable, Terrain, Granular, String osc | The oscillators of [GLIESE_710](https://github.com/deastrobooking/GLIESE_710). Each has jacks for pitch, gate, FM and one setting of its own |
| Filter | GLIESE_710's 31 filter models |
| ADSR, Amp, Mix, Delay | Envelope, level, sum and echo |
| Grain | A granular instrument with drums |

One cable carries up to 8 voices. Pitch is one unit per octave with 0 at middle C, and gates run from 0 to 1.

## The clip

The panel below the rack edits the open clip. The sequencer writes the coloured notes, and the notes that you record are white.

- **1 2 … +** starts a clip on the next bar, or creates one.
- **← →** changes the style, **NEW SEED** writes a new pattern, and **SEQUENCER** turns the pattern off so that only your notes play.
- **Length:** drag the handle in the ruler, or use the buttons. It goes from one sixteenth to 64 bars. A length that is no multiple of the pattern starts the pattern again each time around.
- **● REC** records what you play into the clip, over what is there. **SNAP 16** moves the starts to sixteenths.

**Space** plays and stops, **R** records, **N** writes a new seed, and **Left** and **Right** change the style.

## MIDI

**IN** steps through all devices, each device alone, and none. **KEYS →** chooses the lane that your keys play. **OUT** steps through the port "Symbiosis", which other programs can listen to, each device, and none. Melody, bass and chords go to channels 1 to 3 and drums to channel 10.

## How it works

| Folder | Contents |
| --- | --- |
| [src/rack](src/rack) | Signals, modules, the MIDI track, the patch and its compiled plan, and the engine shared with the audio thread |
| [src/synth](src/synth) | The oscillators, filters and envelope, ported from GLIESE_710 |
| [src/app](src/app) | The project, Core Audio, CoreMIDI, the interface and the Mac window |
| [src/chrono](src/chrono) | The sequencer's patterns and generators |
| [src/grain](src/grain) | Grain's voice engine |

- **A patch compiles to a plan.** Editing cables never touches what is playing. The main thread compiles a new plan and the audio thread changes over at its next block.
- **Feedback works.** Modules run 64 frames at a time in the order of their cables. Modules in a loop run one frame at a time, and the cable that closes the loop adds one sample.
- **The audio thread never waits, allocates or frees.** MIDI has a thread of its own, and notes carry the time at which they are heard.
- **A silent rack rests.** After ten seconds of silence while stopped, the modules pause until a key, a knob, a cable or Play wakes them.
- **The sound is checked against the original.** [tests/gliese-710.txt](tests/gliese-710.txt) holds the output of GLIESE_710 for 374 settings, written by [tests/gliese-710.cpp](tests/gliese-710.cpp).

## Limits

- Projects cannot be saved.
- Recorded notes can be cleared, but not edited one by one.
- Pitch bend and the modulation wheel are ignored. There is no MIDI clock.
- The Granular osc plays its built-in sound and cannot load a sample. The FM osc has one wave and one envelope for all ten operators.
- The song always starts from the beginning.

## Licence

Symbiosis is [AGPL-3.0](LICENSE). Grain's sources are [Apache-2.0](src/grain/LICENSE). The typeface has [its own licence](src/app/assets/FONT-LICENSE.txt).
