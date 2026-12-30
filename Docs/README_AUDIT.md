# README feature audit (draft vs. the docs, menus and window code)

Scope: the condensed draft (`README.condensed.md`) against Docs/USER_MANUAL.md, READINESS.md, NATIVE_FEATURES.md, DAW_FEATURE_COMPLETENESS.md, CONTROL.md, STAGE.md, CONSOLES.md, INTERFACES.md, HARDWARE_TOOLS.md, TABLETS.md, NEARBY.md, PURE_DATA.md, MPC.md, MIXING.md, DAWPROJECT.md, PLATFORMS.md, and src/app/menus.zig. The published README's older sections were checked for features the draft dropped. Optimization.md (5,600 lines) was only sampled for its headings. Nothing in the repo was edited.

Two findings matter most:
- The draft has no "Audio clips" section, yet its Watershed and Notes links point at `#audio-clips`. That is a dead anchor. Warp, slices, recording, takes, Watershed, Starling and Freeze are all missing as a section.
- The draft has no MIDI effects section. The twelve MIDI effects (Ibex N01 to Flyway N12) and the MIDI Control and Zones entries are not listed.

## 1. Missing from the draft

### Build and platforms
- **Hardware ZIP packages**: Symbiosis-Hardware-macOS.zip (FM-1 instrument), Symbiosis-FM1-Community.zip (Manager.command, `manager.py`), Symbiosis-Tracker-macOS.zip (`sym-pti`, `symbiosis-pattern`), Symbiosis-PortMaster-ARM64.zip. Docs/HARDWARE_TOOLS.md, top table.
- **Desktop signing status**: builds are signed ad hoc for local use; a signed, notarized app is still open. Docs/READINESS.md, "Towards a beta" and "Before anybody calls it 1.0".
- **Windows and Linux players, detail**: WASAPI on Windows with `--alone`; Linux ALSA or JACK with `--frames`; the player starts paused on the greeting song. Docs/PLATFORMS.md, "Try it" and "Linux performance setup".
- **Linux performance setup**: run a staged project without installing a service; play from a keyboard; record an input or use the rack as an effect; perform by touch or with a hardware panel. Docs/PLATFORMS.md, "Linux performance setup" subsections.
- **Player load and channel count**: how many strips the player runs and its load limits. Docs/PLATFORMS.md, "Player load and channel count".
- **Handheld player**: four pages, audio settings, saving takes; needs ARM64 Linux, glibc 2.31 or later, SDL2, ALSA; starts paused. Docs/HARDWARE_TOOLS.md, "Play on a handheld".
- **Tablet platforms and builds**: iPad and iPhone build steps, Android build steps, and building the Mac side to try it. Docs/TABLETS.md, "Build it".
- **Full Screen (⌃⌘F)**: View menu item. src/app/menus.zig.
- **32-bit ARM builds**: listed in the owner's notes as a standalone-hardware item. Not checked against Docs/HARDWARE.md; verify before adding.

### Window and grid
- **Editor divider**: drag the divider above the editor tabs; double-click it to toggle MAX and SPLIT; MIN leaves the smallest usable editor. Published README, "Views and performance lock".
- **Performance lock detail**: the yellow LOCKED button; lock blocks header page changes, shortcuts, controller navigation, dragging over a page, and browser and detail toggles. Published README, "Views and performance lock".
- **Clip view arrows**: the first pair changes tracks, the second moves between scenes or blocks. Published README, "Views and performance lock".
- **Custom controls starter**: open Docs/Controls.symbiosis, pick a slot in MY BANKS, LEARN a rack knob, + MACRO BANK, PIN TO GRID for a movable bank over the grid. Published README, "Custom controls and macros"; Docs/CONTROL.md.
- **Save Window Layout 1 to 3** (menu items with no key): saves sizes, positions and which project windows are open; layouts stay on this Mac. Recall is in the draft; saving is not. Published README, "Windows and multiple displays"; src/app/menus.zig.
- **Stage Display first-open behaviour**: opens on the next screen the first time. Published README, "Windows and multiple displays".
- **Bring All Windows Back and Move to Next Display**: the draft names them; it does not say they move the active window only, and that a plug-in editor is moved by dragging its title bar. Published README, "Windows and multiple displays".
- **Mixer Window space key**: Space starts and stops playback from the mixer and Emerald windows. Published README, "Windows and multiple displays".
- **Keys table gaps (window and views)**: Shift-Tab, ⌘4 for automation, ⌘[ and ⌘] segments, ⌘, and . or Page Up and Page Down for segments, ⇧⌘A (all knobs back to clips). Published README, "Keys".

### Audio clips (whole section missing)
- **Audio formats and length**: WAV, AIFF, FLAC, MP3, AAC and anything macOS reads; twelve minutes per file. Docs/USER_MANUAL.md, section 6.
- **Warp modes**: Off (single hits), Re-pitch (tape-like), Beats (drums), Tones (voices and single instruments), Texture (pads and noise), Mix (whole songs). Docs/USER_MANUAL.md, "Tempo and warping".
- **Warp controls**: **/2** and **×2** to halve or double the detected tempo; **AUTO WARP**. Docs/USER_MANUAL.md, "Tempo and warping".
- **Warp pins**: hold single beats in place; double-click the wave to set one, drag to move. Menu: Pin a Sound to the Grid (⌘U) and Take Its Pins Away (⇧⌘U). Docs/USER_MANUAL.md; src/app/menus.zig.
- **Warp edit (⇧Q per the manual)**: shows the old and new timing before you keep it; builds an audition copy from detected attacks, hand-placed pins and take boundaries; grid strength, swing, attack locks, keep source pitch, 4,000 anchors. Docs/USER_MANUAL.md; Docs/DAW_FEATURE_COMPLETENESS.md item 6. See the key conflict in section 2.
- **Auto-warp accuracy**: 408 loops with tempo in the name: 263 right, 32 half or double speed, 22 wrong, 91 unsure. Draft has this under Limits; a Warp section would give it its context. Published README, "In time by itself"; Docs/READINESS.md.
- **Slices**: SLICE cuts a clip into the pads of a new drum rack, with a MIDI clip that plays them in order. Docs/USER_MANUAL.md, "Slices"; READINESS "slicing to drum pads".
- **Recording an audio track**: choose the source with FROM, arm with ● in the mixer, click an empty grid place (recording starts at the next bar), click again to stop. Docs/USER_MANUAL.md, "Record".
- **Recording storage and monitoring**: recordings go to `Music/Symbiosis/Recordings`; MONITOR lets you hear the input; use headphones. Docs/USER_MANUAL.md, "Record".
- **● TAKE**: records one take after another; draw across lanes to choose what plays from where. Docs/USER_MANUAL.md, "Record".
- **Takes and comping**: Record Takes of a Sound (⇧⌘E), Flatten the Takes (⌥⌘E), T on an audio clip to choose takes, U to put one into a section, S split, J join, 0 silence a section, ⌥⌘E one new sound from what is heard. Menu: src/app/menus.zig; published README, "Takes" and keys table.
- **Watershed (stem separation)**: voice, drums, bass and rest, or voice and rest; a model of about 220 MB fetched by `tools/watershed.sh`; macOS 15 or later; one clip at a time. Menu: ⌥⌘A and ⌃⌘A, Network for Watershed…. Docs/USER_MANUAL.md, "Take a recording apart"; Docs/STEM_SEPARATION.md; READINESS "Watershed and Starling".
- **Watershed QA gaps**: cancel, retry, resume, batch work and clip-to-stem navigation are still open. Docs/DAW_FEATURE_COMPLETENESS.md item 20.
- **Starling (notes from a sound)**: MELODY, CHORDS and DRUMS write the notes of a clip; as an effect it plays a synth while you sing or play. Docs/USER_MANUAL.md, "Notes from a sound"; READINESS "Watershed and Starling". The draft mentions Starling only in the effects table and the pitch column.
- **Freeze and unfreeze**: FREEZE behind a track's devices turns its sound into audio and rests the devices; UNFREEZE brings them back. Keeping only the sound is also possible. Menu: Freeze or Unfreeze Track (⇧⌘F), Turn Track into Sound (⌥⌘F). Docs/USER_MANUAL.md, "Freeze"; READINESS "Freezing".
- **Clips and devices outside the grid cannot be frozen**: decks, and tracks that play instruments outside the computer. Draft limits mention this; the freeze section should too.
- **Taking tracks and devices into another song**: ⌘C and ⌘V, also into another song; the Songs folder of the browser lets you drag a track out without opening it. Docs/USER_MANUAL.md, "Taking things to another song"; Published README, "Taking tracks and devices into another song".
- **Missing files**: shown where they lie, counted when a song opens, found again in a folder or by one file; FIND IT…; Collect Sounds takes along what only an earlier version plays. READINESS "Ready"; Docs/USER_MANUAL.md section 17 and 20. The draft has no mention.
- **Collect Sounds**: File menu. Copies every sound a song uses beside it. src/app/menus.zig.
- **Find Missing Sounds…**: File menu. src/app/menus.zig.
- **Clip rates**: clips at another rate than the song lose highs (clean to 16 kHz by formula; measured 5.5 dB loss at 20 kHz from 48 to 44.1 kHz). Docs/NATIVE_FEATURES.md, "Measured". The draft's limits do not mention it.

### Live
- **Stage keyboard**: arrows (previous and next row); Return (launch); 1 to 9 (launch row); Space (stop or launch from rest); B (backup mix); P (preflight), R (recheck), J (first flagged section); L (cues or lyrics); A and Shift+A (add playhead or marker); N, K, C (name, key, cue); I, T, F (count-in, ending, backup track); Shift-arrows, D, Delete; M (MIDI mapping); Esc. Docs/STAGE.md, "Play and navigate".
- **Stage lock rules**: LOCK keeps the stage open and blocks New, Open and DAWproject imports, including file drops; quitting a locked song asks first; going to another version waits until the show stops; you can still save, select, launch, stop, switch to backup and page lyrics. Docs/STAGE.md, "Play and navigate".
- **Launch rules during playback**: a launch takes effect at the next bar, or the loop or stop boundary, whichever comes first; the last request wins. Docs/STAGE.md, "Play and navigate".
- **Backup mix**: a backup track per section and the B key to switch. Docs/STAGE.md; Docs/READINESS.md, "Set lists and stage view".
- **Set list and stage practice**: Docs/STAGE.md, "Rehearse with the practice set" and "Rehearse the backup"; draft names the practice song only.
- **Stage Display lyrics**: lyric lines in the stage display, with the cue or lyric switch on L. Docs/STAGE.md, "Give performers a separate screen".
- **DJ playlist choice**: the Rekordbox stick playlist moves with < and > above the list. Docs/USER_MANUAL.md, "DJ decks".
- **DJ Music folder preparation**: failed analysis is retried; duplicates keep their preparation when relinked. Published README, "Prepare a set"; READINESS "Performance and library checks".
- **Remix tools**: + GRID and + LINE make an editable loop; KEEP 8 and PRINT 8 are in the draft, but the draft does not say the master print is a new track. Published README, "Keep a remix".
- **Deck beats**: FROM HERE, STRAIGHT and the beat-grid editing are only partly described; the published README, "Correct the beats", has the full steps. Published README.
- **Controls view**: assignment with LEARN, MY BANKS and the step editor; the draft gives only four banks. Docs/USER_MANUAL.md, "Controls view"; published README, "Custom controls and macros".
- **Look key**: Look and Skins… (⌥⌘K) is in the View menu; the draft mentions it only inside Skins. src/app/menus.zig.

### Composing
- **Timeline keys**: ⌘E cut or split; ⌘L loop the selection; K names the place. Docs/USER_MANUAL.md, section 7. Draft has keys 1 to 8 only.
- **Mark on the Timeline (⇧⌘J)**: adds a marker. Menu item; src/app/menus.zig.
- **Tempo on the Timeline (⌥⌘J)**: adds a tempo change. Menu item; src/app/menus.zig.
- **Write a Performance (⌥⌘R)**: the WRITE mode for recording a performance into the timeline; the draft describes WRITE but not the menu key. src/app/menus.zig.
- **Back to the Timeline (⇧⌘B)**: menu item. src/app/menus.zig.
- **Keys on the timeline**: published README, "Keys on the timeline" lists more; draft has 1 to 8 only.
- **Chord pads**: LIVE plays them from the keyboard; DRUM SEQ triggers them from the drum lane. Covered in draft. Favorite chord pads and the eight-pad layout: published README, "Favorite chord pads".
- **Segments**: 1 BAR sets their length; ] and [ move between segments. Draft has the segment row only. Menu: Next Segment of the Loop (]) and Segment Before It ([). src/app/menus.zig.
- **Automation of the open clip keys**: A or ⌘4 opens the clip's automation; 1 to 4 choose a tool; [ ] another knob; { } another device; T the mode. Published README, "Keys". Draft gives the tools but not the keys.
- **Resume Automation (⇧⌘A)**: menu item; the draft says RESUME exists but not the key. src/app/menus.zig.
- **Song automation over empty bars**: covered. Song-lane limits (no gap-based hand-back, no multi-lane range editing, fixed reset value) are in DAW_FEATURE_COMPLETENESS.md item 7; the draft does not list them.

### Recall
- **Recall with an open audio clip**: ⇧R records takes instead of recalling. Published README, "Keys".

### Mixing
- **Mixer Window and the timeline**: the Mixer Window shares channels, automation and undo with the main window; view lock protects the main window. Docs/MIXING.md, "Current mixer and remaining work".
- **Inserts**: serial chains, and audio processors on parallel rack branches. Docs/MIXING.md, "Current mixer and remaining work".
- **Channel strip layout**: the strip keeps 25 original parameter addresses and adds 20 for preamp, drive, iron and EQ; project format 24 stores them. Docs/MIXING.md, "Native channel processing". Only relevant to file compatibility; keep it out of the README unless wanted.
- **Desk EQ processing**: shares Glowworm X02 curves, runs at the session rate with no oversampling or added latency; changing model fades through dry; not calibrated to hardware. Docs/MIXING.md, "Native channel processing".
- **EQ response view**: drag a dot to change one band's frequency and gain; the response shown is the EQ alone, before trim. Docs/MIXING.md, "Native channel processing".
- **Reference measurements**: the reference stores measurements; three bands are a broad comparison. Docs/MIXING.md, "Current mixer and remaining work".
- **Track limit**: Docs/MIXING.md says projects support 256 tracks including groups and returns. The draft (and the manual) say 48. See section 2 under conflicts.
- **Rack limit**: the rack holds 2,048 modules, so complex patches can run out before the track limit. Docs/MIXING.md, last bullet.
- **MIDI hardware stacks**: a local instrument shares notes with up to three external outputs and optional returns; MIDI Control and Homing Pigeon work on the same track. Docs/DAW_FEATURE_COMPLETENESS.md item 14; Docs/MIXING.md.
- **Load monitoring**: audio deadlines and system CPU are watched; new tracks pause at sustained 95% pressure. Docs/DAW_FEATURE_COMPLETENESS.md item 3, linking Docs/Optimization.md "Performance and track limits".
- **Audio interfaces, starter projects**: Docs/Consoles/*.symbiosis (Model 24, WING, Scarlett 16i16, 18i16, 18i20, multi-input and stereo mix layouts) and Docs/Studio/*.symbiosis (Studio 8, 128, 256). Docs/INTERFACES.md, "Starter projects"; Docs/CONSOLES.md.
- **Measured timing correction**: measure and correct a timing difference between devices; Alignment in Studio Consoles. Docs/INTERFACES.md, "Measure and correct a timing difference". Draft mentions Alignment only.
- **Clock drift**: drift correction between devices; monitoring delay. Docs/INTERFACES.md, "Clock drift, delay and monitoring".
- **Focusrite Scarlett input map**: Docs/INTERFACES.md, "Focusrite Scarlett input map".
- **Recalling a studio setup**: saved studio layouts. Docs/INTERFACES.md, "Recall a studio setup".
- **Sample-accurate interface notes**: "Other interfaces" subsection. Docs/INTERFACES.md.
- **Missing-recording reports**: report missing recordings, plug-ins, separation weights, fonts and external paths. Docs/DAW_FEATURE_COMPLETENESS.md item 4.

### Synths and instruments
- **Aftertouch (whole section missing)**: channel and per-key pressure are recorded, drawn, played and sent with nothing to switch on. Published README, "Aftertouch".
- **Voices pressure**: the jack Press; TOUCH shifts the curve; VIBRATO up to a half step by pressure. Published README, "Aftertouch".
- **Pressure on the SH-101, Coral Reef, MIDI effects, plug-ins, Wolf 16 and Grain**: each one listens; drum synths do not. Published README, "Aftertouch"; READINESS "Pressure for Wolf 16, Grain and drum pads".
- **Pitch bend and modulation per instrument**: bend moves SH-101, Grain, Wolf 16, Coral Reef and Voices by two half steps; BEND VCO, BEND, BEND VCF; MOD LFO. Published README, "Wheels and pedals".
- **Pedal**: holds the notes of every instrument. Published README, "Wheels and pedals".
- **Factory patch numbers**: Delphi 31, Kestrel 32, Bison 33, Mammoth 34, Thunderhead 35, Redwood 36, Four Winds 37, Banyan 38, Condor 39, Kelp Forest 51, Bluebell 52, Ivory Gull 53, Nightjar 54, Loon 55, Trumpeter 56, Red Fox 57, Luna Moth 58, Ant Colony 59, Marsh Frogs 60. Searchable by number. Docs/USER_MANUAL.md, "Ready-made patches".
- **Note count in the instrument header**: MONO, 2 to 8, or ALL. Docs/USER_MANUAL.md, "Ready-made patches".
- **Coral Reef 12** (manual name): the draft says Coral Reef with a voice for every key. Naming differs; check which name ships.
- **Nimbus**: the manual lists it as a large vector pad synth; the draft does not mention it. Verify it still exists in src before adding.
- **Grain 24** (manual name): the draft says Grain only. Naming differs; check.
- **Samplers**: loops, sounds across the keyboard, layers and pressure; Grain takes sounds of your own. READINESS "Samplers".

### Drums
- **CHOKE groups**: pads with the same CHOKE number silence each other. Docs/USER_MANUAL.md, "Drums". Draft mentions choke only in passing.
- **Drop a file on a pad**: Docs/USER_MANUAL.md, "Drums".
- **Pressure for drum pads**: Wolf 16, Grain and drum pads listen to pressure; the other drum synths do not. Published README, "Aftertouch"; READINESS "Done" row 7.
- **Barnyard usage**: drag from the premade modules, connect Out, click steps while the song plays (one click loud, a second clears). Docs/USER_MANUAL.md, "The rack and the lab".

### Effects
- **MIDI effects (whole section missing)**: Ibex N01 (arpeggiator); Orion N02 (chords from single keys); Sheepdog N03 (keeps notes in a scale); Updraft N04 (transposes); Bear Paw N05 (shapes velocity); Tumble N06 (random pitch); Wishbone N07 (chance); Hourglass N08 (note length); Cuckoo N09 (echoes notes); Hailstorm N10 (rolls); Halo N11 (Euclidean beats); Flyway N12 (follows chords); MIDI Control; Zones. Docs/USER_MANUAL.md, section 9.
- **MIDI sequencers that move on their own**: Gravity Seq, Markov Seq, Memory Seq, Euclid Seq, Orbit Seq, Phase Seq, Cell Seq, Phrase Seq. The draft names two; Motion section lists all eight; CAPTURE TO CLIP keeps what they played. Docs/USER_MANUAL.md, section 9; published README, "Motion".
- **Effect order**: the sound passes from left to right; the dot switches an effect off; drag an effect onto a track, return, group or master. Docs/USER_MANUAL.md, section 10. Draft does not say order matters.
- **Airlock (D08, gate)**: Docs/USER_MANUAL.md, section 10 Dynamics. Not in the draft's dynamics list.
- **Flock M01 (chorus)**: Docs/USER_MANUAL.md, section 10 Modulation. Draft lists Murmuration, BBD chorus and others; Flock is missing.
- **Mercury M04 (phaser)** and **Vane M05 (pan and tremolo)**: manual names. Draft has Quicksilver (phaser) and Weathervane (pan and tremolo), so the names differ. Check the code.
- **Maple M06 (rotary speaker)**: draft has Maple Seed. Name differs; check.
- **Binary T02, Canyon T04, Temple R01, Basin R03, Glacier R05 (plate), Spring R06**: manual's delay and reverb names; the draft has Lost Valley, Sunken Temple, Great Basin. Check which names are current.
- **Doppler P01, Shell P04, Larynx P05, Philomel P11 (tuning), Chorale P12 (harmonies), Howler P10 (talk box)**: manual's pitch and voice names; the draft names Howler Monkey and Dawn Chorus. Check and align.
- **Cubes, bands, bits, memory**, **Three more echoes**, **Two choruses and two flangers**, **More compressors**, **Compressor, equalizer and what listens to the spectrum** (old README sections): these describe the effects the draft lists by name. Only the spectrum listener (Emerald) and the chorus/flanger distinction are missing detail.
- **DICE interface**: THROW, GRID, LASTS, STEPS, HURRY, GRIDS, SKIPS, BACKS, JUMPS, PLACES, SEED, Hold gate. Docs/USER_MANUAL.md, "DICE: stutter and repeat". Draft says five dice and SEED only.

### Motion
- **Make a moving sound** and **Keep a passage** (old README): how-to steps for the motion modules. Published README, "Make a moving sound" and "Keep a passage".

### Macros and presets

### The rack and modules
- **Module builder steps**: MAKE A MODULE, Click modules and JOIN, PANEL to choose front knobs and jacks, KEEP or SPLIT. Docs/USER_MANUAL.md, section 13. Draft has MAKE A MODULE (up to 48) only.
- **FOLD**: closes an open premade module. Docs/USER_MANUAL.md, section 13.
- **CV on controls limit**: each of the first 128 controls of a device takes a cable; later controls do not yet. Docs/READINESS.md, "Partial", "Cables to controls".
- **Eight-voice cable limit and pitch convention**: draft has both.

### Pure Data, Proteins and plug-ins
- **Pd inlets and outlets**: `adc~ 1 2` and `dac~ 1 2` are the device's audio; `adc~ 3 4` is the side chain; `adc~ 5` and up and `dac~ 3` and up are extra jacks under JACKS. Docs/PURE_DATA.md, "What a patch can use".
- **Pd MIDI inputs and outputs**: `notein`, `ctlin`, `bendin`, `touchin`, `polytouchin`; `noteout` and `makenote`; a patch with no `dac~` goes in front of the instrument. Docs/PURE_DATA.md.
- **Pd clock and transport**: `midirealtimein` (248 clock, 250 or 251 start, 252 stop); `receive playhead` with `bpm`, `playing`, `position`. Docs/PURE_DATA.md.
- **Pd settings naming**: label, receive or send name becomes the setting name; underscores become spaces; duplicates get numbers; a renamed control is a new setting. Docs/PURE_DATA.md.
- **Pd GUI objects**: hsl, vsl, nbx, tgl, bng, hradio, vradio, floatatom become settings. Docs/PURE_DATA.md.
- **Patch editor (own, in LAB)**: writes plain `.pd` text and keeps untouched lines; double-click to add a box; Tab takes the first suggestion; named-link Tab fill for r, s, throw~, catch~, delread~, tabread; drag from dot to dot for cords; drop a box on a cord; Option-drag cuts cords; J or JOIN; T or TIDY; search field frames matches. Docs/PURE_DATA.md, "The patch editor".
- **Live edits**: a new or removed cord changes the patch in the playing device without a break; other edits open the new patch beside the old one and change over between blocks. Docs/PURE_DATA.md, "Patching".
- **Moved boxes and abstractions**: moving a box does not touch the sound except for inlet, outlet and unnamed controls; an abstraction change applies to every box that uses it; a clone page shows the first copy. Docs/PURE_DATA.md.
- **Where a Pd patch lives**: a file-based device follows its file; the song keeps a copy of the patch and its abstractions and sounds, up to 48 MB; files a patch writes beside itself are gone when the song closes; IN PD gives a folder that stays. Docs/PURE_DATA.md, "Where a patch lives".
- **ALLOW scope**: exactly this patch and its copies, until Symbiosis closes. Draft says "until Symbiosis closes". Docs/PURE_DATA.md, "What is kept from a patch". Mostly covered.
- **Loop guard**: `until` and messages due at once are stopped when a block takes too long (10 ms at first, less on repeat); the sound may stutter once; a line under JACKS says so. Docs/PURE_DATA.md, "What is kept from a patch".
- **Pd memory**: while playing, a patch takes memory from a store filled outside the audio thread. Docs/PURE_DATA.md.
- **Pd quit messages**: `; pd quit` does nothing. Docs/PURE_DATA.md.
- **Pd externals in the build**: bob~, bonk~, choice, fiddle~, loop~, lrshift~, pique, sigmund~, complex-mod~, hilbert~, output~, rev1~ to rev3~ come with plain Pd. Docs/PURE_DATA.md, "What does not work". Draft says "no externals" only.
- **Pd platform limits**: Tablet, Windows, MPC and plug-ins have no Pd; DAWproject export leaves patches out; `fiddle~` instances can disturb each other's pitch. Docs/PURE_DATA.md, "What does not work".
- **Pd performance**: Sea Anemone with eight voices takes about 0.4 % of a core on an M3 Pro; a playing patch waited at most 0.2 ms while others were opened and closed. Docs/PURE_DATA.md, "For those who work on Symbiosis".
- **Pd test coverage**: all 379 patches shipped with Pd and 976 from open collections read and written back unchanged. Docs/PURE_DATA.md.
- **Pd upstream version**: official 0.57-1, unmodified, pinned in build.zig.zon. Draft mentions 0.57-1; the pin is a build detail.
- **Proteins: block names**: lowgate, ring, tubes, howl, logic, bridge, riff, steps. Docs/USER_MANUAL.md section 13 and src/protein; published README.
- **Proteins: SAVE location**: `Music/Symbiosis/Proteins`. Draft has SAVE; the location is missing.
- **Plug-in knobs and CV**: Knobs map up to 32 parameters; CV 1 and CV 2 move the first two; Side is the side chain. Published README, "The patch bay of a plug-in".
- **Plug-in scanning**: each CLAP and VST3 bundle is scanned in its own process; results are kept in `plugins.json`. Published README, "Plug-ins".
- **Plug-in snapshots**: four snapshots store and recall state and can morph between them. Docs/USER_MANUAL.md, section 14.
- **Symbiosis devices in other programs**: `zig build install-plugins -Doptimize=ReleaseFast` installs them. Draft has `zig build install-plugins`; the build command is there.
- **Akai MPC devices**: 73 effects and 24 instruments; CPU classes (3 % and more; 0.75 to 3 %; 0.25 to 0.75 %; under 0.25 %); an MPC has no vocoder because an effect has only one sound input; no CV jacks, side chains, presets or drum rack; effects get no notes. Docs/MPC.md, "Load", "What is left out".
- **MPC play pages**: 16 settings a page; LEVEL first; SHIFT shows three more on an MPC Sample; in-time echoes and LFOs follow tempo. Docs/MPC.md, "Play".

### Hardware, MIDI and audio interfaces
- **Aftertouch on the MIDI side**: channel and polyphonic aftertouch are recorded and sent; MIDI effects pass pressure on to every note they make. Published README, "Aftertouch". Draft has only "MPE" detail.
- **Ableton Link details**: SYNC START/STOP, BPM, TAP; Link for the song and DJ decks; Link and MIDI Clock are mutually exclusive as clock sources; MIDI Clock output stays available. Docs/DAW_FEATURE_COMPLETENESS.md item 15; Docs/READINESS.md roadmap row 5.
- **EXT leads**: the first device that ticks leads; if its clock breaks off, the song goes on at the same speed. Published README, "In time with other devices".
- **TAP**: sets tempo from the second tap; can be mapped to a key or pedal. Published README, "In time with other devices".
- **MIDI Control, SysEx templates**: text with blanks such as `F0 41 10 42 12 [ 40 00 04 {v} {sum} F7`; halves, half bytes, channels, colours, letters and two checksum kinds. Docs/CONTROL.md, "What is built".
- **MIDI Control limits**: SysEx in up to 32 KB; SysEx out at most 255 bytes a packet and 3,125 bytes a second (five-pin speed); packets at least 4 ms apart; echo quiet for 0.4 s while a control is turned. Docs/CONTROL.md, "What is built".
- **WHO IS IT**: asks a device for its identity from the monitor. Docs/CONTROL.md, "What is built".
- **Control surfaces monitor**: surfaces have model, lamps, pages, workshop and monitor. Docs/CONTROL.md, "What is built".
- **Control surface rules for a safe output**: Docs/CONTROL.md, "Rules for a safe output".
- **Map mode**: MIN and MAX; KNOB; ENDLESS; SWITCH or HOLD; PRESSURE on a key; TAKEOVER JUMP, PICK UP, SCALE. Published README, "Map mode"; the draft has MAP (⌘M) only.
- **Nearby**: up to eight controllers at a time; the NETWORK toggle; LEAD and FOLLOW; nothing on the network is encrypted; the firmware kit (`zig build control-kit`, `symbiosis_control.h`) and the frame protocol. Docs/NEARBY.md "Frames", "Firmware"; the draft has the build target.
- **Nearby trust**: Docs/NEARBY.md, "Trust".
- **Tablets (full)**: THIS TABLET page; up to four named computers; PERFORM, CONTROLS, MIXER pages; KEYS for ten fingers with slide and pressure; OCT and arrows choose the track; PLAYS TABLET; take over by cable or Wi-Fi with CONNECT; NETWORK on for USB; Trust on iPad and iPhone; Android USB debugging and adb, or USB tethering. Docs/TABLETS.md, "Play", "Take over a computer", "Over a USB cable".
- **Instruments outside the computer**: PROGRAM and BANK select sounds; pitch bend, mod wheel, pedals, aftertouch and MPE go along; export with WHAT: Live. Draft mentions most; PROGRAM and BANK missing. Docs/USER_MANUAL.md; published README.
- **CV In setup**: set INPUT, FULL V and ZERO mV on the CV In module; enable under AUDIO → CV → IN + TUNE. Draft has both; the module settings are missing. Docs/CV.md.
- **Hardware projects, FM-1 controls**: 1 or HOME (first four voice knobs), ENV and LFO, 2 to 5 (Controls banks A to D), 6 or FX (EQ gains and sends), TAB or SEL (encoders), MASTER, PRESETS, ALGORITHM (voice count), `[` and `]` and OCT ±2 (default range F3 to G5), ARP, EDIT, SEQ, Space, PLAY, REC, SLOT, OPEN, SAVE TONE, SAVE NOTES. Docs/HARDWARE_TOOLS.md, "Panel controls".
- **FM-1 Community workflow**: EXPORT SOURCE; Add source folder; Save version; Preview; Test host; Build web. Docs/HARDWARE_TOOLS.md, "Play a patch, then build it".
- **Tracker+ instrument pack**: `sym-pti pack Break.wav "1 Break.pti" --beats 16`; banks of up to 48 files; pattern guide. Docs/HARDWARE_TOOLS.md, "Take a sample to Tracker+".
- **Timing**: EXT, CLOCK, TAP; draft has these.

### Export, exchange and versions
- **Export folder**: `Music/Symbiosis/Exports`; files are never overwritten; names like `Song 01 Bass - Riff.wav`. Docs/USER_MANUAL.md, section 18; draft has the naming example in the Export section? Draft lacks the folder.
- **DAWproject import preview**: import shows what will transfer first; export previews conversion losses in both directions. Docs/DAWPROJECT.md, "What transfers"; Docs/DAW_FEATURE_COMPLETENESS.md item 17.
- **DAWproject: freeze first**: freeze a track before export if its sound must match. Published README and Docs/DAWPROJECT.md.
- **DAWproject plug-in state**: export can include plug-in state; import opens installed plug-ins with it. Docs/DAW_FEATURE_COMPLETENESS.md item 17.
- **DAWproject limits**: playback and plug-in recall in other DAWs not yet verified; Pd patches left out. Docs/READINESS.md "Partial"; Docs/PURE_DATA.md.
- **Versions colours and timing**: white automatic (five minutes after a change), Saved from saves, yellow named with KEEP. Draft has the names; the five-minute timing is in the published README and manual.
- **LOOK**: shows a version without losing the song. Docs/USER_MANUAL.md, section 17. Draft has RESTORE and KEEP only.
- **Crash save cadence**: the last state is written five seconds after a change and at most every 30 seconds; large songs less often. Published README, "After a sudden end".
- **Recovery of recordings**: a running recording comes back after a crash. Published README; READINESS "Recovery".
- **Keep a Version… (⌥⌘S)**: File menu item. src/app/menus.zig.
- **Save As… (⇧⌘S)**, **New (⌘N)**, **Open… (⌘O)**, **Save (⌘S)**: File menu items. src/app/menus.zig.
- **Wake All Plug-ins**: File menu item that wakes plug-ins after an open without them. src/app/menus.zig.
- **Find Missing Sounds…**: see Audio clips above.

### Command line
- **Command line limits**: none beyond the draft.

### Build and platforms (from the README's own layout)
- See the platform rows above. Additional gaps: `zig build control-kit` and `zig build fm1-kit` are in the manual; the draft has control-kit and fm1-core only. Docs/USER_MANUAL.md, sections 13 and 14; Docs/HARDWARE_TOOLS.md.

## 2. Menu and shortcut items not in the draft


File
- New, ⌘N
- Open…, ⌘O
- Save, ⌘S
- Save As…, ⇧⌘S
- Keep a Version…, ⌥⌘S (the draft gives ⌥⌘S to Versions; see the conflicts below)
- Collect Sounds (no key)
- Find Missing Sounds… (no key)
- Wake All Plug-ins (no key)

Edit
- Select All, ⌘A
- Split, ⌘E
- Loop This Part, ⌘L
- Search the Browser, ⌘F

Create
- Mark on the Timeline, ⇧⌘J
- Tempo on the Timeline, ⌥⌘J
- Write a Performance, ⌥⌘R
- Record Takes of a Sound, ⇧⌘E
- Flatten the Takes, ⌥⌘E
- Pin a Sound to the Grid, ⌘U
- Take Its Pins Away, ⇧⌘U
- Take Apart into Voice, Drums, Bass and Rest, ⌥⌘A
- Take Apart into Voice and Rest, ⌃⌘A
- Network for Watershed… (no key)
- Turn Track into Sound, ⌥⌘F (conflict: draft gives ⌥⌘F to freeze)

View
- Grid or Timeline, ⌘1 (not in draft; the draft says Tab)
- Clip or Devices, ⌘2 (not in draft)
- Automation, ⌘4 (not in draft)
- Resume Automation, ⇧⌘A (not in draft)
- Back to the Timeline, ⇧⌘B (not in draft)
- Next Segment of the Loop, ] (not in draft)
- Segment Before It, [ (not in draft)
- Browser, ⌥⌘B (not in draft)
- Lower Part, ⇧⌥⌘L (not in draft)
- Metronome, ⇧⌘K (draft gives C only)
- Full Screen, ⌃⌘F (not in draft)

Window
- Save Window Layout 1, 2, 3 (no keys; not in draft)
- Close, ⌘W (not in draft)
- Minimize and Zoom (standard macOS items; ⌘M is taken by MIDI Map, so check that Minimize has no shortcut)

Symbiosis (app menu)
- About Symbiosis (no key)
- Hide Symbiosis, ⌘H (not in draft)
- Hide Others, ⌥⌘H (not in draft)
- Show All (no key)
- Quit Symbiosis, ⌘Q (not in draft)


Shortcut conflicts to resolve before publishing
- Freeze: the draft says "⇧⌘F, ⌥⌘F: Freeze and unfreeze a track". The menu says ⇧⌘F is Freeze or Unfreeze and ⌥⌘F is Turn Track into Sound. The manual also says ⌥⌘F is "freeze or unfreeze, turn track into sound". Fix the draft row.
- Warp edit key: Docs/USER_MANUAL.md says ⇧Q opens Warp edit. The draft and the published README say ⇧Q previews timing edits in the piano roll. Check the code before writing either.
- Versions key: the draft says "⌘5, ⌥⌘S: Versions". The menu gives ⌘5 for Versions and ⌥⌘S for Keep a Version.
- Grid or timeline: the draft says Tab. The menu gives ⌘1 as well.
- Metronome: the draft says C. The menu gives ⇧⌘K, and the published README gives C or ⇧⌘K.
- Minimize: standard macOS ⌘M would clash with MIDI Map (⌘M). Confirm.

## 3. Thin sections

Counts are the number of missing points I found in each section of the draft (from section 1). A count of 0 means the section is complete relative to its docs.

| Draft section | Draft size (approx.) | Missing points | Notes |
| --- | --- | --- | --- |
| Build and platforms | 10 rows, 2 paragraphs | 9 | Hardware ZIPs, Linux and Windows player detail, handheld, tablet builds, full screen, 32-bit ARM to verify |
| The window and the grid | 4 tables, short bullets | 9 | Layout saving, divider, controls starter, lock rules, key gaps |
| Audio clips | missing entirely | 28 | Warp, slices, recording, takes, Watershed, Starling, Freeze, collect and find missing sounds, clip rates |
| Live | 6 bullets | 14 | Stage keys, stage lock and launch rules, backup mix, playlist, controls view, Look key |
| Composing | 7 subsections | 14 | Timeline keys, mark and tempo menu items, WRITE key, segments, automation keys, resume key |
| Recall | 2 paragraphs | 1 | Takes with ⇧R |
| Mixing | 5 subsections | 12 | Mixer inserts, reference measurements, track and rack limits, MIDI stacks, load monitoring, interface starter projects, drift, Scarlett map |
| Synths and instruments | 3 tables, 1 list | 13 | Aftertouch (5), bend and pedal (2), factory numbers, note count, name conflicts (Coral Reef 12, Grain 24, Nimbus) |
| Drums | 5 bullets | 4 | CHOKE, file drop on pad, drum pressure, Barnyard use |
| Effects | 1 large table, notes | 22 | MIDI effects section (14 items), Flock and Airlock missing, name conflicts (Mercury, Vane, Maple, delays, pitch and voice), DICE controls |
| Motion | 6 bullets | 2 | How-to steps |
| Macros and presets | 3 bullets | 1 | Chain and preset locations are present; this counts only the fuller macro rules |
| The rack and modules | table plus bullets | 4 | Module builder steps, FOLD, CV on the first 128 controls |
| Pure Data, Proteins and plug-ins | 3 subsections | 35 | Pd: 24 points (I/O, MIDI, clock, settings, editor, live edits, file location, loop guard, memory, externals, platform limits, performance). Proteins: 2. Plug-ins: 4. MPC: 5 |
| Hardware, MIDI and audio interfaces | 5 subsections, 1 table | 24 | MIDI Control and SysEx limits (4), map mode (5), Nearby (3), tablets (6), instruments outside (1), CV In settings (1), FM-1 panel (1), Tracker+ (1), DJ items (0), Ableton Link (2), timing (2) |
| Export, exchange and versions | 3 subsections, 1 table | 11 | Export folder, DAWproject preview and state, LOOK, crash cadence, File menu items |
| Command line, internals and limits | 3 tables, bullets | 4 | Limits: clip rates, MIDI time code (already in READINESS, not in the draft), load monitoring |

Overall: the draft is thin in Audio clips (missing entirely), Effects (MIDI effects missing), Pure Data, Synths (aftertouch), and Live (stage keys). Section 1 holds about 170 missing points and section 2 about 40 missing menu items; some points overlap between sections.

Conflicts to settle with the owner before the README is final:
- Track limit: the draft and the manual say 48 tracks, counting groups and returns. Docs/MIXING.md says 256. Check the code.
- Modulation list: the draft lists "Tall Grass and Jet Stream (chorus and flanger)" and also "Jetstream" as separate entries. The manual has "Jetstream M03" and "Jet Stream". Probably one device with two names; check the code.
- Phaser: the draft says Quicksilver; the manual says Mercury M04.
- Instrument names: the manual says Coral Reef 12 and Grain 24, with Nimbus; the draft says Coral Reef, Grain and no Nimbus.
- Limits: the draft says "No MIDI time code or machine control" only in passing. READINESS and the manual both state it as a limit. Keep it in the draft's limits.
