# Symbiosis

A DAW music workstation for macOS, with Windows, Linux, handheld, tablet and custom-hardware players.

Symbiosis is built around clips, a timeline and a modular rack. The musician sets the timing, the dynamics and the arrangement. The sequencers and modulation devices run rules you set and signal processing. The only built-in use of AI is optional, local stem separation ([Watershed](#audio-clips)).

- [Feature proposals](Docs/FEATURE_PROPOSALS.md): reviewed ideas for the next features.
- [Readiness](Docs/READINESS.md): what is done, untried and missing.
- [Performance roadmap](Docs/DAW_FEATURE_COMPLETENESS.md).

![The grid: a browser at the left, tracks with clips and a mixer in the middle, the Monosynth below](src/app/assets/grid.png)

New here? Read the [user manual](Docs/USER_MANUAL.md). The [device reference](Docs/DEVICE_REFERENCE.md) lists every device with its jacks and settings.

## Contents

1. [Build and platforms](#build-and-platforms)
2. [The window and the grid](#the-window-and-the-grid)
3. [Composing: timeline, MIDI, notation, automation](#composing)
4. [Live: set lists, DJ decks, controls, sync](#live)
5. [Mixing and the sound analyser](#mixing)
6. [Synths and instruments](#synths-and-instruments)
7. [Drums](#drums)
8. [Effects: reverbs, delays, drive, dynamics](#effects)
9. [The rack and modules](#the-rack-and-modules)
10. [Pure Data, Proteins and plug-ins](#pure-data-proteins-and-plug-ins)
11. [Hardware, MIDI and audio interfaces](#hardware-midi-and-audio-interfaces)
12. [Export, exchange and versions](#export-exchange-and-versions)
13. [Command line, internals and limits](#command-line-internals-and-limits)

## Build and platforms

Requires **Zig 0.17.1**, plus Apple Command Line Tools on macOS. On the first macOS build, Zig fetches [Ableton Link 4.1.1](https://github.com/Ableton/link/tree/Link-4.1.1) and Asio, [Pure Data](#pure-data) and [MTS-ESP](#score-chords-tuning-and-lyrics), each at a fixed commit. Pass `-Dlink=false`, `-Dpd=false` or `-Dmts=false` to leave one out.

| Target | Command | Output and notes |
| --- | --- | --- |
| **macOS full DAW** | `zig build -Doptimize=ReleaseSafe` | `zig-out/Symbiosis.app`: editor, rack, GPU UI, plug-ins, CoreAudio and CoreMIDI |
| **Run directly** | `zig build run` | Opens the starter song. `-- help` lists the CLI commands |
| **VST3, CLAP, AU plug-ins** | `zig build plugins -Doptimize=ReleaseFast` | Builds the Symbiosis devices as plug-ins. `zig build install-plugins` installs them locally |
| **Akai MPC** | `zig build mpc` | 73 effects and 24 instruments for standalone MPCs ([guide](Docs/MPC.md)). Not yet tried on a real MPC |
| **Windows player** | `zig build player -Dtarget=x86_64-windows -Doptimize=ReleaseFast` | WASAPI playback; `aarch64-windows` also works |
| **Linux** | `zig build player -Dtarget=x86_64-linux-gnu -Doptimize=ReleaseFast` | ALSA or JACK, live input, WAV recording, ALSA MIDI, touchscreen and framebuffer; `aarch64-linux-gnu` for ARM64 |
| **ARM64 handhelds** | `zig build player -Dtarget=aarch64-linux-gnu -Doptimize=ReleaseSafe` | SDL2, ALSA and gamepad performance player ([guide](hardware/handheld/README.md)) |
| **Tablets and phones** | `zig build tablet -Dtarget=aarch64-ios` | Companion touch and remote-control app; `aarch64-maccatalyst` and `aarch64-linux-android` also work |
| **Custom hardware** | `zig build pedal` · `zig build fm1-core` · `zig build control-kit -Dtarget=thumb-freestanding -Dcpu=cortex_m4` | Dragon pedal, FM-1 Pulsar 8 core and kit, wireless controller firmware |
| **Tests** | `zig build test` · `zig build test-graph` · `zig build bench-graph -Doptimize=ReleaseSafe` | Full suite, offline graph checks, scheduler and realtime benchmarks |

More guides: [Windows and Linux setup](Docs/PLATFORMS.md), [real-time scheduling, pedals and mini-PC appliance](Docs/Realtime_Scheduling.md) (`zig build test-realtime test-pedal test-appliance`), [hardware tools and handhelds](Docs/HARDWARE_TOOLS.md), [hardware standalone chips](Docs/HARDWARE.md).

The app opens a small song to play with. **File > New** gives two empty MIDI tracks and two audio tracks.

### Settings

Press **⌘,** or **Symbiosis > Settings…**. **Done** or **Esc** returns to the workspace.

| Page | What to set up |
| --- | --- |
| Audio | Input and output by name or the macOS defaults. Buffer, sample rate, main and cue outputs, recording channels, CV |
| MIDI | What each port plays, controls or syncs. Timing offsets, takeover, controller surfaces. **RESCAN MIDI** |
| DJ Music | Collection folders, including subfolders. **RESCAN** after adding music |
| Plug-ins | Trusted folders with VST3 or CLAP bundles. **RESCAN** retries failed plug-ins |
| DRUM CANYON | Kit and sample folders. **REFRESH** after changes on disk |
| Look | Skins for the window, a track or a device ([below](#skins)) |

Folder lists hold up to 64 folders each. **REMOVE** takes a folder off the list without deleting files. Lists are stored in `~/Library/Application Support/Symbiosis/folders.json` and shared across songs on this Mac.

### Skins

A skin sets all colors and which knobs, faders and meters go with them. Open **Settings > LOOK**, press **⌥⌘K**, or type a skin name into **⌘P**.

- **32 skins** in groups: Studio, Dark, Light, Pastel, Seasons, Places and High contrast (for example Symbiosis, Walnut, Midnight, Daylight, Sorbet, Winter, Tropical, Volcano, Clear Dark).
- **Parts:** **60s** to **TOY** put a whole set of knobs, faders and meters together. The arrows mix sets.
- **Your own:** click one of 19 colors and drag **HUE**, **COLOR** and **LIGHT**, or type six digits. Built-in skins are copied, never changed.
- **Per track or device:** **SKIN** in its presets, or **FOR** on the page. A device from the lab can carry a skin too (`# skin Tropical` in its text).
- Your skins are `.skin.json` files in `Music/Symbiosis/Skins`. Drop one on the window to add it. The [format](Docs/VINTAGE_GUI_SYSTEM.md) is described there.

## The window and the grid

| Part | What is there |
| --- | --- |
| Browser, left | Instruments, drums, drum samples, MIDI and audio effects, modules, plug-ins, your sounds and songs |
| Grid, middle | A column per track with its clips, effects and mixer channel. Returns and master at the right |
| DJ, middle | Decks A–F, crossfader, cues, loops, library |
| Timeline, middle | The same tracks one below another, with the song's blocks |
| Lower part | The open clip (pattern, piano roll, tracker, score), chords, lyrics, devices, mix, MIDI, audio interface, export, versions |
| Top | Play, record, tempo, metronome, lane for playing in, map mode, views, the performance lock, the MIDI lamps |

**Drag from the browser** to where a sound should play, or double-click it. An instrument replaces the one on a MIDI track. MIDI effects stand in front of it and audio effects behind. A sound becomes a clip on an audio track, a sampler on a MIDI track, or a drum on a pad. Dropped beside the tracks, it makes a track of its own.

**Views:** **GRID**, **TIMELINE**, **RACK**, **LAB** and the **View** menu. The lower-part buttons are **CLIP** (⌥⌘1), **SESSION** (⌥⌘2), **DJ** (⌥⌘3), **STUDIO** (⌥⌘4) and **CONTROLS** (⌥⌘8).

**Performance lock (⌥⌘L):** holds the current view. Clips, instruments, mixer and decks keep working, but view changes, dragging over pages and the browser toggles are blocked.

**Windows** (**Window** menu): the mixer (⌥⌘5), Emerald (⌥⌘Y), the stage display (⌥⌘6), the main window (⌥⌘7), FM-1 Studio (⌥⌘9) and Studio Consoles (⌥⌘I). Three saved layouts are recalled with **⌃⌘1** to **⌃⌘3**. **Move to Next Display** and **Bring All Windows Back** handle multiple screens.

### Clips and the grid

- **▶** launches a clip on the next bar. **▶** in the Master column launches a row, and **■** ends a track. Double-click an empty place for a new clip. Hold **Option** to copy.
- Up to 48 tracks, groups and returns, with 16 clips each.
- The mixer: the number switches a track off, **S** solos it, **A** to **D** send to the returns, and the dot of an effect switches it off. **Shift** gives ten times finer control.
- **THEN** (above a clip, width 1100 or more): what a clip does after it has played. **AFTER 2×** sets the repeat count (1, 2, 3, 4, 8 or 16). The next choice is **AGAIN**, **STOP**, **NEXT**, **PREVIOUS**, **FIRST**, **LAST**, **ANY** or **OTHER**, with a percentage chance of a second choice.

### Rows, tempo and Chrono

**ROW** beside the launch arrow opens a row (a scene), and shows its BPM when set.

- **ROW KEY** sets the root and scale for the generated parts across the row. Recorded and hand-edited notes keep their pitches.
- **ROW BPM** sets a tempo from 40 to 240. **PLAY ROW** takes it at once when stopped, or at the next bar during playback. **⌘Z** does not undo a row tempo.
- **COPY SET** and **PASTE SET** copy key, BPM, chord-follow and track overrides. **DUPLICATE ROW** copies a row with its clips.
- **FOLLOW CHORDS** follows the song's chord progression, transposed to the row key.
- **⌘J** places the row on the timeline.
- **Chrono** is a four-lane pattern generator (melody, bass, chords, drums). Choose a part per track with **SONG**, **MELODY**, **BASS**, **CHORDS** or **DRUMS**. **EDIT CLIP** opens the steps in pages of 16. **LOCK** protects an edited step, **LANE AUTO** and **STEP AUTO** reset the rest, **M** mutes a lane.

### Metronome, finder and keys

- **C** or the metronome in the top bar. It knocks every beat, brighter on the bar. **●REC** counts one or two bars before recording (**PLAY** never counts).
- **⌘P** finds any command, track, clip or device by name. The last five finds come first.

| Key | Action |
| --- | --- |
| **Space**, **Return** | Play and stop; launch the open clip |
| **Tab** | Grid or timeline; **⌘6** the rack |
| **R** | Record. **N** new seed. **[ ]** another style |
| **M** or **⌘K** | Play notes on the computer keyboard, **A** to **;**. **Z** and **X** octave, **C** and **V** velocity |
| **⌘Z**, **⇧⌘Z**, **⌥⌘Z** | Undo, redo, undo steps list |
| **⌘X**, **⌘C**, **⌘V**, **⌘D**, **⌘R**, **Delete** | Edit the item you touched last (clip, track, device, notes) |
| **⌘G**, **⇧⌘G**, **G** | Group, ungroup, fold |
| **⌘T**, **⇧⌘T**, **⌥⌘T**, **⇧⌘M** | New audio track, MIDI track, return, clip |
| **⇧⌘F**, **⌥⌘F** | Freeze and unfreeze a track |
| **⇧R** | Recall what was just played (see [Recall](#recall)) |
| **⌘8**, **⌘9**, **⇧⌘9** | Score, chords, tuning |
| **⌘0**, **⇧⌘0** | Lyrics; lyrics stage |
| **⌥⌘0** | Set list and stage |
| **⌘5**, **⌥⌘S** | Versions |
| **⇧⌘R** | Export |
| **⌘3**, **⌘M** | MIDI devices; map mode |

## Live

- **Set list (⌥⌘0):** arrange the show on the timeline with markers at each song or section. **+ MARKS** adds them in time order. **Return** launches the selection. **CONTINUE** follows the timeline, **LOOP** repeats a section, **STOP** ends at the boundary. **MAP** links a pedal to a section. **P** runs **PREFLIGHT**: output routing, MIDI, power, launches, backup audio, missing sounds and plug-ins. Guide: [Docs/STAGE.md](Docs/STAGE.md). Practice song: [Stage Practice](Docs/Stage%20Practice.symbiosis).
- **Stage display (⌥⌘6):** a read-only window for performers, with timed lyrics, tempo, bar and beat, key and cues.
- **DJ decks (**DJ**, ⌥⌘3):** two, four or six decks. Changing layout keeps the music playing. **STOP ALL** stops every deck.
  - **Library:** drop folders or songs into **LIBRARY**. Tempo, beats and key are analysed in the background. Search with words or filters such as `tag:warm bpm:118-124 near:8A rating:3`. **C1** to **C8** are crates. The library is `~/Music/Symbiosis/DJ Library.json`. Current limit: twelve minutes per song.
  - **Rekordbox sticks:** drop a stick written by Rekordbox into **LIBRARY**. Names, keys, ratings, beat grids, cues and playlists come with it. Nothing on the stick is written. MP3 and M4A start times differ by up to 50 ms; the import corrects for it ([measurement](Docs/MP3.md)).
  - **Beats:** **GRID** (or **G**) shows the beat grid on the wave. Drag beats, **AUTO WARP**, **FROM HERE**, **STRAIGHT**, and nudge with **< 5 ms** and **5 ms >**.
  - **Mixing:** each deck has **PLAY**, **LAUNCH**, **SYNC**, **PHASE**, pitch and key lock, loops, roll, slip, **L**, **R** and **THRU** crossfader assignment, **Cue 1** and **PFL** for headphones, and **FX** inserts with **LOW**, **MID** and **HIGH** on a Three Rivers EQ.
  - **Remix:** **+ GRID** and **+ LINE** make an editable loop; **KEEP 8** keeps eight beats from each deck; **PRINT 8** prints the last eight beats of the master as a new track.
  - **Controllers:** the DDJ-FLX4 and DDJ-400 profiles ([DDJ-FLX4](https://www.pioneerdj.com/-/media/pioneerdj/software-info/controller/ddj-flx4/ddj-flx4_midi_message_list_e1.pdf), [DDJ-400](https://downloads.support.alphatheta.com/software_info/dj-controllers/DDJ-400/DDJ-400_MIDI_Message_List_E1.pdf)). Tested with simulated MIDI only.
- **Controls (⌥⌘8):** four banks of eight performance controls, with macros, mixer, steps and a movable bubble pinned over the grid. Guide: [Docs/Controls.md](Docs/Controls.md).
- **Sync:** MIDI clock, [Ableton Link](#ableton-link), and [Nearby](#nearby-tablets-and-phones) peers. See [MIDI devices](#midi-devices).
- **Freeze and luggage:** see [Audio clips](#audio-clips).

## Composing

### Timeline

The timeline turns the grid's clips into a song. **GRID** and **TIMELINE** (or **Tab**) switch. The song keeps playing when you switch.

- Get clips there by dragging from the grid, with **⌘J** (a row at a time), or with **WRITE** while you launch clips in the grid. One undo takes a whole performance back.
- Timeline clips are copies. Drag titles to move, **Option** to copy, drag ends to resize. Draw a range below the titles to mark a part of one or more tracks.
- **Ruler:** click bars to go there, drag for scroll, double-click the strip at the top to name a place (for example "Break").
- **Tempo** strip below the numbers: double-click to add a tempo change, drag to edit. **Tempo ramps** (below) make gradual changes.
- **Loop:** draw in the strip above the numbers. **SNAP** sets the grid, Shift moves freely. A song has up to 10,000 bars.
- **Editing across tracks** (keys 1 to 8 with the timeline focused): **1** TRACK, **2** TRIM, **3** CROP, **4** RIPPLE, **5** INSERT, **6** and **7** FADE IN and OUT, **8** XFADE. Press **Space** to hear the proposed edit before **Return** keeps it.
- **Fades** on audio blocks: drag the small squares under an audio title. **XFADE** makes equal-power crossfades between blocks edge to edge.
- **The grid takes over**: a track launched in the grid plays from the grid and shows grey on the timeline. **←** gives it back.
- **Recording** on the timeline: **● REC** starts with the song, notes go into the open MIDI track (and into clips where they lie), sounds go onto armed audio tracks. **PUNCH** records only inside the loop. Each loop pass becomes a take.
- **Tempo ramps:** double-click the tempo strip, then **STEP** and **RAMP** switch between a jump and a ramp. Exports approximate ramps with steps.
- **Meter changes:** click the ruler and press **Y** to cycle through 4/4, 3/4, 2/4, 5/4, 6/8, 7/8, 9/8 and 12/8. **⇧Y** removes one. Up to 128 changes.
- Practice songs: [Tempo Practice](Docs/Tempo%20Practice.symbiosis) and [Meter Practice](Docs/Meter%20Practice.symbiosis).

### Groups

Select tracks (**Shift**-click heads) and press **⌘G**, or **+ GROUP** for an empty one. A group has one fader, one mute and shared effects. Fold it with the triangle in its head. Groups do not nest, and returns cannot join one. Clips of its tracks can automate the group's fader and effects.

### MIDI clips

A clip has four lanes: melody, bass, chords and drums. Coloured notes are written by the sequencer, white ones are yours. **KEYS →** picks the lane you play into.

- **← →** changes the style. **NEW SEED** writes another pattern. **MAIN**, **LIFT**, **BREAK** and **PEAK** choose a part of the song. **SEQUENCER** switches the pattern off. **TO NOTES** writes it into the piano roll.
- **● REC** records notes, wheels and pedals over what is there. **SNAP 16** moves note starts to sixteenths.
- **Length:** one sixteenth to 64 bars. **Zoom:** pinch, or ⌘ with the wheel.
- **Piano roll (NOTES):** double-click to write or delete; drag a note to move it, its bottom line for velocity; drag its right edge to resize; **− =** shorten or lengthen. **STABS** patterns and **1** to **4** repeat a chord. **GRID** sets note length (1/4 to 8/1).
- **Wheels and curves:** **← →** beside the velocities switches to pitch bend, modulation, pressure, pedal and controllers. **AUTOMATE** shows them with more room.
- **Chord pads** (**NOTES → PADS**): store up to 16 pitches on each of eight pads. Click to audition. **LIVE** plays them from the keyboard, **DRUM SEQ** triggers them from the drum lane.
- **Segments:** a clip longer than a bar has a row of segments above the ruler. **1 BAR** sets their length.
- **Tracker:** a second editor for the same notes, rows and columns written from the keys. Each column is a pad on a drum track. Fields: **KEY**, **VEL**, **DL** (delay), **LEN**, **CHN** (chance), **RT** (retrigger), **OF** and **<** (sampler start and reverse), **CYC** (loop condition, 14 choices), **G** (probability group). Narrow markers show what a column hides.
- **Xbox controller:** an Xbox-style controller (or any controller macOS knows) writes and changes notes, moves through segments and lanes, and launches clips. The foot of the window names the buttons. Tested only with a controller made in software.

### Score, chords, tuning and lyrics

**Score (⌘8):** the same notes on staves, with the chords above. Keys **A** to **G** write notes, **1** to **6** set values, **R** rests, **W** types words, **-**, **=** and **N** set accidentals, **S**, **L**, **V**, **M** set articulation. **SAVE XML** writes MusicXML for MuseScore, Dorico and Sibelius. **SAVE MIDI** writes a MIDI file. **File > Open Notes from MIDI or MusicXML** brings files in as tracks.

**Chords (⌘9):** one round of bars, repeated while the song plays. Type a chord name such as `Am7`, `F#m7b5` or `G7/B`, or use **1** to **7** for the scale. Chords are coloured by function, and a tension bar shows how tense each one is. **COULD COME HERE** and **IN ITS PLACE** suggest chords with reasons. **WRITE NEW** and **FILL GAPS** write whole rounds, and **USE** takes one of 118 known progressions. **FROM CLIP** and **TO NOTES** move chords between the song and a clip. **Flyway** (MIDI effect) makes any track follow the chords.

**Tuning (⇧⌘9):** saved with the song. Shows every key with its cents offset. Presets: just intonation, Pythagorean, quarter-comma meantone, Werckmeister III, Kirnberger III, Vallotti, harmonics 8 to 16, Bohlen-Pierce, and equal steps from 1 to 99. **LOAD SCALE** reads `.scl` files (up to 512 notes) and **LOAD KEYS** reads `.kbm`. Synths, pianos, voices and Pure Data follow the tuning. Drums and Wolf 16 keep their pitch. Plug-ins follow it through [MTS-ESP](https://github.com/ODDSound/MTS-ESP) on macOS, and a song or another program can lead.

**Lyrics (⌘0):** text with syllables, stress, meter and rhyme shown under each line.

- `[Verse 1]` starts a part. `~ line` is an alternative line. `# remark` is a note nobody sings. `fi|re` splits syllables by hand.
- **RHYMES** and **RELATED** suggest words. **TO CLIP** lays the lyrics onto the notes of the open clip. **MELODY** writes a tune for the words, on the song's chords. **SPEAK** writes speech rhythm for a rap.
- **▶ STAGE (⇧⌘0):** words in large letters, each syllable coloured as it arrives.
- Export as **LRC**, **SRT**, **VTT** or **TXT**.
- English pronunciation is built in (American). Other languages are guesses.

### Automation

A clip moves any control: instrument and effect knobs, plug-in parameters, rack modules, levels, pans, sends, mutes, and keyboard wheels. **AUTOMATE** above the clip shows the lanes. Tools: **STEP**, **LINE**, **CURVE** and **FREE**. Lanes move with their clip.

**Song automation (Shift+A):** a lane that runs across the timeline, through empty bars and clip changes. **RANGE** (or **5**) edits a passage. **SMOOTH** (6) and **RESET** (7) change it. Up to 64 lanes and 4,096 points.

**Modes while playing:** **READ**, **TOUCH**, **LATCH**, **OFF** and **T/L** (faders touch, others latch). **RESUME** gives every knob back at once.

## Recall

**RECALL** (⇧R) brings back what you played on a MIDI track, even with the transport stopped. It keeps the last 1 to 16 bars, and the preview can change timing (quantize, swing, with **As played** on to keep the original). **1 New Clip**, **2 Merge**, **3 Replace** or **4 Duplicate** keep the take. Each track keeps up to 8,064 recent events in memory.

**Recall sound** works on audio tracks and the master: it keeps the last 60 seconds in memory. Choose whole bars or a free passage, then keep it as a clip or on the timeline.

**TIMING** (⇧Q in the piano roll) edits only attack timing. **C** and **G** copy and apply a feel.

## Mixing

Choose a track and open **MIX** in the lower part: trim, width, sends, four VCAs, three scenes (**STORE A**, **STORE B**, **C**), **PREVIEW**, and the master analysis.

- **Mixer Window (⌥⌘5):** large faders, four-band channel EQs and a preamp on each strip, sends and inserts. Each channel starts with a flat EQ. Choose a **Clean** preamp (Triode, Pentode, Class A, Germanium, JFET, Op-amp, Push-pull, Class AB or Discrete), a **TONE** section with shelves, bells, Q and filters, and an **EQ** bypass.
- **Old equalizers:** on **TONE**, **Desk EQ** replaces the channel EQ with one of eight models: Oak 73, Oak 81, Flint 55, Brown E, Black E, Fern A, Basalt MP, Clay M5 and Clay P1. Models follow the notes in [Docs/EQS](Docs/EQS). They are not compared with real units.
- **Channel:** **TRIM dB**, **INVERT**, **WIDTH** (0 mono, 100 original, 200 double side), **STEREO** and **MONO** pan, **OFFSET dB**, **SOLO SAFE**, **VCA 1–4** links and **A–D** sends (**PRE** or **POST**).
- **Compare and write:** **STORE A/B** and **HEAR A/B** blend two mixes. **PREVIEW** lets you try changes, **KEEP** sets them, and **PUNCH INTO OPEN CLIP** writes the preview into a clip between two percentages of its length.
- **Mix scenes** belong to the project and have undo.
- **Master:** LUFS (integrated, short-term, momentary), true peak, loudness range, correlation, crest factor, and band levels. **SET REF** compares against a reference. **TRY** previews a trim toward −14 LUFS.
- **Control room:** cue outputs, **CUE 1** and **CUE 2** headphone mixes per track, **HOLD TO TALK** for a microphone, **MONITOR**, **MONO**, **DIM −20**, **CUT**.

### Emerald (⌥⌘Y)

Spectra of up to eight tracks plus the master, in their own colours. **MEETING** marks amber where two tracks are about equally loud in the same range. A spectrogram runs below. The wave shows 20 ms, and **LEFT AND RIGHT** draws the stereo image. Emerald never changes the song. It takes about 3 % of a core on an M3 Pro, and nothing when hidden.

### Audio interfaces

**AUDIO** in the lower part shows what plays and listens, and which track uses which channels. Settings: **PLAYS THROUGH** and **LISTENS TO** (two devices or one), **RATE** (44.1 to 192 kHz), **BUFFER**, **MASTER ON**, **CLICK AND BROWSER ON**. Counters: **DROPOUTS**, **MAX**, **LATE**, **MIDI LOST**, **INVALID** and **TINY**. Stored in `~/Library/Application Support/Symbiosis/audio.json`.

- Up to 64 inputs and outputs; **OUT** sends a track to a chosen output pair. **IN** chooses an input per track.
- **Studio Consoles (⌥⌘I):** join up to eight Core Audio inputs (256 channels total) with saved presets and **Alignment** for inter-device latency. WING Rack and TASCAM Model 24 are supported with remote control and USB routing. See [Docs/INTERFACES.md](Docs/INTERFACES.md) and [Docs/CONSOLES.md](Docs/CONSOLES.md).
- A device you unplug falls back to the Mac output. Songs keep their rate; **PLAY IT AT** converts.
- Audio is not heard from preamps, phantom power or an interface's mixer. No large interface has been tried yet.

## Synths and instruments

The **Instruments** shelf in the browser. Most are patches of rack modules, so every cable can be changed (**CABLES**). Each has eight voice cards; **CARDS** and **KEEP** say which voice takes a new key and which keys keep sounding when all are busy.

| Instrument | What it is |
| --- | --- |
| **Vela 08 (SH-101)** | Circuit model of the Roland SH-101 (CEM3340, IR3109, BA662). **AGE** sets how far the parts have drifted |
| **Coral Reef** | 61-key divide-down polysynth after the Korg PS series, with a voice for every key and tuning and peak options |
| **Delphi** | Two oscillators per voice with Poly-Mod, after the Prophet-5 |
| **Kestrel** | One voice after the Pro-One; overlapping notes slide |
| **Bison** | Minimoog-style: three oscillators, ladder, one voice |
| **Mammoth** | Deep bass after the Taurus pedals |
| **Thunderhead** | Brass and strings after the Memorymoog |
| **Redwood** | Wide pads after the OB-6 and SEM |
| **Four Winds** | Vector synth: four wavetables at the corners of a square |
| **Banyan** | Matrix synth after the Xpander |
| **Condor** | Two layers after the CS-80 |
| **Kelp Forest** | West Coast synth: complex oscillator through a low-pass gate |
| **Bluebell** | Electric piano with a struck tine and a magnet |
| **Ivory Gull** | Piano: three strings under one felt hammer |
| **Nightjar, Loon, Trumpeter** | Bowed strings, a woodwind and brass ([physical models](#physical-models)) |
| **Red Fox** | Acid bass with sliding notes |
| **Luna Moth** | Evolving pad from two Chameleons |
| **Ant Colony, Marsh Frogs** | Sequences and melodies that wake on each key |
| **Vostok, Mimas, Umbriel** | Howling lead, dirty bass, and a choir of undertones |
| **Voices** | A patch of single modules for each oscillator |
| **Hornbill, Stork, Fjord, Monsoon, Tidepool, Baobab, Firefly, Lantern** | Eight more polysynths (see below) |
| **Cabinets** | Six patchable instruments after an ARP 2600 and Moog-style banks |
| **Celestial** | Twelve playable analog patches, from basses to organs and bells |
| **Grain** | Granular instrument with drums and your own sounds |
| **Wolf 16** | 16-bit sampler; see [Drums](#drums) |
| **Homing Pigeon** | A hardware synth as a track, with notes out and sound back ([below](#instruments-outside-the-computer)) |
| **MegaParsec** | Eight-slot hybrid synth: six oscillator engines, Karplus-Strong and Modal Brigade resonators, 30 LFOs, 62 routes, arpeggiator and `Excite` audio input |



### Eight more polysynths

Each is a patch after a design from [the polysynth notes](poly/polymodel.md). Tested, not yet played by ear.

- **Hornbill:** two oscillators that sync and modulate each other.
- **Stork:** two clocked oscillators, brighter with harder playing.
- **Fjord:** a band filter and a low pass with multiplied oscillators.
- **Monsoon:** sync, ring modulation and a filter that dives open.
- **Tidepool:** organ, strings and brass from one divider.
- **Baobab:** one voice with four oscillators.
- **Firefly:** wavetables bent by an envelope.
- **Lantern:** partials added one at a time.

## Drums

- **DRUM CANYON:** the drum rack. [Canyon48.symbiosis](Docs/Canyon48.symbiosis) is a playable kit with 40 sounds and eight free slots. Three banks (**A**, **B**, **C**) cover pads 1 to 48. Each pad holds a drum synth or your sample, with its own level, pan, choke and mixer. Pattern editing in **HITS** with **VELOCITY**, **CHANCE**, **REPEATS**, **LATE**, **LENGTH**, **OFFSET**, **CYCLE** and **GROUP**. **DRUMS TO NOTES** makes the drum part editable in the tracker and piano roll. **Chop** a recording into 2 to 48 slices with **EQUAL** or **ATTACKS**. Guide: [Docs/DRUM_CANYON.md](Docs/DRUM_CANYON.md).
- **Drum synths:** Dust Kick, Snare and Hat; Pulsar Kick and Snare; Drumskin; Vampyre; Mutant Snare and Dark Wizard; Monster Clap, Hat; Butterfly Snare, FM and FX; TON 618 and Neutron Death; Tree of Life; Water Temple and Stone Temple; Butterfly Nest (28 drums, chosen by **MODEL**); and physical models Bullfrog, Comet and Pine Cone. Fifteen are ports of plug-ins by the same author.
- **Wolf 16:** a 16-bit sampler with eight original sounds, fifteen Grain drums and your own samples. Eleven sampler models (Console 4, Clean 16, Home 8, Beat 12, Rack 12, Early 8, Studio 16, Punch 12, Pocket 8, Variable, Snap 8). Loops, velocity layers (`Piano C3 v2.wav`), and up to 128 sounds. Keeps its pitch on pads.
- **Drum circuits:** eleven drums after classic machines, in housings of their decade, with **SKIN** to change the housing:
  - Hammerhead K24 (kicks), Cowbird K25 (cowbell, rim, snare), Razorbill K26 (metal, wood, lasers), Hailstone K27 (eighties tom), Starfall K28 (disco toms), Taiga K29 (dark drum), Gale K30 (wind), Cinder K31 (choked tube), Boar K35 (six oscillators), Mantis K32 (FM chip kits), Locust K33 (FM hats), Coyote K34 (skin or bar).
  - All share **Notes**, **Gate**, **Velo** and **Pitch** jacks.
- **Millipede:** eight-row, sixteen-step drum sequencer for the rack, with patterns A to D and **CHAIN**. **Barnyard** is Millipede with eight drums behind one panel.

### Physical models

Three instruments and effects work out how a thing moves, not from a recording: **Gossamer** (a string with up to three strings on a bridge, bowed or struck), **Bulrush** (a reed or lip-driven pipe), **Bullfrog** (a round skin), **Comet** (thin metal with 64 tones) and **Pine Cone** (shaken beads). **Driftwood** (a struck or bowed bar, tine, reed, plate or string) and **Chameleon** (eighteen engines behind three knobs) are in the rack. [Docs/physical_modeling.md](Docs/physical_modeling.md) has the maths.

### Celestial and Cabinets

- **Celestial** (open **Instruments → Celestial**, or search `celestial`): Io, Titan, Triton, Mercury, Saturn, Neptune, Europa, Vega, Kepler-16b, Oberon, Helix and Andromeda. The first four play one note at a time.
- **Cabinets** (open [Cabinets.symbiosis](Docs/Cabinets.symbiosis)): Enceladus, Miranda, Nereid, Pleiades, Rigel and Hyperion. The first three follow the ARP 2600. The others use a bank of 921 oscillators after Moog modular systems.
- Both use the rack's modules, and anything can be reused: **Trident**, **Geyser**, **Spillway** and **Headwaters** are in the modules shelf.

### Instruments outside the computer

**Homing Pigeon** (in the browser) makes a hardware synth a track's instrument. Notes go out on a MIDI channel, and the sound comes back through an audio input (**RETURN**). It compensates for the round-trip latency with **DELAY MS**. **PROGRAM** and **BANK** select sounds. Pitch bend, mod wheel, pedals, aftertouch and MPE go along. An export renders faster than a synth plays, so use **WHAT: Live**.

## Effects

The browser's **Audio effects** shelf has over 100 effects. The most used:

| Group | Effects |
| --- | --- |
| **EQ** | Eight Peaks (8-band, **MODEL** for old equalizers), Three Rivers (3-band), Passive EQ (passive network), Causeway (fixed 914-style bands), Filter Cube (eight filters on a cube), Tuned Bands (sixteen tuned bands), Moon Tide (moving filter), Compass (level and width) |
| **Dynamics** | Boa (compressor, expander, side chain), Vintage Comp (five compressor types), Dual Compressor (two compressors), Five-Band Comp (five bands), Spectral Comp (spectral), Drawn Ducker (drawn ducking), River Stone (peak smoother), Drawbridge (gate), Firmament (look-ahead limiter), Chimera (3-band), Stampede (drum punch), Kingfisher (microdynamics), Timberline (clipper), Bedrock (bass management), Tidemark (LUFS meter) |
| **Star compressors** | X_01 to X_14: Procyon, Sirius, Polaris, Regulus, Scorpius, Altair, Spica, Algol, Capella, Canopus, Deneb, Arcturus, Perseids (drum compressor) and Almanac (instrument compressor). Maths in [Docs/compressors.md](Docs/compressors.md) |
| **Channel and tone** | Confluence (console), Glowworm (preamp, 13 circuits), Lodestone (tape), Transient, Color (tubes and iron), Hearth (saturation) |
| **Drive and amps** | Rust Dragon (overdrive, fuzz), Fuzz Pedals (six pedals), Tube Amp (amplifier), Mic Cabinet (speaker cabinet), Twin Buttes (two guitar heads), Two Whales (two bass heads), Wildfire (3-band drive) |
| **Lo-fi and bits** | Crusher, Bit Logic (bit logic), Garnet (wave grinder), Dust Devil, Fiddlehead (wave folder), Moonflower (low-pass gate) |
| **Modulation** | Murmuration, BBD chorus, Tall Grass and Jet Stream (chorus and flanger), Jetstream, Quicksilver (phaser), Weathervane (pan and tremolo), Maple Seed (turning speaker), Drawn Steps (drawn steps), Passing Star (frequency shift) |
| **Delays** | Lost Valley, Twin delay, Pollen (grain echo), Echo Canyon (tape head), Cricket (multitap), Mockingbird (pitch echo), Wolf 16 echo |
| **Reverbs** | Sunken Temple (freezable), Great Basin, Cistern, Frozen Lake (metal plate), Hot Spring, Spectral Freeze (spectral freeze), Fossil (convolution), Crystal Caves (14 rooms), Wolf 16 reverb |
| **Stutter and time** | Rattlesnake, DICE (modular stutter), Memory Scramble, Time Bender (time bender) |
| **Pitch and resonance** | North Tuner (chromatic tuner, with CV outputs), Starling (sound to notes), Wind Harp, Cobweb, Sarcophagus |
| **Spectral and space** | Spectral Freeze, Amethyst, Sapphire (around the head), Opal, Garnet |
| **Voice** | Ventriloquist (vocoder), Magpie (vintage vocoder), Howler Monkey (talk box), Nightingale (voice tuning), Dawn Chorus (harmony singers), Kelpie (voice disguise), Still Water (voice care), Foghorn (telephone and radio) |
| **Whole chains** | Box Elder (drum chain), Z1 chain |

Notes on the more involved ones:

- **Amps:** Twin Buttes and Two Whales hold two heads each, in **Mono**, **Stereo** or **Left/right** mode, with **SPLIT HZ** to give lows and highs to different heads. Guitar heads: Prairie, Wheatfield, Salt Flat, Chalk Cliff, Slate, Granite, Lighthouse, Lava Field, Ice Shelf. Bass: Old Harbor, Deep Trench, Peat Bog, Sequoia, Long Canyon, Steel Pier. Parts can be swapped (**PREAMP**, **TONE**, **POWER**, **TUBES**, **SUPPLY**, **CAB**, **MIC**). The circuits are solved in volts and amperes, at four times the sample rate.
- **Pedals:** Fuzz Pedals has six circuits; Tube Amp is a tone network with output tubes and sag; Mic Cabinet is a speaker and microphone you can move. Put them in that order.
- **Reverbs:** Great Basin is sixteen feedback delays with per-band decay. Cistern is a Dattorro-style tank in early digital word lengths. Frozen Lake builds 512 to 2048 metal sheet modes. Fossil convolves up to six seconds of your own sound file.
- **Compressors:** the mathematics is in [Docs/compressors.md](Docs/compressors.md). The stars and Vintage Comp models are built from published equations and figures. None is measured from hardware.
- **Echoes:** Echo Canyon bends its echoes with the tape motor. Cricket has up to 32 taps in a pattern, with a **SEED**.
- **DICE:** a modular stutter that throws repeats with its own grid, steps and five dice. **Rattlesnake** is the simple version.
- **Vocoders and voice:** see [Docs/vocoder.md](Docs/vocoder.md) for Magpie and Howler Monkey. Nobody has yet listened by ear.

Cost notes (one core, Apple Silicon): Cistern 0.3 %, Great Basin 0.7 %, Hot Spring 1 %, Frozen Lake 0.6–2 %, Fossil 1–8 % by length. A Fuzz Pedals pedal takes 1–5 %, Tube Amp about 2 %. Watershed and River Stone wait for 2048 frames (43 ms at 48 kHz) before they start.

## Motion

Eight MIDI sequencers and 40 modules for moving sounds, in the browser under **motion**:

- **MIDI effects:** Gravity Seq, Markov Seq, Memory Seq, Euclid Seq, Orbit Seq, Phase Seq, Cell Seq, Phrase Seq.
- **Motion generators:** Universal LFO, Curve Lab, Wave Morph, Phase Bank, Random Walk, Function Generator, Rhythm Shaper, Harmonic LFO.
- **Nature:** Motion Field (particle physics), Gravity, Orbit, Pendulum, Swarm, Springs, Wind, Ripple.
- **Chaos:** Attractor, Logistic, Fractal, Cellular, Reaction, Hénon, Topology, Chaos Network.
- **Life:** Evolution, Forest, Colony, Mycelium, Predator, Migration, Growth, Emergence.
- **Processors:** Motion Vector Mixer, Quantizer, Slew, Comparator, Math Lab, Audio Analysis, State Grid, Mod Matrix.

**Capture to Clip** writes a running sequencer or device into an empty clip, up to 16 beats. Example: [Field.symbiosis](Docs/Field.symbiosis).

## Macros and presets

- **Macros:** eight knobs, each turning any number of controls anywhere in the song. **+ LINK** adds a link. **LINKS** sets the start and end value of each link, including reversed. **CV 1–8** let LFOs and envelopes move macros. Up to 512 links.
- **Presets:** the arrow in each device's head. Your own presets go to `Music/Symbiosis/Presets`; plug-in presets come from Audio Units and VST3, and `.aupreset` and `.vstpreset` files are read from `Library/Audio/Presets`.
- **Device chains:** **CHAIN** saves a track's devices, cables, macros, pads, samples and zones as a `.symbiosis-chain`. **ADD** opens it on a new track. Clips, mixer settings and connections to other tracks stay in the original song.

## The rack and modules

**Tab** turns the song into modules and cables. Tracks, voices, effects and the mixer are all there, and changes made here show in the grid.

- Drag from jack to jack. One cable carries up to eight voices. Pitch is in octaves with 0 at middle C; gates run from 0 to 1.
- **CV on controls:** drag a yellow CV output (LFO, envelope, sequencer, CV In) onto a highlighted control. **DEPTH** sets the amount (negative reverses). Walkthrough: [Docs/CV.md](Docs/CV.md). Example: [CV Modulation](Docs/CV%20Modulation.symbiosis).
- **Premade modules:** 17 modules behind one panel, on the shelf. **OPEN** shows the modules inside; **MAKE A MODULE** folds your own selection (up to 48 modules). Examples: Swift, Murmuration, Cuttlefish, Woodpecker, Foxfire, Will-o'-Wisp, Twin Falls, Tide Pool, Grotto, Dragonet, Skein, Crosswind, Ferry, Sandpiper, Weathervane, Barnyard, Heron.

Main module families:

| Family | Modules |
| --- | --- |
| Oscillators | Analog, FM, 3D, Wavetable, Terrain, Granular, String (GLIESE_710); Katydid (pulsar); Aspen Grove (64-partial additive); Opal and Ruby (scanned and stochastic); Lyrebird, Taproot (complex and subharmonic); Chip osc (nine sound chips); Arcade FM osc (nine FM chips); Chameleon (eighteen engines); Driftwood; Gossamer and Bulrush (physical) |
| Filters | GLIESE_710 filter (31 models); Z1 filter (20 more); Dragonfly (six outputs); Twin Tied Filter (two tied filters); Icicle, Resin, Mangrove, Toad, Walrus, Shale, Lamprey, Rainfall, Butte (new in Docs/NEW_VOICES_AND_FILTERS.md) |
| Vintage circuits | Castor 43, Pollux 44, Mira 45, Hydra 41–42, Lyra 46, Ion 47, Rhea 48, Zorya F51 and others, with the SSM2040, CEM3340, CEM3394, IR3109, Korg35 and Moog 904 analog parts. Documented in [Docs/MODULE_IDEAS.md](Docs/MODULE_IDEAS.md) and the rack file |
| Envelopes and LFOs | ADSR and LFO (36 shapes); Swoop, Phase and RC envelopes |
| Sequencers and logic | Orb Weaver, Cicada, Stepping Stones, Beaver, Estuary, Whirlpool, Braided River, Beehive, Centipede, Switchback, Crossroads, Burst Gate, Melody Walker, Quad Phase LFO, Drawn Steps |
| Mixers and voices | Tributary (four sounds), River Delta (eight voices apart), Confluence (eight voices on one cable), Vector mixer and Vector path (Four Winds) |
| Scope and helpers | Dual Scope (scope), Coin Gate (gate split), Volt Recorder (voltage recorder, 32 beats), Clock Multiplier (clock multiplier) |
| I/O | Clips, Voices, Audio in, Audio out (straight to a pair of outputs), CV In, CV Out |

**Faceplates:** **FACEPLATES** above the rack shows every module as a tall panel between rails, with outputs at the foot.

**Four modules to reuse:** Trident (three-oscillator controller), Geyser (cycling envelope), Spillway (saturating mixer) and Headwaters (dual VCA).

## Pure Data, Proteins and plug-ins

### Pure Data

[Pure Data](https://puredata.info) patches run as devices. Pd 0.57-1 is built in, unmodified, so nobody needs to install it to hear a song.

- **Load:** drop a `.pd` file on a track, or pick from **Plug-ins > Pure Data**. Three patches ship: Sea Anemone (synth), Blowhole (echo in time), Fiddler Crab (plays notes by itself). Empty Shell and Rock Pool are blank starts.
- **Knobs:** sliders, numbers, toggles, buttons and choices become knobs, with automation, macros and snapshots.
- **EDIT** opens the **patch editor** inside Symbiosis. **IN PD** opens the patch in Pd instead; each save reloads it while the song plays.
- **ASKS** means the patch wants to read or write files or use the network. **ALLOW** grants it until Symbiosis closes.
- The song keeps the patch and any sounds it uses.
- Limits: no externals, arrays cannot be drawn in the editor, and colours and fonts cannot be changed. Pd runs on macOS and Linux; the tablet, Windows and plug-ins do not run it. Guide: [Docs/PURE_DATA.md](Docs/PURE_DATA.md).

### Proteins: devices you build

A **Protein** is a device you build in **LAB** (**⌘7**) from blocks or text. The patch and the text are the same thing. Four types: **Oscillator**, **Filter**, **Effect** and **Modulator**. Start from one of 32 examples or an empty one.

```
protein effect Canyon Wren
knob time 20 to 1500 at 380 log
knob back 0 to 0.95 at 0.5

# What comes back goes around through a filter
sum = in + prev(tail) * back
late = delay(sum, slew(time, 80))
tail = tanh(low1(late, 3000))
out = mix(in, tail, 0.35)
```

- Up to eight knobs and 120 lines. `prev(name)` makes feedback. Blocks include `lowgate`, `ring`, `tubes`, `howl`, `logic`, `bridge`, `riff` and `steps`.
- A broken Protein falls silent (or passes sound, for a filter or effect). Its box turns red, and **WAKE** restarts it. Other devices keep playing.
- **SAVE** writes it to `Music/Symbiosis/Proteins`. More in [src/protein](src/protein).

### Plug-ins

The **Plug-ins** folder lists installed Audio Units, CLAP and VST3 plug-ins by maker. Each CLAP and VST3 bundle is scanned in its own process, and results are kept in `plugins.json`.

- **WINDOW** opens the plug-in's own window. **Knobs** map up to 32 parameters. **CV 1** and **CV 2** move the first two; **Side** is a side chain.
- **JACKS** opens the **patch bay**: any parameter can get a knob or a jack (IN), and meters can drive other modules (OUT). Four snapshots store and recall state.
- Missing plug-ins keep their data, so the song still saves.
- **Isolated playback** (experimental): run each plug-in in its own process (**PLUG-INS APART** on the AUDIO tab). **SYMBIOSIS_ISOLATE_EXPORT=1** does the same for exports.
- **Symbiosis as plug-ins** in other programs: 234 devices in total across the plug-in build (instruments and effects, including the Cabinets patches), as VST3, Audio Unit and CLAP. The window, knobs, samples, tempo sync, side chain and MTS-ESP all work. Tested with pluginval and clap-validator. Signed only for the computer that built them.
- **Akai MPC:** `zig build mpc` builds the devices for standalone MPCs. Guide: [Docs/MPC.md](Docs/MPC.md).

## Hardware, MIDI and audio interfaces

### MIDI devices

**MIDI** in the lower part lists devices and what each one does for each direction:

| | From a device | To a device |
| --- | --- | --- |
| **NOTES** | Its keys, wheels and pedals play the tracks | It plays what the MIDI tracks play |
| **SYNC**, **CLOCK** | The song follows its clock | It follows the song |
| **MAP**, **LIGHTS** | Its knobs and keys control the screen | Its lamps and motor faders show the state |

- **LATER BY** delays a device by up to 300 ms, or sends earlier by up to 50 ms.
- Track channels: the first MIDI track uses 1 to 3, the next 4 to 6, and so on. Drums use channel 10.
- **Several players:** each MIDI track says who plays it (**FROM**, **CHANNEL**, **PLAYS**). The open track hears what no other track claims.
- **MPE:** **MPE LOW** or **MPE HIGH** in the track input. Pitch, pressure, timbre, slide and release per note, up to 4,096 points. Needs a compatible receiver.
- **MIDI Control:** eight knobs send CC, 14-bit CC, NRPN or SysEx. **ARM** sends the values. SysEx uses templates from your instrument's implementation chart.

### Map mode

**MAP** (⌘M) makes any control on the screen a target. Click something, then move a knob, fader, wheel or key. The project keeps the map. Options: **MIN** and **MAX**, **KNOB**, **ENDLESS**, **SWITCH** or **HOLD**, and **PRESSURE** on a key. **TAKEOVER** handles knobs that are out of place (**JUMP**, **PICK UP**, **SCALE**). 14-bit controllers and NRPN work.

### Grids, mixers and the surface workshop

Plug in a Launchpad, APC, Push, a Mackie Control mixer or similar, and it shows the song. Known devices include Novation Launchpad and Launch Control, Akai APC and Fire, Ableton Push, Pioneer DDJ-FLX4 and DDJ-400 (**DJ controllers**), Mackie Control and X-Touch, FaderPort 8, nanoKONTROL2, Midi Fighter, Twister, MiniLab 3, and any drum pads.

Pad pages: **Clips**, **Keys**, **Steps**, **Mixer**. **SURFACES** opens the workshop to build your own from text (`Music/Symbiosis/Surfaces`). Guide: [Docs/CONTROL.md](Docs/CONTROL.md).

### Ableton Link

**MIDI → ABLETON LINK.** Joins other Link apps on the local network. Sets tempo for everyone (**BPM**, **TAP**). **SYNC START/STOP** shares transport controls. Link shares timing only; audio and clips stay local.

### Nearby, tablets and phones

- **NEARBY** finds Bluetooth instruments and controllers (**SEARCH**, **CONNECT**), and does the same over Ethernet or Wi-Fi (**NETWORK**). **LEAD** sends this song's clock to others; **FOLLOW** follows it. Up to eight controllers at a time. Nothing on the network is encrypted. See [Docs/NEARBY.md](Docs/NEARBY.md).
- **Tablets (iPad, iPhone, Android):** an instrument with a rack and song of its own. Tap your computer's name to control its song (transport, scenes, mixer, knobs, keys). Over Wi-Fi or USB. Build guide: [Docs/TABLETS.md](Docs/TABLETS.md).

### Timing and interfaces

- **EXT** follows another device's MIDI clock. **CLOCK** sends the song's clock. **TAP** sets tempo.
- **Audio interfaces** are covered in [Mixing](#audio-interfaces).

### CV in and out

- **CV In:** pitch, gate, modulation and envelope from a hardware sequencer, through an interface input in DC coupling. Start with [CV In Practice](Docs/CV%20In%20Practice.symbiosis). Set **INPUT**, **FULL V** and **ZERO mV** on the CV In module. Enable it under **AUDIO → CV → IN + TUNE**.
- **CV Out:** eight DC-coupled buses (A to H) for pitch, gate, modulation, clock, run or reset from a dedicated interface. Enter measured millivolts and limits, then arm the buses. **CV ALL OFF** disarms them. Start with [CV Practice](Docs/CV%20Practice.symbiosis). Read [Docs/CV.md](Docs/CV.md) before connecting hardware.
- **Oscillator tuning:** **AUDIO → CV → IN + TUNE** measures a 1 V/octave oscillator and saves a correction per output.

### Hardware projects

- **FM-1 Pulsar 8** (`fm1-core`, `fm1-kit`) and **FM-1 Studio** (⌥⌘9): a hardware-paired FM engine and companion surface. See [Docs/HARDWARE_TOOLS.md](Docs/HARDWARE_TOOLS.md).
- **Tracker+ sample instruments** and patterns: same guide.
- **Standalone DIY chips and boxes:** [Docs/HARDWARE.md](Docs/HARDWARE.md). The window needs 2000×1280 today, and the audio runs on one thread.

## Export, exchange and versions

### Export

**EXPORT** in the lower part (or **⇧⌘R**). It runs on a copy of the project, as fast as the computer can, so you can keep working.

| Option | Choices |
| --- | --- |
| **WHAT** | Timeline, its loop, what plays now, scenes, the open clip, or **Live** |
| **BARS**, **TAIL** | Length; a tail of seconds or **Till quiet** (up to 20 s) |
| **FILES** | Master, stems or both. Stems: per group or track, or by role (voice, drums, bass, rest) |
| **FORMAT** | WAV and AIFF at 16, 24 or 32 bits; FLAC and ALAC at 16 or 24; AAC up to 48 kHz. Rates 44.1 to 96 kHz |
| **LEVEL** | Peak at 0, −1, −3 or −6 dB, or loudness at −9, −14, −16 or −23 LUFS |
| **DITHER**, **FADE IN**, **FADE OUT**, **TAGS** | Extras; tags write the title, tempo and markers |

**Live** records what you play and launch, from the next bar. **Stems** are what groups and tracks send to the master. Files are named like `Song 01 Bass - Riff.wav`, and nothing is overwritten.

### DAWproject exchange

**File → Import DAWproject…** (or drop the file in the window) reads the tracks, clips, notes, audio and warnings, then opens a new song. **Export DAWproject…** packages the grid, timeline, mix and audio. Freeze a track first if the sound must match exactly. [Exchange Check](Docs/Exchange%20Check.dawproject) is a test song. Guide: [Docs/DAWPROJECT.md](Docs/DAWPROJECT.md).

### Versions and recovery

- **VERSIONS** (⌘5) lists the song's earlier states. White ones are automatic (five minutes after a change), **Saved** ones are from saves, and yellow ones are named with **KEEP**. **LOOK** shows a version. **RESTORE** makes it the song.
- **ONE EVERY** and **THAT MANY STAY** set how many are kept. Named ones stay until **TRASH**.
- Versions are copies in `Song Versions` next to the song (or `~/Music/Symbiosis/Untitled Versions` for unsaved songs).
- **After a crash:** Symbiosis writes the last state every 30 seconds at most and offers to restore it at the next start. **Open without Plug-ins** starts a song whose plug-in caused a crash.
- **UNDO STEPS** (⌥⌘Z) lists every change since the song opened.

## Command line, internals and limits

### Command line

`Symbiosis` means `zig-out/Symbiosis.app/Contents/MacOS/Symbiosis`, or `zig build run --`.

| Command | What it does |
| --- | --- |
| `Symbiosis song.symbiosis` | Opens a project |
| `Symbiosis dawproject import source.dawproject copy.symbiosis` | Imports a DAWproject. Omit the destination to preview |
| `Symbiosis dawproject export song.symbiosis copy.dawproject` | Writes an exchange copy |
| `Symbiosis render out.wav 8 song.symbiosis` | Renders eight bars. The name picks WAV, AIFF, FLAC or M4A. `house 42` plays the sequencer |
| `Symbiosis render out.flac song.symbiosis what=timeline files=both` | Exports with the window's choices. `Symbiosis help` lists them |
| `Symbiosis picture out.bmp 6 rack devices 1360x820` | Draws a window at a beat without opening it (rack, lab, grid, timeline, set-list, clip, notes, canyon, tracker, score, automation, chords, lyrics, mix, midi, cv, export, versions, skins) |
| `Symbiosis save song.symbiosis` | Writes the song the window opens with |
| `Symbiosis modules` | Lists all modules with their jacks and settings |
| `Symbiosis scan PLUG-IN` | Reports what a CLAP or VST3 bundle contains |
| `Symbiosis device` | Lists audio devices and runs the output without sound |

Tests: `zig build test-app -- recording` runs tests with a matching name. Other sets: `test-synth`, `test-fx`, `test-analog`, `test-midi`, `test-theory`, `test-words`, `test-watershed`, `test-starling`, `test-protein`, `test-plug`, `test-drivers`. `zig build test-app -- Link` runs the Link checks with a simulated peer.

### How it works

| Folder | Contents |
| --- | --- |
| [src/rack](src/rack) | Signals, modules, tracks, the patch and its compiled plan, plug-ins, the audio-thread engine |
| [src/synth](src/synth), [src/analog](src/analog) | Oscillators, filters, envelopes (from GLIESE_710, Spectre-Filter and Z1); circuit models |
| [src/fx](src/fx), [src/midi](src/midi), [src/drums](src/drums) | Effects, MIDI effects, drum synths |
| [src/motion](src/motion), [src/chrono](src/chrono) | Modulation, physics, chaos, sequencer patterns |
| [src/theory](src/theory), [src/words](src/words) | Chords, scores, MIDI and MusicXML; syllables, rhymes, lyrics |
| [src/watershed](src/watershed), [src/starling](src/starling) | Stem separation; notes from sound |
| [src/protein](src/protein), [src/plug](src/plug) | Proteins; devices as plug-ins |
| [src/drivers](src/drivers), [src/performance](src/performance) | WASAPI, ALSA, JACK, MIDI, touch; hardware actions |
| [src/app](src/app) | Project files, versions, recording, automation, export, undo, audio and MIDI devices, the window |

Key design points:

- **Edits never stop playback.** Each cable change compiles a new plan, and the audio thread switches at the next block.
- **Feedback works.** Modules run 64 frames at a time; loops run one frame at a time.
- **The timeline is a list.** Each edit makes a new list of what plays where, and the audio thread switches to it.
- **Late sounds are compensated.** Limiters and look-ahead plug-ins make everything else wait, so recordings and exports stay in time.
- **The audio thread never waits, allocates or frees.**
- **Exports** render a copy in 32-bit floats first, then write the files you chose.
- **Graphics** on Apple silicon are drawn by Metal. [Docs/GPU.md](Docs/GPU.md).
- **Tests check against originals:** [GLIESE_710 outputs](tests/gliese-710.txt) for 374 settings, [drum synths](tests/drums.txt) (91), [Butterfly Nest](tests/nest.txt) (84), [Spectre-Filter](tests/spectre.txt), [Z1](tests/z1.txt) (356) and [Z1 effects](tests/z1-chain.txt) (48), and [Crystal Caves, Box Elder and Wolf 16](tests/wolf.txt). The loudness meter is checked against EBU Tech 3341 and 3342.

### What differs from the originals

- **GLIESE_710's filter** does not whistle at low resonance. The ladder's gain is taken out of its loop, so it only whistles above 90 %.
- **GLIESE_710's string** is in tune. The original was 4 to 60 cents flat.
- **Crystal Caves** has neither the Custom IR model nor the original's presets.
- **Wolf 16** is a multi-voice sampler. The original is one voice.
- **Z1's** SEM and Formant filters differ at high cutoffs.
- **Pole-mix VCF** uses ideal tap amounts, not Xpander resistor values.

### Limits

- **Platform:** the full editor is macOS only. Windows is playback only. Linux adds live input, recording, MIDI and a performance screen. Physical hardware tests are still pending. Windows and Linux players read WAV, AIFF and FLAC and omit plug-ins.
- **Recall:** 60 seconds of sound per track; all tracks share 256 MB.
- **Graphics:** plug-in windows in other programs are painted by the main processor. To turn Metal painting off: `defaults write com.deastrobooking.symbiosis PlainDrawing -bool YES`.
- **Control surfaces, Nearby, tablets and game controllers:** tested with software-made devices and simulators. Nothing has been run on a real Bluetooth instrument, a second computer, or an iPad or Android device yet. One game controller at a time.
- **Automatic warping:** tested on 408 loops with tempo in their names: 263 right, 32 at half or double speed, 22 wrong, 91 unsure. Whole band recordings were not included.
- **Watershed:** measured with electronic music made in Symbiosis, not with singers or bands. A deep kick partly ends up in the bass. It separates one clip at a time. Its network is not part of Symbiosis; see the licence below.
- **Starling:** measured on macOS sampled instruments with known notes. Weak on ringing instruments under MELODY (use CHORDS), slow-swelling chords and hats hidden under kicks.
- **Tracker:** no slides, arpeggios or other pattern commands.
- **Score:** one meter per clip; no pages, printing or tablature. Compressed `.mxl` files must be unpacked first.
- **Chords** run for the whole song. Proposals follow common harmony rules.
- **Lyrics:** English only in full. Nothing sings the words.
- **Automation:** up to 64 knobs and 4,096 points per clip. Solo, device switches and latency cannot be automated.
- **Plug-ins:** a crash can still close Symbiosis unless isolation is on. VST2 is not supported. Tunings reach plug-ins on macOS only.
- **Pure Data:** no externals; see [Pure Data](#pure-data).
- **Audio interfaces:** tested with built-in and software outputs, not large interfaces.
- **Export:** does not hear audio inputs or instruments outside the computer. Only **Live** records inputs.
- **Proteins:** up to 8 knobs and 120 lines, one output, no note generation, no samples, no panel of their own.
- **Physical models and vintage circuits:** built from published equations and figures. None is measured from a device. Vocoders, voice effects and the polysynths have not been judged by ear.
- **MIDI tracks** cannot choose which device gets their notes; every device with **NOTES** receives all of them.
- **MPE** needs a receiver that understands it.
- **Effects** work on all voices together, not each alone. Zones have hard edges.
- **Clips and devices** outside the grid cannot be frozen: decks, and tracks that play instruments outside the computer.
- **Watershed** runs on macOS 15 or later and needs [SubRoFormer](https://huggingface.co/archimickey/SubRoformer) (about 220 MB), fetched by `tools/watershed.sh`.

## Complete device catalog

Every device in the app, grouped by what it does. Each row is one device. Devices with a patch, a preset or a bundled example are listed by the name the app shows.

### Sequencing and MIDI devices

# MIDI effects, sequencers and note tools

#### Tracks

| Device | What it does | Key controls |
| --- | --- | --- |
| MIDI track | Holds MIDI clips and sends their notes to the instrument or devices after it. | IN (notes), OUT (All, Melody, Bass, Chords, Drums), MONITOR (Off, On, Auto) |
| Audio track | Plays recorded or imported audio clips, and records from an input when armed. | IN (audio), OUT (audio), MONITOR (Off, On, Auto), FROM (input choice) |

#### Note tools

Each of these takes notes in and sends notes out to the lanes Melody, Bass, Chords and Drums.

| Device | What it does | Key controls |
| --- | --- | --- |
| Ibex N01, Arpeggiator | Turns held chords into a rhythmic line that moves through the notes in a chosen order. | STYLE, RATE, OCTAVES, GATE |
| Orion N02, Chords | Adds stacked chord notes above or below each incoming note, using a chord type you pick. | TYPE, SHIFT 1 to 5, STRUM MS, INVERT |
| Sheepdog N03, Scale | Snaps incoming notes into a chosen key and scale, moving wrong notes to the nearest, up, down or silence. | KEY, SCALE, OTHERS, TRANSPOSE |
| Updraft N04, Transpose | Shifts notes up or down by semitones and keeps them inside a chosen pitch range. | SHIFT, LOWEST, HIGHEST, OUTSIDE |
| Bear Paw N05, Velocity | Reshapes note loudness: boosts or softens it, limits its range, and adds random variation. | DRIVE, LOWEST, HIGHEST, RANDOM |
| Tumble N06, Random pitch | Randomly moves some notes by an interval, up, down or both ways, at a chosen chance. | CHANCE, INTERVAL, CHOICES, SIGN |
| Wishbone N07, Chance | Lets only some notes through, on a set beat pattern and with a chosen probability. | CHANCE, EVERY, OFFSET, CHORDS |
| Hourglass N08, Note length | Sets how long each note lasts, either in milliseconds or locked to a musical division. | SYNC, LENGTH MS, GATE |
| Cuckoo N09, Note echo | Repeats each note as a fading echo, with time, pitch shift and repeat count you set. | SYNC or TIME MS, REPEATS, FEEDBACK, PITCH |
| Hailstorm N10, Ratchet | Splits a note into fast repeated hits across a span, with a ramp that makes them grow or fade. | HITS, SPAN, CHANCE, RAMP |
| Halo N11, Euclidean beat | Spreads a number of hits evenly over a number of steps to make a Euclidean rhythm. | PULSES, STEPS, ROTATE, RATE |
| Flyway N12, Follows the chords | Makes a melody or bass line follow the chords as they change, moving between chord notes. | PLAYS, CHANGE, WAY, VOICES |

#### Sequencers

These generate their own notes from a clock. Trigger, Pitch and Chance jacks let other modules drive them.

| Device | What it does | Key controls |
| --- | --- | --- |
| Gravity Seq, Bouncing notes | Drops balls that bounce and roll down a scale, so each landing makes a note. | BALLS, GRAVITY, BOUNCE, SCALE |
| Markov Seq, Weighted transitions | Writes melodies by choosing each next note from weighted habits: stay, step up, or leap. | STAY, UP, LEAP, SCALE |
| Memory Seq, Lockable mutations | Repeats a short looped phrase that slowly mutates, and lets you lock a phrase you like. | LENGTH, MUTATE, LOCK, SEED |
| Euclid Seq, Polymetric rhythms | Plays two Euclidean rhythms of different lengths at once, so they drift against each other. | LENGTH, HITS, SECOND, HITS B |
| Orbit Seq, Orbit crossings | Plays notes where two rotating loops with different ratios cross each other. | RATIO A, RATIO B, PHASE, SCALE |
| Phase Seq, Phase coincidences | Plays notes when two repeating patterns with different ratios line up in phase. | RATIO A, RATIO B, PHASE, SCALE |
| Cell Seq, Cellular notes | Grows a row of cells by a rule each step and plays the cells that are alive. | RULE, LENGTH, SCALE, ROOT |
| Phrase Seq, Harmonic phrases | Builds short phrases over chords, with rests and chord hits mixed in. | LENGTH, REST, CHORD, SCALE |

All sequencers share CLOCK (Off to 8/1), RATE HZ, SEED, SCALE, ROOT, LOW KEY, SPAN, CHANCE, GATE, VELOCITY and LANE.

#### Routing and control

| Device | What it does | Key controls |
| --- | --- | --- |
| Zones, Splits and layers | Splits the keyboard into four zones, A to D, each with its own range, velocity range and shift. | A LOW / A HIGH, A SOFT / A LOUD, A SHIFT, WHO PLAYS |
| Voices | Plays notes through up to eight voices, with glide and legato, and sends per-voice control signals out. | VOICES, GLIDE MS, LEGATO |
| Blend, Levels of four layers | Mixes four audio layers, A to D, with a level and pan for each. | A to D levels, A PAN, and the matching pan settings |
| MIDI Control, Hardware knobs | Maps eight hardware knobs to values you can send and automate. | KNOB 1 to 8 |
| Homing Pigeon, Synth outside | Sends the track's notes to an external hardware synth on a chosen MIDI channel and returns its audio. | CHANNEL (1 to 16, MPE), RETURN, BANK, PROGRAM |
| Plugin | Hosts an outside plug-in as a device, with its own knobs, mix, level and control signal jacks. | MIX, LEVEL, KNOB 1 to 32, CV 1 to 8 AMT |

### Oscillators and sound sources

# Oscillators and sound sources

#### Digital and synthesis oscillators

| Device | What it does | Key controls |
|---|---|---|
| Sol 01 osc (Analog) | Classic analog oscillator with unison, detune and optional models of vintage cores. | MODEL (Native, Hydra 41, Lyra 46, Mira 45, Castor 43), SHAPE, UNISON, DETUNE |
| Ion 02 osc (FM) | Ten-operator FM oscillator with selectable algorithms, feedback and a decaying index envelope. | ALGO (1–40), INDEX, FEEDBACK, RATIO 1–10 |
| Axis 03 osc (3D field) | Sound from a moving point through a chosen 3D field shape, with path and morph controls. | FIELD (18 shapes), PATH, MORPH, CHAOS |
| Prism 04 osc (Wavetable) | Wavetable oscillator with 15 built-in tables plus a user table, and warp modes including phase distortion. | TABLE, WARP, POSITION, UNISON |
| Atlas 05 osc (Terrain) | Oscillator that traces a path across a terrain, giving evolving timbres. | PATH, X / Y, DRIVE, MORPH |
| Aspen Grove 13 (Additive) | Additive oscillator that morphs between two spectra, with partial count and tilt. | FROM / INTO, PARTIALS, TILT, FORMANT |
| Lyrebird 14 (Complex) | Modulated wave shaper with a rate-based modulator, wave folder and sync. | MOD (Tracks/Free), RATIO, FOLD, SYNC |
| Taproot 15 (Subharmonic) | Oscillator that plays subharmonic divisions of its pitch, four levels deep. | DIV 1–4, LEVEL 1–4, WAVE, FORMANT |
| Katydid 11 (Pulsar) | Pulsar synthesis: short windowed bursts of a formant, with burst and rest counts. | WAVE, FORMANT, BURSTS, RESTS |
| Chameleon 20 (18 engines) | One oscillator slot with 18 selectable sound engines, from waves and FM to drums. | ENGINE, TIMBRE, MORPH, HARMON |

#### Granular, scanned and chaotic sources

| Device | What it does | Key controls |
|---|---|---|
| Dust 06 osc (Granular) | Granular oscillator that builds sound from many short grains with cloud, spray and body filters. | TRIGGER, POSITION, SIZE MS, DENSITY |
| Grain 24 (Granular synth) | Note-driven granular synth with built-in sources, rhythm loop, gate VCA and reverb. | SOURCE (7), SIZE, DENSITY, VOICES |
| Opal 22 (Scanned) | Physical scan of a vibrating body: a path moves across a string, ring or sheet. | BODY, PATH, BEGIN, PACE HZ |
| Ruby 23 (Stochastic) | Random-walk wave that draws a new shape each cycle from a chosen probability curve. | POINTS, CHANCE, WILD, ROOM |
| Tumbleweed 24 (Chaos) | Chaotic oscillator that wanders between ribbon or spring behaviours. | BODY (Ribbon / Spring), CHAOS, LOCK, EDGE |
| Lark 25 (Choir voice) | Vowel-based choir oscillator that sings through five vowels along a path. | VOWEL, VOICE, VIBRATO, PATH |
| Ammonite 26 (Early osc) | Early-style oscillator with five historic waveform models and a shape control. | MODEL (Diode sine, Ramp to pulse, Sweep, Overtone, 8-bit table), SHAPE |

#### Physical and struck sources

| Device | What it does | Key controls |
|---|---|---|
| Lyra 07 osc (String) | Plucked-string model with decay, brightness, stiffness and burst. | DECAY, BRIGHT, STIFF, PLUCK AT |
| Driftwood 17 (Struck and bowed) | Modelled struck or bowed bar, tine, tube, plate or bowl with mallet or bow. | BODY (8 types), WITH (Mallet / Bow), HARD, RING MS |
| Gossamer 18 (Modelled string) | Modelled string with finger, hammer or bow excitation and optional instrument body. | WITH, STRINGS (1–3), BODY, STIFF |
| Bulrush 19 (Blown pipe) | Modelled wind instrument: reed, lips or air jet, with breath and bore. | BLOWN, BORE, BREATH, BLARE |
| Kraz 54 osc (Buzzing gas tubes) | Gas-tube buzz from two tubes at divided pitches plus a master, with lock and haze. | DIVIDE 1–2, LEVEL 1–2, LOCK, HAZE |
| Protein osc 21 (Protein oscillator type) | Blank oscillator type for devices you build in the Pure Data lab, with eight knobs. | KNOB 1–8 |

#### Chips and arcade

| Device | What it does | Key controls |
|---|---|---|
| Bit 09 osc (Chip synth) | Console-style chip oscillator with pulse width, chords, volume shapes and pitch bends. | MODEL (Bit 01–09), WAVE, DUTY, CHORD |
| Arc 10 osc (Arcade FM) | Six-operator arcade FM voice with eight algorithms, envelopes per operator and feedback. | MODEL (Arc 01–06, Ion 07–09), ALGO, INDEX, FEEDBACK |

#### Vintage voltage-controlled oscillators

| Device | What it does | Key controls |
|---|---|---|
| Hydra 41 VCO (Fat transistor core) | Transistor VCO with a thick saw and sync modes, with PWM and age drift. | WAVE, ROUND, PWM AMT, SYNC |
| Hydra 42 VCO (Pure discrete core) | Discrete-transistor VCO that mixes sine, triangle, saw and pulse, with start and age. | SINE, TRIANGLE, SAW, PULSE |
| Castor 43 VCO (Bright CEM3340) | Bright CEM3340-style VCO with saw, pulse, triangle and sub levels. | SAW, PULSE, SUB TYPE, SYNC |
| Pollux 44 VCO (Raw SSM2030) | Raw SSM2030-style VCO with saw, pulse and triangle outputs and linear FM. | WIDTH, PWM AMT, LIN AMT, SYNC |
| Mira 45 VCO (Gliding transistors) | Transistor VCO with a shape control, sub oscillator and four outputs. | SHAPE, SHAPE AMT, SUB, SYNC |
| Lyra 46 DCO (Steady clocked DCO) | Clocked digitally controlled oscillator with range select and a noise source. | RANGE (16', 8', 4'), SAW, PULSE, SUB |
| Ion 47 VCO (Rubbery transistors) | Simple transistor VCO with saw and square outputs and age drift. | WAVE (Saw / Square), FM AMT, AGE |
| Rhea 48 VCO (Gritty transistors) | Gritty transistor VCO with saw, pulse and triangle, curve and age. | SAW, PULSE, TRIANGLE, CURVE |
| Nix 49 (Glassy CEM3394) | CEM3394-style glassy oscillator with its own built-in filter, cutoff and resonance. | WAVE, CUTOFF, RESO, OSC FM |

#### Shapers, gates, noise and CV sources

| Device | What it does | Key controls |
|---|---|---|
| Fold X15 (Wave folder) | Folds an incoming waveform back on itself to add harmonics, with four folding models. | MODEL (Parallel, Cascade, Triangle, Sine), FOLD, SYMMETRY, TONE HZ |
| Lumen E19 (Low-pass gate) | Low-pass gate that closes a filter and amplifier together when struck, with decay. | MODE (Both, Filter, Amp), OPEN, STRIKE, DECAY MS |
| Ring mod | Multiplies two audio inputs together to make sum and difference tones. | X, Y, DRIVE DB, LEAK |
| Noise + S&H | White and pink noise, plus a sample-and-hold that freezes noise on each clock. | RATE HZ, SLEW, Clock input |
| Foothills (Slope generator) | Control-voltage ramp generator with rise and fall times, for envelopes and sweeps (not audio). | MODE (Trigger, Cycle, Hold, Slew), RISE MS, FALL MS, CURVE |
| Dandelion (Random voltages) | Control-voltage random source with stepped, smooth and walking outputs (not audio). | SYNC, SCALE, SPREAD, CHANGE |

### Filters, envelopes and amplifiers

# Filters, envelopes, amplifiers, mixers and utilities

#### Filters

| Device | What it does | Key controls |
| --- | --- | --- |
| Flux F01 | Multimode filter with about thirty circuit models, from plain low-pass to ladder, comb and formant. | MODEL, CUTOFF, RESO, MORPH |
| Flux F02 | Hybrid filter running many classic circuits, with low, band and high outputs mixed in any combination. | MODEL, MODE, CUTOFF, RESO |
| Hydra F41 | Fat transistor ladder filter with 6, 12, 18 or 24 dB slopes and a bass control. | MODE, CUTOFF, RESO, DRIVE DB |
| Hydra F42 | Deep dual-ladder filter in low, high, band or reject modes, with a width control that spreads the two ladders. | MODE, CUTOFF, RESO, WIDTH |
| Pollux F44 | Open SSM2040-style filter with low-pass slopes from 6 to 24 dB, a band mode and a high-pass mode. | MODE, CUTOFF, RESO, KEY |
| Castor F43 | Smooth CEM3320-style filter with low-pass slopes from 6 to 24 dB, a band mode and a high-pass mode. | MODE, CUTOFF, RESO, DRIVE DB |
| Mira F45 | Airy CA3080-style state-variable filter giving low, band and high outputs together, with a morph control. | MORPH, BAND, CUTOFF, RESO |
| Mira F49 | Filter with fifteen modes that move the resonance pole, including notch and phase blends. | MODE, CUTOFF, RESO, BASS |
| Lyra F46 | Silky IR3109-style filter in low-pass, band or high-pass mode with smooth resonance. | MODE, CUTOFF, RESO, KEY |
| Ion F47 | Squelchy diode-ladder filter, good for acid bass and snappy sweeps. | CUTOFF, RESO, DRIVE DB, CV AMT |
| Rhea F48 | Harsh Korg35-style filter, low-pass or high-pass, with a diode or OTA circuit choice. | MODE, CIRCUIT, CUTOFF, RESO |
| Zorya F51 | Howling KR140UD12-style filter in low-pass, band, high-pass or low-plus-high mode. | MODE, CUTOFF, RESO, DRIVE DB |
| Mimosa F52 | Dirty CD4069-style filter in four modes, with an edgy, gritty tone. | MODE, CUTOFF, RESO, DRIVE DB |
| Nunki F53 | Vocal diode-bridge filter that gives voice-like vowel sweeps. | MODE, CUTOFF, RESO, KEY |
| Icicle F55 | Experimental filter with Lattice, Orbit and Growl models and a depth control. | MODEL, CUTOFF, DEPTH, RESO |
| Resin F56 | Filter with coil and bell models that gives metallic, ringing resonance. | MODEL, CUTOFF, RESO, TAP |
| Mangrove F57 | Variable-Q filter with low, band, high and notch outputs at the same time. | CUTOFF, RESO, HOLD GAIN, DRIVE |
| Toad F58 | Resonant gate that opens and rings when struck, for plucky, percussive sounds. | BASE HZ, OPEN, STRIKE, RESO |
| Walrus F59 | Studio filter, one or a pair of filters in a row or side by side, with low, band, high or notch. | MODEL, MODE, CUTOFF, RESO |
| Shale F60 | Early-style filter, ladder or diode with a band-pass blend. | MODEL, MODE, CUTOFF, BAND MIX |
| Lamprey F61 | Diode-ladder filter with drive and a lean control that tilts the tone. | CUTOFF, RESO, DRIVE, LEAN |
| Dragonfly F04 | Six-way filter giving low, soft, band, high, notch and main outputs together. | CUTOFF, RESO, BLEND, SPREAD |
| Twin Tied Filter F05 | Two filters tied together in a row, beside each other, or as a difference. | TIED, APART, CUTOFF, CROSS |
| Moon Tide E14 | Moving filter whose cutoff follows an envelope and an LFO, with a side input. | MODE, CUTOFF, ENV AMT, LFO HZ |
| Causeway E15 | Bank of fourteen fixed-frequency bands that can step through patterns like up, down or rain. | PATTERN, STEP, SHIFT, COILS |
| Filter Cube E16 | Filter cube with six vowel and resonance characters, morphed by X, Y and Z. | CUBE, X, Y, MOVE |
| Tuned Bands E17 | Bank of tuned bands set to a scale or chord that can ring, shift and trade places. | TUNED, ROOT, MOVE, TRADE |

#### Envelopes

| Device | What it does | Key controls |
| --- | --- | --- |
| ADSR | Classic attack, decay, sustain and release envelope triggered by a gate. | ATTACK, DECAY, SUSTAIN, RELEASE |
| RC envelope | Simple RC-style envelope with an inverse output and velocity control. | ATTACK, DECAY, SUSTAIN, VELO |
| Castor A43 | Snappy CEM3310-style envelope with time and key-tracking controls. | ATTACK, DECAY, TIME AMT, KEY |
| Hydra A42 | Soft envelope with delay and hold stages that can loop while held or always. | DELAY, HOLD, LOOP, DECAY |
| Swoop A50 | Dip envelope that falls to a set level, then rises to a peak before decaying. | DIP, PEAK, ATTACK, DECAY |
| Butte | Contour generator that runs one shape once or repeats it in a round loop from a trigger. | MODE, ATTACK MS, DECAY MS, RANGE |
| Geyser | Cycling attack-release envelope that runs while gated, once, or in a repeating cycle. | MODE, ATTACK, RELEASE, CURVE |
| Phase A45 | Turns an envelope and a second oscillator into pitch, width and filter modulation. | ENV, OSC B, FREQ, FILTER |

#### Amplifiers and mixers

| Device | What it does | Key controls |
| --- | --- | --- |
| Lyra A46 | Punchy BA662-style amplifier stage with drive and velocity response. | LEVEL, CV AMT, VELO, DRIVE DB |
| Castor A44 | Clean CEM3360-style amplifier with linear or decibel response and pan. | LEVEL, LAW, PAN, CV AMT |
| Amp | Simple gain stage that scales audio by level, CV and velocity. | LEVEL, CV AMT, VELO |
| Vector mixer | Blends four sounds using an X/Y stick, with linear or even-power fading. | X, Y, VECTOR, LAW |
| Vector path | Moves the vector stick through five points over set times, looping or stopping. | TIME 0 to 4, LOOP, SPEED %, TIME AMT |
| Headwaters | Amplifier with linear and exponential outputs, plus velocity and pan. | A, VELO, PAN, PAN AMT |
| Spillway | Mixes four inputs into one saturating drive stage with clean and inverse outputs. | A to D, DRIVE DB, BIAS, LEVEL |
| Mix | Sums three inputs with a return input mixed in at a set level. | A, B, C, RETURN |
| Blend | Mixes four layers into one, with level and pan for each layer. | A to D, A to D PAN |
| Tributary | Four-channel mixer with per-channel CV inputs, pan and a master level. | LEVEL 1 to 4, PAN 1 to 4, MASTER |
| River Delta | Splits one audio input into eight separate outputs. | In, outputs 1 to 8 |
| Confluence | Joins eight inputs into one output. | Inputs 1 to 8, Out |

#### Utilities and I/O

| Device | What it does | Key controls |
| --- | --- | --- |
| Trident | Makes three pitch outputs from one pitch input, with detune and a pulse-width output. | B TUNE, C TUNE, DETUNE, PWM AMT |
| Compass D16 | Gain, width and pan for one signal, with a gain CV input. | GAIN DB, WIDTH, PAN |
| Channel | Mixer strip with level, pan, mute, solo, four sends, EQ and a preamp. | LEVEL, PAN, PREAMP, EQ MODEL |
| Output | Final output stage with level, four VCA trims and a master gain. | LEVEL, VCA 1 to 4 DB, MASTER DB |
| Audio in | Brings interface inputs into a track, from a chosen group of channels. | GAIN DB, CHANNELS |
| Audio out | Sends a track to a chosen pair or group of interface outputs. | OUTPUT, GAIN DB |

### Motion, chaos and logic

# Motion, chaos, clocks, steps and logic: device catalog

Section draft for the Symbiosis README. Devices in this file are cable-routed CV devices unless marked audio. Ranges and defaults come from module-params.txt; "Key controls" lists the main settings or jacks.

#### Motion sources

| Device | What it does | Key controls |
| --- | --- | --- |
| LFO | Classic low-frequency wave with dozens of shapes, from sine and saw to stepped, random and spike forms. | SHAPE, SYNC or RATE HZ, AMOUNT, PHASE |
| Universal LFO | Clocked or free wave generator with four outputs, sample-and-hold, bounce and trapezoid waves, and probability. | WAVE, SKEW, PROB, DEPTH |
| Curve Lab | Draws its own cycle as a curve, looping on each clock, with four outputs and bend control. | BEND, LOOP, SYNC, SLEW MS |
| Wave Morph | Crossfades between two wave shapes over one cycle, giving a morphing modulation source. | INTO, MORPH, WAVE, RATE HZ |
| Phase Bank | Four copies of one wave, each offset in phase, for spread modulation across targets. | SHIFT, WAVE, SYNC, DEPTH |
| Random Walk | Drifts up and down within bounds, like a bounded random path rather than jumps. | STRIDE, BIAS, PROB, SYNC |
| Function Generator | Attack-and-decay envelope shape that loops or fires once on each trigger or clock. | ATTACK, BEND, LOOP, SYNC |
| Rhythm Shaper | Turns a wave into a rhythm by polymeter: beats against an over-count of steps. | BEATS, OVER, SYNC, DEPTH |
| Harmonic LFO | Adds up a base wave with up to three extra harmonics for a richer, bent modulation shape. | SECOND, THIRD, FOURTH, WAVE |
| Quad Phase LFO | Four legs that step around a cycle at different phases, with optional lean and speed differences. | RATE HZ, APART, LEAN, WAVE |

#### Chaos and life

| Device | What it does | Key controls |
| --- | --- | --- |
| Motion Field | Particles drift through a force field (vortex, crosswind, figure 8 or drawn) and send position, speed and collision CVs. | FIELD, PARTICLES, FORCE, SPACE |
| Gravity | Particles pulled toward a focus point, with an option to push them away instead. | FOCUS X, FOCUS Y, FORCE, REPEL |
| Orbit | Particles circling a focus point under orbital motion, with drag and bounce. | FOCUS X, FOCUS Y, DRAG, EDGE |
| Pendulum | Coupled pendulum swings, with an optional double pendulum for more complex motion. | DOUBLE, FORCE, DRAG, FOLLOW |
| Swarm | Flocking particles that separate, align and cohere, each step changing their pattern. | SEPARATE, ALIGN, COHERE, PARTICLES |
| Springs | Masses on a spring chain that bounce back to rest and ring when pushed. | FORCE, DRAG, BOUNCE, PARTICLES |
| Wind | Particles blown along wind currents, giving drifting, gusting CVs. | FORCE, SPREAD, STIR, SPACE |
| Ripple | Particles that set up interfering waves, so their positions ripple across each other. | FORCE, SPREAD, STIR, SPACE |
| Attractor | Runs a chaotic 3D system (Lorenz, Rössler, Aizawa or Thomas) and sends its three coordinates. | SYSTEM, DRIVE, RATE HZ, SHAPE |
| Whirlpool | Chaos generator with Lorenz, Rössler, circle or two-scroll shapes, for X, Y, Z and a gate. | SHAPE, CHAOS, RATE HZ, RANGE |
| Logistic | Logistic map: a population-style rule whose outcome goes from steady to chaotic as AMOUNT rises. | AMOUNT, RATE HZ, SYNC, SEED |
| Fractal | Walks through Julia or Mandelbrot escape-time values to make a slowly changing fractal CV. | SET, ZOOM, RATE HZ, SEED |
| Cellular | Runs a one-dimensional cellular automaton; each cell is one output value. | RULE, RATE HZ, SYNC, SEED |
| Reaction | Reaction-diffusion field of 16 cells whose patterns spread and self-correct; four outputs are read. | AMOUNT, RATE HZ, SYNC, SEED |
| Hénon | Hénon quadratic map, a classic strange attractor that sends its values as CV. | AMOUNT, RATE HZ, SYNC, SEED |
| Topology | Walks around a torus, giving smooth, wrapping X, Y and Z coordinates. | AMOUNT, RATE HZ, SYNC, SEED |
| Chaos Network | Four logistic maps linked to neighbours, so one changing value nudges the others. | AMOUNT, RATE HZ, SYNC, SEED |
| Evolution | A population of 16-bit genes that breed and mutate toward a target, with bit outputs. | MUTATE, TARGET, RATE HZ, SEED |
| Forest | Recursive branch pattern whose spread grows with AMOUNT, sent as four CVs. | AMOUNT, RATE HZ, SYNC, SEED |
| Colony | Resource competition: four populations share a fixed total, one growing as another shrinks. | AMOUNT, RATE HZ, SYNC, SEED |
| Mycelium | Branching network that links new nodes to earlier ones, giving node, source and branch CVs. | AMOUNT, RATE HZ, SYNC, SEED |
| Predator | Predator and prey populations (Lotka-Volterra style) whose cycles send four CVs. | AMOUNT, RATE HZ, SYNC, SEED |
| Migration | Seasonal flock: slow sine-based waves that drift with the season, sent as four CVs. | AMOUNT, RATE HZ, SYNC, SEED |
| Growth | L-system string that grows by rewriting, so its bit pattern gets longer over time. | AMOUNT, RATE HZ, SYNC, SEED |
| Emergence | Four phase oscillators that pull each other into sync as AMOUNT rises. | AMOUNT, RATE HZ, SYNC, SEED |

#### Clocks and steps

| Device | What it does | Key controls |
| --- | --- | --- |
| Cicada | Clock divider with four Euclidean-style rhythm lanes (A to D) and a ramp output. | SYNC, DIVIDE/HITS/OF per lane, SWING, WIDTH |
| Beehive | 3D sequencer: X, Y and Z step through a grid of pitches, with per-axis walk direction. | SIZE X/Y/Z, WAY X/Y/Z, SCALE, ROOT |
| Centipede | Shift register that loops or mutates a bit pattern and reads four outputs as notes or CVs. | RULE, LONG, CHANGE, SCALE |
| Melody Walker | Wandering melody: a clock-driven random walk through scale notes with phrases and rests. | RULE, LEAP, PHRASE, SCALE |
| Burst Gate | Fires a burst of evenly spaced hits on each trigger, with fade, hurry and scatter. | HITS, GAP MS, FADE, MODE |
| Switchback | Six-stage envelope where each stage has its own level, time and curve; loops are optional. | STAGES, LEVEL 1-6, MS 1-6, LOOP |
| Clock Multiplier | Clock follower that doubles, halves or delays incoming clock pulses by a set ratio. | TIMES, LATER %, WIDTH % |

#### Logic and processing

| Device | What it does | Key controls |
| --- | --- | --- |
| Stepping Stones | Quantizer that snaps incoming CV to a scale, with reach, move and steady settings. | SCALE, ROOT, REACH, GLIDE MS |
| Beaver | Compares two CVs against thresholds and outputs AND, OR, XOR, NOT and sameness logic. | OVER A, OVER B, MARGIN, LOGIC |
| Estuary | Four-input CV mixer with per-input amount and offset, plus sum and minus outputs. | AMT 1-4, PLUS 1-4, SLEW MS |
| Braided River | Audio matrix mixer: any of four inputs can feed any of four outputs at chosen levels. | 1 TO A to 4 TO D |
| Motion Vector Mixer | Four CV inputs crossfaded by a two-axis point, X and Y. | X, Y, jacks A to D |
| Quantizer | Snaps CV to a scale, with optional chord mode and steps. | SCALE, ROOT, STEPS, CHORD |
| Slew | Smooths a CV, with separate rise and fall times. | RISE MS, FALL MS |
| Comparator | Compares a CV to a level and gives above, below, rise and fall gates with hysteresis. | LEVEL, HYST |
| Math Lab | Applies one operation (add, multiply, fold, sine and more) to two CV inputs. | OP, BIAS |
| Mod Matrix | Four CV routes, each with its own source, depth, curve, steps and mode. | A/B/C/D FROM, DEPTH, CURVE, MODE |
| Crossroads | Routes four audio inputs to outputs A to D, stepping or placing by clock or CV. | STEP BY, WALK, PLACE, WAYS |
| Coin Gate | Coin toss: each gate sends to heads or tails by chance, or takes turns. | CHANCE, MODE, OUT |
| Volt Recorder | Records incoming CV for a set number of beats, then plays it back at any speed. | BEATS, SPEED %, RECORD |

#### Scope and helpers

| Device | What it does | Key controls |
| --- | --- | --- |
| Dual Scope | Oscilloscope: shows two audio signals against time, triggered on rising edges or free-running. | TIME MS, LEVEL, RANGE, TRIGGER |
| Audio Analysis | Reads audio and outputs level, transient, low and high band CVs to drive other devices. | ATTACK MS, FALL MS, THRESH |

#### Control and hardware

| Device | What it does | Key controls |
| --- | --- | --- |
| Macros | Eight knobs, each sending a value to several destinations through its own amount, for one-hand control. | MACRO 1-8, CV 1-8 AMT |
| State Grid | Four-corner morph: one point on a grid blends CV between corners A, B, C and D. | X, Y, A/B/C/D corner positions |
| CV In | Brings hardware CV and gate from the audio interface into the rack, with scaling and range. | INPUT, FULL V, GATE V, ROOT |
| CV Out | Sends pitch, gate, mod or clock out through an interface output, on a chosen bus. | BUS, MODE, VOICE, LEVEL V |
| Protein modulator | Build-it-yourself modulator with eight knobs; its behaviour is set by the protein you build. | KNOB 1-8, Gate, Pitch |

### Drums

# Drums

Every drum device in Symbiosis. Most take notes, a gate and velocity, and send audio to **Out**. The drum modules that begin with a hit also take **Pitch**. Settings named in capitals are the knobs in the app.

#### Synthesised kicks, snares and hats

| Device | What it does | Key controls |
| --- | --- | --- |
| Vampyre K01 | Kick built on a low-pass gate, with a choice of four models. | MODEL, TUNE, DROP, SUB |
| Mutant K02 [Mutant Snare] | Snare with four models, from dry to bloom to snap. | MODEL, TUNE, TENSION, WIRES |
| Wizard K03 [Dark Wizard] | Snare with four models, from dry and snappy to dusty. | MODEL, TUNE, WIRE, NOISE |
| Hat K05 [Monster Hat] | Closed and open hi-hat in seven flavours. | MODEL, OPEN DEC, CLOSED D, METALLIC |
| Dust Kick K18 | Compact analog-style kick with pitch and decay. | PITCH HZ, DECAY MS, BEND, BEATER |
| Dust SD K19 | Compact analog-style snare with a resonant body and noise. | PITCH HZ, DECAY MS, SNAP, TONE |
| Dust Hat K20 | Compact metallic hi-hat; short decay for closed, long for open. | PITCH HZ, DECAY MS, METAL |
| Pulsar BD K21 | Kick with a tuned FM body and oversampled FM. | ROOT, OCTAVE, FM MS, BEND |
| Pulsar SD K22 | Snare with a tuned FM body and a wire layer. | ROOT, OCTAVE, FM, WIRES |
| Hammerhead K24 | Three kick circuits: a struck network, a bent triangle and a tight sweep. | CORE, PITCH HZ, SWEEP, HOLD MS |

#### Clap, FM and chip drums

| Device | What it does | Key controls |
| --- | --- | --- |
| Clap K04 [Monster Clap] | Clap made of up to twelve layered bursts, with optional room. | MODEL, LAYERS, SPREAD, SIZE |
| Cambria K06 [Butterfly Snare] | Chip-style drums with kick, snare, tom, hat, clap and zap voices. | MODEL, VOICE, SWEEP, BITS |
| Moth FM K07 [Butterfly FM] | Four-operator FM drums: kick, snare, tom, hat, clap and FX voices. | MODEL, VOICE, FM, FEEDBACK |
| Moth FX K08 [Butterfly FX] | Arcade effects: lasers, blasts, coins and shards. | MODEL, TUNE, SWEEP, MOTION |
| Mantis K32 | Chip FM drums from four operators in whole-number steps, with eight sounds. | SOUND, PITCH, WAVE, OUTPUT |
| Locust K33 | Chip-style cymbals made from the phase bits of such a chip. | SOUND, PITCH HZ, SPREAD, NOISE |
| Razorbill K26 | Folded FM drum built from two sines that pass through zero. | WAY, PITCH HZ, INDEX, FOLD |

#### Sound-effect and impact drums

| Device | What it does | Key controls |
| --- | --- | --- |
| TON 618 | Impact drum with energy, a jet burst and a resonant body. | ENERGY, JET, BODY, RATIO |
| Neutron K12 [Neutron Death] | Impact drum built from a particle model, with four models from stable to singularity. | MODEL, MASS, HORIZON, IMPACT |
| Sylva K09 [Tree of Life] | Animal voices: bird syrinx, insect, mammal larynx and reptile hiss. | FAMILY, SPECIES, GESTURE, CHAOS |
| Scorpion K17 | Up to eight falling tones added together; kicks, toms, cowbells and hats. | TONES OF, WAVE, TONES, FOLD |
| Starfall K28 | Disco tom whose slow oscillator sweeps from 0.1 Hz to 2 kHz. | WAVE, SWEEP, LFO HZ, RING |
| Gale K30 | Windy tone where noise moves the frequency through zero. | WIND, WIND HZ, SWEEP, NOISE |
| Cinder K31 | Starved tube drum whose voltage sags on loud hits and recovers. | STARVE, SAG, BACK MS, CHAOS |
| Taiga K29 | Howling drum whose too-slow filter tears on loud hits. | HOWL, CUTOFF, F SWEEP, NOISE |
| Hailstone K27 | Swept tom with a four-pole filter that closes with the hit. | SWEEP, FALL MS, CUTOFF, F SWEEP |
| Boar K35 | Six oscillators added together and folded, with a stick of noise. | SPREAD, SHAPE, FOLD, ATTACK |
| Cowbird K25 | Bell, rim shot or two-tone snare, chosen by SOUND. | SOUND, PITCH, SPREAD, SNAP |
| Tide K10 [Water Temple] | Water sounds, or kick, snare, hat, rock, wave and hand slap. | VOICE, SIZE, WAVE, CAVITATE |
| Basalt K11 [Stone Temple] | Struck stone in granite, slate, quartz or obsidian, or morphed between them. | STONE, MORPH, HARDNESS, STRIKE |

#### Acoustic and physical drums

| Device | What it does | Key controls |
| --- | --- | --- |
| Bullfrog K14 | Round drum skin with hard hits that begin higher; can be made into a snare. | PITCH HZ, BEND, KETTLE, WIRES |
| Drumskin K23 | Modelled tom, snare or bass drum with stick and strike position. | SHELL, PITCH HZ, STICK, POSITION |
| Coyote K34 | Stiff looped skin whose overtones spread as on a stiff bar. | TENSION, STRETCH, DAMP, PLACE |
| Nest K13 [Butterfly Nest] | Twenty-eight drums in one, chosen with MODEL: struck objects, a string, a bongo and classic analog kits. | MODEL, OBJECT, MATERIAL, STRIKER |
| Comet K15 | Thin metal with 64 tones for cymbals and gongs. | METAL, WASH, GLIDE, SIZZLE |
| Pine Cone K16 | Shakers, bells and beads in a gourd, chosen with THING. | THING, BEADS, MOVE MS, BACK |

#### Drum machines and the pad rack

| Device | What it does | Key controls |
| --- | --- | --- |
| DRUM CANYON | Rack of 48 pads over three banks, each with level, pan, choke groups, and mute and solo. | LEVEL, PAN, CHOKE, ATTACK and SUSTAIN |
| Wolf 16 | Sampler for drum pads with your own samples, eight original sounds and fifteen Grain drums. | SOUND, START and END, MODEL, LOOP |
| Millipede | Drum sequencer: eight rows of sixteen steps and four patterns, with a clock input. | SYNC, RATE HZ, CHAIN, SWING |
| Barnyard | Premade drum machine: Millipede with eight drums and a mixer on one panel. | Out, steps, SWING |

### Dynamics, EQ and console

# Dynamics, EQ, metering and console devices

#### Equalizers

| Device | What it does | Key controls |
| --- | --- | --- |
| Peaks E08 (8-band EQ) | Eight fully parametric bands, each with its own filter type, frequency, gain and Q. | TYPE 1 to 8, FREQ, GAIN, Q, MODEL |
| Rivers E03 (3-band EQ) | Simple low, mid and high control with two switchable cut filters and adjustable crossover points. | LOW, MID, HIGH, LOW HZ, HIGH HZ, CUT LOW/MID/HIGH |
| Passive EQ E12 (passive EQ) | Passive-style EQ with a low lift and cut, a mid bell, and high lift and top cut. | LOW HZ, LOW LIFT, MID HZ, MID DB, HI LIFT, TOP CUT |

Peaks and Rivers both take a **Desk EQ** model in MODEL (Oak 73 to Clay M5, described in the README above), with AMP and DRIVE DB for the colour. The models are not described again here.

#### Compressors

| Device | What it does | Key controls |
| --- | --- | --- |
| Boa D01 (compressor) | General-purpose compressor with peak or RMS detection, makeup gain and a choice of what the gain does. | THRESH, RATIO, ATTACK, RELEASE, DETECT, DOES |
| Badger D02 (vintage compressor) | Vintage-style compressor with five circuit types, a colour control and a key filter. | CELL, THRESH, RATIO, COLOR, MAKEUP |
| Dual Compressor D03 (two compressors) | Two compressors in one device, chained, side by side or stacked, each with its own circuit and detector. | ROUTE, CELL A/B, THRESH A/B, RATIO A/B, DRY |
| Five-Band Comp D04 (5-band compressor) | Splits the sound into five bands and compresses each one with its own threshold, ratio and circuit. | EDGE 1 to 4, THRESH 1 to 5, RATIO 1 to 5, HEAR |
| Spectral Comp D05 (spectral compressor) | Compresses each frequency region to match a target spectral balance, with the option of learning from a side input. | MODE, AMOUNT, TILT, RATIO, LEARN S |
| Pebble D06 (peak smoother) | Tames resonant peaks in the spectrum, or ducks the sound where a side input is loud. | MODE, DEPTH, FROM HZ, TO HZ, HEAR |
| Drawn Ducker D07 (drawn ducking) | Ducks the sound on a rhythm you draw or set, from the beat, side hits or a gate. | START, EVERY, LASTS, DEPTH DB, MIX |
| Chimera D12 (3-band compressor) | Three-band compressor with crossover frequencies, downward and upward thresholds for each band, and overall press and lift. | AMOUNT, LOW HZ, HIGH HZ, PRESS, LIFT |
| Stampede D13 (drum punch) | Adds punch, crunch and low boom to drums, with a drive stage and an optional squeeze. | DRIVE, TYPE, TRANSIENT, BOOM, BOOM HZ |
| Finch D10 (microdynamics) | Shapes attack and sustain of the sound, adjusting the transients up or down without a threshold. | ATTACK, SUSTAIN, BASS, MID, HIGH |

#### Star compressors (X_01 to X_14)

These fourteen compressors share one set of controls: THRESH, RATIO, ATTACK, RELEASE, COLOR, CIRCUIT, IRON, KEY CUT, LINK, MAKEUP, GAIN DB, CV AMT and MIX. Each one has its own circuit family and its own extra control.

| Device | What it does | Key controls |
| --- | --- | --- |
| X_01 Procyon (many-curve VCA) | VCA compressor with a menu of ratio curves from 1:1 to 20:1 and a harmonic colour choice. | CURVE, HARM, KEY BAND, CIRCUIT |
| X_02 Sirius (feedback FET) | Fast feedback FET compressor with a button count that sets its ratio, for punchy squash. | BUTTONS, INPUT DB, ATTACK, RELEASE |
| X_03 Polaris (bus glue VCA) | VCA bus compressor with set ratios and attack steps, and auto release for glueing a mix. | RATIO, ATTACK, RELEASE, KEY CUT |
| X_04 Regulus (tilted-key VCA) | VCA compressor whose detector favours low or high frequencies, with a choice of knee softness. | KEY TILT, KNEE, LISTENS, RATIO |
| X_05 Scorpius (optical tube) | Optical-style levelling compressor that can switch to limiting, with a slow, programme-dependent release. | REDUCE, MODE, RELEASE, KEY TOP |
| X_06 Altair (RMS VCA) | VCA compressor that listens to average level (RMS) rather than peaks, with a hard or wide knee. | THRESH, RATIO, KNEE, ATTACK |
| X_07 Spica (lookahead clean) | Clean compressor that looks ahead before it reacts, so transients are not missed. | LOOK MS, HOLD MS, KNEE DB, RANGE DB |
| X_08 Algol (variable tube) | Variable-mu tube compressor with a choice of tube character and optional fixed time settings. | TUBE, TIMES, UNEVEN, RATIO |
| X_09 Capella (diode bridge) | Diode-bridge compressor with auto release, for a dense and gritty squeeze. | AUTO, RATIO, ATTACK, RELEASE |
| X_10 Canopus (power tube sag) | Power-tube compressor where the output sags under load, softening the attack. | SAG, AUTO, RATIO, ATTACK |
| X_11 Deneb (germanium) | Germanium-style compressor with a warm, rounded colour. | COLOR, RATIO, ATTACK, RELEASE |
| X_12 Arcturus (zener limiter) | Zener-style limiter that can compress or limit, driven by an input gain stage. | INPUT DB, MODE, ATTACK, RELEASE |
| X_13 Perseids (drum compressor) | Drum compressor with harness presets (kick, snare, toms, hats, room and more) and a model pick from the star set. | HARNESS, MODEL, SQUEEZE, PUNCH, BODY |
| X_14 Almanac (instrument compressor) | Instrument compressor with harness presets for voice, bass, guitars, keys, brass, strings and whole mixes. | HARNESS, MODEL, SQUEEZE, PUNCH, TIGHT |

#### Gates, limiters and clippers

| Device | What it does | Key controls |
| --- | --- | --- |
| Airlock D08 (gate) | Mutes the sound below a threshold, with hold and release so the gate does not chatter. | THRESH, HOLD, RELEASE, FLOOR, FLIP |
| Firmament D09 (limiter) | Brick-wall limiter that stops peaks at a ceiling, with look-ahead and inter-sample peak detection. | CEILING, GAIN DB, RELEASE, LOOK, PEAKS |
| Timber D11 (clipper) | Clips the peaks off the sound with a soft or hard shape, keeping the bass from being clipped. | DRIVE DB, CEILING, SOFT, FROM HZ |

#### Metering and bass management

| Device | What it does | Key controls |
| --- | --- | --- |
| Tidemark D14 (loudness meter) | Measures loudness against a target, either from the start of playback or continuously. | TARGET, MEASURE |
| Bedrock E18 (bass management) | Splits the low end: makes the bass mono, adds harmonics and sub, and can rotate the phase. | MONO HZ, CUT HZ, HARMONIC, SUB, ROTATE |

#### Consoles and channel

| Device | What it does | Key controls |
| --- | --- | --- |
| Conflux X01 (console) | Console emulation with five desk types that adds drive, spread, bleed and sag to the sound. | CONSOLE, DRIVE DB, SPREAD, BLEED, SAG, IRON |
| Channel | The strip for each track: level, pan, mute and solo, trim, polarity and four sends. | LEVEL, PAN, TRIM DB, POLARITY, SEND A to D |
| Output | The output stage with four VCA groups and a master level for the mix. | LEVEL, VCA 1 to 4 DB, MASTER DB |
| Mix | Sums three inputs and a return into one output, with a level for each. | A, B, C, RETURN |
| Confluence (console role) | Sums up to eight inputs into one output, so a group of voices works as one. | Inputs 1 to 8, Out |
| Compass D16 (level and width) | Sets gain, pan, stereo width and mono bass, and can swap or invert channels. | GAIN DB, WIDTH, PAN, BASS MONO, BASS HZ |

### Drive, tape and colour

# Tone devices: colour, drive, amplifiers, bit damage and noise

#### Drive and fuzz

| Device | What it does | Key controls |
| --- | --- | --- |
| Dragon X05 (Rust Dragon) | Overdrive, distortion or fuzz, with bass, mid and treble tone controls and a sub option. | TYPE, GAIN, MID HZ, SUB |
| Wildfire X09 (3-band drive) | Drives low, middle and high bands separately, each with its own shape and level. | SHAPE, LOW DB / MID DB / HIGH DB, SIDES, FOLLOW |

#### Pedals and amplifiers

| Device | What it does | Key controls |
| --- | --- | --- |
| Fuzz Pedals X06 (circuit pedals) | Six pedal circuits, from mid drive and hard clipping to germanium and wall-style distortion. | CIRCUIT, GAIN, TONE, PICKUP |
| Tube Amp X07 (amplifier) | One guitar amplifier in six models, with a full tone stack, presence, depth and sag. | MODEL, GAIN, MASTER, SAG |
| Hollow X08 (Mic Cabinet, speaker cabinet) | Puts a speaker cabinet and microphone in front of any sound, with room and distance. | CAB, MIC, DIST CM, ROOM |
| Buttes X18 (Twin Buttes, two guitar amps) | Runs two guitar heads side by side, mono, stereo or left and right, split by a crossover. | MODE, SPLIT HZ, AMP A / AMP B, BLEND |
| Whales X19 (Two Whales, two bass amps) | Runs two bass heads side by side, mono, stereo or left and right, split by a crossover. | MODE, SPLIT HZ, AMP A / AMP B, BLEND |

#### Tape, preamp and saturation

| Device | What it does | Key controls |
| --- | --- | --- |
| Glowworm X02 (preamp) | Colours a sound with one of 13 preamp circuits, including iron transformers, hum and hiss. | CIRCUIT, DRIVE DB, IRON IN / IRON OUT, BIAS |
| Lodestone X03 (tape machine) | Records to tape at a chosen speed and formulation, adding wow, flutter, bump and age. | SPEED, TAPE, DRIVE DB, WOW / FLUTTER |
| Hearth X04 (saturation) | Adds warm saturation or hard folding, with a colour filter and soft clipping. | CURVE, DRIVE DB, COLOR HZ / COLOR DB, SOFT CLIP |
| Color X13 (tubes and iron) | Drives a sound through tube, British, American, germanium or hybrid stages, or clean iron. | MODEL, DRIVE DB, CHAR, TONE |
| Transient D15 (attack shaper) | Makes the attack of a sound louder or softer without changing its level. | AMOUNT, CV AMT |

#### Bit and grain damage

| Device | What it does | Key controls |
| --- | --- | --- |
| Crusher X10 | Lowers the sample rate and bit depth, with optional jitter, u-law and filters. | RATE HZ, BITS, JITTER, U-LAW |
| Bit Logic X11 (bit logic) | Combines the bits of a sound with its side input or noise using logic like XOR, AND and OR. | LOGIC, WITH, CODE, AMOUNT |
| Garnet X20 (wave grinder) | Rearranges the harmonics of a sound in groups, scrambling, muting or reshaping them. | MODE, GROUP, CHANCE, TOP HZ |
| Regolith X12 (noise and grit) | Mixes in noise, wide noise or a sine tone at a set frequency, for grit. | TYPE, FREQ, WIDTH, AMOUNT |

#### Amplifier heads used by Buttes and Whales

The heads are chosen with AMP A and AMP B on Twin Buttes (guitar heads) and Two Whales (bass heads). The "modelled after" column gives the kind of amplifier each head stands for, as the source describes it; no brand names are given there.

| Head | Modelled after | Watts |
| --- | --- | --- |
| Prairie | Small tweed combo | 15 |
| Wheatfield | Large tweed combo | 45 |
| Salt Flat | Loud and clean amplifier | 85 |
| Chalk Cliff | Chiming clean amplifier | 30 |
| Slate | British lead amplifier | 100 |
| Granite | British master-volume amplifier | 100 |
| Lighthouse | Stiff British amplifier | 100 |
| Lava Field | High-gain amplifier | 100 |
| Ice Shelf | Transistor amplifier | 90 |
| Old Harbor | Studio bass amplifier | 40 |
| Deep Trench | Stadium bass amplifier | 300 |
| Peat Bog | British bass amplifier | 100 |
| Sequoia | Big iron bass amplifier | 120 |
| Long Canyon | Old transistor bass amplifier | 200 |
| Steel Pier | Modern bass amplifier | 300 |

### Modulation, delays and reverbs

# Modulation, delays, reverbs and time effects

Device names are Symbiosis names. Aliases: Mockingbird is Mimic T06; Rattlesnake is Rattle T07.

#### Modulation

| Device | What it does | Key controls |
| --- | --- | --- |
| Flock M01 (chorus) | Thickens a sound with a moving chorus, from plain chorus to ensemble, vibrato and choir. | MODE, RATE HZ, DEPTH, VOICES |
| Binary M02 (BBD chorus) | Warm bucket-brigade chorus with analogue noise and drive, in one of several chip modes. | MODE, RATE HZ, DELAY MS, DRIVE DB |
| Tall Grass (modular chorus) | Two chorus lines wired together, each with its own model, speed and tempo sync. | MODEL A/B, ROUTING, SPEED A/B, MIX |
| Jetstream M03 (flanger) | Classic flanger with sweeps through zero, barber-pole and several LFO shapes. | MODE, RATE HZ, FEEDBACK, MANUAL MS |
| Jet Stream (dual flanger) | Two vintage flangers in series, parallel or split, with cross-feedback and colour choices. | MODEL A/B, ROUTING, REGEN A/B, CROSS FB |
| Mercury M04 (phaser) | Phaser that can also switch to flanger, with adjustable notch count and feedback. | MODE, NOTCHES, FEEDBACK, RATE HZ |
| Vane M05 (pan and tremolo) | Moves the sound left and right or pulses its level on a chosen wave, free or synced. | AMOUNT, RATE HZ, SHAPE, PHASE |
| Maple M06 (turning speaker) | Simulates a rotating Leslie-style speaker with slow and fast speeds, stop, and inertia. | SPEED, INERTIA, DOPPLER, ANGLE |
| Crawler M07 (drawn steps) | Steps level, filter, pan, drive or only CV through a 16-step pattern on the beat. | MOVES, STEP, STEPS, AMOUNT |
| Doppler P01 (frequency shift) | Shifts every frequency up or down by a set amount, or rings the sound against a tone. | MODE, FREQ, FEEDBACK, MIX |

#### Delays and echoes

| Device | What it does | Key controls |
| --- | --- | --- |
| Valley T01 (echo) | Stereo or ping-pong echo with tone filters, drive, wobble and ducking. | MODE, TIME MS / SYNC, FEEDBACK, MIX |
| Binary T02 (twin delay) | Two delay lines with their own times, four machine types, cross feedback and reverse. | MACHINE, MS L / MS R, FEEDBACK, CROSS |
| Pollen T03 (grain echo) | Echo made of tiny grains that scatter, pitch and freeze into a cloud of repeats. | TIME MS, DENSITY, SPRAY, FREEZE |
| Canyon T04 (tape head echo) | Tape or drum echo with selectable playback heads, wow, age and tape inertia. | MODEL, HEADS, TIME MS, WOW |
| Oil Can (oil-can drum delay) | Echo with a thick, viscous feel that can swell or wobble like an oil-can drum. | MODE, VISCOSITY, WOBBLE, FEEDBACK |
| Horizon 80 (80s and modern delay) | Delay that copies classic digital and analogue units from the 1980s and today. | MODE, ERA, BITS, TIME MS |
| Cricket T05 (multitap echo) | Up to 32 taps placed in patterns such as golden, primes, euclid or swing. | TAPS, PATTERN, TIME MS, PAN |
| Mimic T06 (pitch echo) | Echo whose repeats climb, reverse or stack into a chord, each one shifted in pitch. | MODE, INTERVAL, CHORD, FEEDBACK |
| Rainfall T12 (16-band delay) | Splits the sound into 16 bands and delays each one, so the repeats spread out in colour. | ORDER, TIME MS, SMEAR, TILT |
| Delay T10 | A simple delay line with its time set in milliseconds. | TIME MS |

#### Reverbs

| Device | What it does | Key controls |
| --- | --- | --- |
| Temple R01 (reverb) | Room reverb with decay, size, damping and a freeze switch. | DECAY MS, SIZE, DAMP HZ, FREEZE |
| Caves R02 (reverb) | Multi-model reverb with fourteen spaces, shimmer, gating and optional colour and crunch. | MODEL, DECAY, SIZE, SHIMMER |
| Basin R03 (decay EQ hall) | Hall reverb where you set decay separately for low, mid and high frequencies, plus room walls. | LOW S / MID S / HIGH S, WALLS, ROOM W/D/H |
| Cistern R04 (vintage tank) | Reverb modelled on a vintage digital tank, with 1970s, 1980s and modern eras. | DECAY S, SIZE, ERA, MOD |
| Glacier R05 (metal plate) | Metal plate reverb where you choose the metal and the pick and drive positions. | METAL, DECAY S, DRIVE X/Y, PICK X/Y |
| Spring R06 (spring tank) | Spring reverb with guitar, studio, dub and broken tanks, plus a kick input for splashes. | TANK, DECAY S, TENSION, KICK |
| Echo Chamber (acoustic tile chamber) | Reverb of a tiled echo room, with four famous room choices and a speaker control. | ROOM, DECAY MS, DISTANCE, DRIVE |
| Vesper 80 (80s and modern reverb) | Hall, plate and gated reverbs in four eras, with bit depth and colour choices. | MODE, ERA, DECAY MS, SIZE |
| Fossil R07 (convolution) | Reverb from recorded spaces such as a cathedral, tunnel or forest, or from your own file. | SPACE, LENGTH, REVERSE, PRE MS |
| Sapphire R10 (around the head) | Places the sound around the listener's head and moves it in a circle, swing or fly-past. | ANGLE, MOVE, SPEED, DOPPLER |

#### Freezes and spectral space

| Device | What it does | Key controls |
| --- | --- | --- |
| Spectral Freeze R09 (spectral freeze) | Freezes the sound's spectrum into a sustained, drifting pad that can keep echoing. | FREEZE, BLUR, DRIFT, FEEDBACK |

#### Stutters and time bending

| Device | What it does | Key controls |
| --- | --- | --- |
| Rattle T07 (stutter) | Repeats a short slice of the sound on a grid while you hold, with pitch and decay. | INTERVAL, GATE, GRID, CHANCE |
| DICE T11 (modular stutter) | Rolls dice on each step to choose when to repeat, skip, jump or change pitch. | THROW, GRID, CHANCE, KEEP |
| Memory Scramble T08 (memory scrambler) | Records recent audio and replays it in scrambled ways such as shuffle, reverse or skip. | DOES, LENGTH, CHANCE, PARTS |
| Time Bender T09 (time bender) | Speeds, reverses, stops or scratches the sound like a turntable or tape deck. | MODE, SPEED, LENGTH, RUN |

#### Whole chains

| Device | What it does | Key controls |
| --- | --- | --- |
| Wolf Echo R08 (echo and reverb) | An echo that feeds a reverb in one unit, with a memory size and a filter on the echo. | ECHO, FEEDBACK, SPACE, MEMORY |
| Box Elder X16 (delay and reverb chain) | A delay and a reverb in one chain, with a filter and resonance ahead of them. | CUTOFF, DELAY, SIZE, REVERB |
| Flux X14 (chorus to reverb chain) | Chorus, echo, reverb and drive in one chain, with two switchable routings A and B. | CHORUS, ECHO, REVERB, CHAIN |

### Voice and resonators

#### Resonators

| Device | What it does | Key controls |
| --- | --- | --- |
| Wind Harp P02 | Rings the input through tuned strings that add a chord of overtones to the sound. | NOTE, DECAY MS, TUBE (Open/Closed), MIX |
| Cobweb P03 | Plays the input through a bank of singing strings tuned to a scale, with a damper jack. | TUNING, STRINGS (1–16), RING MS, Damper (cv) jack |
| Shell P04 | Passes the input through a resonant body shaped like a string, beam, marimba, membrane, plate or pipe. | TYPE, NOTE, DECAY MS, HIT |

#### Voice

| Device | What it does | Key controls |
| --- | --- | --- |
| Larynx P05 | Classic vocoder that imposes the voice's syllables onto a carrier of input, noise or saw tones. | CARRIER, BANDS (4–40), FORMANT, Voice and Pitch jacks |
| Magpie P09 | Vintage vocoder with four named machine models, chords and colour choices for the carrier. | MODEL, CARRIER, CHORD, COLOR |
| Howler P10 | Modular talk box that shapes a sound with a mouth, tube and mic, with vowels and phrases. | MODEL, VOWEL A/B, MOTION, PHRASE |
| Philomel P11 | Corrects a sung voice in pitch toward a scale, key or song chords, with a note jack to follow. | FOLLOW, KEY, SCALE, AMOUNT |
| Chorale P12 | Adds four harmony singers at set intervals and pans them around the lead voice. | FOLLOW, SCALE, SINGERS, STEP 1–4 |
| Kelpie P13 | Disguises a voice by changing its pitch, vocal cords and throat, or sets it to one note. | CORDS, TUNE (As sung / In scale / One note), SHIFT, SIZE |
| Still D17 | Evens out a voice by riding its level, taming esses, breaths and pops, and cutting mud. | RIDE, GOAL DB, ESSES, Gain (cv) jack |
| Foghorn X21 | Makes a voice sound far away, through a telephone, radio, megaphone or toy robot. | MODEL, DRIVE DB, NOISE, WOBBLE |
| Amethyst P08 | Crosses the spectrum of two sounds, so one takes on the other's shape, formants or spectral colour. | MODE (Voice/Morph/Common/Keep/Carve/Phases), BLEND, SHIFT, Other (audio) jack |

#### Pitch and notes

| Device | What it does | Key controls |
| --- | --- | --- |
| Starling P06 | Listens to an instrument or voice and writes its notes out as MIDI, pitch, gate and level CVs. | HEARS (Voice/Guitar/Bass/Whistle/Beats), FLOOR DB, STEADY, BENDS |
| North P07 | Chromatic tuner that shows the nearest note and cents error, with guitar, bass and other tunings. | TUNING, TARGET, A4 HZ, Error (cv) jack |

### Instruments

# Instruments: played by key

Every instrument that takes notes from the keyboard, a MIDI controller or a clip. Model numbers identify a design. Factory patches are built from the same modules you can open in the rack, so each one can be changed. Nobody has listened to the eight 2026 polysynths or the Celestial and Cabinets patches yet, and the descriptions of the Felucca and Pulsar voices come from their documentation, so treat the sound notes as designs, not recordings.

#### Classic and analog poly synths

| Instrument | What it sounds like | Built from |
| --- | --- | --- |
| Vela 08 | An analog synth modelled on the SH-101: one voice of bass and lead, raised to eight independent voices with **2** to **8**. | The Vela 08 module (SH-101 model) with Notes, Pitch and Cutoff inputs, an envelope output and an LFO. |
| Coral Reef 12 | A divide-down machine with twelve top oscillators and a resonator, so every key has its own tone. | The Coral Reef module: divider oscillators in the style of the Korg PS series, with a Cutoff input. |
| Delphi 31 | A two-oscillator synth for brass, strings and sync sounds, in the style of the Prophet-5. | Two CEM3340 oscillators, a CEM3320 filter, a CEM3360 amplifier, two CEM3310 envelopes, two Voice modulation modules (Phase A45) and an LFO. |
| Thunderhead 35 | Polyphonic brass and strings, in the style of the Memorymoog. | Three CEM3340 oscillators, two CEM3310 envelopes, a ladder filter, a CEM3360 amplifier, two Voice modulation modules and two LFOs. |
| Four Winds 37 | A vector pad that moves between four digital wavetables as the stick travels. | Four wavetable oscillators, a Vector path, a Vector mixer, two CEM3310 envelopes, a CEM3320 filter and a CEM3360 amplifier. |
| Banyan 38 | A matrix synth with modulation and phase-notch sounds, in the style of the Matrix-12. | Two LFOs, two CEM3340 oscillators, three CEM3310 envelopes, two Voice modulation modules, a pole mixer filter (Mira F49) and a CEM3360 amplifier. |
| Condor 39 | A two-layer synth with ring modulation and expressive aftertouch, in the style of the CS-80. | Two layers, each with its own oscillator, filter and amplifier; a ring modulator, two swoop envelopes, two CEM3310 envelopes, two SEM and two IR3109 filters, and a mixer. |

#### Recent synths (2026)

| Instrument | What it sounds like | Built from |
| --- | --- | --- |
| Hornbill 90 | A Japanese cross-modulated brass and lead, with two oscillators that set each other back and bend each other. | Two discrete oscillators cross-modulated and synced, an SEM high pass in front of an IR3109 low pass, two CEM3310 envelopes, a CEM3360 amplifier and an LFO on the pulse width. |
| Stork 91 | An Italian hybrid pad and brass whose loudness and filter follow how hard each key is struck. | Two Juno-style DCOs, a CEM3320 filter, two CEM3310 envelopes, a CEM3360 amplifier and a slow LFO on the pulse width. |
| Fjord 92 | A routable poly in which two oscillators are multiplied together and then filtered through a band pass and a low pass. | Two CEM3340 oscillators, a ring modulator, an SEM band filter, a CEM3320 low pass, two CEM3310 envelopes, a CEM3360 amplifier and an LFO on the pulse width. |
| Monsoon 93 | A sync poly: one clocked oscillator resets the other, and their product sits beside them through a low or band filter. | Two Juno-style DCOs (one syncing the other), a ring modulator, two CEM3310 envelopes, a CEM3320 filter and a CEM3360 amplifier. |
| Tidepool 94 | An organ, a string section and a synth on the same keys, each with its own route through the instrument. | Organ and lead Juno-style DCOs, a CEM3340 string oscillator, three CEM3310 envelopes (gate, bow, pluck), an IR3109 low pass, three CEM3360 amplifiers and a mixer. |
| Baobab 95 | A fat four-oscillator lead: the second oscillator sets the first back and the fourth shakes the third, into one filter. | Four CEM3340 oscillators, an LFO, two CEM3310 envelopes, an SSM2040 filter and a CEM3360 amplifier. |
| Firefly 96 | A digital-analog poly: two wavetable voices feed an analog filter, so digital and analog timbres sit on one key. | Two wavetable oscillators, three CEM3310 envelopes, a CEM3320 filter, a CEM3360 amplifier and an LFO. |
| Lantern 97 | An additive poly whose two banks of harmonics each move from one spectrum to another as the note goes on. | Two Aspen Grove additive oscillators, a Swoop envelope, three CEM3310 envelopes, two CEM3360 amplifiers and a mixer. |
| Nimbus | A giant eight-voice vector pad: four corner sounds (warm saw, glass bell, choir, shimmer fifth, hollow pulse, string ensemble, drawbar, sub drone) crossfade under a slow orbit, with a vowel filter and chorus. | A four-corner vector oscillator with wavetable scanning, Lissajous orbit, cross-FM, per-voice analog drift, a four-pole ladder filter, an A-E-I-O-U vowel formant filter, a BBD ensemble chorus and a shimmer bloom. Eight voices, with MPE and polyphonic aftertouch. |
| Pulsar 8 | A fixed-point acid bass with accent, waveform, drive and slide; **MONO** gives glide and **2** to **8** gives chords. | The FM-1 Pulsar engine as a native instrument: two pages of four knobs (page A: cutoff, resonance, envelope depth, decay; page B: accent, waveform, drive, slide), with MIDI Learn and modulation jacks. |
| Felucca Analog | Detuned oscillators. | The Felucca-Engines analog engine as a native FM-1 instrument, with eight knobs on two pages. |
| Felucca Lofi | Chip sounds. | The Felucca-Engines chip engine as a native FM-1 instrument, with eight knobs on two pages. |
| Felucca Noise | Noise. | The Felucca-Engines noise engine as a native FM-1 instrument, with eight knobs on two pages. |
| Felucca Phase | Phase distortion. | The Felucca-Engines phase-distortion engine as a native FM-1 instrument, with eight knobs on two pages. |
| Felucca Trio | Stacked pitches: one key sounds several pitches together. | The Felucca-Engines stacked-pitch engine as a native FM-1 instrument, with eight knobs on two pages. |
| Felucca Wheel | Tonewheels, with the register set by one knob. | The Felucca-Engines tonewheel engine as a native FM-1 instrument, with eight knobs on two pages. |
| MegaParsec | A large, evolving hybrid of up to eight slots that layer oscillator engines (modal, BBD, FM, granular, wavetable, terrain and string) into one filtered, delayed feedback bus. Twelve factory programs, from Europa Ice to Lunar Receiver. | Six oscillator engines, Karplus-Strong and modal resonators, a 62-route modulation matrix with 30 LFOs and four step lanes, an arpeggiator, an external Excite input, voice feedback, two filters, two delays and a six-node feedback bus. |

#### Pads and strings

| Instrument | What it sounds like | Built from |
| --- | --- | --- |
| Redwood 36 | Wide pads with a slow, spread body, in the style of the Oberheim OB-6. | Two discrete oscillators, two CEM3310 envelopes, an SEM filter, a CEM3360 amplifier and an LFO. |
| Luna Moth 58 | A drifting pad that wanders through chaotic motion as the note holds. | A chaos generator (Whirlpool), a six-stage slope (Switchback), two Chameleon sound engines, a six-way filter (Dragonfly) and an amplifier. |
| Nightjar 54 | Bowed strings, arco and in ensemble. | An LFO, a bowed-string model (Gossamer, two of them), an estuary mixer, an ADSR envelope, a mixer and an amplifier. |

#### Basses and leads

| Instrument | What it sounds like | Built from |
| --- | --- | --- |
| Kestrel 32 | A mono sync lead in the style of the Pro-One. | Two CEM3340 oscillators, a CEM3320 filter, a CEM3360 amplifier, two CEM3310 envelopes, two Voice modulation modules and an LFO. |
| Bison 33 | Basses and leads with the fat body of the Minimoog Model D. | Three Hydra 41 transistor oscillators, two Hydra A42 looping envelopes, a Voice modulation module, a ladder filter and a CEM3360 amplifier. |
| Mammoth 34 | Deep bass pedals and drones from one mono voice. | Two Hydra 41 transistor oscillators, two Hydra A42 looping envelopes, a ladder filter and a CEM3360 amplifier. |
| Red Fox 57 | An acid bass with a squelchy diode ladder and slides. | A Foothills slope generator, two RC envelopes, a Lyrebird complex oscillator, a diode ladder (Ion F47) and a BA662 amplifier. |
| Kelp Forest 51 | A West Coast synth: bongo-like plucks and complex, random lines through a wavefolder and a low-pass gate. | A Dandelion random source, a Foothills slope generator, an LFO, a Lyrebird complex oscillator, a Lumen low-pass gate, an ADSR envelope and an amplifier. |

#### Keys, plucks and voices

| Instrument | What it sounds like | Built from |
| --- | --- | --- |
| Bluebell 52 | An electric piano with tine and reed tone and a tremolo. | An LFO, an estuary mixer, an ADSR envelope, two Driftwood struck-and-bowed models, a mixer and two amplifiers. |
| Ivory Gull 53 | A piano with hammer attack and felt-damped strings. | An ADSR envelope, a Gossamer modelled string, a Driftwood struck model, a mixer and an amplifier. |
| Loon 55 | A woodwind with breath and reed, like a clarinet or flute. | An ADSR envelope, two Bulrush blown-pipe models, a mixer and an amplifier. |
| Trumpeter 56 | A brass section with a fanfare attack. | An ADSR envelope, two Bulrush blown-pipe models, a mixer and an amplifier. |
| Ant Colony 59 | Keys play a cube: a generative, Cartesian sequence of plucks in a 3D pattern. | A Beehive 3D sequencer, two ADSR envelopes, a Chameleon sound engine, a six-way filter (Dragonfly) and two amplifiers. |
| Marsh Frogs 60 | Keys wake a chorus of generative bursts and formant arpeggios. | A Melody Walker wandering-melody generator, a Quad Phase LFO four-phase module, a Burst Gate burst generator, two ADSR envelopes, a Lyrebird complex oscillator, a two-tied filter (Twin Tied Filter) and two amplifiers. |

#### Celestial patches

| Instrument | What it sounds like | Built from |
| --- | --- | --- |
| Io 61 | A two-layer acid bass: the wheel moves between two 303-style waveforms, and a low Juno pulse takes its own path through a diode ladder. | A Juno-style DCO, an acid VCO (Ion 47), two RC envelopes, an IR3109 filter, a Vector mixer, a diode ladder and a BA662 amplifier. |
| Titan 62 | A fat three-oscillator bass: two beating saws through a transistor ladder, with a sub that starts in phase with each attack. | Two Hydra 41 transistor oscillators, a Hydra 42 pure discrete oscillator, two Hydra A42 looping envelopes, a Voice modulation module, a ladder filter and a CEM3360 amplifier. |
| Triton 63 | A twin-filter sync lead: the second oscillator is tuned a fifth above the first and the two filter generations open apart. | Two Rhea 48 gritty oscillators, a ring modulator, two BA662 amplifiers, a CEM3310 envelope, an RC envelope and two Korg35 filters (Rhea F48). |
| Mercury 64 | A hard-synced sync lead: a pluck bends only the slave oscillator, and the wheel holds the sweep up as the pluck dies away. | Two SSM2030 oscillators (driver and slave), two CEM3310 envelopes, a Voice modulation module, an SSM2040 filter and a CEM3360 amplifier. |
| Saturn 65 | An orbiting stereo pad: its two oscillators pass each other in stereo as their pulses widen and narrow, and pressure opens the low pass. | An LFO, an RC envelope, a CEM3310 envelope, a Juno-style DCO, a CEM3340 oscillator, two IR3109 filters, two CEM3360 amplifiers and a BA662 amplifier. |
| Neptune 66 | Swelling brass: two swells with different attacks, with a little triangle that keeps the centre when the upper layer opens. | An LFO, a Voice modulation module, two Swoop envelopes, a CEM3310 envelope, a discrete oscillator (brass), an SSM2030 (reed), an IR3109 and an SEM filter, and two CEM3360 amplifiers. |
| Europa 67 | A glass choir: two SEM filters, one a vowel and one a glass tone, fed from two oscillators through a vector mixer. | An LFO, two CEM3310 envelopes, two discrete oscillators, two SEM filters, a Vector mixer and a CEM3360 amplifier. |
| Vega 68 | Modular bells: two phase-reset oscillators give the third and fifth harmonics in the ring, a fast strike damps only the metal, and the fundamental rings on. | Two Hydra 42 oscillators, two Hydra A42 looping envelopes, a ring modulator, a BA662 hammer, a Hydra F42 band filter and a CEM3360 amplifier. |
| Kepler-16b | Twin keys: two voice chips of a binary system, where one filter closes as the other opens. | Two CEM3310 envelopes, an LFO, two CEM3394 voice chips, a Vector mixer and a CEM3360 amplifier. |
| Oberon 70 | A phase clav: a plucked, percussive note with a high-pass strike heard beside a slower, phase-shifted note. | A discrete oscillator, two CEM3310 envelopes, two Pole mixer filters (Mira F49), a BA662 click and a CEM3360 amplifier. |
| Helix 71 | A rotary organ: three continuously running footages and a short percussion stop, with the wheel speeding the rotation. | An LFO (rotor), three Hydra 42 oscillators, a Hydra A42 looping envelope, an RC envelope, a BA662 stop, a ladder filter and a CEM3360 amplifier. |
| Andromeda 72 | A vector pad: each key's path passes through four generations of oscillator, with MPE timbre and the wheel on different axes. | A Vector path, two CEM3310 envelopes, four oscillators (SSM2030, CEM3340, Juno-style DCO, discrete), a Vector mixer, a CEM3320 filter and a CEM3360 amplifier. |

#### Cabinets patches

| Instrument | What it sounds like | Built from |
| --- | --- | --- |
| Enceladus 81 | Three-VCO brass: a saw and a sharp pulse over a low triangle, with pink noise, and an accent that opens the ladder. | Three discrete oscillators, a noise source, a Spillway saturating mixer, a ladder filter, an RC envelope, a Geyser cycling envelope and a Headwaters amplifier. |
| Miranda 82 | Ring-mod reed: a triangle times its octave gives strong odd partials, and a short dry burst speaks before the reed swells. | Two discrete oscillators, a ring modulator, an IR3109 filter, an RC envelope, a Geyser cycling envelope and a Headwaters amplifier. |
| Nereid 83 | A tidal pulse pad: each key starts a repeating sweep of pulse width and pan. | A Geyser cycling envelope, a noise source, a discrete oscillator, a Spillway mixer, a ladder filter, an RC envelope and a Headwaters amplifier. |
| Pleiades 84 | Three-rank brass: two ranks at concert pitch and one an octave below, with the wheel moving the two pulses apart. | A Trident three-pitch bank, three Hydra 42 oscillators, two Hydra A42 envelopes, a Spillway mixer, a Hydra F42 ladder and a Headwaters amplifier. |
| Rigel 85 | Linear FM tines: the octave is struck against the fundamental through linear FM, and the wheel adds a third-harmonic modulator. | A Trident bank, three Hydra 42 oscillators, two Hydra A42 envelopes and two Headwaters amplifiers. |
| Hyperion 86 | Reeds and flute: a moving gap between two filters cuts a pair of reeds, and a held chord brings in a high flute. | A Trident bank, three Hydra 42 oscillators, an LFO, two Hydra A42 envelopes, a Hydra F42 gap filter and a Headwaters amplifier. |

#### Other instruments

| Instrument | What it sounds like | Built from |
| --- | --- | --- |
| Grain 24 | A granular synth that plays a sample cloud, from classic grains to glass, choir, tape strings, sub drone, bowed metal or your own sample. | The Grain module: a granular engine with Notes and Position inputs, and up to eight voices. |
| Homing Pigeon | Makes no sound of its own: it sends each track's notes to an outside synth over MIDI, on channel 1 to 16 or MPE. | The Homing Pigeon module: one MIDI output per track with a channel selector. |
| Vostok 87 | A howling duo lead: two raw oscillators beat against each other, and the wheel pushes the filter towards its howl. | Two Rhea 48 gritty oscillators, two RC envelopes, a Zorya F51 howling filter, a BA662 amplifier and an LFO. |
| Mimas 88 | A dirty logic bass: clocked oscillators into a filter of logic chips, driven into its ends; the wheel moves the pulse. | Two Juno-style DCOs, two RC envelopes, a Mimosa F52 logic filter (CD4069) and a BA662 amplifier. |
| Umbriel 89 | An undertone choir: the played tone with a fourth and fifth below, through two fixed filters like formants. | A Kraz 54 gas-tube oscillator, an RC envelope, two Nunki F53 vocal diode-bridge filters and a BA662 amplifier. |
| Voices | Not a sound of its own: the note allocator every patch starts from, with up to eight voices, glide, legato and per-voice outputs for pitch, gate, velocity, pressure and timbre. | The Voices module, with 1 to 8 voices, glide in milliseconds and a legato switch. Every instrument above uses it as its first module. |

## Preamp

### Preamp

Every mixer channel has a **Clean** preamp, the first thing the channel does to its input. It sits on the **TONE** page of the sidebar, in the **PRE** box beside the channel fader, and in the mixer strip next to the fader. The channel desk runs in this order: the preamp (with its **DRIVE** and **IRON**), then the channel EQ (the four bands, or an old equalizer when one is chosen), then the channel's own **TRIM**, level and pan, sends and inserts. Clean is the default and does nothing: with **IRON** at Off, the channel passes the signal through unchanged at any **DRIVE** setting. Pick one of the 13 circuits below to add colour, and **IRON** to add a transformer on top.

| Model | Modeled after | What to expect |
| --- | --- | --- |
| **Clean** | Nothing. Direct, no coloration | The default. Passes the signal through unchanged, even with **DRIVE** up |
| **Triode** | 12AX7 in a common-cathode stage | Single-ended tube. Warm, rounded distortion that builds with **DRIVE**, and the tube settles back after a loud hit |
| **Pentode** | EF86 screen-grid pentode | Steadier screen than a triode, with a firmer, more even overdrive. Also tube recovery |
| **Class A** | Single-ended silicon transistor, 24 V | Clean-running transistor stage. Gentle, even colour that stays fairly steady as **DRIVE** rises. Its response changes a little with temperature |
| **Germanium** | Leaky vintage germanium transistor | Soft, leaky and dark. Gives way earlier than the others, and its character moves with temperature |
| **JFET** | Self-biased junction FET | High-impedance, with a soft, slightly asymmetric bend when driven hard |
| **Op-amp** | High-gain IC op-amp | Tight and neutral. Stays clean for longer and then clips more sharply |
| **Push-pull** | Balanced dual-triode output | Two tubes in balance. Less even-order colour than a single triode, with tube recovery |
| **Class AB** | Complementary crossover transistor pair | Crossover bend at low levels, then a firmer push. Changes a little with temperature |
| **Discrete** | Asymmetric discrete transistor gain | Transistor gain stage with an uneven bend, so the two halves of the wave are not treated alike |
| **Cascode** | Stacked dual-triode cascode | Two tubes stacked: a tighter, more forceful tube sound, with tube recovery |
| **1073 Class-A** | Three-stage British Class-A transistor preamp (BA283-inspired) | Three discrete stages in a row. Full, forward colour that changes a little with temperature |
| **2520 DOA** | Bipolar differential-pair discrete op-amp (2520-inspired) | Discrete op-amp built from a differential pair, with a more solid, controlled top end |
| **Vari-Mu Tube** | 6386 remote-cutoff dual triode | Gain falls as the signal gets louder, so loud hits squash more than quiet ones. Tube recovery |

The table lists the 13 circuits in the app (`src/fx/studio.zig`). Clean is the 14th choice in the PREAMP menu.

### Controls

| Control | What it does | Range or choices |
| --- | --- | --- |
| **PRE** (PREAMP) | Chooses Clean or one of the 13 circuits. Opens a picker with a one-line hint for each | Clean, Triode, Pentode, Class A, Germanium, JFET, Op-amp, Push-pull, Class AB, Discrete, Cascode, 1073 Class-A, 2520 DOA, Vari-Mu Tube |
| **DRIVE dB** | How hard the circuit is driven. Shown as "DRIVE" at 0 and as "+x.x" above that. Does nothing while PRE is Clean and IRON is Off | 0 to +30.0 dB, in steps of 0.1 |
| **IRON** | Puts a transformer core and winding in front of the circuit (in the same chain). Gives a magnetic, slightly darker, self-limiting colour | Off, Nickel, Steel |
| **TRIM dB** | Output trim after the preamp, for setting the level it hands on | −36.0 to +24.0 dB, in steps of 0.1 |
| **On/off** | With PRE at Clean and IRON at Off, the stage is bypassed and the channel is transparent at any DRIVE setting. Any other choice turns the preamp on; the strip lights brass and the PRE box shows the model name | Clean with Iron Off = bypass |

**IRON settings.** Nickel has a lighter core with a top end that opens to about 40 kHz. Steel has a heavier core that gets pulled harder, with more drag and a darker top at about 27 kHz.
### How it differs from Glowworm and the Old equalizers

Glowworm is a separate device on the rack (`src/fx/preamp.zig`), not a mixer control. It uses the same 13 circuits, the same iron transformer and the same curves as the channel preamp (both files state that they share this code), but it puts a transformer before and after the stage, can stack up to three stages, can feed the output back, has its own mains hum, hiss and low-cut, and its DRIVE runs from −12 to +48 dB. The channel preamp is the cheaper, zero-latency version of the same circuit, with no hum or hiss and a DRIVE range of 0 to +30 dB.

The Old equalizers replace the channel's four-band EQ, not the preamp. They are chosen on the TONE page with Desk EQ, and they are not preamps. The preamp and the equalizer can be used together.

### Limits

- The circuit list in `Docs/vintage_preamps.md` is a research plan with different names (PRE 1935 through PRE Lab, 20 modules). It does not describe what ships, so the table above takes its names from `src/fx/studio.zig`, not from that document.
- The document says its circuits are reduced surrogates, not validated models of specific tubes, transistors or op-amps (for example the pentode is "an original reduced pentode surrogate", the discrete model is "a simplified forward-active model with approximate saturation", and the op-amp is "a static feedback amplifier surrogate").
- The document says the saturation values are illustrative, and that a generic triode equation will not reproduce a 6386 variable-mu tube. The app's Vari-Mu entry is a dedicated circuit, but it has not been checked against a real unit.
- Nothing in the document or the source has been listened to or compared with hardware. Every "what to expect" line above describes the designed behaviour, not a measured one.
- Glowworm's header says it has nine kinds of stage, but its CIRCUIT menu uses all 13 names. Which is right has not been confirmed.
- The channel preamp's "same circuit" claim is taken from the header comment of `src/rack/desk_eq.zig`; the shared code is in `src/fx/studio.zig`, which I read, but the two behaviours have not been compared on audio.

## Vocoder and voice

### Vocoders and voice

A vocoder splits a voice into bands of frequency, follows how loud each band is over time, and uses those levels to shape a second sound, the carrier. The result keeps the words of the voice while the carrier supplies the tone. Symbiosis has two vocoders. **Larynx P05** is a channel vocoder with a choice of carriers, a bank of 4 to 40 bands and a noise hiss for consonants. **Magpie P09** is a vintage-style vocoder with four filter banks, a chorus ensemble and a choice of chords for the carrier. For talking boxes, pitch-following and other voice tools, see the voice family below: Howler Monkey, Philomel, Chorale, Kelpie, Still Water and Foghorn.

### Larynx P05

Inputs: In (audio, the carrier when it is set to Input), Voice (audio, the modulator), Pitch (cv). Output: Out (audio).

| Setting | What it does | Range or choices |
| --- | --- | --- |
| CARRIER | Chooses the sound that the bands shape: the Input itself, Noise, or a bank of Saws. | Input (default), Noise, Saws |
| BANDS | Number of filter bands the voice is split into. More bands give more detail and more cost. | 4 to 40, default 20 |
| LOW HZ | Lowest frequency of the band spread. | 40 to 1000 Hz, default 90 |
| HIGH HZ | Highest frequency of the band spread. | 1000 to 16000 Hz, default 9000 |
| FORMANT | Shifts all the bands up or down, which changes the apparent size of the voice without changing pitch. | -24 to 24 semitones, default 0 |
| BANDWIDTH | Width of each band. Wider bands sound smoother, narrower ones more robotic. | 20 to 300, default 100 |
| ATTACK | How quickly each band's level rises when the voice gets louder. | 0.1 to 100 (ms scale as shown in the list), default 4 |
| RELEASE | How quickly each band's level falls after the voice gets quieter. | 1 to 2000, default 60 |
| DEPTH | How strongly the voice controls the carrier. At 0 the carrier passes unchanged. | 0 to 100 %, default 100 |
| HISS | Amount of noise mixed in for unvoiced consonants such as s and t. | 0 to 100 %, default 25 |
| NOTE | The pitch of the carrier when no Pitch cv is patched. | 12 to 84 (MIDI note), default 45 |
| OUT DB | Output level. | -24 to 24 dB, default 0 |
| MIX | Dry and processed balance. | 0 to 100 %, default 100 |

**How to use it.** Start with CARRIER on Saws and NOTE set to the key of the song; play a sung or spoken voice into In or Voice and raise DEPTH. For a clearer, more intelligible result use more BANDS and a narrower BANDWIDTH; for a softer result lower BANDS and raise RELEASE. Use HISS to bring back the s and t sounds that a band vocoder loses. Patch a pitch source to Pitch to make the carrier follow a melody, and use FORMANT to move the voice between small and large throats.

### Magpie P09

Inputs: In (audio, the voice), Carrier (audio, used when CARRIER is External), Pitch (cv). Output: Out (audio).

| Setting | What it does | Range or choices |
| --- | --- | --- |
| MODEL | Chooses one of four filter banks, each with its own number of bands, frequency range and filter width. | Strings 10 (default), Pocket 20, Matrix 16, Studio 20 |
| CARRIER | Chooses the sound the bands shape. External uses the Carrier input; the others are built in. | External, Strings (default), Saw chord, Pulse buzz, Whisper (breath-like) |
| FORMANT | Shifts the bank up or down in semitones. | -24 to 24, default 0 |
| NOTE | Pitch of the built-in carrier. | 24 to 84 (MIDI note), default 48 |
| ATTACK | How quickly the bands open when the voice gets louder. | 0.1 to 50 (scale as shown in the list), default 1.8 |
| RELEASE | How quickly the bands close again. | 5 to 1500, default 55 |
| SIBILANCE | Amount of hiss that replaces the carrier on consonants. | 0 to 100 %, default 40 |
| SPREAD | Stereo spread of the bands between left and right. | 0 to 100 %, default 65 |
| ENSEMBLE | Depth of the three chorus lines behind the bank. | 0 to 100 %, default 45 |
| HOLD | Freezes the bands where they are: the voice no longer opens them and SIBILANCE is off. | Off (default), On |
| COLOR | Colour of the output circuit: a clean path or one of four models of the time. | Clean, Class A (default), Triode, Vari-mu, Germanium |
| OUT DB | Output level. | -24 to 24 dB, default 3 |
| CHORD | Notes the carrier plays. Carrier uses the carrier's own notes; Song follows the chord of the song. | Carrier (default), One note, Octave, Fifth, Major, Minor, Fourth, Major 7, Minor 7, Minor 9, Song |
| PATCH | Which voice band opens which carrier band. Changes the vowel colour. | Straight (default), Two up, Two down, Mirror, Pairs, Halves |
| BRIGHT | Tone of the bands: low values are darker, high values brighter. | 0 to 100 %, default 50 |
| GLIDE MS | Time the carrier takes to slide between notes. | 1 to 2000 ms, default 10 |
| MIX | Dry and processed balance. | 0 to 100 %, default 100 |

**The four banks.** Strings 10 has ten broad bands between 110 Hz and 5.4 kHz, the widest and warmest. Pocket 20 has twenty bands between 100 Hz and 7.5 kHz, closer to a pocket-sized machine. Matrix 16 has sixteen bands from 80 Hz to 8.2 kHz with sharper filters. Studio 20 has twenty narrow bands from 75 Hz to 9.5 kHz, the most detailed and the most sibilant.

**PATCH.** Each band of the voice is connected to a band of the carrier. Straight keeps each band with its own, Two up and Two down move the connection two bands along, Mirror reverses the order, Pairs joins neighbours, and Halves joins a band to the one halfway across the bank. Listen to each in turn: the vowel colour changes while the words stay clear.

**HOLD.** On holds the bands at their current levels, so the sound stays where it was when the switch was turned on, and consonant hiss is turned off. Use it to freeze a vowel or to keep a chord sustained while the voice stops.

**CHORD.** Chooses the notes the carrier plays from NOTE upwards. Song follows the chord of the song when a song is playing, and the chord changes with it.

### Voice effects

| Device | What it does | Key controls |
| --- | --- | --- |
| Howler Monkey (talk box) | A talk box built from a driver, a tube and a mouth of twelve pipes. The mouth is shaped by the voice at the side jack or by vowels. | MODEL, DRIVER, TUBE, MIC, DRIVE DB, TUBE CM, MOTION, VOWEL A |
| Philomel P11 (Nightingale) | Tunes a voice in real time, moving each pulse to the nearest allowed note. | FOLLOW, KEY, SCALE, AMOUNT, GLIDE MS, HUMAN |
| Chorale P12 (Dawn Chorus) | Adds four more singers at chosen intervals in the scale, key or chord of the song. | FOLLOW, KEY, SCALE, LEAD, SINGERS, TIGHT, HUMAN |
| Kelpie P13 | Changes the voice into a disguise: robot, whisper, monster or chipmunk. | CORDS, TUNE, NOTE, SHIFT, KEY |
| Still D17 (Still Water) | Voice care: levels the voice, reduces sibilance, breath and plosive pops. | RIDE, GOAL DB, ESSES, ESS HZ, BREATHS, POPS |
| Foghorn X21 | Makes the voice sound from afar: telephone, radio, megaphone or intercom. | MODEL, DRIVE DB, TONE, CODEC, SQUEEZE, NOISE |

### Limits

- Nobody has listened to Larynx, Magpie or any of the voice effects by ear yet; the numbers are chosen, not measured against hardware.
- The vocoder research document (Docs/vocoder.md) is a design study. Its figures and formulas are not all in the code; this section describes only the devices.
- Howler Monkey vowel resonances are averages of Peterson and Barney (1952), as the source says; their sound has not been judged by ear.
- Magpie's device description says "vintage" and names its models after 1970s machines, but it is built from chosen numbers, not from a measured circuit.
- Larynx's source file names the device "Ventriloquist" internally; the catalogue shows it as Larynx P05.
- The ATTACK and RELEASE values in the parameter list are shown on a different scale from the code (the list shows about a tenth of the code value); the list values are what the owner sees.
- Magpie's GLIDE MS, MIX and BRIGHT are present in the code and in the parameter list; the table above uses the list values.
- Tests cover the parameter setup, not the sound. Nothing has been run in a real song or on a real voice recording in this section.
- Magpie's ensemble, sibilance and HOLD behaviour are described from code comments and the source, not from listening.

## Licence

Symbiosis is [AGPL-3.0](LICENSE). Grain's sources are [Apache-2.0](src/grain/LICENSE). The [CLAP](src/rack/plugin/CLAP-LICENSE.txt) and [VST3](src/rack/plugin/VST3-LICENSE.txt) interface definitions are MIT. Pure Data is by Miller Puckette and others, under [its own BSD licence](https://github.com/pure-data/pure-data/blob/0.57-1/LICENSE.txt), also in the app. MTS-ESP is by ODDSound, under [a licence that allows any use](https://github.com/ODDSound/MTS-ESP/blob/main/LICENSE). The app contains its library `libMTS`, which its maker publishes without source. The typeface has [its own licence](src/app/assets/FONT-LICENSE.txt). Score signs come from Bravura under the [SIL Open Font License](src/app/assets/SIGNS-LICENSE.txt). Words come from the CMU Pronouncing Dictionary and WordNet, each with [its own licence](src/words/WORDS-LICENSE.txt). The Watershed network is not part of Symbiosis. Its authors release it under the [MIT licence](https://github.com/ArchiMickey/SubRoformer/blob/main/docs/checkpoints.md), but some training songs are not free for commercial use. [The report](Docs/STEM_SEPARATION.md) has more.
