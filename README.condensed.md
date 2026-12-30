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
| **Channel and tone** | Confluence (console), Glowworm (preamp, nine circuits), Lodestone (tape), Transient, Color (tubes and iron), Hearth (saturation) |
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

## Licence

Symbiosis is [AGPL-3.0](LICENSE). Grain's sources are [Apache-2.0](src/grain/LICENSE). The [CLAP](src/rack/plugin/CLAP-LICENSE.txt) and [VST3](src/rack/plugin/VST3-LICENSE.txt) interface definitions are MIT. Pure Data is by Miller Puckette and others, under [its own BSD licence](https://github.com/pure-data/pure-data/blob/0.57-1/LICENSE.txt), also in the app. MTS-ESP is by ODDSound, under [a licence that allows any use](https://github.com/ODDSound/MTS-ESP/blob/main/LICENSE). The app contains its library `libMTS`, which its maker publishes without source. The typeface has [its own licence](src/app/assets/FONT-LICENSE.txt). Score signs come from Bravura under the [SIL Open Font License](src/app/assets/SIGNS-LICENSE.txt). Words come from the CMU Pronouncing Dictionary and WordNet, each with [its own licence](src/words/WORDS-LICENSE.txt). The Watershed network is not part of Symbiosis. Its authors release it under the [MIT licence](https://github.com/ArchiMickey/SubRoformer/blob/main/docs/checkpoints.md), but some training songs are not free for commercial use. [The report](Docs/STEM_SEPARATION.md) has more.
