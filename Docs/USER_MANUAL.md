# ECODAW User Manual

Version 0.1.0, for macOS 12 or later.

ECODAW is a music workstation. You can try ideas as clips in a grid, arrange them on a timeline, play them live, and mix them. It has its own instruments and effects, a modular rack, and it loads Audio Unit, CLAP and VST3 plug-ins.

The [device reference](DEVICE_REFERENCE.md) lists every built-in device with its jacks and settings.

## Contents

1. [Install and start](#1-install-and-start)
2. [Your first song](#2-your-first-song)
3. [The window](#3-the-window)
4. [Tracks and clips](#4-tracks-and-clips)
5. [Writing notes](#5-writing-notes)
6. [Audio](#6-audio)
7. [The timeline](#7-the-timeline)
8. [Instruments](#8-instruments)
9. [MIDI effects](#9-midi-effects)
10. [Audio effects](#10-audio-effects)
11. [Automation and macros](#11-automation-and-macros)
12. [Mixing](#12-mixing)
13. [The rack and the lab](#13-the-rack-and-the-lab)
14. [Plug-ins](#14-plug-ins)
15. [Controllers, sync and hardware](#15-controllers-sync-and-hardware)
16. [Playing live](#16-playing-live)
17. [Saving, versions and recovery](#17-saving-versions-and-recovery)
18. [Export and exchange](#18-export-and-exchange)
19. [Keyboard shortcuts](#19-keyboard-shortcuts)
20. [When something is wrong](#20-when-something-is-wrong)
21. [Limits of this version](#21-limits-of-this-version)

## 1. Install and start

### What you need

- A Mac with macOS 12 or later. A Mac with Apple silicon draws the windows on its graphics processor.
- Headphones or speakers. A MIDI keyboard helps, but the computer keyboard can play notes.
- macOS 15 or later only for splitting a recording into voice, drums, bass and rest ([Watershed](#take-a-recording-apart)).

### Build the app

This version is built from source. You need Zig 0.17.1 and Apple's Command Line Tools. In the folder of the source:

```sh
zig build -Doptimize=ReleaseSafe
```

The app appears as ECODAW. The default build still places it at `zig-out/Symbiosis.app`. Move it where you like and open it. The first build needs a network connection, because it fetches Pure Data and MTS-ESP.

Windows and Linux have a player that plays songs, not the whole editor. See [Platforms](PLATFORMS.md).

### Permissions

macOS asks only when you first use the thing that needs it:

| Permission | When it asks |
| --- | --- |
| Microphone | You choose an input for an audio track |
| Local network | You use SynQ, network controllers or a WING mixer |
| Bluetooth | You search for Bluetooth instruments |

## 2. Your first song

ECODAW opens with a small song. Press **Space** to hear it, and **Space** again to stop. For an empty one, choose **File > New**. It has two MIDI tracks and two audio tracks.

In Clip mode, use **+ MIDI** or **+ AUDIO** at the right of the navigation bar to add a track. The new track opens in the current scene, even from an empty slot or Master.

1. **Choose a sound.** In the browser at the left, open **Instruments**. Double-click **Vela 08** to put it on the open MIDI track.
2. **Play it.** Play your MIDI keyboard, or press **M** and play on the keys **A** to **;**. **Z** and **X** change the octave.
3. **Make a clip.** Double-click an empty place in the column of the track. Click **▶** on the clip to launch it.
4. **Write notes.** With the clip open below, click **NOTES** and double-click in the piano roll to write a note. Or click **● REC** at the top and play.
5. **Add drums.** Select the other MIDI track, double-click **Drum Station** in the browser, and choose **DRUMS** beside **CLIP**. Click along a row to write hits.
6. **Add an effect.** Drag an effect from **Audio effects** onto the track, for example **Temple R01**, a reverb.
7. **Save.** Press **⌘S**.

## 3. The window

![The grid with the browser, tracks, mixer and an instrument](../src/app/assets/grid-desktop.png)

| Part | What is there |
| --- | --- |
| **Top** | Play, record, tempo and whose clock it follows, metronome, map mode, the view buttons and the lock |
| **Browser** (left) | Instruments, drums, drum samples, MIDI effects, audio effects, modules, Proteins, plug-ins, your sounds and your songs |
| **Grid** (middle) | A column for each track with its clips, effects and mixer. Returns and the master are at the right |
| **Lower part** | The open clip, the devices of the open track, and tabs for chords, lyrics, mix, MIDI, audio, export and versions |

- **Tab** changes between the grid and the timeline. **⌘6** shows the rack and **⌘7** the lab.
- Drag the edge above the lower part to give it more room. **BROWSER** and **DETAIL** at the bottom hide them.
- **Drag** something from the browser to where it should play, or double-click it for the open track. An instrument replaces the one before it. A sound becomes a clip on an audio track, a sampler on a MIDI track, or a drum on a pad.
- Dropped beside the tracks, it gets a track of its own.
- Type in the search field of the browser (**⌘F**). It also knows usual words: `compressor` or `drum machine` finds our devices.
- **⌘P** finds any command, track, clip or device by name.

### Views

**⌥⌘1** clip, **⌥⌘2** session, **⌥⌘3** DJ, **⌥⌘4** studio, **⌥⌘8** controls. **LOCK** (**⌥⌘L**) holds the current view so that a slip of the hand cannot change it while you play.

**Window** in the menu bar opens a separate mixer (**⌥⌘5**), a sound analyser called Emerald (**⌥⌘Y**) and a stage display (**⌥⌘6**). You can save three window layouts.

For a live set, open [**Touch Grid** (**⌃⌘G**) and **Quick Mix** (**⌃⌘M**)](GUIDE.md#touch-grid-and-quick-mix). Both can stay open on separate screens. Tap a lit pad to launch, swipe the grid to scroll, or turn on **Select** to inspect clips silently. Use **Row** or **Page** to move by one scene or a full screen. In Quick Mix, pick a bank with the four buttons around Pan, then drag the paired send sliders up and down. Use the bottom track bar or **Page** buttons to move through a large session.

### Settings and skins

In the desktop grid, **Clip Style** below the Add Track buttons switches between **Outline** and the original filled **Matte** style. The Touch Grid launcher has its own textured pads.

Press **⌘,** for settings: audio, MIDI, DJ music, plug-in folders, drum sample folders and the look. There are 32 skins, and you can make your own or give one to a single track or device (**⌥⌘K**).

## 4. Tracks and clips

- Add tracks in the **Create** menu: audio (**⌘T**), MIDI (**⇧⌘T**), return (**⌥⌘T**).
- There are up to 256 tracks, counting groups and returns, with 16 clips each.
- **▶** on a clip launches it on the next bar. **▶** in the master column launches a whole row. **■** stops a track.
- Drag a clip to move it. Hold **Option** to copy it.
- In the mixer, the number switches a track off, **S** plays it alone, and **A** to **D** send it to the returns.
- Double-click a knob or fader for its starting value. Hold **Shift** to turn finely.

### When a clip starts

**LAUNCH** at the bottom of the window says how long a clicked clip waits: not at all, a fraction of a bar, a bar (usual) or up to eight bars. A clip can have its own time with the button beside **THEN**.

### Linked clips

**Edit > Duplicate as Linked Clip** makes a copy that stays the same as its original. A **=** marks them. **Unlink Clip** sets one free.

### What comes after a clip

**THEN**, above the open clip of the grid (not in the piano roll or the other editors), makes it hand over by itself: after how many times round, to which clip (the next, the previous, the first, any, silence), and how often a second choice is taken instead. An arrow in the grid marks such clips.

### Groups

Click a track's head, **Shift**-click another, and press **⌘G**. The group has one fader, one mute and its own effects. Its triangle folds it. **⇧⌘G** ungroups.

### Rows

Click **ROW** beside the launch arrow in the master column to give a row its own key, scale or tempo, or to copy those to another row.

### Taking things to another song

**⌘C** copies the track or device you touched last, and **⌘V** pastes it, also into another song. The **Songs** folder of the browser lets you drag a track out of a song without opening it.

## 5. Writing notes

A MIDI clip has four lanes: melody, bass, chords and drums. The built-in sequencer writes coloured notes, and yours are white. **KEYS →** at the top chooses the lane you play into.

- **← →** changes the sequencer's style, and **NEW SEED** writes another pattern. **SEQUENCER** switches it off. **TO NOTES** turns its pattern into notes you can edit.
- **● REC** records what you play, including wheels and pedals. **SNAP 16** moves note starts to sixteenths.
- **Recall** (**⇧R**) brings back what you just played, even if you never pressed record.

### Piano roll

Double-click to write or delete a note. Drag its body to move it, its right edge to make it longer, and its line at the bottom to change how hard it is hit. **Shift** marks several. Below the notes, draw pitch bend, modulation, pressure and pedal. **⇧Q** corrects the timing of the marked notes, with a preview.

**KEY** above the keys holds notes to the key of the song. **ROW** shows the other clips of the row, so that you can mark, move and delete notes in several at once.

**PADS** keeps eight chords that you can play with one key each.

### Tracker

The **TRACKER** tab shows the same notes as rows running downwards. It adds, for each note, a delay, length, chance, retrigger, sample start, reverse and a condition for which passes it plays.

### Score

**⌘8** shows the clip on staves. Type **A** to **G** to write notes and **1** to **6** for their values. **SAVE XML** writes MusicXML for notation programs.

### Chords, tuning and lyrics

- **⌘9, Chords:** name the chords of the song or have them proposed. The MIDI effect **Flyway N12** keeps a track in tune with them.
- **⇧⌘9, Tuning:** temperaments, equal steps or Scala files for the whole song. Drums and samplers keep their pitch.
- **⌘0, Lyrics:** write words with syllables and rhymes, lay them on notes, and show them large on a stage (**⇧⌘0**).

### With a game controller

An Xbox controller, or another that macOS knows, writes and edits notes in the open clip. The foot of the window says what each button does.

## 6. Audio

An audio track plays WAV, AIFF, FLAC, MP3, AAC and what else macOS reads, up to twelve minutes per file. The Windows and Linux players read WAV, Wave64, AIFF, AU, CAF, FLAC, Apple Lossless and MP3.

**SPEC** at the lower right of the waveform shows pitch against time. Let the picture fill in to find brief clicks. Press **SPEC** again to return to the waveform.

**Create > Normalize** adjusts the clip gain from the loudest source sample before fades and effects. On the timeline, the selection covers the block including trims and repeats. The source file stays unchanged.

### Tempo and warping

Drop a song on an audio track and it plays in time with yours. If ECODAW guesses wrong, use **/2**, **×2** or **AUTO WARP**.

| **WARP** | Use it for |
| --- | --- |
| Off | Single hits |
| Re-pitch | Like a tape that runs faster or slower |
| Beats | Drums |
| Tones | Voices and single instruments |
| Texture | Pads and noise |
| Mix | Whole songs |

**Pins** hold single beats where they belong. Double-click the wave to set one and drag it. **Shift+Q** opens **Warp edit**, which shows the old and the new timing before you keep it.

### Effects of one clip

**FX** above an audio clip has a chopper, a tape stop and a filter that belong to that clip.

### Slices

**SLICE** cuts a clip into pads of a new drum rack, with a MIDI clip that plays them in order.

### Record

1. In the devices of the audio track, choose what it records with **FROM**.
2. Click **●** in the mixer to arm it.
3. Click an empty place in the grid. Recording starts with the next bar.
4. Click it again to stop.

Recordings are saved in `Music/Symbiosis/Recordings`. **MONITOR** lets you hear the input; use headphones to avoid howling.

**● TAKE** records one take after another. Then draw across the lanes to choose what is heard from where.

### Take a recording apart

**Watershed** splits a clip into voice, drums, bass and rest, or into voice and rest, on your Mac. Each part then also gets its notes, on a muted MIDI track beside it; switch **+ NOTES** off if you only want the sounds. The model it uses comes inside the app. If you build the app yourself, run `tools/watershed.sh` once before building.

### Notes from a sound

**Starling** writes down the notes of a clip: **MELODY**, **BASS**, **CHORDS** or **DRUMS**. As an effect, it can also play a synth while you sing or play.

### Freeze

**FREEZE** behind a track's devices turns its sound into audio and rests the devices. **UNFREEZE** brings them back.

## 7. The timeline

![The timeline with a song in six parts](../src/app/assets/timeline.png)

The grid is for trying ideas, the timeline for the finished song. Bring clips there in one of three ways:

- Drag a clip from the grid over **TIMELINE**.
- **⌘J** puts the open row of the grid at the end.
- Click **WRITE**, play, and launch clips. Everything you do is written down.

Drag a clip's title to move it and its ends to change its length. Drag below the titles to select time across tracks, then:

| Key | Action |
| --- | --- |
| **2** | Trim |
| **3** | Crop to the selection |
| **4** | Delete it and close the gap |
| **5** | Insert a gap |
| **6**, **7** | Fade in, fade out |
| **8** | Crossfade with the clip before |
| **⌘E** | Cut |
| **⌘L** | Loop the selection |
| **K** | Name this place |

Trim, crop, delete and insert show a preview first: **Return** keeps it, **Esc** cancels.

Double-click the strip below the bar numbers to add a tempo change. **RAMP** changes the tempo gradually. **Y** changes the time signature.

When you launch a clip in the grid, that track leaves the timeline and turns grey. **← BACK** returns it.

## 8. Instruments

Open **Instruments** in the browser. The number after a name is a model number, so you can search for it.

### Synths and samplers

| Instrument | What it is |
| --- | --- |
| [Keys](PolyPanels.md#keys) | Sixteen voices with grand, upright, tine, reed, electric grand, FM and analog piano models |
| [Mallet](PolyPanels.md#mallet) | Two resonators with eight body types, played with a strike or brush |
| [Helix F8](../Instruments/Poly/Helix/README.md) | 16 voices, eight FM operators and 32 morphable routings |
| Vela 08 | Analog bass and lead synth with one to eight voices |
| Coral Reef 12 | Divide-down oscillators and a separate voice for every key |
| Grain 24 | Granular synth with drums, freeze, bar fitting and seeded ratchets |
| Sample Keys E1 | Sampling keyboard for your own sounds and for `.sfz` and `.multisample` instruments |
| Wolf 16 | Sampler with selectable bit depth, playback clock and output filtering |
| MegaParsec, Nimbus | Large hybrid and vector pad synths |
| Hardware Synth | Send notes to an external synth and return its audio to the track |

To try FM synthesis, open [Aurora](../Instruments/Poly/Helix/Sounds/F8%20Aurora.symbiosis) and press **Expand** on Helix F8. Hold a chord, choose **Cloud** for **ALGO B** and sweep **MORPH** to move between operator routings. Raise **INDEX** for stronger modulation. [FM-1 Studio](FM1.md) is a separate workspace for the board instruments.

### Ready-made patches

These are built from rack modules, so you can open **Rack** and change any part.

- **Factory patches:** Delphi 31, Kestrel 32, Bison 33, Mammoth 34, Thunderhead 35, Redwood 36, Four Winds 37, Banyan 38, Condor 39, Kelp Forest 51, Bluebell 52 (electric piano), Ivory Gull 53 (piano), Nightjar 54 (strings), Loon 55 (woodwind), Trumpeter 56 (brass), Red Fox 57 (acid bass), Luna Moth 58, Ant Colony 59, Marsh Frogs 60.
- **Celestial:** twelve analog patches.
- **Cabinets:** six patchable instruments with three oscillators each.

The number of notes is chosen in the header of the device (**MONO**, **2** to **8**, or **ALL** for some).

### Drums

[![The Drum Station pad grid](DrumStation.png)](DrumStation.md)

**[Drum Station](DrumStation.md)** has eight banks of 16 pads with three insert effects per pad. Each takes a drum synth or a sound of yours. Press **SYNTHS** to browse [94 drum synths](../Instruments/Drums/README.md) or drag a file onto a pad to create a Wolf 16. Press **TOUCH** for large steps or [**CHRONO**](ChronoDrums.md) for rhythm generators. Open **PAD SOUND** for the full envelope and filter. Pads with the same **CHOKE** number silence each other. **[MODULES](KitRack.md)** shows a 4×4 bank with [step keys](DrumKeys.md), stereo routing and space for your own processors. Choose **SEQ** for square keyboards, **RACK** for instrument panels or **XOX** for two columns of eight rainbow sequencers. Use the small map on the left to change pads and banks. **RETRO** and **CHRONO** switch sequencer styles. On macOS press **[POP OUT](RackWindow.md)** in **STEPS** or **MODULES** for a second display. **CLIP** remains the usual MIDI editor. In **DRUMS**, write hits and then edit their velocity, chance, repeats, lateness and length.

In the [exported Drum Station plug-in](KitRack.md#use-the-exported-plug-in), write the pattern in the host MIDI editor. The desktop project provides the detachable rack and patch buses.

### Your own samples

To play a sound as a keyboard instrument, drop it on **Sample Keys E1**. It finds the pitch and the loop. Click its display to change them, or press **REC** to record a note.

Drop a sound on Wolf 16 or a pad. Several files or a folder on Wolf 16 make one instrument across the keyboard. Names such as `Piano C3 v2.wav` place them by note and strength.

### Presets

The arrow in a device's head opens its presets. To keep yours, type a name and press **KEEP**. **CHAIN** saves a track's whole set of devices.

## 9. MIDI effects

They go before the instrument and change the notes it gets.

| Effect | What it does |
| --- | --- |
| Ibex N01 | Arpeggiator |
| Orion N02 | Chords from single keys |
| Sheepdog N03 | Keeps notes in a scale |
| Updraft N04 | Transposes |
| Bear Paw N05 | Shapes velocity |
| Tumble N06 | Random pitch |
| Wishbone N07 | Lets notes through by chance |
| Hourglass N08 | Sets note length |
| Cuckoo N09 | Echoes notes |
| Hailstorm N10 | Rolls |
| Halo N11 | Euclidean beats |
| Flyway N12 | Follows the chords of the song |
| MIDI Control | Sends CC, NRPN or SysEx to hardware |
| Zones | Splits and layers up to four instruments |

There are also eight sequencers that move on their own, such as **Gravity Seq** and **Markov Seq**. **CAPTURE TO CLIP** keeps what they played.

## 10. Audio effects

For a live setup, try [Loop Loom](LoopLoom.md), [hardware inserts and MIDI tools](LiveTools.md), or [Box Track](TrackBoxes.md) to fold a patch.

Double-click **Pedalboard** in **Audio effects → Pedalboard** to wire up two amps and cabinets. Set NEXT to choose the destination of new effects. [Signal Garden](../src/fx/Pedals/README.md#signal-garden) has a playable bass project and an audio track chain.

For [the eight stompboxes](EffectPanels.md#70s-pedals), open **Audio effects → Pedalboard → 70s**. Choose a preset with the triangle and click the silver footswitch for bypass. Set Wah701 **SWEEP** and **LFO** to zero and automate **BASE HZ** for manual wah.

Open **Audio effects → Pedalboard → Modern** for [Cinder X, Fang X and Spiral D2](EffectPanels.md#modern-pedals). With Pedalboard on Auto, Cinder X and Fang X feed both amps and Spiral D2 repeats their combined output. Select **Loop B** before adding the delay for echoes on B alone.

For the thirteen [80s FX rack processors](EffectPanels.md#80s-fx), open **Audio effects → 80s FX**. Change the first selector to choose a program or mode. The small triangle beside the power switch opens the preset browser. Live loops and frozen tails are temporary. Record a return before closing the session if you want to keep that audio.

[Compressors](EffectPanels.md#compressors) · [Preamps](EffectPanels.md#preamps) · [Reverbs](EffectPanels.md#reverbs) · [Delays](EffectPanels.md#delays)

Drag an effect onto a track, a return, a group or the master. Order matters: the sound passes from left to right. The dot switches an effect off.

| Shelf | Examples |
| --- | --- |
| Pedalboard | [Pedalboard](EffectPanels.md#board_split), [Board Return](EffectPanels.md#board_return) |
| Pedalboard → 70s | [Three fuzzes, boost, distortion, envelope wah, phaser and chorus](EffectPanels.md#70s-pedals) |
| Pedalboard → Modern | [Cinder X](EffectPanels.md#cinder_x), [Fang X](EffectPanels.md#fang_x), [Spiral D2](EffectPanels.md#spiral_d2) |
| 80s FX | [Velvet Sky 80](EffectPanels.md#velvet_sky80), [Arc Flange 80](EffectPanels.md#arc_flange80), [Tide Relay 80](EffectPanels.md#tide_relay80), [Cut Bloom 80](EffectPanels.md#cut_bloom80), [Canal Loop 80](EffectPanels.md#canal_loop80), [Dusk Choir 80](EffectPanels.md#dusk_choir80), [Glass Nave 80](EffectPanels.md#glass_nave80) |
| Dynamics | Boa D01 (compressor), Vintage D02, Airlock D08 (gate), Firmament D09 (limiter), Tidemark D14 (loudness meter), Hush D18 (noise reduction), the star compressors |
| EQ and filters | Peaks E08 (8 bands), Rivers E03 (3 bands), Passive E12, Moon Tide E14 (moving filter) |
| Drive | Glowworm X02 (preamp), Lodestone X03 (tape), Hearth X04, Kiln X22 (clean saturator), Pedals X06 (pedals), Buttes X18 (guitar amps), Whales X19 (bass amps) |
| Modulation | Flock M01 (chorus), Jetstream M03 (flanger), Twin Jets M09, Mercury M04 (phaser), Vane M05, Maple M06 (rotary speaker), Warble M10 (tape wobble) |
| Delay and reverb | Valley T01 (echo), Binary T02, Canyon T04, Temple R01, Basin R03, Glacier R05 (plate), Spring R06, Fossil R07 (convolution) |
| Time and stutter | Rattle T07, DICE T11, Scramble T08, Bender T09, Freeze R09, Ricochet T15, Flecks T16 |
| Pitch and resonance | Doppler P01, Wind Harp P02, Cobweb P03, Shell P04, North P07 (tuner), Starling P06, Concord P16 (pitch mapping of whole chords) |
| Voice | Larynx P05 and Magpie P09 (vocoders), Howler P10 (talk box), Philomel P11 (tuning), Chorale P12 (harmonies), Kelpie P13, Still D17, Utterance P14 (talking toy), Narrator P15 (spoken lyrics) |

### Glitch effects

Open [Glitch Lab](Glitch%20Lab.symbiosis), start playback and hold a key on either track. To add the effects to your own track, look under **Delay and reverb**. Use **Rattle T07** to hold a beat or **DICE T11** to draw a stutter pattern. **Ricochet T15** plays a series of echoes that speed up or slow down. Set **SYNC** to the time from a hit to its last echo.

**Flecks T16** cuts tiny pieces from recent audio and can add a short pitched ping. Choose **Grid** to play in time, **Input** to follow peaks or **Jack** to follow a gate on **Strike**. In the rack, patch **Position** to **Position** on **Grain 24** for a new sample offset on each hit. Turn up **SCATTER** to reach farther. See the [three patch examples](GUIDE.md#ricochet-flecks-and-grain).

### Compressors named after stars

| Name | Kind |
| --- | --- |
| X_01 Procyon | Many-curve VCA |
| X_02 Sirius | Fast feedback FET |
| X_03 Polaris | Bus glue |
| X_04 Regulus | Lets the bass through |
| X_05 Scorpius | Optical and tube |
| X_06 Altair | RMS, keeps the front of a hit |
| X_07 Spica | Clean, with look ahead |
| X_08 Algol | Variable tube |
| X_09 Capella | Diode bridge |
| X_10 Canopus | Tube with sagging supply |
| X_11 Deneb | Germanium |
| X_12 Arcturus | Hard limiter |
| X_13 Perseids | For drums: choose a **HARNESS** such as kick or snare |
| X_14 Almanac | For voice, bass, guitar, piano, horns and more |

The last two set themselves from how loud the track is, and can use any of the twelve with **MODEL**.

### DICE: stutter and repeat

![DICE with its drawn steps and jacks](../src/app/assets/dice.png)

**DICE T11** takes a slice and repeats it. **THROW** says when, **GRID** how long each repeat is, and **LASTS** how long the whole thing lasts. Draw the sixteen **STEPS** to set the pitch of each repeat. **HURRY** speeds the repeats up. The dice knobs (**GRIDS**, **SKIPS**, **BACKS**, **JUMPS**, **PLACES**) say how often chance changes something, and **SEED** makes it come out the same each time. A gate on **Hold** keeps one slice for as long as you like.

## 11. Automation and macros

**AUTOMATE** above a clip draws how any knob moves, with the tools **STEP**, **LINE**, **CURVE** and **FREE**. **Shift+A** opens song automation, which runs across clips.

You can also record your hand. Each track has a mode:

| Mode | What happens |
| --- | --- |
| **READ** | Knobs follow the automation |
| **TOUCH** | Writes while you hold a knob |
| **LATCH** | Writes and keeps the last value |
| **OFF** | Lanes are ignored |

A dot by a knob is yellow when a clip moves it, red while you write, and grey if you have taken it over. **RESUME** gives knobs back.

**Macros** has eight knobs that each turn many others. Click **+ LINK**, then the knobs to turn.

## 12. Mixing

![The mix tab with a channel and the master meters](../src/app/assets/mix.png)

Open the **MIX** tab or the mixer window (**⌥⌘5**).

- Every channel has a preamp, a four-band EQ with high and low pass, 16 sends, width, pan and four **VCA** groups.
- **Desk EQ** swaps the EQ for a model of an old console or mastering equalizer.
- **STORE A** and **STORE B** keep two mixes to compare. **PREVIEW** lets you try changes, then **KEEP** or **CANCEL**.
- **MASTER** shows loudness in LUFS and true peak.
- **CONTROL ROOM** sets two headphone mixes, talkback, mono and dim.
- **Emerald** (**⌥⌘Y**) shows the spectra of up to eight tracks and marks where two of them compete.

### Compare with a reference song

Press **REFERENCE** on the mix tab, then **LOAD…** or drop a finished song there. **A** is your mix and **B** the reference, turned to the loudness of your mix. **⌘B** switches from anywhere. B is only heard: it is never in an export, and the master effects do not touch it.

**COMPARE WITH MY MIX** renders your song into a temporary folder and measures both: loudness, peaks, range, punch, width and tone. The list on the right says what differs, the largest first. With [Watershed](GUIDE.md#taking-a-sound-apart) it also compares voice, drums, bass and the rest. A track counts as the part that its **ROLE** says; without one, its instrument and name decide. Nothing in your song changes. A difference is not a fault: listen, then decide.

## 13. The rack and the lab

[Browse full-size rack panels](RackPanels.md).

![The rack, with modules and cables](../src/app/assets/rack.png)

Press **⌘6** to open the rack. The four views show the same song. You can mix in one view and pick up the same patch in another.

| View | How to use it |
| --- | --- |
| **WIDE** | Drag a module in from the browser. The original wide panels put the jacks along the bottom. |
| **3U** | Patch between tall panels. Each panel has separate rows for inputs and outputs. |
| **CORE** | Follow each channel from MIDI devices through the patch to its inserts. Scroll sideways to reach more devices. The strip stays on the left. Click a device title to open its full **3U** panel. |
| **STRIPS** | Mix from the channel strips and master. Click **+** beside a channel to show its devices and **−** to hide them. The same buttons work in **CORE**. |

Use **−** and **+** around the percentage in the toolbar to zoom from 50% to 200%. Click the percentage to return to 100%. You can also pinch or hold **⌘** and scroll over the rack.

Try [Voltage Garden](Voltage%20Garden.symbiosis) with a MIDI keyboard. Start playback, overlap two notes on **Slide M3** for glide or hold a chord on **Drift V8**. In **CORE**, drag an effect by its title to move it between rows. The [rack guide](GUIDE.md#voltage-garden) explains how to patch **Shift R8**, **Fan Q7** and **Gate Echo D4**.

In **WIDE** or **3U**, drag from jack to jack to connect. Pitch is one unit per octave with 0 at middle C.

A yellow **CV** output, for example from an LFO, can be dragged onto most knobs. Click the dot on the knob to set the depth.

**Premade modules** in the browser put several modules behind one panel. **OPEN** shows what is inside, and **FOLD** closes it.

**Make your own panel**

1. Choose **WIDE** or **3U** and press **MAKE A MODULE** above the rack.
2. Click the modules you want and press **JOIN**.
3. Press **PANEL** and click the knobs and jacks that belong on the front.
4. Press **KEEP** to use it in other songs, or **SPLIT** to take it apart again.

**A drum machine in the rack:** drag **Barnyard** from the premade modules and connect its **Out**. Click the steps while the song plays. A second click makes a step loud, and a third clears it. To build your own, use the sequencer **Millipede** and connect its outputs **1** to **8** to the **Gate** of drum modules. See [Drum circuits](GUIDE.md#drum-circuits).

**⌘7** opens the **lab**, where you build your own devices, called **Proteins**, from blocks and cables or as text, while the song plays. There are 43 to start from. A Protein with an error only silences itself.

Open **Studio → Lab → Circuit Bench** to [build an RC effect](CircuitBench.md) or [test a circuit offline](CircuitBench.md#offline-tests). **Stop + Test** stops playback and closes the interface for the test. Press Play when you are ready to resume.

Try [Phase Workshop](Phase%20Workshop.symbiosis). Start playback, hold a note on **Swing and Crush** and adjust **SWING** on **Shuffle S6**. Click **LAB+** on its rack panel to build a separate Protein with your settings. Its output starts unconnected so you can edit while the original plays. On **Polar Drift**, click **EDIT** on **Polar J2 Lab** to change the patch you hear. See the [rack and Protein examples](GUIDE.md#phase-workshop).

## 14. Plug-ins

The **Plug-ins** folder lists your Audio Units, CLAP and VST3 plug-ins. The first time, ECODAW checks each in a separate process, so one that crashes does not take the app with it.

- **WINDOW** opens the plug-in's own window.
- **JACKS** puts any setting of the plug-in on a knob or a jack.
- **SNAPSHOTS** keep four versions and can morph between them.
- Add your own plug-in folders in **Settings > Plug-ins**.

**Pure Data:** drop a `.pd` file on a track to use it as a device. **EDIT** opens it in the built-in patch editor.

Symbiosis devices can also run as plug-ins in other programs. From the source folder, run `zig build install-plugins -Doptimize=ReleaseFast`.

## 15. Controllers, sync and hardware

| What you want to do | Where to start |
| --- | --- |
| Play a hardware instrument | Load [Hardware Synth](../Instruments/Poly/Keyboards/Hardware%20Synth.symbiosis) on a MIDI track. Choose **PLAYS** and **CHANNEL**, then set **RETURN** if you want to mix its audio in Symbiosis. [Routing guide](GUIDE.md#instruments-outside-the-computer) |
| Control the Mac from a tablet | Open **MIDI → NEARBY**, enable **NETWORK**, choose **CONNECT** and enter the code on the tablet. Use a trusted private network. [Pairing and keyboard destination](TABLETS.md) |
| Use a WING as a controller | Open **Studio Consoles → WING RACK → USB DAW**. Start with **ENABLE INPUT** and leave feedback off while checking the strip assignments. [Console setup](CONSOLES.md#control-symbiosis-from-the-wing) |

### MIDI

Plug in a keyboard and it plays the open track. In the **MIDI** tab, say what each device may do: play notes, follow or lead the clock, and control knobs.

**Map mode** (**⌘M**): click something on screen, then move a knob or press a key on your controller.

Use the [controller profiles](CONTROLLER_PROFILES.md) to pick the control port for Launchpads, APCs, Pushes, Korg pads and mixers. **SURFACES** lets you describe your own.

For [APC64](APC64.md), enable **MAP** and **LIGHTS** on **APC64 DAW**. Press **Session** for clips or **Fixed** for steps. Keep **APC64 Notes** for expressive playing. For [monome Grid and Arc](MONOME.md), start the serialosc bridge. Both integrations still need physical validation.

On the [original Push](PUSH_1.md), **Session** launches clips. **Select + pad** opens a clip silently. **Octave −/+** pages down or up eight scenes. On a melodic track, press **Note** to play, **Note** again to sequence, or **Shift + Note** to split the grid between steps and playing pads. On a drum track, press **Note** to play 16 drums, try 16 velocities and edit 32 steps. **Shift + Device** opens a Protein for a supported sound. [Print the map](Push%201%20Quick%20Reference.pdf) or [open a session with the first 48 pads filled](Push%201%20Session.symbiosis).

In **Controls → Widget**, drop a [hardware widget](Widgets/README.md) to build a track with a custom panel, step sequencer and audio return.

Choose **Settings → SH-4d** for [Roland USB audio and MIDI](SH-4D.md). Open **Help** to display and print the SH-4d, Launch Control XL, Push 1 and APC64 cards.

On [Launch Control XL](LAUNCH_CONTROL_XL.md), choose **A MIX** to mix eight tracks or **B DEV** to edit the selected device. Both layers accept **⌘M** assignments. Learned controls follow their MIDI input. Disconnecting one named controller leaves its controls idle on other devices.

ECODAW records channel and per-key aftertouch, and MPE.

### Sync and wireless

- **SynQ:** switch **SYNQ** on in the MIDI tab of each computer. Tempo and beat are shared, with no leader and no code.
- **EXT:** follow another device's MIDI clock or time code. To send time code, switch on **MTC** for an output.
- **NEARBY:** Bluetooth instruments, tablets and controllers, and other computers running Symbiosis. A tablet, a controller or a computer that you follow asks for the code on its screen, once. Network traffic is not encrypted, so use it only on a network you trust.

### Audio interfaces

In **Settings > Audio**, choose input and output, sample rate and buffer. A smaller buffer reacts faster and needs more from the computer. In the **AUDIO** tab, send any track straight to its own outputs.

### Modular hardware (CV)

**CV In** and **CV Out** connect to modular synthesizers through a DC-coupled interface. **Read [the CV guide](CV.md) before connecting anything.** Outputs stay disarmed until you arm them, and **CV ALL OFF** disarms them all.

### Larger text and VoiceOver

**Larger Text** (**⌘P**, then type it) makes everything a quarter or half as large again. With **VoiceOver** on, ECODAW says its messages and the control under the pointer.

## 16. Playing live

### Set list and stage

Put a mark on the timeline at each song or section, then open the set list (**⌥⌘0**). **Return** launches the chosen one at the next bar. **PREFLIGHT** checks outputs, controllers, missing sounds and plug-ins before the show. A **Stage Display** shows lyrics, tempo and cues on a second screen. See the [stage guide](STAGE.md).

### DJ decks

**⌥⌘3** shows two, four or six decks with a library. Drag songs onto a deck, **SYNC** them to the tempo, set hot cues and loops, and use each deck's EQ and filter. **KEEP 8** and **PRINT 8** turn what you just played into clips.

If you prepare your music in Rekordbox, drop your USB stick into **LIBRARY**. Tracks, playlists, beat grids, keys and cues come with it, and nothing on the stick is changed. Choose a playlist with **<** and **>** above the list, and leave the stick in while you play from it. See [A Rekordbox stick](GUIDE.md#a-rekordbox-stick).

### Controls view

**⌥⌘8** gives four banks of eight controls that you assign, plus a touch mixer and a step editor.

## 17. Saving, versions and recovery

- **⌘S** saves the song as a `.symbiosis` file. **File > Collect Sounds** copies every sound it uses beside it, so you can move both to another computer.
- **File > Collect All and Save…** puts the song, all its sounds and its versions into one `.symbiosispack` file. Send or back up that one file. Open it like a project, and **⌘S** keeps it complete. If somebody else changed the file meanwhile, their copy is moved aside and the app says where. Damaged or half-copied files are refused without touching your work. The file does not contain the name of your account. Unpacked copies that you have not opened for a month are cleared away, if the file still has all that is in them.
- A missing sound shows **FIND IT…**.
- **Versions** (**⌘5**) keeps earlier states while you work. **LOOK** opens one without losing your song, **RESTORE** makes it the song, and **KEEP** saves a named one.
- After a crash, the next start offers to go on where you were.
- If a plug-in makes a song crash on opening, use **File > Open without Plug-ins**.
- **⌥⌘Z** lists every step you can undo.

## 18. Export and exchange

**⇧⌘R** opens export. Choose what (timeline, loop, scenes, clip, or **Live** to record what you play), the whole mix or **stems**, the format (WAV, AIFF, FLAC, ALAC, AAC), the level, and dither. Files go to `Music/Symbiosis/Exports`.

An export cannot hear inputs or outside instruments. Use **Live** for those.

- **DAWproject:** **File > Import / Export DAWproject** moves songs to and from other programs. It shows what will transfer first.
- **Notes:** open and save MIDI and MusicXML from the **File** menu.

## 19. Keyboard shortcuts

| Keys | Action |
| --- | --- |
| **Space** | Play and stop |
| **R** | Record |
| **C** | Metronome |
| **M** or **⌘K** | Play notes on the computer keys |
| **Tab** | Grid or timeline |
| **⌘6**, **⌘7** | Rack, lab |
| **⌘P** | Find a command |
| **⌘F** | Search the browser |
| **⌘,** | Settings |
| **⌘Z**, **⇧⌘Z**, **⌥⌘Z** | Undo, redo, undo steps |
| **⌘X**, **⌘C**, **⌘V**, **⌘D** | Cut, copy, paste, duplicate |
| **⌘R**, **Delete** | Rename, delete |
| **⌘T**, **⇧⌘T**, **⌥⌘T** | New audio, MIDI, return track |
| **⇧⌘M** | New clip |
| **⌘G**, **⇧⌘G** | Group, ungroup |
| **⇧⌘F**, **⌥⌘F** | Freeze or unfreeze, turn track into sound |
| **⌘8**, **⌘9**, **⇧⌘9**, **⌘0** | Score, chords, tuning, lyrics |
| **⌘M** | Map mode |
| **⌘3**, **⌘5** | MIDI devices, versions |
| **⇧R** | Recall what you just played |
| **⇧⌘R** | Export |
| **⌥⌘1** to **⌥⌘4**, **⌥⌘8** | Clip, session, DJ, studio, controls |
| **⌥⌘L** | Lock the view |

The menus and **⌘P** show the rest.

## 20. When something is wrong

| Problem | What to try |
| --- | --- |
| No sound | Check the output in **Settings > Audio**, the track's number (on), other tracks' **S**, and the master fader |
| The keyboard is silent | Check the **MIDI** tab and select the track you want to play |
| Crackles or dropouts | Raise the buffer, freeze heavy tracks, and look at **DROPOUTS** in the **AUDIO** tab |
| A plug-in shows **MISSING** | Add its folder in Settings and rescan. Its settings are kept |
| A sound is missing | **FIND IT…** or **File > Find Missing Sounds** |
| Cannot record from outside | Give microphone permission in macOS System Settings |
| The window draws wrongly | Run `defaults write com.deastrobooking.symbiosis PlainDrawing -bool YES` and restart |

## 21. Limits of this version

- The full editor runs on macOS only.
- Audio files and recordings are limited to twelve minutes each.
- Hardware testing remains open for control surfaces beyond the [eight measured Push 1 controls](PUSH_1_MAPPING.md), Bluetooth instruments, a second computer, large audio interfaces, CV, the game controller, the tablet app and Akai MPC builds. [Feature readiness](READINESS.md) has the current list.
- Lyrics analysis knows American English. Other languages are guesses.
- Models of hardware are built from published circuits and figures, not measured from real units.
- No MIDI machine control yet. No VST2.
- VoiceOver hears what changes and what is under the pointer, but cannot walk through the controls.
