# Symbiosis

A DAW music workstation for macOS, Windows, Linux and Custom Hardware.
The [performance roadmap](Docs/DAW_FEATURE_COMPLETENESS.md) puts the musician in control of timing, dynamics and arrangement. [Chrono Players](#chrono-players) learns from your own MIDI on this computer. Stem separation and [experimental mix review](Docs/LOCAL_MIX.md) also run locally and are optional.

See [the feature proposals](Docs/FEATURE_PROPOSALS.md) for reviewed ideas for
the DAW's next production, arrangement, performance, and workflow features,
and [feature readiness](Docs/READINESS.md) for what is done, untried and missing.

![The grid: a browser at the left, tracks with clips and a mixer in the middle, Vela 08 below](src/app/assets/grid.png)

- **A grid and a timeline** with the same tracks: launch clips, lay them out by hand, or play the song in the grid and have it written down
- [**Set lists and stage view**](#set-lists-and-stage-view) for cueing a whole show by keyboard or pedal, with count-ins, lyrics and a backup mix
- [**DJ decks**](#dj-decks) for two, four or six players, a searchable music library, custom effect chains and live remix capture
- [**MPE**](#mpe-and-per-note-expression) to record and edit pitch, pressure, timbre, slide and release separately for each note
- **MIDI tracks** with a built-in sequencer, a piano roll, MIDI effects including [MIDI Control](#midi-control), eight [programmable sequencers](#motion) and instruments.
- [**Aftertouch**](#aftertouch) of the whole keyboard and of each key, for instruments, plug-ins, clips and mapped knobs
- [**Recall and timing**](#recall-and-timing) to keep notes or sound after playing them, without having pressed record, or copy the feel of one performance to another
- **MIDI devices** that play the tracks, turn any knob on the screen, follow the song or lead it
- [**Ableton Link**](#ableton-link) to keep the song and DJ decks in time with other players on the local network
- [**Synths outside**](#instruments-outside-the-computer) as instruments of a track: notes to one device and channel, and the sound back in time with the song
- **Grids and mixers** with built-in control surface profiles and a workshop to build your own
- **A tracker** for the same clips: rows and columns written with the keys, with chance, retriggers and a start point for the sampler on every note
- **A score** for the same clips: write on staves with the mouse or the keys, and take the notes to other programs and back as MusicXML or MIDI
- **Chords** for the whole song, by name, from the scale, out of a clip or proposed, with an effect that keeps any track in tune with them
- **Lyrics** with syllables, meter and rhymes as you write, laid on the notes of a melody or given a new one, and in large letters on a stage while the song plays
- **An Xbox controller** writes and changes the notes of a clip, and goes through its loop bar by bar
- **Audio tracks** that follow the tempo, record from other tracks or from outside, and put the best parts of several takes together
- [**CV In**](#cv-in) and [**CV Out**](#cv-out) for modular instruments, with eight output buses and [automatic oscillator tuning](#oscillator-tuning)
- **Audio interfaces** with up to 256 inputs and 256 outputs, with direct routing to 128 stereo pairs where supported
- **[MIDI hardware stacks](#midi-hardware-stacks)** play a local instrument and up to three external instruments from one track
- [**Mixing**](#mixing) with four VCAs, three mix scenes, two headphone mixes and a control room
- **Groups** of tracks with one fader, one mute and the same effects for all of them
- **Watershed**, which separates a recording into voice, drums, bass and the remaining instruments
- **Starling P06**, which hears the notes in a sound and writes them down, or plays an instrument with them while you sing
- **Automation** of every knob, fader, send and wheel, drawn with the mouse or recorded while you turn it
- **73 audio effects**, return tracks, and 48 pads for 24 drum synths and Wolf 16 samplers
- **Plug-ins** as Audio Units, CLAP and VST3, with a patch bay that gives any of their settings, meters and extra sounds a jack in the rack, four snapshots to move between, and 157 Symbiosis instruments and effects available in other programs
- **Macros** that turn many knobs at once, **zones** that split and layer instruments, and **presets** for every device
- **Export** of the song, of scenes and clips or of a live set as WAV, AIFF, FLAC or M4A, in one file or track by track
- [**DAWproject**](#dawproject-exchange) to move a song between DAWs, with a preview of which parts transfer
- **Earlier versions** of the song, kept while you work, to look at and to go back to
- **[Motion](#motion)** with drawn envelopes, particle physics, chaotic and evolving patterns, MIDI generators and Capture to Clip
- **A rack** of oscillators, filters and vintage circuits that you connect as you like
- **Proteins**: devices that you build yourself in the lab, from blocks and cables or as text, while the song plays

```sh
zig build -Doptimize=ReleaseSafe   # zig-out/Symbiosis.app, needs Zig 0.17.1
zig build run                      # open the window
zig build test                     # every test
zig build test-graph               # offline graph and worker correctness checks
zig build bench-graph -Doptimize=ReleaseSafe  # graph compiler and six decks, no device
zig build bench-scheduler -Doptimize=ReleaseSafe  # offline serial and worker timings
zig build plugins -Doptimize=ReleaseFast   # the devices as plug-ins for other programs
zig build player -Dtarget=x86_64-windows   # Windows playback
zig build player -Dtarget=aarch64-linux-gnu -Doptimize=ReleaseSafe   # Linux performance player
```

The macOS app uses Apple's Command Line Tools and fetches [Ableton Link 4.1.1](https://github.com/Ableton/link/tree/Link-4.1.1) and Asio on the first build. Use `zig build -Dlink=false` to build without those dependencies.

It opens with a small song to play with. **File > New** gives you two empty MIDI tracks and two audio tracks.

The [real-time scheduling and hardware guide](Docs/Realtime_Scheduling.md) includes an executable multicore experiment, Rust Dragon pedal builds, Linux project packaging and a mini-PC image recipe. Run `zig build test-realtime test-pedal test-appliance` to check these targets without opening an audio device.

The [Linux player setup](Docs/PLATFORMS.md#linux-performance-setup) covers live inputs, recording, ALSA MIDI, touch and hardware controls. Try `symbiosis-player Docs/Cabinets.symbiosis --paused --midi-in virtual` on Linux, then connect a keyboard to **Symbiosis In**.

## Settings

Press **⌘,** or choose **Symbiosis > Settings…**. You can also click **SETTINGS** at the bottom of the window. **Done** or **Esc** returns to the workspace you were using. Unlock the view first if the performance lock is on.

![Preferences showing simulated audio devices, track outputs and the five settings pages](src/app/assets/preferences.png)

| Page | What to set up |
| --- | --- |
| [Audio](#audio-interfaces) | Pick an input and output by name or follow the macOS defaults. Set the buffer, sample rate, main and cue outputs, recording channels and CV connections. |
| [MIDI](#midi-devices) | Choose what each port plays, controls or syncs. Set timing offsets, takeover and controller surfaces. **RESCAN MIDI** checks for newly connected devices. [MIDI Learn](#midi-learn) captures banks of controls. |
| [DJ Music](#prepare-a-set) | Add collection folders, including subfolders, and **RESCAN** after adding music. |
| [Plug-ins](#plug-ins) | Add trusted folders containing VST3 or CLAP bundles. **RESCAN** also retries plug-ins that previously failed to open. |
| [DRUM CANYON](#drum-canyon) | Add kit and sample folders to **Drum samples** in the browser. Use **REFRESH** after changing files on disk. |

On any folder page, use **+ ADD FOLDERS** or drop folders from Finder. Each list holds up to 64 folders. Symbiosis checks saved locations in the background when you open a page. You can switch pages or close Settings while a drive says **CHECKING**. **FINDER** opens a connected folder. **REMOVE** takes a folder off the list without deleting any files. Disconnected drives stay listed. Reconnect the drive and rescan or refresh.

Changes apply immediately. Symbiosis stores these lists in `~/Library/Application Support/Symbiosis/folders.json` alongside `audio.json` and `midi.json`. The lists are shared across songs on this Mac. A project cannot add a plug-in search folder.

## The window

| Part | What is there |
| --- | --- |
| Browser, left | Folders with instruments, drums, drum samples, MIDI effects, audio effects, modules, plug-ins, your sounds and your songs |
| Grid, middle | A column for each track with its clips, its effects and its channel of the mixer. Returns and the master are at the right |
| DJ, middle | [Decks A–F](#dj-decks), a crossfader, cues, loops and your library. Each deck has its own audio track |
| Timeline, middle | The same tracks one below the other, with the clips that make the song. See [The timeline](#the-timeline) |
| Below | The open **clip** as a pattern, a piano roll, a tracker or a **score**, and what moves with it, the **chords** and the [**lyrics**](#lyrics) of the song, the **devices** of the open track, the [**mix**](#mixing), the **MIDI** devices, the [**audio interface**](#audio-interfaces), the **export**, or the **versions** of the song |
| Top | Play, record, the tempo and whose clock it follows, the metronome, the lane that you play into, map mode, [view buttons and the performance lock](#views-and-performance-lock). The two lamps on **MIDI** show what comes in and what goes out |

Drag the edge above the lower part to give it more room. **BROWSER** and **DETAIL** at the bottom close the browser and the lower part.

**Drag something from the browser to where it should play**, or double-click it to put it on the open track.

- An **instrument** goes on a MIDI track and takes the place of the one before it. MIDI effects stand in front of it, audio effects behind it. A line shows where something would go.
- A **sound** becomes a clip on an audio track. On a MIDI track it becomes a sampler, and on a drum pad a drum. Files from the Finder work the same way.
- Dropped **beside the tracks**, it gets a track of its own.
- A click on a sound plays it, unless you switch off **▶** beside the search field. **+ Add a folder** adds more places to look for sounds.
- Beside a name, the browser says what it is. The search knows that and the usual words too, so `compressor` finds Boa D01 and `drum rack` finds DRUM CANYON.

### Views and performance lock

The master header keeps **GRID**, **TIMELINE**, **RACK** and **LAB** in reach. Use the buttons beside them or the **View** menu to give a performance or an edit more space. The song and live decks keep playing as you switch.

| Button | Shortcut | Layout |
| --- | --- | --- |
| [**CLIP**](src/app/assets/clip-view.png) | ⌥⌘1 | Expand the editor for the selected Grid clip or Timeline block. The first pair of arrows changes tracks. The second pair moves between scenes or blocks. Grid clips have launch, stop and scene buttons. |
| [**SESSION**](src/app/assets/session-view.png) | ⌥⌘2 | Fill the window with the clip grid, tracks, mixer and scene launchers. |
| [**DJ**](src/app/assets/dj.png) | ⌥⌘3 | Show the [decks and library](#dj-decks). |
| [**STUDIO**](src/app/assets/grid.png) | ⌥⌘4 | Return to the previous page with its browser and detail panel settings. |
| [**CONTROLS**](Docs/Controls.md) | ⌥⌘8 | Build four banks of eight controls, play macros, mix tracks and edit steps. |
| **LOCK** | ⌥⌘L | Hold the current view for a performance. Click the yellow **LOCKED** button or use the shortcut again to change views. |

Lock blocks page changes from the header, shortcuts, controller navigation and dragging over a page. It also blocks browser and detail toggles. You can still edit the project, launch clips, play instruments, operate the mixer and control the decks. The lock belongs to the window and starts off when the app opens.

**Resize the editor** by dragging the divider above its tabs, including in the expanded Clip view. Double-click the divider to switch between **MAX** and **SPLIT**. **MIN** leaves the smallest usable editor, **SPLIT** restores the height you chose for that tab, and **MAX** gives the editor the available space. The window remembers each tab's height as you work. The arrow at the far right closes the panel or returns from Clip to Studio. **LOCK** protects the divider and size buttons too.

### Custom controls and macros

Open the [Controls starter project](Docs/Controls.symbiosis) and press **⌥⌘8**. Choose a slot in **MY BANKS**, then tap a device parameter or press **LEARN** to pick a knob in the rack. **+ MACRO BANK** fills an empty bank with eight macros. Use **+ LINK MACRO** to move several parameters with one gesture.

**PIN TO GRID** puts a [movable bank over Grid and Session](src/app/assets/controls-bubble.png). Lock the view to protect its position and assignments while you play. **MIXER** and **STEPS** remain available inside Controls. The [performance guide](Docs/Controls.md) covers editing, MIDI mapping and using the same banks on a Linux touchscreen.

### Windows and multiple displays

Open **Window** in the macOS menu bar. All three windows share playback, recording and the same project. You can use them on one screen or move them to separate displays.

| Window | Shortcut | What you can do |
| --- | --- | --- |
| [**Mixer Window**](#mixer-window) | ⌥⌘5 | Open the large faders, channel EQs, preamps, sends and inserts alongside your clip or arrangement. **Space** starts or stops playback. |
| [**Stage Display**](src/app/assets/stage-display.png) | ⌥⌘6 | Give performers a read-only display with timed lyrics, tempo, bar and beat, key and [set-list cues](Docs/STAGE.md). It opens on the next screen the first time, if one is connected. |
| **Main Window** | ⌥⌘7 | Return to the project. Grid, Timeline, Rack, Lab, Clip, Session, DJ, Studio and Controls remain here. |

- **Move to Next Display** moves the active Symbiosis window. To move a single isolated plug-in editor, drag its title bar to the other screen. **Bring All Windows Back** gathers the project, Mixer, Stage Display and open plug-in editors on the primary screen. If a screen disconnects, Symbiosis checks whether you can still reach each window's title bar.
- Choose **Save Window Layout 1**, **2** or **3** to remember the sizes and positions of the project windows and which ones are open. Recall them with **⌃⌘1**, **⌃⌘2** or **⌃⌘3**. Layouts stay on this Mac. Plug-in editors remember their own positions separately. Leave full screen before saving or recalling a layout.
- **⌥⌘L** locks or unlocks the active project window. A lock prevents closing that window and recalling a layout. Lock the **Main Window** to block New, Open and DAWproject imports, including Finder drops. Mixing, playback and saving stay live. **⌘W** closes an unlocked window. Closing the main window exits Symbiosis. **⇧⌥⌘L** toggles the lower part of the main window.
- When **Set List** is open, **Space** in the Mixer launches the prepared section or stops playback. The count-in, ending and external clock rules are the same as in the main window. Stage Display shows queued repeats and follows later sections during **CONTINUE**.
- Standard Edit commands go to the focused window. A plug-in text field can accept **Cut**, **Copy** or **Paste** without changing a clip in the background.

### Clips and tracks

- **▶** on a clip launches it on the next bar, **▶** in the Master column launches a whole row, and **■** ends a track.
- Double-click an empty place for a new clip. Drag a clip to move it, and hold **Option** to copy it.
- The arrows walk through the grid. Double-click the head of a track to see its modules in the rack.
- In the mixer, the number switches a track off, **S** plays it alone, **A** to **D** send it to the returns, and the dot of an effect switches the effect off. Double-click a knob or a fader for its initial value. **Shift** makes them ten times finer. **READ** is about [automation](#automation).
- Up to **256 tracks** share the project, including MIDI, audio, groups, returns and frozen backing tracks. Each has 16 clip slots. The master is separate. Check [performance and track limits](#performance-and-track-limits) when building a large session.

### Row keys, tempo and Chrono

Click **ROW** beside the launch arrow in the Master column. When a row has a tempo, the same button shows its BPM. In Clip, use **ROW / CHRONO** or the **CHRONO** tab. Opening a row leaves playback alone. The arrows at the top move between tracks and scenes.

- **ROW KEY** sets the root and scale for the generated parts across the row. Use the minus and plus buttons to change either value. Switch the key off to return to the individual styles. Recorded notes, hand-edited steps, drums and audio keep their pitches.
- **ROW BPM** sets a tempo from 40 to 240. Drag the number vertically or use minus and plus. Hold Shift for hundredths. **PLAY ROW** takes the tempo immediately when stopped or at the next bar during playback. Launching one clip leaves the tempo alone. A row with **BPM OFF** continues at the current tempo. MIDI clock, Link, host sync, Stage and a Timeline tempo map take priority during playback. The tempo that a row brings is part of playing, not a step in the undo history: **⌘Z** takes back your last edit and leaves the tempo, also while a row still waits for its bar. A tempo that you set by hand is a step as before.
- **COPY SET** copies the key, BPM, chord-follow choice and each track’s row override. Select another scene and click **PASTE SET** to reuse them with its existing clips. **DUPLICATE ROW** copies those settings and every clip into the next unused row. Rows with settings alone count as used.
- **FOLLOW CHORDS** follows the song progression in **EDIT CHORDS**. The row key transposes the progression from the song tonic for that row. The song chords stay available in their original key for other rows. Inside a loop on the Timeline the row hears the chords of the bars that play, each time the loop comes round, and the playhead of the Chords tab stays in the loop with it.
- **⌘J** places the row on the Timeline. The blocks keep a copy of the current key and followed chords. An enabled row BPM writes a tempo change at the start of the row. Exporting a sequence of scenes uses each row's BPM for its duration and markers. Where launching a row would leave the tempo alone, as under Link or with tempo changes on the Timeline, the exported rows also keep the tempo that you hear. Arranged blocks follow the cables too: if the instrument later listens to another output of the track, the blocks play for that one, as the clips of the grid do.

[**Chrono’s track overview**](src/app/assets/chrono-tracks.png) opens from **ROW**. It fits one step strip per visible MIDI track and leaves out audio, groups and returns. Use the wheel or **PREV** and **NEXT** to reach more tracks. Click a track name to assign its part. Click **+ NEW CLIP** to fill an empty slot.

- With **SONG** selected, choose **MELODY**, **BASS**, **CHORDS** or **DRUMS** to set the track’s part across the song. This changes what the sequencer plays. Your recorded notes stay in place.
- For a change in one scene, choose **ROW** and a different part. **USE SONG** clears that override. For example, a track can play bass throughout the song and switch to melody in the bridge.
- **AUTO** uses the clip’s own lanes and mutes. The overview picks one lane to show from the clip and the instrument wiring, including drum tracks. Other active lanes keep playing.

Choose [**EDIT CLIP**](src/app/assets/chrono.png) for all four lanes in pages of 16 steps. **TRACKS** brings back the overview. Click a generator name to browse the library, or use its arrows. Choose a lane to set its rhythm and groove. The Chords lane also offers chord formulas.

- Click a step to put in a note or rest. Double-click to return to the generated step. **SELECT** lets you inspect and adjust pitch, velocity, gate, probability and hits without switching a step on or off.
- **LOCK** protects an edited step when **LANE AUTO** returns the rest of the lane to its generator. **STEP AUTO** resets a single unlocked step. **M** mutes a lane. **SEQUENCER** switches the pattern off while your played notes keep sounding.
- In the Clip overview or the selected Chrono lane, Melody and Bass each have their own **FOLLOW** and **OWN** control. Adjust the note or scale to give that lane an independent key. Click **OWN** to follow the shared key and chords again.

### Chrono Players

Select a MIDI idea in the grid, open **ROW / CHRONO** and click **PLAYERS**. The first preview stays outside your song. Try a short bass phrase with an interesting rhythm, then listen to how a chord part and drums respond to it.

![Chrono Players with the selected clip, player roles and piano roll previews](src/app/assets/chrono-players.png)

1. Use the arrows beside the source name to select another MIDI clip in this row. **LEARN** refreshes the preview after an edit. The player reads the first pass of played notes, favorite chord triggers, repeats and enabled sequencer lanes. Notes count individual attacks. Pulses count sixteenth-note positions containing attacks. The gold bars show the average velocity at each of those positions. The chord labels show the active song progression or the player's estimate.
2. **TRACKS** uses the other visible MIDI tracks. It starts from the song and row assignments, active lanes and instrument wiring. Click a part to cycle through Melody, Bass, Chords, Drums and **KEEP**. Keep copies the existing clip into the new row. **NEW BAND** adds instruments when you write the row. Choose the number of parts and use **SKIP** to leave one out. Further takes reuse the new instruments.
3. Adjust **DENSITY** for more or fewer attacks, **VARIATION** for more departures from the source, and **FEEL** for how closely timing follows your playing. At zero Feel the attacks land on the grid. Hold Shift for smaller steps. Change **TAKE** to explore another repeatable variation. To direct the harmony, set **ROW KEY** or **FOLLOW CHORDS** and press **LEARN**.
4. **WRITE ROW** copies the idea, audio clips, retained parts and scene settings into the next unused row. It writes the preview as editable piano-roll notes across the source loop. **PLAY TAKE** auditions the result. **PLAY ROW** brings back the original. **OPEN MIDI** opens the first generated part. Use **⌘Z** to undo the row and any instruments added with it.

The native player estimates key and chord changes, learns how attacks follow one another and which melodic intervals tend to follow a movement, and measures timing, note length and accents. A short or drum-only idea supplies less harmonic evidence. Give it a key or progression if needed. The player uses a statistical model trained in memory on that clip. It needs no downloaded weights or network connection. Saved takes are ordinary MIDI clips, and the draft disappears when closed.

**Large MIDI exports.** Click **EXPORT MIDI** to write the source and one named track per active part. The number beside **MIDI** controls the accompaniment track count in the file. Click the number for larger presets or use minus and plus for exact values. Shift steps by 16 and Option by 256. Counts beyond the preview cycle through its roles with new variations. The export runs in the background and **CANCEL MIDI** stops it.

The file holds one loop at the row tempo or current tempo, with a conductor track, a source track and up to **65,533 accompaniment tracks**. It contains notes and velocities. Effects, automation, controllers and per-note expression stay in the project. The live project supports up to 256 tracks including groups and returns, with up to 1,024 played notes per clip. Ordinary MIDI and MusicXML exchange supports 256 parts. A track with notes on multiple lanes can export more than one part. Very large files exceed the track limits of Symbiosis and many other editors.

### The metronome

Click the metronome in the bar at the top, or press **C**, and it knocks on every beat, brighter where a bar begins. Drag it up or down to make it louder or softer. No recording and no export has it.

The number beside it says how many bars **● REC** counts before the song begins: none, one or two. You hear those even if the metronome is off, and at the top you can see how many are left. Nothing that you play in them is recorded, only a first note that comes a little too early. If the song plays already, recording begins at once. **PLAY** never counts.

### Finding a command

**⌘P** opens a list of all commands with their keys. Type a part of a name, choose with **↑ ↓** and press **Return**, or click a line. **Esc** closes it.

![The finder with everything that has to do with an echo: tracks, devices in the song and devices to add](src/app/assets/finder.png)

- It also finds the tracks, clips, marks and devices of the song, and goes there.
- Instruments, effects, Proteins and plug-ins are added to the open track, as a double-click in the browser does it. Sounds and other songs stay in the browser.
- Many commands answer to the names that other programs have for them, such as *bounce*, *stems*, *marker* or *comping*.
- The last five commands that you found come first.

### Keys

| Key | |
| --- | --- |
| **Space**, **Return** | Play and stop. Launch the open clip |
| **Tab**, **⌘6**, **Shift Tab** | Grid or timeline. The rack. Clip or devices |
| **R**, **N**, **[ ]** | Record. A new seed for the sequencer. Another style |
| **C** or **⇧⌘K**, **⇧C** | The metronome. How many bars it counts before a recording |
| **M** or **⌘K** | Play notes on the computer's keys, from **A** to **;**. **Z** and **X** change the octave, **C** and **V** how hard they are hit |
| **⌘Z**, **⇧⌘Z**, **⌥⌘Z** | Undo and redo. The [steps of the undo history](#undo-steps) as a list |
| **⌘P** | [Finds](#finding-a-command) a command, a track, a clip or a device by its name |
| **Shift+A** | Open or close song automation. **5** selects the timeline range or loop, **6** smooths it, **7** resets it |
| **A** or **⌘4** | The automation of the open clip. There, **1** to **4** choose a tool, **[ ]** another knob, **{ }** another device and **T** the mode. The arrows go along the lane and set corners, with **Shift** in larger steps |
| **⌘8**, **⌘9** | The [score](#the-score) of the open clip. The [chords](#chords) of the song |
| **⌥⌘0** | [Set List and Stage](#set-lists-and-stage-view) |
| **⌘0**, **⇧⌘0** | The [lyrics](#lyrics) of the song. The stage with its words in large letters |
| **,** **.** or **Page Up**, **Page Down** | The [segment](#segments-of-the-loop) before and the next one. **⌘[** and **⌘]** do the same |
| **⇧⌘A** | All knobs go back to their clips |
| **⇧R** or **⇧⌘E** | Record more [takes](#takes) of the open audio clip |
| **T** on an audio clip | Its takes. The arrows choose a take and a section, **U** puts the one into the other, **1** to **9** do that by number, and **0** makes the section silent. **S** splits, **J** joins, **L** listens, **X** mutes and **F** keeps. **Shift** and an arrow move the beginning of the section. **T** or **Esc** goes back to the grid |
| **⌥⌘E** | One new sound of what is heard of the takes |
| **⌥⌘A**, **⌃⌘A** | Takes the open audio clip [apart](#taking-a-sound-apart) into voice, drums, bass and rest, or only into voice and rest |
| **⇧R** | [Recall](#recall-and-timing) what was just played on the open track or the master. With an open audio clip, it records takes instead |
| **⇧Q** | Preview timing edits on the open piano roll |
| **⌘X**, **⌘C**, **⌘V** | Tracks, devices, clips, notes in the piano roll, and lanes in the automation. Tracks and devices also go into [another song](#taking-tracks-and-devices-into-another-song) |
| **⌘D**, **⌘R**, **Delete** | Duplicate, rename or delete what you touched last: a clip, a track, a device or notes |
| **⌘G**, **⇧⌘G**, **G** | The chosen tracks go into a [group](#groups). They leave it. The group folds and opens |
| **⌘T**, **⇧⌘T**, **⌥⌘T**, **⇧⌘M** | A new audio track, MIDI track, return or clip |
| **⇧⌘F**, **⌥⌘F** | [Freezes](#freezing-a-track) the open track or brings it back. Leaves only its sound |
| **⌘F** | Search the browser |
| **⌘J**, **⇧⌘B** | The open row of the grid goes onto the timeline. All tracks go back to it. [More keys](#keys-on-the-timeline) are only for the timeline |
| **⌘3**, **⌘M** | The MIDI devices. Map mode |
| **⇧⌘R** | The export. There, the arrows go through the choices and turn them, **Return** starts and **Esc** cancels |
| **⌘5**, **⌥⌘S** | The versions. A name for a new one. In the list, **↑ ↓** choose a version, **Return** looks at it and comes back, and **U** restores it |

## The timeline

In the grid you try things out, and along the timeline they become a song. **GRID** and **TIMELINE** at the top, or **Tab**, change between the two. Both have the same tracks, devices and mixer, and the song plays on when you change.

![The timeline: a song of six parts with a name for each of them, and one of its clips open below](src/app/assets/timeline.png)

Clips get there in three ways:

- **With the mouse.** Drag a clip from the grid over **TIMELINE** and on to its place. Sounds come from the browser or the Finder. Double-click an empty place for a new clip.
- **Scene by scene.** **⌘J** puts the open row of the grid behind everything else. As long as the timeline is empty, **PUT ALL SCENES HERE** does that with the whole grid.
- **As you play.** Click **WRITE**, play the song, and launch clips in the grid. All of that comes onto the timeline, until you click **WRITE** again or stop the song. One undo takes the whole performance back.

A clip on the timeline is a copy. What you change in it changes neither the one in the grid nor any other on the timeline.

| With the mouse | |
| --- | --- |
| Click the title of a clip | It opens below, and the song begins there when you click **PLAY** |
| Drag the title | It moves, also to another track. With **Option** a copy moves, and the clip stays |
| Drag an end | It gets shorter or longer. What goes round is repeated as far as you drag |
| Draw across time, below a title or where nothing lies | This marks a part of one track or of several. What you do next is about this part, and cuts the clips at its edges if it has to. A click with **Shift** makes the part larger |
| Click or drag the numbers of the bars | A click goes there. Drag to the side to scroll, and up or down to zoom. Double-click for the whole song |
| Draw in the strip above the numbers | This is the loop. A click switches it on and off |
| Double-click the strip at the top | This place gets a name, such as "Break". Drag the name to move it, or click it to go there |

- **The tempo** stands in the strip below the numbers. Double-click a place there, and another tempo begins from it. Drag a tempo to the side to move it, up or down to change it, or double-click it for a number such as 98.5. Use [tempo ramps](#tempo-ramps) for a gradual change. Playback and timeline exports follow the same map.
- Everything sticks to the lines that **SNAP** chooses, and to the ends of other clips. Hold **Shift** while you drag, and it goes anywhere.
- Fingers that move apart zoom, and over the heads of the tracks they make the tracks taller. So does the lower edge of a head.
- A song has up to 10,000 bars.

### Editing a performance across tracks

On **TIMELINE**, drag below the clip titles across the MIDI and audio tracks you want to edit. Shift-click extends the selection. Click a title to work on that block alone. With the timeline focused, the number keys match the first eight buttons from left to right.

| Key | Action | Result |
| --- | --- | --- |
| **1** | **TRACK** | Select from the first block to the last on the current track, including the gaps |
| **2** | **TRIM** | Shorten blocks crossing the selection boundaries. Separate blocks elsewhere stay put |
| **3** | **CROP** | Keep only the selected time on those tracks. Remove blocks and portions outside it |
| **4** | **RIPPLE** | Delete the selected duration and move everything later on those tracks to the left |
| **5** | **INSERT** | Open a gap of that duration at the left boundary. A block crossing the boundary splits and resumes after the gap |
| **6**, **7** | **FADE IN**, **FADE OUT** | Cycle the fade length on the open audio block |
| **8** | **XFADE** | Blend the previous block into this one at their shared edge |

**TRIM**, **CROP**, **RIPPLE** and **INSERT** show the proposed arrangement first. Press **Space** or **HEAR** to listen. A running transport stays in place. From rest, Ripple and Insert include up to a quarter note of lead-in. Press **Space** again to return to the original playback, **Return** to keep the edit or **Esc** to cancel. Give any selected tracks playing grid clips back to the timeline with **B** before auditioning.

For example, to shorten a pause across a band recording, mark the pause across every instrument and the MIDI tracks. Press **4**, then **Space** to listen through the join. **Return** keeps all the cuts as one undo step. The tempo map, meters, markers and song automation keep their absolute positions. Clip automation travels with its block.

Crop removes material from the arrangement. Source files and the other copies of each clip stay intact. Dragging the end of a trimmed block can reveal its source again. Edits that would leave fragments under 120 ticks are refused.

### Fades between audio blocks

Drag the small squares just below the title of an audio block. Hold **Shift** for single-tick adjustment, or **Option** while dragging the incoming handle to make a crossfade. The title ends still trim the block. Zoom in or make the track taller if there is no room for the handles.

For a crossfade, place two audio blocks edge to edge and open the second. The first needs sound beyond the cut and no separate fade-out there. Press **8** or click **XFADE**. The outgoing sound continues under the incoming one with equal-power gains. Drag the incoming handle to change the length. Moving the blocks apart leaves the incoming fade in place. The buttons cycle through 120, 240, 480 and 960 ticks and back to zero when space permits.

Fades belong to each timeline block. They follow whole-block copies, combine with the clip's own envelope and are included in exports. Saving a project with block fades requires project format 14.

### The grid takes over

A track plays what lies on the timeline until you launch a clip for it in the grid, or end it there with **■**. Then the grid has the track, and the timeline shows it in grey. **←** at its head gives it back at once, and **← BACK** at the top gives back all of them. So you can try another bass in the grid while the rest of the song goes on.

With **PUNCH**, **WRITE** only writes what you play inside of the loop. Everything else stays as it is.

### Tempo ramps

![Timeline for Tempo Practice, rising from 90 to 126 BPM, holding steady and easing back to 90](src/app/assets/tempo-ramps.png)

Open [Tempo Practice](Docs/Tempo%20Practice.symbiosis), choose **TIMELINE** and press **Space**. Play along with the click. Over twelve bars it speeds up from 90 to 126 BPM, holds for two bars, slows back down and holds for two more. The empty synth track is ready for a keyboard. Recording has a one-bar count-in.

1. Double-click the tempo strip below the bar numbers to add the point where the new tempo should arrive. **P** adds a point at the cursor.
2. Drag the number up or down to change the BPM, or double-click it to type a value. Drag sideways to move the point.
3. Click **STEP** just before that number to switch to **RAMP**. The line rises or falls from the previous point, or from bar 1 for the first change. Click **RAMP** to switch back to a jump. When the points are too close to show the button, select the destination BPM and press **Shift+P**.

BPM changes evenly over beats. To start a slowdown halfway through a song, add a point at the current BPM where the slowdown should begin, then ramp to a lower BPM. Adding a point on a ramp splits it at the tempo you hear there. The header shows the current BPM. While [Link](#ableton-link) or **EXT** leads, you can edit the map and hear it when you return to the song’s clock.

A timeline take recorded across a ramp starts with warp off to keep the original performance in time. A song with ramps needs project format 19. Songs with steps alone keep their earlier format. Whole-song MIDI and MusicXML exports approximate ramps with tempo steps, sharing a limit of 512 changes with your own points. Importing those files brings back steps. MusicXML also marks the acceleration or slowdown on the score.

### Changing meter

Try [Meter Practice](Docs/Meter%20Practice.symbiosis). Open **TIMELINE** and press **Space**. The click loops through two bars each of 3/4, 7/8 and 12/8 at 96 BPM. Play the empty synth track with a MIDI keyboard. The labels suggest ways to count each section. Recording has a one-bar count-in.

Click the ruler in the bar you want to change. Click the signature beside **+ TEMPO** or press **Y** to cycle through **4/4, 3/4, 2/4, 5/4, 6/8, 7/8, 9/8 and 12/8**. Click **-** beside the signature or press **⇧Y** to remove the change at that bar. Both controls can be mapped to MIDI buttons. During playback they act on the bar you hear.

The ruler labels each change in teal. To put two bars of 3/4 before a 7/8 section, set bar 1 to 3/4, then go to bar 3 and choose 7/8. Later changes stay at their original ticks. If you change the first section again, the bar before the next signature can become shorter. Clips, recorded notes and automation stay in place. Undo restores the earlier map.

The grid, bar snapping, loop handles, count-in, launch boundaries and export bar counts follow the map. The metronome accents each downbeat. In 6/8, 9/8 and 12/8 it clicks dotted quarters. In 7/8 it clicks eighths. The transport counts the written beats, and tempo remains in quarter notes per minute.

A project can hold 128 changes. Songs without a map use 4/4. Whole-timeline MIDI files include the signature changes. Import into an empty timeline to adopt them. Importing into an existing arrangement keeps its map. Changes must land on sixteenth-note boundaries.

### Recording on the timeline

Click **● REC** while the timeline is in front. If the song stands still, it begins. Click it again and the song goes on without recording, or stop the song, and both end. One undo takes all of it back.

- **Notes** go to the open MIDI track, and to every other one with a MIDI device of its own. Where a clip lies, they go into it. Where nothing lies, your first note makes a clip, and that grows for as long as you play.
- **Sounds** are recorded on every audio track that is armed with **●**, or on the open one if none is. Each records what its **FROM** says, [as in the grid](#recording), and you hear that instead of what lies there. Afterwards the new sound lies on top.
- **In the loop**, your notes add up in one clip, and you hear them the next time around. With sounds, each time around becomes a [take](#takes) of one clip as long as the loop. You hear the last whole one, and the lower part shows all of them. Record in the same loop again, and the clip gets more takes.
- **PUNCH** only records between the ends of the loop, so you can begin some bars earlier. With the loop switched off, the recording ends by itself behind that part.

### Keys on the timeline

| Key | |
| --- | --- |
| **Y**, **⇧Y** | Cycle the meter at the current bar or remove the change |
| **Return** | Plays from the open clip or from the marked part on |
| Arrows | Move what is marked, or else the open clip, with **Shift** by bars. With **Option** they go to the next clip or track |
| **⌘E** | Cuts where you have clicked, or at both edges of the marked part |
| **⌘L** or **L** | Loops the marked part. Once more, and the song goes on |
| **⌘X**, **⌘C**, **⌘V**, **⌘D**, **Delete** | About the marked part, on all of its tracks, or about the open clip |
| **K** or **⇧⌘J** | A name for this place. **,** and **.** go from one name to the next |
| **Z**, **X**, **W** | Look closer at the marked part, go back, and see the whole song. **+** and **-** zoom |
| **Home**, **End** | The beginning and the end of the song |
| **F**, **B**, **⌥⌘R** | The picture follows the song. All tracks go back to the timeline. **WRITE** |

## Set lists and stage view

Arrange the show on one timeline. Place a marker at each song or section you want to cue. Click **SET LIST** on the timeline or choose **View → Set List and Stage** (**⌥⌘0**). **+ MARKS** adds the markers in time order. Use **+ HERE** for the playhead or **DUPLICATE** for a reprise.

![Set list with the running order, current cue and performance controls](src/app/assets/set-list.png)

Before soundcheck, press **P** or click [**PREFLIGHT**](Docs/STAGE.md#check-the-set-before-a-show). Check your output routing, stage MIDI controls, power, launches, backup audio, missing sounds and plug-ins. Press **R** to recheck after making changes. **J** selects the first flagged section without launching it. **Esc** returns to Set List. The separate Stage Display keeps showing the performer's cues.

Choose a row to edit its name, key, cue text, count-in and ending. **Return** launches the selection. While playing, the next launch waits for a bar line or an earlier section ending. **CONTINUE** follows the timeline, **LOOP** repeats the section and **STOP** ends playback at the boundary. The order of the list never triggers a launch on its own.

**MAP** links a pedal or a controller button to a section or transport control. **LOCK** keeps the stage open and protects the order while you play. **LYRICS** replaces the cue text with the words of the song.

Try [Stage Practice](Docs/Stage%20Practice.symbiosis) with the metronome on. The [stage guide](Docs/STAGE.md) covers backups, keyboard shortcuts, controller setup and rehearsal checks.

## Groups

The tracks of a group go through it. So one fader, one mute and the same effects are enough for all of them.

![Two groups on the timeline. The upper one is folded. The lower one is open, with its two tracks below it and its effects in the lower part](src/app/assets/groups.png)

To make one, click the head of a track, click another head with **Shift**, and press **⌘G**. These two and all between them go into the group. On the timeline you can also mark a part, and its tracks go into the group. **+ GROUP** makes an empty one.

| With the mouse | |
| --- | --- |
| Click the triangle in its head | The group folds, and its tracks hide. Once more, and they are back. With **Option**, all groups do the same |
| Drag a track by its head | It goes into the group between the tracks there, or over the middle of a folded group. It leaves the group in the same way |
| Drag the head of the group | Its tracks come along |
| **▶** and **■** of the group in the grid | They launch and stop the clips of all its tracks. In its places, every clip has a mark |
| Drag a bar at the top of its line on the timeline | The clips of all its tracks move. What you mark on this line is marked on all of them |

- **⇧⌘G** takes the chosen tracks out of their group. For a group itself, it takes the group away, and its tracks stay. **Delete** takes away both.
- **S** on a group plays all of its tracks. If you switch the group off, they do not reach the returns either.
- A group has no clips of its own, but those of its tracks can [automate](#automation) its fader and its effects.
- The streams that [Watershed](#taking-a-sound-apart) makes fold with the track that they come from.
- There are no groups inside of groups, and returns are in none.

**NO ROLE** above the lower part, at the right, says what a track is in the song: the voice, the drums, the bass or the rest. Watershed does that by itself. The [export](#export) can then write one file for each role.

## DJ decks

Open **DJ** at the top of the window. Choose **2**, **4** or **6** decks. Changing the layout or leaving DJ keeps the music playing. **STOP ALL** stops every deck, including hidden ones. The song transport runs separately. Projects reopen with decks paused and headphone sends off.

![DJ view locked for performance, with six test signals, a four-beat loop on A and the shared library below](src/app/assets/dj.png)

### Prepare a set

Click **FOLDERS** in the library to open [DJ Music settings](#settings). Symbiosis looks for new tracks in the saved folders and their subfolders on first opening DJ each session, when the list changes and when you click **RESCAN**. Overlapping folders share one entry per path. Removing a folder leaves the songs, cues, tags and crates in the library. Removing a song from the library keeps that path out of future scans. Drop the song back into **LIBRARY** to restore it.

After repairing an unreadable file, use **RESCAN** to retry failed analyses. For a moved or renamed song, select the original entry, click **RELINK** and drop the file at its new location. If a scan already found the same audio, Symbiosis can merge the untouched copy into the original, preserving its hot cues, beat grid, tags, rating and crates. Eject the new copy from any deck first. If the new copy has edits of its own, both entries stay in the library so you can decide which preparation to keep.

Drop local songs or folders into **LIBRARY**. A folder adds the audio files directly inside it. Symbiosis analyzes tempo, beat position and key in the background. A steady grid works best on steady tempos. Check the suggestions by ear. Drag the BPM value to correct it and press **ONE** on a downbeat. **CUE** returns to that point. Click an empty hot cue to store the position, click it again to recall it or Shift-click to clear it. On the keyboard, 1–8 and Shift+1–8 do the same. **SNAP** puts cues on the grid.

Select a song and use **RATE +** or **TAGS**. Search for a title, or combine filters such as `tag:warm bpm:118-124 near:8A rating:3` and press Return. Choose **C1** through **C8** and **SET RULE** to turn a search into a crate. **PIN** keeps a song in that crate even when the rule changes. Click the active crate again to return to the collection. **RELINK** accepts a replacement file by drag and drop. **REMOVE** asks for a second click and leaves the original file in place.

The [library](src/DJ/README.md) saves independently in `~/Music/Symbiosis/DJ Library.json`. A project also keeps the source paths, deck settings, pads, mixer and MIDI mappings for that set. Each loaded record is decoded into memory. **The current limit is twelve minutes per song.**

### Play and build the mixer

Drag a record from the library or Finder onto a deck. You can also select a record and press **LOAD**, or double-click to load the focused deck. Pause before replacing it. **+ STRIP** lets you build the mixer before loading music.

- Press **PLAY** to start from the current position or **LAUNCH** to start from beat one. Drag the waveform to scratch. Shift-click or double-click to seek. **8s** zooms in.
- **SYNC** follows the project tempo or the shared [Link](#ableton-link) tempo. **PHASE** also corrects the beat alignment. With Link on, **PHASE** and **SNAP** use the shared beat even while the song is stopped. Drag the speed percentage for manual control over ±16%. **KEY** uses stereo time stretching from half to double speed. Scratching and speeds outside that range use variable pitch.
- **/2** and **x2** set the size of loops, jumps and rolls. Hold **ROLL** for a repeating fragment and release it to catch up. **SLIP** lets the underlying position advance while you scratch.
- Assign each strip to **L**, **R** or **THRU**. The crossfader follows an equal-power curve. **THRU** bypasses it. For headphone cueing, assign **Cue 1** to a separate output pair in Audio, then enable **PFL** to hear the dry deck before the fader.
- **FX** opens the browser and the strip's devices. Drop an effect onto a deck or open **RACK** to patch a different path. **LOW**, **MID** and **HIGH** control the first Rivers E03 EQ and cut the band at minimum. **FILTER** controls the first Moon Tide E14 and bypasses it at the center. These are ordinary inserts. You can change them, add plug-ins, route sends or group decks together.

With computer keys off and the detail panel closed, A–F select decks, Space toggles playback and 1–8 operate hot cues. Up and Down browse, Return loads, Left and Right jump, K toggles key lock, L toggles looping, Z zooms and Escape stops the decks.

### Keep a remix

| Control | What you get |
| --- | --- |
| **+ GRID** | An editable loop in the first empty slot on this strip. Uses the current loop or the next eight source beats |
| **+ LINE** | The same slice on the timeline, at the cursor or after the last block on the strip |
| **KEEP 8** | Eight contiguous source beats from each playing deck, aligned on separate timeline lanes in one undoable edit. After a jump or scratch let all decks run for eight beats first |
| **PRINT 8** | The last eight complete project beats of the stereo master, including fader moves, effects and other playing tracks. While the song plays, these are its own beats, so starting, stopping or jumping needs eight new ones. Creates a new, unlaunched Grid track and leaves the click, preview and headphone cue out |

The editable slices reference the source files and play through the current inserts. Use **PRINT 8** to keep the sound of the performance. Open DJ before the passage you want to print. During playback, new timeline lanes wait for **← BACK**. If a deck already follows the running timeline, stop its Grid lane or pause the transport before appending. Stop live decks before listening to the arrangement.

### DJ controllers

Enable the controller's mapping input in **MIDI**. Select the matching surface if needed. The first two profiles use the shared MIDI controls in the [DDJ-FLX4 message list](https://www.pioneerdj.com/-/media/pioneerdj/software-info/controller/ddj-flx4/ddj-flx4_midi_message_list_e1.pdf) and [DDJ-400 message list](https://downloads.support.alphatheta.com/software_info/dj-controllers/DDJ-400/DDJ-400_MIDI_Message_List_E1.pdf). Use Hot Cue mode on the pads. **MIDI AB** switches the controller between A/B, C/D and E/F. The profiles handle browse, load, play, cue, sync, looping, jog and touch, pads, EQ, filter, faders and headphone cue. Faders use the coarse seven-bit messages. Use [MAP](#map-mode) for other MIDI controllers. The profiles have been exercised with simulated MIDI and still need hardware checks.

## Mixing

Choose a track in the grid or on the timeline and open **MIX** in the lower part. Drag a value to change it. Hold **Shift** for fine adjustments and double-click a knob to reset it.

![The MIX tab with the selected channel, send taps, VCA masters, scene memories and master analysis](src/app/assets/mix.png)

### Mixer Window

Click **MIXER** in the top bar (**MIX** at narrow widths), choose **OPEN MIXER** in the MIX tab, or press **⌥⌘5**. Leave the window beside the arrangement or drag it to another screen. Scroll across the channels or use **PREV** and **NEXT**. The master fader and the inspector stay put. Clicking a track name selects it in the mixer without moving the clip editor.

![Mixer Window with channel preamps, four-band EQs, effect strips, sends, long faders and the Tone inspector](src/app/assets/mixer-window.png)

Each track, return and group starts clean with a flat EQ. Its devices feed the preamp, then the EQ, then the usual channel controls. The strip takes no insert slots. You can still put Peaks E08, a filter bank or another effect anywhere in your rack.

- Click **Clean** above the EQ knobs to choose Triode, Pentode, Class A, Germanium, JFET, Op-amp, Push-pull, Class AB or Discrete. On **TONE**, try **IRON** set to Nickel or Steel. **DRIVE** pushes the selected stages by up to 30 dB with gain compensation. Use **TRIM** to match the level by ear. Clean with Iron off passes the signal through at any Drive setting.
- Drag the four coloured knobs to cut or boost up to 15 dB. Drag a dot on either plot sideways for frequency and up or down for gain. In smaller windows the large plot stays available on **TONE**. **Shift** gives finer control. Double-click a knob to reset it. **EQ** bypasses the EQ and filters while keeping the preamp in circuit.
- In **TONE**, switch either end band between **Shelf** and **Bell**, adjust the middle bands’ **Q**, or set the **HP** and **LP** filters. The filters switch off at 20 Hz and 20 kHz respectively. **Console** uses the chosen Q, **Proportional** narrows bells as you boost or cut, and **Broad** makes wider moves. Try a low shelf boost at 80 Hz and turn up **DIP** to take some weight out at 180 Hz. The dip follows the low band at 2.25 times its frequency.
- Click an insert name to open its AU, VST3 or CLAP editor. Native devices and plug-ins without an editor open in **Devices**, or in **Rack** for parallel branches. Scroll over a long insert list or use its arrows to see more on just that strip. The master has its own list.
- Drag a named send to set its level and click **PRE** or **POST** to change its tap. Open **CHANNEL** for stereo controls, VCA links and headphone sends. **MASTER** shows mix measurements. The needle reads sample peaks in dBFS.

Use **PREVIEW MIX** to audition changes and **KEEP** or **CANCEL** to finish. The channel controls share automation, undo and [mix scenes](#compare-mixes-and-write-changes) with the main window.

For an optional [local mix and mastering review](Docs/LOCAL_MIX.md), play a passage and choose **MASTER → SLM REPORT**. This saves anonymous meter readings and strip settings. The separate helper can show headroom and ask a local GGUF model for listening suggestions. You decide which adjustments to make.

### MIDI hardware stacks

Try [Studio 8](Docs/Studio/Studio%208.symbiosis), [Studio 128](Docs/Studio/Studio%20128.symbiosis) or [Studio 256](Docs/Studio/Studio%20256.symbiosis). Each blank project has equal numbers of MIDI and audio tracks. **Bass Stack** starts with a Vela 08 and two unassigned hardware layers. The largest template fills all track slots. Delete a spare track before adding a group or return.

To double a bass or layer a pad, click the **bold arrow** beside a MIDI track name in Session or the Mixer Window. Click again to fold the controls away. The native instrument or plug-in stays on the track. Empty slots use no rack modules.

![Session with two hardware instruments and one open layer below the clips](src/app/assets/hardware-stack.png)

1. Click **+ ADD LAYER**, then **MIDI OUT**. Select the synth’s port and choose its **CH** or **MPE**. The layer receives the track’s notes after MIDI effects.
2. Connect the synth outputs to the interface selected in **AUDIO**. Click **NO RETURN** and choose **MONO** or **STEREO**, then the input number or pair. Keep **NONE** to send MIDI only. Use the page arrows to reach higher inputs. Shift skips four pages.
3. Set the layer’s **GAIN**, **PAN** and **DELAY**. Use **MUTE** to silence just that layer and **×** to remove it. Taller panels also show **BANK** and **PROGRAM**. Leave them at zero to keep the hardware’s sound.
4. Repeat for up to three layers. For example, set the first to a mono bass on input 1 and the second to a stereo pad on 3/4. Bring them up against the local instrument using the return meters. The returns join the local sound before the track effects, sends and fader. They use no additional track slots.

![MIDI channel in the Mixer Window with its three hardware slots](src/app/assets/hardware-mixer.png)

Changing the local instrument leaves the stack in place. Layer edits support undo. The project and device chain keep the assignments. Check any offline ports and inputs before playing. Capture external audio in real time before an offline bounce. Freeze is unavailable while the track depends on external hardware.

### Channel and sends

- **TRIM dB** sets the level after the channel EQ. **INVERT** reverses polarity. **WIDTH** goes from mono at 0 through the original stereo image at 100 to twice the side signal at 200.
- **STEREO** balances left against right. Switch to **MONO** to combine the two sides and pan the result with equal power. At the center each side is about 3 dB below a hard pan.
- **OFFSET dB** raises or lowers the fader’s entire automation curve. It can have an automation lane of its own. **SOLO SAFE** keeps this track audible when you solo another.
- **VCA 1** through **VCA 4** link the channel to any combination of the four masters. Their dB changes add up. Linking the drums to VCA 1 and the whole band to VCA 2 lets you adjust either while the faders keep their relative positions. Linking both a group and one of its tracks applies the change at both stages.
- **A** through **D** send to the corresponding return tracks. Add a return with **⌥⌘T**. **POST** follows the fader, offset and VCAs. **PRE** takes the signal after trim, pan and mute, before those level changes.

### Compare mixes and write changes

1. Click **STORE A**, adjust the balance, then click **STORE B**. **HEAR A** and **HEAR B** audition either mix. Drag **A / B** to blend their shared controls. Switches change halfway. **C** holds a third alternative.
2. For a temporary change by hand, start **PREVIEW**. You can move between tabs and adjust automatable controls. **CANCEL** drops the preview. **KEEP** sets the underlying controls. Existing automation stays in the clip and can take over again with **RESUME**.
3. To write the preview into a clip, open that clip, choose **FROM** and **TO** as percentages of its length and click **PUNCH INTO OPEN CLIP**. Only the open track and its devices are written. The other tracks return to their previous settings. If the lanes will not fit, the whole edit is left out.

Mix scenes belong to the project and have undo. They remember channel, master and native effect settings as heard. Solo, fixed switches, plug-in state, Proteins, routing and the control room stay separate. Recalling a scene replaces the current preview. **KEEP** before saving or exporting if you want the preview in the song.

### Master and reference

**MASTER** measures the song before the live output ceiling and monitor controls. **RESET** starts a new measurement. Play a representative passage to see integrated, short-term and momentary LUFS, true peak, loudness range, stereo correlation, crest factor and approximate low, mid and high band levels.

For a comparison, reset, play your reference alone through the master and click **SET REF**. Play your mix through the same path. **L/M/H DIFF** shows the differences in band levels in dB. **CLEAR REF** returns the target to −14 LUFS. The reference is a set of measurements for this session.

**TRY** previews a master trim change toward the target, limited by the trim range and the measured headroom below −1 dBTP. A louder passage can still clip. Listen through the loudest part, check the new peaks and use **KEEP** or **CANCEL**.

### Control room

Choose the main output and input device in [**AUDIO**](#audio-interfaces). In **MIX → CONTROL ROOM**, click each **CUE** button to cycle through the other available output pairs. Set **CUE 1** and **CUE 2** on individual tracks to build independent pre-fader headphone mixes. Check the interface routing first. A direct output or click assigned to the same pair will also be heard.

**IN** selects the microphone channel. Hold **HOLD TO TALK** to send it to both active cue pairs. **MONITOR**, **MONO**, **DIM −20** and **CUT** affect only the physical main output. The song saves the channel cue levels. Hardware pair choices, monitor settings and talkback stay out of the project and the exported master.

See the [mixing implementation review](Docs/MIXING.md) for signal flow, test coverage and remaining work.

## Recall and timing

**RECALL** at the foot of the window or **⇧R** brings back what you played on a MIDI track, even with the transport stopped and recording off. It follows that track’s input routing. It skips the sequencer, clip playback, rack cables and editor preview notes. You can keep playing while the preview stays still.

1. Press **B** to cycle through the last 1, 2, 4, 8 or 16 bars. Playback follows the timeline meter map. Stopped playing uses the signature at the start marker. The window ends with the last event, or when you open Recall if keys are still held. While stopped, the first attack starts the clip. During playback, the preview keeps the beat position where the window permits.
2. Leave **As played** on for the original performance. **Q** cycles through straight and triplet grids. **[ ]** change the correction amount and **− +** change swing. Gray lines show the original notes, color shows the proposed timing and yellow marks the controls. **Space** lets you hear the edit in the song. Press it again to go back.
3. Choose **1 New Clip** for a free slot, **2 Merge** to add to the selected clip, **3 Replace** to replace its notes and MIDI controls while keeping knob automation, or **4 Duplicate** to add the take to a copy. **Return** keeps the edit. **Esc** cancels it. Undo reverses a kept edit in one step.

Map a pedal to **RECALL** to open the preview with one press and keep a new clip with the next. A pedal cannot confirm a replacement. Each MIDI track keeps up to 8,064 recent events available in memory. They are not saved with the song until you keep them in a clip. **Clear Buffer** forgets the recent events on that track and leaves clips alone.

**TIMING** or **⇧Q** in the piano roll works on marked notes in the current lane, or the whole lane when none are marked. It changes attacks only. Lengths, dynamics, articulation and controller curves stay as played. Keep the edit in place or choose **Duplicate** to preserve both clips.

To reuse your timing, press **C** in either preview, then **Esc**. Open **TIMING** on another part, press **G**, and blend with **[ ]**. The clipboard holds the average early or late offset around each sixteenth within a bar, measured from the original notes. Positions you left empty stay untouched. The clipboard lasts until you copy another feel or quit.

### Recall sound

**RECALL** also works on audio tracks and on the master. Symbiosis keeps the last 60 seconds of them in memory, so you can keep a good moment that nobody recorded.

![The last minute of an audio track, with four bars of it chosen to become a clip](src/app/assets/recall-audio.png)

An audio track keeps what it hears while it is armed or its **MONITOR** is on, and has something chosen in **FROM**. The master always keeps what it plays. Click **RECALL** at the foot of the window or press **⇧R**. If an audio clip is open, ⇧R records takes, so use the button there.

- **The song was playing:** you see the last whole bars. **B** cycles through 1, 2, 4, 8 and 16 bars, and **← →** move by a bar. At the end, **→** looks again for what has come in since.
- **The song stood still:** you see the last passage, from its first sound until it has faded. **← →** go to the passages before and after it. A pause of 1.5 seconds parts two of them.
- **S** changes between whole bars and **FREE**, where you drag across the upper picture to choose any part.
- **Space** plays your choice beside the song.
- **1 New Clip** puts it into an empty slot of the track. Whole bars become a loop at the tempo you played. A free part plays once at its own speed. The master goes to a new audio track, which waits until you start it.
- **2 Timeline** puts whole bars where the song was when you played them. Rounds of a loop become [takes](#takes).

**Return** keeps it, **Esc** closes the panel, and one undo step takes the clip away. A pedal mapped to **RECALL** opens the panel with one press and keeps the choice with the next.

Recall never opens an input by itself. It only remembers what a track is listening to anyway, and writes a file only when you keep something. **Clear Buffer** forgets the last minute of that track or of the master. Opening another song does the same.

## MIDI clips

A clip has four lanes: melody, bass, chords and drums. The sequencer writes the coloured notes, and your own notes are white. **KEYS →** at the top chooses the lane that you play into.

- **← →** changes the style, **NEW SEED** writes another pattern, and the button beside it chooses a part of the song: **MAIN**, **LIFT**, **BREAK** or **PEAK**. All clips with the same style and seed fit together. Click the word beside a lane's name for another way to play it.
- Click a lane's name to leave it out. A new clip only plays the lanes that its track can use.
- **SEQUENCER** turns the pattern off, so that only your notes play. **TO NOTES** in the piano roll writes the pattern down, so that you can change every note.
- **● REC** records what you play over what is there, together with the wheels and pedals. **SNAP 16** moves the starts of the notes to sixteenths.
- **Length:** drag the end in the ruler, or use the buttons, from one sixteenth to 64 bars.
- **Zoom:** pinch, turn the wheel with **⌘**, or drag the ruler up and down. Double-click the ruler to see everything.

**NOTES** opens the piano roll. Double-click to write or delete a note. Drag its body to move it or its line at the bottom to change velocity. Drag a frame or hold **Shift** to mark several. The arrows move marked notes, with **Shift** by octaves. On the drum lane, the keys show what is on the pads.

- **Resize a note.** Hover over it to reveal the grip at the right edge. When the pointer changes to a horizontal arrow, drag left or right. The footer shows the length in beats and ticks. Hold **Shift** while dragging the edge to ignore the grid. Mark a chord to resize its notes together. If an end is offscreen, pull it back from the right edge of the roll.
- Use **LEN−** and **LEN+** or press **−** and **=** to shorten or lengthen selected notes by one grid step. Hold **Shift** for 15 ticks. Lengthening stops at the next attack of the same voice or the clip boundary.
- To repeat a chord, select its notes and click a **STABS** pattern or press **1** for quarter notes, **2** for offbeats, **3** for **3+3+2** or **4** for clave. The original attack stays in place. Each repeat keeps the strum, dynamics and per-note expression. The notes must start less than an eighth note apart. If a repeat would cover another note of the same voice or fall outside the clip, the edit leaves everything as it was.
- **GRID** sets the length of new notes and the spacing for edits. After **1/4** come **1/2**, **1/1**, **2/1**, **4/1** and **8/1**. A whole note is four quarter-note beats. **8/1** lasts 32 beats, or eight bars in 4/4. Changing the grid leaves the loop length alone. Drag the ruler end to make the loop longer.

**← →** beside the velocities turns to the wheels: pitch bend, modulation, pressure, the pedal and the usual controllers. If the marked notes are all on one key, the pressure of that key alone is among them. Drag to draw in steps of the grid, with **Shift** as finely as you like, or with **Option** in one straight line. Double-click to set a corner or to take one away, and drag a corner to move it. **×** removes the whole curve. **AUTOMATE** shows the same curves with more room and more tools.

### Favorite chord pads

Open **NOTES → PADS** in a MIDI clip. **MAX** gives you room to keep the piano roll under the pads. In a short editor, **CLOSE** or **Esc** returns to the roll.

![Three stored voicings and the piano roll in the expanded Clip view](src/app/assets/chord-pads.png)

1. Select a chord on the active lane, click **STORE**, then click one of the eight pads. Each pad keeps up to 16 pitches with their velocities. With nothing selected, **STORE** uses notes sounding at the cursor, including the Chrono chord lane, or the song chord if there are no notes.
2. Click a pad to audition it. Turn on **LIVE** to hold chords with **A S D F G H J K** while the panel is open or the computer piano is enabled. External MIDI keys **60–67** run chromatically from middle C to G. Hardware pads sending **36–43** work too. **OUT** chooses the instrument lane.
3. Switch on **DRUM SEQ** to trigger the bank with notes **36–43** on this clip’s drum lane. A harder hit plays the chord louder while preserving the relative strengths of its notes. Recording a live performance writes the individual notes.
4. To place chords by hand, choose **WRITE** and tap pads. Each chord takes one grid step on the current lane and advances the cursor. **PLAY** returns to auditioning. **CLEAR** empties the next pad you click.

Pads and switches travel with the clip when you copy it or save the project. Hand-drawn drum triggers stay editable in Symbiosis. MIDI, MusicXML and DAWproject exports contain the chord notes so another program can play them. Projects using chord pads, row settings or Chrono track assignments use Symbiosis project format 23.

### Segments of the loop

A clip that is longer than a bar has a row of segments above its ruler, each with a small picture of its notes. Click one, and it fills the whole width.

![The second bar of four in the piano roll. The yellow frame is the cursor of the controller](src/app/assets/segments.png)

- **←** and **→** beside the row go to the segment before and to the next one, and so does the wheel over the row. The keys are **,** and **.**, or **Page Up** and **Page Down**.
- **ALL** shows the whole clip again. Zooming with the mouse also leaves the segment.
- **1 BAR** chooses how long a segment is: 1, 2, 4 or 8 bars. There are at most 16 of them, so those of a very long clip are longer.
- With **FOLLOW**, the view goes along while the clip plays.
- **⌘A** marks the notes of this segment only. Copy them, go to another segment and paste, and they land in the same places there.
- The automation has the same row. In the tracker, a segment is where the rows begin.

### With a controller

Connect an Xbox controller to your Mac, by Bluetooth or cable, and it works on the open MIDI clip. Other controllers that macOS knows have the same buttons under other names. The foot of the window says what they do.

| Button | In the piano roll | In the tracker |
| --- | --- | --- |
| **Cross**, **left stick** | One step of the grid, or one key | One row, or one field |
| **Right stick** | A beat, or an octave | A beat, or a column |
| **A** | Writes a note. Hold it and move to carry the note | Writes a note. Hold it and move to change the field |
| **B** | Takes a note away. Hold it and move to take away more | Takes a note away |
| **Y**, held | Left and right for the length, up and down for the velocity | The same |
| **LB**, **RB** | The segment before, and the next one | The same |
| **LT**, **RT** | The lane before, and the next one | The same |
| **X** | Play and stop | The same |
| **View** | Undo | The same |
| **Menu** | Out to the clips | The same |
| **Left stick**, pressed | Another grid | Other rows |
| **Right stick**, pressed | Record | The same |

Out among the clips, the cross goes from one to the next, **A** opens one or makes a new one in an empty place, and **Y** launches it.

### DRUM CANYON

Open [Canyon48.symbiosis](Docs/Canyon48.symbiosis) for a playable kit with 40 sounds, eight free slots and a blank clip. Use **DRUMS → PAD GRID** to play the three banks. **CONTROLS** gives you eight performance macros, a mix bank, Wolf controls and instrument controls. See the [kit guide and workflow review](Docs/DRUM_CANYON.md).

![DRUM CANYON pad grid with pitched drums and two free pads](src/app/assets/canyon48.png)

Click **FOLDERS** to choose [sample locations](#settings). **SAMPLES** opens the **Drum samples** shelf. With preview on, click a sample to audition it. Drag it onto a pad, or double-click it while DRUM CANYON is open to load the selected pad. Removing a sample folder leaves loaded pads and the regular **Sounds** folders alone.

Choose **DRUMS** beside **CLIP** or **STEPS** on the drum rack. In the Grid you can choose **NEW DRUM TRACK** if the current track has no kit. This gives you a separate track and an empty clip. The editor also works on an open MIDI block in the Timeline.

- **Load a sound.** Banks **A**, **B** and **C** cover pads 1–16, 17–32 and 33–48. Drag a file onto a pad, its name or a step in its row to load Wolf 16. **SYNTHS** opens the drum instruments for the same gesture. **PAD SOUND** shows the selected instrument and its mixer. **STEPS** returns from the pad grid to the sequencer.
- **Play and mix.** Click a pad name to audition it. **M** mutes that pad. **S** solos any combination of pads. Mute takes priority. Both controls accept MIDI mapping, macro links and clip automation. The view lock leaves the pads and steps playable.
- **Write.** In **HITS**, click or drag along a row. Starting on an empty step adds hits. Starting on a hit erases them. The whole drag undoes together. Each page covers 16 sixteenths. The arrows park the editor on a page and **FOLLOW** brings it back to playback.
- **Edit a performance.** Choose **VELOCITY**, **CHANCE**, **REPEATS**, **LATE**, **LENGTH** or **OFFSET**, then drag a hit up or down. Double-click resets that property. **LATE** delays the start within one step, in percent. **LENGTH** counts steps. Up to 16 repeats share that duration. **OFFSET** and **REVERSE** control a sampler on that hit. A **+** marks multiple hits in the cell. The earliest played note is edited first.
- **Vary a pattern.** Drag a hit in **CYCLE** to play it on particular passes. **4/4** means the fourth pass of each four. **GROUP** gives hits a shared chance roll. Put the same group and chance on a whole fill to keep its hits together. Double-click either field to reset it.
- **Use the existing clip.** These are the same notes you see in the tracker and piano roll. Outlined hits come from the clip sequencer. **DRUMS TO NOTES** makes the drum part of this pass editable and leaves the other lanes running.
- **Chop a recording.** Drop a file on a pad name. Set the trim on the sampler in **DEVICES**. Back in **DRUMS**, pick **EQUAL** or **ATTACKS** and choose 2, 4, 8, 16, 32 or 48 pieces. Yellow lines preview the cuts. **SLICE** starts on the selected pad and fills successive pads in playback order. Choose a lower pad if the last piece would fall past 48. You can cancel before overwriting another sound or undo the whole operation afterwards.
- **Rearrange the kit.** Pick a pad and use the arrows beside **TO** to choose the destination. **COPY** makes a separate sound. **SWAP** exchanges sounds or moves one to an empty pad. Mixer settings travel with the sounds. The notes stay on their keys.

New kit presets go to `~/Music/Symbiosis/Presets/DRUM CANYON`. Presets from the former folder still appear under **Legacy /**. Existing songs keep their saved track names. See the [workflow comparison and remaining gaps](Docs/DRUM_CANYON.md).

### The tracker

The **TRACKER** tab is a second way into a MIDI clip: time runs downwards in rows, and you write with the keys. It edits the same notes as the piano roll, so what you do in one shows in the other.

![The tracker: a beat on the pads of the drum rack, one column for each pad, with the column under the cursor opened to all of its fields](src/app/assets/tracker.png)

With **KEYS →** on the drum lane of a track with a drum rack, each column is a pad. On the other lanes there are eight columns for voices. The column under the cursor shows all of its fields:

| Field | |
| --- | --- |
| **KEY** | The key. **A** to **;** write notes, **Z** and **X** change the octave. Not on pads, where the column is the key |
| **VEL** | Velocity |
| **DL** | How late in its row the note begins, 0 to 99 |
| **LEN** | Length in rows |
| **CHN** | Chance: in how many of 100 times around it plays. The same every time the clip is started, so an export is what you heard |
| **RT** | Retrigger: up to 16 hits, spread over its length |
| **OF**, **<** | Sampler start offset and reverse |
| **CYC** | Loop condition. 0 plays every pass. [See all 14 choices](Docs/DRUM_CANYON.md#probability-and-repeats) |
| **G** | Shared probability group 1–7. 0 gives each hit its own roll |

- Type a number into a field, or change it with **-** and **=**, with **Shift** by ten. **Delete** takes the note away, or puts another field back to where it rests.
- The arrows move the cursor, with **Shift** by beats and columns. On a pad, type a velocity or press any key of the piano for a hit.
- A click puts the cursor somewhere, and a double click writes a note or takes it away. **⌘X**, **⌘C** and **⌘V** work on the cell under the cursor.
- **ROWS** chooses what a row is, from 1/32 to 1/8, also in triplets. **STEP** is how far the cursor goes down after a note. With **FOLLOW**, the rows go along while the clip plays.
- A narrow column marks what it leaves out: **?** chance, **r** retrigger, **<** backwards, **o** a start point and **'** a delay. A red bar stands for more notes in one cell than it can show.

### The score

**SCORE**, or **⌘8**, shows a MIDI clip on staves. These are the notes of the piano roll again: only the picture is tidied, and what you played keeps its exact time. What the sequencer adds is dim. **TO NOTES** writes it down, so that you can change it.

![The score: the beginning of a minuet in G on two staves, with the chords of the song above it](src/app/assets/score.png)

| Key | |
| --- | --- |
| **A** to **G** | Writes the note of this name that is nearest to the last one. With **Shift** it joins the chord at the cursor |
| **1** to **6** | The value, from a whole note to a thirty-second. **.** adds a dot and **T** makes triplets |
| **R** | A rest |
| **W** | Types [words](#lyrics) on the notes, in the piano roll too |
| **-**, **=**, **N** | Flat, sharp, natural |
| **S**, **L**, **V**, **M** | Staccato, tenuto, accent, marcato. You hear them, too |
| **← →** | From note to note |
| **↑ ↓** | Moves the marked notes along the scale, with **Shift** by octaves and with **Option** by semitones |

- Double-click a staff to write a note there, and drag a note to move it. All of the keys above are also buttons, with the levels from *pp* to *ff* beside them.
- **KEY** leads to the [chords](#chords), where you choose the key of the song. As long as you choose none, Symbiosis finds one in the notes. The button beside it changes the written meter for this clip. Use the [timeline meter control](#changing-meter) to change the song.
- **AUTO** chooses the clef, or two staves if the notes need them. **HIGH**, **LOW** and **TWO STAVES** decide it by hand. **FINE** is the shortest value that is written, and **SWING** lets every second eighth come late but writes it as an even one.
- On the drum lane there is a drum staff.

**To other programs and back.** **SAVE XML** writes MusicXML, which programs like MuseScore, Dorico and Sibelius can open and print, and **SAVE MIDI** a MIDI file. Both are in the **File** menu, too. With the timeline in front they save all of it, and with **Option** only the open clip. They go into the folder of the [export](#export), and no file is written over. MIDI files carry wheels, pedals and both kinds of aftertouch in both directions, but not the gestures of [MPE](#mpe-and-per-note-expression) notes.

**File > Open Notes from MIDI or MusicXML** brings such files in. You can also drop them on the grid or the timeline, from the Finder or from the browser. Every part becomes a track with an instrument, and a long part becomes several clips. If the song is still empty, it takes the tempo, the key and the chords of the file. Otherwise it keeps its own, and the line at the bottom tells you both tempos.

### Chords

Open **Clip → CHORDS** or press **⌘9**. Try [Chord Studio](Docs/Chord%20Studio.symbiosis) for an empty 32-bar progression on an eight-voice Vela 08 track. Click **MAX** to see the generator and live sheet together. The progression belongs to the song. The piano roll highlights its tones and tracks that follow song chords hear the changes.

![The Clip chord editor with a progression, chord suggestions and a live grand staff](src/app/assets/chords.png)

#### Enter and edit

| Control | Action |
| --- | --- |
| **STEP** | Choose whole, half, quarter, eighth, sixteenth or thirty-second notes, or eighth and sixteenth triplets. The arrows beside STEP go in either direction. |
| **A** through **G**, then **Return** | Enter a chord name and advance one step. Existing changes between grid points are visited too. Double-click in the strip to edit a name. |
| **1** through **7** | Enter a chord from the scale. Press the same key again for its seventh. The palette also offers chords borrowed from the parallel key. |
| Drag an edge | Drag the left edge to move a start, or the right edge to change the length. Neighbors share a boundary. The last right edge sets the exact loop end. |
| **LEN −** and **LEN +** or **[** and **]** | Shorten or lengthen the selected chord. Edges move in quarter notes or the selected finer step. |
| **DUP** or **⌘D** | Insert an identical chord immediately after the selection. Later chords shift by its duration and keep their lengths. Each copy plays a new attack. |
| **←** and **→** | Move the cursor between steps. Shift-click inside a whole bar for beat placement. **↑** and **↓** transpose the selected chord by semitones. |
| **ZOOM −** and **ZOOM +** | Change the horizontal scale. Scroll over the strip or use the arrows at the right to move along a long progression. |
| **LISTEN** or **L** | Audition the progression from the selected change. Click again to stop. |

#### Choose the voicing

- **Two notes** — Type `C3` for a major third, `Cm3` for a minor third or `C5` for a fifth. These play exactly two notes. The selector also offers **2 VOICES** for a reduced version of other chords. Selecting two switches off the extra bass.
- **Extensions** — Use the minus and plus around the selected chord name to move through a third, triad, seventh, ninth, eleventh and thirteenth. Type symbols such as `Am11`, `Bbmaj13` or `G7b9` directly. Selecting a large extension raises the voice count to fit its tones.
- **Inversions** — Click the **INV** arrows or press **I** and **Shift+I**. A slash name such as `G7/B` also sets the lowest pitch. With the separate bass off, **AUTO** allows the upper voices to move to nearby keys.
- **Spacing** — Choose **2** through **7** upper voices, **CLOSE**, **OPEN** or **WIDE**, and an optional **BASS**. These controls are saved with the progression. Old MIDI notes stay as recorded. Re-voicing an older power chord now gives two notes, and full thirteenths can include the eleventh.

#### Build a longer arrangement

Click the bar count to grow through common lengths, including **12**, **16**, **24**, **32**, **48** and **64** bars. **+** and **−** adjust by one bar, **/2** trims the second half and **×2** repeats the whole progression.

Set the key, choose the tension curve and adjust **DARING**. Click the form name to switch between four approaches.

| Form | What changes |
| --- | --- |
| **FLOW** | Follows the chosen tension curve across the full span. |
| **RETURN** | Brings back an opening phrase after contrasting material. |
| **BUILD** | Moves toward richer chord extensions. |
| **THROUGH** | Favors new root movement over recently used roots. |

**WRITE NEW** replaces the progression with one change per STEP. **FILL GAPS** keeps every hand-placed chord, including several in a single step. The editor holds up to **256 changes**. For example, 32 bars of eighths fill all 256 positions. Choose a coarser step for a longer span. **COULD COME HERE** suggests a connection between neighbors. **IN ITS PLACE** offers alternatives. **USE** inserts the selected library row at the cursor.

#### Sheet music and MIDI

![The expanded sheet with chord symbols, clickable notes and MusicXML and MIDI export](src/app/assets/chord-sheet.png)

In a tall Clip view the staff updates as you work. Click **SHEET** to give it the entire panel, or **IDEAS** to return to the generator. Click a note or chord symbol to select its change. The bar arrows navigate the score. **SAVE XML** exports MusicXML for printing or editing in a notation program. **SAVE MIDI** exports the complete voiced progression. Both work without creating a clip. The engraver chooses a straight or triplet subdivision for each beat, so mixed subdivisions in one beat may round on the page. MIDI preserves the tick positions.

**FROM CLIP** analyzes the open MIDI clip. **TO NOTES** writes the progression to the selected pitched lane, preserving other notes and updating matching attacks. An empty grid slot becomes a MIDI clip. A grid clip can grow to fit the progression. Timeline writes respect the open clip's existing span. A clip can hold **64 bars** and **1,024 notes**. If a write would exceed either limit, the clip stays unchanged. Use **SHEET** to export the whole arrangement.

The MIDI effect **Flyway N12** lets other tracks follow the progression. Put it before an instrument to follow the chord tones, play the bass or trigger a full chord from one key.

### Lyrics

**LYRICS**, or **⌘0**, holds the text of the song.

![The lyrics of a song: a verse and a chorus with their syllables, their rhymes in color and the words that rhyme with the one at the cursor](src/app/assets/lyrics.png)

Below each line, a wide mark is a syllable with stress and a dot one without. At the left are the number of syllables and a letter for the rhyme, and lines that rhyme share a color. A dotted line is below words that the dictionary does not know. Symbiosis guesses how those are said.

| In the text | |
| --- | --- |
| `[Verse 1]` | Begins a part. A second `[Chorus]` without any lines repeats the first one |
| `~ another line` | Another way to say the line above. **SWAP ~** changes the two |
| `# a remark` | A note to yourself, which nobody sings |
| `fi\|re` | Cuts the syllables of a word by hand |

- **RHYMES** and **RELATED** list words for the one at the cursor, and a click writes one. Green words rhyme, orange ones nearly do, and grey ones share the vowel. **1** to **4** choose the syllables, **HOLD** or **Tab** stays with the word while you go elsewhere, and **RARE WORDS** adds those that hardly anybody uses.
- **LINE** tells how long the line and its part are, what meter they have, and how well the accents would fall on the melody of the open clip.
- **TO CLIP** lays the part at the cursor, or the lines that you marked, on the notes of the open clip. It puts strong syllables on strong notes, and a syllable may get several notes. **FROM CLIP** brings the words of the notes back into the text.
- **MELODY** writes notes for the words, in the key and on the [chords](#chords) of the song, and another melody each time. **SPEAK** writes them in the manner of speech, for a rap. Both only replace what they wrote before.

**Words on notes** are shown in the score and in the piano roll. **W** types them there: **Space** goes on to the next word, **-** to the next syllable of the same one, and **Return** ends a line. **←** and **→** pass notes by. The words stay with their notes when you move or copy them, and MusicXML and MIDI files carry them.

**▶ STAGE**, or **⇧⌘0**, fills the window with the words and colors each syllable when it comes. **Space** plays, the arrows go from line to line, and **Esc** leaves. Without words on notes it shows the text, and the arrows turn it.

**LRC**, **SRT** and **VTT** save the words with their times, for players and for videos, and **TXT** saves the text. They go into the folder of the [export](#export). Open an LRC file, or drop it on the grid, and its words are added to the text.

## Audio clips

An audio track plays WAV, AIFF, FLAC, MP3, AAC and whatever else macOS reads, up to twelve minutes of each file. Symbiosis finds the tempo from the file's name, its length or its beats. If it is wrong, set it with the knob or with **/2** and **×2**.

| **WARP** | How the sound follows the song |
| --- | --- |
| Off | Not at all, for single hits |
| Re-pitch | Like a tape that runs faster or slower |
| Beats | Cut where something begins to sound, for drums |
| Tones | In short grains that fit together, for voices and single instruments |
| Texture | In larger grains that fall as they like, for pads and noise |

**Pins** hold single beats of a sound where they belong in the song. **TO GRID** sets one wherever something begins to sound and pulls it to the nearest sixteenth. A double click on the wave sets one by hand. Drag it, with **Shift** off the grid, or move it with the arrows. Delete or a double click takes it away, and **NO PINS** all of them. What lies between two pins is stretched evenly. The file itself never changes.

### Warp edit

Open an audio clip and choose **WARP EDIT** or press **Shift+Q**. The upper waveform shows the recording at its current timing. The lower one shows the proposed edit. Click an attack in either wave or step through with **← →** to see its source frame, milliseconds and both tick positions.

- **Q** cycles the grid. **[ ]** change the amount and **− +** change swing. Each adjustment starts from the original take. Set the amount to zero for a change of stretch mode alone.
- **X** protects an attack from timing correction. Existing pins stay fixed. The editor skips moves that would cross another attack or exceed the stretch limits.
- **M** switches between Beats, Tones, Texture and Re-pitch. **P** resets transpose and cents in the preview and excludes Re-pitch. Opening an unwarped clip starts the proposal in Beats.
- **Space** auditions the proposal through the track. Press it again to restore playback. **Esc** discards the edit. **Return** keeps it as one undo step. Timing pins belong to the selected take. Stretch mode and pitch apply to the whole clip.

**LOOP**, **REVERSE**, **GAIN DB**, **TRANSP** and **CENTS** belong to the clip. Drag the wave to begin elsewhere in the sound, and click **WHOLE SOUND** to make the clip as long as its sound.

**INVERT** reverses the clip’s polarity. Drag **IN** or **OUT** to fade over a percentage of the clip. Click **LINEAR** to cycle through linear, smooth and equal-power curves. The waveform shows the result. The source recording stays untouched.

A project remembers where the files are. If one has moved, it looks beside the project, also in a folder with the name of its old one. **File > Collect Sounds** copies all of them, with every take, into a folder beside the project, so that both can go to another computer. Sounds that only an earlier version plays come along too. Take the folder of versions with you as well.

If a sound is still missing, click **FIND IT…** where its wave would be, or choose **File > Find Missing Sounds…**. Choose the folder they went to and Symbiosis looks through everything in it. You can also choose one file, even if it has a new name, and the others that moved with it are found too. If several different files fit equally well, the song leaves the choice to you. One undo step takes it all back. Pause any playing or queued DJ decks before relinking. For ambiguous filenames, choose a narrower folder or use **FIND IT…** on the exact clip.

### Recording

1. Choose what the track records with **FROM** in its devices: the master, another track, or an input from outside.
2. Click **●** in the mixer to arm it.
3. Click an empty place in the grid. Recording begins with the next bar.
4. Click it again. Recording ends with the bar, and the clip plays on.

Recordings are 32-bit WAV files in `~/Music/Symbiosis/Recordings`, up to twelve minutes long. They lie on the beat, because everything that comes late is made up for.

**From outside** means the audio interface that Symbiosis listens to. Without a choice, that is the input in the Sound settings of your Mac. All of its channels are there, one by one or as pairs, and the [AUDIO tab](#audio-interfaces) shows them side by side. macOS asks whether Symbiosis may listen when you choose an input for the first time. That only works in `Symbiosis.app`, not from the command line. **MONITOR** lets you hear the input: never, always, or while the track is armed. Use headphones, or it may howl.

### Takes

Play or sing the same part several times, and keep the best of each.

![Four takes of a clip, one below the other. The row above them shows which one is heard from where on](src/app/assets/takes.png)

- **● TAKE** above an audio clip records into it, each time around another take, until you click **● END**. The newest whole take is heard, unless you have already put something together. What you break off becomes a take if it is at least a bar long, or half of the clip.
- Every take has a lane. **Draw across a lane** and this take is heard there. A click gives it the whole section. The row above the lanes shows what is heard.
- In that row, double-click to split a section, drag a seam to move it, and double-click a seam to take it away. They stay on sixteenths unless you hold **Shift**. **FADE MS** says how long two takes sound together at a seam.
- At the left of a lane, **▶** plays this take alone, **M** mutes it, and **×** takes it away. The star keeps it when **TIDY** removes all takes that are not heard.
- Hold **Option** and drag a take to slide it under the clip. The tempo knob also belongs to the chosen take.
- **FLATTEN** makes one new sound of what is heard and gives it a clip of its own. The clip with the takes stays.

Nothing here changes a recording, and the files stay on the disk even if you delete a take. A clip holds up to 64 takes and 256 sections. In the [map mode](#map-mode), a pedal can start the next takes, and pads can choose among them.

### Taking a sound apart

**Watershed** splits the sound of an audio clip into streams: its voice, its drums, its bass and the rest. Click **VOICE DRUMS BASS REST** below the knobs of the clip, or **VOICE REST** if you only want the voice by itself.

![A song that was taken apart. Its four streams have tracks of their own beside it, and the voice is open below](src/app/assets/apart.png)

- You can play on and change things in the meantime. The clip shows how far it is, and **×** there or **CANCEL** below ends it.
- Every stream gets a track of its own beside the old one, and **goes through the old track**. So the effects, the fader and the automation there still work on all of them. **S** on a stream plays it alone, and **S** on the old track plays them together. The triangle in the head of the old track hides them, as in a [group](#groups).
- The old clip falls silent and stays where it is. Undo brings back what was there before.
- If the clip plays, its streams go on in the middle of it. If not, launch the whole row to hear them. The streams of a clip on the timeline lie there, below it.
- Together, the streams are the sound of before. What is not in the sound gets no track, and a clip with nothing but drums stays as it is.
- Other clips of the same track share the new tracks. The same clip once more gets new streams in the place of the old ones.
- Several takes become one sound first.
- The streams are 32-bit WAV files, in a folder of their own beside your recordings. Whoever wants the same once more gets them from there. **File > Collect Sounds** takes them along.

This needs macOS 15 and a network, which does not come with Symbiosis: [SubRoFormer](https://huggingface.co/archimickey/SubRoformer), about 220 MB. This gets it, checks it, and puts it where Symbiosis finds it by itself:

```sh
tools/watershed.sh
```

You can also download the folder `coreml/base-4stem-perceptual-200k-fp16-v1` from that page and choose it when Symbiosis asks for it, or later with **Create > Network for Watershed**. The work is done on your Mac, and no sound leaves it. An M3 Pro needs about 13 seconds for a minute of music, and much longer if its battery is almost empty.

In the [map mode](#map-mode), a key can do the same as the buttons.

### Freezing a track

**FREEZE**, behind the devices of a track, puts its sound in the place of its devices. They rest and cost nothing, however heavy they are. Shift+Command+F does the same.

- The track plays on from audio clips, one for each of its clips in the grid and on the timeline. They keep their names and their places.
- Its fader, its sends, its mute and its group stay as they are, and so does what moves them. The sound is taken right before the fader.
- Loops are taken once they have gone round for a while, so that the echoes of their end are in their beginning. On the timeline, each clip lasts until it is quiet.
- You can play on in the meantime. **CANCEL** ends it. If you change the track before it is done, it stays as it is and Symbiosis says so.
- **UNFREEZE** brings the devices and the old clips back as they were. What you did to the audio clips goes. All of it can be undone, and the song keeps both.
- **KEEP THE SOUND**, or Option+Command+F, throws the devices away and leaves an ordinary audio track.
- The files are 32-bit WAV files in the folder **Frozen** beside your recordings.

A tempo that you change later moves the loops of the grid along, but not what lies on the timeline. Freeze the track again for that. Tracks that others go through, decks, and tracks that play instruments outside of the computer cannot be frozen. A frozen track holds up to twelve minutes of the timeline.

### Taking tracks and devices into another song

**⌘C** copies the track or the device that you touched last, **⌘X** takes it away as well, and **⌘V** puts it into the open song, also after you have opened another one.

- **Songs**, the last folder of the browser, has the projects in `Music/Symbiosis` and in the folders of songs that you opened. Open a song there to see its tracks. Drag one onto the grid or the timeline, or double-click it. The song itself is not opened.
- **A track** brings its devices, its clips on the grid and on the timeline, its macros and everything that moves its knobs. A group brings its tracks along, and a frozen track its devices.
- **Its sends** go to the return with the same name, or to one without a name that has the same effects. If there is none, that send is at zero and Symbiosis says so.
- **The tempo and the chords** of the open song stay. Cables from tracks that did not come along are left out.
- **A device** goes behind the chosen one, or to the end of the open track. An instrument takes the place of the one there. Parts of a patch only go with their track.
- **Out of an earlier version:** look at it in **VERSIONS**, copy a track or a device there, go back and paste.

### Notes from a sound

**Starling P06** listens to a sound clip and writes down its notes. Click what it should listen for, below the buttons of Watershed:

| Button | For | The new track plays |
| --- | --- | --- |
| **MELODY** | One note at a time: a voice, a bass, a flute, a lead | Vela 08 |
| **CHORDS** | Several notes at once: a piano, a guitar, bells, pads | Coral Reef 12 |
| **DRUMS** | A beat. It tells kick, snare and hats apart | The drum rack |

![A flute with the melody that Starling P06 heard in it, on a track of its own beside it](src/app/assets/starling.png)

- The notes lie on a new MIDI track beside the sound, in a clip of the same length, and are notes like any others. Launch the row to hear both, or mute the sound and keep the notes.
- It hears the clip as it plays: transposed, backwards, warped, with its takes and in time with the song.
- **FEWER** and **MORE** decide how sure it has to be of a note. They work at once and do not listen again.
- **BENDS** writes how a melody slides and shakes into the pitch wheel. Without it, every note is straight.
- As soon as you change one of the notes, the three buttons rest and leave your work alone.
- A song with everything in it is hard to hear. [Take it apart](#taking-a-sound-apart) first and let Starling P06 listen to the streams.

If the lower part is low, the headings and these three buttons are not there. Pull its upper edge up.

**While you play.** Starling P06 is also an audio effect, on the shelf **Pitch and resonance**. Put it on a track with a sound or an input and click **PLAY A TRACK**. That makes a synth track that plays along. Any other MIDI track can listen too: choose the Starling P06 under **FROM** in its devices. Arm the track to record the notes.

| Setting | What it does |
| --- | --- |
| **HEARS** | What it expects: anything, a voice, a guitar, a bass, a whistle or a beat. It is quicker and surer if it knows |
| **FLOOR DB** | Nothing below this level is a note |
| **STEADY** | How many milliseconds a new pitch has to last before it counts |
| **BENDS** | Whether the pitch wheel follows what lies between the keys |
| **VELO** | How much the loudness of the sound decides that of the notes |
| **OCTAVE** | Moves the notes |
| **SOUND** | Lets the sound through, or only the notes |

It hears one voice at a time this way, 25 to 45 ms late in the middle of the keyboard and 50 to 70 ms in the bass, because a low tone needs that long to be one. In the [rack](#the-rack) it has jacks for the notes, the pitch, a gate, the level and how bright the sound is, so a voice can also move a filter.

## Automation

![The automation view: the cutoff of Vela 08 rises with its clip and falls back in steps. The list at the left shows what else moves](src/app/assets/automation.png)

A clip can move everything that turns: the knobs of instruments, effects, plug-ins and rack modules, levels, pans, sends and mutes, and the wheels of a keyboard. **AUTOMATE** above the clip shows that, one lane at a time. A lane belongs to its clip and goes round with it.

The list at the left begins with what moves already. Below that are the mixer and the devices of the track, with all of their knobs. The arrows lead to the other tracks, the returns and the master. Whatever you turn anywhere on the screen comes into sight here.

| Tool | What it draws |
| --- | --- |
| **STEP** | One value for each step of the grid |
| **LINE** | A straight line from where you press to where you let go |
| **CURVE** | The same, but it begins or ends slowly |
| **FREE** | Whatever your hand does |

- **Corners:** double-click to set one or to take it away, and drag it to move it. Drag the ring in the middle of a line to bend the line, and double-click it to make the line straight.
- **GRID** goes from 1/32 to 8/1, or off. **Shift** draws freely, and **Option** draws a straight line with every tool.
- **START** is the value at the beginning. Drag it like a knob, or double-click it for the value of the knob itself.
- What has only a few positions, such as the shape of an LFO, goes in steps.
- **CLEAR** takes the lane away. A copied lane can go to any other knob, and into any other clip.

### Song automation

Use **SONG AUTO** in the footer or **Shift+A** for a ride that continues through empty bars and across clip changes. Choose a track, device or master control in the list. Draw with the same tools as clip automation. The ruler uses song bars, and you can click it to set the edit cursor. The timeline and the lane share zoom and scrolling.

**SONG ON** in the footer means Touch, Latch and T/L write to song lanes, including when you switch to the mixer. Set the mode on the target track. For master controls, use the selected track. **WRITE** in **MIX** starts a Latch pass over that track's existing song lanes. Press **Shift+A** again to finish the pass and return writing to clips. Playback continues to read song lanes in both the grid and timeline. When two lanes target the same knob, the song lane takes precedence over the clip lane. Clearing the song lane reveals the clip lane again.

To edit one passage, select time in the timeline and press **RANGE** or **5**. Without a timeline selection this uses the loop boundaries. The shaded interval stays fixed until you toggle **RANGE** off.

- **⌘C** copies that part of the current lane. Click the lane ruler and press **⌘V** to place it there. **⌘X** also resets the source interval to the knob's underlying value.
- **SMOOTH** or **6** softens changes between adjacent corners while keeping both ends. Stepped controls keep their values.
- **RESET** or **7** holds the underlying value throughout the interval. **CLEAR** removes the entire lane, including points outside the selection.

Song automation currently holds up to 64 knob lanes and 4,096 points in total. MIDI keyboard expression stays with its clip. Song lanes keep their absolute times when you copy or move a clip. The song writing destination always starts off when you load a project. Projects containing song lanes require a version that understands project format 13.

### While the song plays

The five buttons above the list say what the clips of a track do with the knobs, and so does the button in the mixer.

| Mode | |
| --- | --- |
| **READ** | The knobs follow the clips |
| **TOUCH** | What you turn goes into the clip, as long as you hold it |
| **LATCH** | What you turn goes into the clip. When you let go, it stays where you left it until the clip or the song ends |
| **OFF** | The knobs stay where you put them, and the lanes wait |
| **T/L** | Level faders use Touch. Other controls use Latch |

With clip automation selected, choose **LATCH** and click **WRITE** in [**MIX**](#mixing) to start writing the playing clip’s existing control lanes from their current values. This replaces the automation ahead as playback advances. Each pass starts with a fresh click.

- A dot beside a knob is blue during preview, yellow if a clip moves it, red while you write, and grey if you have taken it over.
- In **READ**, your hand is stronger than the clip until the clip starts again. **RESUME** at the top gives all knobs back at once.
- The knob itself does not change. If no clip moves it any more, it goes back to where you had put it.
- Only the corners of what you turn are kept, so it is easy to change afterwards.
- The knobs of a MIDI device write as well. They count as let go once they rest for half a second.
- A clip that moves to another track moves the same devices there, and the mixer of that track.

## Instruments

### Playing chords on a synth

Open [Vela 08](Docs/Vela%2008.symbiosis) and play a chord. The project opens with eight voices, Flock M01 chorus and Temple R01 reverb. It has no recorded notes. Press **M** to play on the computer keyboard.

In **Devices** or **Rack**, click **MONO** or **2** through **8** beside the instrument name. On a modular patch, use the **Voices** header. The selection is the number of independent notes. Each unison layer uses another voice per note, so selecting eight notes sets **UNISON** to one. Undo restores both settings. In the plug-in editor the same buttons sit above the controls.

- **Vela 08** starts in mono. In poly mode each key has its own oscillator, filter, amplifier and envelope. **AGE** adds differences between voices.
- **Grain 24** and **Coral Reef 12** start at **ALL**. Click it to restore their original ranges. The limit on Grain 24 applies to pitched notes. Its drums play independently.
- **Wolf 16** has one to eight voices. Pad triggers in DRUM CANYON keep their drum behavior. External instruments and third-party plug-ins control their own polyphony.

![Vela 08 with eight voices selected and two effects on the track](src/app/assets/vela-08.png)

The [model guide](Docs/Models.md) lists the numbers and sound types. You can still search the browser by a former name. Existing songs keep their track labels, settings and routing. The preset menu reads older folders under **Legacy** and leaves the files in place. Save a copy before sharing with an older build. A new voice limit on Vela 08, Grain 24 or Coral Reef 12 needs a reader that understands it.

| Instrument | What it is |
| --- | --- |
| Vela 08 | An analog synth with a ramp oscillator, sub oscillator, resonant filter and voltage-controlled amplifier. Choose mono for legato bass or up to eight voices for chords |
| Grain 24 | A granular instrument with drums. It also takes its grains from a [sound of yours](#sounds-of-your-own-and-two-more-oscillators) |
| Wolf 16 | A 16-bit sampler. Each key plays the sound at its own pitch, and middle C plays it as it is. **VOICES** says how many notes sound at a time, up to eight. **PITCH** can also be **Fixed**, so that all keys sound the same |
| Delphi 31 | Two oscillators per note. Phase A45 lets the second oscillator and an envelope bend the first |
| Kestrel 32 | A sync lead that starts in mono. Overlap notes for a slide |
| Bison 33 | Three oscillators through a ladder filter. Use the wheel to bring in vibrato or modulate the first two oscillators and filter from the third |
| Mammoth 34 | A bass pedal patch. Two saws beat against each other and both envelopes hold while a key is down |
| Thunderhead 35 | Brass and strings with three oscillators and a ladder per note |
| Redwood 36 | Wide pads with two voices per key, moving waveforms and a morphing state-variable filter |
| Four Winds 37 | A vector synth: four wavetables at the corners of a square, and a path that every note walks between them |
| Banyan 38 | A matrix synth with two oscillators and [fifteen filter shapes](#vintage-circuits). A second Phase A45 moves the pulse width with a slow envelope |
| Condor 39 | Two layers per key, each with a high pass, a low pass and a dip envelope. Key pressure opens the filter. The wheel brings in ring modulation |
| Coral Reef 12 | A [divide-down synth](#coral-reef) with a separate envelope and filter for every key in **ALL** mode |
| Homing Pigeon | [A synth outside of the computer](#instruments-outside-the-computer), as if it were one of these |
| Kelp Forest 51 | A [West Coast](#west-coast-and-undertones) synth that does not quite repeat itself: a complex oscillator through a low-pass gate, with random voltages that move its folding |
| Bluebell 52 | An electric piano: a [struck tine](#driftwood) in front of a magnet. The harder the key, the more it barks |
| Ivory Gull 53 | A piano: [three strings](#strings-pipes-and-things-that-are-hit) under one hammer of felt, on a bridge and a soundboard |
| Nightjar 54 | Bowed strings: a [violin and a cello](#strings-pipes-and-things-that-are-hit) on the same notes, a few cents apart |
| Loon 55 | A woodwind: a [clarinet](#strings-pipes-and-things-that-are-hit) with a little of a flute beside it. The mod wheel blows harder |
| Trumpeter 56 | Brass: [two horns](#strings-pipes-and-things-that-are-hit) that blare when you play hard |
| Red Fox 57 | An acid bass that starts in mono with glide: [a folded wave](#west-coast-and-undertones) through a ladder of diodes. Hard keys bite |
| Luna Moth 58 | A pad that never sounds twice alike: [two Chameleons](#chameleon) into [Dragonfly F04](#a-cube-a-register-and-a-switch), led by the same slow chaos |
| Ant Colony 59 | Each key sends [a sequence through a cube](#a-cube-a-register-and-a-switch) of 64 cells and moves it to where the key is |
| Marsh Frogs 60 | Each key wakes [a melody that chooses its own way](#bursts-wandering-melodies-four-phases-and-tied-filters) around that note, with notes that croak in bursts |
| Voices | A patch of single modules for each oscillator, for up to eight notes at a time |
| [Cabinets](#cabinets) | Six patchable instruments built around three-oscillator banks, ring modulation, crossed envelopes and linear FM |
| [Celestial](#celestial) | Twelve playable analog patches, from single-voice basses and leads to eight-voice organs, pads and bells |
| [DRUM CANYON](#drum-canyon) | 48 drum pads for keys 36 to 83, each with a drum synth or a sound of yours |

Those from Delphi 31 to Condor 39, Kelp Forest 51, those from Bluebell 52 to Marsh Frogs 60, and the voices are made of [rack modules](#vintage-circuits). **CABLES** shows how, and you can change everything. They have eight voice cards, and two settings of their **Voices** module say how the keys share them. **CARDS** picks among the cards that have nothing to do: the one that has rested longest, the next one around, the lowest, any one, or the one that played this key before. **KEEP** says which keys go on sounding when all cards are busy: those pressed last, the lowest, the highest, or those that were there first. With one voice, that is the order of keys of an old monophonic synthesizer.

### Celestial

Open **Instruments → Celestial**, or press **⌘F** and search for `celestial`. Add words such as `bass`, `pad` or `sync` to narrow the list. Double-click a name to replace the instrument on the open MIDI track. In **Rack**, you can follow the cables and change any part of the instrument.

To try them side by side, open [Celestial](Docs/Celestial.symbiosis). Each track has one instrument and an empty clip ready for recording. Select a track and play a MIDI keyboard, or press **M** to play on the computer keyboard. The first four instruments start in mono. The other eight open in poly mode. All twelve respond to velocity, wheel and aftertouch.

![Celestial open in the browser, all twelve tracks in the grid and the components of Io in Devices](src/app/assets/celestial.png)

| Instrument | Inside the rack | Try this |
| --- | --- | --- |
| Io 61 | An Ion 47 oscillator through a diode ladder with a separately filtered Lyra 46 pulse underneath | Overlap bass notes to slide. Move the wheel from saw toward square and press to open the ladder. |
| Titan 62 | Two detuned Hydra 41 saws over a Hydra 42 sine that restarts with each note | Hold a low key and raise the wheel. The sub oscillator starts modulating the filter at audio rate. |
| Triton 63 | Two synced Rhea 48 oscillators through the two Rhea F48 filter circuits | Play hard to push the filters apart. Raise the wheel to mix in the ring modulator. |
| Mercury 64 | Two Pollux 44 oscillators with hard sync, Phase A45 and a Pollux F44 filter | Strike a note, then lift the wheel as the envelope falls. The upper oscillator sweeps while the lower one holds the pitch. |
| Saturn 65 | A Lyra 46 DCO and Castor 43 VCO with separate Lyra F46 filters and opposite stereo motion | Hold a chord. Sweep the upper band with the wheel and press to brighten the lower layer. |
| Neptune 66 | Two brass layers with independent Swoop A50 envelopes and a quiet triangle that bypasses both filters | Play a slow swell, bring in vibrato with the wheel, then lean on one note to bring it forward. |
| Europa 67 | Two Mira F45 filters feed four corners of a vector mixer | Use the wheel to move from low pass to band pass. Pressure brings out the upper octave. |
| Vega 68 | A pair of Hydra 42 oscillators, a ring modulator and separate Hydra A42 envelopes for the strike and the ringing note | Alternate soft and hard strikes. Raise the wheel to shorten the metallic attack and narrow the filter band. |
| Kepler-16b | Two Nix 49 voices with opposing filter envelopes | Hold a chord and move the wheel toward the upper chip. Part of the first oscillator also passes through the second filter. |
| Oberon 70 | A discrete oscillator feeding two pole-mix filters, one for the pick and one for the sustained note | Play short, accented notes. The wheel changes the waveform and pressure sweeps the phase filter. |
| Helix 71 | Three Hydra 42 oscillators tuned as organ stops, with a short percussion envelope | Hold a chord and raise the wheel to speed up the movement across the speakers. |
| Andromeda 72 | A separate vector path for each key moves among Pollux 44, Castor 43, Lyra 46 and Mira 45 oscillators | Let a chord evolve. Use the wheel to steer across the mix and [MPE timbre](#mpe-and-per-note-expression) to move up and down. |

### Cabinets

Open [Cabinets.symbiosis](Docs/Cabinets.symbiosis), select a track and play. Each has an empty clip for your own performance. To use a patch in another project, open **Instruments → Cabinets** on a MIDI track and double-click its name. **⌘F** also finds them by `cabinets`.

![The Cabinets folder and six playable tracks, with the mixer, filter, envelopes and dual VCA of Enceladus 81 in Devices](src/app/assets/cabinets.png)

The first three use separate AR and ADSR envelopes, two gain paths, a ring modulator and sample-and-hold. The other three use a shared pitch controller and a bank of Hydra 42 oscillators. **Rack → CABLES** lets you trace, mute and replace the connections.

| Instrument | How it works | Play it |
| --- | --- | --- |
| **Enceladus 81** | A saw, a pulse, a low triangle and pink noise meet in a driven mixer. One envelope holds the body of the note and another adds a brass attack. | Overlap notes for a glide. Raise the wheel to narrow the pulse and push the mixer harder. Pressure opens the filter. |
| **Miranda 82** | An octave pair feeds a ring modulator. A dry triangle starts the note just before the reed swells. | Strike harder to bring out the attack. Raise the wheel to move the upper triangle toward a saw, then press to brighten the reed. |
| **Nereid 83** | Each key runs a separate filter sweep. At the end of each cycle a new held voltage moves the pan and pulse width. | Stagger the notes of a chord so the sweeps fall out of step. Move the wheel to speed them up. Pressure lifts the cutoff. |
| **Pleiades 84** | Two Hydra 42 oscillators at concert pitch and one an octave below feed a Hydra F42 ladder. Two Hydra A42 envelopes shape the filter and loudness. | Slide between notes. The wheel moves the two pulse widths in opposite directions. Press for vibrato and a brighter tone. |
| **Rigel 85** | Two oscillators modulate a third through its linear FM jack. One is an octave above it, the other a twelfth. | Play softly for round tines. Strike harder for a sharp hammer, press to sustain the octave modulation and lift the wheel to introduce the twelfth. |
| **Hyperion 86** | Two reeds pass through a moving notch. A high flute takes a separate path around the filter. | Hold a chord for the flute to come in. Raise the wheel to narrow the notch and speed up the pulse movement. Pressure moves the notch higher. |

#### Four modules to reuse

Find **Geyser** in **Modules → Envelopes and LFOs** and the other three in **Modules → Vintage circuits**. Each works on up to eight voices. The small graphs show how the knobs shape the signal. They leave out the changing voltages at the native jacks.

- **Trident** takes **Pitch** in octaves. **Bend** moves all three outputs by the number of semitones set on the panel per unit of CV. **B TUNE** and **C TUNE** set intervals. **DETUNE** shifts B down and C up in cents, and **Spread** adds 50 cents at +1. Patch **Width** to several PWM inputs for one shared sweep.
- **Geyser** rises on a gate or trigger. **Gate** holds at the peak until release, **One shot** completes both stages, and **Cycle** repeats while held. A trigger alone plays a complete shot. **Time** at +1 runs 16 times faster, −1 runs 16 times slower. **Inverse** is the negative envelope. **End** sends a one-sample pulse each time the release finishes.
- **Spillway** mixes four stereo inputs. **Clean** takes the sum before saturation and output level. **Drive** adds up to 12 dB at +1, **BIAS** changes which side rounds off first and **Inverse** flips the polarity of **Out**.
- **Headwaters** pairs a linear amplifier with an exponential one. Both pass A until you plug a second sound into B. Raise **B** to hear the second path. **Lin** and **Exp** default to full gain and close at zero. **Linear** and **Curve** let you take either signal before the pan control.

Try a change on **Nereid 83**. Mute the cable from Geyser’s **End** to the noise module’s **Clock**. Pan and pulse width now follow the noise module’s own clock. Unmute it to bring each change back to the bottom of the filter sweep.

#### Building another factory patch

[Enceladus 81](src/app/cabinet_arp.zig) and [Pleiades 84](src/app/cabinet_moog.zig) are working examples. Give each part a local name, set its knobs by their panel names and list the cables by their jack names. The first part receives notes, the last supplies audio and `.under = true` puts a part on the second row. [Voice.build](src/app/voice.zig) checks the settings, jack types and duplicate cables at compile time. Adding a patch needs no changes to the audio callback.

The [device definitions](src/rack/cabinet.zig) and [panels](src/app/ui/gauge.zig) share the same curve calculations. Run `zig build test-app -- cabinet` to exercise the controls, routing, browser and saved projects. Set `SYMBIOSIS_WRITE_CABINETS=1` for the showcase test to regenerate the example project.

### Coral Reef

![Coral Reef 12 in the rack](src/app/assets/reef.png)

Coral Reef 12 has twelve oscillators, one for each note of the scale. A divider halves each frequency for every octave below. In **ALL** mode every key has a dedicated envelope and filter, so even a full keyboard can sound together. The octaves of a note stay locked together. **DRIFT** sets how far different notes move apart.

- **WAVE** is a saw, a square, a pulse whose **WIDTH** the slow wave moves by **PWM**, or a triangle.
- **TEMPER** tunes the twelve: in even steps, with pure thirds or pure fifths over C, in quarter-comma meantone, or as Werckmeister did. With all but the first, only C stays where it was.
- **PEAKS** mixes in three narrow bands above **PEAK HZ**, which wander up and down by **SWEEP**.
- Key pressure opens the filter on that key. Layer three instances with different tunings and waves for a broad ensemble.

### Drums

![DRUM CANYON in Devices with a Dust Kick K18, pad mixer and transient controls](src/app/assets/canyon48-rack.png)

Click a [DRUM CANYON](#drum-canyon) pad to play it and show its settings. The arrows put another synth on it or leave it empty. **LEVEL** and **PAN** belong to the pad. A hit silences the other pads with the same **CHOKE** number, as a closed hi-hat does with an open one. The pad mixer’s **ATTACK** and **SUSTAIN** shape the strike and tail of samples and synths. Old kits keep General MIDI aliases until you load a sound on the corresponding upper pad.

Fifteen of the synths are ports of plug-ins by the same author. Each of them also works on its own:

| Synth | Sound |
| --- | --- |
| [Vampyre K01](https://github.com/deastrobooking/VAMPYRE) | Kick on a low-pass gate |
| [Mutant K02](https://github.com/deastrobooking/Snare), [Wizard K03](https://github.com/deastrobooking/DARK_WIZARD) | Snares |
| [Clap K04](https://github.com/deastrobooking/Monster_Clap) | Clap of up to twelve layers |
| [Hat K05](https://github.com/deastrobooking/MONSTER_HAT) | Closed and open hi-hat in seven flavours |
| [Cambria K06](https://github.com/deastrobooking/BUTTERFLY-SNARE), [Moth FM K07](https://github.com/deastrobooking/BUTTERFLY_FM), [Moth FX K08](https://github.com/deastrobooking/BUTTERFLY-FX) | Sound chips: whole kits, four-operator FM, arcade effects |
| [TON 618](https://github.com/deastrobooking/TON_618), [Neutron K12](https://github.com/deastrobooking/Neutron_Death) | Impacts |
| [Sylva K09](https://github.com/deastrobooking/TREEOFLIFE) | Animal voices |
| [Tide K10](https://github.com/deastrobooking/Water_Temple), [Basalt K11](https://github.com/deastrobooking/STONE_TEMPLE) | Water and struck stone |
| [Nest K13](https://github.com/deastrobooking/BUTTERFLY_NEST) | 28 drums in one, chosen with **MODEL**: struck objects, a plucked string, a bongo, and kits after classic analog machines. Without its output filter. Box Elder has the same 28 |
| [Wolf 16](https://github.com/deastrobooking/Wolf-16-Sampler) | A sampler with eight original sounds, fifteen Grain drums and your own samples |
| Dust Kick K18, Dust SD K19, Dust Hat K20 | Compact vintage voices with pitch and decay. Shape the beater, snare snap or metallic partials |
| Pulsar BD K21, Pulsar SD K22 | Tune the body with **ROOT**, **OCTAVE** and **CENTS**. Set the attack with **FM**, **RATIO** and **FM MS** |
| Drumskin K23 | Modeled tom, snare or bass drum. Adjust strike position, stick hardness and decay |

Three more are [physical models](#strings-pipes-and-things-that-are-hit) and have no original: **Bullfrog K14**, a drum skin, **Comet K15**, cymbals and gongs, and **Pine Cone K16**, things that are shaken. **Scorpion K17** adds up to eight tones that fall and fade, each in its own time, and folds them together. **TONES OF** lays them as those of a string, a skin, metal or glass. It makes kicks, toms, cowbells and hats, and much between them.

**Your own samples:** drop them on the pads or on a Wolf 16, or open them with **LOAD**. On a pad, several files fill the pads that follow. Besides sound files it reads the raw `.brr` blocks of the console.

- A click on the waveform plays it. The red part is what lies between **START** and **END**.
- The first sample turns **DROP** and **DRIVE** off and **SUSTAIN** and **CUTOFF** all the way up, so that you hear it as it is. The next ones leave the knobs alone.
- On a pad, a sample plays to its end. Off the pads, it ends with its key, unless you switch **ONE SHOT** on.
- On a pad, on the drum lane or with a **KEY** of its own, a Wolf 16 plays every note at the pitch of the sound itself. **TUNE** moves that.
- Samples are mixed to one channel. They are up to 30 seconds long, or about 15 at 96 kHz.
- **MODEL** chooses the machine that a sound seems to come from. The designs use techniques from several generations of sampler hardware. On the four new models, **DRIVE** precedes conversion, **BITS** can lower the bit depth to four and **CRUSH** slows the clock down to 4 kHz.

| Model | How it plays |
| --- | --- |
| Console 4 | Squeezed to four bits per step, as in the original. What Wolf 16 began with |
| Clean 16 | The sound as it came, in sixteen bits |
| Home 8 | Eight bits, each frame held until the next, behind a gentle low pass |
| Beat 12 | Twelve bits at 26 kHz. A higher or lower pitch leaves frames out or says them twice |
| Rack 12 | Twelve bits, with a steep filter that follows the pitch, so that low notes are dark |
| Early 8 | Eight bits that are finer where the sound is quiet, with a filter that follows the pitch |
| Studio 16 | 44.1 kHz, up to 16 bits, interpolated output and four-pole filtering |
| Punch 12 | 26.04 kHz, up to 12 bits, held output with converter mismatch and four-pole filtering |
| Pocket 8 | 16 kHz, up to 8 bits, held output with stronger mismatch and two-pole filtering |
| Variable | Up to 48 kHz and 4–16 bits with a two-pole filter |

**Loops:** **LOOP** goes round between **L FROM** and **L TO** for as long as a key is held, **Forward** or **To and fro**. **L FADE** blends the end of the loop into its beginning. Without a fade, Wolf 16 looks for a place nearby where nobody hears the seam. If a file says where its loop is, Wolf 16 takes that over and switches **LOOP** on. A click on a pad plays its sound once.

**One instrument from many sounds:** drop several files or a folder on a Wolf 16 on a MIDI track. Every sound gets its own keys. Which ones, it reads from the file, or from its name: `Piano C3 v2.wav` is the second of the layers at C3, and `rr1`, `rr2` take turns. Without either, it listens for the pitch. **KEYS** shows who has which keys and how hard they have to be struck. Drag the edges and the middle to change that, **ROOT** moves the key at which a sound plays as it is, and **×** takes it out. There is room for 128 sounds.

- The project keeps the samples, so it does not need the files any more. It keeps them in sixteen bits beside the squeezed blocks, which makes it larger. A sample that was saved by an earlier version, or read from `.brr` blocks, only has its four bits, under every model.

## MIDI effects

They stand in front of an instrument. Most change the notes it gets.

| Effect | What it is | What it does |
| --- | --- | --- |
| Ibex N01 | Arpeggiator | Plays the keys that are down one after the other, in nine ways and over up to four octaves |
| Orion N02 | Chords | Adds up to five notes to each key, as a chord with a name or by hand, together or strummed |
| Sheepdog N03 | Scale | Moves every note into one of 18 scales, or leaves out those that are not in it |
| Updraft N04 | Transpose | Moves notes by up to four octaves and keeps them between two keys |
| Bear Paw N05 | Velocity | Makes notes softer or harder, evens them out, or lets chance play along |
| Tumble N06 | Random pitch | Moves some of the notes by steps that chance decides about |
| Wishbone N07 | Chance | Lets notes through by chance, or only one in so many |
| Hourglass N08 | Note length | Gives every note the same length, in time with the song or in milliseconds |
| Cuckoo N09 | Note echo | Repeats each note up to 16 times, softer and higher or lower each time |
| Hailstorm N10 | Ratchet | Turns some of the notes into rolls of up to twelve hits |
| Flyway N12 | Follows the chords | Moves every note onto the [chords](#chords) of the song or their scale, plays their bass, or the whole chord from one key |
| [MIDI Control](#midi-control) | Hardware controls | Sends CC, NRPN or SysEx from eight knobs and passes notes and expression on to the instrument |
| Zones | Splits and layers | Gives each of up to four instruments its own keys and strengths, [described below](#zones-splits-and-layers) |
| Halo N11 | Euclidean beat | Repeats the keys that are down on beats that lie as evenly as they can on up to 32 steps |

For long patterns, **RATE** on Ibex N01 and Halo N11, **SYNC** on Hourglass N08 and Cuckoo N09, and **SPAN** on Hailstorm N10 go up to **8/1**. Turn past **1/64** to reach **2/1**, **4/1** and **8/1**. This keeps the earlier positions available to saved presets. Symbiosis also adjusts older project automation, macro ranges and MIDI mappings to keep their timing.

### Zones: splits and layers

![Zones with three instruments: a bass below middle C, an FM synth above it, and a sampler that is switched off](src/app/assets/zones.png)

Put **Zones** from the browser on a track, and the instrument that is there becomes layer A. **+ LAYER** on another line makes that line wait: double-click an instrument in the browser, or drop an instrument or a sound on the line. Plug-ins work as layers like everything else.

- **LOW** and **HIGH** say which keys a layer plays, and **SOFT** and **LOUD** how hard they have to be struck. **SHIFT** moves its notes by half steps. Drag the numbers like knobs. Clips, macros and MIDI controls can move them too.
- The letter in front of a line switches the layer off and on. **×** removes it.
- **WHO PLAYS** decides what happens where layers overlap: all of them play, they take turns, chance picks one, or only the first one plays.
- A note always ends in the layer in which it began, whatever you turn in between.
- **Blend** stands behind the layers and sets the level and the side of each one.

In the rack, each zone is a jack with notes, so it can also lead to a MIDI effect, or to other zones if four are not enough. An instrument that you put on the track in the usual way replaces all layers.

## Audio effects

| Effect | What it is | What it does |
| --- | --- | --- |
| Peaks E08 | 8-band EQ | Bands of any type, with cuts of 12 or 48 dB per octave |
| Rivers E03 | 3-band EQ | With a switch to cut each band |
| Sandstone E12 | Passive EQ | [One network for all of its knobs](#compressor-equalizer-and-what-listens-to-the-spectrum), so that lifting and cutting the bass at once does something of its own |
| Causeway E15 | Fixed filters | Twelve narrow bands between a low pass and a high pass, each with a level. A **PATTERN** plays the bands one after the other, free or in time with the song |
| Geode E16 | Filter cube | [Eight filters at the corners of a cube](#cubes-bands-bits-and-memory), and a point that moves between them |
| Rainbow E17 | Tuned bands | [Sixteen bands that ring](#cubes-bands-bits-and-memory), tuned to a chord, and that can trade their loudness |
| Moon Tide E14 | Moving filter | Moved by the level of the sound and by a slow wave |
| Compass D16 | Level and width | Level, width, side, mono bass, swapped or inverted channels |
| Boa D01 | Compressor | [Presses what is loud, or lifts what is quiet](#more-compressors), and the other way round. With a jack for a side chain, and one that sends what it does as CV |
| Badger D02 | Vintage compressor | [Five kinds of compressor](#compressor-equalizer-and-what-listens-to-the-spectrum): transistor, optical, tube, VCA and diodes |
| Wolverine D03 | Two compressors | [One after the other, or side by side](#more-compressors), each of any of those five kinds |
| Badlands D04 | 5-band compressor | [A compressor of another kind for each band](#more-compressors) |
| Tundra D05 | Spectral compressor | [Evens out a thousand narrow bands](#more-compressors), or gives a sound the balance of another |
| Undertow D07 | Drawn ducking | [Pulls the sound down along a curve that you draw](#more-compressors), with the beat, a kick or a gate |
| Pebble D06 | Peak smoother | [Turns down only the tones that stick out](#compressor-equalizer-and-what-listens-to-the-spectrum), or those that a second sound needs |
| Airlock D08 | Gate | With the same two jacks |
| Firmament D09 | Limiter | Looks 1.5 to 6 ms ahead, so nothing passes **CEILING**. With **PEAKS** on **Between**, neither does what the wave does between two samples. **AUTO** lets go quickly after a single peak and slowly in a loud passage, and **SPLIT** takes more from the band that causes a peak |
| Chimera D12 | 3-band compressor | Presses each band down from above and lifts it from below |
| Stampede D13 | Drum punch | Drive, crunch, transients and a low boom |
| Finch D10 | Microdynamics | Makes starts and tails stronger or weaker, in nine bands by themselves. **DELTA** plays only what it changes |
| Timber D11 | Clipper | Cuts peaks off at **CEILING**, and **KEEP** holds on to the detail that rides on top of the bass |
| Bedrock E18 | Bass management | A subsonic cut, mono below a chosen pitch, overtones and an octave below, and turned phases that even out a lopsided wave |
| Tidemark D14 | Loudness meter | Loudness in LUFS, its range, the true peak, and how alike the two sides are |
| Conflux X01 | Console | An amplifier for every track, a supply that they share, and the amplifier and transformer of the bus |
| Glowworm X02 | Preamp | [Nine circuits](#the-studio), from a triode to discrete transistors, one to three in a row, between two transformers |
| Lodestone X03 | Tape machine | Three kinds of tape at five speeds, with wow, flutter, hiss and age |
| Transient D15 | Attack shaper | Makes the start of a sound stronger or softer. **Hit** sends a signal at each start |
| Color X13 | Tubes and iron | Tubes, transistors and transformer iron, in eight models |
| Hearth X04 | Saturation | Eight curves, from a warm one to folds and a hard clip |
| Dragon X05 | Drive and fuzz | Overdrive, distortion and fuzz with tone controls |
| Porcupine X06 | Circuit pedals | [Six drive and fuzz pedals](#pedals-amplifier-and-cabinet), each solved as its circuit |
| Bull Elk X07 | Amplifier | [Six kinds of amplifier](#pedals-amplifier-and-cabinet), with the tone network solved and a supply that sags |
| Hollow X08 | Speaker cabinet | [Six boxes and three microphones](#pedals-amplifier-and-cabinet) that you move |
| Wildfire X09 | 3-band drive | [Bends bass, middle and treble each for itself](#compressor-equalizer-and-what-listens-to-the-spectrum), and can follow how loud they are |
| Crusher X10 | Fewer bits | Fewer bits and fewer samples |
| Termite X11 | Bit logic | [Treats each sample as eight bits](#cubes-bands-bits-and-memory), and turns, swaps and compares them |
| Regolith X12 | Noise and grit | Noise or a tone that roughens the sound |
| Fold X15 | Wave folder | [Turns the tops of a wave back on themselves](#west-coast-and-undertones), so that a plain tone grows overtones |
| Lumen E19 | Low-pass gate | [Opens and darkens as one thing](#west-coast-and-undertones), and rings out like something that was struck |
| Flock M01 | Chorus | Chorus, string ensemble, vibrato, a wide one that hardly wavers, and a choir of several voices |
| Binary M02 | Chorus | Two bucket-brigade delays with linked clocks and an ensemble mode |
| Jetstream M03 | Flanger | Classic, through zero, or rising or falling without end. Free or in time with the song |
| Mercury M04 | Phaser | Up to twelve notches |
| Vane M05 | Pan and tremolo | Free or in time with the song |
| Maple M06 | Turning speaker | A horn and a drum that turn before two microphones, each with its own weight. A gate on **Fast** speeds them up |
| Crawler M07 | Drawn steps | [Sixteen steps that you draw](#time-that-is-drawn-stopped-and-held) move the level, a filter, the place or the drive |
| Doppler P01 | Frequency shift | Shifts every overtone by the same number of hertz, or rings |
| Valley T01 | Echo | In time or free, ping pong, worn tape, and ducked by the sound itself |
| Binary T02 | Delay | A time of its own for each side, as a clean, tape, bucket brigade or sampler delay. **HOLD** keeps what is in it, and it can play backwards |
| Pollen T03 | Grain echo | Plays short pieces of what it heard again, each from a moment, at a pitch and on a side of its own. **CHORD** keeps scattered pitches in tune, **GLIDE** bends each grain, **FLOCK** has them follow one another in waves, and **FREEZE** holds the sound and goes on over it |
| Canyon T04 | Tape head echo | [Four heads on a tape or a drum](#three-more-echoes). Turning the time bends the echoes, and **STOP** drags them down |
| Cricket T05 | Multitap echo | [Up to 32 taps in a pattern](#three-more-echoes) |
| Mimic T06 | Pitch echo | [Answers in another voice](#three-more-echoes): climbing, in chords or backwards |
| [North P07](#north-p07) | Chromatic tuner | Measures a single note, shows its frequency and cents from the target, and sends pitch, gate and error to the rack |
| Starling P06 | Sound to notes | [Hears the notes in a sound](#notes-from-a-sound) and plays a MIDI track with them |
| Temple R01 | Reverb | Up to a minute long, and **FREEZE** holds it |
| Basin R03 | Decay EQ hall | Bass, middle and treble each last as long as you say, up to a minute. The first echoes are those of a room of your size and walls |
| Cistern R04 | Vintage tank | The tank of early digital reverbs, at the sample rate and word length of its time if you like |
| Glacier R05 | Metal plate | A sheet of steel, aluminum, brass or gold, with a driver and two pickups that you move |
| Spring R06 | Spring tank | Four springs that chirp. A pulse on **Kick** hits the tank |
| Hoarfrost R09 | Spectral freeze | [Holds, blurs and delays a sound frequency by frequency](#time-that-is-drawn-stopped-and-held) |
| Fossil R07 | Convolution | Eight built-in spaces, or any sound file as one |
| Caves R02 | Reverb | 14 rooms from [Crystal Caves](https://github.com/deastrobooking/Crystal-Caves), among them halls, plates, a spring and a neural one, with shimmer, freeze, gated and reversed tails, ducking, dynamics and EQ |
| Wolf Echo R08 | Echo and reverb | The 16-bit memory echo and the reverb of [Wolf 16](https://github.com/deastrobooking/Wolf-16-Sampler) |
| Rattle T07 | Stutter | Repeats slices in time with the song. A gate on **Hold** repeats for as long as it lasts |
| Packrat T08 | Memory scrambler | [Puts pieces of the sound in the wrong places](#cubes-bands-bits-and-memory), by chance but always the same way |
| Oxbow T09 | Time bender | [Half speed, backwards, tape stop and scratch](#time-that-is-drawn-stopped-and-held), and back in time afterwards |
| Wind Harp P02 | Tuned strings | Five strings that the sound makes ring. **Pitch** plays them |
| Cobweb P03 | Singing strings | Up to sixteen strings on one bridge that sing along with what they hear, as in a sitar or a piano with the pedal down. **BUZZ** lets them rattle on the bridge |
| Shell P04 | Resonant body | A string, beam, marimba, membrane, plate or pipe that the sound strikes. **Pitch** plays it |
| Larynx P05 | Vocoder | Up to 40 bands. **Voice** speaks through **In**, through noise or through its own saws |
| Box Elder X16 | Whole chain | The ageing, crossed modulation, filter, delay and reverb of [Box Elder](https://github.com/deastrobooking/Box_Elder)'s drums |
| Flux X14 | Whole chain | The chorus, echo, reverb and distortion of [Z1](https://github.com/deastrobooking/Z1) |

A return track is a good place for a reverb or a delay. Turn its **LEVEL** or **MIX** all the way up there.

### North P07

Search for **tuner** or open **Audio effects → Pitch and resonance → North P07**. Drag it onto a track or into the rack. Play one note at a time and let the attack settle.

![North P07 on an audio track. The 109.21 Hz input is 12.5 cents flat of the A2 string at 110 Hz.](src/app/assets/tuner.png)

- **Guitar or bass** — On an audio track, choose the instrument’s input under **FROM** in **DEVICES**. Set **MONITOR** to **On**, or use **Auto** and arm the track. Place the tuner before distortion, chorus or delay. Choose **Guitar**, **7 string**, **Drop D**, **DADGAD**, **Open G**, **Open D**, **Bass**, **Bass 5** or **Bass 6**. There are also presets for ukulele, violin and cello.
- **Modular synth** — Connect the oscillator’s audio to **In** and use **Chromatic**. For a hardware synth, use the audio track input. Click **LOCK TO** to hold the current note while you adjust the oscillator. **TARGET** steps through fixed notes. **AUTO** returns to the nearest chromatic note or open string.
- **Tuning by ear and meter** — Click a string to lock it even when it is far out of tune. A negative reading means to raise the pitch, a positive one means to lower it. The center turns teal within two cents. The needle stops at ±50 cents and the number continues past it. **A4 HZ** changes the reference from 400 to 480 Hz in tenths, with 440 Hz as the default.
- **Quiet tuning** — **OUTPUT → Mute** silences the tuner's audio output while the meter and CV jacks keep working. Switch back to **Through** before playing or exporting. Direct monitoring on an interface is independent. **INPUT** chooses the stronger side automatically, a specific side or the mono sum. Raise **GATE DB** to exclude background noise.
- **Rack outputs** — **Pitch** follows the measured frequency in octaves relative to C4 at A4 = 440 Hz and holds the last value between notes. **Gate** is 1 while a note is detected. **Error** is zero at the target, −1 at 50 cents flat and +1 at 50 cents sharp, clipped to that range. Changing the reference changes the error while the measured pitch stays the same.

North P07 is a native Symbiosis module. It listens for a single fundamental from about 16 Hz to 4.2 kHz. Chords, beating oscillators or a loud sub-oscillator can give ambiguous readings. Isolate one string or oscillator at a time.

### The reverbs

![Basin R03 with its decay curve, Fossil R07 with the response it plays and Glacier R05 with its sheet, Cistern R04 and Spring R06](src/app/assets/reverbs.png)

Five of them work in ways of their own.

- **Basin R03** is sixteen delays that feed each other. **LOW S**, **MID S** and **HIGH S** are how many seconds each band lasts, and **LOW HZ** and **HIGH HZ** are where the bands meet. The curve shows what that comes to at each frequency. **ROOM W**, **D** and **H** are a room in meters, and **EARLY** is its first echoes, worked out from where its walls mirror the sound.
- **Cistern R04** is the tank of two halves from Jon Dattorro's paper on reverberators. **ERA** runs it at 29.8 kHz with 16 bits, or at 20 kHz with a 12-bit converter that changes its range, and both lose the top that such machines did not have.
- **Glacier R05** builds the modes of a thin metal sheet, 512 to 2048 of them: all the low ones and a share of the high ones. Size, thickness and metal set their pitches. Moving **DRIVE** or **PICK** changes which of them you hear. A signal on **Damper** shortens the ring.
- **Spring R06** holds low notes back less than high ones, as springs do, so a click comes back as a chirp.
- **Fossil R07** plays a sound through the impulse response of a space. **LOAD**, or drop a file on it: up to six seconds, in stereo. The song keeps the sound itself. **LENGTH**, **FADE**, **STRETCH** and **REVERSE** reshape the response, which takes a moment to be worked out again. It adds no delay.

On one core of an Apple Silicon Mac, Cistern R04 takes about 0.3 %, Basin R03 0.7 %, Spring R06 1 %, Glacier R05 0.6 to 2 % by its **MODES**, and Fossil R07 1 to 8 % by the length of its space.

### Pedals, amplifier and cabinet

![Porcupine X06 with the wave of a clipped tone, Bull Elk X07 with the curve of its tone controls and Hollow X08 with the response of its cabinet](src/app/assets/drive.png)

Put them in this order for a guitar or a synthesizer that should sound like one.

- **Porcupine X06** holds six circuits: **Mid drive** and **Uneven** with diodes around an op-amp, **Clear blend** with germanium diodes beside the untouched sound, **Hard** with diodes to ground behind a great gain, **Wall** with two clipping stages and a tone knob that leaves out the middle, and **Germanium**, a fuzz of two transistors. Where diodes or transistors bend the wave, the circuit is solved at every step, at four times the sample rate. **PICKUP** is the resistance of what plays into the germanium fuzz, which cleans up when less comes in. On one core of an Apple Silicon Mac, a pedal takes 1 to 5 % and Bull Elk X07 about 2 %. The germanium fuzz costs more, since its two transistors are solved together: about 6 % on a mono sound, and up to 27 % on two different sides full of noise.
- **Bull Elk X07** runs two to four triode stages into a tone network, two output tubes and a transformer. **BASS**, **MID** and **TREBLE** are one circuit, so each changes what the others do, as the curve shows. **SAG** lets the supply give way under loud notes. **Solid state** has transistors and no transformer.
- **Hollow X08** is the speaker and the microphone. **EDGE** moves the microphone from the middle of the cone, **DIST CM** moves it away, **PUSH** drives the cone hard and **SPREAD** adds a second one further out on the right.

### Three more echoes

![Canyon T04 with its four heads, Cricket T05 with its taps and Mimic T06 with the notes of its chord](src/app/assets/echoes.png)

- **Canyon T04** keeps its tape by the length and not by the time. A change of **TIME MS** changes the speed of the motor, so what is already recorded bends until it has passed the heads, and **INERTIA** says how slowly the motor follows. A slow tape loses treble. A jack on **Speed** moves the motor from outside.
- **Cricket T05** puts its taps into one bar, one beat or a time of your own: evenly, rushing, dragging, by the golden ratio, at prime numbers, as a Euclidean rhythm, swung or scattered. **SHAPE** fades them in or out, **TILT** dulls or thins the later ones, and **DROP** leaves some out. The same **SEED** always gives the same pattern.
- **Mimic T06** shifts what comes back. In **Climb** every repeat goes up or down by **INTERVAL** again, in **Chord** four taps play the notes of a chord one after the other, and **Reverse** plays each echo backwards.

### Compressor, equalizer and what listens to the spectrum

![Badger D02 with its curve and Sandstone E12 with its response, Pebble D06 and Wildfire X09](src/app/assets/badger.png)

- **Badger D02** is five compressors by what turns the sound down in them. **Transistor** is fast and listens to its own output, and **ALL IN** presses all of its buttons. **Optical** lets go in two steps, the second one slower the longer it was lit. **Tube** gets steeper the louder it is. **VCA** is clean, and **Diodes** are slow and thick. The picture shows the curve and what **ATTACK** and **RELEASE** mean in milliseconds for that kind. **COLOR** is how far the part bends what goes through it. **KEY CUT** and **KEY TILT** change only what it listens to, **LINK** ties the sides together, and **SIDES** can press the middle and the difference instead.
- **Sandstone E12** solves coils, capacitors and pots as one network, after the passive equalizers of the fifties. Turn up **LOW LIFT** and **LOW CUT** together: the bass rises, and a dip appears above it. The curve shows it. **MID DB** is a bell of its own that gets narrower the more it does.
- **Pebble D06** looks at the sound 94 times a second in about a thousand bands. **Resonances** turns down what sticks out from its surroundings by more than **SPARE DB**. **Side ducks** makes room for the sound on **Side**, only where the two meet. **HEAR** plays what it takes away.
- **Wildfire X09** has seven curves, two of which add only a second or a third overtone. **FOLLOW** drives a band more, or less, the louder it is, and **SIDES** drives only the middle or only the difference.

Pebble D06 and Hoarfrost R09 need 2048 frames, 43 ms at 48 kHz, to look at a sound. Tracks beside them wait for that. Each of these takes less than 1 % of a processor core.

### More compressors

![Badlands D04 with its bands, Undertow D07 with its curve, Wolverine D03 and Tundra D05](src/app/assets/presses.png)

- **Boa D01** has learned to do more. **DOES** says whether it presses what is loud, lifts what is quiet, drops what is quiet, or lifts what is loud. **RANGE DB** is the most that it may do, **HOLD MS** makes it wait before it lets go, and **AUTO** lets go quickly after a peak and slowly in a loud passage. **LISTENS** to **Back** hears its own output, as old ones did.
- **Wolverine D03** joins two compressors of any of the kinds of Badger D02. **ROUTE** puts B after A, sets them side by side, or lets one level drive both. **DRY** adds the sound as it was. **HEARS** is how each half measures, and **SIDE TO** says which of them listens to the side chain.
- **Badlands D04** splits the sound at four edges and gives each band a **CELL** of its own, slow light for the bass if you like, and fast transistors for the top. The picture shows the threshold of each and how far it is turned down. **AMOUNT** at 0 leaves the bands as they were, and **HEAR** plays one alone.
- **Tundra D05** does the work of a compressor in every narrow band by itself. **Line** presses towards a slope that you set with **LINE DB** and **TILT**, **Own balance** holds the sound to what it is on average, and **Side's sound** gives it the balance of the sound on **Side**. **LIFT** raises what is too quiet as well.
- **Undertow D07** ducks without listening to how loud something is. A curve starts with the beat, with a hit on **Side**, or with a gate. Draw it with the mouse. **ON** pulls only the bass down, and **AHEAD** is there before the kick is.

Tundra D05 needs 2048 frames, as Pebble D06 does, and Undertow D07 as long as **AHEAD** says. Badlands D04 takes about 2 % of a processor core, and each of the others less than 1 %.

### Time that is drawn, stopped and held

![Crawler M07 with its steps, Hoarfrost R09 and Oxbow T09](src/app/assets/oxbow.png)

- **Crawler M07** moves something in time with the song. Draw its steps with the mouse, in one stroke if you like. Two clicks bring a step back. **MOVES** says what they move, and the jack **Steps** sends them to anything else in the rack.
- **Oxbow T09** plays what it heard at another **SPEED**, for as long as **LENGTH**, then catches up. **Backwards** turns each stretch around, **Stop** lets the tape or record run down, and **Scratch** moves the needle by hand or by the clip. With **RUN** on **Jack**, a gate on **Hold** says when. **KEEP HZ** leaves the bass below it alone.
- **Hoarfrost R09** freezes the spectrum: **FREEZE** holds the moment and lets it live, **BLUR** and **SMEAR** soften it in time and in pitch. **ECHO** delays each frequency by a time of its own. **CURVE** says which ones come later, and **SPREAD** by how much.

### Cubes, bands, bits and memory

![Geode E16 with its response and the point in its cube, Rainbow E17 with the levels of its bands, Termite X11 and Packrat T08](src/app/assets/cube.png)

These four are after modules of modular systems.

- **Geode E16** has a filter at each corner of a cube, and **X**, **Y** and **Z** say where between them you are. There are six cubes: vowels, passes, stones, overtones, combs and hollows. **MOVE** walks the point around by itself, free or in time with the song, and **Morph** is a jack for it.
- **Rainbow E17** splits a sound into sixteen bands. Draw their levels. **TUNED** puts them on a chord, on the overtones of **ROOT**, or as an ear hears them, and **RING MS** says how long they sing. **SHIFT** and **MOVE** let the row of levels wander over the bands, which the light marks show. **TRADE** gives each band the loudness of another one, and with a cable on **Side**, the loudness of a second sound.
- **Termite X11** writes every sample as eight bits. **BIT 1** to **BIT 8** leave them out or turn them over, **TURN** and **ORDER** move them around, and **LOGIC** joins them with the bits of the sound on **Side**, of the sound itself before all that, of a counter or of noise. **CODE** decides what a bit is worth, and that changes everything. **FOLLOW** keeps the loudness of the original, so that silence stays silent.
- **Packrat T08** cuts time into stretches of **SYNC** or **LENGTH**. With **CHANCE**, one of them is repeated, turned around, shuffled, skipped or lost, and **DOES** says which of these. The same **SEED** does the same at the same place of a song. None of it makes the sound late.

### The studio

![A console, a tape machine and a loudness meter on the master](src/app/assets/studio.png)

- **Conflux X01** mixes the tracks itself if it is the first effect of a group or of the master. Every track then has a channel of its own, and only the bus behind them bends the sum. **SPREAD** says how much the channels differ, and a track keeps its channel when you open the song again. With **SAG**, a loud moment on one track leaves less room for the others. **BLEED** lets the two sides hear a little of each other. **Precise** only adds up. Behind another effect, or on a single track, the console has one channel.
- **Glowworm X02** changes the sound and hardly the level: **DRIVE DB** is made up for at the output. Its tubes and transistors are solved from their load lines. The transformers fill up with loud, low tones long before they do with high ones. The picture shows what becomes of a tone, and how loud its overtones are, the even ones in yellow.
  - **CIRCUIT** has three more: **Push-pull** tubes and **Class AB** transistors, which take turns and so make hardly any even overtones, and **Discrete** ones.
  - **STAGES** puts up to three of them in a row. **FEEDBACK** leads the output back, which makes the circuit straighter and its edge harder. **LOAD** is what hangs on the transformers, and **LOW CUT** a cut before all of it.
  - With **LEVEL** on **Driven**, **DRIVE DB** also makes it louder.
  - **SOURCE** is how weak the thing is that you plug in. A tube then loses the top, and an input transformer the lowest tones, which bend sooner as well.
  - **HEAT C** is the temperature. **Germanium** changes most: hot, it clips much sooner on one side. **Class A** changes a little, and **Class AB** gets smoother with warmth. The other circuits do not care.
  - **HUM DB** lets in the mains, with 50 or 60 Hz. **DRIVE DB** makes them louder, as it does the hiss.
- **Lodestone X03** magnetizes a tape that remembers what was there before. The slower it runs, the more of the highs get lost and the lower the bump in the bass is. More **BIAS** makes it cleaner and duller. **AGE** wears off the coating.
- **Tidemark D14** measures as streaming services and broadcasters do, after ITU-R BS.1770 and EBU R 128. It begins again with every **Play**, or when you click it. **TARGET** is only a line to aim at. It changes nothing about the sound.

## Motion

Open [Field.symbiosis](Docs/Field.symbiosis), press Play and switch to the rack to follow the cables. Gravity Seq plays a wavetable voice. Motion Field moves the filter cutoff and scans the wavetable through two separate routes in Mod Matrix. The example uses only native modules.

![Gravity Seq above Motion Field and Mod Matrix in the example rack](src/app/assets/motion.png)

Type **motion** in the browser to see the collection. The eight sequencers are in **MIDI effects**. The other forty devices are under **Modules**.

| Folder | Devices |
| --- | --- |
| Motion generators | Universal LFO, Curve Lab, Wave Morph, Phase Bank, Random Walk, Function Generator, Rhythm Shaper, Harmonic LFO |
| Nature | Motion Field, Gravity, Orbit, Pendulum, Swarm, Springs, Wind, Ripple |
| Chaos | Attractor, Logistic, Fractal, Cellular, Reaction, Hénon, Topology, Chaos Network |
| Life | Evolution, Forest, Colony, Mycelium, Predator, Migration, Growth, Emergence |
| MIDI effects | Gravity Seq, Markov Seq, Memory Seq, Euclid Seq, Orbit Seq, Phase Seq, Cell Seq, Phrase Seq |
| Motion processors | Motion Vector Mixer, Quantizer, Slew, Comparator, Math Lab, Audio Analysis, State Grid, Mod Matrix |

### Make a moving sound

1. In the rack, connect **X** of **Motion Field** to the cutoff CV input of a filter. Connect **Y** to a second destination. The yellow point follows the particle chosen by **FOLLOW**. The small gray dots show the rest of the field.
2. Choose **Vortex**, **Crosswind**, **Figure 8** or **Drawn**. For **Drawn**, drag across **FLOW** to set the vertical force at 16 positions from left to right. **Focus X** and **Focus Y** move the center. A note or a rising signal at **Impulse** relaunches a particle.
3. Try **Distance** or **Speed** in place of X. Connect **Collision** to the **Trigger** of a sequencer. For up to eight independent simulations feed a polyphonic signal into a CV input. The display follows the first voice.
4. For a knob on another track or in a plug-in, connect a signal to **CV 1** of [Macros](#macros), then use **+ LINK**. A Protein can use the same signal. For hardware, patch **X** into **Mod** on [CV Out](#cv-out) and set **MODE** to **Mod**.

**Curve Lab** interpolates between 16 points. Drag across the bars to draw and double-click a point to restore it. Turn **LOOP** off for a single pass. A rising **Reset** or a note restarts the curve. **SYNC** follows the tempo. With sync off, **RATE HZ** sets the clock. Physics runs at 240 updates per second with interpolation between updates. Very fast rates are limited for stability.

**Mod Matrix** has four inputs and four independent outputs. Select **A**, **B**, **C** or **D** to edit a route. **FROM** can pick the same source for several routes. Negative depth reverses movement. The route has its own range, offset, curve, dead zone, hysteresis, steps and smoothing time. **Multiply** uses **Control** as a multiplier. **Hold** samples on a rising edge there. **State Grid** blends four pairs of values with X and Y. Patch its two outputs to macros to move several knobs together.

### Keep a passage

Add **Gravity Seq** before an instrument on a MIDI track and press Play. Impacts play notes. Their horizontal positions choose pitches and the force of the impact sets velocity. Try **GRID** to wait for a clock edge. All eight sequencers pass incoming notes and controllers through. **Trigger** replaces the internal clock for note decisions. **Pitch** transposes before scale quantization, and **Chance** changes the probability.

You can export a running sequencer even with no clips in the song. For **What plays**, set the length in bars or let the automatic length take four bars.

Click **CAPTURE TO CLIP** during playback or after stopping. Symbiosis opens an empty slot on the device's MIDI track, checking the current scene first. For devices elsewhere it uses the selected MIDI track or the first MIDI track. Existing clips stay in place.

- Sequencers capture their generated notes. Bypass the sequencer when playing the clip back on the same track to avoid a second performance.
- Other devices capture up to three outputs from the first voice as editable CC 1, 2 and 3 curves on the melody lane. A value of −1 maps to the bottom, 0 to the middle and +1 to the top. Samples are 60 ticks apart, so very fast signals and short pulses can be missed.
- The buffer holds up to 16 beats or 2,048 events. What no longer fits goes in whole bars, so a clip from a longer passage has the last three to four bars and stays on the beat. Starting playback again or jumping starts a new take. The project saves the clip, device settings, drawings, cables and seeds. It does not save the live buffer or freeze a simulation mid-flight.

## Macros

![Macros at the lower right, and at the left the list of what each of them turns](src/app/assets/macros.png)

**Macros** has eight knobs, and each of them turns as many others as you like, anywhere in the song: on any track, on the pads of a drum rack and in plug-ins. It is in the browser with the audio effects. The sound goes through it as it is.

- **+ LINK** below a knob makes it wait. Click the knobs that it should turn, or move something in the window of a plug-in. A second click on a knob takes the link away, and **Esc** ends the waiting.
- **LINKS** opens the list. Each link has a value where the macro begins and one where it ends. Drag both, also the wrong way round, so that one macro opens a filter while it takes a reverb back. Drag the line between them to bend the way.
- **CV 1** to **CV 8** are jacks, so an LFO or an envelope can move a macro with all that it turns. Clips and MIDI controls can move macros as well.
- If you turn a knob that a macro leads, your hand is stronger until the macro moves again.

There is room for 512 links in a song.

## Presets

The arrow in the head of every device opens its presets, in the place of the browser. A click loads one, and so do the arrow keys up and down.

- **Your own:** give it a name and press **KEEP**. If there is one of that name, **KEEP** once more replaces it. They are files in `Music/Symbiosis/Presets`, in a folder for each device, and you can hand them on. Drum racks keep their pads, and samplers their samples.
- **Come with it** lists programs from Audio Units and VST3 plug-ins, plus banks and files reported by compatible CLAP plug-ins. CLAP plug-ins need to support [preset discovery](https://github.com/free-audio/clap/blob/main/include/clap/factory/preset-discovery.h) and [preset loading](https://github.com/free-audio/clap/blob/main/include/clap/ext/preset-load.h).
- **Files on this Mac:** `.aupreset` and `.vstpreset` files from the folders `Library/Audio/Presets`, where plug-ins put theirs. Symbiosis only reads them.

The cables, clips and macros of the device stay as they are, and loading a preset can be undone.

### Device chains

Open the preset arrow on a device, choose **CHAIN**, enter a name and press **KEEP**. Symbiosis saves a `.symbiosis-chain` file in `~/Music/Symbiosis/Presets/Chains`. Use **DEVICE** to return to single-device presets.

To reuse a chain, select its name and press **ADD**. A new MIDI or audio track opens with the chain in place. The arrows move through the list without adding tracks. The arrow on a MIDI or audio track header opens the chain library directly, even on an empty track. Undo removes the added track.

A chain includes the devices owned by that track, their settings, internal cables and macro links, drum pads, samples, zones, and plug-in states and snapshots. Clips, mixer settings, MIDI controller assignments and connections to other tracks stay in the original project. Chains from returns, groups and the master open as audio tracks.

## Plug-ins

The folder **Plug-ins** lists what is installed by maker, with its format: Audio Units (AU), CLAP and VST3. When you open it for the first time, Symbiosis looks into every CLAP and VST3 bundle. Each one runs in a process of its own for that, so one that crashes or hangs takes nothing with it. What was found is kept in `~/Library/Application Support/Symbiosis/plugins.json`, and later only new and changed bundles are looked at.

- **WINDOW** opens the plug-in's own window.
- **Knobs:** up to 32 knobs turn settings of the plug-in, at first its first eight. Click the name of a knob and move a control in the plug-in's window to give the knob that parameter. Click the name again to cancel.
- **Jacks:** **CV 1** and **CV 2** move the first two of those knobs, **Side** is the side chain, and **Notes** gives and takes notes and wheels. A plug-in that only makes notes goes in front of the instrument, like a MIDI effect.
- **JACKS** opens the [patch bay](#the-patch-bay-of-a-plug-in), where everything else that the plug-in has gets a knob or a jack.
- A project keeps the state of its plug-ins. **MISSING** means the plug-in could not be opened. **BAD STATE** means it rejected the saved data. In either case the module keeps the original data, snapshots and cables so you can save the song and try again later.
- Open **Plug-in folders…** in the browser or [Settings > Plug-ins](#settings). Choose the containing directories for VST3 and CLAP bundles you trust. The standard user and system folders in `Library/Audio/Plug-Ins` remain active and take priority. macOS provides the Audio Unit list. Removing a custom folder leaves running instances alone. While the drive of a folder is away, Symbiosis remembers what it found there and does not check those plug-ins again when the drive returns. Reopening the song requires the plug-in to be available in a recognized location.

### The patch bay of a plug-in

![The patch bay at the left lists the settings of a compressor. Three of them have a jack that moves them, and one tells the rack where it is](src/app/assets/patchbay.png)

**JACKS** in the head of a plug-in lists everything that it has. Search for a name, or press **USED** to see only what is on the module already.

- **KNOB** puts a setting on the module. A clip, a MIDI control or your hand can turn it there like any other knob.
- **IN** gives the setting a jack. A cable from an LFO, an envelope or a sequencer moves it, and the knob with **±** in front of its name says how far.
- **OUT** gives it a jack that tells where it is, for up to eight settings at a time. Meters that a plug-in shows, such as how much a compressor holds back, can move something else in the rack this way.
- **JACK** beside a sound opens one more input or output: the single drums of a drum machine, the voices of a sampler, a second side chain. There is room for 6 more inputs and 15 more outputs, in stereo. A wider one of a CLAP or VST3 plug-in is split into pairs with a jack each, and of an Audio Unit you hear the first two channels.
- Drag the bar of a setting to move it without giving it a knob.

**SNAPSHOTS** above the list keep four versions of a plug-in. **KEEP** saves the exposed controls and any private state the plug-in provides, including its own choices of samples or programs. Click the letter to restore both. Older snapshots and plug-ins without a state interface recall the exposed controls alone. A snapshot still needs any external files that its plug-in references.

Morphing between corners moves exposed controls only. With two or more of them, drag the point in the square to go from one to the other. **MORPH X** and **MORPH Y** on the module do the same, with knobs and jacks for clips, macros and cables. What has only a few positions jumps half way, and settings that a clip, a macro or a cable moves are left alone.

A CLAP plug-in that allows it is pushed by the cable while its own knob stays where it is. In the other formats the cable turns the knob itself. If you close a jack, its cables go too. To silence one temporarily, go to **Rack → CABLES → PLUG-IN** and click **ON** beside that connection. Click **OFF** to bring it back. **HIDE PLUG-IN WIRES** changes only the drawing.

If a plug-in does not give its state when the song is saved, everything else is saved as usual. The file then holds the last state of it that Symbiosis knows, and the line at the bottom names the plug-in.

### Isolated playback and editor windows (experimental)

To run each AU, CLAP and VST3 in its own process, click **PLUG-INS INSIDE** in the [AUDIO tab](#audio-interfaces), so that it says **PLUG-INS APART**. That is remembered, and holds for every plug-in that is loaded from then on and for offline exports. Open the song again to move the ones that are already there. To try it for a single start, without the exports, use

```sh
SYMBIOSIS_ISOLATE_LIVE=1 zig-out/Symbiosis.app/Contents/MacOS/Symbiosis
```

**WINDOW** opens the plug-in's native editor in that process. Opening a worker's window leaves the project responsive while the editor loads. Each instance remembers its placement. If the editor cannot shrink to fit the display, scroll to reach its controls. The rack, cables, macros and snapshots still work in Symbiosis. A control may show its numeric value briefly while the worker gets the plug-in's own wording.

Removing a plug-in closes its editor, including a window that was still opening. After **Undo** restores the device, click **WINDOW** to reopen it.

The mixer compensates for two audio buffers per isolated instance, with a minimum of 256 samples. At 48 kHz, a 128-frame buffer adds about 5.3 ms per instance, a 256-frame buffer adds 10.7 ms and a 512-frame buffer adds 21.3 ms. The delay follows changes to the output device’s buffer size. This delay adds up through a chain and is audible when monitoring an input or playing an instrument. Late audio leaves a gap. Other tracks keep playing. For the lowest monitoring latency, launch normally.

A worker may stall for up to a third of a second at 48 kHz. If it exits or stays silent for longer, Symbiosis silences that instance and tries to reopen it. It restores the last successfully loaded or saved state, reapplies exposed settings by parameter ID and sends held keys again. Recent edits to private plug-in data may be lost. Reopen **WINDOW** after a restart. After two automatic attempts for the instance, use **RETRY** in its header to try again. Bypass the module to keep working without it.

Saving the song asks each plug-in for its state while its sound goes on. The option is off by default. Isolation protects against process crashes. Plug-ins still run with your user account's permissions.

### Isolated offline exports (experimental)

**PLUG-INS APART** does this as well. To use it for exports only, launch Symbiosis with `SYMBIOSIS_ISOLATE_EXPORT=1`. It gives each AU, CLAP or VST3 instance in the offline export copy its own process. From the source folder run

```sh
SYMBIOSIS_ISOLATE_EXPORT=1 zig build run -Doptimize=ReleaseSafe
```

A worker that exits unexpectedly or stops responding cancels the export. The song stays open. The extra communication can slow down exports, especially for plug-ins in feedback loops. It is off by default.

After building the app, run the worker integration tests against that same build with

```sh
SYMBIOSIS_TEST_WORKER="$PWD/zig-out/Symbiosis.app/Contents/MacOS/Symbiosis" \
  zig build test-app -Doptimize=ReleaseSafe -- 'isolated'
```

### Its own devices in other programs

![Bison 33 as a plug-in: the ten parts of the synth in three rows, below its name](src/app/assets/guest.png)

Symbiosis provides 92 instruments and drums, including the six [Cabinets](#cabinets) patches, and 71 effects as **VST3**, **Audio Unit** and **CLAP** plug-ins. Each uses the same devices as its rack counterpart.

```sh
zig build plugins -Doptimize=ReleaseFast           # zig-out/Symbiosis.vst3, .component and .clap
zig build install-plugins -Doptimize=ReleaseFast   # copies them to ~/Library/Audio/Plug-Ins
```

Each of the three is one file with all devices in it. Your program lists them one by one, by the maker Symbiosis.

- **The window** shows the panels that the device has in the rack. It can be made smaller and larger, and has an undo of its own. **Shift** turns a knob slowly.
- **Knobs:** the program can automate and store all of them, with the names from the panels.
- **Your own sounds** go into the samplers, the drum rack and Fossil R07. Drop a file on the window, or click where the panel asks for one.
- **In time:** echoes, LFOs and steps with a note value follow the tempo and the place in the song of the program.
- **Side chain:** compressors and other devices with a **Side** jack have a second input for it.

## The rack

![The rack: the same song as modules with cables](src/app/assets/rack.png)

**Tab** turns the song into its modules and cables. Nothing is hidden: tracks, voices, effects and the mixer are all here, and what you change here also changes in the grid as far as the grid can show it.

- **Cables:** drag from jack to jack. Pull a cable out at its input. Jacks where it fits light up.
- **Modules:** drag them in from the browser, move them by their title, remove them with **×**. The cables on both sides of an effect are joined when it goes. Scroll or drag the background to see the rest.
- One cable carries up to eight voices. Pitch is one unit per octave with 0 at middle C, and gates run from 0 to 1.

### CV on device controls

Open [CV Modulation](Docs/CV%20Modulation.symbiosis) in **Rack** and hold a key. The LFO sweeps the wavetable position and filter cutoff in opposite directions. In **CABLES → PARAM CV**, switch the **Channel / PAN** route on to hear the same LFO move the sound from side to side. The track is ready to play with no external equipment.

![Rack showing the LFO and CV In connections, positive and negative depth, and a muted pan cable](src/app/assets/cv-cables.png)

1. Drag a yellow CV output from an LFO, envelope, sequencer or [CV In](#cv-in). Eligible knobs and choices light up. Drop on a highlighted control.
2. Click the dot on the control to find its cable. Drag **DEPTH** to hear the amount change. **Shift** gives finer adjustment. **−** and **+** step by five percentage points, or one with **Shift**. Double-click the depth to reset it to +100%.
3. **ON** and **OFF** switch an individual connection. An inactive cable stays in the list and appears dashed. Drag its dot to another control to repatch, or choose **REMOVE** to disconnect it. **ALL**, **PARAM CV** and **PLUG-IN** filter the list. Click a source or destination to bring the device into view.

At +25%, a signal of +1 moves a control by a quarter of its range. Negative depth reverses the direction. The movements add together on top of the knob, macro or automation value, then stop at the control's limits. A frequency control follows its logarithmic scale and choices move in whole steps. Use the dedicated pitch, gate and modulation jacks for per-voice or audio-rate signals. A shared control takes the average of the source voices once per processing block of up to 64 samples.

Plug-ins use **JACKS** for assigning parameters. Macros keep their own CV inputs. Hardware routing, monitoring, master output and fixed settings stay manual. A cable can name the first 128 controls of a device. On [DRUM CANYON](Docs/DRUM_CANYON.md) these are all controls of pads 1 to 16 and the levels of pads 17 to 32. Link any other pad control to a [macro](#macros) and patch the macro's CV input. Cable switches and depths travel with a song or chain preset. Songs using the new wiring require project format 22, and chains using it require chain format 2.

### Rack modules

| Module | What it does |
| --- | --- |
| Clips | The clip's notes and the keys you play, on one jack for each lane and one for all. On an audio track, its sound |
| Voices | Turns notes into pitch, gate and velocity, for up to eight voices, and the wheels of a keyboard into **Mod** and **Press**. **UNISON** gives several voices to each key, **DETUNE** and **Spread** move them apart in pitch and place. Glides take the same time for every step, or longer for larger ones. **TOUCH**, **VIBRATO** and **VIB HZ** say what [pressure](#aftertouch) does. **CARDS** and **KEEP** [share the keys among the voices](#instruments) |
| Sol 01, Ion 02, Axis 03, Prism 04, Atlas 05, Dust 06, Lyra 07 | Analog, FM, 3D, wavetable, terrain, granular and string oscillators from [GLIESE_710](https://github.com/deastrobooking/GLIESE_710). Each has jacks for pitch, gate, FM and one setting of its own |
| Katydid 11 | A pulsar oscillator: a short burst of a higher tone once in every cycle of the note. [Described below](#sounds-of-your-own-and-two-more-oscillators) |
| Aspen Grove 13 | An additive oscillator of 64 partials, [described below](#sounds-of-your-own-and-two-more-oscillators) |
| Lyrebird 14, Taproot 15 | A complex oscillator and a subharmonic one, [described below](#west-coast-and-undertones) |
| Fold X15, Lumen E19 | A wave folder and a low-pass gate, [described below](#west-coast-and-undertones) |
| Trident, Geyser, Spillway, Headwaters | A [three-oscillator controller, cycling envelope, saturating mixer and dual VCA](#four-modules-to-reuse) |
| Foothills, Dandelion | A slope generator and random voltages, [described below](#west-coast-and-undertones) |
| Driftwood 17 | A body that is [struck or bowed](#driftwood) |
| Gossamer 18, Bulrush 19 | A string and a pipe, [described below](#strings-pipes-and-things-that-are-hit) |
| Chameleon 20 | [Eighteen sound engines](#chameleon) behind the same three knobs |
| Orb Weaver, Cicada, Stepping Stones, Beaver, Estuary, Whirlpool, Braided River | A sequencer, a clock, a quantizer, logic, a voltage mixer, chaos and a matrix, [described below](#clocks-steps-and-decisions) |
| Dragonfly F04, Beehive, Centipede, Switchback, Crossroads | A filter with six outputs, a sequencer in three directions, a shift register, an envelope of up to six stretches and a switch, [described below](#a-cube-a-register-and-a-switch) |
| Sapsucker, Bowerbird, Water Strider, Damselfly F05 | Bursts of hits, a melody that chooses its next note by the one before, one slow wave at four places, and two filters that are tied to each other, [described below](#bursts-wandering-melodies-four-phases-and-tied-filters) |
| Bit 09 osc | Nine sound chip models. **CHORD**, **VOLUME**, **DUTY SEQ** and **BEND** are short sequences that start with the gate and run at **SEQ HZ**. **CLOCK** and **BITS** make it rougher |
| Arc 10 osc | Nine FM chips with 2, 4 or 6 operators, in eight arrangements. Each operator has a level, a ratio and a fade of its own |
| Flux F01 | GLIESE_710's 31 filter models |
| Flux F02 | Twenty hybrid filter models including chip filters, ladders, acid, formant and comb |
| ADSR, LFO | An envelope. 36 slow shapes, free or in time with the song. A gate on **Reset** starts them again, for each voice on its own |
| Amp, Mix, Delay T10 | Level, sum and echo |
| Audio in | What comes in from outside, four channels at a time. **CHANNELS** says which |
| Audio out | Sends a sound straight to a pair of outputs of the [audio interface](#audio-interfaces), past the master. Earlier CV inputs are inactive. Repatch them to CV Out |
| CV In | [Pitch, gate, modulation, envelope and volts](#cv-in) from a selected hardware input |
| CV Out | [Pitch, gate, modulation, clock, run or reset](#cv-out) to a dedicated hardware channel |

LFO, Color and Transient come from [Spectre-Filter](https://github.com/deastrobooking/Spectre-Filter), and Bit 09 osc, Arc 10 osc and Flux F02 from [Z1](https://github.com/deastrobooking/Z1).

### Sounds of your own, and two more oscillators

![The Prism 04 osc with a table made from a recording, the Dust 06 osc with the sound it takes grains from, Katydid 11 and Aspen Grove 13](src/app/assets/waves.png)

The **Prism 04 osc** and the **Dust 06 osc** play a sound of yours. Press **LOAD** on the device, or drop a file on it. The song keeps the sound itself, and undo brings the one before back.

- The Prism 04 osc makes a table of up to 64 cycles of it, which becomes **Own**, the last of its tables. A sound with a pitch is cut into single cycles along its length, lined up so that they do not cancel as you scan. A file that is already a table, in cycles of 2048 frames, is taken as it is, and a very short one is a single cycle. **POSITION** and the jack **Scan** go from the first cycle to the last, and every **WARP** works on it.
- The Dust 06 osc takes its grains from up to twenty seconds of it, once **SOURCE** says **Own**. It finds the note of the sound, so that the keys play it in tune, and takes a sound without a pitch for a middle C. **POSITION** and **SCAN** move through it.
- **Grain 24** takes its grains from a sound of yours in the same way. Drop a file on it. With **Rhythm loop** on and the transport playing, the first grain sounds as you press a key and more follow on the **Grid** as long as you hold it. For rhythmic volume changes, enable **Gate VCA**, choose a **Trigger** division and adjust **Gate length**. Both **Grid** and **Trigger** go up to **8/1**. Rhythm loop and Gate VCA start off.

Two oscillators have no original in another of these projects:

- **Katydid 11** is pulsar synthesis: once in every cycle of the note comes a short burst of the **FORMANT**, so the key says how often and the formant says in what voice. **TRACK** lets the formant follow the keys, **GLIDE** slides it within a burst, **SECOND** and **LEVEL 2** add another, and **BURSTS** and **RESTS** leave gaps that are heard as lower notes or as rhythm.
- **Aspen Grove 13** adds up to 64 partials. **FROM** and **INTO** are two of ten spectra, among them organ bars, two vowels and metal, and **MORPH** goes between them. **STRETCH** pulls the partials apart as in a stiff string, **SHIFT HZ** moves them all by the same number of cycles, **COMB** takes some out, **PEAK** raises those around the **FORMANT**, and **BLOOM** lets the upper ones come late or die early.

### West Coast and undertones

![Lyrebird 14 and Lumen E19, Taproot 15 and Fold X15, Dandelion and Foothills](src/app/assets/west.png)

Where most synthesizers begin with a bright wave and take from it, the instruments of Don Buchla and Serge Tcherepnin often begin with a plain one and add to it. These six come from that way of building, and from the Trautonium.

- **Lyrebird 14** is a complex oscillator, after the Buchla 259. A second oscillator, the modulator, goes with the keys at a **RATIO** or runs by itself at **RATE HZ**. **FM** moves the pitch through zero, **AM** takes from the loudness and **STIR** moves the folding. **SHAPE** brightens the wave before it goes into the **FOLDER**, and **SYNC** ties the two together, hard or soft.
- **Taproot 15** builds downwards, after the Mixtur-Trautonium of Oskar Sala. Beside the note stand up to four parts of it, a half, a third, down to a twenty-fourth, each as loud as its **LEVEL**. A formant gives them a mouth. The picture names the notes that they make of a middle C, and how many cents they are off the piano.
- **Fold X15** is a wave folder: the five cells side by side of the 259, four stages one after the other, a triangle or a sine. **FOLD** drives it, **SYMMETRY** leans it to one side, and the jack **Fold** moves it.
- **Lumen E19** is a low-pass gate, after the Buchla 292: a filter and an amplifier that open as one, so that what gets quieter also gets darker. A gate on **Strike** hits it. An **Optical** cell lets go slowly at the end, as the lamp and light cell of the original do, and a **Diode** one quickly.
- **Foothills** goes up and down, after the slope generator of Serge. **Trigger** makes it an envelope, **Cycle** a slow wave, **Hold** stays up as long as the gate does, and **Slew** slows down what comes in at **In**. **Rise end** and **End** say where it is, so that one can set off the next.
- **Dandelion** makes random voltages, after the Source of Uncertainty. At each tick there is a new value, in steps and gliding, while another wanders by itself, and **CHANCE** says how many ticks come out at **Gate**. **SCALE** keeps the steps on notes. **LOOP** goes round a stretch of them, and **CHANGE** replaces some each time. The same **SEED** always gives the same numbers.

### Driftwood

![Driftwood 17 with the tones of a metal bar](src/app/assets/driftwood.png)

**Driftwood 17** is a thing that you strike or bow. **BODY** is a bar of wood or metal, a tine, a reed, a tube, a plate, a bowl or a string, and the picture shows its tones: how far to the right, how high; how tall, how loud; and how wide the top, how long it rings.

- With **Mallet**, a weight with a soft tip bounces off the body. **HARD** and **WEIGHT** are the mallet, **PLACE** is where it lands. The harder the key, the harder the tip gets, so the sound is also brighter and not only louder. **VELO** says how much of that the keys do.
- With **Bow**, a tone lasts as long as the key. **HARD** is the pressure and **WEIGHT** the speed. The jack **Hard** moves the pressure.
- **PICKUP** listens through the air, through a **Magnet** as in a Rhodes, or through a charged **Plate** as in a Wurlitzer. **NEAR** brings it closer, and then loud notes bend. With **ASIDE** at 0, a magnet hears the tine twice in every swing, an octave up.

### Strings, pipes and things that are hit

![Gossamer 18 with a bowed wave, Bulrush 19 with a reed on a cone, Bullfrog K14, Comet K15 and Pine Cone K16](src/app/assets/played.png)

Nothing in these is a recording or a wave from a table. Each works out how a thing moves, and the picture shows the wave that comes of it.

- **Gossamer 18** is a string. Two waves run along it, and a **Finger**, a **Hammer** or a **Bow** meets them where **PLACE** says. A hammer of felt is thrown off by the waves that come back, and a bow holds the string until it slips. **STIFF** pulls the high tones apart as in a piano. With up to three **STRINGS** on one **BRIDGE**, a note first fades quickly and then rings on. **BODY** puts it on a guitar, a violin, a cello, a soundboard or a banjo.
- **Bulrush 19** is a pipe. A **Reed** on a **Straight** bore gives the hollow sound of a clarinet, on a **Cone** the full one of a saxophone. **Lips** make a horn of it, and an **Air jet** a flute or, on a stopped pipe, a pan flute. **BREATH** is how hard it is blown, and **BLARE** lets loud waves grow steep on their way, as in brass. The pipe corrects its own pitch the way a player does.
- **Bullfrog K14** is a round skin. In the middle a hit only sounds the few tones that move there, towards the rim more of them. Hard hits begin higher, by as much as **BEND** says. **KETTLE** pulls the tones towards the clear pitch of timpani, and **WIRES** make a snare of it.
- **Comet K15** is thin metal with 64 tones. **WASH** lets the wide swing of the low ones pass their strength on to higher ones. So a hard hit gets brighter after it has begun, a soft mallet makes a tam-tam open slowly, and a soft hit does neither. **GLIDE** bends a gong, and **SIZZLE** adds rivets.
- **Pine Cone K16** is what beads do in a gourd: a shake puts something in, and they hit at random until it is used up. **THING** is a maraca, a shaker, a cabasa, a tambourine, sleigh bells, a guiro, a rain stick or wind chimes. **MOVE MS** is how long the hand takes, **BACK** how strong the way back is.

### Chameleon

![Glowworm X02 with a pair of tubes, and Chameleon 20 with a folded wave](src/app/assets/glow.png)

One oscillator with eighteen engines, after the idea of the macro oscillators in modular systems. **HARMON** chooses what the sound is made of, **TIMBRE** how bright it is and **MORPH** its character, and what that means is different for each engine. The picture shows the wave.

- **Two waves**, **Folded**, **FM**, **Formants**, **Overtones**, **Bent phase**, **Chord**, **Vowels**, **Swarm**, **Noise**, **Dust**, **Chaos** and **Bits** sound for as long as the envelope behind them is open.
- **String**, **Bell**, **Kick**, **Snare** and **Hat** are struck by the gate and die away by themselves, after **DECAY MS**.

### Clocks, steps and decisions

![Orb Weaver, Cicada and Whirlpool, Stepping Stones, Beaver, Estuary and Braided River](src/app/assets/works.png)

These seven make and change voltages. In time with the song, a sequence lies on the same step wherever you start.

Set **SYNC** on Orb Weaver or Cicada to **8/1** for one step every 32 beats. Motion's **SYNC** and **CLOCK** controls also reach **8/1**.

- **Orb Weaver** is a sequencer of up to 16 steps. Draw the **NOTES** and how often each of them sounds, its **CHANCES**. It walks forward, backward, to and fro, by chance or on a **Grid** of four by four, where the clock moves it sideways and every **DOWN** ticks, or a gate on **Down**, move it to the next row.
- **Cicada** is a clock with four hands. Each divides it, and plays **HITS** out of **OF** as evenly as possible, turned by **TURN**. **SWING** delays every second step, and **Ramp** rises once in each.
- **Stepping Stones** puts any voltage on a note of a scale. **STEADY** keeps a note until another one is clearly nearer. With a cable on **Trig** it only looks when a gate comes.
- **Beaver** says when **A** and **B** are over their lines, joins the two by its **LOGIC**, and **Flip** turns over each time. **Higher** and **Lower** give the greater and the smaller of the two.
- **Estuary** scales, turns over and moves four voltages, and adds them. Without a cable, **PLUS** makes a voltage that stands still.
- **Whirlpool** is chaos: the equations of Lorenz, Rössler and Chua, which never repeat, or a plain circle, whose **X** and **Y** are a quarter apart.
- **Braided River** sends four sounds to four outputs, in any amounts, also turned over. A cable from an output back to an input makes a feedback loop.

### A cube, a register and a switch

![Beehive with its four floors and Scorpion K17, Dragonfly F04 with its response and Centipede, Switchback with its way and Crossroads](src/app/assets/wilds.png)

- **Dragonfly F04** is four gentle slopes in a row that are heard at several places at once: **Low**, **Soft**, **Band**, **High** and **Notch** have a jack each. **BLEND** moves **Out** from one to the next without a hole between them, by hand or by cable. With **RESO** all the way up it sings by itself, and with **KEY** at 100 it follows the keys.
- **Beehive** is a sequencer of four floors with four rows of four cells. Draw them. A bar all the way down is a rest. With one clock, it goes through a row, then the next row, then the next floor. With cables on **Y** and **Z**, each direction has a clock of its own. **SIZE** and **WAY** say how far and which way it goes in each, and **STRAY** sends it somewhere else now and then.
- **Centipede** passes values along: what is at **In** goes to **A** with a tick, and **APART** steps later to **B**, **C** and **D**, so that one melody becomes a canon. Without a cable at **In**, it makes its own from a row of **LONG** bits. As a **Loop** it repeats, and **CHANGE** turns a bit over now and then. In time with a song, the same place always sounds the same, unless **RULE** is **With In**: then it depends on what came in before.
- **Switchback** goes through up to six stretches, each with a level, a time and a curve. It waits at the end of **HOLD AT** until the key is let go. **LOOP** goes round while the key is held, or always. The yellow line shows where it waits. If that is the last stretch, nothing comes after it, and it stays where it is when you let go.
- **Crossroads** plays one of four sounds after the other, with every gate on **Step** or in time with the song. **PLACE** moves between them, and **BLEND** fades instead of switching. The jacks **A** to **D** do the opposite, and send one sound to four places.

### Bursts, wandering melodies, four phases and tied filters

![Sapsucker with a burst, Bowerbird with its notes, Water Strider with its four legs and Damselfly F05 with its response](src/app/assets/marsh.png)

- **Sapsucker** answers a gate with a burst of up to 32 hits, a time in milliseconds or a part of a beat apart. **HURRY** makes them come faster and faster, as a ball that stops bouncing, or slower. **FADE** makes them softer or louder, for whatever you connect to **Level**. **CHANCE** leaves some out and **SCATTER** moves them, but the first one always comes. **MODE** says what a second gate does.
- **Bowerbird** chooses each note by the one before. Draw the notes it knows. **STAY** repeats the one it has, **HOME** goes back to the first, and otherwise it goes to a neighbour, or further with **LEAP**. **RULE** on **Growth** follows a crowd that grows and starves instead, which is regular with a small **GROWTH** and chaos with a large one. After **PHRASE** steps it begins anew, and **REPEAT** says how often it then sings the first phrase again. The same place of a song always sounds the same.
- **Water Strider** is one slow wave at four places. **APART** at 25 puts them a quarter of a round from each other. **LEGS** can also make each one slower than the first or faster, by two, three and four times. A round takes up to eight bars, or runs freely up to 1,000 Hz.
- **Damselfly F05** is two of the filters in Dragonfly F04, **APART** half steps from each other around **CUTOFF**. **SHAPE** makes each a low-pass, a band, a high-pass or a notch. They stand in a row or beside each other, or one is taken from the other, and then **BALANCE** says how much of each you hear. **CROSS** leads each back into the other. The yellow lines show where the two are.

### Vintage circuits

The oscillators shape their waves from a timing capacitor’s ramp. The filters solve the capacitor and feedback equations together at twice the sample rate or higher. The model numbers pair related parts. For example, start with a Castor 43 oscillator, add a Castor F43 filter and drive it with a Castor A43 envelope.

| Module | What to patch |
| --- | --- |
| Hydra 41 VCO | Choose a wave, use **ROUND** to bend the saw or tune down for vibrato |
| Hydra 42 VCO | A modular ramp core with a sine derived from the triangle. A gate on **Start** restarts at **START AT** |
| Castor 43 VCO, Pollux 44 VCO | Two ramp cores. Castor includes a sub oscillator |
| Mira 45 VCO | Move **SHAPE** from triangle through saw to pulse |
| Lyra 46 DCO | A digitally clocked oscillator for a steady pitch and a moving pulse |
| Ion 47 VCO, Ion F47 | Bass oscillator and diode ladder |
| Rhea 48 VCO, Rhea F48 | A discrete oscillator with two filter circuits |
| Nix 49 | An oscillator, filter and amplifier in one voice. Try audio-rate filter modulation |
| Hydra F41, Hydra F42 | A transistor ladder and a dual ladder. Combine high and low passes for a band or a notch |
| Castor F43, Pollux F44 | Low pass at 24, 18, 12 or 6 dB per octave, band pass or high pass. **BASS** restores lows lost to resonance |
| Mira F45 | **MORPH** goes from low pass through notch to high pass. Each has its own jack |
| Lyra F46 | A 24 or 12 dB low pass, band pass or high pass |
| Mira F49 | **MODE** mixes four filter stages into fifteen shapes including notches and phase shifts |
| Hydra A42, Castor A43 | A looping envelope with delay and hold, and a capacitor ADSR. On Castor, **KEY** shortens higher notes and **Time** changes all stages |
| Castor A44, Lyra A46 | A panning amplifier with linear or decibel response, and a transconductance amplifier |
| Phase A45 | An envelope and oscillator bend pitch, pulse width and filter cutoff independently for each voice |
| Swoop A50 | Start **DIP** below the filter setting, rise to **PEAK** above it and dip again on release |
| Noise + S&H, Ring mod | White and pink noise, sample-and-hold and a four-diode ring modulator |

- **AGE** moves the tuning of the eight voices apart. Set it to zero for matched voices.
- **SYNC** on Castor 43 and Mira 45 resets the waveform hard, softly or by reversing it. Pollux 44 and both Hydra oscillators offer hard and soft sync.
- **Lin FM** changes frequency by a fixed number of hertz, even through zero.

![Four Winds 37 with one light per voice beside the vector path and mixer](src/app/assets/vector.png)

Drag the stick of the Vector mixer or the points of the Vector path. Clip lanes and MIDI can move either axis. Each new note follows its own path through up to five points.

| Start with | Patch idea |
| --- | --- |
| Delphi 31 | A pair of Castor 43 oscillators into Castor F43 with two Castor A43 envelopes and Phase A45 |
| Bison 33 | Three Hydra 41 oscillators, Hydra F41 and two Hydra A42 envelopes. Switch to eight voices and ease back the mixer for chords |
| Redwood 36 | Two Mira 45 oscillators with slow wave modulation and Mira F45 |
| Four Winds 37 | Four Prism 04 oscillators, Vector mixer, Vector path and Castor F43 |
| Banyan 38 | Two oscillators through Mira F49 with pulse modulation from a second Phase A45 |
| Condor 39 | Two layers with high pass before low pass and independent Swoop A50 envelopes |

#### Circuit references

These models use published circuit descriptions. The following sources credit the original designs and measurements.

- for Sequential and Oberheim, the data sheets of the [SSM2040](https://bitsavers.mirrorservice.org/components/solidStateMusic/SSM2040.pdf), the [SSM2033](https://bitsavers.mirrorservice.org/components/solidStateMusic/SSM2033.pdf), the [SSM2056](https://bitsavers.mirrorservice.org/components/solidStateMusic/SSM2056.pdf) and the [V3320](https://akizukidenshi.com/goodsaffix/v3320.pdf), the [service manual of the Prophet-5](https://archive.org/stream/synthmanual-sequential-circuits-prophet-5-service-manual/sequentialcircuitsprophet-5servicemanual_djvu.txt), the [schematics of the SEM](https://archive.org/details/Oberheim_SEM_1A_Schematics), Electric Druid on the [CEM3320](https://electricdruid.net/cem3320-filter-designs/), and what MAME knows of the [CEM3310](https://raw.githubusercontent.com/mamedev/mame/master/src/devices/sound/cem3310.cpp) and the [CEM3394](https://raw.githubusercontent.com/mamedev/mame/master/src/devices/sound/cem3394.cpp)
- for Moog, the [patent of the ladder and of the high pass](https://patents.google.com/patent/US3475623A/en), the [service manual of the modular system](https://synthfool.com/docs/Moog/modular/Moog_Modular_System_Service_Manual.pdf) with the drawings of the [904A](https://synthfool.com/docs/Moog/modular/moog_904a.gif), [904B](https://synthfool.com/docs/Moog/modular/moog_904b.gif), [904C](https://synthfool.com/docs/Moog/modular/moog_904c.gif), [914](https://synthfool.com/docs/Moog/modular/moog914schemo.gif) and [921](https://synthfool.com/docs/Moog/modular/moog_921.gif), the [service manual of the Minimoog](https://synthfool.com/docs/Moog/minimoog/Minimoog_Service_Manual.pdf), the [drawing of the Taurus](https://synthfool.com/docs/Moog/taurus1/Moog_Taurus_Schematic.jpg), the page of modularsynthesis.com on the [907A](https://modularsynthesis.com/moog/907/907.htm), a [measured saw of the Voyager](https://link.springer.com/article/10.1155/2011/785103), a [list of synthesizers by chip](https://sdiy.info/wiki/CEM), and Wikipedia on the parts of the [Memorymoog](https://en.wikipedia.org/wiki/Memorymoog), the [Prodigy](https://en.wikipedia.org/wiki/Moog_Prodigy) and the [Voyager](https://en.wikipedia.org/wiki/Minimoog_Voyager)
- for the others, Roland's service notes for the SH-101, Tim Stinchcombe's studies of the [diode ladder](https://www.timstinchcombe.co.uk/index.php?pge=diode) and of the [MS-20 filter](http://www.timstinchcombe.co.uk/synth/MS20_study.pdf), Thea Flowers on the [Juno's oscillator](https://blog.thea.codes/the-design-of-the-juno-dco/), and measurements of the [Juno-60's chorus](https://github.com/pendragon-andyh/Juno60)

## The lab

![The lab: an echo as boxes and cables, and the same echo as text](src/app/assets/lab.png)

A **Protein** is a device that you build yourself. **LAB** at the top, or **⌘7**, is where that happens, while the song plays on.

There are four types, and each of them only offers the blocks that make sense for it:

| Type | What comes in | Where it goes |
| --- | --- | --- |
| Oscillator | `pitch`, `gate`, `fm`, `mod` | On a MIDI track, or into the rack. Eight voices |
| Filter | `in`, `cutoff`, `pitch`, `mod` | Into the rack, one for each voice |
| Effect | `in`, `side`, `mod` | On any track |
| Modulator | `gate`, `pitch`, `in`, `mod` | Into the rack, where its cable moves other modules |

Begin with an empty one, or copy one of the 29 that are there: plucked strings, bells and drums, a filter that speaks, a compressor, a gate, a phaser, echoes and a room, a sequencer that remembers its own notes, and more. **COPY** makes another one of what is open, so nothing is lost if you try something. They are also in the folder **Proteins** of the browser, and **EDIT** in the head of a Protein leads here.

**The patch and the text are the same thing.** Whatever you do in one of them is there in the other. **PATCH**, **BOTH** and **CODE** choose what you see.

- **With the mouse:** drag blocks from the left onto the sheet, and cables from dot to dot. Pull a cable out where it goes in. A double click on a bare place takes the name of a block or a formula, and one into a box writes a number or a formula there. Delete, Duplicate and Rename are about the chosen box.
- **With the keys:** each line gives a name to something. **Tab** takes the word that is offered, and the line at the bottom says what the block at the cursor needs, or what is wrong. The text is tried as soon as you pause. Until it has no mistake, the last version plays on.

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

- `knob NAME LOW to HIGH at START` makes one of up to eight knobs. `log` behind it is for hertz and times, `whole` for whole numbers. They can be automated and mapped like all others, and a lane still moves the same knob after others have come, gone or changed places.
- `+ - * / < >` and brackets work as usual. A comparison gives 1 or 0.
- `prev(name)` is what a line was one frame ago. This is how things go in circles, and a cable that you draw backwards writes it for you.
- `out` is what comes out. `#` begins a comment.
- Besides the usual oscillators, filters, delays and envelopes, there are blocks such as `lowgate` (a low-pass gate with a lamp), `ring` (something that rings when it is struck), `shift` and `tune` (other frequencies and other pitches), `slope`, `drift`, `chaos`, `euclid` and `riff`. The list on the left explains all of them.
- Pitch is in octaves with 0 at middle C, and `hz` makes hertz of it. Every value has a left and a right side.

Below, there are the knobs, a picture of the box that is chosen, and the result of the trial: whether it is silent, very loud or not around zero, and what its voices cost. **TEST** tries it again and shows what the trial has heard.

**If a Protein breaks, only it falls silent**, or lets the sound through if it is a filter or an effect. The box that broke is red, and **WAKE** begins anew. The song and all other devices play on.

A song keeps the texts of its Proteins, and Undo and the versions know them. **SAVE** also puts one into `Music/Symbiosis/Proteins` as a small text file that you can use in other songs or give to somebody.

## MIDI devices

The controls in [Settings > MIDI](#settings) and the lower MIDI panel share the same port assignments.

Plug in a keyboard and play: it plays the open track, with its wheels and pedals. Devices can come and go at any time. **MIDI** in the lower part lists them and says what each of them is there for. Symbiosis remembers that in `~/Library/Application Support/Symbiosis/midi.json`.

| | From a device | To a device |
| --- | --- | --- |
| **NOTES** | Its keys, wheels and pedals play the tracks | It plays what the MIDI tracks play |
| **SYNC**, **CLOCK** | The song can follow its clock | It follows the song |
| **MAP**, **LIGHTS** | Its knobs and keys can turn what is on the screen | Its lamps and motor faders show where that is |

- New hardware inputs allow all three uses. Outputs start with general notes and clock off. Recognized surfaces can turn on their lamps automatically. Explicit identity requests and dedicated device routes have their own controls.
- **Other programs** is Symbiosis itself. They see it as a device called "Symbiosis", which they can play and listen to.
- **LATER BY** makes up for devices that sound too early or too late. It delays what a device gets by up to 300 ms, or the song behind the clock of a device. Negative values make it earlier, by up to 50 ms.
- The first MIDI track sends melody, bass and chords on channels 1 to 3, the next one on 4 to 6, and so on. After five tracks the channels start over. All drums go out on channel 10. To play one device from one track, on a channel you choose, use a [Homing Pigeon](#instruments-outside-the-computer).

### MIDI Learn

Open **Settings → MIDI** or the **MIDI** tab. Click a teal input name or **MIDI LEARN**. Try **PICK UP** if your faders should wait until they cross the value on screen. The takeover setting applies across Symbiosis.

Open [MIDI Studio](Docs/MIDI%20Studio.symbiosis) to try a 12-track setup with six disarmed MIDI Control devices and four touchscreen banks. Every track already has a muted hardware layer and an empty 16-step clip. No ports are assigned. [Try a controller with the DeepMind bank](Docs/MIDI_PROFILES.md#try-the-studio-project) before connecting any outputs.

![A simulated minilogue xd input with twelve learned controls and a preview of eight macro assignments](src/app/assets/midi-learn.png)

1. Select an input and check the output. Symbiosis pairs identical port names when possible. For a synth connected through a MIDI interface, choose the matching DIN output and select the synth profile with the arrows.
2. **LISTEN** captures incoming MIDI. **SCAN ID** also sends one [universal identity request](https://midi.org/midi-1-0-universal-system-exclusive-messages) to that output, even with LIGHTS off. Some devices ignore it. The scanner never sweeps parameter values or requests a patch dump.
3. Move knobs or tap pads in the order you want them assigned. The input's held notes are released when listening starts. Gestures from that input stay out of the tracks, map and built-in surface while you learn. Other devices stay playable. Clock and transport still follow the SYNC settings, so stop drum patterns before learning individual pads.
4. **STOP** freezes the list. Choose a channel, click unwanted rows to exclude them and review the assignments on the right. Use **PAGE** for another group. Resuming capture clears the exclusions. **CLEAR** starts over. Neither action removes mappings already applied.
5. Choose the destination and apply the displayed bank. This creates a single undoable edit. Input assignments enable the port's MAP switch. The [project map](#map-mode) lets you refine ranges, reverse a knob or change the encoder mode. To reuse one input for several actions, link a macro to several parameters or apply another bank to different destinations.

| Destination | What you get |
| --- | --- |
| **MACROS** | A new eight-knob Macros device on the selected track. **OPEN DEVICE → + LINK** lets a knob drive native devices, plug-ins or pads across tracks. |
| **CONTROLS** | The assigned slots of an existing [touchscreen bank](Docs/Controls.md), in slot order. Choose BANK 1–4. Empty slots are skipped. |
| **FADERS** | Up to eight channel levels starting at the selected track. |
| **16 STEPS** | Pads toggle the steps of the currently selected clip, page and pitch or DRUM CANYON pad. Open **Controls → Steps** to see the result. |
| **SEQ NAV** | Five buttons for previous page, next page, lower row, higher row and toggling the clip sequencer. |
| **CLIPS** | Up to sixteen scene slots on the selected track. |
| **MIDI OUT** | A disarmed MIDI Control device built from observed CC, paired CC or full-range NRPN messages on one channel. Verify the receiving device understands each message. |
| **FACTORY** | A disarmed bank of eight documented synth or drum controls. No capture needed. Matching gestures supply initial values. Other knobs start at 64. |
| **NOTES OUT** | A muted [hardware layer](#midi-hardware-stacks) alongside the current instrument. Stop playback first. The layer claims that port for routed notes. **OPEN STACK** lets you select the audio return and unmute. |

For steps, navigation and clips, **AUTO** prefers notes when it hears them. Click it to choose notes, CC buttons or program changes explicitly. To map one control at a time, use **MAP** on the performance page itself.

New macro and MIDI Control devices also appear in the first unused touchscreen bank, if one is free. Existing destinations are protected. Remove a conflicting assignment in MAP first. **ARM on MIDI Control sends every assigned value.** Inspect the messages and levels before arming, especially on a synth with a patch you want to keep.

**SAVE** replaces the reusable capture for this input in `~/Library/Application Support/Symbiosis/MIDI Learn/`. **RECALL** loads the list and profile into another project for review. Songs store the applied assignments themselves. Learned input mappings follow the CoreMIDI input ID, or the exact port name if no ID is available. They do not fall back to other controllers or automatically send feedback. Output routes use the device name. Verify those routes when using identical units.

The list holds 512 distinct controls per capture. A project holds 512 MIDI mappings. The input reader recognizes notes, single and paired CCs, program changes, pitch bend, pressure, NRPN and RPN. It looks for repeated high-resolution pairs and relative encoder gestures. Sweep a knob several times to help recognition. The screen also reports clock and transport activity. A MIDI identity reply cannot list every control. Panel functions that send no MIDI need a documented receive map, manual configuration or another connection.

See the [instrument charts and setup notes](Docs/MIDI_PROFILES.md) and [MIDImix, Launch Control XL, Push and APC40 guide](Docs/MIDIMIX.md). The profiles and routing have been checked with simulated messages. Physical devices and custom presets still need verification.

### Ableton Link

![MIDI panel with a four-beat Link cycle, one connected peer and a shared tempo of 137 BPM](src/app/assets/ableton-link.png)

Open **MIDI** and switch on **ABLETON LINK**. Allow local network access if macOS asks. Turn on Link in another app or device on the same network. The panel shows how many other players have joined, the tempo and where you are in the cycle.

- **PLAY** starts at your own song cursor on the next shared **CYCLE**. Choose 1, 2, 4 or 8 beats. Four is the default. Click **WAIT** to cancel. A count-in begins on the boundary. With no peers, Play starts right away.
- Change the **BPM** in the header, tap **TAP**, or use a mapped tempo control to change tempo for everyone. Timeline tempo edits stay in your song. Click the teal **LINK** in the header to leave and return to the song’s tempo map.
- Switch on **SYNC START/STOP** on both sides if you want either player to start or stop the other. Joining a session leaves playback alone. Only subsequent Play and Stop gestures are shared. Each player keeps their own song position.
- Link takes over from incoming MIDI Clock (**EXT**). You can still send **CLOCK** to other gear. To follow MIDI Clock again, leave Link and click **EXT**.

Link and shared Start/Stop are off when the app opens. Changing songs keeps the connection. Link shares timing only. Audio, clips and arrangements stay local.

### Instruments outside the computer

![Homing Pigeon on a MIDI track](src/app/assets/pigeon.png)

**Homing Pigeon**, among the instruments in the browser, makes a hardware synth the instrument of a track. The notes fly out to it, and its sound comes home by the audio interface.

1. Put it on a MIDI track. **PLAYS** chooses the device, and **CHANNEL** the MIDI channel that the synth listens to.
2. Connect the audio outputs of the synth to the interface. **RETURN** is the input or the pair where its sound arrives. That opens the audio input chosen in **AUDIO**.
3. Put effects behind it, mix it and automate it like any other track.

- **It is in time.** The way out and back takes some milliseconds, and the panel says how many. The rest of the song waits for that long. If the synth itself is slow to answer, **DELAY MS** makes up for it.
- With **RETURN** at None, the sound stays outside, for a synth on a mixing desk. The notes then arrive together with what you hear from Symbiosis.
- **PROGRAM** and **BANK** ask the synth for one of its sounds. They count from 1, and 0 leaves the synth as it is. A clip can move them.
- Pitch bend, the mod wheel, pedals and both kinds of aftertouch go along, also those that a clip moves.
- **MPE**, behind channel 16, gives each note of an expressive keyboard its own channel. The synth must be in MPE mode with the same bend range. On a single channel, only the pressure of each key is kept.
- A device with a Pigeon gets no notes from other tracks, and its **NOTES** switch in the MIDI tab says **PIGEON**. Several Pigeons can play different channels of one device.
- **Other programs** as the device plays another program that listens to "Symbiosis".
- The song keeps the name of the device. If it is unplugged, its name is red until it is back.
- An export renders faster than a synth can play, so the synth is missing there. **WHAT: Live** records it, or record the track into an audio track first.

### MIDI Control

![MIDI Control with eight assigned knobs and a preview of NRPN 17 on channel 2](src/app/assets/midi-control.png)

Add **MIDI Control** from **MIDI effects** to a MIDI track. For a hardware synth, put it before **Homing Pigeon** and choose the same output and channel on both. MIDI Control can also send to a separate device, such as an effects processor. It leaves the port’s **NOTES** switch alone.

1. Choose **MIDI OUTPUT** and **CHANNEL**. Click one of the eight knobs and give it a name.
2. Choose **MESSAGE** and type its number. For a synth that uses CC 74 for cutoff, choose **CC 7-bit** and enter `74`. Return accepts an edit and Escape cancels it.
3. Check the hex preview in Devices. **ARM** sends every assigned value once, then sends changes. **SEND ALL** repeats the current values. Click **ARMED** to stop sending.
4. Turn a knob, map a hardware control, link a macro or draw a clip lane. The lane stays with the same knob through renaming and reassignment.

| Message | Number | What leaves the port |
| --- | --- | --- |
| CC 7-bit | 0–119 | One value from 0 to 127 |
| CC 14-bit | 0–31 | The coarse value on that controller and the fine value 32 controllers higher |
| NRPN | 0–16383 | Parameter selection on CC 99 and 98, then data on CC 6 and 38 |
| SysEx | Used by number placeholders | One message from `F0` to `F7` with a fixed manufacturer ID. Use `{v}` for seven bits or `{msb} {lsb}` for fourteen |

For SysEx, click **SYSEX TEMPLATE** and type or paste the message from your instrument’s MIDI implementation chart (up to 96 bytes of text). Check the address and checksum before arming. An invalid edit leaves the previous assignment in place.

Songs and presets remember the destination name and assignments. Opening, copying or changing an assignment leaves the device disarmed. A missing or ambiguous output also disarms it. Messages already sent to the MIDI system may still arrive. Use a live export or record the hardware return to capture the sound.

### Several players

A MIDI track says in its devices who plays it: **FROM** which device, on which **CHANNEL**, and which lane that **PLAYS**. A track with a device of its own hears it at all times. The open track hears everything that no other track has claimed. Channel 10 plays the drums, if the track has any.

Everybody records at the same time. Each track writes into the clip that it plays, and a track with a device of its own gets a new clip if none is playing.

### MPE and per-note expression

In the MIDI track input panel, click **MPE OFF** to choose **MPE LOW** (manager channel 1) or **MPE HIGH** (manager channel 16). Set **KEYS** to the number of member channels from 1 to 15 and **BEND** to match the controller and instrument in semitones. Available ranges are 2, 12, 24, 48 and 96. Ordinary tracks start with MPE off.

Record or use [Recall](#recall-and-timing). Select a note in the piano roll and use the arrows under it to step through **PITCH**, **PRESS**, **TIMBRE** (CC74), **SLIDE** (CC73) and **RELEASE**. Draw over the note or double-click to clear that gesture. Release is the note-off velocity. A clip holds up to 4,096 expression points with up to 16 per note shared across its curves. Dense gestures are simplified.

**Voices** exposes per-note pitch, pressure, timbre, slide and release to the rack. External MIDI and compatible plug-ins can receive the gestures. A MIDI processor that discards member channels and note IDs can break the association. Verify the receiver's bend range and channel configuration before playing. The plug-in checks use test devices.

### Aftertouch

Symbiosis understands both kinds: the pressure of the whole keyboard (channel aftertouch) and that of each single key (polyphonic aftertouch). Nothing has to be switched on. Both are recorded, drawn, played back and sent on like the wheels.

- **Voices** has the pressure of each voice on the jack **Press**. **TOUCH** makes a light finger go further, above zero, or asks for a firmer one, below. **VIBRATO** lets a pressed key sway in pitch, up to a half step, and **VIB HZ** says how fast.
- **The ready sounds** open up, get louder or change their tone, and a **voice** around an oscillator opens its filter. Tracks in songs from before keep their cables: join **Press** to **Cutoff** there. Nightjar 54, Loon 55 and Trumpeter 56 also get a vibrato. Bluebell 52 and Ivory Gull 53 are pianos and stay as they are.
- **Vela 08** opens its filter according to **PRESS**. In mono the strongest pressure wins. In poly mode each voice follows its own key.
- **Coral Reef 12** opens the filter of the pressed key.
- **MIDI effects** pass the pressure of a key on to every note that they make of it: a transposed note, a whole chord, or the steps of an arpeggio.
- **Plug-ins** and devices outside get it as well, each key by itself.
- In [map mode](#map-mode), a knob that belongs to a key can follow the **PRESSURE** of that key.

- **Wolf 16** gets louder and brighter, also on a pad, and **Grain 24** gets louder and denser. **TOUCH** says how much, and is at zero in songs from before.

If a key and the whole keyboard are pressed, the harder one counts. The other drum synths do not listen to pressure.

### Wheels and pedals

- **Pitch bend** moves Vela 08, Grain 24, Wolf 16, Coral Reef 12 and Voices by two half steps. **BEND VCO** and **BEND** change that for Vela 08, for Coral Reef 12 and for Voices. **BEND VCF** also moves the filter of Vela 08.
- **Modulation** is vibrato on Vela 08, as much as **MOD LFO** says, and adds vibrato on Coral Reef 12. In the rack, Voices has it on the jack **Mod**.
- **The pedal** holds the notes of every instrument.
- Plug-ins and MIDI devices get all wheels, pedals and other controllers.

### In time with other devices

- **EXT** follows the clock of another device: its tempo, its start and stop, and where it goes in the song. The first one that ticks **LEADS**. If its clock breaks off, the song goes on as fast as before.
- **CLOCK** makes a device follow the song, also while the song itself follows another one.
- **TAP** sets the tempo from the second tap on. You can also map it to a key or a pedal.

### Map mode

**MAP** shows everything that a device can turn or press in blue. Click something, then move a knob, a fader or a wheel, or press a key. The song plays on in the meantime, and the project keeps the map.

- The list at the left shows the whole map. At its end are commands that have no button, such as going through the grid and launching the clip there. **×** or **Delete** takes a control away.
- Click an entry of the list to set it up. **MIN** and **MAX** are the ends of the way, and a control turns the other way round if **MIN** is the larger one. The button beside them says how the control works: a **KNOB** or **ENDLESS**, a **SWITCH**, or only as long as you **HOLD** it. A key on a knob can also be **PRESSURE**: the knob follows how hard the key is held, and goes back when you let go. Symbiosis usually recognises endless knobs by itself.
- **TAKEOVER**, above the list of devices, is for knobs that are not where the screen says. **JUMP** goes there at once, **PICK UP** waits until the knob comes past, and **SCALE** brings both together on the way.
- The modes of the automation and **RESUME** can be mapped too, and so can every knob in its list.
- On the timeline, keys can switch **LOOP**, **PUNCH** and **WRITE**, name a place, go from one name to the next, and give the tracks back.
- A key that is mapped no longer plays. Manual assignments can fall back to another controller when a device is away. [MIDI Learn](#midi-learn) banks stay tied to the chosen input.
- Knobs with 14 bits work too, as pairs of controllers and as numbered parameters (NRPN and RPN).

### Grids and mixers

Plug in a Launchpad, an APC, a Push or a mixer that speaks Mackie Control, and it shows the song at once. The button beside **NOTES** in the list of devices says what Symbiosis takes it for. Click it to choose another one, or none. A frame in the grid shows which clips the pads are about.

![A Launchpad X in the workshop: its lamps as they are now, and what the chosen button does](src/app/assets/surfaces.png)

| Maker | Known devices |
| --- | --- |
| Novation | Launchpad, MK2, X, Mini MK3, Pro and Pro MK3. Launchkey MK3, Mini MK3 and MK4. Launch Control XL and XL 3 |
| Akai | [MIDImix](Docs/MIDIMIX.md), APC40 and mkII, APC mini and mk2, APC Key 25 and mk2, Fire |
| Ableton | Push, Push 2 and Push 3 as a controller, without their displays |
| Pioneer DJ | [DDJ-FLX4 and DDJ-400](#dj-controllers) |
| Mixers | Mackie Control and what speaks like it, with its extender, X-Touch Compact and Mini, FaderPort 8 |
| Others | nanoKONTROL2, Midi Fighter 64, Twister and Spectra, MiniLab 3, and any sixteen drum pads |

The pads have four pages. A device without a button for the mixer gets there with a second press on the button for the clips.

| Page | |
| --- | --- |
| **Clips** | A pad launches its clip, and an empty one stops the track. What plays is green, what waits blinks, and what records is red |
| **Keys** | The open track is played in the key of its clip, and the root is lit. Up and Down switch between three banks of 16 drum pads. Larger grids also offer 16 velocity levels and steps for the selected drum |
| **Steps** | One column for each step of the open clip. A pad writes a note or takes it away. Hold one and press another one to its right, and the note goes on until there |
| **Mixer** | A bar of pads for each track: its level, its side, two sends, or its switches. The buttons beside the rows choose which |

- The buttons at the side launch scenes. On the page of the steps they go through the clip.
- Knobs turn the sides, the sends or the open device, eight at a time. Motor faders and rings go where the values are, and hold still while your hand is on them.
- A second mixer without buttons for the banks stands to the right of the first one.
- What you have mapped to a control in the map mode comes before all of this.

### Build your own

**SURFACES** opens the workshop. **NEW** begins with nothing and **COPY** with a device that is there, and both can be changed while they work.

- **+ PADS** asks for four pads: the one at the top left, its neighbors to the right and below, and the one at the bottom right. That is enough for the whole grid. **+ BUTTONS**, **+ KNOBS** and **+ FADERS** ask for the first and the last one of a row, and **+ ONE** for a single button. Endless knobs are recognised while you turn them.
- Click a control in the picture and then what it should do. The whole row does it, counted from the first one. A double click takes one control out of its row. Drag controls to where they are on the device.
- The kind of lamp beside it goes from on and off to 128 colors. **TRY IT** lights the chosen ones, each in another color.
- **DEVICE** has what it is told at the beginning and at the end, how one color is sent, and what stands on its displays. All of it is text: `F0 00 20 29 02 0D 03 03 {num} {r} {g} {b} F7`.
- **MONITOR** shows every message that comes in, also long ones. **WHO IS IT** asks a device for its maker, and **SEND** tells it anything you write.

Each surface of your own is a small text file in `Music/Symbiosis/Surfaces` that you can give to somebody. [The study](Docs/CONTROL.md) says how such devices speak, and what could come next.

## Audio interfaces

### Performance and track limits

The footer shows tracks used out of **256** and the current **RT** load. For a closer look, open **AUDIO**. **AUDIO** measures rendering time as a fraction of the buffer deadline. **CPU** is overall processor use across the computer. **APP GPU** measures the time Symbiosis spends rendering its own Metal commands. A dash means the measurement is unavailable.

- With the audio stream running, three consecutive readings at or above **95%** audio or CPU load pause new tracks and hardware layers. The footer turns red. Existing tracks keep playing. Increase the buffer, disable an expensive device or freeze a track if a slot is free.
- Readings are about a quarter second apart. Four readings below **85%** on both meters restore additions automatically. Offline editing stays available. The check responds to recent load, so a single expensive edit or a sudden spike can still exceed the deadline.
- Heavy CPU, audio or graphics work reduces display updates to about 30 frames per second. GPU load alone never blocks new tracks. Use **MAX**, **LATE** and **DROPOUTS** to spot short glitches that an average can hide.

A project can address up to 256 individual inputs and 256 outputs (128 pairs) on a compatible interface. Available sockets depend on the driver and sample rate. The separate verification limits for physical CV devices remain unchanged. Sessions with large track counts, high routes or stack assignments use project format 25. Keep an older copy for earlier builds.

### Choosing a device

[Settings > Audio](#settings) lists input and output devices by name, channel count and sample rate. The routing controls are shared with the lower panel. Stop recording before changing devices.

**AUDIO** in the lower part shows what plays and listens, and which track has which of its channels. Symbiosis remembers it in `~/Library/Application Support/Symbiosis/audio.json`.

![The AUDIO tab: the choices of the interface at the left, and tracks against pairs of outputs at the right](src/app/assets/audio.png)

| Choice | |
| --- | --- |
| **PLAYS THROUGH**, **LISTENS TO** | Two devices or the same one. **Mac** follows the Sound settings |
| **RATE** | As the device is, or any rate that it has from 44.1 to 192 kHz |
| **BUFFER** | How much sound the device takes at once. Less of it is quicker to answer and leaves the computer less time |
| **MASTER ON** | The pair of outputs with the master |
| **CLICK AND BROWSER ON** | Another pair for the metronome and what you listen to in the browser, for headphones that only you wear |

Below that is how long a sound takes to the jacks, and from the input to the output while a track listens. **DROPOUTS** counts overloads reported by the device. **MAX** is the slowest callback in microseconds. **LATE** counts callbacks that exceeded their buffer time. When the song and device rates match, **WORST** shows the largest excess and **MOST LATE IN A ROW** shows the longest run of missed deadlines. **MIDI LOST** counts rejected messages in the engine’s input, typing, output and clock queues. **INVALID** and **TINY** count nonfinite and subnormal samples replaced by silence at the output. Click **RESET** or either counter row to clear these readings.

For a silent test with 240 stereo clips and 16 active synth tracks on the current Mac output, run `zig build run -Doptimize=ReleaseSafe -- device 5 tracks 256 16`. To run six decks through the current Mac output without making sound, use `zig build run -Doptimize=ReleaseSafe -- device 10 locked`. Use `decks` for variable speed without key lock. The test leaves the device rate and buffer size alone. See [graph and playback benchmarks](Docs/Optimization.md#graph-and-playback-benchmarks) for the offline tests and how to read the numbers.

**OUT** has a row for each track and a column for each pair of outputs. Click where they meet, and the track goes there instead of the master, with its effects, its level and its pan. Click again, or on **MASTER**, and it is back. Groups and returns can do the same. A track in a group goes back to its **GROUP**. The mixer shows the pair beside **READ**, and a click on it leads here.

**IN** has the audio tracks and all the inputs, with a lamp that shows where something comes in while a track listens. Click one input for a track in mono, and its neighbor as well for a pair.

- **A device that you unplug** is not forgotten. Ordinary audio falls back to the Mac's output. CV disarms and stays off when the device returns. No other microphone is opened in its place.
- **A song keeps its rate** while it is open. If the device has another one, the song is converted, and **PLAY IT AT** builds it anew at the rate of the device. It stops for that, and undo begins anew.
- **Two devices have two clocks.** The input is resampled to follow the output, so they do not drift apart. Audio MIDI Setup can combine several audio devices. Choose physical devices by name for CV. All eight output buses share one interface.
- **The master does not have** what goes to outputs of its own, and neither does its export. The files of single tracks do.

### CV In

[CV In Practice](Docs/CV%20In%20Practice.symbiosis) lets a hardware sequencer
play a rack instrument using input 1 for pitch and input 2 for gate. Check
the interface's DC coupling and [input range](Docs/CV.md#play-the-rack-from-an-external-sequencer)
before connecting anything. In **AUDIO → CV → IN + TUNE**, choose an external
device under **LISTENS TO** and click **ENABLE CV IN**.

Add **Modules → Utilities → CV In** for each signal. Set **INPUT**, **FULL V**
and **ZERO mV** to match the channel. Watch the voltage and gate in the
module header while adjusting the trim. Patch **Pitch** and **Gate** to an
instrument, **Mod** to a parameter, or **Env** to follow a changing level.
**Volts** gives the calibrated voltage directly. Opening a song leaves CV In
disabled. Live hardware inputs are unavailable during offline export.

### CV Out

Open [CV Practice](Docs/CV%20Practice.symbiosis) in **Rack** to see the wiring.
The first three buses carry pitch, gate and the modulation wheel from **Voices**.
The next three follow the transport. The project opens silent with no physical
outputs armed. To add a signal to your own rack, choose **Modules → Utilities → CV Out**
and give it a bus letter from A to H.

Read the [setup and calibration guide](Docs/CV.md) before connecting hardware.
In **AUDIO → CV**, choose a named non-default interface with spare DC-coupled
line outputs. Keep speakers and headphones disconnected from those routes.
Use a meter alone for the test levels. Enter the measured millivolts and
limits for each output, then arm the buses you want. **CV ALL OFF** disarms
them together, including on a locked stage. The hardware assignments and
measurements stay on this Mac. Songs never grant output permissions.

### Oscillator tuning

After measuring the output with a meter, follow the [return setup](Docs/CV.md#tune-an-oscillator).
With the transport stopped and buses disarmed, open **AUDIO → CV → IN + TUNE**.
Select the pitch bus, a mono line-level oscillator return and the same **ROOT**
as CV Out. **START TUNE** measures a 1 V/octave oscillator and checks a fourth
pitch. Review the error and click **APPLY** to save the correction for that
output. **DISCARD** leaves the previous setting intact.

## Export

**EXPORT** in the lower part writes the song to sound files. A copy of the project plays for this as fast as the computer can, so you can play on and change things in the meantime. What the clips automate also moves in the files. If you cancel, no files are left behind.

| Choice | |
| --- | --- |
| **WHAT** | The **Timeline** from its beginning to its end, only **The loop** of it, **What plays** now, **Scenes** one after the other, the **Open clip** alone, or **Live** |
| **BARS** | With **Auto**, the timeline goes to its end, and otherwise the longest clip decides. For scenes, this is the length of each one |
| **TAIL** | What follows the last bar: some seconds, or **Till quiet**, for up to 20 seconds. A **Loop** goes round without a gap, because the echoes of its end are already at its beginning |
| **FILES** | The **Master**, **Stems**, which are the parts of the song, or **Both** |
| **STEMS** | One file for each of the **Groups** and for each track outside of them, one for each of the **Tracks**, or one for each of the **Roles**: voice, drums, bass and rest |
| **FORMAT**, **BITS**, **RATE** | WAV and AIFF with 16, 24 or 32 bits, FLAC and ALAC with 16 or 24, from 44.1 to 96 kHz. AAC goes up to 48 kHz |
| **LEVEL** | Brings the loudest moment to 0, -1, -3 or -6 dB, or the whole song to -9, -14, -16 or -23 LUFS. All stems move by the same amount, so that they still fit together. For LUFS, no peak goes over -1 dB. If the song would have to, it stays quieter, and Symbiosis tells you. It never limits by itself |
| **DITHER** | Hides the steps of 16 bits behind a little noise |
| **FADE IN**, **FADE OUT** | From 5 ms to 16 seconds |
| **TAGS** | Puts the title, the tempo, the scenes or the names on the timeline as markers and the loop into the file, as far as its format has a place for them |

- **Live** records whatever you play, turn and launch. It begins with the next bar. Press the button again and it ends with the bar, press it twice and it ends at once. It also ends after the chosen **BARS**, or when you stop the song.
- **Stems** are what the groups, tracks and returns send to the master, with their effects, levels and pans. A track that goes through a group or through another track is in the file of that one, and in no other. Added up, they are the master before its own effects and level. Silent tracks get no file.
- With **Tracks**, those in a group have files of their own, without the fader and the effects of the group. With **Roles**, a group that has a role is in that file with all of its tracks and effects. Otherwise each of its tracks goes by its own role, without those effects. The returns and all that has no role are in **Rest**.
- **NAME** comes from the project and from what is exported, until you type another one. Stems add the number of the track, its name and its clip, as in `Song 01 Bass - Riff.wav`, and get a folder of their own. No file is written over. The next one is called `Song 2.wav`.
- **FOLDER** is `~/Music/Symbiosis/Exports` until you choose another one, and **SHOW** opens it in the Finder.
- Finished files are listed at the right with their length, their loudness and their true peak. A click plays one, and you can drag it onto a track.

The project keeps the choices, and MIDI devices can turn them and press the button.

## DAWproject exchange

Choose **File → Import DAWproject…**, use **Open…**, or drop a single `.dawproject` file into the window. Review the tracks, clips, notes, audio files and conversion warnings. **Import** opens a new song. **Save** gives it a `.symbiosis` file of its own. The original archive stays intact.

**File → Export DAWproject…** packages a copy of the grid, timeline and mix with the audio they use. Check the preview before choosing a destination. Keep the native song for the rack, alternative takes and performance settings. To preserve the exact sound of a device, [freeze its track](#freezing-a-track) first.

Try [Exchange Check](Docs/Exchange%20Check.dawproject), a short test with a tempo ramp, meter change, group, send, notes and audio. The import preview lists which installed plug-ins can restore their state, which need defaults and which stay unloaded. See [what transfers](Docs/DAWPROJECT.md) for limits, plug-in handling and verification.

## Versions

Symbiosis keeps earlier versions of the song while you work. **VERSIONS** in the lower part lists them, and you can look at each one, take something from it or go back to it.

![The versions of a song: the list in the middle, and at the right what has changed since the chosen one](src/app/assets/versions.png)

| In the list | When it is kept |
| --- | --- |
| White | By itself, five minutes after you began to change something. The list says what it was |
| **Saved** | When you save the song. This is what was in the project before |
| Yellow | When you click **KEEP**, under the name that you typed |

- Click a version, and the right side says what has changed **SINCE THEN**. In the small grid, bright clips are different now.
- **LOOK** puts the version in the place of the song. You can play it, open everything and try things out, while the song waits. **BACK TO THE SONG** brings the song back as it was. If you changed something in the version, that becomes one more version.
- To take something out of a version, copy a clip, notes or a lane there and paste them into the song. Tracks and devices cannot be copied like that.
- **RESTORE** makes the version the song. Undo leads back to what was there before, and the project on the disk stays as it is until you save.
- **ONE EVERY** says how many minutes lie between two versions, and **THAT MANY STAY** how many of them stay. Most of those are from the last hours, and some from the days before. A version with a name stays until you click **TRASH**.
- What you do not save when you close a song is kept as a version, too.

Every version is a project of its own, with your samples and the settings of the plug-ins in it. All of them are in the folder `Song Versions` beside `Song.symbiosis`, and **SHOW IN FINDER** opens it. As long as a song has no name, they are in `~/Music/Symbiosis/Untitled Versions`. Audio clips only name the files of their sounds, in a version as well, so an old version misses a recording that you have thrown out.

In the [map mode](#map-mode), keys and pedals can keep a version, go through the list, look at a version and restore it.

### After a sudden end

Between two versions, Symbiosis also writes down the last state of the song: five seconds after a change, and then every 30 seconds at the most often. Large songs take longer to write and are written less often, at least every five minutes while you work. This copy goes as soon as you save or leave the song.

If Symbiosis or the computer comes to a sudden end, the next start offers to go on with it. The state becomes a version in the list, so nothing of the project on the disk is touched. A recording that was running comes back, too, on its track and where it began. While the song plays, plug-ins are not asked for their settings, so what you turned in their windows since then is missing.

If the end came while a song was being opened, one of its plug-ins may be the reason. Symbiosis then offers **Open without Plug-ins**, which is also in the **File** menu. The plug-ins keep their places, cables and settings and stay silent. **WAKE** on a plug-in starts it, and **File → Wake All Plug-ins** starts all of them. You can save the song in between without losing anything.

### Undo steps

**UNDO STEPS** above the list, or **⌥⌘Z**, shows what you did since the song was opened, with the time and in words. Click a step, and the song is as it was right after it. The later steps stay until you change something. The list ends when you close the song. The versions stay.

![The undo steps of a song, the latest at the top](src/app/assets/steps.png)

## From the command line

`Symbiosis` stands for `zig-out/Symbiosis.app/Contents/MacOS/Symbiosis`, or for `zig build run --`.

| Command | What it does |
| --- | --- |
| `Symbiosis song.symbiosis` | Opens a project |
| `Symbiosis dawproject import source.dawproject copy.symbiosis` | Imports a new song. Omit the destination to preview the conversion |
| `Symbiosis dawproject export song.symbiosis copy.dawproject` | Writes an exchange copy. Omit the destination to preview it |
| `Symbiosis render out.wav 8 song.symbiosis` | Writes eight bars to a file. Its name decides between WAV, AIFF, FLAC and M4A. With a style and a seed in place of a project, such as `house 42`, it plays the sequencer |
| `Symbiosis render out.flac song.symbiosis what=timeline files=both` | Exports with the choices of the window. `Symbiosis help` lists them. `saved` takes those that the project keeps |
| `Symbiosis picture out.bmp 6 rack devices 1360x820` | Draws the window on beat 6 without opening it, with the `rack`, the `lab`, the `grid`, the `timeline` or the `set-list` stage. Instead of the devices it can show the `clip`, its `notes`, the `canyon` drum editor, its `tracker`, its `score` or its `automation`, the `chords`, the `lyrics`, the `mix`, the `midi` devices, the simulated `cv`, `cv-in` and `cv-tune` panels, the `export` or the `versions` |
| `Symbiosis save song.symbiosis` | Writes the song that the window opens with |
| `Symbiosis modules` | Lists all modules with their jacks and settings |
| `Symbiosis scan PLUG-IN` | Says what is in a CLAP or VST3 bundle |
| `Symbiosis device` | Lists the audio interfaces with their channels and rates, runs the output without sound and says how much time is left. It names the input but does not open it |

`zig build test-app -- recording` only runs the tests with this word in their name. `test-synth`, `test-fx`, `test-analog`, `test-midi`, `test-theory`, `test-words`, `test-watershed`, `test-starling`, `test-protein`, `test-plug` and `test-drivers` test the other parts.

`zig build test-app -- Link` runs the transport, deck and panel checks with a simulated peer. The test runner never joins a live Link session. The [hardware checklist](Docs/READINESS.md#needs-hardware) covers a rehearsal across two machines.

## How it works

| Folder | Contents |
| --- | --- |
| [src/motion](src/motion) | Modulation, physics, chaos, evolving patterns, MIDI scheduling and clip capture |
| [src/rack](src/rack) | Signals, modules, the tracks, the patch and its compiled plan, plug-ins, and the engine shared with the audio thread |
| [src/synth](src/synth) | The oscillators, filters and envelope, ported from GLIESE_710, and the parts of Spectre-Filter and Z1 |
| [src/analog](src/analog) | Analog oscillator, filter, envelope, amplifier and divide-down circuits |
| [src/fx](src/fx) | The effects |
| [src/midi](src/midi) | The MIDI effects |
| [src/theory](src/theory) | Keys, chords and what follows them, how a score is engraved, and the MIDI and MusicXML files |
| [src/words](src/words) | How English words sound, where their syllables are, what rhymes, and how words lie on notes |
| [src/drums](src/drums) | The drum synths, ported from their plug-ins |
| [src/chrono](src/chrono) | The sequencer's patterns and generators |
| [src/grain](src/grain) | Grain's voice engine |
| [src/protein](src/protein) | What Proteins are made of: the blocks, the translator, what runs them, their trial, and what the mouse does to their text |
| [src/watershed](src/watershed) | What takes a sound apart: the bands, the way to the network and the way back |
| [src/starling](src/starling) | What hears notes: one voice, chords, beats, and the ear that listens while you play |
| [src/plug](src/plug) | The devices as plug-ins: what each one is, its window, and the three formats |
| [src/drivers](src/drivers) | WASAPI, ALSA, JACK, Linux MIDI, touchscreen input and WAV recording for the [player](src/player.zig) |
| [src/performance](src/performance) | Hardware actions and feedback, the session adapter and the touch panel |
| [src/app](src/app) | The project and its files, versions, recording, automation, export, undo, audio and MIDI devices, the interface and the Mac window |

- **A patch compiles to a plan.** Editing cables never touches what is playing. The main thread compiles a new plan and the audio thread changes over at its next block.
- **Feedback works.** Modules run 64 frames at a time in the order of their cables. Modules in a loop run one frame at a time, and the cable that closes the loop adds one sample. A plug-in in a loop adds 64 frames.
- **The timeline is a list.** After every edit, the main thread makes a new list of what each track plays from where to where, and nobody changes it any more. The audio thread goes on with it, in the middle of a clip if the song is there. At the end of a loop only the place on the list jumps. The clock of the song goes on, and with it the echoes, the clips of the grid and the devices that follow.
- **Clips move knobs block by block.** Before each block, the audio thread looks up where the lanes of the clips are, and the modules glide there. The setting itself stays as it was, so a lane leaves nothing behind when it goes.
- **A console sees its cables.** Everywhere else, the sounds that meet at a jack are added up before a module gets them. Conflux X01 gets each of them by itself. It runs every channel at twice the rate, adds them up there, and only comes back down behind the bus.
- **Late sounds are made up for.** Limiters and some plug-ins look ahead and are late. Where sounds meet, the others wait for the latest one. Knobs behind them move as late as the sound. Recordings, exports and MIDI out stay in time with what you hear.
- **An export plays a copy.** The project is copied with its plug-ins, and a thread of its own plays the copy. Everything first goes to files of 32-bit floats, because nobody knows how loud and how long a sound is before it is over. The files that you asked for are made of those. A 32-bit WAV without a change of level has exactly what the rack plays. **Live** has no copy. There the audio thread hands over what it plays, and does not wait for the disk.
- **A version is a copy, too.** The main thread copies the song, which takes a millisecond even with some megabytes of samples, and a thread of its own writes it down. Every file is written beside the old one and only takes its place once it is complete. When you look at a version, the two songs change places between two blocks, and what played before fades out within some milliseconds.
- **The last state costs no time.** The main thread only copies the song and gives that a thousandth of its time at most. While the song plays it does not ask the plug-ins. A note beside the settings says which song is open and since when, and it is only taken away when Symbiosis ends in order.
- **The graphics processor paints.** The interface writes down a few thousand shapes for each picture, and a Metal shader paints them with the same arithmetic that the processor would use. If that fails, the processor paints as it did before. [What the graphics processor is for](Docs/GPU.md) has the measurements, and says why the sound stays where it is.
- **A network hears, and Zig does the rest.** Watershed cuts a sound into pieces of two seconds, and each of them into 128 bands with short spectra. For every stream, the network answers with a mask that says how much of all this belongs to it. Core ML runs the network, mostly on the graphics chip. The pieces overlap and go over into each other. What belongs to nobody goes to the rest, so the streams add up to the sound again.
- **Starling P06 hears without a network.** For a melody it compares the sound with itself, shifted by the length of one wave, and picks the most likely way through all the pitches that come into question. For chords it lays out the spectrum by notes, takes the strongest tone with its overtones away, and looks at what is left. A beat is sorted by where its strikes have their energy.
- **Words are looked up by their sound.** A dictionary of 2 MB says how English words are spoken, so *though* rhymes with *snow* and not with *cough*. It is made by [tools/words.py](tools/words.py). Nothing you write leaves the computer.
- **A Protein cannot take the song along.** Its text has no loops, no jumps and no memory to reach into, so what it does in a block ends, and how much memory it takes is known beforehand. Before a new version plays, it is tried on a bench of its own, with loud and strange input and its knobs everywhere. If its sound ever turns into something that is no number, the audio thread notices it within the block, stops this one Protein, and says which line it was. Effects and filters let the sound through then. A changed text takes over between two blocks, with the echoes and envelopes of the lines that kept their names.
- **Modules keep their numbers.** The number of a module decides how the parts of a vintage circuit scatter, and tells the lanes of a clip what to move. The project keeps it, so that a song sounds the same when you open it again, and so that two versions can be compared.
- **The audio thread never waits, allocates or frees.** MIDI has a thread of its own, and notes carry the time at which they are heard. The clock of an audio input drifts against that of the output, and the input is resampled to follow it.
- **A clock is a line.** The ticks of a MIDI clock come a little too early or too late. The song glides along the straight line through the last two beats of them, and a quicker line tells when the tempo has really changed.
- **A silent rack rests.** After ten seconds of silence while stopped, the modules pause until a key, a knob, a cable or Play wakes them. Voices that nobody hears are skipped, and a pad only costs time while it sounds.
- **The sound is checked against the original.** [tests/gliese-710.txt](tests/gliese-710.txt) holds the output of GLIESE_710 for 374 settings, written by [tests/gliese-710.cpp](tests/gliese-710.cpp). [tests/drums.txt](tests/drums.txt) does the same for the drum synths, with 91 settings from [tests/drums.cpp](tests/drums.cpp), and [tests/nest.txt](tests/nest.txt) for Nest K13, with 84 from [tests/nest.cpp](tests/nest.cpp). [tests/spectre.txt](tests/spectre.txt) covers the parts of Spectre-Filter and comes from [tests/spectre.rs](tests/spectre.rs). [tests/z1.txt](tests/z1.txt) covers the parts of Z1, with 356 settings from [tests/z1.cpp](tests/z1.cpp), and [tests/z1-chain.txt](tests/z1-chain.txt) its effects, with 48 from [tests/z1-chain.cpp](tests/z1-chain.cpp). [tests/caves.txt](tests/caves.txt), [tests/elder.txt](tests/elder.txt), [tests/wolf-space.txt](tests/wolf-space.txt), [tests/wolf-brr.txt](tests/wolf-brr.txt) and [tests/wolf.txt](tests/wolf.txt) cover Caves R02, Box Elder X16 and Wolf 16, with 120 settings and 128 blocks of samples from the C++ files beside them. The other effects, the MIDI effects and the vintage circuits are not ports. Their tests measure what they do. The loudness meter is held against tones from EBU Tech 3341 and 3342.

### What differs from the originals

- **GLIESE_710's filter** starts as a Ladder 24 without saturation. In the original, the ladder amplifies the sound inside its feedback loop, so with its default saturation of 35 it whistles by itself from a resonance of about 5 percent on. Here that gain is taken out of the loop, and it only whistles above 90 percent.
- **GLIESE_710's string** was 4 to 60 cents flat. Here it is in tune.
- **Caves R02** has neither the Custom IR model nor the presets of the original. Its EQ shapes the reverb alone unless **EQ ON** says otherwise.
- **Wolf 16** is a drum with one voice in the original. Playing it by key, its voices, **ONE SHOT** and seven of its eight built-in sounds are new.
- **Flux F02** limits high-cutoff resonance on its morphing and formant filters. **Arc 10 osc** has no fixed pitches, key scaling or pitch envelope.
- **Mira F49** combines its taps using ideal weights. Output levels vary between shapes. **Coral Reef 12**, **Swoop A50** and **Condor 39** model the behavior of their source instruments.

## Limits

- The full editor runs on macOS. The [Windows and Linux players](Docs/PLATFORMS.md) read WAV, AIFF and FLAC media and omit plug-ins. Windows has playback only. Linux adds live input, WAV recording, MIDI and an optional performance screen. Physical hardware tests are still pending.
- Recall keeps 60 seconds of sound. A minute takes 23 MB for each track at 48 kHz and more at higher rates. All tracks share 256 MB, about ten of them at 48 kHz. Beyond that, the track that has not listened for longest gives its memory away, and a track for which there is no room keeps nothing.
- The graphics processor paints the windows on Macs with Apple silicon. Windows of our own plug-ins in other programs are still painted by the main processor. If something ever looks wrong, `defaults write com.deastrobooking.symbiosis PlainDrawing -bool YES` turns it off from the next start on.
- The control surfaces follow the papers of their makers and what others have measured. None of them was here, so what a real one does was not yet tried. Displays that are no MIDI devices, such as those of the Pushes, stay dark.
- One controller works at a time, and only while Symbiosis is in front. It has no button for redo. It was tested with a controller made by software, and not yet with a real one.
- Recordings across tempo changes have no automatic warp pins. Add pins if you want to stretch a take after changing the tempo map.
- Porcupine X06 and Bull Elk X07 use the part values that are commonly given for such circuits, and the amplifiers are kinds of amplifier and not one certain one. Hollow X08 is voiced by ear. None of the three was measured from hardware. For the measured sound of a cabinet, load its response into Fossil R07.
- Mimic T06 moves pitch with two reading heads, which shimmers a little and does not keep the voice of a singer.
- The tracker has no slides, arpeggios or other pattern commands, and it copies one cell at a time. Only samplers hear where a note says to begin and which way to run, and a MIDI effect in front of one drops both.
- New MIDI clips inherit their starting meter. The score still uses one meter per clip, and MusicXML export uses one meter per file. Chord and step-pattern editors retain their own grids. The score is one long line: it has no pages, no printing and no tablature, and triplets of quarters are written with ties. A compressed score (.mxl) has to be unpacked first.
- The chords go round for the whole song, so a verse and a chorus cannot have rounds of their own. What is proposed follows common rules of harmony and does not know the style of your song.
- The lyrics know how English is spoken, in its American way. In other languages the syllables, stresses and rhymes are guesses, and letters outside of the Latin alphabet cannot be shown. Nothing sings the words, and they cannot be matched to a recorded voice by themselves. From MusicXML only the first verse is read. The stage is in the main window and not on a second screen.
- Automation belongs to clips, on the timeline too, so nothing moves without one. A clip moves up to 64 knobs, with 4096 corners in all. **SOLO**, the switches of the devices, the knobs of an audio clip itself and what changes how late a sound is cannot be automated.
- While a clip moves a setting of a plug-in, what you turn in the plug-in's own window is not written and only lasts until the clip moves on.
- CLAP banks are listed when the provider identifies the current plug-in. Private banks may only appear in the plug-in’s own window. Symbiosis presets work in either case.
- A way between snapshots moves up to 32 settings of a plug-in in each block of 64 frames, and looks at the first 512 of them.
- As plug-ins, the devices were tested with [pluginval](https://github.com/Tracktion/pluginval), clap-validator and Symbiosis itself, and not yet in other music programs. MIDI effects, single rack modules and Proteins are not among them. The bundles are signed for the computer that built them only, and need its version of macOS or a later one. The lists behind **SOUND** and **MODEL** of Wolf 16 have grown, so automation of these two that another program kept from a bundle built before 28 December 2026 points at other choices now.
- By default, a plug-in crash during playback or editing can still close Symbiosis. [Isolated playback](#isolated-playback-and-editor-windows-experimental) is available as an experiment. Plug-in cables move a setting for all voices at once. Audio Units that only mix, pan or convert are not listed. VST2 is not supported, and neither are Audio Units that can only load in the background.
- The song follows MIDI Clock or [Ableton Link](#ableton-link). MIDI time code and machine control are still missing.
- Audio interfaces were tried with the outputs built into a Mac and with ones made by software, not yet with a large one. Symbiosis does not reach the preamps, the phantom power or the mixer inside an interface. [CV input, output and automatic oscillator tuning](Docs/CV.md) have been tested with a simulated interface and oscillator. Physical levels, channel routing and tuning still need a hardware trial.
- An export does not hear audio inputs or instruments outside of the computer. Only **Live** records inputs, and a track that you add while it records is only heard in the master.
- Watershed was measured with electronic pieces that were made with Symbiosis, and not yet with recordings of singers and bands. A long, deep kick partly ends up in the bass. [The report](Docs/STEM_SEPARATION.md) has the numbers. It takes one clip apart at a time.
- Starling P06 was measured with made-up pieces for the sampled instruments that come with macOS, where the right notes are known, and not with recordings of people. With instruments that it was not tuned on, the balance of missed and wrong notes (F1, 100 is perfect) was 87 for melodies, 74 for chords and 88 for beats, and 82 for melodies while playing. For chords, one of its settings was chosen with a look at these instruments too. It has trouble with ringing instruments such as a marimba under **MELODY** (take **CHORDS**), with chords that swell slowly, with voices that slide into each note, and with a hat that is hidden under a kick. While playing, every hat is a closed one.
- A Protein has up to 8 knobs, 120 lines and one output. It works on sound and control signals, and cannot make notes, load samples or draw a panel of its own. It is translated into steps that run in blocks and not into machine code, so it takes more of the processor than the same thing built in. The lab shows how much.
- MIDI tracks cannot choose where they send their notes. Every device with **NOTES** gets all of them.
- [MPE](#mpe-and-per-note-expression) needs a compatible receiver. Instruments that only read channel-wide controls still bend their voices together.
- Conflux X01, Glowworm X02 and Lodestone X03 are built from the equations of such circuits and not measured from one device, so none of them is a copy of a certain console, preamp or tape machine. A console has 48 channels, and further tracks share the last one.
- Effects work on all voices together, not on each alone.
- Zones have no soft edges: a key is either in a zone or not.
- The effects in the mixer begin after the last place where sounds meet, or after another kind of module.
- A drum synth that sounds takes 0.1 to 3 percent of a processor core on an M3 Pro, and an instrument with eight notes 1 to 10 percent. Coral Reef 12 takes under 1 percent for 61 keys.
- A table of your own is made when the file is loaded. It cannot be drawn or changed harmonic by harmonic. The Ion 02 osc has one wave and one envelope for all ten operators.
- **Fold X15** uses published resistor values for its **Parallel** model. The other models, Lumen E19, Foothills and Dandelion follow the behavior of their source circuits. None has been measured against hardware.
- Badger D02, Sandstone E12 and Driftwood 17 are built from the equations of such parts and from published figures, not measured from a compressor, an equalizer or an instrument. The modules for clocks, steps and voltages know nothing smaller than one frame, and a cable that leads back to an earlier module is one frame late.
- The steps of Crawler M07 and Orb Weaver are drawn with the mouse. Clips, MIDI devices and the keys cannot move them.
- Bowed strings of Driftwood 17 have twelve tones and one bow, so they sound more like a simple string than a violin. Gossamer 18 comes closer.
- Gossamer 18, Bulrush 19, Bullfrog K14, Comet K15 and Pine Cone K16 follow published models of such instruments, with values that were chosen and not measured from one. Bulrush 19 has no finger holes: every note is a whole pipe of another length. Blown very hard, some notes on a cone jump an octave up. The lowest bowed strings can do so too. A Gossamer 18 moves in one direction only, and cannot be touched along its length.
- Wolverine D03 and Badlands D04 use the same five cells as Badger D02. Undertow D07 starts with a beat, a sound or a gate, and not with a note of a clip by itself. Its curve is drawn with the mouse, and clips cannot move it.
- Chameleon 20, Dragonfly F04, Beehive, Centipede, Switchback, Crossroads, Geode E16, Rainbow E17, Termite X11, Packrat T08, Scorpion K17, Sapsucker, Bowerbird, Water Strider and Damselfly F05 follow the ideas of modules in modular systems. None of them is a copy of one, and nothing was measured from hardware. The levels of Rainbow E17, the cells of Beehive and the notes of Bowerbird are drawn with the mouse, and clips cannot move them.

## Licence

Symbiosis is [AGPL-3.0](LICENSE). Grain's sources are [Apache-2.0](src/grain/LICENSE). The definitions of the [CLAP](src/rack/plugin/CLAP-LICENSE.txt) and [VST3](src/rack/plugin/VST3-LICENSE.txt) interfaces are under the MIT licence. The typeface has [its own licence](src/app/assets/FONT-LICENSE.txt). The signs of the score come from Bravura and are under the [SIL Open Font License](src/app/assets/SIGNS-LICENSE.txt). The words come from the CMU Pronouncing Dictionary and from WordNet, which have [their own licences](src/words/WORDS-LICENSE.txt). The network for Watershed is not a part of Symbiosis. Its authors put it [under the MIT licence](https://github.com/ArchiMickey/SubRoformer/blob/main/docs/checkpoints.md), but some of the songs that it has learned from are not free for commercial use. [The report](Docs/STEM_SEPARATION.md) says more about that.
