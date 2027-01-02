# ECODAW

ECODAW is the new name for Symbiosis. Existing projects use the same `.symbiosis` files. Build paths, plug-in identifiers and saved preferences still use the Symbiosis name.

[Instrument browser](Instruments/README.md) · [Native poly hub](Instruments/Poly/README.md) · [Modular library](Rack/README.md)

A music workstation built around clips, a timeline and a modular rack. The full editor runs on macOS. Players for Windows, Linux and handhelds, a tablet app and builds for custom hardware go with it.

You set the timing, the dynamics and the arrangement. The sequencers and modulation devices follow rules that you set. Stem separation, [CL1 clip analysis](CL1/Guides/Analysis.md) and the [CL1 Morph instrument](CL1/README.md#cl1-morph) run locally on your Mac.

![The desktop grid with eight tracks, a mixer, Drum Station and buttons for Touch Grid and Quick Mix](src/app/assets/grid-desktop.png)

ECODAW is not finished. It is built from source, the app is not yet signed or notarized for distribution, and much of it has not been tried with real hardware. [Feature readiness](Docs/READINESS.md) says what works, what is untried and what is missing.

## Contents

[Effects gallery](Docs/EffectPanels.md) · [70s pedals](Docs/EffectPanels.md#70s-pedals) · [80s FX](Docs/EffectPanels.md#80s-fx) · [Poly gallery](Docs/PolyPanels.md) · [Rack gallery](Docs/RackPanels.md) · [Circuit Bench](Docs/CircuitBench.md)

- [Build it](#build-it)
- [First steps](#first-steps)
- [Clips, grid and timeline](#clips-grid-and-timeline)
- [Writing music](#writing-music)
- [Audio clips](#audio-clips)
- [Instruments and drums](#instruments-and-drums)
- [Effects](#effects)
- [Mixing](#mixing)
- [Rack, patches and plug-ins](#rack-patches-and-plug-ins)
- [Playing live](#playing-live)
- [Controllers, sync and hardware](#controllers-sync-and-hardware)
- [Saving, sharing and export](#saving-sharing-and-export)
- [Limits](#limits)
- [Where to read more](#where-to-read-more)
- [For developers](#for-developers)
- [Licence](#licence)
- [Devices and hardware](#devices-and-hardware)

## Build it

[Documentation](Docs/README.md) · [Developer release guide](Docs/RELEASE.md) · [User manual](Docs/USER_MANUAL.md) · [Beta checks](Docs/BETA_CHECKS.md)

You need **Zig 0.17.1**, and on macOS also Apple's Command Line Tools. The app needs macOS 12 or later.

```sh
zig build -Doptimize=ReleaseSafe    # zig-out/Symbiosis.app
zig build run                       # build and open it
```

The first build on macOS needs a network connection. It fetches Pure Data and MTS-ESP, each at a fixed commit. `-Dpd=false` and `-Dmts=false` leave one out. A Debug build is too slow to play sound.

| Target | Command | What you get |
| --- | --- | --- |
| macOS | `zig build -Doptimize=ReleaseSafe` | The whole app: editor, rack, plug-ins, CoreAudio and CoreMIDI |
| VST3, CLAP and AU plug-ins | `zig build plugins -Doptimize=ReleaseFast` | The Symbiosis devices for other programs. `zig build install-plugins` installs them |
| Akai MPC | `zig build mpc` | 73 effects and 24 instruments ([guide](Docs/MPC.md)). Never run on a real MPC |
| Windows player | `zig build player -Dtarget=x86_64-windows -Doptimize=ReleaseFast` | Plays songs through WASAPI. `aarch64-windows` works too |
| Linux player | `zig build player -Dtarget=x86_64-linux-gnu -Doptimize=ReleaseFast` | ALSA or JACK, live input, recording, MIDI, touch screen. `aarch64-linux-gnu` for ARM64 |
| ARM64 handhelds | `zig build player -Dtarget=aarch64-linux-gnu -Doptimize=ReleaseSafe` | SDL2 and gamepad player ([guide](hardware/handheld/README.md)) |
| Tablets and phones | `zig build tablet -Dtarget=aarch64-ios -Doptimize=ReleaseFast` | Shared touchscreen instrument and controller for iOS, Android and Mac Catalyst. [Build and pair](Docs/TABLETS.md) |
| Windows tablets | `zig build tablet -Dtarget=x86_64-windows -Doptimize=ReleaseFast` | `zig-out/bin/SymbiosisTablet.exe` for touch, pen and mouse. Use `aarch64-windows` for Arm64. [Guide](Docs/TABLETS.md#windows-tablets) |
| Custom hardware | `zig build pedal`, `zig build fm1-core`, `zig build control-kit -Dtarget=thumb-freestanding -Dcpu=cortex_m4` | A pedal object, the FM-1 Pulsar 8 core (`fm1-kit` for projects), controller firmware |
| [Modular devices](Docs/MODULAR.md) | `zig build modular -- list`, `zig build test-modular` | Turn a Lab Protein into a Zig project, browser instrument, firmware project or rack plug-in. [Try 27 devices offline](Docs/Modular-Lab.html). |

More: [Windows and Linux](Docs/PLATFORMS.md), [real-time scheduling, pedals and a mini-PC appliance](Docs/Realtime_Scheduling.md), [hardware tools and handhelds](Docs/HARDWARE_TOOLS.md), [standalone hardware](Docs/HARDWARE.md).

## First steps

The app opens with a small song. **Space** plays and stops it. **File > New** gives two empty MIDI tracks and two audio tracks.

1. Open **Instruments** in the browser and double-click **Vela 08**.
2. Play your MIDI keyboard, or press **M** and play on the keys **A** to **;**.
3. Double-click an empty place in the column of the track to make a clip, and press **▶** on it.
4. Click **NOTES** below and double-click in the piano roll, or click **● REC** and play.
5. Drag an effect from **Audio effects** onto the track.

The [user manual](Docs/USER_MANUAL.md) goes on from here.

In the top right of the main window, **SESSION** (⌥⌘2) fills the window with clips, scene launchers and the mixer. **CLIP EDITOR** (⌥⌘1) expands the selected clip or Timeline block. **STUDIO** (⌥⌘4) restores your working layout.

Beside them, [**TOUCH GRID** (⌃⌘G) and **QUICK MIX** (⌃⌘M)](Docs/GUIDE.md#touch-grid-and-quick-mix) open separate performance windows. Launch clips on illuminated pads on one display and mix on compact strips on another. Each window has its own size and scroll position. Both are also in the macOS **Window** menu.

| Part of the window | What is there |
| --- | --- |
| Top | Play, record, tempo, metronome, map mode, the views and the lock |
| Browser, left | [Mappings by manufacturer](Docs/MIDI_PROFILES.md), instruments, drums, samples, MIDI and audio effects, modules, plug-ins, your sounds and songs |
| Middle | The grid, the timeline, the rack, the lab or the DJ decks |
| Lower part | The open clip, the devices of the track, and tabs for chords, lyrics, mix, MIDI, audio, export and versions |

Drag from the browser to where a sound should play, or double-click it. **⌘P** finds any command, track, clip or device by name. **⌘,** opens the settings: audio, MIDI, DJ music, plug-in folders, drum sample folders and the look. There are 58 skins, and you can make your own or give one to a single track or device. **⌥⌘L** locks the view so that a slip of the hand cannot change it on stage.

### Settings

| Page | What to set up |
| --- | --- |
| Audio | Input and output, buffer, sample rate, main and cue outputs, recording channels, CV |
| MIDI | What each port plays, controls or syncs, timing offsets, takeover, controller surfaces |
| [SH-4d](Docs/SH-4D.md) | Four Tone tracks, Rhythm, audio inputs and stereo output |
| [Behringer analog desktops](Docs/BEHRINGER_ANALOG.md) | KOBOL Expander, K-2, Model D and CAT with four USB MIDI tracks, pitch ribbons and patch sheets |
| [Behringer DeepMind 12 and 12D](Docs/DEEPMIND_12.md) | Two 64-control layouts for NRPN and CC, edit-buffer reads, sound blending and clip automation |
| [Korg opsix](Docs/OPSIX.md) | Six operator pairs with fine adjustment, filter and FX controls, MIDI-CI reads and clip automation |
| [Behringer PRO-800](Docs/PRO-800.md) | Factory and PRO-8000 mappings, sound library, selective morphing and clip modulation |
| [minilogue xd](Docs/MINILOGUE_XD_MIDI.md) | Korg USB MIDI, track mapping and the [oscillator library](hardware/minilogue-xd/units/README.md) |
| DJ Music | Folders with your music |
| Plug-ins | Extra folders with VST3 or CLAP bundles that you trust |
| Drum Station | Folders with kits and samples |
| Look | Skins and their parts |

The lists are shared by all songs on the same Mac. A project cannot add a plug-in folder.

## Clips, grid and timeline

The grid is for trying ideas and the timeline for the finished song. Both show the same tracks, and **Tab** or **⌘1** changes between them while the music plays.

**Grid.** A clip starts on the next bar, or at another time that you choose, from at once to eight bars. A row (scene) starts several at once and can have its own key, scale and tempo. **THEN** lets a clip hand over by itself after a number of rounds, also by chance. **Linked clips** stay the same as each other. There are up to 256 tracks, groups and returns included, with 16 clips each.

**Timeline.** Drag clips there, send a row with **⌘J**, or click **WRITE** and launch clips while everything is written down. Edits across tracks (trim, crop, ripple, insert, fades, crossfades) can be heard before you keep them. There are markers, loops, punch recording, tempo steps and ramps, and meter changes. It can also crossfade neighbouring audio blocks by itself.

| Way to the timeline | How |
| --- | --- |
| One clip | Drag it from the grid |
| A row | **⌘J** |
| A performance | **WRITE**, then launch clips while the song plays |

A track that you launch in the grid leaves the timeline until you give it back. Each pass of a loop recorded on the timeline becomes a take.

**Groups.** **⌘G** joins tracks under one fader, one mute and shared effects.

![The timeline: a song of six parts with a name for each](src/app/assets/timeline.png)

**Automation** moves nearly any knob, fader, send or wheel, in a clip or across the whole song. Draw it, or record your hand in **Touch** or **Latch** mode. **Macros** are eight knobs that each turn many others.

## Writing music

A MIDI clip has four lanes: melody, bass, chords and drums. A built-in sequencer (**Chrono**) can write them, and everything it writes can become ordinary notes.

| Tool | What it does |
| --- | --- |
| Piano roll | Notes, velocity, pitch bend, modulation, pressure, pedal. Eight chord pads |
| Tracker | The same notes as rows, with delay, chance, retrigger and sample start per note |
| Score | The same notes on staves. Reads and writes MusicXML and MIDI |
| Chords | A chord progression for the whole song, typed, taken from a clip or proposed |
| Lyrics | Syllables, meter and rhymes as you write, laid on a melody, shown large on a stage |
| Tuning | Temperaments, equal steps or Scala files for the whole song. Plug-ins follow through MTS-ESP on macOS |
| Recall | **⇧R** brings back what you just played without having pressed record. Audio tracks and the master keep the last minute of sound |

**MIDI effects** stand in front of an instrument and change its notes.

| Effect | Does | Effect | Does |
| --- | --- | --- | --- |
| Ibex N01 | Arpeggiator | Hourglass N08 | Note length |
| Orion N02 | Chords from single keys | Cuckoo N09 | Note echo |
| Sheepdog N03 | Keeps notes in a scale | Hailstorm N10 | Ratchets |
| Updraft N04 | Transposes | Halo N11 | Euclidean beats |
| Bear Paw N05 | Shapes velocity | Flyway N12 | Follows the song's chords |
| Tumble N06 | Random pitch | MIDI Control | CC, NRPN and SysEx to hardware |
| Wishbone N07 | Lets notes through by chance | Zones | Splits and layers |

Eight sequencers move on their own, such as **Gravity Seq** and **Markov Seq**, and **CAPTURE TO CLIP** keeps what they played.

![The tracker: a beat with a column for each drum pad](src/app/assets/tracker.png)

Expression is recorded and played: channel and per-key aftertouch, and MPE with pitch, pressure, timbre, slide and release for each note. An Xbox controller, or another that macOS knows, can edit notes too.

![The score of a minuet on two staves with the chords above](src/app/assets/score.png)

In the piano roll, **KEY** holds notes to the key of the song, and **ROW** lets you mark, move and delete notes in all clips of a row.

## Audio clips

An audio track plays WAV, AIFF, FLAC, MP3, AAC and whatever else macOS reads, up to twelve minutes per file. The Windows and Linux players read WAV, Wave64, AIFF, AU, CAF, FLAC, Apple Lossless and MP3.

- **Warping.** Drop a song on a track and it plays in time with yours. **AUTO WARP** finds the beats, also when the drummer speeds up. **/2** and **×2** correct a wrong guess. Modes for drums, voices, pads and whole mixes, or tape-like re-pitch.
- **Pins and Warp edit.** Hold single beats in place with pins. **⇧Q** on a sound opens **Warp edit**, which shows old and new timing before you keep it.
- **Slices.** **SLICE** cuts a clip into the pads of a new drum rack, with a clip that plays them in order.
- **Recording.** Choose a source with **FROM**, arm the track and click an empty place in the grid. **● TAKE** records take after take, and you draw which one is heard where.
- **Watershed** splits a sound into voice, drums, bass and rest, or voice and rest. It then writes down the notes of each part. It needs macOS 15 or later. Run `tools/watershed.sh` once before building, and the app carries its 220 MB network.
- **Starling** writes down the notes of a sound as melody, bass, chords or drums, or plays a synth with them while you sing.
- **[CL1 preview](CL1/Guides/Analysis.md)** separates drums from a mix or turns one singer or instrument into MIDI with pitch bends. All three models come with the app. [Try the A3 test clip](CL1/CL1%20Analysis.symbiosis).
- **Freeze** (**⇧⌘F**) turns a track's sound into audio and rests its devices. **⌥⌘F** keeps only the sound.

![A song played by hand, warped as it came in, with pins on its bars](src/app/assets/warp.png)

**FX** above a clip gives it its own chopper, tape stop and filter.

## Instruments and drums

Many instruments are patches of rack modules, so every cable can be changed. The number after a name is a model number, and you can search for it.

| Instrument | What it is |
| --- | --- |
| **Vela 08** | Single-oscillator subtractive voice with a sub oscillator and resonant low pass, one to eight voices |
| **Coral Reef 12** | Divide-down polysynth with a voice for every key |
| **Delphi 31, Kestrel 32, Bison 33, Mammoth 34** | Eight-voice cross modulation, sliding mono leads, three-oscillator ladder bass and pedal bass |
| **Thunderhead 35, Redwood 36, Banyan 38, Condor 39** | Brass and strings, wide pads, a matrix synth, two layers |
| **Four Winds 37, Kelp Forest 51** | Vector pad, West Coast voice |
| **Bluebell 52, Ivory Gull 53** | Electric piano and piano |
| **Nightjar 54, Loon 55, Trumpeter 56** | Bowed strings, woodwind and brass from physical models |
| **Red Fox 57, Luna Moth 58, Ant Colony 59, Marsh Frogs 60** | Acid bass, evolving pad, self-playing patches |
| **Hornbill 90** to **Lantern 97** | Eight more polysynths |
| **Celestial, Cabinets** | Twelve analog patches and eight instruments built from patchable oscillators, envelopes and filters |
| **Grain 24** | Granular instrument with freeze, tempo fit, ratchets, drums and your own sounds |
| **Sample Keys E1** | Sampling keyboard: tunes and loops your sounds by listening, records notes, reads and writes `.sfz` and `.multisample` |
| **Wolf 16** | 16-bit sampler with several models of old samplers, loops and velocity layers |
| [**Ion P8**](Docs/IonP8/README.md) | Eight voices with four dual-oscillator cards apiece, local filters and ADSRs, paired main filters, 64 modulation routes and 16 programs |
| [**Wave 16**](Docs/Wave16/README.md) | 36 factory programs, two wavetable oscillators, spectral warping, MPE, 32 modulation routes and WAV import |
| [**Helix F8**](Instruments/Poly/Helix/README.md) | 16 voices, eight FM operators, 32 morphable routings and eight programs |
| **MegaParsec, Nimbus** | A large eight-slot hybrid synth and a vector pad |
| **Pulsar 8, Felucca** | Small synths shared with the FM-1 hardware |
| **Hardware Synth** | Play an external synthesizer from a MIDI track and bring its audio back into the mix |

**[Drum Station](Docs/DrumStation.md)** puts 128 pads on a map beside the compact four-column grid. Drag a recording onto a pad for Wolf 16 or choose from **[94 drum synths](Instruments/Drums/README.md)**. Each pad has three reorderable effects, level, pan and a choke group. Choose **DRUMS → MODULES** to edit a 4×4 bank, or **STEPS** for lanes. Choose Retro or Chrono and press **POP OUT** on macOS to put the sequencer or the rack on another display. Both edit the same MIDI clip. [Attach your own rack processors](Docs/KitRack.md#add-a-rack-processor-to-one-pad) to individual pads. [Chrono](Docs/ChronoDrums.md) shows rhythm and groove tools for drum clips.

[![Compact Drum Station rack with mute, preview, solo and a map of all eight banks](Docs/DrumStationStrip.png)](Docs/DrumStation.md)

| [![Expanded grid](Docs/DrumStation.png)](Docs/DrumStation.md) | [![Touch sequencer](Docs/DrumStationTouch.png)](Docs/DrumStation.md#sequence-by-touch) |
| --- | --- |
| [Studio 94](Instruments/Drums/Studio%2094.symbiosis) · One of each synth | [Circuit 16](Instruments/Drums/Circuit%2016.symbiosis) · Analog percussion |
| [![Kit Rack showing individual voices with four mixer buses](Docs/KitRack.png)](Docs/KitRack.md) | [![Three step-key lighting schemes](Docs/DrumKeys.png)](Docs/DrumKeys.md) |
| [Hybrid 16](Instruments/Drums/Hybrid%2016.symbiosis) · [Retro module panels](Docs/KitRack.md) | [Hybrid Patch](Instruments/Drums/Hybrid%20Patch.symbiosis) · [Sequencer styles](Docs/DrumKeys.md) |
| [![Foundry 16 in the inline module view](Docs/Foundry16.png)](Docs/Foundry.md) | [![Chrono steps on a second display](Docs/KitSteps.png)](Docs/KitRack.md#pop-out-the-current-view) |
| [Foundry 16](Instruments/Drums/Foundry%2016.symbiosis) · [Six original drum circuits](Docs/Foundry.md) | [Chrono steps](Docs/KitSteps.png) · [Second window](Docs/RackWindow.md) |

[Device coverage and patch recipes](Docs/DeviceCoverage.md) · [Surround 5.1](Docs/Surround51.md) · [Tuned spectral resonance](Docs/FreezeR09.md)

[Original starter kit](Docs/DRUM_CANYON.md) · [Drum circuits, Millipede and Barnyard](Docs/DRUM_MODULES.md)

**Live setup.** [Loop Loom](Docs/LoopLoom.md) records and overdubs a stereo loop. [Out & Back](Docs/LiveTools.md) connects a hardware effect with delay compensation. [Box Track](Docs/TrackBoxes.md) folds a parallel patch into one rack panel. [View the live tools](Docs/EffectPanels.md#live-tools).

The instruments use independent circuit and acoustic models. The [design notes](Docs/NativeNames.md) explain how we name and document them.

## Effects

Drag an effect onto a track, a return, a group or the master. The sound passes from left to right. There are more than a hundred; these are some.

| Kind | Devices |
| --- | --- |
| [Pedalboard → 70s](src/fx/Pedals/70s/README.md) | Eight pedals, 18 factory presets and two editable amp sends. [Play Signal Garden](src/fx/Pedals/README.md#signal-garden). |
| [Pedalboard → Modern](src/fx/Pedals/Modern/README.md) | Cinder X drive, Fang X metal distortion and Spiral D2 dual delay, with 14 presets. [Play Neon Current](src/fx/Pedals/Modern/Neon%20Current.symbiosis). |
| [80s FX](src/fx/80s/README.md) | Velvet Sky 80, Arc Flange 80, Tide Relay 80, Glass Nave 80, Cut Bloom 80, Canal Loop 80 and seven more stereo rack effects |
| Dynamics | Boa D01, Vintage D02, Airlock D08 (gate), Firmament D09 (limiter), Tidemark D14 (loudness meter), and fourteen compressors named after stars |
| EQ and filters | Peaks E08 (8 bands, with old equalizer models), Rivers E03, Passive E12, Moon Tide E14, Cube E16 |
| Drive and amps | Glowworm X02 (preamp), Lodestone X03 (tape), Kiln X22 (clean saturator), Pedals X06, Tube Amp X07, Cabinet X08, Buttes X18 and Whales X19 (two amps at once) |
| Modulation | Flock M01, Grass M08, Twin Jets M09, Jetstream M03, Mercury M04 (phaser), Vane M05, Maple M06 (turning speaker), Warble M10 (tape wobble) |
| Delay and reverb | Valley T01, Binary T02, Canyon T04, Temple R01, Basin R03, Glacier R05 (plate), Spring R06, Fossil R07 (convolution) |
| Time and stutter | [Slice X4](Docs/SliceX4/README.md), Freeze R09, Rattle T07, DICE T11, Scramble T08, Bender T09, [Ricochet T15 and Flecks T16](Docs/GUIDE.md#ricochet-flecks-and-grain) |
| Pitch and resonance | Doppler P01, Wind Harp P02, North P07 (tuner), Starling P06, Concord P16 (pitch mapping of whole chords) |
| Voice | Larynx P05 and Magpie P09 (vocoders), Howler P10 (talk box), Philomel P11 (tuning), Chorale P12 (harmonies), Utterance P14 (talking toy), Narrator P15 (spoken lyrics) |

The [device reference](Docs/DEVICE_REFERENCE.md) lists every device with its jacks and settings, and the [guide's catalog](Docs/GUIDE.md#device-catalog) says in one line what each does.

## Mixing

Open the **MIX** tab, or the mixer window with **⌥⌘5**.

- Every channel has a preamp, a four-band EQ with filters, 16 sends, width, pan and four VCA groups.
- **Desk EQ** swaps the channel EQ for a model of an old console or mastering equalizer.
- Two stored mixes to compare, three mix scenes, and a preview that you keep or drop.
- A control room with two headphone mixes, talkback, mono and dim.
- LUFS, true peak, loudness range and correlation on the master.
- A **reference song**: switch between it and your mix at the same loudness (**⌘B**), and see what differs, also by voice, drums and bass.
- **Emerald** (**⌥⌘Y**) shows the spectra of up to eight tracks and marks where two of them compete.

![The mix tab with a channel and the master meters](src/app/assets/mix.png)

**Audio interfaces.** Up to 64 inputs and outputs. Each track records from the channel you choose, or plays straight to a pair of outputs. Several interfaces can be joined into one, and a WING Rack or TASCAM Model 24 can be controlled remotely. See [interfaces](Docs/INTERFACES.md) and [consoles](Docs/CONSOLES.md).

## Rack, patches and plug-ins

[Open the modular rack library](Rack/README.md) for wired instruments, device presets, panel guides and audio previews.

Press **⌘6** to open [the rack](Docs/GUIDE.md#the-rack). Choose **WIDE** or **3U** to patch cables, **CORE** to see the main controls in one row per channel, or **STRIPS** to mix. Click a device title in **CORE** to open its full **3U** panel. Pinch or hold **⌘** and scroll to zoom.

Drag from jack to jack, or drag an LFO’s CV output onto a knob to move it. The rack includes oscillators, filters, vintage circuits, envelopes, sequencers, logic, mixers and motion sources built on physics and chaos. **Premade modules** put several modules behind one panel, and you can make your own.

![The rack: a song as modules with cables](src/app/assets/rack.png)

- **Proteins** (**⌘7**, the lab) are devices you build yourself, from blocks and cables or as text, while the song plays. Click **LAB+** on any of the [eleven supported rack devices](Docs/GUIDE.md#the-lab) to open an editable Protein with the shared knob settings. The original keeps its cables. A broken Protein only silences itself.
- **Pure Data.** Drop a `.pd` file on a track and it is a device, with its sliders as knobs and a patch editor inside the app. Pd 0.57-1 is built in, and the song keeps the patch. Externals do not load. [Guide](Docs/PURE_DATA.md).
- **Desktop Max.** [Build a Max SDK external](hardware/modular/targets/max/README.md) from a portable Lab Protein. The export includes C++ sources, a panel map and a wired help patch.
- **GenExpr export.** Export Glass Reed or Eel from the Lab as editable DSP for a Max `gen~` codebox. The [Push 3 and Move guide](Docs/MAX_PUSH_MOVE.md) explains the separate Max for Live and RNBO steps, licenses and outstanding hardware checks.
- **Plug-ins.** Audio Units, CLAP and VST3, with their own windows, side chains, and a patch bay that gives any setting a knob or a jack. Each bundle is scanned in a process of its own. Running them apart from the app during playback is experimental.

Your own modules, presets (the arrow in a device's head) and whole device chains (**CHAIN**) can be saved and used in other songs.

![A synth as a Pure Data patch in the built-in editor](src/app/assets/patch-editor.png)

## Playing live

- **Set list and stage** (**⌥⌘0**): mark each song or section on the timeline and launch them by keyboard or pedal, with count-ins, endings and a backup mix. **PREFLIGHT** checks outputs, controllers, missing sounds and plug-ins. A second window shows lyrics, tempo and cues to the performers. [Stage guide](Docs/STAGE.md).
![The set list with the running order, the current cue and the performance controls](src/app/assets/set-list.png)

| Key in the set list | Action |
| --- | --- |
| Arrows | Previous or next row |
| **Return**, **1** to **9** | Launch the chosen row, or a row by number |
| **Space** | Stop, or launch from rest |
| **B** | Switch to the backup mix |
| **P** | Preflight |

- **Controls view** (**⌥⌘8**): four banks of eight controls that you assign, a touch mixer and a step editor. [Guide](Docs/Controls.md).

### DJ decks

**⌥⌘3** shows two, four or six decks with a searchable library. Tempo, beats and key are found in the background. Each deck has sync, key lock, hot cues, loops, roll, slip, a crossfader assignment, headphone cue and effect inserts. You can correct a beat grid by hand, and keep the last eight beats of a performance as clips. A USB stick written by Rekordbox comes in with its playlists, grids, keys and cues, and nothing on it is changed.

![DJ view with six decks and the library](src/app/assets/dj.png)

## Controllers, sync and hardware

Choose **View → Mappings** to open the manufacturer folders in the left browser. **View → MIDI Devices** (⌘3) shows the ports. Stop playback before adding hardware tracks.

- **[KOBOL Expander, K-2, Model D and CAT](Docs/BEHRINGER_ANALOG.md)** open under **View → Mappings → Behringer**. Choose **ADD ALL FOUR** to create separate tracks or open the [offline starter](Docs/Analog%20Desktops.symbiosis). Each track has a step sequencer, pitch ribbon, mono audio return and manual patch sheet.
- **[DeepMind 12 / 12D](Docs/DEEPMIND_12.md)** and **[opsix](Docs/OPSIX.md)** have dedicated panels under **View → Mappings → Behringer** and **View → Mappings → Korg**. Stop playback, match the channel, then choose **ADD TRACK → EDITOR**. **Settings → SYNTHS** also opens the editors. Start with **ON MOVE** on a single row for live edits.
- **[Behringer PRO-800](Docs/PRO-800.md)** opens from **View → Mappings → Behringer**. Choose **PRO-800** for the factory firmware or **PRO-8000** for Klaine 0.10+. Match the channel, click **ADD TRACK** and use **ROUTE** for the synth's analog output. **ON MOVE** arms silently. Under **SETUP**, save and blend local sounds or write a pattern to an empty automation lane. The [Symbiosis firmware branch](hardware/pro-8000/README.md) adds two-layer USB reads and oscillator and filter offsets per voice.
- **[Korg minilogue xd](Docs/MINILOGUE_XD_MIDI.md)** opens from **View → Mappings → Korg → minilogue xd → ADD XD TRACK**. Match the channel first. The track includes 40 panel links, six USER controls, a sequencer and an audio return. [Edit the widget](Docs/Widgets/minilogue%20xd.symbiosis-widget) or [browse the 14 oscillators](hardware/minilogue-xd/units/README.md). [Listen offline](Docs/Widgets/Minilogue%20xd.html) in a browser.
- **[Roland SH-4d](Docs/SH-4D.md)** opens from **View → Mappings → Roland → SH-4d → MAP 5 PARTS**. Play four Tone parts and a Rhythm track with 112 mapped controls. Route six stereo USB inputs and stereo playback in the same panel. Find the printable reference under **Help**.
- **MIDI.** In the **MIDI** tab, choose what each device may do: play, follow or lead the clock, control knobs, show the state. **Map mode** (**⌘M**) ties any control on screen to a knob or key.
- **[Grids and mixers](Docs/CONTROLLER_PROFILES.md)** include Launchpads, APCs, Push, Korg nanos, Midi Fighters, DJ controllers and a DIY USB MIDI template. [Build your own surface](Docs/GUIDE.md#build-your-own).
- **[Hardware widgets](Docs/Widgets/README.md)** put MIDI messages, a pad sequencer and audio returns on a track. Edit JSON to design your own controls.
- **[Launch Control XL](Docs/LAUNCH_CONTROL_XL.md)** gives you A Mix and B Device. Both layers can learn their own targets. MIDI maps stay with the source input even when multiple controllers send the same CC. [Open the XL starter](Docs/Open%20Launch%20Control%20XL.command).
- **[Akai APC64](Docs/APC64.md)** uses its DAW port for Session, steps, touch strips and OLED. **[monome Grid and Arc](Docs/MONOME.md)** use a macOS serialosc bridge. Both integrations have simulated tests and await hardware checks. [Open the controller build](Docs/Open%20Controllers.command).
- **[Push 1](Docs/PUSH_1.md)** launches clips, pages through eight scenes with Octave −/+, and sequences melodic MIDI or Drum Station. **Shift + Note** splits the melodic grid into 32 steps and 32 playing pads. [Eight-track session](Docs/Push%201%20Session.symbiosis) · [Printable control map](Docs/Push%201%20Quick%20Reference.pdf).
- **Sync.** MIDI clock in and out, and SynQ, our own network sync: a shared tempo and beat with no leader, with optional start and stop.
- **Nearby.** Bluetooth instruments and controllers, and other computers over Ethernet or Wi-Fi. A tablet, a controller or a computer that you follow asks once for the code on its screen. **Nothing on the network is encrypted, so use it on a network of your own.** [Guide](Docs/NEARBY.md).
- **Tablets and phones.** Play the local instrument or use an iPad, Android or Windows tablet to control ECODAW over a local network. iOS and Android have USB options too. [Build, pair and test](Docs/TABLETS.md).
- **Modular hardware.** CV in, eight CV output buses and automatic oscillator tuning, through a DC-coupled interface. **Read the [CV guide](Docs/CV.md) before you connect anything.**
- **MIDI time code** in and out.
- **Larger text**, and with VoiceOver spoken messages and values. VoiceOver cannot yet walk through the controls.

## Saving, sharing and export

- **⌘S** saves the song as a `.symbiosis` file. **File > Collect Sounds** copies the sounds it uses beside it. A sound that has moved can be found again with **File > Find Missing Sounds**.
- **File > Collect All and Save…** puts the song, its sounds and its earlier versions into one `.symbiosispack` file, which opens like a project. Plug-ins of other makers are not in it, only their settings. The file does not contain the name of your account. The Windows and Linux players do not open packs.
- **Versions** (**⌘5**) keeps earlier states while you work, and **⌥⌘S** keeps a named one. After a crash, the next start offers to go on where you were. **⌥⌘Z** lists every undo step.
- Tracks and devices go to another song with **⌘C** and **⌘V**.
- **Export** (**⇧⌘R**): the timeline, a loop, scenes, a clip, or **Live** to record what you play. One mix or stems, as WAV, AIFF, FLAC, ALAC or AAC, at a peak or loudness level of your choice. Files go to `Music/Symbiosis/Exports`, and nothing is overwritten.
| Export | Choices |
| --- | --- |
| What | Timeline, its loop, what plays now, scenes, the open clip, **Live** |
| Stems | By group, by track, or by role: voice, drums, bass and rest |
| Format | WAV and AIFF at 16, 24 or 32 bits; FLAC and ALAC at 16 or 24; AAC |
| Level | Peak at 0, −1, −3 or −6 dB, or −9, −14, −16 or −23 LUFS |
| Extras | Dither, fades, a tail until quiet, title, tempo and marker tags |

- **DAWproject** import and export, with a preview of what transfers. Not yet tried with files from other programs. [Guide](Docs/DAWPROJECT.md).

### Keys to start with

| Keys | Action |
| --- | --- |
| **Space**, **R** | Play and stop; record |
| **M** or **⌘K** | Play notes on the computer keys |
| **C** or **⇧⌘K** | Metronome |
| **Tab**, **⌘6**, **⌘7** | Grid or timeline, rack, lab |
| **⌘P**, **⌘F** | Find a command; search the browser |
| **⌘T**, **⇧⌘T**, **⇧⌘M** | New audio track, MIDI track, clip |
| **⌘Z**, **⇧⌘Z** | Undo, redo |

The menus and the [manual](Docs/USER_MANUAL.md#19-keyboard-shortcuts) have the rest.

## Limits

The main ones. The [guide](Docs/GUIDE.md#limits) has the full list.

- The editor is for macOS only. Windows plays songs; Linux also records and takes MIDI. The players read WAV, Wave64, AIFF, AU, CAF, FLAC and Apple Lossless, omit plug-ins and do not run Pure Data.
- **Untried with real hardware:** control surfaces, Bluetooth instruments, a second computer, large audio interfaces, CV, the game controller, the tablet app, the MPC builds, and the [project export and controller profile for the Behringer KICK](Docs/GROOVEBOX.md).
- **Not judged by ear:** much of the newest work, including the drum modules, the star compressors, DICE, the voice effects and the eight new polysynths.
- Models of hardware follow published circuits and figures, or were set by ear. None was measured from a real unit.
- A plug-in that crashes can take the app with it unless it runs apart. VST2 is not supported.
- No MIDI time code or machine control. MIDI tracks cannot choose which device gets their notes.
- A score has one meter per clip and no printed pages. Lyrics analysis knows American English only.
- Exports cannot hear audio inputs or outside instruments; use **Live**.
- Watershed was measured with electronic music made in Symbiosis, not with recordings of singers or bands.

## Where to read more

| Document | For |
| --- | --- |
| [User manual](Docs/USER_MANUAL.md) | How to work with the app |
| [Device reference](Docs/DEVICE_REFERENCE.md) | Every device with its jacks and settings |
| [Detailed guide](Docs/GUIDE.md) | Everything, area by area, with all the pictures |
| [Feature readiness](Docs/READINESS.md) | What is done, untried and missing |
| [Feature proposals](Docs/FEATURE_PROPOSALS.md), [roadmap](Docs/DAW_FEATURE_COMPLETENESS.md), [features to build in Zig](Docs/NATIVE_FEATURES.md) | What comes next |
| [Stage](Docs/STAGE.md), [control surfaces](Docs/CONTROL.md), [controls view](Docs/Controls.md), [mixing](Docs/MIXING.md) | Playing and mixing |
| [Interfaces](Docs/INTERFACES.md), [consoles](Docs/CONSOLES.md), [CV](Docs/CV.md), [MIDI profiles](Docs/MIDI_PROFILES.md) | Hardware around the computer |
| [Platforms](Docs/PLATFORMS.md), [tablets](Docs/TABLETS.md), [Nearby](Docs/NEARBY.md), [MPC](Docs/MPC.md), [Behringer KICK](Docs/GROOVEBOX.md), [hardware](Docs/HARDWARE.md) | Other machines |
| [Pure Data](Docs/PURE_DATA.md), [DAWproject](Docs/DAWPROJECT.md), [stem separation](Docs/STEM_SEPARATION.md), [web services](Docs/WEB_SERVICES.md) | Single topics |

Practice songs lie in [Docs](Docs), for example [Phase Workshop](Docs/Phase%20Workshop.symbiosis), [Voltage Garden](Docs/Voltage%20Garden.symbiosis), [Glitch Lab](Docs/Glitch%20Lab.symbiosis), [Canyon48](Docs/Canyon48.symbiosis), [Cabinets](Docs/Cabinets.symbiosis), [Tempo Practice](Docs/Tempo%20Practice.symbiosis) and [Stage Practice](Docs/Stage%20Practice.symbiosis).

## For developers

ECODAW is written in Zig. `Symbiosis` below means `zig-out/Symbiosis.app/Contents/MacOS/Symbiosis`, or `zig build run --`.

| Command | What it does |
| --- | --- |
| `Symbiosis help` | Lists the commands |
| `Symbiosis song.symbiosis` | Opens a project |
| `Symbiosis render out.wav 8 song.symbiosis` | Renders eight bars without a window |
| `Symbiosis picture out.bmp 6 rack devices 1360x820` | Draws a window to a file |
| `Symbiosis modules` | Lists all modules with their jacks and settings |
| `zig build test` | Runs every test |
| `zig build test-app -- recording` | Runs the app tests with a matching name |
| `zig build test-graph`, `zig build bench-graph -Doptimize=ReleaseSafe` | Scheduler checks and timing |

Other test steps include `test-synth`, `test-fx`, `test-analog`, `test-midi`, `test-theory`, `test-words`, `test-watershed`, `test-starling`, `test-protein`, `test-plug` and `test-drivers`.

| Folder | Contents |
| --- | --- |
| [src/rack](src/rack) | Signals, modules, tracks, the patch and its compiled plan, plug-ins, the audio-thread engine |
| [src/app](src/app) | Project files, versions, recording, automation, export, undo, devices, the window |
| [src/synth](src/synth), [src/analog](src/analog), [src/drums](src/drums) | Oscillators, filters, circuit models, drum synths |
| [src/fx](src/fx), [src/midi](src/midi), [src/motion](src/motion), [src/chrono](src/chrono) | Effects, MIDI effects, modulation, sequencer patterns |
| [src/theory](src/theory), [src/words](src/words) | Chords and scores; syllables and rhymes |
| [src/watershed](src/watershed), [src/starling](src/starling), [src/protein](src/protein) | Stem separation, notes from sound, Proteins |
| [src/plug](src/plug), [src/drivers](src/drivers), [src/performance](src/performance) | Devices as plug-ins; Windows and Linux audio and MIDI; hardware actions |

How it works, in short: cable edits compile a new plan that the audio thread takes over at the next block, so edits do not stop playback. The audio thread never waits, allocates or frees. Ports of older synths and effects are [tested against the output of the originals](Docs/GUIDE.md#how-it-works). The [device reference](Docs/DEVICE_REFERENCE.md) is generated by `tools/device_reference.py`, and the pictures are drawn by the window code ([how](tools/pictures/README.md)).

## Licence

ECODAW is under the [MIT licence](LICENSE).

Some parts have their own licences:

| Part | Licence |
| --- | --- |
| Grain | [Apache-2.0](src/grain/LICENSE) |
| CLAP and VST3 interface definitions | MIT ([CLAP](src/rack/plugin/CLAP-LICENSE.txt), [VST3](src/rack/plugin/VST3-LICENSE.txt)) |
| Pure Data, by Miller Puckette and others | [Its BSD licence](https://github.com/pure-data/pure-data/blob/0.57-1/LICENSE.txt), also in the app |
| MTS-ESP, by ODDSound | [A licence that allows any use](https://github.com/ODDSound/MTS-ESP/blob/main/LICENSE). The app contains `libMTS`, published without source |
| Typeface | [Its licence](src/app/assets/FONT-LICENSE.txt) |
| Score signs from Bravura | [SIL Open Font License](src/app/assets/SIGNS-LICENSE.txt) |
| Words from the CMU Pronouncing Dictionary and WordNet | [Their licences](src/words/WORDS-LICENSE.txt) |

The Watershed network is not in this repository; a build takes a copy of it into the app. Its authors release it under the [MIT licence](https://github.com/ArchiMickey/SubRoformer/blob/main/docs/checkpoints.md), but some of its training songs are not free for commercial use. See [the report](Docs/STEM_SEPARATION.md).

## Devices and hardware

[Audio devices](#audio-devices) · [MIDI](#midi) · [Hardware](#hardware) · [Poly](#poly) · [Rack](#rack) · [Studio](#studio) · [Pure Data](#pure-data)

Each picture and name opens the page about that device.

### Audio devices

Effects, drums and samplers. [Browse the full-size effects panels](Docs/EffectPanels.md).

| Picture | Device | What it is |
| --- | --- | --- |
| <a href="Docs/EffectPanels.md#70s-pedals"><img src="Docs/EffectPanels/fuzz701.png" alt="Fuzz701" width="220"></a> | [70s pedals](Docs/EffectPanels.md#70s-pedals) | [Build a pedalboard](src/fx/Pedals/README.md) with parallel amps, eight stompboxes and [send and return controls](Docs/EffectPanels.md#pedalboard-routing). |
| <a href="Docs/EffectPanels.md#modern-pedals"><img src="Docs/EffectPanels/spiral_d2.png" alt="Spiral D2" width="220"></a> | [Modern pedals](Docs/EffectPanels.md#modern-pedals) | Stack [Cinder X](Docs/EffectPanels.md#cinder_x) and [Spiral D2](Docs/EffectPanels.md#spiral_d2) with [Velvet Sky 80](Docs/EffectPanels.md#velvet_sky80) in [Neon Current](src/fx/Pedals/Modern/README.md). |
| <a href="Docs/EffectPanels.md#80s-fx"><img src="Docs/EffectPanels/tide_relay80.png" alt="80s FX" width="220"></a> | [80s FX](Docs/EffectPanels.md#80s-fx) | Thirteen stereo effects with [wide and 3U panels](Docs/EffectPanels.md#80s-fx) and [listening studies](src/fx/80s/Research.md). |
| <a href="Docs/EffectPanels.md#compressors"><img src="Docs/EffectPanels/vintage_comp.png" alt="Vintage compressors" width="220"></a> | [Vintage compressors](Docs/EffectPanels.md#compressors) · [Reference](Docs/compressors.md) | Vintage D02, paired gain stages and dynamics tools. |
| <a href="Docs/EffectPanels.md#dual_compressor"><img src="Docs/EffectPanels/dual_compressor.png" alt="Dual Comp D03" width="220"></a> | [Dual Comp D03](Docs/EffectPanels.md#dual_compressor) · [Reference](Docs/DEVICE_REFERENCE.md#dynamics) | Two compressors with independent controls. |
| <a href="Docs/EffectPanels.md#sirius"><img src="Docs/EffectPanels/sirius.png" alt="Star compressors" width="220"></a> | [Star compressors](Docs/EffectPanels.md#sirius) · [Reference](Docs/compressors.md) | Twelve compressor designs and two multi-model devices. |
| <a href="Docs/EffectPanels.md#preamps"><img src="Docs/EffectPanels/preamp-three-stage.png" alt="Glowworm preamps" width="220"></a> | [Glowworm preamps](Docs/EffectPanels.md#preamps) · [Reference](Docs/vintage_preamps.md) | Thirteen circuit selections, including tube, transistor and op-amp designs. |
| <a href="Docs/EffectPanels.md#preamps"><img src="Docs/EffectPanels/mixer.png" alt="Preamps in the mixer" width="220"></a> | [Preamps in the mixer](Docs/EffectPanels.md#preamps) · [Reference](Docs/vintage_preamps.md) | Compare channel strips and their preamp settings. |
| <a href="Docs/DEVICE_REFERENCE.md#eq-and-filters"><img src="src/app/assets/channel-eqs.png" alt="EQ and filters" width="220"></a> | [EQ and filters](Docs/DEVICE_REFERENCE.md#eq-and-filters) | Channel EQ models and filters. |
| <a href="Docs/DEVICE_REFERENCE.md#drive"><img src="src/app/assets/drive.png" alt="Drive and amps" width="220"></a> | [Drive and amps](Docs/DEVICE_REFERENCE.md#drive) | Pedals, amplifiers, cabinets. |
| <a href="Docs/GUIDE.md#two-amplifiers-at-once"><img src="src/app/assets/twin-amps.png" alt="Twin amp suites" width="220"></a> | [Twin amp suites](Docs/GUIDE.md#two-amplifiers-at-once) | Two amplifiers side by side. |
| <a href="Docs/DEVICE_REFERENCE.md#modulation"><img src="src/app/assets/sway.png" alt="Modulation" width="220"></a> | [Modulation](Docs/DEVICE_REFERENCE.md#modulation) | Chorus, flanger, phaser. |
| <a href="Docs/EffectPanels.md#reverbs"><img src="Docs/EffectPanels/vesper80.png" alt="Reverbs" width="220"></a> | [Reverbs](Docs/EffectPanels.md#reverbs) · [Reference](Docs/reverb.md) | Rooms, springs, plates and digital algorithms. |
| <a href="Docs/EffectPanels.md#great_basin"><img src="Docs/EffectPanels/great_basin.png" alt="Great Basin" width="220"></a> | [Great Basin](Docs/EffectPanels.md#great_basin) · [Reference](Docs/DEVICE_REFERENCE.md#delay-and-reverb) | Hall with frequency-dependent decay. |
| <a href="Docs/EffectPanels.md#rev"><img src="Docs/EffectPanels/rev.png" alt="Rev" width="220"></a> | [Rev](Docs/EffectPanels.md#rev) · [Reference](Docs/reverb.md) | Room dimensions and surface materials. |
| <a href="Docs/EffectPanels.md#delays"><img src="Docs/EffectPanels/echo_canyon.png" alt="Delays" width="220"></a> | [Delays](Docs/EffectPanels.md#delays) · [Reference](Docs/delays.md) | Tape echo, oil can and repeat processors. |
| <a href="Docs/EffectPanels.md#horizon80"><img src="Docs/EffectPanels/horizon80.png" alt="Horizon T14" width="220"></a> | [Horizon T14](Docs/EffectPanels.md#horizon80) · [Reference](Docs/delays.md) | Vintage and modern digital delay. |
| <a href="Docs/EffectPanels.md#mockingbird"><img src="Docs/EffectPanels/mockingbird.png" alt="Pitch and resonance" width="220"></a> | [Pitch and resonance](Docs/EffectPanels.md#mockingbird) · [Reference](Docs/DEVICE_REFERENCE.md#pitch-and-resonance) | Pitch and echo controls. |
| <a href="Docs/DEVICE_REFERENCE.md#voice"><img src="src/app/assets/voices.png" alt="Voice effects" width="220"></a> | [Voice effects](Docs/DEVICE_REFERENCE.md#voice) | Vocoder, talk box, speech. |
| <a href="Docs/USER_MANUAL.md#dice-stutter-and-repeat"><img src="src/app/assets/dice.png" alt="DICE" width="220"></a> | [DICE](Docs/USER_MANUAL.md#dice-stutter-and-repeat) | Stutter and beat repeat. |
| <a href="Docs/DrumStation.md"><img src="Docs/DrumStation.png" alt="Drum Station" width="220"></a> | [Drum Station](Docs/DrumStation.md) | 128 pads, each with three insert slots. |
| <a href="Docs/DRUM_MODULES.md"><img src="src/app/assets/drums.png" alt="Drum modules" width="220"></a> | [Drum modules](Docs/DRUM_MODULES.md) | Drum circuits and sequencer. |
| <a href="Docs/SliceX4/README.md"><img src="Docs/SliceX4/Panel.png" alt="Slice X4" width="220"></a> | [Slice X4](Docs/SliceX4/README.md) | Four-row loop slicer. |
| <a href="Docs/SAMPLING_KEYBOARDS.md"><img src="src/app/assets/sample-keys.png" alt="Sample Keys E1" width="220"></a> | [Sample Keys E1](Docs/SAMPLING_KEYBOARDS.md) | Play your own samples. |

<!-- effect-previews -->

<details>
<summary>Live tools · 7 panels</summary>

| | | | |
| :---: | :---: | :---: | :---: |
| <a href="Docs/EffectPanels.md#loop_loom"><img width="185" src="Docs/EffectPanels/loop_loom.png" alt="Loop Loom"><br>Loop Loom</a> | <a href="Docs/EffectPanels.md#send_return"><img width="185" src="Docs/EffectPanels/send_return.png" alt="Out & Back"><br>Out & Back</a> | <a href="Docs/EffectPanels.md#midi_scope"><img width="185" src="Docs/EffectPanels/midi_scope.png" alt="Note Glass"><br>Note Glass</a> | <a href="Docs/EffectPanels.md#mpe_bend"><img width="185" src="Docs/EffectPanels/mpe_bend.png" alt="Touch Map"><br>Touch Map</a> |
| <a href="Docs/EffectPanels.md#pulse_follow"><img width="185" src="Docs/EffectPanels/pulse_follow.png" alt="Pulse Pilot"><br>Pulse Pilot</a> | <a href="Docs/EffectPanels.md#lathe"><img width="185" src="Docs/EffectPanels/lathe.png" alt="Groove Dust"><br>Groove Dust</a> | <a href="Docs/EffectPanels.md#delay"><img width="185" src="Docs/EffectPanels/delay.png" alt="Delay T10"><br>Delay T10</a> |  |

</details>

<details>
<summary>Pedalboard routing · 2 panels</summary>

| | | | |
| :---: | :---: | :---: | :---: |
| <a href="Docs/EffectPanels.md#board_split"><img width="185" src="Docs/EffectPanels/board_split.png" alt="Pedalboard"><br>Pedalboard</a> | <a href="Docs/EffectPanels.md#board_return"><img width="185" src="Docs/EffectPanels/board_return.png" alt="Board Return"><br>Board Return</a> |  |  |

</details>

<details>
<summary>70s pedals · 8 panels</summary>

| | | | |
| :---: | :---: | :---: | :---: |
| <a href="Docs/EffectPanels.md#fuzz701"><img width="185" src="Docs/EffectPanels/fuzz701.png" alt="Fuzz701"><br>Fuzz701</a> | <a href="Docs/EffectPanels.md#wah701"><img width="185" src="Docs/EffectPanels/wah701.png" alt="Wah701"><br>Wah701</a> | <a href="Docs/EffectPanels.md#boost701"><img width="185" src="Docs/EffectPanels/boost701.png" alt="Boost701"><br>Boost701</a> | <a href="Docs/EffectPanels.md#fuzz702"><img width="185" src="Docs/EffectPanels/fuzz702.png" alt="Fuzz702"><br>Fuzz702</a> |
| <a href="Docs/EffectPanels.md#fuzz703"><img width="185" src="Docs/EffectPanels/fuzz703.png" alt="Fuzz703"><br>Fuzz703</a> | <a href="Docs/EffectPanels.md#drive701"><img width="185" src="Docs/EffectPanels/drive701.png" alt="Drive701"><br>Drive701</a> | <a href="Docs/EffectPanels.md#vibe701"><img width="185" src="Docs/EffectPanels/vibe701.png" alt="Vibe701"><br>Vibe701</a> | <a href="Docs/EffectPanels.md#chorus701"><img width="185" src="Docs/EffectPanels/chorus701.png" alt="Chorus701"><br>Chorus701</a> |

</details>

<details>
<summary>Modern pedals · 3 panels</summary>

| | | | |
| :---: | :---: | :---: | :---: |
| <a href="Docs/EffectPanels.md#fang_x"><img width="185" src="Docs/EffectPanels/fang_x.png" alt="Fang X"><br>Fang X</a> | <a href="Docs/EffectPanels.md#cinder_x"><img width="185" src="Docs/EffectPanels/cinder_x.png" alt="Cinder X"><br>Cinder X</a> | <a href="Docs/EffectPanels.md#spiral_d2"><img width="185" src="Docs/EffectPanels/spiral_d2.png" alt="Spiral D2"><br>Spiral D2</a> |  |

</details>

<details>
<summary>80s FX · 13 panels</summary>

| | | | |
| :---: | :---: | :---: | :---: |
| <a href="Docs/EffectPanels.md#velvet_sky80"><img width="185" src="Docs/EffectPanels/velvet_sky80.png" alt="Velvet Sky 80"><br>Velvet Sky 80</a> | <a href="Docs/EffectPanels.md#arc_flange80"><img width="185" src="Docs/EffectPanels/arc_flange80.png" alt="Arc Flange 80"><br>Arc Flange 80</a> | <a href="Docs/EffectPanels.md#tide_relay80"><img width="185" src="Docs/EffectPanels/tide_relay80.png" alt="Tide Relay 80"><br>Tide Relay 80</a> | <a href="Docs/EffectPanels.md#glass_nave80"><img width="185" src="Docs/EffectPanels/glass_nave80.png" alt="Glass Nave 80"><br>Glass Nave 80</a> |
| <a href="Docs/EffectPanels.md#cut_bloom80"><img width="185" src="Docs/EffectPanels/cut_bloom80.png" alt="Cut Bloom 80"><br>Cut Bloom 80</a> | <a href="Docs/EffectPanels.md#canal_loop80"><img width="185" src="Docs/EffectPanels/canal_loop80.png" alt="Canal Loop 80"><br>Canal Loop 80</a> | <a href="Docs/EffectPanels.md#dusk_choir80"><img width="185" src="Docs/EffectPanels/dusk_choir80.png" alt="Dusk Choir 80"><br>Dusk Choir 80</a> | <a href="Docs/EffectPanels.md#copper_air80"><img width="185" src="Docs/EffectPanels/copper_air80.png" alt="Copper Air 80"><br>Copper Air 80</a> |
| <a href="Docs/EffectPanels.md#harmonize80"><img width="185" src="Docs/EffectPanels/harmonize80.png" alt="Harmonize 80"><br>Harmonize 80</a> | <a href="Docs/EffectPanels.md#reel_mist80"><img width="185" src="Docs/EffectPanels/reel_mist80.png" alt="Reel Mist 80"><br>Reel Mist 80</a> | <a href="Docs/EffectPanels.md#ecofx4"><img width="185" src="Docs/EffectPanels/ecofx4.png" alt="ECOFX 4"><br>ECOFX 4</a> | <a href="Docs/EffectPanels.md#horizon80"><img width="185" src="Docs/EffectPanels/horizon80.png" alt="Horizon T14"><br>Horizon T14</a> |
| <a href="Docs/EffectPanels.md#vesper80"><img width="185" src="Docs/EffectPanels/vesper80.png" alt="Vesper R12"><br>Vesper R12</a> |  |  |  |

</details>

<details>
<summary>Compressors · 33 panels</summary>

| | | | |
| :---: | :---: | :---: | :---: |
| <a href="Docs/EffectPanels.md#vintage_comp"><img width="185" src="Docs/EffectPanels/vintage_comp.png" alt="Vintage D02"><br>Vintage D02</a> | <a href="Docs/EffectPanels.md#dual_compressor"><img width="185" src="Docs/EffectPanels/dual_compressor.png" alt="Dual Comp D03"><br>Dual Comp D03</a> | <a href="Docs/EffectPanels.md#d1_pressure"><img width="185" src="Docs/EffectPanels/d1_pressure.png" alt="D1 Pressure"><br>D1 Pressure</a> | <a href="Docs/EffectPanels.md#compressor"><img width="185" src="Docs/EffectPanels/compressor.png" alt="Boa D01"><br>Boa D01</a> |
| <a href="Docs/EffectPanels.md#procyon"><img width="185" src="Docs/EffectPanels/procyon.png" alt="X_01 Procyon"><br>X_01 Procyon</a> | <a href="Docs/EffectPanels.md#sirius"><img width="185" src="Docs/EffectPanels/sirius.png" alt="X_02 Sirius"><br>X_02 Sirius</a> | <a href="Docs/EffectPanels.md#polaris"><img width="185" src="Docs/EffectPanels/polaris.png" alt="X_03 Polaris"><br>X_03 Polaris</a> | <a href="Docs/EffectPanels.md#regulus"><img width="185" src="Docs/EffectPanels/regulus.png" alt="X_04 Regulus"><br>X_04 Regulus</a> |
| <a href="Docs/EffectPanels.md#scorpius"><img width="185" src="Docs/EffectPanels/scorpius.png" alt="X_05 Scorpius"><br>X_05 Scorpius</a> | <a href="Docs/EffectPanels.md#altair"><img width="185" src="Docs/EffectPanels/altair.png" alt="X_06 Altair"><br>X_06 Altair</a> | <a href="Docs/EffectPanels.md#spica"><img width="185" src="Docs/EffectPanels/spica.png" alt="X_07 Spica"><br>X_07 Spica</a> | <a href="Docs/EffectPanels.md#algol"><img width="185" src="Docs/EffectPanels/algol.png" alt="X_08 Algol"><br>X_08 Algol</a> |
| <a href="Docs/EffectPanels.md#capella"><img width="185" src="Docs/EffectPanels/capella.png" alt="X_09 Capella"><br>X_09 Capella</a> | <a href="Docs/EffectPanels.md#canopus"><img width="185" src="Docs/EffectPanels/canopus.png" alt="X_10 Canopus"><br>X_10 Canopus</a> | <a href="Docs/EffectPanels.md#deneb"><img width="185" src="Docs/EffectPanels/deneb.png" alt="X_11 Deneb"><br>X_11 Deneb</a> | <a href="Docs/EffectPanels.md#arcturus"><img width="185" src="Docs/EffectPanels/arcturus.png" alt="X_12 Arcturus"><br>X_12 Arcturus</a> |
| <a href="Docs/EffectPanels.md#perseids"><img width="185" src="Docs/EffectPanels/perseids.png" alt="X_13 Perseids"><br>X_13 Perseids</a> | <a href="Docs/EffectPanels.md#almanac"><img width="185" src="Docs/EffectPanels/almanac.png" alt="X_14 Almanac"><br>X_14 Almanac</a> | <a href="Docs/EffectPanels.md#five_band_comp"><img width="185" src="Docs/EffectPanels/five_band_comp.png" alt="5-Band D04"><br>5-Band D04</a> | <a href="Docs/EffectPanels.md#spectral_comp"><img width="185" src="Docs/EffectPanels/spectral_comp.png" alt="Spectral D05"><br>Spectral D05</a> |
| <a href="Docs/EffectPanels.md#multiband"><img width="185" src="Docs/EffectPanels/multiband.png" alt="Chimera D12"><br>Chimera D12</a> | <a href="Docs/EffectPanels.md#river_stone"><img width="185" src="Docs/EffectPanels/river_stone.png" alt="Pebble D06"><br>Pebble D06</a> | <a href="Docs/EffectPanels.md#drawn_ducker"><img width="185" src="Docs/EffectPanels/drawn_ducker.png" alt="Ducker D07"><br>Ducker D07</a> | <a href="Docs/EffectPanels.md#gate"><img width="185" src="Docs/EffectPanels/gate.png" alt="Airlock D08"><br>Airlock D08</a> |
| <a href="Docs/EffectPanels.md#denoiser"><img width="185" src="Docs/EffectPanels/denoiser.png" alt="Hush D18"><br>Hush D18</a> | <a href="Docs/EffectPanels.md#limiter"><img width="185" src="Docs/EffectPanels/limiter.png" alt="Firmament D09"><br>Firmament D09</a> | <a href="Docs/EffectPanels.md#microdynamics"><img width="185" src="Docs/EffectPanels/microdynamics.png" alt="Finch D10"><br>Finch D10</a> | <a href="Docs/EffectPanels.md#clipper"><img width="185" src="Docs/EffectPanels/clipper.png" alt="Timber D11"><br>Timber D11</a> |
| <a href="Docs/EffectPanels.md#drum_bus"><img width="185" src="Docs/EffectPanels/drum_bus.png" alt="Stampede D13"><br>Stampede D13</a> | <a href="Docs/EffectPanels.md#loudness"><img width="185" src="Docs/EffectPanels/loudness.png" alt="Tidemark D14"><br>Tidemark D14</a> | <a href="Docs/EffectPanels.md#transient"><img width="185" src="Docs/EffectPanels/transient.png" alt="Transient D15"><br>Transient D15</a> | <a href="Docs/EffectPanels.md#utility"><img width="185" src="Docs/EffectPanels/utility.png" alt="Compass D16"><br>Compass D16</a> |
| <a href="Docs/EffectPanels.md#macros"><img width="185" src="Docs/EffectPanels/macros.png" alt="Macros"><br>Macros</a> |  |  |  |

</details>

<details>
<summary>Preamps · 15 panels</summary>

| | | | |
| :---: | :---: | :---: | :---: |
| <a href="Docs/EffectPanels.md#preamp"><img width="185" src="Docs/EffectPanels/preamp.png" alt="Glowworm X02"><br>Glowworm X02</a> | <a href="Docs/EffectPanels.md#preamp-three-stage"><img width="185" src="Docs/EffectPanels/preamp-three-stage.png" alt="3-Stage A"><br>3-Stage A</a> | <a href="Docs/EffectPanels.md#preamp-bipolar"><img width="185" src="Docs/EffectPanels/preamp-bipolar.png" alt="Bipolar OA"><br>Bipolar OA</a> | <a href="Docs/EffectPanels.md#preamp-tube-bias"><img width="185" src="Docs/EffectPanels/preamp-tube-bias.png" alt="Tube Bias"><br>Tube Bias</a> |
| <a href="Docs/EffectPanels.md#preamp-triode"><img width="185" src="Docs/EffectPanels/preamp-triode.png" alt="Triode"><br>Triode</a> | <a href="Docs/EffectPanels.md#preamp-pentode"><img width="185" src="Docs/EffectPanels/preamp-pentode.png" alt="Pentode"><br>Pentode</a> | <a href="Docs/EffectPanels.md#preamp-germanium"><img width="185" src="Docs/EffectPanels/preamp-germanium.png" alt="Germanium"><br>Germanium</a> | <a href="Docs/EffectPanels.md#preamp-jfet"><img width="185" src="Docs/EffectPanels/preamp-jfet.png" alt="JFET"><br>JFET</a> |
| <a href="Docs/EffectPanels.md#preamp-op-amp"><img width="185" src="Docs/EffectPanels/preamp-op-amp.png" alt="Op-amp"><br>Op-amp</a> | <a href="Docs/EffectPanels.md#preamp-push-pull"><img width="185" src="Docs/EffectPanels/preamp-push-pull.png" alt="Push-pull"><br>Push-pull</a> | <a href="Docs/EffectPanels.md#preamp-class-ab"><img width="185" src="Docs/EffectPanels/preamp-class-ab.png" alt="Class AB"><br>Class AB</a> | <a href="Docs/EffectPanels.md#preamp-discrete"><img width="185" src="Docs/EffectPanels/preamp-discrete.png" alt="Discrete"><br>Discrete</a> |
| <a href="Docs/EffectPanels.md#preamp-cascode"><img width="185" src="Docs/EffectPanels/preamp-cascode.png" alt="Cascode"><br>Cascode</a> | <a href="Docs/EffectPanels.md#console"><img width="185" src="Docs/EffectPanels/console.png" alt="Conflux X01"><br>Conflux X01</a> | <a href="Docs/EffectPanels.md#color"><img width="185" src="Docs/EffectPanels/color.png" alt="Color X13"><br>Color X13</a> |  |

</details>

<details>
<summary>Delays · 17 panels</summary>

| | | | |
| :---: | :---: | :---: | :---: |
| <a href="Docs/EffectPanels.md#echo_canyon"><img width="185" src="Docs/EffectPanels/echo_canyon.png" alt="Canyon T04"><br>Canyon T04</a> | <a href="Docs/EffectPanels.md#oil_can"><img width="185" src="Docs/EffectPanels/oil_can.png" alt="Oil Can T13"><br>Oil Can T13</a> | <a href="Docs/EffectPanels.md#echo"><img width="185" src="Docs/EffectPanels/echo.png" alt="Valley T01"><br>Valley T01</a> | <a href="Docs/EffectPanels.md#twin_delay"><img width="185" src="Docs/EffectPanels/twin_delay.png" alt="Binary T02"><br>Binary T02</a> |
| <a href="Docs/EffectPanels.md#cricket"><img width="185" src="Docs/EffectPanels/cricket.png" alt="Cricket T05"><br>Cricket T05</a> | <a href="Docs/EffectPanels.md#mockingbird"><img width="185" src="Docs/EffectPanels/mockingbird.png" alt="Mimic T06"><br>Mimic T06</a> | <a href="Docs/EffectPanels.md#pollen"><img width="185" src="Docs/EffectPanels/pollen.png" alt="Pollen T03"><br>Pollen T03</a> | <a href="Docs/EffectPanels.md#rainfall"><img width="185" src="Docs/EffectPanels/rainfall.png" alt="Rainfall T12"><br>Rainfall T12</a> |
| <a href="Docs/EffectPanels.md#ricochet"><img width="185" src="Docs/EffectPanels/ricochet.png" alt="Ricochet T15"><br>Ricochet T15</a> | <a href="Docs/EffectPanels.md#beat_repeat"><img width="185" src="Docs/EffectPanels/beat_repeat.png" alt="Rattle T07"><br>Rattle T07</a> | <a href="Docs/EffectPanels.md#dice"><img width="185" src="Docs/EffectPanels/dice.png" alt="DICE T11"><br>DICE T11</a> | <a href="Docs/EffectPanels.md#memory_scramble"><img width="185" src="Docs/EffectPanels/memory_scramble.png" alt="Scramble T08"><br>Scramble T08</a> |
| <a href="Docs/EffectPanels.md#time_bender"><img width="185" src="Docs/EffectPanels/time_bender.png" alt="Bender T09"><br>Bender T09</a> | <a href="Docs/EffectPanels.md#flecks"><img width="185" src="Docs/EffectPanels/flecks.png" alt="Flecks T16"><br>Flecks T16</a> | <a href="Docs/EffectPanels.md#cl1_repeat"><img width="185" src="Docs/EffectPanels/cl1_repeat.png" alt="CL1 Repeat"><br>CL1 Repeat</a> | <a href="Docs/EffectPanels.md#cl1_memory"><img width="185" src="Docs/EffectPanels/cl1_memory.png" alt="CL1 Memory"><br>CL1 Memory</a> |
| <a href="Docs/EffectPanels.md#slice_x4"><img width="185" src="Docs/EffectPanels/slice_x4.png" alt="Slice X4"><br>Slice X4</a> |  |  |  |

</details>

<details>
<summary>Reverbs · 12 panels</summary>

| | | | |
| :---: | :---: | :---: | :---: |
| <a href="Docs/EffectPanels.md#rev"><img width="185" src="Docs/EffectPanels/rev.png" alt="Rev"><br>Rev</a> | <a href="Docs/EffectPanels.md#great_basin"><img width="185" src="Docs/EffectPanels/great_basin.png" alt="Basin R03"><br>Basin R03</a> | <a href="Docs/EffectPanels.md#reverb"><img width="185" src="Docs/EffectPanels/reverb.png" alt="Temple R01"><br>Temple R01</a> | <a href="Docs/EffectPanels.md#crystal_caves"><img width="185" src="Docs/EffectPanels/crystal_caves.png" alt="Caves R02"><br>Caves R02</a> |
| <a href="Docs/EffectPanels.md#cistern"><img width="185" src="Docs/EffectPanels/cistern.png" alt="Cistern R04"><br>Cistern R04</a> | <a href="Docs/EffectPanels.md#frozen_lake"><img width="185" src="Docs/EffectPanels/frozen_lake.png" alt="Glacier R05"><br>Glacier R05</a> | <a href="Docs/EffectPanels.md#hot_spring"><img width="185" src="Docs/EffectPanels/hot_spring.png" alt="Spring R06"><br>Spring R06</a> | <a href="Docs/EffectPanels.md#chamber"><img width="185" src="Docs/EffectPanels/chamber.png" alt="Chamber R11"><br>Chamber R11</a> |
| <a href="Docs/EffectPanels.md#fossil"><img width="185" src="Docs/EffectPanels/fossil.png" alt="Fossil R07"><br>Fossil R07</a> | <a href="Docs/EffectPanels.md#wolf_space"><img width="185" src="Docs/EffectPanels/wolf_space.png" alt="Wolf Echo R08"><br>Wolf Echo R08</a> | <a href="Docs/EffectPanels.md#spectral_freeze"><img width="185" src="Docs/EffectPanels/spectral_freeze.png" alt="Freeze R09"><br>Freeze R09</a> | <a href="Docs/EffectPanels.md#sapphire"><img width="185" src="Docs/EffectPanels/sapphire.png" alt="Sapphire R10"><br>Sapphire R10</a> |

</details>

<!-- end-effect-previews -->

### MIDI

Notes, sequencing and control messages.

| Picture | Device | What it is |
| --- | --- | --- |
| <a href="Docs/DEVICE_REFERENCE.md#midi-effects"><img src="src/app/assets/zones.png" alt="MIDI effects and Zones" width="220"></a> | [MIDI effects and Zones](Docs/DEVICE_REFERENCE.md#midi-effects) | Arpeggiator, chords, scale, splits. |
| <a href="Docs/GUIDE.md#the-tracker"><img src="src/app/assets/tracker.png" alt="Tracker" width="220"></a> | [Tracker](Docs/GUIDE.md#the-tracker) | MIDI clips as a tracker. |
| <a href="Docs/GUIDE.md#chords"><img src="src/app/assets/chord-pads.png" alt="Chords" width="220"></a> | [Chords](Docs/GUIDE.md#chords) | Chord pads and progressions. |
| <a href="Docs/DEVICE_REFERENCE.md#motion-generators"><img src="src/app/assets/motion.png" alt="Motion sequencers" width="220"></a> | [Motion sequencers](Docs/DEVICE_REFERENCE.md#motion-generators) | Gravity, orbit, Markov and more. |
| <a href="Docs/GUIDE.md#notes-from-a-sound"><img src="src/app/assets/starling.png" alt="Starling" width="220"></a> | [Starling](Docs/GUIDE.md#notes-from-a-sound) | Audio to MIDI. |
| <a href="Docs/CONTROL.md"><img src="src/app/assets/midi-control.png" alt="MIDI Control" width="220"></a> | [MIDI Control](Docs/CONTROL.md) | Send CC, NRPN and SysEx. |
| <a href="Docs/MIDI_PROFILES.md"><img src="src/app/assets/midi-studio.png" alt="MIDI Learn profiles" width="220"></a> | [MIDI Learn profiles](Docs/MIDI_PROFILES.md) | Maps for known controllers. |
| <a href="Docs/GUIDE.md#instruments-outside-the-computer"><img src="src/app/assets/hardware-synth.png" alt="Hardware Synth" width="220"></a> | [Hardware Synth](Docs/GUIDE.md#instruments-outside-the-computer) | Send MIDI to an external synth and monitor its audio. |
| <a href="Docs/NEARBY.md"><img src="src/app/assets/nearby.png" alt="Nearby" width="220"></a> | [Nearby](Docs/NEARBY.md) | Bluetooth and network devices. |

### Hardware

Outside instruments, controllers and builds for other machines. Much of this is untried on real gear; see [readiness](Docs/READINESS.md).

| Picture | Device | What it is |
| --- | --- | --- |
| <a href="Docs/PRO-800.md"><img src="Docs/Widgets/PRO-800.png" alt="Behringer PRO-800" width="220"></a> | [Behringer PRO-800](Docs/PRO-800.md) | Editor, library and firmware. |
| <a href="Docs/DEEPMIND_12.md"><img src="Docs/Widgets/DeepMind-editor.png" alt="Behringer DeepMind 12" width="220"></a> | [Behringer DeepMind 12](Docs/DEEPMIND_12.md) | Editor and widget. |
| <a href="Docs/BEHRINGER_ANALOG.md"><img src="Docs/Widgets/Analog-widget.png" alt="KOBOL, K-2, Model D, CAT" width="220"></a> | [KOBOL, K-2, Model D, CAT](Docs/BEHRINGER_ANALOG.md) | Behringer analog desktops. |
| <a href="Docs/OPSIX.md"><img src="Docs/Widgets/opsix-editor.png" alt="Korg opsix" width="220"></a> | [Korg opsix](Docs/OPSIX.md) | Editor and motion. |
| <a href="Docs/MINILOGUE_XD_MIDI.md"><img src="Docs/Widgets/Minilogue-track.png" alt="Korg minilogue xd" width="220"></a> | [Korg minilogue xd](Docs/MINILOGUE_XD_MIDI.md) | MIDI mapping and track. |
| <a href="Docs/SH-4D.md"><img src="Docs/Widgets/Rhythm.png" alt="Roland SH-4d" width="220"></a> | [Roland SH-4d](Docs/SH-4D.md) | Five-part setup. |
| <a href="Docs/FM1.md"><img src="src/app/assets/fm1-panel.png" alt="M-VAVE FM-1" width="220"></a> | [M-VAVE FM-1](Docs/FM1.md) | FM-1 Studio and panel. |
| <a href="Docs/LAUNCHPAD.md"><img src="src/app/assets/surfaces.png" alt="Novation Launchpad" width="220"></a> | [Novation Launchpad](Docs/LAUNCHPAD.md) | Programmer mode grid. |
| <a href="Docs/GROOVEBOX.md"><img src="src/app/assets/groovebox.png" alt="Behringer KICK" width="220"></a> | [Behringer KICK](Docs/GROOVEBOX.md) | Groovebox editor and export. |
| <a href="Docs/MPC.md"><img src="src/app/assets/mpc-page.png" alt="Akai MPC" width="220"></a> | [Akai MPC](Docs/MPC.md) | Symbiosis devices as MPC plug-ins. |
| <a href="hardware/handheld/README.md"><img src="hardware/handheld/screenshot.png" alt="Linux handhelds" width="220"></a> | [Linux handhelds](hardware/handheld/README.md) | Performance player. |
| <a href="Docs/TABLETS.md"><img src="src/app/assets/tablet-control.png" alt="Tablets and phones" width="220"></a> | [Tablets and phones](Docs/TABLETS.md) | Instrument and remote control. |
| <a href="Docs/PLATFORMS.md"><img src="src/app/assets/linux-panel.png" alt="Windows and Linux" width="220"></a> | [Windows and Linux](Docs/PLATFORMS.md) | Players and audio drivers. |
| <a href="Docs/CV.md"><img src="src/app/assets/cv-out.png" alt="CV and gate" width="220"></a> | [CV and gate](Docs/CV.md) | CV in, CV out, tuning. |
|  | [minilogue xd oscillators](hardware/minilogue-xd/README.md) | 14 user oscillators. |
|  | [FM-1 firmware builds](hardware/fm1/README.md) | Instruments that run on the FM-1. |
|  | [Ableton Push 1](Docs/PUSH_1.md) | Clips, notes and sequencer. |
|  | [Akai APC64](Docs/APC64.md) | Clip launch and editing. |
|  | [Akai MIDImix](Docs/MIDIMIX.md) | Mixer control. |
|  | [Launch Control XL](Docs/LAUNCH_CONTROL_XL.md) | Two layers of knobs. |
|  | [monome Grid and Arc](Docs/MONOME.md) | Clips and mix. |
|  | [Tracker+ instruments](hardware/tracker-instrument/README.md) | Sample instruments for Polyend Tracker+. |
|  | [PRO-800 firmware](hardware/pro-8000/README.md) | Symbiosis firmware for the synth. |
|  | [Daisy Seed](hardware/modular/targets/daisy/README.md) | Instrument or effect on STM32. |
|  | [Daisy patch.Init()](hardware/modular/targets/patch-init/README.md) | Eurorack build. |
|  | [Bela and Pepper](hardware/modular/targets/bela/README.md) | C++ project export. |
|  | [CTAG TBD](hardware/modular/targets/ctag/README.md) | Stereo processor. |
|  | [OWL](hardware/modular/targets/owl/README.md) | Four-knob patch. |
|  | [disting NT](hardware/modular/targets/disting-nt/README.md) | Eurorack plug-in. |
|  | [EuroPi](hardware/modular/targets/europi/README.md) | Control voltage programs. |
|  | [ESP32-S3](hardware/modular/targets/esp32/README.md) | Voice studio. |
|  | [Espressif RISC-V](hardware/modular/targets/riscv/README.md) | Native Zig component. |
|  | [Rack and MetaModule](hardware/modular/targets/rack/README.md) | Panel and source export. |
|  | [Max](hardware/modular/targets/max/README.md) | Native MSP object. |
|  | [Plain Zig](hardware/modular/targets/zig/README.md) | A device as a Zig project. |

### Poly

Polyphonic instruments. [All poly models](Instruments/Poly/README.md). Select a thumbnail for the full panel or a name for the guide.

| Picture | Device | What it is |
| --- | --- | --- |
| <a href="Docs/PolyPanels.md#keys"><img src="Docs/PanelPreviews/poly-keys.png" alt="Keys" width="220"></a> | [Keys](Instruments/Poly/Keys/README.md) | Grand, upright, tine, reed, stage, FM and analog pianos. |
| <a href="Docs/PolyPanels.md#mallet"><img src="Docs/PanelPreviews/poly-mallet.png" alt="Mallet" width="220"></a> | [Mallet](Instruments/Poly/Mallet/README.md) | Impact and brush into two resonators per key. |
| <a href="Docs/PolyPanels.md#helix-f8"><img src="Docs/PanelPreviews/poly-helix-f8.png" alt="Helix F8" width="220"></a> | [Helix F8](Instruments/Poly/Helix/README.md) | Eight-operator FM with 32 routings. |
| <a href="Docs/PolyPanels.md#artemis-16"><img src="Docs/PanelPreviews/poly-artemis-16.png" alt="Artemis 16" width="220"></a> | [Artemis 16](Instruments/Poly/Artemis/README.md) | Phase distortion. |
| <a href="Docs/PolyPanels.md#octavia-12"><img src="Docs/PanelPreviews/poly-octavia-12.png" alt="Octavia 12" width="220"></a> | [Octavia 12](Instruments/Poly/Octavia/README.md) | Cross-modulation. |
| <a href="Docs/PolyPanels.md#traveler-01"><img src="Docs/PanelPreviews/poly-traveler-01.png" alt="Traveler 01" width="220"></a> | [Traveler 01](Instruments/Poly/Traveler/README.md) | Keyboard poly with eight programs. |
| <a href="Docs/PolyPanels.md#leto-x-poly"><img src="Docs/PanelPreviews/poly-leto-x-poly.png" alt="LETO X Poly" width="220"></a> | [LETO X Poly](Instruments/Poly/LETO/README.md) | Pressure-played poly. |
| <a href="Docs/PolyPanels.md#ceres-01"><img src="Docs/PanelPreviews/poly-ceres-01.png" alt="CERES 01" width="220"></a> | [CERES 01](Instruments/Poly/CERES/README.md) | Blends digital and analog paths. |
| <a href="Docs/PolyPanels.md#megaparsec"><img src="Docs/PanelPreviews/poly-megaparsec.png" alt="MegaParsec" width="220"></a> | [MegaParsec](Instruments/Poly/Keyboards/README.md) | Eight hybrid slots. |
| <a href="Docs/PolyPanels.md#nimbus"><img src="Docs/PanelPreviews/poly-nimbus.png" alt="Nimbus" width="220"></a> | [Nimbus](Instruments/Poly/Keyboards/README.md) | Four-corner vector pads. |
| <a href="Docs/PolyPanels.md#felucca"><img src="Docs/PanelPreviews/poly-felucca.png" alt="Felucca" width="220"></a> | [Felucca](Instruments/Poly/Keyboards/README.md) | FM-1 community engines. |
| <a href="Docs/PolyPanels.md#ion-p8"><img src="Docs/PanelPreviews/poly-ion-p8.png" alt="Ion P8" width="220"></a> | [Ion P8](Docs/IonP8/README.md) | Four dual-oscillator cards. |
| <a href="Docs/PolyPanels.md#wave-16"><img src="Docs/PanelPreviews/poly-wave-16.png" alt="Wave 16" width="220"></a> | [Wave 16](Docs/Wave16/README.md) | Spectral wavetable. |
| <a href="Docs/PolyPanels.md#cl1-morph"><img src="Docs/PanelPreviews/poly-cl1-morph.png" alt="CL1 Morph" width="220"></a> | [CL1 Morph](CL1/README.md) | Neural morphing synth. |
| <a href="Docs/PolyPanels.md#coral-reef-12"><img src="Docs/PanelPreviews/poly-coral-reef-12.png" alt="Coral Reef 12" width="220"></a> | [Coral Reef 12](Docs/DEVICE_REFERENCE.md#coral-reef-12-divide-down-synth) | Divide-down keyboard. |
| <a href="Docs/PolyPanels.md#poly-ensembles"><img src="Docs/PanelPreviews/poly-poly-ensembles.png" alt="Poly ensembles" width="220"></a> | [Poly ensembles](Instruments/Poly/Ensembles/README.md) | 36 modular polysynths. |

### Rack

Modular instruments and everything else in the rack. [Modular library](Rack/README.md). Select a thumbnail for the full panel or a name for the guide.

| Picture | Device | What it is |
| --- | --- | --- |
| <a href="Docs/RackPanels.md#witch-king"><img src="Docs/PanelPreviews/rack-witch-king.png" alt="Witch King" width="220"></a> | [Witch King (Bass Synth)](Rack/Witch%20King/README.md) | Mono acid bass with four filter families. |
| <a href="Docs/RackPanels.md#bode-21"><img src="Docs/PanelPreviews/rack-bode-21.png" alt="BODE 21" width="220"></a> | [BODE 21](Rack/BODE%2021/README.md) | Vocoder, clocked filters and a signal routing matrix. |
| <a href="Docs/RackPanels.md#witch-king-hive"><img src="Docs/PanelPreviews/rack-witch-king-hive.png" alt="Witch King Hive" width="220"></a> | [Witch King Hive](Rack/Witch%20King/README.md#hive) | A bass patch driven by the BODE 21 cellular sequencer. |
| <a href="Docs/RackPanels.md#bode-21-choir"><img src="Docs/PanelPreviews/rack-bode-21-choir.png" alt="BODE 21 Choir" width="220"></a> | [BODE 21 Choir](Rack/BODE%2021/README.md#bode-21-choir) | Matched analysis and synthesis banks. |
| <a href="Docs/RackPanels.md#bode-21-drift"><img src="Docs/PanelPreviews/rack-bode-21-drift.png" alt="BODE 21 Drift" width="220"></a> | [BODE 21 Drift](Rack/BODE%2021/README.md#bode-21-drift) | Clocked register with quantized pitch. |
| <a href="Docs/RackPanels.md#daphne-ex"><img src="Docs/PanelPreviews/rack-daphne-ex.png" alt="Daphne EX" width="220"></a> | [Daphne EX](Rack/Daphne%20EX/README.md) | Optical score and tape. |
| <a href="Docs/RackPanels.md#digitalis-x"><img src="Docs/PanelPreviews/rack-digitalis-x.png" alt="Digitalis X" width="220"></a> | [Digitalis X](Rack/Digitalis%20X/README.md) | Modular cabinet. |
| <a href="Docs/RackPanels.md#substation-01"><img src="Docs/PanelPreviews/rack-substation-01.png" alt="Substation 01" width="220"></a> | [Substation 01](Rack/Substation%2001/README.md) | Modular cabinet. |
| <a href="Docs/RackPanels.md#scorpio-900"><img src="Docs/PanelPreviews/rack-scorpio-900.png" alt="Scorpio 900" width="220"></a> | [Scorpio 900](Rack/Scorpio%20900/README.md) | Modular cabinet. |
| <a href="Docs/RackPanels.md#faraday-1x"><img src="Docs/PanelPreviews/rack-faraday-1x.png" alt="Faraday 1X" width="220"></a> | [Faraday 1X](Rack/Faraday%201X/README.md) | Editable mono modules. |
| <a href="Docs/RackPanels.md#vidar-e1"><img src="Docs/PanelPreviews/rack-vidar-e1.png" alt="VIDAR E1" width="220"></a> | [VIDAR E1](Rack/VIDAR%20E1/README.md) | Slopes, steps and vectors. |
| <a href="Docs/RackPanels.md#king-fly"><img src="Docs/PanelPreviews/rack-king-fly.png" alt="King Fly" width="220"></a> | [King Fly](Rack/King%20Fly/README.md) | Four patchable monosynths. |
| <a href="Docs/RackPanels.md#apollo1"><img src="Docs/PanelPreviews/rack-apollo1.png" alt="Apollo1" width="220"></a> | [Apollo1](Rack/Apollo1/README.md) | Two-layer pressure synth. |
| <a href="Docs/RackPanels.md#primo1"><img src="Docs/PanelPreviews/rack-primo1.png" alt="Primo1" width="220"></a> | [Primo1](Rack/Primo1/README.md) | Capacitor oscillators. |
| <a href="Docs/RackPanels.md#minerva1"><img src="Docs/PanelPreviews/rack-minerva1.png" alt="Minerva1" width="220"></a> | [Minerva1](Rack/Minerva1/README.md) | Triangle cores and relay. |
| <a href="Docs/RackPanels.md#romulus1"><img src="Docs/PanelPreviews/rack-romulus1.png" alt="Romulus1" width="220"></a> | [Romulus1](Rack/Romulus1/README.md) | Analog voice and matrix. |
| <a href="Docs/RackPanels.md#vulcan1"><img src="Docs/PanelPreviews/rack-vulcan1.png" alt="Vulcan1" width="220"></a> | [Vulcan1](Rack/Vulcan1/README.md) | Six-voice vector instrument. |
| <a href="Docs/RackPanels.md#fons4"><img src="Docs/PanelPreviews/rack-fons4.png" alt="Fons4" width="220"></a> | [Fons4](Rack/Fons4/README.md) | Pin matrix studio. |
| <a href="Docs/RackPanels.md#cardea6"><img src="Docs/PanelPreviews/rack-cardea6.png" alt="Cardea6" width="220"></a> | [Cardea6](Rack/Cardea6/README.md) | Two front panels, eight presets. |
| <a href="Docs/RackPanels.md#consus7"><img src="Docs/PanelPreviews/rack-consus7.png" alt="Consus7" width="220"></a> | [Consus7](Rack/Consus7/README.md) | Four-voice modular. |
| <a href="Docs/RackPanels.md#pales3"><img src="Docs/PanelPreviews/rack-pales3.png" alt="Pales3" width="220"></a> | [Pales3](Rack/Pales3/README.md) | West Coast modular. |
| <a href="Docs/RackPanels.md#pluto1"><img src="Docs/PanelPreviews/rack-pluto1.png" alt="Pluto1" width="220"></a> | [Pluto1](Rack/Pluto1/README.md) | Six mono racks. |
| <a href="Docs/RackPanels.md#vesta1-orbit"><img src="Docs/PanelPreviews/rack-vesta1-orbit.png" alt="Vesta1 Orbit" width="220"></a> | [Vesta1 Orbit](Rack/Vesta1/Vesta1%20Orbit.md) | Six oscillators and springs. |
| <a href="Docs/RackPanels.md#vesta1-brass"><img src="Docs/PanelPreviews/rack-vesta1-brass.png" alt="Vesta1 Brass" width="220"></a> | [Vesta1 Brass](Rack/Vesta1/Vesta1%20Brass.md) | Brass cabinet patch. |
| <a href="Docs/RackPanels.md#romulus1-strings"><img src="Docs/PanelPreviews/rack-romulus1-strings.png" alt="Romulus1 Strings" width="220"></a> | [Romulus1 Strings](Rack/Romulus1/Strings.md) | Paired strings and soundboard. |
| <a href="Docs/RackPanels.md#modules-oscillators-and-filters"><img src="Docs/PanelPreviews/rack-modules-oscillators-and-filters.png" alt="Modules: oscillators and filters" width="220"></a> | [Modules: oscillators and filters](Docs/DEVICE_REFERENCE.md#oscillators) | Loose parts for your own patches. |
| <a href="Docs/RackPanels.md#modules-vintage-circuits"><img src="Docs/PanelPreviews/rack-modules-vintage-circuits.png" alt="Modules: vintage circuits" width="220"></a> | [Modules: vintage circuits](Docs/DEVICE_REFERENCE.md#vintage-circuits) | Circuit models. |
| <a href="Docs/RackPanels.md#modules-utilities"><img src="Docs/PanelPreviews/rack-modules-utilities.png" alt="Modules: utilities" width="220"></a> | [Modules: utilities](Docs/DEVICE_REFERENCE.md#utilities) | Scope, mixers and helpers. |
| <a href="Docs/RackPanels.md#modules-envelopes-lfos-macros"><img src="Docs/PanelPreviews/rack-modules-envelopes-lfos-macros.png" alt="Modules: envelopes, LFOs, macros" width="220"></a> | [Modules: envelopes, LFOs, macros](Docs/DEVICE_REFERENCE.md#envelopes-and-lfos) | Modulation. |
| <a href="Docs/RackPanels.md#proteins-lab"><img src="Docs/PanelPreviews/rack-proteins-lab.png" alt="Proteins lab" width="220"></a> | [Proteins lab](Docs/MODULAR.md) | Build devices from blocks or code. |
| <a href="Docs/RackPanels.md#plug-ins-in-and-out"><img src="Docs/PanelPreviews/rack-plugins-in-and-out.png" alt="Plug-ins in and out" width="220"></a> | [Plug-ins in and out](Docs/GUIDE.md#the-patch-bay-of-a-plug-in) | Host plug-ins, or use ours elsewhere. |
|  | [Build your own module](Rack/Workshop.md) | Wire a device and save it. |

### Studio

Mixing, recording and playing live.

| Picture | Device | What it is |
| --- | --- | --- |
| <a href="Docs/CircuitBench.md"><img src="Rack/Witch%20King/Preview/Bench.png" alt="Circuit Bench" width="220"></a> | [Circuit Bench](Docs/CircuitBench.md) | Build and measure a circuit in the Studio IDE. |
| <a href="Docs/CircuitBench.md#offline-tests"><img src="Docs/CircuitTest.png" alt="Offline circuit test" width="220"></a> | [Offline circuit tests](Docs/CircuitBench.md#offline-tests) | Inspect a waveform, check the solver and compare a scope capture. |
| <a href="Docs/GUIDE.md#mixing"><img src="src/app/assets/mix.png" alt="Mix and Mixer Window" width="220"></a> | [Mix and Mixer Window](Docs/GUIDE.md#mixing) | Channels, sends, VCAs, scenes. |
| <a href="Docs/MIXING.md"><img src="src/app/assets/studio.png" alt="Mastering chain" width="220"></a> | [Mastering chain](Docs/MIXING.md) | Console, tape, limiter, loudness. |
| <a href="Docs/GUIDE.md#emerald-the-sound-analyser"><img src="src/app/assets/emerald.png" alt="Emerald analyser" width="220"></a> | [Emerald analyser](Docs/GUIDE.md#emerald-the-sound-analyser) | Compare spectra. |
| <a href="Docs/INTERFACES.md"><img src="src/app/assets/audio.png" alt="Audio interfaces" width="220"></a> | [Audio interfaces](Docs/INTERFACES.md) | Record across several interfaces. |
| <a href="Docs/CONSOLES.md"><img src="src/app/assets/console-wing.png" alt="WING and Model 24" width="220"></a> | [WING and Model 24](Docs/CONSOLES.md) | Record with a desk. |
| <a href="Docs/Widgets/README.md"><img src="Docs/Widgets/Studio.png" alt="Hardware widgets" width="220"></a> | [Hardware widgets](Docs/Widgets/README.md) | A page for each outside instrument. |
| <a href="Docs/Controls.md"><img src="src/app/assets/controls.png" alt="Controls page" width="220"></a> | [Controls page](Docs/Controls.md) | Your own performance controls. |
| <a href="src/DJ/README.md"><img src="src/app/assets/dj.png" alt="DJ decks" width="220"></a> | [DJ decks](src/DJ/README.md) | Decks with sync and key lock. |
| <a href="Docs/STAGE.md"><img src="src/app/assets/set-list.png" alt="Set list and stage" width="220"></a> | [Set list and stage](Docs/STAGE.md) | Run a show. |

### Pure Data

Patches as instruments, effects and note makers.

| Picture | Device | What it is |
| --- | --- | --- |
| <a href="Docs/PURE_DATA.md"><img src="src/app/assets/pure-data.png" alt="Pd devices" width="220"></a> | [Pd devices](Docs/PURE_DATA.md) | Run patches in the rack. |
| <a href="Docs/PURE_DATA.md#the-patch-editor"><img src="src/app/assets/patch-editor.png" alt="Patch editor" width="220"></a> | [Patch editor](Docs/PURE_DATA.md#the-patch-editor) | Edit patches in the LAB. |
