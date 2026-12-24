# Symbiosis

A music workstation for macOS in which every track is a modular rack. In the grid, clips, tracks and devices work much as in Ableton Live. One key turns the same song into a rack of modules with cables, much as in VCV Rack. Written in Zig.

![The grid: a browser at the left, tracks with clips and a mixer in the middle, the SH-101 below](src/app/assets/grid.png)

- **MIDI tracks** with a built-in sequencer, a piano roll, eleven MIDI effects and instruments such as a circuit model of the SH-101
- **Audio tracks** that follow the tempo, and that record from other tracks or from outside
- **32 audio effects**, return tracks, and a drum rack with fifteen drum synths
- **Plug-ins** as Audio Units, CLAP and VST3
- **A rack** of oscillators, filters and vintage circuits that you connect as you like

```sh
zig build -Doptimize=ReleaseSafe   # zig-out/Symbiosis.app, needs Zig 0.17.1
zig build run                      # open the window
zig build test                     # every test
```

It opens with a small song to play with. **File > New** gives you two empty MIDI tracks and two audio tracks.

## The window

| Part | What is there |
| --- | --- |
| Browser, left | Folders with instruments, drums, MIDI effects, audio effects, modules, plug-ins and your sounds |
| Grid, middle | A column for each track with its clips, its effects and its channel of the mixer. Returns and the master are at the right |
| Below | The open **clip**, or the **devices** of the open track |
| Top | Play, record, tempo, and which notes come in and go out |

Drag the edge above the lower part to give it more room. **BROWSER** and **DETAIL** at the bottom close the browser and the lower part.

**Drag something from the browser to where it should play**, or double-click it to put it on the open track.

- An **instrument** goes on a MIDI track and takes the place of the one before it. MIDI effects stand in front of it, audio effects behind it. A line shows where something would go.
- A **sound** becomes a clip on an audio track. On a MIDI track it becomes a sampler, and on a pad of a drum rack a drum. Files from the Finder work the same way.
- Dropped **beside the tracks**, it gets a track of its own.
- A click on a sound plays it, unless you switch off **▶** beside the search field. **+ Add a folder** adds more places to look for sounds.

### Clips and tracks

- **▶** on a clip launches it on the next bar, **▶** in the Master column launches a whole row, and **■** ends a track.
- Double-click an empty place for a new clip. Drag a clip to move it, and hold **Option** to copy it.
- The arrows walk through the grid. Double-click the head of a track to see its modules in the rack.
- In the mixer, the number switches a track off, **S** plays it alone, **A** to **D** send it to the returns, and the dot of an effect switches the effect off. Double-click a knob or a fader for its initial value. **Shift** makes them ten times finer.
- There are up to 16 tracks, returns included, with 16 clips each.

### Keys

| Key | |
| --- | --- |
| **Space**, **Return** | Play and stop. Launch the open clip |
| **Tab**, **Shift Tab** | Grid or rack. Clip or devices |
| **R**, **N**, **[ ]** | Record. A new seed for the sequencer. Another style |
| **M** or **⌘K** | Play notes on the computer's keys, from **A** to **;**. **Z** and **X** change the octave, **C** and **V** how hard they are hit |
| **⌘Z**, **⇧⌘Z** | Undo and redo |
| **⌘X**, **⌘C**, **⌘V** | Clips, and notes in the piano roll |
| **⌘D**, **⌘R**, **Delete** | Duplicate, rename or delete what you touched last: a clip, a track, a device or notes |
| **⌘T**, **⇧⌘T**, **⌥⌘T**, **⇧⌘M** | A new audio track, MIDI track, return or clip |
| **⌘F** | Search the browser |

## MIDI clips

A clip has four lanes: melody, bass, chords and drums. The sequencer writes the coloured notes, and your own notes are white. **KEYS →** at the top chooses the lane that you play into.

- **← →** changes the style, **NEW SEED** writes another pattern, and the button beside it chooses a part of the song: **MAIN**, **LIFT**, **BREAK** or **PEAK**. All clips with the same style and seed fit together. Click the word beside a lane's name for another way to play it.
- Click a lane's name to leave it out. A new clip only plays the lanes that its track can use.
- **SEQUENCER** turns the pattern off, so that only your notes play. **TO NOTES** in the piano roll writes the pattern down, so that you can change every note.
- **● REC** records what you play over what is there. **SNAP 16** moves the starts to sixteenths.
- **Length:** drag the end in the ruler, or use the buttons, from one sixteenth to 64 bars.
- **Zoom:** pinch, turn the wheel with **⌘**, or drag the ruler up and down. Double-click the ruler to see everything.

**NOTES** opens the piano roll. Double-click to write or delete a note, drag to move it, drag its end to change its length, and drag its line at the bottom for its velocity. Drag a frame or hold **Shift** to mark several. The arrows move marked notes, with **Shift** by octaves. On the drum lane, the keys show what is on the pads.

## Audio clips

An audio track plays WAV, AIFF, FLAC, MP3, AAC and whatever else macOS reads, up to twelve minutes of each file. Symbiosis finds the tempo from the file's name, its length or its beats. If it is wrong, set it with the knob or with **/2** and **×2**.

| **WARP** | How the sound follows the song |
| --- | --- |
| Off | Not at all, for single hits |
| Re-pitch | Like a tape that runs faster or slower |
| Beats | Cut where something begins to sound, for drums |
| Tones | In short grains that fit together, for voices and single instruments |
| Texture | In larger grains that fall as they like, for pads and noise |

**LOOP**, **REVERSE**, **GAIN DB**, **TRANSP** and **CENTS** belong to the clip. Drag the wave to begin elsewhere in the sound, and click **WHOLE SOUND** to make the clip as long as its sound. A project remembers where the files are. If one has moved, it looks beside the project.

### Recording

1. Choose what the track records with **FROM** in its devices: the master, another track, or an input from outside.
2. Click **●** in the mixer to arm it.
3. Click an empty place in the grid. Recording begins with the next bar.
4. Click it again. Recording ends with the bar, and the clip plays on.

Recordings are 32-bit WAV files in `~/Music/Symbiosis/Recordings`, up to twelve minutes long. They lie on the beat, because everything that comes late is made up for.

**From outside** means the audio input chosen in the Sound settings of your Mac, and its first four channels. macOS asks whether Symbiosis may listen when you choose an input for the first time. That only works in `Symbiosis.app`, not from the command line. **MONITOR** lets you hear the input: never, always, or while the track is armed. Use headphones, or it may howl.

## Instruments

| Instrument | What it is |
| --- | --- |
| SH-101 | A model of the circuits of the Roland SH-101: the CEM3340 oscillator, the mixer, the IR3109 filter, the envelope, the BA662 amplifier and the keys, in volts. **AGE** sets how far the parts have drifted |
| Grain | A granular instrument with drums |
| Wolf 16 | A 16-bit sampler |
| Voices | Thirteen patches of single modules, one for each oscillator, for up to eight notes at a time. **CABLES** shows how they are made, and you can change everything |
| Drum rack | 16 pads for the keys 36 to 51, each with a drum synth or a sound of yours |

**MIDI effects:** Arpeggiator, Chord, Scale, Pitch, Velocity, Random, Chance, Note length, Note echo, Ratchet and Euclid.

### Drums

A click on a pad plays it and shows its settings. The arrows put another synth on it or leave it empty. **LEVEL** and **PAN** belong to the pad. A hit silences the other pads with the same **CHOKE** number, as a closed hi-hat does with an open one. Drum keys outside the 16 go to a pad like them.

All fifteen synths are ports of plug-ins by the same author, and each also works on its own:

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
| [Wolf 16](https://github.com/deastrobooking/Wolf-16-Sampler) | A 16-bit sampler voice with eight built-in sounds, and your own samples |

**Your own samples:** drop them on the pads or on a Wolf 16, or open them with **LOAD**. Several files fill the pads that follow. Besides sound files it reads the raw `.brr` blocks of the console.

- A click on the waveform plays it. The red part is what lies between **START** and **END**.
- The first sample sets **DROP** to 0 and **SUSTAIN** to 100, so that it plays at its own pitch and to its end. The next ones leave the knobs alone.
- Samples are mixed to one channel and squeezed to four bits per step, as in the original, which makes them rougher. They are up to 30 seconds long, or about 15 at 96 kHz.
- The project keeps the samples, so it does not need the files any more.

## Effects

| Effect | What it does |
| --- | --- |
| EQ 8, EQ 3 | Eight bands of any type, with cuts of 12 or 48 dB per octave. Three bands with switches to cut each |
| Auto filter | Moved by the level of the sound and by a slow wave |
| Utility | Level, width, side, mono bass, swapped or inverted channels |
| Compressor, Gate | With a jack for a side chain, and one that sends what they do as CV |
| Limiter | Looks 1.5 to 6 ms ahead, so nothing passes **CEILING** |
| Multiband | Presses three bands down from above and lifts them from below |
| Drum bus | Drive, crunch, transients and a low boom |
| Transient | Makes the start of a sound stronger or softer. **Hit** sends a signal at each start |
| Color | Tubes, transistors and transformer iron, in eight models |
| Saturator, Pedal | Eight curves. Overdrive, distortion and fuzz with tone controls |
| Crusher, Erosion | Fewer bits and samples. Noise or a tone that roughens the sound |
| Chorus | Chorus, string ensemble, vibrato, a wide one that hardly wavers, and a choir of several voices |
| BBD chorus | Two bucket-brigade delays with the clocks of the Juno-60's chorus, or an ensemble |
| Flanger | Classic, through zero, or rising or falling without end. Free or in time with the song |
| Phaser | Up to twelve notches |
| Auto pan, Freq shifter | Pan or tremolo. Shifts every overtone by the same number of hertz, or rings |
| Echo | In time or free, ping pong, worn tape, and ducked by the sound itself |
| Twin delay | A time of its own for each side, as a clean, tape, bucket brigade or sampler delay. **HOLD** keeps what is in it, and it can play backwards |
| Reverb | Up to a minute long, and **FREEZE** holds it |
| Crystal Caves | 14 rooms from [Crystal Caves](https://github.com/deastrobooking/Crystal-Caves), among them halls, plates, a spring and a neural one, with shimmer, freeze, gated and reversed tails, ducking, dynamics and EQ |
| Wolf 16 echo | The 16-bit memory echo and the reverb of [Wolf 16](https://github.com/deastrobooking/Wolf-16-Sampler) |
| Beat repeat | Repeats slices in time with the song. A gate on **Hold** repeats for as long as it lasts |
| Resonators, Body | Five tuned strings. A string, beam, marimba, membrane, plate or pipe that the sound strikes. **Pitch** plays them |
| Vocoder | Up to 40 bands. **Voice** speaks through **In**, through noise or through its own saws |
| Box Elder bus | The ageing, crossed modulation, filter, delay and reverb of [Box Elder](https://github.com/deastrobooking/Box_Elder)'s drums |
| Z1 chain | The chorus, echo, reverb and distortion of [Z1](https://github.com/deastrobooking/Z1) |

A return track is a good place for a reverb or a delay. Turn its **LEVEL** or **MIX** all the way up there.

## Plug-ins

The folder **Plug-ins** lists what is installed by maker, with its format: Audio Units (AU), CLAP and VST3. When you open it for the first time, Symbiosis looks into every CLAP and VST3 bundle. Each one runs in a process of its own for that, so one that crashes or hangs takes nothing with it. What was found is kept in `~/Library/Application Support/Symbiosis/plugins.json`, and later only new and changed bundles are looked at.

- **WINDOW** opens the plug-in's own window.
- **Knobs:** the last eight knobs turn parameters of the plug-in, at first its first eight. Click the name of a knob and move a control in the plug-in's window to give the knob that parameter. Click the name again to cancel.
- **Jacks:** **CV 1** and **CV 2** move the first two of those knobs, **Side** is the side chain, and **Notes** gives and takes notes. A plug-in that only makes notes goes in front of the instrument, like a MIDI effect.
- A project keeps the state of its plug-ins. If one is not installed, its module says **MISSING** and keeps its settings, its state and its cables until it is.
- A project can only load CLAP and VST3 plug-ins from the usual folders in `Library/Audio/Plug-Ins`.

## The rack

![The rack: the same song as modules with cables](src/app/assets/rack.png)

**Tab** turns the song into its modules and cables. Nothing is hidden: tracks, voices, effects and the mixer are all here, and what you change here also changes in the grid as far as the grid can show it.

- **Cables:** drag from jack to jack. Pull a cable out at its input. Jacks where it fits light up.
- **Modules:** drag them in from the browser, move them by their title, remove them with **×**. The cables on both sides of an effect are joined when it goes. Scroll or drag the background to see the rest.
- One cable carries up to eight voices. Pitch is one unit per octave with 0 at middle C, and gates run from 0 to 1.

| Module | What it does |
| --- | --- |
| Clips | The clip's notes and the keys you play, on one jack for each lane and one for all. On an audio track, its sound |
| Voices | Turns notes into pitch, gate and velocity, for up to eight voices with glide |
| Analog, FM, 3D, Wavetable, Terrain, Granular, String osc | The oscillators of [GLIESE_710](https://github.com/deastrobooking/GLIESE_710). Each has jacks for pitch, gate, FM and one setting of its own |
| Chip osc | Nine sound chips: SN76489, AY-3-8910, NES, SID, POKEY, OPL2, Game Boy, SCC and VRC6. **CHORD**, **VOLUME**, **DUTY SEQ** and **BEND** are short sequences that start with the gate and run at **SEQ HZ**. **CLOCK** and **BITS** make it rougher |
| Arcade FM osc | Nine FM chips with 2, 4 or 6 operators, from the YM2151 to the DX7, in eight arrangements. Each operator has a level, a ratio and a fade of its own |
| Filter | GLIESE_710's 31 filter models |
| Z1 filter | 20 more: both SID chips, ladders after the Junos, Jupiters and Prophets, acid, formant and comb |
| ADSR, LFO | An envelope. 36 slow shapes, free or in time with the song. A gate on **Reset** starts them again, for each voice on its own |
| Amp, Mix, Delay | Level, sum and echo |
| Audio in | What comes in from outside |

LFO, Color and Transient come from [Spectre-Filter](https://github.com/deastrobooking/Spectre-Filter), and Chip osc, Arcade FM osc and Z1 filter from [Z1](https://github.com/deastrobooking/Z1).

### Vintage circuits

These follow what happens in the circuit instead of imitating its sound. The filters solve the equations of all their capacitors together with the feedback, at twice the sample rate or more. The oscillators shape their waves from the ramp of the timing capacitor.

| Module | After |
| --- | --- |
| CEM3340 VCO | The Curtis chip in the SH-101, the Jupiter-6 and many others, with sync and a sub-oscillator |
| Juno DCO | The digitally clocked oscillator of the Juno-6, -60 and -106 |
| 303 VCO, 303 VCF | The TB-303's oscillator, and its ladder of diodes |
| MS VCO, MS VCF | The oscillator of the MS-10 and MS-20, and both of their filters: the Korg-35 and the later one with OTAs |
| IR3109 VCF | Roland's filter chip, as 24 or 12 dB low pass, band pass or high pass |
| Ladder VCF | A ladder of transistors |
| RC envelope, BA662 VCA | An envelope whose capacitor charges and discharges, and Roland's amplifier chip |
| Noise + S&H, Ring mod | White and pink noise, and a held value. Four diodes |

They are models of the circuits as published, not measurements of single instruments. The sources are Roland's service notes for the SH-101, Tim Stinchcombe's studies of the [diode ladder](https://www.timstinchcombe.co.uk/index.php?pge=diode) and of the [MS-20 filter](http://www.timstinchcombe.co.uk/synth/MS20_study.pdf), Thea Flowers on the [Juno's oscillator](https://blog.thea.codes/the-design-of-the-juno-dco/), and measurements of the [Juno-60's chorus](https://github.com/pendragon-andyh/Juno60).

## MIDI

**IN** steps through all devices, each device alone, and none. **OUT** steps through the port "Symbiosis", which other programs can listen to, each device, and none. The first track sends melody, bass and chords to channels 1 to 3, the next one to 4 to 6, and so on. After five tracks the channels start over. All drums go to channel 10.

## From the command line

`Symbiosis` stands for `zig-out/Symbiosis.app/Contents/MacOS/Symbiosis`, or for `zig build run --`.

| Command | What it does |
| --- | --- |
| `Symbiosis song.symbiosis` | Opens a project |
| `Symbiosis render out.wav 8 song.symbiosis` | Writes eight bars to a file. With a style and a seed in place of a project, such as `house 42`, it plays the sequencer |
| `Symbiosis picture out.bmp 6 rack devices 1360x820` | Draws the window on beat 6 without opening it |
| `Symbiosis save song.symbiosis` | Writes the song that the window opens with |
| `Symbiosis modules` | Lists all modules with their jacks and settings |
| `Symbiosis scan PLUG-IN` | Says what is in a CLAP or VST3 bundle |
| `Symbiosis device` | Runs the audio output without sound and says how much time is left. It names the input but does not open it |

`zig build test-app -- recording` only runs the tests with this word in their name. `test-synth`, `test-fx`, `test-analog` and `test-midi` test the other parts.

## How it works

| Folder | Contents |
| --- | --- |
| [src/rack](src/rack) | Signals, modules, the tracks, the patch and its compiled plan, plug-ins, and the engine shared with the audio thread |
| [src/synth](src/synth) | The oscillators, filters and envelope, ported from GLIESE_710, and the parts of Spectre-Filter and Z1 |
| [src/analog](src/analog) | The SH-101 and the vintage circuits |
| [src/fx](src/fx) | The effects |
| [src/midi](src/midi) | The MIDI effects |
| [src/drums](src/drums) | The drum synths, ported from their plug-ins |
| [src/chrono](src/chrono) | The sequencer's patterns and generators |
| [src/grain](src/grain) | Grain's voice engine |
| [src/app](src/app) | The project and its files, recording, undo, audio and MIDI devices, the interface and the Mac window |

- **A patch compiles to a plan.** Editing cables never touches what is playing. The main thread compiles a new plan and the audio thread changes over at its next block.
- **Feedback works.** Modules run 64 frames at a time in the order of their cables. Modules in a loop run one frame at a time, and the cable that closes the loop adds one sample. A plug-in in a loop adds 64 frames.
- **Late sounds are made up for.** Limiters and some plug-ins look ahead and are late. Where sounds meet, the others wait for the latest one. Recordings, MIDI out and rendered files stay in time with what you hear.
- **The audio thread never waits, allocates or frees.** MIDI has a thread of its own, and notes carry the time at which they are heard. The clock of an audio input drifts against that of the output, and the input is resampled to follow it.
- **A silent rack rests.** After ten seconds of silence while stopped, the modules pause until a key, a knob, a cable or Play wakes them. Voices that nobody hears are skipped, and a pad only costs time while it sounds.
- **The sound is checked against the original.** [tests/gliese-710.txt](tests/gliese-710.txt) holds the output of GLIESE_710 for 374 settings, written by [tests/gliese-710.cpp](tests/gliese-710.cpp). [tests/drums.txt](tests/drums.txt) does the same for the drum synths, with 91 settings from [tests/drums.cpp](tests/drums.cpp), and [tests/nest.txt](tests/nest.txt) for Butterfly Nest, with 84 from [tests/nest.cpp](tests/nest.cpp). [tests/spectre.txt](tests/spectre.txt) covers the parts of Spectre-Filter and comes from [tests/spectre.rs](tests/spectre.rs). [tests/z1.txt](tests/z1.txt) covers the parts of Z1, with 356 settings from [tests/z1.cpp](tests/z1.cpp), and [tests/z1-chain.txt](tests/z1-chain.txt) its effects, with 48 from [tests/z1-chain.cpp](tests/z1-chain.cpp). [tests/caves.txt](tests/caves.txt), [tests/elder.txt](tests/elder.txt), [tests/wolf-space.txt](tests/wolf-space.txt), [tests/wolf-brr.txt](tests/wolf-brr.txt) and [tests/wolf.txt](tests/wolf.txt) cover Crystal Caves, Box Elder and Wolf 16, with 120 settings and 128 blocks of samples from the C++ files beside them. The other effects, the MIDI effects and the vintage circuits are not ports. Their tests measure what they do.

### What differs from the originals

- **GLIESE_710's filter** starts as a Ladder 24 without saturation. In the original, the ladder amplifies the sound inside its feedback loop, so with its default saturation of 35 it whistles by itself from a resonance of about 5 percent on. Here that gain is taken out of the loop, and it only whistles above 90 percent.
- **GLIESE_710's string** was 4 to 60 cents flat. Here it is in tune.
- **Crystal Caves** has neither the Custom IR model nor the presets of the original. Its EQ shapes the reverb alone unless **EQ ON** says otherwise.
- **Z1's** SEM and Formant filters differ at high cutoffs, where the original howls. The Arcade FM osc has no fixed pitches, key scaling or pitch envelope.

## Limits

- There is no arrangement along a timeline, no automation, no track groups and no warp markers. The song always starts from the beginning.
- Plug-ins run inside Symbiosis, so one that crashes takes it along. They use their first output only, and pitch bend and controllers do not reach them. VST2 is not supported, and neither are Audio Units that can only load in the background.
- The pitch bend and modulation wheels of a keyboard are ignored. There is no MIDI clock.
- Effects work on all voices together, not on each alone.
- The effects in the mixer begin after the last place where sounds meet, or after another kind of module.
- The drum synths are heavier than the rest. One that sounds takes 0.1 to 3 percent of a processor core on an M3 Pro.
- The Granular osc plays its built-in sound and cannot load a sample. The FM osc has one wave and one envelope for all ten operators.

## Licence

Symbiosis is [AGPL-3.0](LICENSE). Grain's sources are [Apache-2.0](src/grain/LICENSE). The definitions of the [CLAP](src/rack/plugin/CLAP-LICENSE.txt) and [VST3](src/rack/plugin/VST3-LICENSE.txt) interfaces are under the MIT licence. The typeface has [its own licence](src/app/assets/FONT-LICENSE.txt).
