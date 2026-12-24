# Symbiosis

A clip-based music workstation in which every track is a modular rack. Written in Zig for macOS.

It has up to eight MIDI tracks with a built-in sequencer, a grid of clips of any length, a mixer, MIDI in and out, and a rack of modules that you patch with cables: oscillators, filters, a drum rack with fifteen drum synths, and the Audio Unit plugins on your Mac. Audio clips, the timeline and undo come next.

```sh
zig build -Doptimize=ReleaseSafe   # zig-out/Symbiosis.app, needs Zig 0.17.1
zig build run                      # open the window
zig build test                     # every test
zig build run -- render out.wav 8 house
zig build run -- render out.wav 8 song.symbiosis
```

**Tab** switches between the grid and the rack. The clip editor below them stays. Projects are saved from the **File** menu.

## The grid

Each column is a track, each row a scene, and below every track are the level, side, mute, solo and meter of its channel.

- **▶** on a clip launches it on the next bar, **▶** in the SCENES column launches a whole row, and **■ STOP** ends a track.
- Click a place to open it below, and double-click an empty one for a new clip. Drag a clip to move it.
- **+ SYNTH** adds a track with an oscillator, a filter and an envelope. **+ DRUMS** adds one with a drum rack.
- Double-click the head of a track to see its modules.
- **EFFECTS**, beside the mixer, shows the effects of each track in the order of the sound. **+ EFFECT** adds one at the end. Drag one up, down or to another track, click its dot to switch it off, and double-click it for its settings. Scroll when there are more than three.

## The rack

- **Cables:** drag from jack to jack. Pull a cable out at its input. Jacks where it fits light up.
- **Knobs:** drag up or right. Double-click for the initial value.
- **Modules:** add them with **+ MODULE**, move them by their title, remove them with **×**. Scroll or drag the background to see the rest of the rack.

| Module | What it does |
| --- | --- |
| MIDI track | The clip's notes and the keys you play, on one jack for each lane and one for all |
| Voices | Turns notes into pitch, gate and velocity, for up to 8 voices with glide |
| Analog, FM, 3D, Wavetable, Terrain, Granular, String osc | The oscillators of [GLIESE_710](https://github.com/deastrobooking/GLIESE_710). Each has jacks for pitch, gate, FM and one setting of its own |
| Chip osc | Nine sound chips: SN76489, AY-3-8910, NES, SID, POKEY, OPL2, Game Boy, SCC and VRC6. **CHORD**, **VOLUME**, **DUTY SEQ** and **BEND** are short sequences that start with the gate and run at **SEQ HZ**. **CLOCK** and **BITS** make it rougher |
| Arcade FM osc | Nine FM chips with 2, 4 or 6 operators, from the YM2151 to the DX7, in eight arrangements. Each operator has a level, a ratio and a fade of its own |
| Filter | GLIESE_710's 31 filter models |
| Z1 filter | 20 more: both SID chips, ladders after the Junos, Jupiters and Prophets, acid, formant and comb |
| ADSR, Amp, Mix, Delay | Envelope, level, sum and echo |
| LFO | 36 slow shapes, free or in time with the song. A gate on **Reset** starts them again, for each voice on its own |
| The effects | See below |
| Color | Tubes, transistors and transformer iron, in eight models |
| Transient | Makes the start of a sound stronger or softer. **Hit** sends a signal at each start |
| Plugin | An Audio Unit. See below |
| Grain | A granular instrument with drums |
| Channel | What the mixer of the grid turns |
| Drum rack | 16 pads for the keys 36 to 51, each with a drum synth |
| The drum synths | See below. Each also works on its own, with jacks for notes, gate and velocity |

One cable carries up to 8 voices. Pitch is one unit per octave with 0 at middle C, and gates run from 0 to 1.

LFO, Color and Transient come from [Spectre-Filter](https://github.com/deastrobooking/Spectre-Filter). Chip osc, Arcade FM osc and Z1 filter come from [Z1](https://github.com/deastrobooking/Z1).

## Effects

An effect from **+ MODULE** goes between the open track and its channel, so it is heard at once. The next one follows it. Pull the cables to put it somewhere else. When you remove one, the cables on both sides are joined. The dot in its title switches it off and on.

| Effect | What it does |
| --- | --- |
| EQ 8, EQ 3 | Eight bands of any type, with cuts of 12 or 48 dB per octave. Three bands with switches to cut each |
| Auto filter | Moved by the level of the sound and by a slow wave |
| Utility | Level, width, side, mono bass, swapped or inverted channels |
| Compressor, Gate | With a jack for a side chain, and one that sends what they do as CV |
| Limiter | Looks 1.5 to 6 ms ahead, so nothing passes **CEILING** |
| Multiband | Presses three bands down from above and lifts them from below |
| Drum bus | Drive, crunch, transients and a low boom |
| Saturator, Pedal | Eight curves. Overdrive, distortion and fuzz with tone controls |
| Crusher, Erosion | Fewer bits and samples. Noise or a tone that roughens the sound |
| Chorus | Chorus, string ensemble, vibrato, a wide one that hardly wavers, and a choir of several voices |
| Flanger | Classic, through zero, or rising or falling without end. Free or in time with the song |
| Phaser | Up to twelve notches |
| Auto pan, Freq shifter | Pan or tremolo. Shifts every overtone by the same number of hertz, or rings |
| Echo | In time or free, ping pong, worn tape, and ducked by the sound itself |
| Twin delay | A time of its own for each side, as a clean, tape, bucket brigade or sampler delay. **HOLD** keeps what is in it, and it can play backwards |
| Reverb | Up to a minute long, and **FREEZE** holds it |
| Crystal Caves | 14 rooms from [Crystal Caves](https://github.com/deastrobooking/Crystal-Caves), among them halls, plates, a spring and a neural one, with shimmer, freeze, gated and reversed tails, ducking, dynamics and EQ |
| Wolf 16 echo | The 16-bit memory echo and the reverb of [Wolf 16](https://github.com/deastrobooking/Wolf-16-Sampler) |
| Box Elder bus | The ageing, crossed modulation, filter, delay and reverb of [Box Elder](https://github.com/deastrobooking/Box_Elder)'s drums |
| Beat repeat | Repeats slices in time with the song. A gate on **Hold** repeats for as long as it lasts |
| Resonators, Body | Five tuned strings. A string, beam, marimba, membrane, plate or pipe that the sound strikes. **Pitch** plays them |
| Vocoder | Up to 40 bands. **Voice** speaks through **In**, through noise or through its own saws |
| Z1 chain | The chorus, echo, reverb and distortion of Z1 |

Color, Transient and Delay are in the same part of the menu. Delay comes without cables, because it has no dry sound.

## Plugins

**+ MODULE** and then **PLUGINS →** lists the Audio Unit effects (blue) and instruments (orange) that are installed. Type to search, and click one to load it as a module.

- **WINDOW** opens the plugin's own window.
- **Knobs:** the last eight knobs turn parameters of the plugin, at first its first eight. Click the name of a knob and move a control in the plugin's window to give the knob that parameter. Click the name again to cancel.
- **CV 1** and **CV 2** move the first two of those knobs, as far as **CV 1 AMT** and **CV 2 AMT** say.
- **Notes** plays instruments, and effects that listen to MIDI.
- A project keeps the state of its plugins. If one is not installed, its module says **MISSING** and keeps its settings, its state and its cables until it is.
- A plugin in a feedback loop adds 64 frames to the loop.

## Drums

A click on a pad plays it and shows its settings. The arrows put another synth on it or leave it empty. **LEVEL** and **PAN** belong to the pad. A hit silences the other pads with the same **CHOKE** number, as a closed hi-hat does with an open one. Drum keys outside the 16 go to a pad like them.

All fifteen synths are ports of plug-ins by the same author:

| Synth | Sound |
| --- | --- |
| [Vampyre](https://github.com/deastrobooking/VAMPYRE) | Kick on a low-pass gate |
| [Mutant Snare](https://github.com/deastrobooking/Snare), [Dark Wizard](https://github.com/deastrobooking/DARK_WIZARD) | Snares |
| [Monster Clap](https://github.com/deastrobooking/Monster_Clap) | Clap of up to twelve layers |
| [Monster Hat](https://github.com/deastrobooking/MONSTER_HAT) | Closed and open hi-hat in seven flavours |
| [Butterfly Snare](https://github.com/deastrobooking/BUTTERFLY-SNARE), [Butterfly FM](https://github.com/deastrobooking/BUTTERFLY_FM), [Butterfly FX](https://github.com/deastrobooking/BUTTERFLY-FX) | Sound chips: whole kits, four-operator FM, arcade effects |
| [TON 618](https://github.com/deastrobooking/TON_618), [Neutron Death](https://github.com/deastrobooking/Neutron_Death) | Impacts |
| [Tree of Life](https://github.com/deastrobooking/TREEOFLIFE) | Animal voices |
| [Water Temple](https://github.com/deastrobooking/Water_Temple), [Stone Temple](https://github.com/deastrobooking/STONE_TEMPLE) | Water and struck stone |
| [Butterfly Nest](https://github.com/deastrobooking/BUTTERFLY_NEST) | 28 drums in one, chosen with **MODEL**: struck objects, a plucked string, a bongo, and kits after classic analog machines, the 606 and others. Without its output filter. Box Elder has the same 28 |
| [Wolf 16](https://github.com/deastrobooking/Wolf-16-Sampler) | A 16-bit sampler voice with eight built-in sounds. It cannot load your own samples yet |

## The clip

The panel at the bottom edits the open clip. The sequencer writes the coloured notes, and the notes that you record are white.

- **▶** launches the clip, **COPY** puts a copy in the next empty place, and **DELETE** removes it.
- **Lanes:** click a lane's name to leave it out of the sequence.
- **← →** changes the style, **NEW SEED** writes a new pattern, and **SEQUENCER** turns the pattern off so that only your notes play.
- **Length:** drag the handle in the ruler, or use the buttons. It goes from one sixteenth to 64 bars. A length that is no multiple of the pattern starts the pattern again each time around.
- **● REC** records what you play into the clip, over what is there. **SNAP 16** moves the starts to sixteenths.

**Space** plays and stops, **Return** launches the open clip, **R** records, **N** writes a new seed, and **Left** and **Right** change the style.

## MIDI

**IN** steps through all devices, each device alone, and none. **KEYS →** chooses the lane that your keys play. **OUT** steps through the port "Symbiosis", which other programs can listen to, each device, and none. The first track sends melody, bass and chords to channels 1 to 3, the next one to 4 to 6, and so on. All drums go to channel 10.

## How it works

| Folder | Contents |
| --- | --- |
| [src/rack](src/rack) | Signals, modules, the MIDI track, the patch and its compiled plan, and the engine shared with the audio thread |
| [src/synth](src/synth) | The oscillators, filters and envelope, ported from GLIESE_710, and the parts of Spectre-Filter and Z1 |
| [src/fx](src/fx) | The effects |
| [src/drums](src/drums) | The drum synths, ported from their plug-ins |
| [src/app](src/app) | The project and its files, Core Audio, CoreMIDI, the interface and the Mac window |
| [src/chrono](src/chrono) | The sequencer's patterns and generators |
| [src/grain](src/grain) | Grain's voice engine |

- **A patch compiles to a plan.** Editing cables never touches what is playing. The main thread compiles a new plan and the audio thread changes over at its next block.
- **Feedback works.** Modules run 64 frames at a time in the order of their cables. Modules in a loop run one frame at a time, and the cable that closes the loop adds one sample.
- **The audio thread never waits, allocates or frees.** MIDI has a thread of its own, and notes carry the time at which they are heard.
- **A silent rack rests.** After ten seconds of silence while stopped, the modules pause until a key, a knob, a cable or Play wakes them.
- **The sound is checked against the original.** [tests/gliese-710.txt](tests/gliese-710.txt) holds the output of GLIESE_710 for 374 settings, written by [tests/gliese-710.cpp](tests/gliese-710.cpp). [tests/drums.txt](tests/drums.txt) does the same for the drum synths, with 91 settings from [tests/drums.cpp](tests/drums.cpp), and [tests/nest.txt](tests/nest.txt) for Butterfly Nest, with 84 from [tests/nest.cpp](tests/nest.cpp). [tests/spectre.txt](tests/spectre.txt) covers the parts of Spectre-Filter and comes from [tests/spectre.rs](tests/spectre.rs). [tests/z1.txt](tests/z1.txt) covers the parts of Z1, with 356 settings from [tests/z1.cpp](tests/z1.cpp), and [tests/z1-chain.txt](tests/z1-chain.txt) its effects, with 48 from [tests/z1-chain.cpp](tests/z1-chain.cpp). [tests/caves.txt](tests/caves.txt), [tests/elder.txt](tests/elder.txt), [tests/wolf-space.txt](tests/wolf-space.txt) and [tests/wolf.txt](tests/wolf.txt) cover Crystal Caves, Box Elder and Wolf 16, with 120 settings from the C++ files beside them. The other effects are not ports. Their tests measure what they do.
- **Voices that nobody hears are skipped**, and a pad only costs time while it sounds.

## Limits

- There is no undo.
- Plugins are Audio Units only. VST3 and CLAP are not supported, and neither are Audio Units that can only load in the background. They use their first stereo or mono output and have no sidechain.
- The delay that some plugins, the Limiter, the Saturator, the Pedal, the Drum bus and Erosion add is not made up for on the other tracks. It is 6 ms at most for the effects.
- Effects work on all voices together, not on each alone.
- The effects in the mixer begin after the last place where sounds meet, or after another kind of module. Plugins and Delay are such modules, so they are only shown in the rack.
- Crystal Caves has neither the Custom IR model nor the presets of the original. Its EQ shapes the reverb alone unless **EQ ON** says otherwise.
- Plugins run inside Symbiosis, so one that crashes takes it along.
- The drum synths are heavier than the rest. One that sounds takes 0.2 to 4 percent of a processor core on an M-series Mac.
- The SEM and Formant models of the Z1 filter differ from Z1 at high cutoffs, where the original howls. The Arcade FM osc has no fixed pitches, key scaling or pitch envelope.
- Recorded notes can be cleared, but not edited one by one.
- Pitch bend and the modulation wheel are ignored. There is no MIDI clock.
- The Granular osc plays its built-in sound and cannot load a sample. The FM osc has one wave and one envelope for all ten operators.
- The song always starts from the beginning.

## Licence

Symbiosis is [AGPL-3.0](LICENSE). Grain's sources are [Apache-2.0](src/grain/LICENSE). The typeface has [its own licence](src/app/assets/FONT-LICENSE.txt).
