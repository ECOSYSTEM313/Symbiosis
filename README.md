# Symbiosis

[Instrument browser](Instruments/README.md) · [Native poly hub](Instruments/Poly/README.md) · [Modular library](Rack/README.md)

A music workstation built around clips, a timeline and a modular rack. The full editor runs on macOS. Players for Windows, Linux and handhelds, a tablet app and builds for custom hardware go with it.

You set the timing, the dynamics and the arrangement. The sequencers and modulation devices follow rules that you set. Stem separation, [CL1 clip analysis](CL1/Guides/Analysis.md) and the [CL1 Morph instrument](CL1/README.md#cl1-morph) run locally on your Mac.

![The desktop grid with eight tracks, a mixer, Drum Canyon and buttons for Touch Grid and Quick Mix](src/app/assets/grid-desktop.png)

Symbiosis is not finished. It is built from source, the app is not yet signed or notarized for distribution, and much of it has not been tried with real hardware. [Feature readiness](Docs/READINESS.md) says what works, what is untried and what is missing.

## Contents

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

## Build it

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
| Tablets and phones | `zig build tablet -Dtarget=aarch64-ios` | An instrument that can also control the computer. `aarch64-maccatalyst` and `aarch64-linux-android` work too ([guide](Docs/TABLETS.md)) |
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
| Drum Canyon | Folders with kits and samples |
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
| **Vela 08** | Circuit model in the manner of the Roland SH-101, one to eight voices |
| **Coral Reef 12** | Divide-down polysynth with a voice for every key |
| **Delphi 31, Kestrel 32, Bison 33, Mammoth 34** | After the Prophet-5, Pro-One, Minimoog and Taurus |
| **Thunderhead 35, Redwood 36, Banyan 38, Condor 39** | Brass and strings, wide pads, a matrix synth, two layers |
| **Four Winds 37, Kelp Forest 51** | Vector pad, West Coast voice |
| **Bluebell 52, Ivory Gull 53** | Electric piano and piano |
| **Nightjar 54, Loon 55, Trumpeter 56** | Bowed strings, woodwind and brass from physical models |
| **Red Fox 57, Luna Moth 58, Ant Colony 59, Marsh Frogs 60** | Acid bass, evolving pad, self-playing patches |
| **Hornbill 90** to **Lantern 97** | Eight more polysynths |
| **Celestial, Cabinets** | Twelve analog patches, and eight patchable instruments after ARP and Moog cabinets |
| **Grain 24** | Granular instrument with freeze, tempo fit, ratchets, drums and your own sounds |
| **Sample Keys E1** | Sampling keyboard: tunes and loops your sounds by listening, records notes, reads and writes `.sfz` and `.multisample` |
| **Wolf 16** | 16-bit sampler with several models of old samplers, loops and velocity layers |
| [**Ion P8**](Docs/IonP8/README.md) | Eight voices with four dual-oscillator cards apiece, local filters and ADSRs, paired main filters, 64 modulation routes and 16 programs |
| [**Wave 16**](Docs/Wave16/README.md) | 36 factory programs, two wavetable oscillators, spectral warping, MPE, 32 modulation routes and WAV import |
| **MegaParsec, Nimbus** | A large eight-slot hybrid synth and a vector pad |
| **Pulsar 8, Felucca** | Small synths shared with the FM-1 hardware |
| **Homing Pigeon** | A hardware synth outside the computer, as the instrument of a track |

**Drums.** **DRUM CANYON** is a rack of 48 pads. Each takes one of the drum synths or a sound of yours, with its own level, pan and choke group. The step editor has velocity, chance, repeats and lateness. The drum synths include kicks, snares, claps, hats, chip and FM drums, effects, physical models and eleven circuits after classic machines. **Millipede** is a drum sequencer for the rack, and **Barnyard** puts eight drums and a step grid behind one panel. See [Drum Canyon](Docs/DRUM_CANYON.md) and [drum modules](Docs/DRUM_MODULES.md).

![The pads of DRUM CANYON with pitched drums](src/app/assets/canyon48.png)

The hardware names above say what a design follows. Nothing was measured from the hardware.

## Effects

Drag an effect onto a track, a return, a group or the master. The sound passes from left to right. There are more than a hundred; these are some.

| Kind | Devices |
| --- | --- |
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
- **[Push 1](Docs/PUSH_1.md)** launches clips, pages through eight scenes with Octave −/+, and sequences melodic MIDI or Drum Canyon. **Shift + Note** splits the melodic grid into 32 steps and 32 playing pads. [Eight-track session](Docs/Push%201%20Session.symbiosis) · [Printable control map](Docs/Push%201%20Quick%20Reference.pdf).
- **Sync.** MIDI clock in and out, and SynQ, our own network sync: a shared tempo and beat with no leader, with optional start and stop.
- **Nearby.** Bluetooth instruments and controllers, and other computers over Ethernet or Wi-Fi. A tablet, a controller or a computer that you follow asks once for the code on its screen. **Nothing on the network is encrypted, so use it on a network of your own.** [Guide](Docs/NEARBY.md).
- **Tablets and phones.** An instrument of their own that can take over the song on your computer, over Wi-Fi or USB. A first version that you build yourself. [Guide](Docs/TABLETS.md).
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

Symbiosis is written in Zig. `Symbiosis` below means `zig-out/Symbiosis.app/Contents/MacOS/Symbiosis`, or `zig build run --`.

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

Symbiosis is under the [MIT licence](LICENSE).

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
