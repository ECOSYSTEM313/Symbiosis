# Symbiosis: the detailed guide

The long description of everything in Symbiosis, area by area, with pictures. For a short overview see the [README](../README.md); for how to work with the app, the [user manual](USER_MANUAL.md).

The full editor runs on macOS. Windows and Linux have project players. See the [developer release guide](RELEASE.md) for supported builds and verification.
The [performance roadmap](DAW_FEATURE_COMPLETENESS.md) puts the musician in control of timing, dynamics and arrangement. Optional, local stem separation is the only built-in use of AI in scope. The sequencers and modulation devices run musician-set rules and signal processing.

See [the feature proposals](FEATURE_PROPOSALS.md) for reviewed ideas for
the DAW's next production, arrangement, performance, and workflow features,
and [feature readiness](READINESS.md) for what is done, untried and missing.

## Build summary (all platforms)

Requires **Zig 0.17.1** (and Apple Command Line Tools on macOS). On the first macOS build, Zig fetches [Pure Data](#pure-data) and [MTS-ESP](#tuning), each at a fixed commit. Pass `-Dpd=false` or `-Dmts=false` to build without one of them.

| Target / Platform | Command | Output & Notes |
| --- | --- | --- |
| **macOS Full DAW** | `zig build -Doptimize=ReleaseSafe` | `zig-out/Symbiosis.app` — full editor, rack, GPU UI, plug-ins, CoreAudio/CoreMIDI, Watershed |
| **Run Directly (macOS)** | `zig build run` | Opens the window with the starter song (`-- help` lists CLI commands). Builds are ReleaseSafe unless `-Doptimize` says otherwise; a Debug build is too slow to play sound |
| **VST3, CLAP & AU Plug-ins** | `zig build plugins -Doptimize=ReleaseFast` | Builds the supported Symbiosis plug-ins. Run `zig build install-plugins` to install them locally |
| **Akai MPC Plug-ins** | `zig build mpc` | 73 effects and 24 instruments for standalone MPCs, and the effects for the MPC Sample ([guide](MPC.md)). Not tried on a real MPC yet |
| **Windows Player** | `zig build player -Dtarget=x86_64-windows -Doptimize=ReleaseFast` | `zig-out/bin/symbiosis-player.exe` — WASAPI playback (also supports `aarch64-windows`) |
| **Linux Desktop & Appliance** | `zig build player -Dtarget=x86_64-linux-gnu -Doptimize=ReleaseFast` | `zig-out/bin/symbiosis-player` — ALSA/JACK, live input, WAV recording, ALSA MIDI, touch/fb0 (use `aarch64-linux-gnu` for ARM64) |
| **ARM64 Linux Handhelds** | `zig build player -Dtarget=aarch64-linux-gnu -Doptimize=ReleaseSafe` | SDL2 + ALSA + gamepad performance player ([handheld guide](../hardware/handheld/README.md)) |
| **Tablets and phones** | `zig build tablet -Dtarget=aarch64-ios -Doptimize=ReleaseFast` | [iOS, Android and Mac Catalyst builds](TABLETS.md) |
| **Windows tablets** | `zig build tablet -Dtarget=x86_64-windows -Doptimize=ReleaseFast` | [Touchscreen controller and local instrument](TABLETS.md#windows-tablets). Use `aarch64-windows` for Arm64. |
| **Custom Hardware & Firmware** | `zig build pedal` · `zig build fm1-core` · `zig build control-kit -Dtarget=thumb-freestanding -Dcpu=cortex_m4` | Dragon X05 pedal object, FM-1 Pulsar 8 core/kit (`fm1-kit`), and wireless controller firmware |
| **Tests & Benchmarks** | `zig build test` · `zig build test-graph` · `zig build bench-graph -Doptimize=ReleaseSafe` | Full suite, offline graph/worker checks, and `bench-scheduler` / `bench-realtime` |

> **More platform guides:** [Windows & Linux setup](PLATFORMS.md) · [Real-time scheduling, pedals & mini-PC appliance](Realtime_Scheduling.md) (`zig build test-realtime test-pedal test-appliance`) · [Hardware tools & handhelds](HARDWARE_TOOLS.md).  
> It opens with a small song to play with. **File > New** gives you two empty MIDI tracks and two audio tracks.

![The desktop grid with eight tracks, a mixer, Drum Station and buttons for Touch Grid and Quick Mix](../src/app/assets/grid-desktop.png)

**New to Symbiosis?** Read the [user manual](USER_MANUAL.md). The [device reference](DEVICE_REFERENCE.md) lists every device with its jacks and settings.

## Feature overview

- **A grid and a timeline** with the same tracks: launch clips, lay them out by hand, or play the song in the grid and have it written down
- [**Set lists and stage view**](#set-lists-and-stage-view) for cueing a whole show by keyboard or pedal, with count-ins, lyrics and a backup mix
- [**Audio interface groups**](INTERFACES.md) for recording across multiple devices, saving input layouts and measuring timing differences
- [**Studio Consoles**](CONSOLES.md) for WING Rack remote mixing, USB patching and multitrack input setup on WING Rack and TASCAM Model 24
- [**Hardware tools**](HARDWARE_TOOLS.md) for the FM-1, Tracker+ sample instruments and patterns, and ARM64 Linux handhelds
- [**DJ decks**](#dj-decks) for two, four or six players, a searchable music library, custom effect chains and live remix capture
- [**Automatic warping**](#in-time-by-itself) of songs from files, which finds the kick, the snare and the first beat of the bar, also when the drummer speeds up. [**Slicing**](#slices) turns any audio clip into a drum rack with its notes
- [**MPE**](#mpe-and-per-note-expression) to record and edit pitch, pressure, timbre, slide and release separately for each note
- **MIDI tracks** with a built-in sequencer, a piano roll, MIDI effects including [MIDI Control](#midi-control), eight [programmable sequencers](#motion) and instruments
- [**Aftertouch**](#aftertouch) of the whole keyboard and of each key, for instruments, plug-ins, clips and mapped knobs
- [**Recall and timing**](#recall-and-timing) to keep notes or sound after playing them, without having pressed record, or copy the feel of one performance to another
- **MIDI devices** that play the tracks, turn any knob on the screen, follow the song or lead it
- [**Bluetooth, Ethernet and Wi-Fi**](#nearby) for MIDI instruments, own controllers and songs that run together on several computers
- [**Tablets and phones**](#tablets-and-phones) with an instrument of their own that take over the song on your computer, over a private network, with USB options for iOS and Android
- [**SynQ**](#synq) to keep the song and DJ decks in time with other players on the local network
- [**Synths outside**](#instruments-outside-the-computer) as instruments of a track: notes to one device and channel, and the sound back in time with the song
- **Grids and mixers** with built-in control surface profiles and a workshop to build your own
- **A tracker** for the same clips: rows and columns written with the keys, with chance, retriggers and a start point for the sampler on every note
- **A score** for the same clips: write on staves with the mouse or the keys, and take the notes to other programs and back as MusicXML or MIDI
- **Chords** for the whole song, by name, from the scale, out of a clip or proposed, with an effect that keeps any track in tune with them
- [**Tunings**](#tuning) for the whole song: temperaments, equal steps or Scala files, followed by the synths and by plug-ins with MTS-ESP
- **Lyrics** with syllables, meter and rhymes as you write, laid on the notes of a melody or given a new one, and in large letters on a stage while the song plays
- **An Xbox controller** writes and changes the notes of a clip, and goes through its loop bar by bar
- **Audio tracks** that follow the tempo, record from other tracks or from outside, and put the best parts of several takes together
- [**CV In**](#cv-in) and [**CV Out**](#cv-out) for modular instruments, with eight output buses and [automatic oscillator tuning](#oscillator-tuning)
- **Audio interfaces** with up to 64 inputs and outputs: each track records from the channel you choose, or plays straight to a pair of outputs
- [**Mixing**](#mixing) with four VCAs, three mix scenes, two headphone mixes and a control room
- [**Emerald**](#emerald-the-sound-analyser), a window with the spectra of up to eight tracks over each other. It says where two of them share the same range
- **Groups** of tracks with one fader, one mute and the same effects for all of them
- **Watershed**, which separates a recording into voice, drums, bass and the remaining instruments
- **Starling**, which hears the notes in a sound and writes them down, or plays an instrument with them while you sing
- **Automation** of every knob, fader, send and wheel, drawn with the mouse or recorded while you turn it
- **Over 100 audio effects**, return tracks, and 128 pads for 24 drum synths and Wolf 16 samplers
- [**Ion P8**](IonP8/README.md) gives each of eight voices four dual-oscillator cards. Try the [eight-note demo](IonP8/Ion%20P8.symbiosis) and open **CARDS** to edit their filters and envelopes.
- [**Wave 16**](Wave16/README.md) plays 16 voices with dual wavetable oscillators, four-way unison, spectral warping, two LFOs and an expandable editor.
- **MegaParsec** eight-slot hybrid synthesizer with six oscillator engines, Karplus-Strong & Modal Brigade resonators, 30 LFOs, 62 modulation routes, arpeggiator, `Excite` audio input and 6-node feedback bus
- **Plug-ins** as Audio Units, CLAP and VST3, with a patch bay that gives any of their settings, meters and extra sounds a jack in the rack, four snapshots to move between, and 241 Symbiosis instruments and effects available in other programs
- [**Pure Data**](#pure-data) patches as instruments, effects and note makers, with an editor for them, their sliders as knobs, saved inside the song
- **Macros** that turn many knobs at once, **zones** that split and layer instruments, and **presets** for every device
- **Export** of the song, of scenes and clips or of a live set as WAV, AIFF, FLAC or M4A, in one file or track by track
- [**DAWproject**](#dawproject-exchange) to move a song between DAWs, with a preview of which parts transfer
- **Earlier versions** of the song, kept while you work, to look at and to go back to
- **[Motion](#motion)** with drawn envelopes, particle physics, chaotic and evolving patterns, MIDI generators and Capture to Clip
- **A rack** of oscillators, filters and vintage circuits that you connect as you like
- [**Premade modules**](#premade-modules): several modules behind one panel of your choice, 17 to start with, and your own
- **Proteins**: devices that you build yourself in the lab, from blocks and cables or as text, while the song plays

## Visual Feature Showcase

### 1. Workspaces, Grid, Timeline & Live Performance

| | | |
| --- | --- | --- |
| ![Studio Grid](../src/app/assets/grid-desktop.png)<br>**Studio Grid** — Browser, clip launcher, mixer & device detail | ![Session View](../src/app/assets/session-view.png)<br>**Session View** — Full-window clip & scene performance grid | ![Clip Editor](../src/app/assets/clip-view.png)<br>**Clip Editor** — Focused MIDI & audio clip editing |
| ![Timeline](../src/app/assets/timeline.png)<br>**Linear Timeline** — Arrangement blocks, markers & loop ranges | ![Tempo Ramps](../src/app/assets/tempo-ramps.png)<br>**Tempo Ramps** — Gradual BPM curves & timeline pacing | ![Track Groups](../src/app/assets/groups.png)<br>**Track Groups** — Foldable bus groups with shared effects |
| ![Set List](../src/app/assets/set-list.png)<br>**Set List** — Running order, cues, count-ins & backup mix | ![Set Preflight](../src/app/assets/set-preflight.png)<br>**Show Preflight** — Hardware, audio & power readiness checks | ![Stage Display](../src/app/assets/stage-display.png)<br>**Stage Display** — Secondary-window cues & lyrics for live shows |
| ![Skins](../src/app/assets/skins.png)<br>**Skins** — 58 looks from Winter to Toxic, for the window, a track or a device | | |
| ![DJ Decks](../src/app/assets/dj.png)<br>**DJ Decks (A–F)** — 6 players, loops, crossfader & library | ![Global Finder](../src/app/assets/finder.png)<br>**Finder** — Instant search across tracks, devices & modules | ![Preferences](../src/app/assets/preferences.png)<br>**Settings** — Audio, MIDI, DJ Music, Plug-ins & Drum folders |

### 2. Mixing, Console EQ, Mastering & Audio I/O

| | | |
| --- | --- | --- |
| ![Mix Tab](../src/app/assets/mix.png)<br>**MIX Tab** — Trim, width, sends, 4 VCAs, A/B/C scenes & LUFS | ![Mixer Window](../src/app/assets/mixer-window.png)<br>**Mixer Window** — Dedicated console view with preamps & EQs | ![Channel EQs](../src/app/assets/channel-eqs.png)<br>**Channel EQs** — Selectable analog-inspired desk equalizers |
| ![Mastering Chain](../src/app/assets/studio.png)<br>**Studio Master** — Console summing, tape machine & loudness | ![Audio Tab](../src/app/assets/audio.png)<br>**Audio Interfaces** — Up to 64 I/O channels & direct outs | ![Interface Sources](../src/app/assets/interface-sources.png)<br>**Interface Groups** — Multi-device recording input layouts |
| ![Interface Alignment](../src/app/assets/interface-alignment.png)<br>**Input Alignment** — Inter-device timing & latency measurement | ![WING Console](../src/app/assets/console-wing.png)<br>**Studio Consoles** — WING Rack remote mixing & fader control | ![Console Patch](../src/app/assets/console-patch.png)<br>**Console Patching** — USB multitrack routing for WING & Model 24 |
| ![Hardware Mixer](../src/app/assets/hardware-mixer.png)<br>**Hardware Mixer** — External mixer integration | ![Hardware Stack](../src/app/assets/hardware-stack.png)<br>**Hardware Stack** — Paired hardware signal chain & routing | ![Emerald](../src/app/assets/emerald.png)<br>**Emerald** — Spectra of several tracks, spectrogram, wave & stereo image |

### 3. Composition, MIDI, Sequencing, Notation & Lyrics

| | | |
| --- | --- | --- |
| ![Chrono Sequencer](../src/app/assets/chrono.png)<br>**Chrono Sequencer** — Deterministic multi-lane pattern generator | ![Chrono Players](../src/app/assets/chrono-players.png)<br>**Chrono Players** — Musical roles & accompaniment engines | ![Chrono Tracks](../src/app/assets/chrono-tracks.png)<br>**Chrono Tracks** — Multi-track generative arrangement |
| ![Chord Pads](../src/app/assets/chord-pads.png)<br>**Chord Pads** — Stored voicings alongside the piano roll | ![Chords View](../src/app/assets/chords.png)<br>**Song Chords** — Progression builder & harmonic suggestions | ![Chord Sheet](../src/app/assets/chord-sheet.png)<br>**Chord Sheet** — Song-wide harmonic chart |
| ![Segments & Gamepad](../src/app/assets/segments.png)<br>**Segments & Controller** — Bar-by-bar loop editing & Xbox cursor | ![Tracker](../src/app/assets/tracker.png)<br>**Tracker** — Step-based note, chance, retrig & sample offset grid | ![Score](../src/app/assets/score.png)<br>**Score Engraving** — Two-staff notation with MusicXML I/O |
| ![Lyrics](../src/app/assets/lyrics.png)<br>**Lyrics** — Local phonetic syllable, meter & rhyme studio | ![Automation](../src/app/assets/automation.png)<br>**Automation** — Clip & timeline lanes for every knob & wheel | ![Recall Audio](../src/app/assets/recall-audio.png)<br>**Recall** — Retrospective audio & MIDI capture after playing |

### 4. Audio Editing, Takes, Stem Separation & Audio-to-MIDI

| | | |
| --- | --- | --- |
| ![Audio Takes](../src/app/assets/takes.png)<br>**Take Comping** — Multi-take lanes, section splits & fades | ![Watershed Stems](../src/app/assets/apart.png)<br>**Watershed** — Local Core ML separation into 4 stem tracks | ![Starling](../src/app/assets/starling.png)<br>**Starling** — Offline & live audio-to-MIDI note extraction |
| ![North P07](../src/app/assets/tuner.png)<br>**North P07** — High-precision pitch & cent tracking | ![Project Versions](../src/app/assets/versions.png)<br>**Versions** — Timed & named snapshots with live diffing | ![Undo Steps](../src/app/assets/steps.png)<br>**Undo History** — Visual step-by-step history browser |

### 5. Instruments, Drum Racks & Analog Circuits

| | | |
| --- | --- | --- |
| ![Vela 08](../src/app/assets/vela-08.png)<br>**Vela 08** — Circuit-modeled analog monosynth | ![Coral Reef](../src/app/assets/reef.png)<br>**Coral Reef** — Full 61-key divide-down polyphonic synth | ![Celestial](../src/app/assets/celestial.png)<br>**Celestial** — 12-track classic analog circuit collection |
| ![Cabinets](../src/app/assets/cabinets.png)<br>**Cabinets** — Modular vintage voice-card instrument rigs | ![Drum Station](../src/app/assets/canyon.png)<br>**Drum Station** — Synthesized & sampled drum pad grid | ![Drum Station Rack](../src/app/assets/canyon-rack.png)<br>**Drum Station Devices** — Per-pad synthesis & mixer chain |
| ![Drum Station](DrumStation.png)<br>**Drum Station** — 128-pad drum & pitched percussion matrix | ![Drum Station Rack](../src/app/assets/canyon48-rack.png)<br>**Pad Strip** — Dust/Pulsar drum synths & transient shaping | ![Drum Station Controls](../src/app/assets/canyon48-controls.png)<br>**Pad Controls** — Macro & performance pad controls |
| ![Drum Station Steps](../src/app/assets/canyon48-steps.png)<br>**Pad Steps** — Integrated step sequencing for drum kits | ![FM-1](../src/app/assets/fm1.png)<br>**FM-1 Pocket** — Hardware-paired FM synthesizer engine | ![FM-1 Panel](../src/app/assets/fm1-panel.png)<br>**FM-1 Panel** — Companion performance surface for FM-1 |
| ![FM-1 Studio](../src/app/assets/fm1-studio.png)<br>**FM-1 Studio** — Multi-track FM-1 hardware + DAW starter | ![Zones](../src/app/assets/zones.png)<br>**Zones** — Keyboard splits & multi-instrument layering | |

### 6. Modular Rack, Motion, Plug-ins & Protein Lab

| | | |
| --- | --- | --- |
| ![Modular Rack](../src/app/assets/rack.png)<br>**The Rack** — Freeform audio, CV & note cable patching | ![CV Cables](../src/app/assets/cv-cables.png)<br>**Parameter CV** — Bipolar depth & muted rack cables | ![Wavetable & Granular](../src/app/assets/waves.png)<br>**Wavetable & Granular** — Custom sample tables & grain clouds |
| ![West Coast](../src/app/assets/west.png)<br>**West Coast Modules** — Complex oscs, folders & low-pass gates | ![Driftwood](../src/app/assets/driftwood.png)<br>**Driftwood** — Modal & physical bar/string resonators | ![Physical Models](../src/app/assets/played.png)<br>**Bowed & Blown** — Gossamer, Bulrush, Membrane P2, Cymbal Gong P1 & Shaker P1 |
| [![Glowworm](EffectPanels/preamp-three-stage.png)](EffectPanels.md#preamp)<br>**Glowworm** — Thirteen preamp circuits | ![Clocks & Routers](../src/app/assets/works.png)<br>**Clock & Logic** — Orb Weaver, Cicada, Stepping Stones & rivers | ![Modular Wilds](../src/app/assets/wilds.png)<br>**Modular Wilds** — Beehive, Dragonfly, Centipede & Crossroads |
| ![Modular Marsh](../src/app/assets/marsh.png)<br>**Modular Marsh** — Burst C01, Walker C02, Quad LFO C03 & Tied VCF F05 | ![Four Winds Vector](../src/app/assets/vector.png)<br>**Four Winds** — 2D vector synthesis & voice path mixer | ![Motion](../src/app/assets/motion.png)<br>**Motion** — Physics, chaos, gravity sequencers & Mod Matrix |
| ![Macros](../src/app/assets/macros.png)<br>**Macros** — Multi-target parameter reins & scaling | ![Plug-in Patch Bay](../src/app/assets/patchbay.png)<br>**Plug-in Patch Bay** — Expose AU/CLAP/VST3 params & meters as jacks | ![Guest Plug-in](../src/app/assets/guest.png)<br>**Exported Plug-ins** — 185 Symbiosis devices as VST3/CLAP/AU |
| ![Protein Lab](../src/app/assets/lab.png)<br>**Protein Lab** — Live-compiled block & text DSP devices | ![Gemstones](../src/app/assets/gems.png)<br>**Gemstones** — Scanned, stochastic, waveset, binaural & spectral devices | ![Filters](../src/app/assets/filters.png)<br>**Faceplates** — Odd filters, echoes and contours as tall panels |
| ![New voices](../src/app/assets/new-voices.png)<br>**New voices** — Chaos, choir and early oscillators | ![Scope and helpers](../src/app/assets/bench.png)<br>**Scope C04 & friends** — A scope, a coin gate, a voltage recorder and a clock follower | ![Polysynths](../src/app/assets/polys.png)<br>**Eight polysynths** — Patches of rack modules that you can rewire |
| ![Drum modules](../src/app/assets/drums.png)<br>**Drum modules** — Circuits in housings, and a step grid | ![Patch editor](../src/app/assets/patch-editor.png)<br>**Patch editor** — Pure Data patches, edited in the app | ![Akai MPC](../src/app/assets/mpc-page.png)<br>**Akai MPC** — A page of one of the devices built for MPCs |

### 7. Audio Effects — Reverbs, Delays, Amps, Dynamics & Spectral

| | | |
| --- | --- | --- |
| [![Reverbs](EffectPanels/vesper80.png)](EffectPanels.md#reverbs)<br>**Reverbs** — Vesper R12, Rev, Basin R03 and the room models | [![Delays and pitch](EffectPanels/echo_canyon.png)](EffectPanels.md#delays)<br>**Echoes** — Canyon T04 multi-head, Cricket & Mimic T06 | ![Amps & Pedals](../src/app/assets/drive.png)<br>**Drive & Cabs** — Pedals X06, Tube Amp X07 & Cabinet X08 |
| ![Twin Amps](../src/app/assets/twin-amps.png)<br>**Twin Amps** — Buttes X18 stereo stacks & Whales X19 bass amps | [![Vintage D02](EffectPanels/vintage_comp.png)](EffectPanels.md#vintage_comp)<br>**Vintage D02** — Five compressor models | [![Multiband and sidechain](../src/app/assets/presses.png)](EffectPanels.md#bands-and-detection)<br>**Presses** — 5-Band D04, Ducker D07, Dual Comp D03 & Spectral D05 |
| ![Modulation & Glitch](../src/app/assets/oxbow.png)<br>**Motion & Glitch** — Steps M07, Freeze R09 & Bender T09 | ![Spectral & Filters](../src/app/assets/cube.png)<br>**Spectral** — Cube E16 3D filter, Bands E17, Bit Logic X11 & Scramble T08 | ![Voices](../src/app/assets/voices.png)<br>**Voices** — Talk box, tuning, harmony, vocoder & voice care |

### 8. Control Surfaces, Sync, CV, Tablets, Linux & Handhelds

| | | |
| --- | --- | --- |
| ![Controls Page](../src/app/assets/controls.png)<br>**Controls View** — Four banks of eight custom performance controls | ![Controls Bubble](../src/app/assets/controls-bubble.png)<br>**Floating Controls** — Always-on-top compact macro bubble | ![Controls Mixer](../src/app/assets/controls-mixer.png)<br>**Touch Mixer** — Banked 8-track touch & controller mixer |
| ![Controls Steps](../src/app/assets/controls-steps.png)<br>**Touch Steps** — 16-step live clip editor | ![Surface Workshop](../src/app/assets/surfaces.png)<br>**Surface Workshop** — Visual Launchpad & MIDI surface editor | ![MIDI Control](../src/app/assets/midi-control.png)<br>**MIDI Control** — Outgoing CC, 14-bit, NRPN & SysEx templates |
| ![MIDI Learn](../src/app/assets/midi-learn.png)<br>**MIDI Discovery** — Automatic hardware controller mapping | ![MIDI Studio](../src/app/assets/midi-studio.png)<br>**MIDI Studio** — Multi-port MIDI routing & clock offsets | ![Hardware Synth](../src/app/assets/hardware-synth.png)<br>**Hardware Synth** — External MIDI instrument with latency compensation |
| ![Nearby Wireless](../src/app/assets/nearby.png)<br>**Nearby** — Bluetooth, Ethernet & Wi-Fi MIDI/sync discovery | ![CV Out](../src/app/assets/cv-out.png)<br>**CV Out** — Safe 8-bus DC-coupled Eurorack voltage output | |
| ![CV In](../src/app/assets/cv-in.png)<br>**CV In** — Gate, pitch & envelope input from modular rigs | ![CV Tuning](../src/app/assets/cv-tune.png)<br>**Oscillator Tuning** — Automated 1 V/oct hardware calibration | ![Tablet Control](../src/app/assets/tablet-control.png)<br>**Tablet Control** — Remote session control over Wi-Fi/USB |
| ![Tablet Keys](../src/app/assets/tablet-keys.png)<br>**Tablet Keys** — Expressive touch keyboard instrument | ![Linux Perform](../src/app/assets/linux-panel.png)<br>**Linux Player (Perform)** — Framebuffer/touch appliance screen | ![Linux Controls](../src/app/assets/linux-controls.png)<br>**Linux Player (Controls)** — Hardware & touch control banks |
| ![Linux Mixer](../src/app/assets/linux-mixer.png)<br>**Linux Player (Mixer)** — Banked 8-track live mixer on Linux | ![Linux Steps](../src/app/assets/linux-steps.png)<br>**Linux Player (Steps)** — Live step sequencer on Linux | ![Handheld Player](../hardware/handheld/screenshot.png)<br>**ARM64 Handheld** — SDL2/PortMaster pocket performance player |

## Settings

**Audio → Latency** shows where each route waits. Select a dedicated master feed and choose Live to remove its final wait. This advances all audio on that feed. [Read the monitoring guide](../CL1/Guides/PDC.md).

Click [**LOAD**](Load.md) next to **SETTINGS** to inspect processing time per track and device.

Press **⌘,** or choose **Symbiosis > Settings…**. You can also click **SETTINGS** at the bottom of the window. **Done** or **Esc** returns to the workspace you were using. Unlock the view first if the performance lock is on.

![Preferences showing simulated audio devices, track outputs and the six settings pages](../src/app/assets/preferences.png)

| Page | What to set up |
| --- | --- |
| [Audio](#audio-interfaces) | Pick an input and output by name or follow the macOS defaults. Set the buffer, sample rate, main and cue outputs, recording channels and CV connections. |
| [MIDI](#midi-devices) | Choose what each port plays, controls or syncs. Set timing offsets, takeover and controller surfaces. **RESCAN MIDI** checks for newly connected devices. |
| [DJ Music](#prepare-a-set) | Add collection folders, including subfolders, and **RESCAN** after adding music. |
| [Plug-ins](#plug-ins) | Add trusted folders containing VST3 or CLAP bundles. **RESCAN** also retries plug-ins that previously failed to open. |
| [Drum Station](#drum-station) | Add kit and sample folders to **Drum samples** in the browser. Use **REFRESH** after changing files on disk. |
| [Look](#skins) | Choose a skin for the window, a track or a device, change its colors and parts, and keep skins of your own. |

On any folder page, use **+ ADD FOLDERS** or drop folders from Finder. Each list holds up to 64 folders. Symbiosis checks saved locations in the background when you open a page. You can switch pages or close Settings while a drive says **CHECKING**. **FINDER** opens a connected folder. **REMOVE** takes a folder off the list without deleting any files. Disconnected drives stay listed. Reconnect the drive and rescan or refresh.

Changes apply immediately. Symbiosis stores these lists in `~/Library/Application Support/Symbiosis/folders.json` alongside `audio.json` and `midi.json`. The lists are shared across songs on this Mac. A project cannot add a plug-in search folder.

### Larger text and VoiceOver

**Larger Text**, in the menu or found with **⌘P**, draws everything a quarter larger, then half as large again, then as usual, as far as the window has room for the pages. The choice is kept.

With **VoiceOver** on, Symbiosis says what appears in the status line, and the track or device, name and value of the control under the pointer or being turned. The window is one picture to the system, so VoiceOver cannot walk through the controls by itself.

### Skins

A skin sets the colors of everything, and which knobs, faders and meters go with them. Open **Settings > LOOK**, press **⌥⌘K**, or type the name of a skin into [**⌘P**](#finding-a-command).

![Six skins on the same song: Tropical, Winter, Sorbet, Polar Night, Daylight and Volcano](../src/app/assets/skins.png)

| Group | Skins |
| --- | --- |
| Studio | Symbiosis, Walnut, Blue Steel, Neon, Rack Grey |
| Dark | Midnight, Graphite, Evergreen, Ember, Amber Glow, Ink, Oxblood, Indigo, Slate, Espresso |
| Light | Daylight, Paper, Silver, Chalk, Blueprint, Newsprint |
| Pastel | Sorbet, Lavender, Mint, Cotton Candy, Dusk, Peach, Seafoam |
| Seasons | Winter, Polar Night, Cherry Blossom, Midsummer, Maple, Pumpkin, Autumn Fog |
| Places | Tropical, Lagoon Beach, Deep Sea, Desert, Aurora, Volcano, Glacier, Jungle |
| High contrast | Clear Dark, Clear Light |
| Neon | Ultraviolet, Cyan Grid, Hot Pink, Toxic, Laser, Night Drive, Holo |
| Machines | Valve Radio, Silver Face, Broadcast, Foundry, Bench, Arcade, Field Radio, Hammer Grey, Night Watch |

- **Click a skin to wear it.** Symbiosis remembers it for the next start. Stage Display, Touch Grid and Quick Mix keep their dark backgrounds. Drawings of real hardware keep their own colors.
- **Change the parts.** **60s** to **SIGNALS** put a whole set of parts together. The arrows under **KNOBS**, **FADERS**, **METERS**, **CLIPS** and **EDGES** mix sets. There are 24 knobs, 21 faders, 14 meters, 9 faces for session clips and 6 outlines. The mixer window has the first six sets in its header.
- **Make your own.** Click one of the 19 colors and drag **HUE**, **COLOR** and **LIGHT**, or type six digits. A built-in skin stays as it is: you get a copy that is yours and can rename it. The line at the bottom says how well the weakest color can be read.
- **Give a skin to a track or a device.** Click **SKIN** in its presets, or choose it behind **FOR** on the page. The rest of the window keeps its look. Undo and the versions know about it, and the song takes your own skins along to other computers.
- **Dress a device from the lab.** **SKIN** in the [lab](#the-lab) and in the Pure Data editor does the same. **SAVE** writes a line such as `# skin Tropical` into the text of a Protein, so the skin travels with the device.

Your skins are small text files in `Music/Symbiosis/Skins`. **SHOW FILES** opens the folder. Drop a `.skin.json` file on the window to take in one that somebody sent you. [Skins and their files](VINTAGE_GUI_SYSTEM.md) describes the format.

## The window

| Part | What is there |
| --- | --- |
| Browser, left | [Mappings by manufacturer](#hardware-mappings), instruments, drums, drum samples, MIDI effects, audio effects, modules, plug-ins, your sounds and your songs |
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
- Beside a name, the browser says what it is. The search knows that and the usual words too, so `compressor` finds Boa and `drum rack` finds Drum Station.

### Views and performance lock

Look at the top right of the main window. **SESSION**, **CLIP EDITOR**, **TOUCH GRID** and **QUICK MIX** stay together. On narrower screens they move to a second row beneath **GRID**, **TIMELINE**, **RACK** and **LAB**. The song and live decks keep playing as you switch.

| Button | Shortcut | Layout |
| --- | --- | --- |
| [**SESSION**](../src/app/assets/session-view.png) | ⌥⌘2 | Fill the main window with the clip grid, mixer and scene launchers. This hides the browser and lower editor, even if the editor was maximized. |
| [**CLIP EDITOR**](../src/app/assets/clip-view.png) | ⌥⌘1 | Expand the selected Grid clip or Timeline block. The first pair of arrows changes tracks. The second pair moves between scenes or blocks. Grid clips have launch, stop and scene buttons. |
| [**TOUCH GRID**](#touch-grid-and-quick-mix) | ⌃⌘G | Open a separate window of illuminated clip and scene pads. |
| [**QUICK MIX**](#touch-grid-and-quick-mix) | ⌃⌘M | Open a separate mixer with narrow strips, vertical send sliders and volume faders. |
| [**DJ**](../src/app/assets/dj.png) | ⌥⌘3 | Show the [decks and library](#dj-decks). |
| [**STUDIO**](../src/app/assets/grid-desktop.png) | ⌥⌘4 | Return to the previous page with its browser and detail panel settings. |
| [**CONTROLS**](Controls.md) | ⌥⌘8 | Build four banks of eight controls, play macros, mix tracks and edit steps. |
| **LOCK** | ⌥⌘L | Hold the current view for a performance. Click the yellow **LOCKED** button or use the shortcut again to change views. |

**View → Session View** and **View → Clip Editor** select the same layouts as their header buttons. The **CLIP** tab below the grid edits the same selection in the lower panel. Use **SESSION** to bring the whole grid back or **STUDIO** to restore your previous workspace.

Lock blocks page changes from the header, shortcuts, controller navigation and dragging over a page. It also blocks browser and detail toggles. You can still edit the project, launch clips, play instruments, operate the mixer and control the decks. The lock belongs to the window and starts off when the app opens.

**Resize the editor** by dragging the divider above its tabs, including in the expanded Clip Editor. Double-click the divider to switch between **MAX** and **SPLIT**. **MIN** leaves the smallest usable editor, **SPLIT** restores the height you chose for that tab, and **MAX** gives the editor the available space. The window remembers each tab's height as you work. The arrow at the far right closes the panel or returns from Clip Editor to Studio. **LOCK** protects the divider and size buttons too.

### Custom controls and macros

Open the [Controls starter project](Controls.symbiosis) and press **⌥⌘8**. Choose a slot in **MY BANKS**, then tap a device parameter or press **LEARN** to pick a knob in the rack. **+ MACRO BANK** fills an empty bank with eight macros. Use **+ LINK MACRO** to move several parameters with one gesture.

**PIN TO GRID** puts a [movable bank over Grid and Session](../src/app/assets/controls-bubble.png). Lock the view to protect its position and assignments while you play. **MIXER** and **STEPS** remain available inside Controls. The [performance guide](Controls.md) covers editing, MIDI mapping and using the same banks on a Linux touchscreen.

### Windows and multiple displays

Open **Window** in the macOS menu bar. The project windows share playback, recording and the same session. You can use them on one screen or move them to separate displays.

| Window | Shortcut | What you can do |
| --- | --- | --- |
| [**Touch Grid**](#touch-grid-and-quick-mix) | ⌃⌘G | Launch clips and scenes from a bank of illuminated pads. |
| [**Quick Mix**](#touch-grid-and-quick-mix) | ⌃⌘M | Mix on narrow channel strips with the master always in reach. |
| [**Mixer Window**](#mixer-window) | ⌥⌘5 | Open the large faders, channel EQs, preamps, sends and inserts alongside your clip or arrangement. **Space** starts or stops playback. |
| [**Emerald**](#emerald-the-sound-analyser) | ⌥⌘Y | See the spectra of your tracks, what the last seconds sounded like, the wave and the stereo image. **Space** starts or stops playback. |
| [**Stage Display**](../src/app/assets/stage-display.png) | ⌥⌘6 | Give performers a read-only display with timed lyrics, tempo, bar and beat, key and [set-list cues](STAGE.md). It opens on the next screen the first time, if one is connected. |
| **Main Window** | ⌥⌘7 | Return to the project. Grid, Timeline, Rack, Lab, Clip Editor, Session, DJ, Studio and Controls remain here. |
| [**FM-1 Studio**](HARDWARE_TOOLS.md) | ⌥⌘9 | Play an instrument, switch encoder banks, compare patches and export a board project. |
| [**Studio Consoles**](CONSOLES.md) | ⌥⌘I | Check USB inputs, create recording tracks and control a WING Rack from a separate window. |

- **Move to Next Display** moves the active Symbiosis window. To move a single isolated plug-in editor, drag its title bar to the other screen. **Bring All Windows Back** gathers the project windows and open plug-in editors on the primary screen. If a screen disconnects, Symbiosis checks whether you can still reach each window's title bar.
- Choose **Save Window Layout 1**, **2** or **3** to remember the sizes and positions of the project windows and which ones are open. Recall them with **⌃⌘1**, **⌃⌘2** or **⌃⌘3**. Layouts stay on this Mac. Plug-in editors remember their own positions separately. Leave full screen before saving or recalling a layout.
- **⌥⌘L** locks or unlocks the active project window. A lock prevents closing that window and recalling a layout. Lock the **Main Window** to block New, Open and DAWproject imports, including Finder drops. Mixing, playback and saving stay live. **⌘W** closes an unlocked window. Closing the main window exits Symbiosis. **⇧⌥⌘L** toggles the lower part of the main window.
- When **Set List** is open, **Space** in the Mixer launches the prepared section or stops playback. The count-in, ending and external clock rules are the same as in the main window. Stage Display shows queued repeats and follows later sections during **CONTINUE**.
- Standard Edit commands go to the focused window. A plug-in text field can accept **Cut**, **Copy** or **Paste** without changing a clip in the background.

### Touch Grid and Quick Mix

Click **TOUCH GRID** (⌃⌘G) for the monome-style launcher or **QUICK MIX** (⌃⌘M) for the compact mixer. Both buttons are beside **CLIP EDITOR** in the [main header](../src/app/assets/grid-desktop.png). You can also use **Window → Touch Grid** and **Window → Quick Mix**. The two large buttons at the top of either window bring the other view forward while keeping both open. Use **−** and **+** to choose among five sizes in each window. **Launch** changes the shared launch timing.

For two displays, put the launcher on one and the mixer on the other with **Window > Move to Next Display**. Choose **Window > Save Window Layout 1** and use **⌃⌘1** to recall the arrangement. On macOS, use a touch driver that sends mouse clicks and drags. The windows follow one pointer at a time.

![Touch Grid with sixteen tracks, ten scenes, textured pads and separate Row and Page arrows](../src/app/assets/touch-grid.png)

- Tap and release a pad to launch. Swipe across the pads to scroll without firing a clip. Bright pads show playback progress, amber means queued and red indicates recording.
- Tap **Row** up or down to move one scene. **Page** up or down moves by the number of visible scenes. The last page stops at scene 16. Use **−** or **+** to change pad size. The default bank fits 16 tracks and 10 scenes at 1240 × 790.
- Tap a numbered scene to launch its row. Unused rows stay dim. **■** stops a track and **■ ALL** stops all clips. An empty slot stops that track unless it is armed. A red dot in an empty slot starts recording when tapped.
- Turn **Select** on to open clips silently in the editor. **Locate** brings the selected slot back into view. Turn **Select** off to resume launching.

![Quick Mix with pairs of vertical send sliders, long volume faders and page buttons beside the track bar](../src/app/assets/quick-mix.png)

- The four square buttons around **Pan** switch the strip between **A–D**, **E–H**, **I–L** and **M–P**. Each strip remembers its bank while you page through the session. On smaller screens use **Rows** to find Pan. Choosing a bank brings its sends into view.
- Drag vertically on either half of a send row to adjust the corresponding send. The two cue feeds work the same way. Touch a control to see its value and double-tap to reset it. A hollow dot means the send has no return yet.
- Drag the track bar at the bottom to move through a long set, tap the bar to jump, or use **‹ Page** and **Page ›** to move by the number of visible strips. The range on the bar follows you. When all tracks fit, paging is disabled.
- Swipe sideways across the strips to scroll. Tap a heading to select the track. On a short screen, swipe vertically on a heading or use the **Rows** arrows to reach pan, width, trim and the cue feeds. Volume, mute, solo and the master stay in place.

**Sharing projects with older builds**

Using sends or returns E–P, or capturing a new mix memory that stores them, saves the song in format 32. Keep a copy of the original if you also use an older build. Switching banks alone leaves the project format unchanged.

### Clips and tracks

The stock desktop grid uses [**Outline**](../src/app/assets/grid-desktop.png), with illuminated lettering and a dark center. In **Clip Style** below the Add Track buttons, choose [**Matte**](../src/app/assets/grid-matte.png) for the original filled clips. You can also change the face in **Settings > Look > Clips**. The choice stays on this Mac. Touch Grid keeps its own hardware pads in either style.

- **▶** on a clip launches it on the next bar, **▶** in the Master column launches a whole row, and **■** ends a track.
- Double-click an empty place for a new clip. Drag a clip to move it, and hold **Option** to copy it.
- The arrows walk through the grid. Double-click the head of a track to see its modules in the rack.
- In the mixer, the number switches a track off, **S** plays it alone, **A** to **P** send it to the returns, and the dot of an effect switches the effect off. Double-click a knob or a fader for its initial value. **Shift** makes them ten times finer. **READ** is about [automation](#automation).
- There are up to 256 tracks, groups and returns included, with 16 clips each.

### When a clip starts

A launched clip waits for its turn. **LAUNCH** at the bottom of the window says for how long, for all clips: at once (**OFF**), at the next **1/16**, **1/8**, **1/4**, **1/2**, bar (the usual choice), or group of **2**, **4** or **8** bars. Click it to step through them. A clip can have its own time: the button beside **THEN** above the open clip says **LAUNCH** while it follows the song, and **AT** and the time once it has one. A recording and a row that brings its own tempo always begin with a bar.

### Linked clips

**Duplicate as Linked Clip**, in the Edit menu or found with **⌘P**, copies a clip of the grid into the place below so that the two stay the same: what you change in one, its notes or its sound and its name, changes in the others. Each keeps its own launch time and what comes after it. A **=** in the grid marks them. **Unlink Clip** sets one free. Blocks on the Timeline are not linked.

### What comes after a clip

![The buttons above a clip that plays twice and then goes to the next one, or falls silent one time in four](../src/app/assets/then.png)

A clip of the grid repeats until you launch something else, unless you say what comes **THEN**. Click that button above the clip. It shows with the clip as it first opens, not in the piano roll, the tracker, the score or the automation, and needs a window at least 1100 wide.

- **AFTER 2×** is how often it plays first: 1, 2, 3, 4, 8 or 16 times. One more click turns it off.
- The button beside it says what happens: **AGAIN**, **STOP**, **NEXT**, **PREVIOUS**, **FIRST**, **LAST**, **ANY** or **OTHER**. Those that name a place go by the clips that stand in one piece in the column, so an empty place ends the piece.
- The percentage is the chance that a second choice is taken instead.
- The next clip begins with a bar, and **WRITE** puts it on the Timeline like any other launch. Chance falls the same way when you start the song again and do the same.

A clip with such a choice has an arrow at its right. The change is made by the window, half a bar ahead, so if the window hangs for longer it comes a bar later. Exporting a clip or a row plays that clip only.

### Row keys, tempo and Chrono

Click **ROW** beside the launch arrow in the Master column. When a row has a tempo, the same button shows its BPM. In Clip, use **ROW / CHRONO** or the **CHRONO** tab. Opening a row leaves playback alone. The arrows at the top move between tracks and scenes.

- **ROW KEY** sets the root and scale for the generated parts across the row. Use the minus and plus buttons to change either value. Switch the key off to return to the individual styles. Recorded notes, hand-edited steps, drums and audio keep their pitches.
- **ROW BPM** sets a tempo from 40 to 240. Drag the number vertically or use minus and plus. Hold Shift for hundredths. **PLAY ROW** takes the tempo immediately when stopped or at the next bar during playback. Launching one clip leaves the tempo alone. A row with **BPM OFF** continues at the current tempo. MIDI clock, SynQ, host sync, Stage and a Timeline tempo map take priority during playback. The tempo that a row brings is part of playing, not a step in the undo history: **⌘Z** takes back your last edit and leaves the tempo, also while a row still waits for its bar. A tempo that you set by hand is a step as before.
- **COPY SET** copies the key, BPM, chord-follow choice and each track’s row override. Select another scene and click **PASTE SET** to reuse them with its existing clips. **DUPLICATE ROW** copies those settings and every clip into the next unused row. Rows with settings alone count as used.
- **FOLLOW CHORDS** follows the song progression in **EDIT CHORDS**. The row key transposes the progression from the song tonic for that row. The song chords stay available in their original key for other rows. Inside a loop on the Timeline the row hears the chords of the bars that play, each time the loop comes round, and the playhead of the Chords tab stays in the loop with it.
- **⌘J** places the row on the Timeline. The blocks keep a copy of the current key and followed chords. An enabled row BPM writes a tempo change at the start of the row. Exporting a sequence of scenes uses each row's BPM for its duration and markers. Where launching a row would leave the tempo alone, as with SynQ or with tempo changes on the Timeline, the exported rows also keep the tempo that you hear. Arranged blocks follow the cables too: if the instrument later listens to another output of the track, the blocks play for that one, as the clips of the grid do.

[**Chrono’s track overview**](../src/app/assets/chrono-tracks.png) opens from **ROW**. It fits one step strip per visible MIDI track and leaves out audio, groups and returns. Use the wheel or **PREV** and **NEXT** to reach more tracks. Click a track name to assign its part. Click **+ NEW CLIP** to fill an empty slot.

#### The whole row stacked

On the **ROW** page, **ROLL** and **NOTES** show every MIDI clip of the row at once, on one time axis. **STEPS** brings the step strips back.

- **ROLL** gives each track a low lane in its colour, so that the whole row fits into the window.
- **NOTES** puts each track on its staff, or two staves. A beat stands at the same place on all of them.
- A clip that is shorter than the longest one goes round, as it does when the row plays. The repeats are dim. Changing a repeat changes the clip.
- Click the name of a track to open its clip alone, in the piano roll or the **SCORE** tab. **ROW / CHRONO** brings you back.

**Zoom**

- Pinch, or hold ⌘ and turn the wheel, to stretch time. What is under the mouse stays there. Over the track names, or with Option, the tracks grow taller instead.
- Drag the bar numbers above **ROLL** down to zoom in, up to zoom out and sideways to scroll.
- The **TIME** and **ROWS** buttons do the same in steps. **FIT** shows the whole row again.
- **FOLLOW** keeps the playhead in sight. Scrolling sideways while the song plays switches it off.

**Edit in ROLL**

- Double-click an empty place to write a note, and drag before you let go to make it longer. Double-click a note to take it away.
- Drag a note to move it, or its right end to change its length. The status line shows its key, beat and length. **GRID** chooses the steps it lands on. Option leaves a copy behind.
- Drag around notes to mark them on several tracks at once. Moving them, the arrow keys, **⌘A** and Delete then work on all of them. Changing the length, copy and paste only work on the open track.
- Shift adds notes to what is marked. On a track that uses several lanes, marking takes the first lane that it meets.
- Notes that the sequencer plays cannot be moved. Open the clip and use **FREEZE** first.

**Edit in NOTES**

- Double-click a staff to write a note of the chosen value. After that, the keys of the [score editor](#the-score) write and change notes on this staff: **A** to **G**, **1** to **6** for the value, **.**, **T**, **R** and the arrows.
- Drag a head up or down by steps of the scale, or sideways in time. Here one track is edited at a time.

- With **SONG** selected, choose **MELODY**, **BASS**, **CHORDS** or **DRUMS** to set the track’s part across the song. This changes what the sequencer plays. Your recorded notes stay in place.
- For a change in one scene, choose **ROW** and a different part. **USE SONG** clears that override. For example, a track can play bass throughout the song and switch to melody in the bridge.
- **AUTO** follows the connected instrument. A mixed rack keeps its original lanes and mutes.

Choose [**EDIT CLIP**](../src/app/assets/chrono.png) to see the instrument’s part in pages of 16 steps. Click the part name to cycle through its [available roles](ChronoDrums.md#choose-the-part-for-one-clip). **TRACKS** brings back the overview. Click a generator name to browse the library, or use its arrows. Choose a lane to set its rhythm and groove. The Chords lane also offers chord formulas.

- Click a step to put in a note or rest. Double-click to return to the generated step. **SELECT** lets you inspect and adjust pitch, velocity, gate, probability and hits without switching a step on or off.
- **LOCK** protects an edited step when **LANE AUTO** returns the rest of the lane to its generator. **STEP AUTO** resets a single unlocked step. **M** mutes a lane. **SEQUENCER** switches the pattern off while your played notes keep sounding.
- In the Clip overview or the selected Chrono lane, Melody and Bass each have their own **FOLLOW** and **OWN** control. Adjust the note or scale to give that lane an independent key. Click **OWN** to follow the shared key and chords again.

### The metronome

Click the metronome in the bar at the top, or press **C**, and it knocks on every beat, brighter where a bar begins. Drag it up or down to make it louder or softer. No recording and no export has it.

The number beside it says how many bars **● REC** counts before the song begins: none, one or two. You hear those even if the metronome is off, and at the top you can see how many are left. Nothing that you play in them is recorded, only a first note that comes a little too early. If the song plays already, recording begins at once. **PLAY** never counts.

### Finding a command

**⌘P** opens a list of all commands with their keys. Type a part of a name, choose with **↑ ↓** and press **Return**, or click a line. **Esc** closes it.

![The finder with everything that has to do with an echo: tracks, devices in the song and devices to add](../src/app/assets/finder.png)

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

![The timeline: a song of six parts with a name for each of them](../src/app/assets/timeline.png)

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

**AUTO FADE**, in the Edit menu as **Automatic Crossfades**, does this for you: where audio blocks touch they get a short crossfade, and elsewhere a very short fade at each end, so that cuts do not click. The clips are not changed, fades that you set stay as they are, and it is saved with the song. It is off at first.

Fades belong to each timeline block. They follow whole-block copies, combine with the clip's own envelope and are included in exports. Saving a project with block fades requires project format 14.

### The grid takes over

A track plays what lies on the timeline until you launch a clip for it in the grid, or end it there with **■**. Then the grid has the track, and the timeline shows it in grey. **←** at its head gives it back at once, and **← BACK** at the top gives back all of them. So you can try another bass in the grid while the rest of the song goes on.

With **PUNCH**, **WRITE** only writes what you play inside of the loop. Everything else stays as it is.

### Tempo ramps

![Timeline for Tempo Practice, rising from 90 to 126 BPM, holding steady and easing back to 90](../src/app/assets/tempo-ramps.png)

Open [Tempo Practice](Tempo%20Practice.symbiosis), choose **TIMELINE** and press **Space**. Play along with the click. Over twelve bars it speeds up from 90 to 126 BPM, holds for two bars, slows back down and holds for two more. The empty synth track is ready for a keyboard. Recording has a one-bar count-in.

1. Double-click the tempo strip below the bar numbers to add the point where the new tempo should arrive. **P** adds a point at the cursor.
2. Drag the number up or down to change the BPM, or double-click it to type a value. Drag sideways to move the point.
3. Click **STEP** just before that number to switch to **RAMP**. The line rises or falls from the previous point, or from bar 1 for the first change. Click **RAMP** to switch back to a jump. When the points are too close to show the button, select the destination BPM and press **Shift+P**.

BPM changes evenly over beats. To start a slowdown halfway through a song, add a point at the current BPM where the slowdown should begin, then ramp to a lower BPM. Adding a point on a ramp splits it at the tempo you hear there. The header shows the current BPM. While [SynQ](#synq) or **EXT** leads, you can edit the map and hear it when you return to the song’s clock.

A timeline take recorded across a ramp starts with warp off to keep the original performance in time. A song with ramps needs project format 19. Songs with steps alone keep their earlier format. Whole-song MIDI and MusicXML exports approximate ramps with tempo steps, sharing a limit of 512 changes with your own points. Importing those files brings back steps. MusicXML also marks the acceleration or slowdown on the score.

### Changing meter

Try [Meter Practice](Meter%20Practice.symbiosis). Open **TIMELINE** and press **Space**. The click loops through two bars each of 3/4, 7/8 and 12/8 at 96 BPM. Play the empty synth track with a MIDI keyboard. The labels suggest ways to count each section. Recording has a one-bar count-in.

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
| **J** | Joins what was cut: at the mark, at both ends of the open clip, or everywhere in the marked part. Both sides have to be unchanged since. Fades at the seam go, those at the outer ends stay |
| **⌘L** or **L** | Loops the marked part. Once more, and the song goes on |
| **⌘X**, **⌘C**, **⌘V**, **⌘D**, **Delete** | About the marked part, on all of its tracks, or about the open clip |
| **K** or **⇧⌘J** | A name for this place. **,** and **.** go from one name to the next |
| **Z**, **X**, **W** | Look closer at the marked part, go back, and see the whole song. **+** and **-** zoom |
| **Home**, **End** | The beginning and the end of the song |
| **F**, **B**, **⌥⌘R** | The picture follows the song. All tracks go back to the timeline. **WRITE** |

## Set lists and stage view

Arrange the show on one timeline. Place a marker at each song or section you want to cue. Click **SET LIST** on the timeline or choose **View → Set List and Stage** (**⌥⌘0**). **+ MARKS** adds the markers in time order. Use **+ HERE** for the playhead or **DUPLICATE** for a reprise.

![Set list with the running order, current cue and performance controls](../src/app/assets/set-list.png)

Before soundcheck, press **P** or click [**PREFLIGHT**](STAGE.md#check-the-set-before-a-show). Check your output routing, stage MIDI controls, power, launches, backup audio, missing sounds and plug-ins. Press **R** to recheck after making changes. **J** selects the first flagged section without launching it. **Esc** returns to Set List. The separate Stage Display keeps showing the performer's cues.

Choose a row to edit its name, key, cue text, count-in and ending. **Return** launches the selection. While playing, the next launch waits for a bar line or an earlier section ending. **CONTINUE** follows the timeline, **LOOP** repeats the section and **STOP** ends playback at the boundary. The order of the list never triggers a launch on its own.

**MAP** links a pedal or a controller button to a section or transport control. **LOCK** keeps the stage open and protects the order while you play. **LYRICS** replaces the cue text with the words of the song.

Try [Stage Practice](Stage%20Practice.symbiosis) with the metronome on. The [stage guide](STAGE.md) covers backups, keyboard shortcuts, controller setup and rehearsal checks.

## Groups

The tracks of a group go through it. So one fader, one mute and the same effects are enough for all of them.

![Two groups on the timeline. The upper one is folded. The lower one is open, with its two tracks below it and its effects in the lower part](../src/app/assets/groups.png)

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

![DJ view locked for performance, with six test signals, a four-beat loop on A and the shared library below](../src/app/assets/dj.png)

### Prepare a set

Click **FOLDERS** in the library to open [DJ Music settings](#settings). Symbiosis looks for new tracks in the saved folders and their subfolders on first opening DJ each session, when the list changes and when you click **RESCAN**. Overlapping folders share one entry per path. Removing a folder leaves the songs, cues, tags and crates in the library. Removing a song from the library keeps that path out of future scans. Drop the song back into **LIBRARY** to restore it.

After repairing an unreadable file, use **RESCAN** to retry failed analyses. For a moved or renamed song, select the original entry, click **RELINK** and drop the file at its new location. If a scan already found the same audio, Symbiosis can merge the untouched copy into the original, preserving its hot cues, beat grid, tags, rating and crates. Eject the new copy from any deck first. If the new copy has edits of its own, both entries stay in the library so you can decide which preparation to keep.

Drop local songs or folders into **LIBRARY**. A folder adds the audio files directly inside it. Symbiosis analyzes tempo, beats and key in the background, with the same ears as for [audio clips](#in-time-by-itself). Songs that do not keep their tempo get pins, so sync, loops, jumps and **SNAP** follow each beat. Check the suggestions by ear. Drag the BPM value to correct it and press **ONE** on a downbeat, or [correct single beats](#correct-the-beats). **CUE** returns to that point. Click an empty hot cue to store the position, click it again to recall it or Shift-click to clear it. On the keyboard, 1–8 and Shift+1–8 do the same. **SNAP** puts cues on the grid.

Select a song and use **RATE +** or **TAGS**. Search for a title, or combine filters such as `tag:warm bpm:118-124 near:8A rating:3` and press Return. Choose **C1** through **C8** and **SET RULE** to turn a search into a crate. **PIN** keeps a song in that crate even when the rule changes. Click the active crate again to return to the collection. **RELINK** accepts a replacement file by drag and drop. **REMOVE** asks for a second click and leaves the original file in place.

The [library](../src/DJ/README.md) saves independently in `~/Music/Symbiosis/DJ Library.json`. A project also keeps the source paths, deck settings, pads, mixer and MIDI mappings for that set. Each loaded record is decoded into memory. **The current limit is twelve minutes per song.**

### A Rekordbox stick

Drop a USB stick that Rekordbox has written, or any folder on it, into **LIBRARY**. Its tracks come with their names, artists, keys, ratings, beat grids and cues, and its playlists come with them. Choose a playlist with **<** and **>** above the list. Click its name to see the whole library again.

Hot cues keep their pads. Memory cues fill the pads that are left, in the order of the track. A grid that drifts gets pins. The ends of loops and the names and colours of cues are not taken, and a track of more than twelve minutes comes without beats or cues.

Nothing on the stick is written. The library points at its files, so the stick has to stay in while you play them. Import it again after you have prepared more: tracks that you have corrected or cued here stay as you left them.

Rekordbox counts the start of an MP3 or M4A file differently from the decoder of macOS, by up to 50 ms. The import takes that off ([how it was measured](MP3.md)). Check a few tracks by ear before a set.

### Correct the beats

**GRID** on a deck, or **G**, shows its beats on the wave, with a number at each bar. This works while the song plays.

![A deck with its beats on the wave, and the buttons to correct them](../src/app/assets/dj-beats.png)

- Drag a beat to where it belongs. It takes hold of an attack nearby, with **Shift** of any place. In a steady song the first drag moves all beats along. A double click lets go of a pin.
- **AUTO WARP** finds all beats anew, and **FROM HERE** only those behind the playhead. **STRAIGHT** makes the rest of the song steady.
- **< 5 ms** and **5 ms >** move all beats a little. **/2** and **×2** halve and double how it counts.

The library keeps the corrected beats, and so does the project. **+ GRID** and **+ LINE** hand them on to the clip. If you change **BPM** by hand, the song counts as steady again.

### Play and build the mixer

Drag a record from the library or Finder onto a deck. You can also select a record and press **LOAD**, or double-click to load the focused deck. Pause before replacing it. **+ STRIP** lets you build the mixer before loading music.

- Press **PLAY** to start from the current position or **LAUNCH** to start from beat one. Drag the waveform to scratch. Shift-click or double-click to seek. **8s** zooms in.
- **SYNC** follows the project tempo or the shared [SynQ](#synq) tempo. **PHASE** also corrects the beat alignment. With SynQ, **PHASE** and **SNAP** use the shared beat even while the song is stopped. Drag the speed percentage for manual control over ±16%. **KEY** keeps the pitch from half to double speed, in the same way as **Mix** in audio clips. Scratching and speeds outside that range use variable pitch.
- **/2** and **x2** set the size of loops, jumps and rolls. Hold **ROLL** for a repeating fragment and release it to catch up. **SLIP** lets the underlying position advance while you scratch.
- Assign each strip to **L**, **R** or **THRU**. The crossfader follows an equal-power curve. **THRU** bypasses it. For headphone cueing, assign **Cue 1** to a separate output pair in Audio, then enable **PFL** to hear the dry deck before the fader.
- **FX** opens the browser and the strip's devices. Drop an effect onto a deck or open **RACK** to patch a different path. **LOW**, **MID** and **HIGH** control the first Rivers E03 EQ and cut the band at minimum. The button before them chooses one of eight [old equalizers](#old-equalizers). **FILTER** controls the first Moon Tide and bypasses it at the center. These are ordinary inserts. You can change them, add plug-ins, route sends or group decks together.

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

![The MIX tab with the selected channel, send taps, VCA masters, scene memories and master analysis](../src/app/assets/mix.png)

### Reference track

**REFERENCE** on the MIX tab puts the reference page in place of the desk. **DESK** goes back.

- **LOAD…** or a dropped file reads a finished song, up to the length of a recording, and measures it. It is not part of the project and is not saved with it.
- **B** plays it at the main outputs in place of the mix, after the master and before the control room's level, mono and dim. Cue mixes, recordings and exports keep your mix. **⌘B** (**Mix or Reference**) switches from any view, and **B: REFERENCE** stands in the status line while it is on. It loops, and the bar under **A** and **B** seeks.
- Its level follows the loudness of your mix: from the last comparison, or else from the master meter. If it would have to be turned up beyond its own peaks, it stays where they just fit, and the page says so.
- **COMPARE WITH MY MIX** renders the timeline, or else what plays, through the exporter into a folder that is removed afterwards. The export settings of the song stay as they are.
- **By instrument** needs [Watershed](#taking-a-sound-apart), which takes the reference apart. That takes a while and is an estimate. Your own side needs no separation: tracks are sorted by **ROLE**, and a track without one by its instrument (drum devices) and its name (drum, kick, snare, hat, bass, sub, vocal, vox…). Set the role where the guess is wrong.
- The numbers are those of whole songs. A part's level is how loud it is against its own song, so that different master levels do not count. **TONE** is the level of each third of an octave against the whole.
- **WHAT DIFFERS** comes from fixed rules with fixed limits. **SLM REPORT** saves the same findings for a [small model on your computer](LOCAL_MIX.md) to put in order and word. Play the mix first, so that the report has its levels.

Nothing here changes the song. To try an idea, use **PREVIEW** on the desk, then **KEEP** or **CANCEL**.

### Mixer Window

Click **MIXER** in the top bar, choose **OPEN MIXER** in the MIX tab, or press **⌥⌘5**. Leave the window beside the arrangement or drag it to another screen. Scroll across the channels or use **PREV** and **NEXT**. The master fader and the inspector stay put. Clicking a track name selects it in the mixer without moving the clip editor. For narrower performance strips, open [**QUICK MIX**](#touch-grid-and-quick-mix).

![Mixer Window with channel preamps, four-band EQs, effect strips, sends, long faders and the Tone inspector](../src/app/assets/mixer-window.png)

Each track, return and group starts clean with a flat EQ. Its devices feed the preamp, then the EQ, then the usual channel controls. The strip takes no insert slots. You can still put Peaks E08, a filter bank or another effect anywhere in your rack.

- Click **Clean** above the EQ knobs to choose Triode, Pentode, Class A, Germanium, JFET, Op-amp, Push-pull, Class AB or Discrete. On **TONE**, try **IRON** set to Nickel or Steel. **DRIVE** pushes the selected stages by up to 30 dB with gain compensation. Use **TRIM** to match the level by ear. Clean with Iron off passes the signal through at any Drive setting.
- Drag the four coloured knobs to cut or boost up to 15 dB. Drag a dot on either plot sideways for frequency and up or down for gain. In smaller windows the large plot stays available on **TONE**. **Shift** gives finer control. Double-click a knob to reset it. **EQ** bypasses the EQ and filters while keeping the preamp in circuit.
- In **TONE**, switch either end band between **Shelf** and **Bell**, adjust the middle bands’ **Q**, or set the **HP** and **LP** filters. The filters switch off at 20 Hz and 20 kHz respectively. **Console** uses the chosen Q, **Proportional** narrows bells as you boost or cut, and **Broad** makes wider moves. Try a low shelf boost at 80 Hz and turn up **DIP** to take some weight out at 180 Hz. The dip follows the low band at 2.25 times its frequency.
- Click an insert name to open its AU, VST3 or CLAP editor. Native devices and plug-ins without an editor open in **Devices**, or in **Rack** for parallel branches. Scroll over a long insert list or use its arrows to see more on just that strip. The master has its own list.
- Drag a named send to set its level and click **PRE** or **POST** to change its tap. Open **CHANNEL** for stereo controls, VCA links and headphone sends. **MASTER** shows mix measurements. The needle reads sample peaks in dBFS.

Use **PREVIEW MIX** to audition changes and **KEEP** or **CANCEL** to finish. The channel controls share automation, undo and [mix scenes](#compare-mixes-and-write-changes) with the main window.

### Emerald, the sound analyser

Press **⌥⌘Y** or choose **Window > Emerald**. Emerald only looks at the sound and never changes the song.

![Emerald with the spectra of a master and six tracks, two marked ranges where tracks meet, the spectrogram, the wave and the stereo image](../src/app/assets/emerald.png)

- **Spectrum:** the first eight tracks and returns appear in their own colors, as they leave their channels. Click a name to put that track in front with its light, or click its dot to show or hide it. The thin line above keeps its highest levels for a moment (**PEAKS**).
- **MEETING** marks in amber where two tracks are about equally loud in the same range, for example a kick and a bass. The line at the foot names both and the range. Choose a track to see only what it meets. Try an EQ cut on one of them, and listen: sharing a range is not always a fault.
- **Spectrogram:** below the spectrum and on the same axis, the last seconds of the chosen track or the master run down.
- **Wave** shows 20 ms, enlarged in steps of 6 dB. **LEFT AND RIGHT** draws a mono sound as a line straight up. If the correlation turns red, parts of the sound cancel in mono.
- Drag in the spectrum to read the frequency, the note and the level. Double-click to put the line away. **FREEZE** stops the picture, **RANGE** sets how far down it goes, and **TILT** turns it around 1 kHz.

Each band is a twelfth of an octave wide, so pink noise is a level line and a sine shows at its own level. Below 500 Hz Emerald looks at 171 ms at a time to tell low notes apart, and above 1.5 kHz at 43 ms. With the master and eight tracks it takes about 3 % of a processor core on an M3 Pro, and nothing while its window is closed or covered.

### Old equalizers

![Four channels with different equalizers, and the list to choose one from](../src/app/assets/channel-eqs.png)

On **TONE**, click **Desk EQ** to replace the channel’s EQ with a model of an old one. The same knobs then turn its switches. Each field shows the value that the model makes of your knob, and what the model lacks is dimmed.

| Model | Circuit | What to expect |
| --- | --- | --- |
| Oak 73 | Three-band console EQ with one coil | Low shelf, one bell on **HM**, a fixed shelf at 12 kHz and a steep high pass. Class A output with a transformer |
| Oak 81 | Four-band console EQ | Set a middle band’s **Q** to 1.5 or more for its narrow setting. Class AB output with a transformer |
| Flint 55 | Three-band EQ with stepped gain | Gain in steps up to 12 dB. A bell gets narrower the further you turn it |
| Brown E, Black E | Two versions of a large console EQ | Free frequencies. The black one has tighter outer bells and a steeper high pass |
| Fern A | Coupled inductor EQ | Bands share a circuit. Moving the frequency of an idle band still changes its neighbor |
| Basalt MP | Passive mastering EQ with tubes | All lifts share one circuit and all cuts another, so neighboring boosts add up to less than you dial in. Shelves dip where they turn |
| Clay M5 | Passive midrange EQ with tubes | Peaks on **LM** and **HM**, which only lift, and a **DIP** with a frequency of its own. Double-click that frequency to let the model place the dip between the peaks |
| Clay P1 | Passive program EQ with tubes | **LF** lifts the bass and **CUT** lowers it at the same time, which leaves a dip above the bass. Lift **HM** for air, with **Q** for its width, and turn **HF** down to soften the top |

**AMP** switches the model’s amplifiers and transformer. **DRV** pushes them by up to 24 dB with the loudness kept about even. Switch **AMP** off for the filters alone. Models change with a short fade and add no latency.

Peaks E08 and Rivers E03 have the same circuits under **MODEL**, except Clay P1. There the frequencies are free instead of stepped. In Peaks E08 the shelves and bells become the old circuit, and cuts and notches stay clean. On a DJ deck, click **Clean EQ** beside **LOW** to step through the models. **LOW**, **MID** and **HIGH** at minimum still cut the whole band.

The circuits follow the notes in [Docs/EQS](EQS). They reproduce the curves published there and have not been compared with real units.

### Channel and sends

- **TRIM dB** sets the level after the channel EQ. **INVERT** reverses polarity. **WIDTH** goes from mono at 0 through the original stereo image at 100 to twice the side signal at 200.
- **STEREO** balances left against right. Switch to **MONO** to combine the two sides and pan the result with equal power. At the center each side is about 3 dB below a hard pan.
- **OFFSET dB** raises or lowers the fader’s entire automation curve. It can have an automation lane of its own. **SOLO SAFE** keeps this track audible when you solo another.
- **VCA 1** through **VCA 4** link the channel to any combination of the four masters. Their dB changes add up. Linking the drums to VCA 1 and the whole band to VCA 2 lets you adjust either while the faders keep their relative positions. Linking both a group and one of its tracks applies the change at both stages.
- **A** through **P** send to the corresponding return tracks. Add a return with **⌥⌘T**. The desktop grid and Mix tab share a send bank. The detached mixer can show a different bank. **POST** follows the fader, offset and VCAs. **PRE** takes the signal after trim, pan and mute, before those level changes.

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

See the [mixing implementation review](MIXING.md) for signal flow, test coverage and remaining work.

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

![The last minute of an audio track, with four bars of it chosen to become a clip](../src/app/assets/recall-audio.png)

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
- **LEGATO** or **5** makes each marked note last until the next one, and the last until the end of the clip. A strummed chord counts as one. A single marked note lasts until whatever comes next.
- **REVERSE** or **6** plays the marked notes back to front in the same time. Drum hits trade places and stay on their steps.
- **HUMANIZE** or **7** moves starts by up to 12 ticks, about 6 ms at 120 BPM, and velocities by up to 10. Hold **Shift** for half as much. Each click is another throw, and it is written into the notes, so an export sounds like what you heard.
- **ADD** puts a third, a fifth or an octave above each marked note: **3RD**, **5TH** and **OCT**, or **8**, **9** and **0**. Hold **Shift** for below. With **KEY** on, each note gets the interval that belongs to the scale, and otherwise a major third and a perfect fifth. The notes you marked stay marked, so **3RD** and then **5TH** make a chord. Drums have no intervals.
- If the window is not wide enough for all of these, click **STABS** to turn to **EDIT** and then **ADD**. The keys always work.
- **The key of the song.** **KEY**, above the keys of the roll, dims the notes outside the key that the song or the row is in, tints its root, and makes new, moved and nudged notes land inside it. The drum lane is left alone. The **Scale** effect can follow the same key: set its **FROM** to **Song**.
- **Several clips at once.** **ROW**, beside **KEY**, shows the clips of the other tracks in the same row as outlines. Click one of those notes to edit its clip. **Shift**-click adds to the marked notes across clips, and moving with the mouse or the arrows, and Delete, then take all of them. Resizing and velocity stay with the open clip.
- **GRID** sets the length of new notes and the spacing for edits. After **1/4** come **1/2**, **1/1**, **2/1**, **4/1** and **8/1**. A whole note is four quarter-note beats. **8/1** lasts 32 beats, or eight bars in 4/4. Changing the grid leaves the loop length alone. Drag the ruler end to make the loop longer.

**← →** beside the velocities turns to the wheels: pitch bend, modulation, pressure, the pedal and the usual controllers. If the marked notes are all on one key, the pressure of that key alone is among them. Drag to draw in steps of the grid, with **Shift** as finely as you like, or with **Option** in one straight line. Double-click to set a corner or to take one away, and drag a corner to move it. **×** removes the whole curve. **AUTOMATE** shows the same curves with more room and more tools.

### Favorite chord pads

Open **NOTES → PADS** in a MIDI clip. **MAX** gives you room to keep the piano roll under the pads. In a short editor, **CLOSE** or **Esc** returns to the roll.

![Three stored voicings and the piano roll in the expanded Clip Editor](../src/app/assets/chord-pads.png)

1. Select a chord on the active lane, click **STORE**, then click one of the eight pads. Each pad keeps up to 16 pitches with their velocities. With nothing selected, **STORE** uses notes sounding at the cursor, including the Chrono chord lane, or the song chord if there are no notes.
2. Click a pad to audition it. Turn on **LIVE** to hold chords with **A S D F G H J K** while the panel is open or the computer piano is enabled. External MIDI keys **60–67** run chromatically from middle C to G. Hardware pads sending **36–43** work too. **OUT** chooses the instrument lane.
3. Switch on **DRUM SEQ** to trigger the bank with notes **36–43** on this clip’s drum lane. A harder hit plays the chord louder while preserving the relative strengths of its notes. Recording a live performance writes the individual notes.
4. To place chords by hand, choose **WRITE** and tap pads. Each chord takes one grid step on the current lane and advances the cursor. **PLAY** returns to auditioning. **CLEAR** empties the next pad you click.

Pads and switches travel with the clip when you copy it or save the project. Hand-drawn drum triggers stay editable in Symbiosis. MIDI, MusicXML and DAWproject exports contain the chord notes so another program can play them. Projects using chord pads, row settings or Chrono track assignments use Symbiosis project format 23.

### Segments of the loop

A clip that is longer than a bar has a row of segments above its ruler, each with a small picture of its notes. Click one, and it fills the whole width.

![The second bar of four in the piano roll. The yellow frame is the cursor of the controller](../src/app/assets/segments.png)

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

<a id="drum-canyon"></a>

### Drum Station

On a Drum Station MIDI track, open **DRUMS → [MODULES](KitRack.md)** for a 4×4 bank. Drop your own processor onto a loaded pad to add it to that chain. [Step keys](DrumKeys.md) and **STEPS** edit the same MIDI clip. Choose **RETRO** or **CHRONO** and click **[POP OUT](RackWindow.md)** on macOS to put the rack or sequencer on another screen. **CLIP** keeps the standard MIDI editor.

[Drum Station](DrumStation.md) keeps the original Drum Canyon pad grid, Steps and Box views. Each pad has three insert slots. Choose a processor, drag the amount and use its arrow to change the order. See the [Wolf 16 envelope and multimode filter](DrumStation.md#play-and-shape-wolf-16).

Open [Canyon48.symbiosis](Canyon48.symbiosis) for a playable kit with 40 sounds in the first three banks, 88 free slots and a blank clip. Use **DRUMS → PAD GRID** to play the kit. **CONTROLS** gives you eight performance macros, a mix bank, Wolf controls and instrument controls. See the [kit guide and workflow review](DRUM_CANYON.md).

![Drum Station with the sampler and pad effects](DrumStation.png)

Click **FOLDERS** to choose [sample locations](#settings). **SAMPLES** opens the **Drum samples** shelf. With preview on, click a sample to audition it. Drag it onto a pad, or double-click it while Drum Station is open to load the selected pad. Removing a sample folder leaves loaded pads and the regular **Sounds** folders alone.

Choose **DRUMS** beside **CLIP** or **STEPS** on the drum rack. In the Grid you can choose **NEW DRUM TRACK** if the current track has no kit. This gives you a separate track and an empty clip. The editor also works on an open MIDI block in the Timeline.

- **Load a sound.** Banks **A–H** each hold 16 pads. The first three banks keep the original note assignments. Drag a file onto a pad, its name or a step in its row to load Wolf 16. **SYNTHS** opens the drum instruments for the same gesture. **PAD SOUND** shows the selected instrument and its mixer. **STEPS** returns from the pad grid to the sequencer.
- **Play and mix.** Click a pad name to audition it. **M** mutes that pad. **S** solos any combination of pads. Mute takes priority. Both controls accept MIDI mapping, macro links and clip automation. The view lock leaves the pads and steps playable.
- **Write.** In **HITS**, click or drag along a row. Starting on an empty step adds hits. Starting on a hit erases them. The whole drag undoes together. Each page covers 16 sixteenths. The arrows park the editor on a page and **FOLLOW** brings it back to playback.
- **Edit a performance.** Choose **VELOCITY**, **CHANCE**, **REPEATS**, **LATE**, **LENGTH** or **OFFSET**, then drag a hit up or down. Double-click resets that property. **LATE** delays the start within one step, in percent. **LENGTH** counts steps. Up to 16 repeats share that duration. **OFFSET** and **REVERSE** control a sampler on that hit. A **+** marks multiple hits in the cell. The earliest played note is edited first.
- **Vary a pattern.** Drag a hit in **CYCLE** to play it on particular passes. **4/4** means the fourth pass of each four. **GROUP** gives hits a shared chance roll. Put the same group and chance on a whole fill to keep its hits together. Double-click either field to reset it.
- **Use the existing clip.** These are the same notes you see in the tracker and piano roll. Outlined hits come from the clip sequencer. **DRUMS TO NOTES** makes the drum part of this pass editable and leaves the other lanes running.
- **Chop a recording.** Drop a file on a pad name. Set the trim on the sampler in **DEVICES**. Back in **DRUMS**, pick **EQUAL** or **ATTACKS** and choose 2, 4, 8, 16, 32, 48, 64 or 128 pieces. Yellow lines preview the cuts. **SLICE** starts on the selected pad and fills successive pads in playback order. Choose a lower pad if the last piece would fall past 128. You can cancel before overwriting another sound or undo the whole operation afterwards.
- **Rearrange the kit.** Pick a pad and use the arrows beside **TO** to choose the destination. **COPY** makes a separate sound. **SWAP** exchanges sounds or moves one to an empty pad. Mixer settings and pad effects travel with the sounds. The notes stay on their keys.

New kit presets go to `~/Music/Symbiosis/Presets/Drum Station`. Presets from the former folder still appear under **Legacy /**. Existing songs keep their saved track names. See the [workflow comparison and remaining gaps](DRUM_CANYON.md).

### The groovebox

**BOX** in **DRUMS**, or **View → Groovebox**, shows the same kit and clip as a box with sixteen pads, a small display and four knobs. In a wide window the rows of steps stand beside it.

![The groovebox: sixteen pads, a display with the steps of the bank, and the rows of the drum editor beside it](../src/app/assets/groovebox.png)

| Button | |
| --- | --- |
| **MAIN** | The pads play. Drop a sound on one to load it |
| **STEP SEQ** | The pads become the 16 steps of the chosen sound |
| **16 LEVELS**, **FULL LEVEL** | How loud new hits are written |
| **NOTE REPEAT** | A pad fills every step of the page |
| **ERASE** | A pad loses its hits in this clip |
| **TC** | Moves the hits to the nearest steps |
| **SAMPLE EDIT** | Cuts the sound into 2 to 16 pieces for the pads that follow |
| **PROG EDIT** | The sound in **DEVICES** |
| **TRACK MUTE**, **NEXT SEQ** | Mutes the track, goes to its next clip |
| **SHIFT** | Shows the second words: half level, grid, synths, pad mix, pad mute, devices |
| **MENU** | Writes a project for the Behringer KICK |

The four knobs are level, pan, attack and sustain of the chosen pad, and the strip on the left is its level too. **COPY** in the corner of the wheel copies the pad to the next one, **-** and **+** choose another pad, and the wheel plays it. Bank **D**, **SAMPLER**, **MIC** and the **REC** knob only say what to do instead.

**File → Export Drums to a Groovebox…** writes every drum track as a project with one WAV file for each pad. It was never opened on the box itself. [What goes along, and the KICK as a controller](GROOVEBOX.md).

### The tracker

The **TRACKER** tab is a second way into a MIDI clip: time runs downwards in rows, and you write with the keys. It edits the same notes as the piano roll, so what you do in one shows in the other.

![The tracker: a beat on the pads of the drum rack, one column for each pad, with the column under the cursor opened to all of its fields](../src/app/assets/tracker.png)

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
| **CYC** | Loop condition. 0 plays every pass. [See all 14 choices](DRUM_CANYON.md#probability-and-repeats) |
| **G** | Shared probability group 1–7. 0 gives each hit its own roll |

- Type a number into a field, or change it with **-** and **=**, with **Shift** by ten. **Delete** takes the note away, or puts another field back to where it rests.
- The arrows move the cursor, with **Shift** by beats and columns. On a pad, type a velocity or press any key of the piano for a hit.
- A click puts the cursor somewhere, and a double click writes a note or takes it away. **⌘X**, **⌘C** and **⌘V** work on the cell under the cursor.
- **ROWS** chooses what a row is, from 1/32 to 1/8, also in triplets. **STEP** is how far the cursor goes down after a note. With **FOLLOW**, the rows go along while the clip plays.
- A narrow column marks what it leaves out: **?** chance, **r** retrigger, **<** backwards, **o** a start point and **'** a delay. A red bar stands for more notes in one cell than it can show.

### The score

**SCORE**, or **⌘8**, shows a MIDI clip on staves. These are the notes of the piano roll again: only the picture is tidied, and what you played keeps its exact time. What the sequencer adds is dim. **TO NOTES** writes it down, so that you can change it.

![The score: the beginning of a minuet in G on two staves, with the chords of the song above it](../src/app/assets/score.png)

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

**CHORDS**, or **⌘9**, holds the chords and the key of the song. They are one round of bars that repeats for as long as the song plays. The score writes them above the staff, and the piano roll lights up the keys that belong to them.

![The chords of a song: eight bars with their names and steps, the chords of the scale, what could stand in the place of the chosen one, and the part that writes new ones](../src/app/assets/chords.png)

- **Type a name** such as `Am7`, `F#m7b5` or `G7/B`. **Return** takes it and goes on to the next bar. **1** to **7** are the chords of the scale, and the same number again makes it a seventh chord.
- **Click a chord** below the bars. The first two rows come from the scale, and the third is borrowed from its major or minor sister. The color says what a chord does: at home, on the way, pulling back, leading elsewhere, borrowed or from far away. The bar at its right edge shows how much tension it has.
- **COULD COME HERE** proposes what fits between the neighbours, and **IN ITS PLACE** what could replace the chosen chord. Each comes with the reason.
- **WRITE NEW** writes a whole round, and **FILL GAPS** only what is missing. The curve is how the tension should go, and **DARING** how far from the scale it may lead. Below that is a list of 118 well-known progressions. **USE** takes one in your key.
- **FROM CLIP** hears the chords in the open clip. **TO NOTES** writes them into it, voiced so that each voice moves as little as it can. **VOICES**, **CLOSE**, **OPEN** or **WIDE**, and **BASS** decide how they are laid.
- **▶ LISTEN** or **L** goes through the chords. **↑ ↓** move one by semitones, and **-1** and **+1** all of them. A click with **Shift** goes to a beat inside the bar, for more than one chord in it. Drag the beginning of a chord to move it.

The MIDI effect **Flyway** makes a track follow the chords. Put it in front of any instrument, and whatever you play or the sequencer writes lands on a note of the chord that sounds. It can also play the bass, or the whole chord from one key, and take held notes along when the chord changes.

### Tuning

**TUNING**, or **⇧⌘9**, sets how the keys of the song are tuned. It belongs to the song, is saved with it, and Undo takes changes back.

![The tuning of a song: every key with what it sounds like and how many cents it is off, temperaments, equal steps, and who leads the plug-ins](../src/app/assets/tuning.png)

- **Every key** shows its name at the top, and below it the nearest usual note and the distance in cents. Click one to hear it. The yellow line marks where the scale begins.
- **Temperaments and scales:** just intonation, Pythagorean, quarter-comma meantone, Werckmeister III, Kirnberger III, Vallotti, the harmonics 8 to 16 and Bohlen-Pierce.
- **Equal steps:** any number from 1 to 99 in an octave.
- **BEGINS ON** moves the scale to another key. The arrows beside **A 440.0 Hz** change the pitch of A by 1 Hz, or by 0.1 Hz with **Shift**. A click on the number brings back 440 Hz.
- **LOAD SCALE** reads a Scala file (`.scl`) with up to 512 notes, and **LOAD KEYS** a keyboard for it (`.kbm`), which can leave out keys. You can also drop both on the window. **KEYS IN ROW** drops the keyboard again, so that every key has the next note.
- **USUAL** goes back to twelve equal steps.

The synths, pianos, strings, tuned percussion and the voices of the rack follow the tuning, whether you play them or a sequencer does. Notes that are held move along when you change it. Drums and **Wolf 16** keep their pitch. So do the FM-1 instruments, Pure Data patches and synths outside the computer.

**Plug-ins** follow it if they know [MTS-ESP](https://github.com/ODDSound/MTS-ESP), which many microtonal synths do. Nothing has to be installed for that: the app brings the library along. The page says who leads:

- A song with a tuning leads all plug-ins, and other programs with MTS-ESP on this computer.
- A song without one follows, if a plug-in or another program leads.
- If somebody else leads and the song has its own tuning, the song keeps it and the plug-ins do not change. **TAKE OVER** makes the song lead.

The [Symbiosis instruments in other programs](#its-own-devices-in-other-programs) follow whoever leads there.

### Lyrics

**LYRICS**, or **⌘0**, holds the text of the song.

![The lyrics of a song: a verse and a chorus with their syllables, their rhymes in color and the words that rhyme with the one at the cursor](../src/app/assets/lyrics.png)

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
| Mix | Taken apart into its frequencies, for whole songs. The notes of a chord stay even and drums keep their attack |

**Pins** hold single beats of a sound where they belong in the song. **TO GRID** sets one wherever something begins to sound and pulls it to the nearest sixteenth. A double click on the wave sets one by hand. Drag it, with **Shift** off the grid, or move it with the arrows. Delete or a double click takes it away, and **NO PINS** all of them. What lies between two pins is stretched evenly. The file itself never changes.

### Seeing pitch and clicks

**SPEC**, in the lower right corner of the sound, shows the clip as a spectrogram. Time still goes from left to right. Pitch goes up, from 40 Hz at the bottom to 20 kHz at the top, with the same room for each octave, and the brighter a place is, the more sound there is of it. A click stands as a line from bottom to top, a wrong note as a stripe at the wrong height, and hum as a level line near the bottom.

The picture fills in over several redraws. Let it finish before looking for a short click in a long recording. It follows warp pins, reverse, gain and fades. What lies behind the end of the clip is dim. Transposing does not move it. Pins and the line that shows where the clip plays lie on top, and everything is edited as on the waveform. **SPEC** again brings the waveform back. It belongs to the window and is not saved with the song.

Each picture is worked out from windows of 2048 frames, so a click is spread over about 40 ms, and two notes close together in the bass run into one. In a clip longer than about two minutes, zoomed all the way out, only parts of the sound are looked at, and a short click can be missed. Zoom in to see all of it.

### Effects of one clip

**FX** above an audio clip opens three effects that belong to that clip and move with it, before the devices of the track. Drag one up or down.

- **CHOP** cuts the sound into steps of a 1/4 down to a 1/32, each heard for its first half.
- **STOP** slows the end of the clip like a tape machine that is switched off, over an eighth up to a bar.
- **FILTER** takes away the highs below zero and the lows above it.

Reverse, transpose, gain and fades are the clip's own too. They are all computed while it plays and are in every export.

### In time by itself

Drop a song on an audio track, and it plays in time with yours. For sounds of eight seconds and more, Symbiosis listens for the kick, the snare and the hats, works out the tempo and where the bars begin, and starts the clip on the first beat of a bar. A steady song only gets its tempo. If the tempo wanders, as with a live drummer, pins hold each bar and any beat that is off within it. Shorter loops go by their name and their length, as before. From half a minute on, the clip uses **Mix**.

![A song played by hand, warped as it came in: the pins on its bars, and the buttons for the chosen pin](../src/app/assets/warp.png)

The line at the bottom says what was found. If it is wrong:

- **/2** and **×2** when it counts at half or double speed.
- **AUTO WARP** listens once more and replaces the pins. A clip that you have trimmed still begins at the beat where it did.
- Choose a pin, and three buttons are about it. **BEAT ONE** begins the clip there. **FROM HERE** takes this pin for right and finds only the beats behind it anew. **STRAIGHT** lets the sound go evenly from there to the last pin.
- Drag any pin to where it belongs, or make one with a double click.

If no beat is clear enough, the song comes in as it is and you set the tempo by hand.

### Slices

**SLICE** cuts what a clip plays into pieces. Each gets a pad of a new [Drum Station](#drum-station) on a new track, and a MIDI clip beside the old one plays them where they were. Move, leave out or repeat the hits in the piano roll, the drum steps or the tracker, or put another sound on a pad.

![A clip about to be sliced, with the number of pieces for each way of cutting](../src/app/assets/slice.png)

Choose where a piece begins: at the **ATTACKS**, at every **1/16**, **1/8**, beat or bar, or at your **PINS**. On a grid, a piece begins with the attack that is next to its step. The pads are named after what they are: Kick, Snare, Hat or Slice. The old clip stays as it is, so mute its track to hear the pieces alone. One undo step takes the new track back.

### Warp edit

Open an audio clip and choose **WARP EDIT** or press **Shift+Q**. The upper waveform shows the recording at its current timing. The lower one shows the proposed edit. Click an attack in either wave or step through with **← →** to see its source frame, milliseconds and both tick positions.

- **Q** cycles the grid. **[ ]** change the amount and **− +** change swing. Each adjustment starts from the original take. Set the amount to zero for a change of stretch mode alone.
- **X** protects an attack from timing correction. Existing pins stay fixed. The editor skips moves that would cross another attack or exceed the stretch limits.
- **M** switches between Beats, Tones, Texture, Mix and Re-pitch. **P** resets transpose and cents in the preview and excludes Re-pitch. Opening an unwarped clip starts the proposal in Beats.
- **Space** auditions the proposal through the track. Press it again to restore playback. **Esc** discards the edit. **Return** keeps it as one undo step. Timing pins belong to the selected take. Stretch mode and pitch apply to the whole clip.

**LOOP**, **REVERSE**, **GAIN DB**, **TRANSP** and **CENTS** belong to the clip. Drag the wave to begin elsewhere in the sound, and click **WHOLE SOUND** to make the clip as long as its sound.

**NORMALIZE**, also in the Create menu, sets **GAIN DB** from the loudest source sample in the selected clip. In the grid it checks one pass at the current tempo. On the timeline it checks the trimmed block, including repeats and tempo changes. It follows the chosen sections of each take, warp pins and reverse, and skips muted takes.

The file stays as it was. Gain moves in whole decibels up to +24 dB. The peak can fall just under 1 dB short of full scale, or further if the gain reaches its limit. The measurement comes before fades, processing and mixing. Check the output meter for peaks after those changes. In a narrow window, use the menu or **⌘P**.

**INVERT** reverses the clip’s polarity. Drag **IN** or **OUT** to fade over a percentage of the clip. Click **LINEAR** to cycle through linear, smooth and equal-power curves. The waveform shows the result. The source recording stays untouched.

A project remembers where the files are. If one has moved, it looks beside the project, also in a folder with the name of its old one. **File > Collect Sounds** copies all of them, with every take, into a folder beside the project, so that both can go to another computer. Sounds that only an earlier version plays come along too. Take the folder of versions with you as well.

**File > Collect All and Save…** goes one step further and puts the whole song into one file, `Song.symbiosispack`: the project, every sound that it plays and its earlier versions. Nothing lies beside it that could get lost. From then on **⌘S** takes along whatever has come to the song since, and writes the file anew, first beside the old one and then in its place. **File > Open…** opens it like a project. The file is a plain ZIP without compression, so any other program can look into it. While the song is open it lies unpacked in `~/Library/Application Support/Symbiosis/Packs`. Plug-ins of other makers are not in the file, only what they were set to. With hours of recordings a save takes longer than that of a project, for the whole file is written. The players for Linux and Windows do not open packs yet.

Nothing in this gets lost on the way. If somebody else has written the same file since you opened it, for instance in a shared folder, **⌘S** moves theirs aside under another name and says so. If the song in the file is newer than what lies unpacked, opening takes the one in the file and keeps work of yours that never got there. A file that is damaged or came only in part is refused, and what you had stays as it was. **Save As…** makes a file of its own out of a pack and copies its sounds there. The file names no folder of yours: paths inside it count from the file itself, or from the home folder of whoever opens it, so the name of your account does not travel with it. Unpacked songs that you have not opened for a month are cleared away, but only while their file is still where it was and has all that is in them. [Docs/WEB_SERVICES.md](WEB_SERVICES.md) says how backup in the cloud, working together and sharing can be built on this file.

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

![Four takes of a clip, one below the other. The row above them shows which one is heard from where on](../src/app/assets/takes.png)

- **● TAKE** above an audio clip records into it, each time around another take, until you click **● END**. The newest whole take is heard, unless you have already put something together. What you break off becomes a take if it is at least a bar long, or half of the clip.
- Every take has a lane. **Draw across a lane** and this take is heard there. A click gives it the whole section. The row above the lanes shows what is heard.
- In that row, double-click to split a section, drag a seam to move it, and double-click a seam to take it away. They stay on sixteenths unless you hold **Shift**. **FADE MS** says how long two takes sound together at a seam.
- At the left of a lane, **▶** plays this take alone, **M** mutes it, and **×** takes it away. The star keeps it when **TIDY** removes all takes that are not heard.
- Hold **Option** and drag a take to slide it under the clip. The tempo knob also belongs to the chosen take.
- **FLATTEN** makes one new sound of what is heard and gives it a clip of its own. The clip with the takes stays.

Nothing here changes a recording, and the files stay on the disk even if you delete a take. A clip holds up to 64 takes and 256 sections. In the [map mode](#map-mode), a pedal can start the next takes, and pads can choose among them.

### Taking a sound apart

Under **SPLIT AUDIO**, choose **4 STEMS** for Watershed to separate voice, drums, bass and the rest. Choose **VOICE+REST** to isolate just the voice.

**CL1 DRUMS** makes two stereo tracks, the estimated drums and everything left over. The [CL1 preview](../CL1/Guides/Analysis.md) works without the Watershed download. Try it on a short section and solo each track to check for bleed.

![A song that was taken apart. Its four streams have tracks of their own beside it, and the voice is open below](../src/app/assets/apart.png)

- You can play on and change things in the meantime. The clip shows how far it is, and **×** there or **CANCEL** below ends it.
- Every stream gets a track of its own beside the old one, and **goes through the old track**. So the effects, the fader and the automation there still work on all of them. **S** on a stream plays it alone, and **S** on the old track plays them together. The triangle in the head of the old track hides them, as in a [group](#groups).
- The old clip falls silent and stays where it is. Undo brings back what was there before.
- If the clip plays, its streams go on in the middle of it. If not, launch the whole row to hear them. The streams of a clip on the timeline lie there, below it.
- The streams add up to the original sound. Watershed skips empty streams and leaves a clip with nothing but drums as it is.
- Other clips of the same track share the new tracks. The same clip once more gets new streams in the place of the old ones.
- Several takes become one sound first.
- The streams are 32-bit WAV files, in a folder of their own beside your recordings. Whoever wants the same once more gets them from there. **File > Collect Sounds** takes them along.

**Notes come with the sounds.** Once the streams are there, [Starling](#notes-from-a-sound) writes down the notes of each one, on a muted MIDI track beside it: the bass as **BASS**, the drums as **DRUMS**, the rest as **CHORDS** and the voice as **MELODY**. Unmute a track to hear its notes, or mute the sound and keep them. Undo takes the note tracks back one at a time, then the streams. Switch **+ NOTES** off if you only want the sounds. A stream without notes gets no track. A piano is in the rest, with whatever else is neither voice, bass nor drums.

Watershed needs macOS 15. Its [SubRoFormer](https://huggingface.co/archimickey/SubRoformer) network runs locally on your Mac. An M3 Pro needs about 13 seconds for a minute of music, and much longer if its battery is almost empty.

**If you build Symbiosis yourself,** get the network once, about 220 MB, before you build. The app then carries it:

```sh
tools/watershed.sh
zig build -Doptimize=ReleaseSafe
```

The build takes it from where the script puts it. `-Dnetwork=FOLDER` takes another, and `-Dnetwork=no` builds without. Such an app looks for the network where the script puts it, or asks where it is (**Create > Network for Watershed**).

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

**Starling** listens to a sound clip and writes down its notes. Choose what to listen for below **SPLIT AUDIO**.

| Button | For | The new track plays |
| --- | --- | --- |
| **MELODY** | One note at a time: a voice, a flute, a lead | Vela 08 |
| **BASS** | A bass line, down to very low notes. A slide lasts into the next note, so that a synth slides too | Vela 08 |
| **CHORDS** | Several notes at once: a piano, a guitar, bells, pads | Coral Reef |
| **DRUMS** | A beat. It tells kick, snare and hats apart | The drum rack |

Choose **CL1** to see two more ways to write MIDI. **CL1 PITCH** follows a solo instrument. **CL1 VOICE** follows a solo singer and uses the singer's phrasing to place notes. For vocal audio from a full mix, use **VOICE+REST** first. Choose **STARLING** to bring back the four buttons above.

![A flute with the melody that Starling heard in it, on a track of its own beside it](../src/app/assets/starling.png)

- The notes lie on a new MIDI track beside the sound, in a clip of the same length, and are notes like any others. Launch the row to hear both, or mute the sound and keep the notes.
- It hears the clip as it plays: transposed, backwards, warped, with its takes and in time with the song.
- Starling's **FEWER** and **MORE** decide how sure it has to be of a note. They work at once and do not listen again. CL1 starts with **BENDS** on and has no confidence adjustment.
- **BENDS** writes how a melody or a bass slides and shakes into the pitch wheel. Without it, every note is straight.
- As soon as you change one of the notes, the buttons above them rest and leave your work alone.
- A song with everything in it is hard to hear. [Take it apart](#taking-a-sound-apart) first and let Starling listen to the streams.

If the lower part is low, the headings and these buttons are not there. Pull its upper edge up.

**While you play.** Starling is also an audio effect, on the shelf **Pitch and resonance**. Put it on a track with a sound or an input and click **PLAY A TRACK**. That makes a synth track that plays along. Any other MIDI track can listen too: choose the Starling under **FROM** in its devices. Arm the track to record the notes.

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

![The automation view: the cutoff of the Vela 08 rises with its clip and falls back in steps. The list at the left shows what else moves](../src/app/assets/automation.png)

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

[Poly panels](PolyPanels.md) · [Rack panels](RackPanels.md) · [Keys](PolyPanels.md#keys) · [Mallet](PolyPanels.md#mallet)

Browse [Poly, Mono and Modular](../Instruments/README.md) under Instruments. Poly also groups factory sounds by **Lead, Pad, Arp, Bass, Pianos and Mallets**. Search even when the folders are closed. Try `leto pad` or `ceres arp`. Double-click to load the sound. Hover over a Poly instrument for voice capacity, oscillator design, typical sounds and circuit notes. In Devices click **Expand** to play the larger panel. For instruments built from rack modules, expand Voices and use the Part arrows. [Poly projects and controls](../Instruments/Poly/README.md) lists the whole collection. Press **Esc** to return to the strip. Hold several notes to play the arpeggiator.

| Instrument | What it is |
| --- | --- |
| [Keys](../Instruments/Poly/Keys/README.md) | Sixteen voices with grand, upright, tine, reed, electric grand, FM and analog piano engines. Try the Pianos folder. |
| [Mallet](../Instruments/Poly/Mallet/README.md) | Two 16-mode resonators per voice, impact and brush excitation, eight bodies and two routing options. Try the Mallets folder. |
| [Artemis 16](../Instruments/Poly/Artemis/README.md) | Sixteen voices with four oscillator pairs per voice, phase distortion, ring modulation and a switchable 12-bit converter |
| [Octavia 12](../Instruments/Poly/Octavia/README.md) | Sixteen cards, twin oscillators with hard sync, three filter architectures and a triple ensemble |
| [Traveler 01](../Instruments/Poly/Traveler/README.md) | Stepped oscillators, a routable dual filter and a divide-down orchestra with violin, cello, piano and brass |
| [LETO X Poly](../Instruments/Poly/LETO/README.md) | Two oscillators, three filter responses, pressure, chord memory intervals and a triple ensemble |
| [CERES 01](../Instruments/Poly/CERES/README.md) | Parallel DCO and VCO voices with adjustable envelope update rate and filter FM |
| Vela 08 | A voltage-controlled oscillator feeds a mixer, a four-pole filter and an envelope-controlled amplifier. **AGE** spreads the component values across voices |
| Grain 24 | A granular instrument with drums. It also takes its grains from a [sound of yours](#sounds-of-your-own-and-two-more-oscillators) |
| Sample Keys E1 | A [sampling keyboard](#sample-keys-your-own-sounds-on-the-keys) for your own sounds, folders, `.sfz` and `.multisample` instruments. It tunes and loops them by listening |
| Wolf 16 | A 16-bit sampler. Each key plays the sound at its own pitch, and middle C plays it as it is. **VOICES** says how many notes sound at a time, up to eight. **PITCH** can also be **Fixed**, so that all keys sound the same |
| Delphi | Two oscillators per voice across eight notes. The second oscillator and an envelope can bend the pitch of the first |
| Kestrel | A two-oscillator mono voice for bass and leads. Overlap notes to slide |
| Bison | Three oscillators feed one transistor ladder. The wheel lets a vibrato or the third oscillator shake the other two and the filter |
| Mammoth | Sustained pedal bass. Two saws beat against each other, and neither envelope falls while the key is down |
| Thunderhead | Brass and strings for up to eight notes, each with three oscillators and a ladder filter |
| Redwood | Wide pads with two voices per key, two transistor oscillators and a state-variable filter |
| Four Winds | A vector synth: four wavetables at the corners of a square, and a path that every note walks between them |
| Banyan | Two oscillators feed a filter with [fifteen shapes](#vintage-circuits). A slow envelope changes pulse width as the voice cards take turns |
| Condor | Each layer has a high-pass filter before its low-pass filter and a dipping envelope. Key pressure opens the filter. The wheel adds ring modulation |
| Coral Reef 12 | [Divide-down oscillators with a voice for every key](#coral-reef) |
| Hardware Synth | [Play an external synthesizer from a MIDI track](#instruments-outside-the-computer) |
| Kelp Forest | A [West Coast](#west-coast-and-undertones) synth that does not quite repeat itself: a complex oscillator through a low-pass gate, with random voltages that move its folding |
| Bluebell | An electric piano: a [struck tine](#driftwood) in front of a magnet. The harder the key, the more it barks |
| Ivory Gull | A piano: [three strings](#strings-pipes-and-things-that-are-hit) under one hammer of felt, on a bridge and a soundboard |
| Nightjar | Bowed strings: a [violin and a cello](#strings-pipes-and-things-that-are-hit) on the same notes, a few cents apart |
| Loon | A woodwind: a [clarinet](#strings-pipes-and-things-that-are-hit) with a little of a flute beside it. The mod wheel blows harder |
| Trumpeter | Brass: [two horns](#strings-pipes-and-things-that-are-hit) that blare when you play hard |
| Red Fox | An acid bass with one voice that slides: [a folded wave](#west-coast-and-undertones) through a ladder of diodes. Hard keys bite |
| Luna Moth | A pad that never sounds twice alike: [two Chameleons](#chameleon) into [Dragonfly](#a-cube-a-register-and-a-switch), led by the same slow chaos |
| Ant Colony | Each key sends [a sequence through a cube](#a-cube-a-register-and-a-switch) of 64 cells and moves it to where the key is |
| Marsh Frogs | Each key wakes [a melody that chooses its own way](#bursts-wandering-melodies-four-phases-and-tied-filters) around that note, with notes that croak in bursts |
| Vostok | A howling lead: two raw oscillators beat in front of [slew-limited amplifiers](#vintage-circuits). The wheel pushes the filter towards its howl |
| Mimas | A dirty bass: clocked oscillators into a filter of logic chips. Hard keys make it dirtier |
| Umbriel | A choir of undertones: gas tubes and two filters that stand still like the vowels of a voice. The wheel loosens the tubes |
| Voices | A patch of single modules for each oscillator, for up to eight notes at a time |
| Hornbill, Stork, Fjord, Monsoon | [Four dual-oscillator polysynths](#eight-more-polysynths): cross modulation and sync, a clocked hybrid, two filters that are routed freely, and a sync poly with ring modulation |
| Tidepool, Baobab, Firefly, Lantern | [Four more](#eight-more-polysynths): organ, strings and brass from one divider, four oscillators on one note, bent wavetables, and added partials |
| [Cabinets](#cabinets) | Eight patchable instruments built around three-oscillator banks, ring modulation, crossed envelopes and linear FM |
| [Celestial](#celestial) | Twelve playable analog patches, from single-voice basses and leads to eight-voice organs, pads and bells |
| [Drum Station](#drum-station) | 128 drum pads for keys 36–127 and 0–35, each with a drum synth or a sound of yours |

Those from Delphi to Condor, the eight from Hornbill to Lantern, Kelp Forest, those from Bluebell to Marsh Frogs, and the voices are made of [rack modules](#vintage-circuits). **CABLES** shows how, and you can change everything. They have eight voice cards, and two settings of their **Voices** module say how the keys share them. **CARDS** picks among the cards that have nothing to do: the one that has rested longest, the next one around, the lowest, any one, or the one that played this key before. **KEEP** says which keys go on sounding when all cards are busy: those pressed last, the lowest, the highest, or those that were there first. With one voice, that is the order of keys of an old monophonic synthesizer.

### Eight more polysynths

![Hornbill in the rack: the voices module, two oscillators, two envelopes, two filters and an amplifier with all their cables](../src/app/assets/polys.png)

The [polysynth design notes](poly/polymodel.md) describe how these patches combine rack modules. **CABLES** shows how it is built. The picture is Hornbill. They were tuned by their tests and by the numbers, and nobody has played them by ear yet.

| Instrument | What to try |
| --- | --- |
| Hornbill | Two oscillators that sync and modulate each other, behind a high pass and a low pass |
| Stork | Two clocked oscillators, brighter the harder you play |
| Fjord | A band filter and a low pass, with the two oscillators multiplied beside them |
| Monsoon | Sync, ring modulation and a filter that opens with a dive |
| Tidepool | Organ, strings and brass from a divider, all at once |
| Baobab | One voice with four oscillators, detuned or in intervals |
| Firefly | Wavetables whose phase is bent by an envelope |
| Lantern | Partials added one by one, which dip in pitch as they start |

### Celestial

Open **Instruments → Celestial**, or press **⌘F** and search for `celestial`. Add words such as `bass`, `pad` or `sync` to narrow the list. Double-click a name to replace the instrument on the open MIDI track. In **Rack**, you can follow the cables and change any part of the instrument.

To try them side by side, open [Celestial](Celestial.symbiosis). Each track has one instrument and an empty clip ready for recording. Select a track and play a MIDI keyboard, or press **M** to play on the computer keyboard. The first four instruments play one note at a time. The other eight take chords. All twelve respond to velocity, wheel and aftertouch.

![Celestial open in the browser, all twelve tracks in the grid and the first components of Io in Devices](../src/app/assets/celestial.png)

| Instrument | Inside the rack | Try this |
| --- | --- | --- |
| Io | A Pluto1 Acid oscillator through a diode ladder, with a separately filtered Pluto1 DCO pulse underneath | Overlap bass notes to slide. Move the wheel from saw toward square and press to open the ladder. |
| Titan | Two detuned Vesta1 Drift saws over a Vesta1 VCO sine that restarts with each note | Hold a low key and raise the wheel. The sub oscillator starts modulating the filter at audio rate. |
| Triton | Two synced Rhea 48 oscillators through separate diode and OTA filters | Play hard to push the filters apart. Raise the wheel to mix in the ring modulator. |
| Mercury | Two Pollux 44 oscillators with hard sync, cross-modulation and a Pollux F44 filter | Strike a note, then lift the wheel as the envelope falls. The upper oscillator sweeps while the lower one holds the pitch. |
| Saturn | A Pluto1 DCO and a Castor 43 oscillator with separate Pluto1 OTA filters and opposite stereo motion | Hold a chord. Sweep the upper band with the wheel and press to brighten the lower layer. |
| Neptune | Two brass layers with independent Swoop envelopes and a quiet triangle that bypasses both filters | Play a slow swell, bring in vibrato with the wheel, then lean on one note to bring it forward. |
| Europa | Two Mira F45 filters feed four corners of a vector mixer | Use the wheel to move from low pass to band pass. Pressure brings out the upper octave. |
| Vega | Two Vesta1 VCOs, a ring modulator and separate Vesta1 Env modules for the strike and the ringing note | Alternate soft and hard strikes. Raise the wheel to shorten the metallic attack and narrow the filter band. |
| Kepler-16b | Two Nix 49 voices with opposing filter envelopes | Hold a chord and move the wheel toward the upper voice. Part of the first oscillator also passes through the second filter. |
| Oberon | A discrete oscillator feeding two pole-mix filters, one for the pick and one for the sustained note | Play short, accented notes. The wheel changes the waveform and pressure sweeps the phase filter. |
| Helix | Three Vesta1 VCOs tuned as organ stops, with a short percussion envelope | Hold a chord and raise the wheel to speed up the movement across the speakers. |
| Andromeda | A separate vector path for each key moves among Pollux 44, Castor 43, Pluto1 DCO and discrete oscillators | Let a chord evolve. Use the wheel to steer across the mix and [MPE timbre](#mpe-and-per-note-expression) to move up and down. |

### Vulcan1

Choose **Instruments → Mono → [Witch King](../Rack/Witch%20King/README.md)** for bass and acid. Play overlapping notes for slide, raise velocity for accent or hold a note in Hive to hear cellular patterns.

Choose **Instruments → Modular → [BODE 21 Choir](../Rack/BODE%2021/README.md)** for a playable 16-band vocoder. Hold a note in **Rack → 3U** and move the wheel to shift the formants. Try BODE 21 for switched capacitors or BODE 21 Drift for a clocked voltage sequence.

Choose **Instruments → Modular → [Daphne EX](../Rack/Daphne%20EX/README.md)** for an early electronic studio. In **Rack → 3U**, hold a note, drag the eight Ink points and change Splice to Back for reverse echoes. Ink Reader and Reel Room are reusable panels.

Open **Instruments → Modular** for three DIY cabinets. Choose [Digitalis X](../Rack/Digitalis%20X/README.md) for oscillator sync, [Substation 01](../Rack/Substation%2001/README.md) for divider bass or [Scorpio 900](../Rack/Scorpio%20900/README.md) for clocked ring-modulated textures. Their individual panels are under **Modules → Vintage circuits**.

Under **Instruments → Modular**, choose [Faraday 1X](../Rack/Faraday%201X/README.md) for a swept OTA ladder and resonator bank or [VIDAR E1](../Rack/VIDAR%20E1/README.md) for a cycling slope and three-stage wavefolder. Open **Rack → 3U**. [Make a module](../Rack/Workshop.md) shows how to select parts from either cabinet and save a custom front panel.

Open **Instruments → Modular → [King Fly](../Rack/King%20Fly/README.md)** and select **Rack → 3U**. Hornet, House Fly, Bee and Ant share a keyboard. Turn down three Level knobs to isolate a voice, or load its separate starter. For a moving timbre, patch Hornet Env into Bee Shape and set Hornet Loop to Cycle.

Open **Instruments → Modular → [Apollo1](../Rack/Apollo1/README.md)** for two pressure-sensitive layers per note. Adjust Meridian's sine returns to keep the low end steady through filter sweeps.

Open **Instruments → Modular → [Primo1](../Rack/Primo1/README.md)** for dual capacitor oscillators. Switch Flint to Raw and adjust Reset to hear discharge time affect the upper register.

Open **Instruments → Modular → [Minerva1](../Rack/Minerva1/README.md)** to play two triangle-core oscillators through a timed switch and a continuously variable filter. In **Rack → 3U**, change the two dwell times on Relay. The wheel brings in the ring product.

Open **Instruments → Modular → [Romulus1](../Rack/Romulus1/README.md)** for a dual-oscillator cabinet with parallel filters. Use Cell to blend them, or patch either filter output directly. Choose **[Romulus1 Strings](../Rack/Romulus1/Strings.md)** for the experimental string cabinet. Reduce Driver on both strings to hear their natural decay. Move the wheel to emphasize the six body resonances. Choose Wood, Brass or Clay on Body.

Search Instruments for **[Vulcan1](../Rack/Vulcan1/README.md)**. It cables three sound sources, probability lanes, a four-corner mixer, folding, a dual filter, an optical gate and a stereo ensemble into one six-voice patch. Open Rack → 3U to edit the individual panels.

### Pluto1

[Open six Pluto1 monos](../Rack/Pluto1/Pluto1.symbiosis) and play the selected Wire track. In **Modules → Vintage circuits**, the Pluto1 VCO and VCF each offer independent Glass, Wire, Reed, Weight, Ember and Flick settings. See the [patch guide](../Rack/Pluto1/README.md) for CV routing and model limits.

### Cabinets

Open [Cabinets.symbiosis](Cabinets.symbiosis), select a track and play. To use a patch in another project, open **Instruments → Cabinets** on a MIDI track. Search by family name with **⌘F**.

The first three instruments pair separate envelopes with two gain paths. The other five use a shared pitch controller with a bank of Vesta1 oscillators. **Rack → Cables** lets you trace, mute and replace the connections. See the [Vesta1 and Pluto1 panel guide](../Rack/Panels.md) for the new layouts.

| Instrument | How it works | Play it |
| --- | --- | --- |
| **Cardea6 Brass** | A saw, a pulse, a low triangle and pink noise meet in a driven mixer. One envelope holds the body of the note and another adds a brass attack. | Overlap notes for a glide. Raise the wheel to narrow the pulse and push the mixer harder. Pressure opens the filter. |
| **Cardea6 Reed** | An octave pair feeds a ring modulator. A dry triangle starts the note just before the reed swells. | Strike harder to bring out the attack. Raise the wheel to move the upper triangle toward a saw, then press to brighten the reed. |
| **Cardea6 Tide** | Each key runs a separate filter sweep. At the end of each cycle a new held voltage moves the pan and pulse width. | Stagger the notes of a chord so the sweeps fall out of step. Move the wheel to speed them up. Pressure lifts the cutoff. |
| **Vesta1 Flare** | Two Vesta1 oscillators at concert pitch and one an octave below feed a Vesta1 VCF in ladder mode. Two Vesta1 Env envelopes shape the filter and loudness. | Slide between notes. The wheel moves the two pulse widths in opposite directions. Press for vibrato and a brighter tone. |
| **Vesta1 Tine** | Two oscillators modulate a third through its linear FM jack. One is an octave above it, the other a twelfth. | Play softly for round tines. Strike harder for a sharp hammer, press to sustain the octave modulation and lift the wheel to introduce the twelfth. |
| **Vesta1 Choir** | Two reeds pass through a moving notch. A high flute takes a separate path around the filter. | Hold a chord for the flute to come in. Raise the wheel to narrow the notch and speed up the pulse movement. Pressure moves the notch higher. |
| **[Vesta1 Brass](../Rack/Vesta1/Vesta1%20Brass.md)** | Three oscillators through a driven mixer and ladder. Vesta1 Lag staggers three envelopes. Vesta1 Prism combines them with pressure. | Play short notes, then hold a chord to hear the delayed filter sweep. |
| **[Vesta1 Orbit](../Rack/Vesta1/Vesta1%20Orbit.md)** | Six oscillators, three rows of sequenced modulation, fixed filters and a parallel spring return. | Hold a note for three cycles. Change Relay Depth to hear how much movement comes from the sequencer. |

Choose **[Consus7](../Rack/Consus7/README.md)** in Instruments for a four-voice modular patch. Hold a chord and change the Stage controls to move the parallel formant filter.

Search **Instruments** for **[Fons4](../Rack/Fons4/README.md)** to play the pin matrix. Open **Rack → 3U**, hold a note and drag the joystick. Add a green pin at N6 for a slow filter sweep.

For live switching between two analog circuits, search **Instruments** for **[Cardea6](../Rack/Cardea6/README.md)**. In **Rack → 3U**, hold a note and click **Matrix** or **Wire** on the panel. The switch preserves the note and the modulation assignments.

For a West Coast cabinet, search **Instruments** for **[Pales3](../Rack/Pales3/README.md)**. Its separate project puts four low-pass gates, five stages of timbre modulation and a 16-band spectral processor under keyboard control. Hold a key and move the wheel. Switch to **Rack → 3U** for the silver panels.

#### Eight modules to reuse

Find **Vesta1 Steps**, **Vesta1 Relay**, **Vesta1 Cycle**, **Vesta1 Lag** and **Vesta1 Prism** in **Modules → Envelopes and LFOs** and the other three in **Modules → Vintage circuits**. Each works on up to eight voices. The small graphs show how the knobs shape the signal. They leave out the changing voltages at the native jacks.

- **Vesta1 Steps** clocks three rows of eight signed CV settings together. Its Cycle pulse advances another module when the pattern wraps.
- **Vesta1 Relay** selects one of three CV inputs. It also routes Send to the corresponding output.
- **Vesta1 Lag** opens two gates after independently chosen delays. Series mode adds the first interval to the second. Reset cancels pending gates.
- **Vesta1 Prism** adds four signed CV signals and a bias. Use Sum and Inverse to sweep two destinations in opposite directions.
- **Vesta1 Triad** takes **Pitch** in octaves. **Bend** moves all three outputs by the number of semitones set on the panel per unit of CV. **B TUNE** and **C TUNE** set intervals. **DETUNE** shifts B down and C up in cents, and **Spread** adds 50 cents at +1. Patch **Width** to several PWM inputs for one shared sweep.
- **Vesta1 Cycle** rises on a gate or trigger. **Gate** holds at the peak until release, **One shot** completes both stages, and **Cycle** repeats while held. A trigger alone plays a complete shot. **Time** at +1 runs 16 times faster, −1 runs 16 times slower. **Inverse** is the negative envelope. **End** sends a one-sample pulse each time the release finishes.
- **Vesta1 Mix** mixes four stereo inputs. **Clean** takes the sum before saturation and output level. **Drive** adds up to 12 dB at +1, **BIAS** changes which side rounds off first and **Inverse** flips the polarity of **Out**.
- **Vesta1 VCA** pairs a linear amplifier with an exponential one. Both pass A until you plug a second sound into B. Raise **B** to hear the second path. **Lin** and **Exp** default to full gain and close at zero. **Linear** and **Curve** let you take either signal before the pan control.

Try a change on **Cardea6 Tide**. Mute the cable from Vesta1 Cycle’s **End** to the noise module’s **Clock**. Pan and pulse width now follow the noise module’s own clock. Unmute it to bring each change back to the bottom of the filter sweep.

#### Building another factory patch

[Enceladus](../src/rack/devices/cardea6/patches.zig) and [Pleiades](../src/rack/devices/vesta1/patches.zig) are working examples. Give each part a local name, set its knobs by their panel names and list the cables by their jack names. The first part receives notes, the last supplies audio and `.under = true` puts a part on the second row. [Voice.build](../src/app/voice.zig) checks the settings, jack types and duplicate cables at compile time. Adding a patch needs no changes to the audio callback.

The [device definitions](../src/rack/devices/vesta1/utilities.zig) and [panels](../src/app/ui/gauge.zig) share the same curve calculations. Run `zig build test-app -- cabinet` to exercise the controls, routing, browser and saved projects. Set `SYMBIOSIS_WRITE_CABINETS=1` for the showcase test to regenerate the example project.

### Coral Reef

![Coral Reef in the rack](../src/app/assets/reef.png)

Twelve oscillators run at the top, one for each note of the scale, and below each of them a divider halves it for every octave. Behind every key stand an envelope and a filter of its own, so no key is ever taken away to serve another one: all the keys of a piano sound at once. The octaves of a note never beat against each other, and different notes do, as far as **DRIFT** says.

- **WAVE** is a saw, a square, a pulse whose **WIDTH** the slow wave moves by **PWM**, or a triangle.
- **TEMPER** tunes the twelve: in even steps, with pure thirds or pure fifths over C, in quarter-comma meantone, or as Werckmeister did. With all but the first, only C stays where it was.
- **PEAKS** mixes in three narrow bands above **PEAK HZ**, which wander up and down by **SWEEP**.
- On a keyboard with per-note pressure, press a held key to open its filter. For a layered sound, run three instances in parallel with different waveforms and tunings.

### Drums

[![Drum Station with the pad map, mixer, effects and Wolf 16](DrumStationStrip.png)](DrumStation.md)

Click a [Drum Station](#drum-station) pad to play it and show its settings. The arrows put another synth on it or leave it empty. **LEVEL** and **PAN** belong to the pad. A hit silences the other pads with the same **CHOKE** number, as a closed hi-hat does with an open one. The pad mixer’s **ATTACK** and **SUSTAIN** shape the strike and tail of samples and synths. Old kits keep General MIDI aliases until you load a sound on the corresponding upper pad.

Open **Drums → Drum synths** for all 94 voices. [Studio 94 and Circuit 16](../Instruments/Drums/README.md) are ready to play. **TOUCH** opens the large step buttons. On drum-only tracks, [Chrono](ChronoDrums.md) shows rhythm and groove tools. Several of the original voices began as independent plug-ins.

| Synth | Sound |
| --- | --- |
| [LPG Kick X1](https://github.com/deastrobooking/VAMPYRE) | Kick on a low-pass gate |
| [Skin Snare P1](https://github.com/deastrobooking/Snare), [Analog Snare X3](https://github.com/deastrobooking/DARK_WIZARD) | Snares |
| [Analog Clap X1](https://github.com/deastrobooking/Monster_Clap) | Clap of up to twelve layers |
| [Analog Hat X2](https://github.com/deastrobooking/MONSTER_HAT) | Closed and open hi-hat in seven flavours |
| [Chip Drum E1](https://github.com/deastrobooking/BUTTERFLY-SNARE), [FM Drum E2](https://github.com/deastrobooking/BUTTERFLY_FM), [Arcade FX E1](https://github.com/deastrobooking/BUTTERFLY-FX) | Sound chips: whole kits, four-operator FM, arcade effects |
| [Impact E1](https://github.com/deastrobooking/TON_618), [Impact E2](https://github.com/deastrobooking/Neutron_Death) | Impacts |
| [Animal FX E1](https://github.com/deastrobooking/TREEOFLIFE) | Animal voices |
| [Water P1](https://github.com/deastrobooking/Water_Temple), [Stone P1](https://github.com/deastrobooking/STONE_TEMPLE) | Water and struck stone |
| [Drum Bank E1](https://github.com/deastrobooking/BUTTERFLY_NEST) | Choose among 28 drum voices with **MODEL**, including struck objects, a plucked string, a bongo and analog drum kits. Box Elder has the same 28 voices and an output filter |
| [Wolf 16](https://github.com/deastrobooking/Wolf-16-Sampler) | A sampler with eight original sounds, fifteen Grain drums and your own samples |
| Analog Kick X1, Analog Snare X1, Analog Hat X1 | Compact vintage voices with pitch and decay. Shape the beater, snare snap or metallic partials |
| FM Kick E1, FM Snare E1 | Tune the body with **ROOT**, **OCTAVE** and **CENTS**. Set the attack with **FM**, **RATIO** and **FM MS** |
| Skin Drum P1 | Modeled tom, snare or bass drum. Adjust strike position, stick hardness and decay |

Three more are [physical models](#strings-pipes-and-things-that-are-hit) and have no original: **Membrane P2**, a drum skin, **Cymbal Gong P1**, cymbals and gongs, and **Shaker P1**, things that are shaken. **Scorpion** adds up to eight tones that fall and fade, each in its own time, and folds them together. **TONES OF** lays them as those of a string, a skin, metal or glass. It makes kicks, toms, cowbells and hats, and much between them.

**Your own samples:** drop them on the pads or on a Wolf 16, or open them with **LOAD**. On a pad, several files fill the pads that follow. Besides sound files it reads the raw `.brr` blocks of the console.

- A click on the waveform plays it. The red part is what lies between **START** and **END**.
- The first sample turns **DROP** and **DRIVE** off and **SUSTAIN** and **CUTOFF** all the way up, so that you hear it as it is. The next ones leave the knobs alone.
- On a pad, a sample plays to its end. Off the pads, it ends with its key, unless you switch **ONE SHOT** on.
- On a pad, on the drum lane or with a **KEY** of its own, a Wolf 16 plays every note at the pitch of the sound itself. **TUNE** moves that.
- Samples are played in stereo, or in mono if both sides are the same. They are up to 30 seconds long, or about 15 at 96 kHz.
- Eight voices take 1.2 to 2.2 % of a processor core on an M-series Mac, depending on the model and the pitch.
- **MODEL** chooses the machine that a sound seems to come from. The designs use techniques from several generations of sampler hardware. On **Studio 16**, **Punch 12**, **Pocket 8**, **Variable** and **Snap 8**, **DRIVE** precedes conversion, **BITS** can lower the bit depth to four and **CRUSH** slows the clock down to 4 kHz.

| Model | How it plays |
| --- | --- |
| Console 4 | Squeezed to four bits per step, as in the original. What Wolf 16 began with |
| Clean 16 | The sound as it came, in sixteen bits. Higher and lower notes stay free of false tones |
| Home 8 | Eight bits, each frame held until the next, behind a gentle low pass |
| Beat 12 | Twelve bits at 26 kHz. A higher or lower pitch leaves frames out or says them twice |
| Rack 12 | Twelve bits, with a steep filter that follows the pitch, so that low notes are dark |
| Early 8 | Eight bits that are finer where the sound is quiet, with a filter that follows the pitch |
| Studio 16 | 44.1 kHz, up to 16 bits, interpolated output and four-pole filtering |
| Punch 12 | 26.04 kHz, up to 12 bits, held output with converter mismatch and four-pole filtering |
| Pocket 8 | 16 kHz, up to 8 bits, held output with stronger mismatch and two-pole filtering |
| Variable | Up to 48 kHz and 4–16 bits with a two-pole filter |
| Snap 8 | 26 kHz and eight bits that are finer where the sound is quiet, held, behind a four-pole filter. Short and hard |

**Loops:** **LOOP** goes round between **L FROM** and **L TO** for as long as a key is held, **Forward** or **To and fro**. **L FADE** blends the end of the loop into its beginning. Without a fade, Wolf 16 looks for a place nearby where nobody hears the seam. If a file says where its loop is, Wolf 16 takes that over and switches **LOOP** on. A click on a pad plays its sound once.

**One instrument from many sounds:** drop several files or a folder on a Wolf 16 on a MIDI track. Every sound gets its own keys. Which ones, it reads from the file, or from its name: `Piano C3 v2.wav` is the second of the layers at C3, and `rr1`, `rr2` take turns. Without either, it listens for the pitch. **KEYS** shows who has which keys and how hard they have to be struck. Drag the edges and the middle to change that, **ROOT** moves the key at which a sound plays as it is, and **×** takes it out. There is room for 128 sounds.

- The project keeps the samples, so it does not need the files any more. It keeps them in sixteen bits beside the squeezed blocks, which makes it larger. A sample that was saved by an earlier version, or read from `.brr` blocks, only has its four bits, under every model.

### Sample Keys: your own sounds on the keys

![The page of Sample Keys E1, with a sound in the green display, knobs, the map and the keys](../src/app/assets/sample-keys.png)

**Sample Keys E1** turns recordings into an instrument with up to sixteen voices. Load it from **Instruments**, then click its display or **EDIT** for the whole page.

- **One sound:** drop it on the device or press **LOAD**. It is tuned to the cent by listening, trimmed, and gets a loop if it holds its tone.
- **Many:** drop several files or a folder. Names such as `Piano C3 v2.wav` place them by note and strength, and the others go where they are heard to belong.
- **One more:** press **ADD**, or let it go over the map or the keys. Over a key, it lands in the octave of that key. All sounds then share out the keys anew.
- **Instruments of others:** `.sfz` and `.multisample` files go on a MIDI track, beside the tracks or on the device. A line says what was left out.
- **REC:** waits for the first note at **Sample in**. If nothing is plugged in there, it connects the first audio input. Play one note and press **STOP**. It lies on its key at once, and the next recording joins it.

**The display** shows the chosen sound. Drag the flags at the top for the loop, and the ones at the bottom for the beginning and the end. **LOOP SEAM** draws the place where the loop closes. A smooth line has no click. The keys below the display:

| Key | What it does |
| --- | --- |
| **TUNE** | Listens again for the pitch |
| **ROOT**, **CENT** | Move the sound by half a step or by a cent, up with **+** |
| **TRIM** | Cuts the silence at both ends |
| **FIND LOOP** | Takes the best loop, and with every further press the next best |
| **ONE PITCH** | Every key plays it as it is, for drums and noises |
| **SPREAD** | Gives each sound the keys up to the middle between its neighbors |

**The map** lies above the keys. Drag the sides of a field to change its keys, its top and bottom for how hard they have to be struck, and its middle to move it. A short mark shows the key that plays it as it is. Strike a key with the mouse further down for a harder note. That also chooses its sound.

**STRETCH** decides what other keys do to a sound. **As tape** plays it faster or slower. **Same length** keeps its time, and **Same voice** its vowels too, which suits singing and winds. Both work best with one note at a time in the sound. **SPEED** sets how fast they go through it, and at zero they stand still.

**CHARACTER** chooses the converters of an old sampler, which Wolf 16 has too, and **CLOCK** slows them down.

**SAVE .SFZ** writes a text with a folder of WAV files beside it, and **SAVE .MULTISAMPLE** one file. Both hold the map, but not the knobs.

- A project keeps the sounds in itself, in sixteen bits.
- Each sound can be 30 seconds long, and an instrument can have 512. They stay in memory. A very large instrument gets fewer strengths.
- SoundFont files cannot be read yet.

What it took from older sampling keyboards, and the free instruments it was tried with, is in [Sampling keyboards](SAMPLING_KEYBOARDS.md). Nobody has judged its sound by ear yet.

### Drum circuits

![Eight drum modules in housings of different decades, and the drum machine Barnyard with its step grid](../src/app/assets/drums.png)

Find the circuit-modeled drums on the **Drums** shelf. Each is an instrument for a track, a pad in Drum Station and a module with jacks. How they work is in [Drum modules](DRUM_MODULES.md).

| Module | What you hear |
| --- | --- |
| Kick Trio X1 | Three kicks. **Struck** booms, **Bent** knocks and **Tight** is short and exact. **HOLD MS** keeps the pitch up before it falls |
| Bell Rim X1 | A cowbell, a rim shot and a snare. **SPREAD** moves their two tones apart |
| Fold FM E1 | Metal, wood and lasers. **RATIO** and **INDEX** choose which, **FOLD** makes it harder |
| Sweep Tom X1 | An electronic tom of the eighties |
| Disco Tom X2 | Disco toms and lasers. **LFO HZ** goes up to 2 kHz |
| Resonant X1 | A dark drum with a filter that howls and tears |
| Noise Drum X1 | A tone with wind in it. Slow wind rattles, fast wind hisses |
| Tube Drum X1 | A tube that starves. It chokes on loud hits and recovers over **BACK MS** |
| Metal Fold X2 | Six oscillators into a folder. **SPREAD** takes them from a tone to clang |
| Chip FM E3 | Eight sounds of an FM chip, from kick to clang, with the rough output of an old console |
| Chip Metal E1 | Hats, a cymbal and a snare from such a chip |
| String Drum P3 | A skin or a stiff bar. **STRETCH** moves the overtones apart, **PLACE** is where it is hit |

- **Every one has the same jacks:** **Notes**, **Gate**, **Velo** and **Pitch**. A gate strikes it, and without a cable in **Velo** the height of the gate is the force.
- Set **KEYS** to **Follow** to play melodies on it. On **Fixed**, every note has the pitch of the knob.
- Each comes in a housing of its time. [**SKIN**](#skins) puts another one over it, or takes it off.

**Millipede** is the drum sequencer: eight rows of sixteen steps.

1. Drag it into the rack and connect **1** to the **Gate** of a drum, **2** to the next, and so on. **Notes** plays all rows on one cable instead, for example into Drum Station.
2. Click a step for a hit, again for a loud one, and again to clear it. Drag to draw several. A click on the name of a row mutes it.
3. **PATTERN** switches between A, B, C and D. **CHAIN** plays two or all four in turn.

It runs with the song. **SYNC** sets the length of a step, and a cable in **Clock** drives it from another module. **SWING**, **ACCENT** and **CHANCE** apply to all rows. For drum patterns in clips, with repeats and a chance for every hit, use the [pattern editor of Drum Station](#drum-station).

**Barnyard**, under [Premade modules](#premade-modules), is Millipede with eight drums and a mixer behind one panel. Connect **Out** and press play.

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

For long patterns, **RATE** on Ibex N01 and Halo N11, **SYNC** on Hourglass and Cuckoo N09, and **SPAN** on Hailstorm go up to **8/1**. Turn past **1/64** to reach **2/1**, **4/1** and **8/1**. This keeps the earlier positions available to saved presets. Symbiosis also adjusts older project automation, macro ranges and MIDI mappings to keep their timing.

### Zones: splits and layers

![Zones with three instruments: a bass below middle C, an FM synth above it, and a sampler that is switched off](../src/app/assets/zones.png)

Put **Zones** from the browser on a track, and the instrument that is there becomes layer A. **+ LAYER** on another line makes that line wait: double-click an instrument in the browser, or drop an instrument or a sound on the line. Plug-ins work as layers like everything else.

- **LOW** and **HIGH** say which keys a layer plays, and **SOFT** and **LOUD** how hard they have to be struck. **SHIFT** moves its notes by half steps. Drag the numbers like knobs. Clips, macros and MIDI controls can move them too.
- The letter in front of a line switches the layer off and on. **×** removes it.
- **WHO PLAYS** decides what happens where layers overlap: all of them play, they take turns, chance picks one, or only the first one plays.
- A note always ends in the layer in which it began, whatever you turn in between.
- **Blend** stands behind the layers and sets the level and the side of each one.

In the rack, each zone is a jack with notes, so it can also lead to a MIDI effect, or to other zones if four are not enough. An instrument that you put on the track in the usual way replaces all layers.

## Audio effects

Double-click [Pedalboard](EffectPanels.md#board_split) in **Audio effects → Pedalboard** to build a [dual amp board](../src/fx/Pedals/README.md) on the selected track. In the rack, set NEXT to **B In** and double-click a fuzz, then select **Loop A** and add a modulation pedal. Compare both sounds by turning MIX on Board Return. Set NEXT back to Auto for normal placement.

Open **Audio effects → Pedalboard → 70s** for [eight stompboxes](EffectPanels.md#70s-pedals). Drag Wah701 to the left of Fuzz701 for a sweep that follows the original attack. Reverse them to filter the harmonics after clipping. Click the silver footswitch to switch a pedal out. All eight pedals report 23 frames each for delay compensation. See the [circuit and control guide](../src/fx/Pedals/70s/README.md).

In **Audio effects → Pedalboard → Modern**, add [Cinder X](EffectPanels.md#cinder_x) and [Spiral D2](EffectPanels.md#spiral_d2). Try **Copper Crown** and **Echo Lace**, then add [Velvet Sky 80](EffectPanels.md#velvet_sky80) from **80s FX**. The [Neon Current starter](../src/fx/Pedals/Modern/README.md) has all three wired and ready to play.

Open **Audio effects → 80s FX** for the [thirteen stereo processors](EffectPanels.md#80s-fx). The [rack guide](../src/fx/80s/README.md) explains the routing, the 40 built-in presets and the fourteen programs in ECOFX 4. The same settings work in both Wide and 3U layouts.

For an echo that leaves space for the attack, start with [Tide Relay 80](EffectPanels.md#tide_relay80). Set **MODE** to Dynamic, **ROUTE** to Output and **MIX** to 30%. Raise **DUCK** and listen to the level of the repeats as the input decays. The display follows **TIME MS** or the selected division when **SYNC** is on. **HLD** lights while the buffer is held.

Full-size panels appear in the [effects gallery](EffectPanels.md). Select a linked device name in the table to see its controls.

[Compressors](EffectPanels.md#compressors) · [Preamps](EffectPanels.md#preamps) · [Reverbs](EffectPanels.md#reverbs) · [Delays](EffectPanels.md#delays)

| Effect | What it is | What it does |
| --- | --- | --- |
| Peaks E08 | 8-band EQ | Bands of any type, with cuts of 12 or 48 dB per octave. **MODEL** turns its bells and shelves into one of eight [old equalizers](#old-equalizers) |
| Rivers E03 | 3-band EQ | With a switch to cut each band, and the same eight [old equalizers](#old-equalizers) |
| Passive E12 | Passive E12 | [One network for all of its knobs](#compressor-equalizer-and-what-listens-to-the-spectrum), so that lifting and cutting the bass at once does something of its own |
| Causeway E15 | Fixed filters | Twelve narrow bands sit between a low pass and a high pass. Each has a level control. A **PATTERN** plays the bands one after the other, free or in time with the song |
| Cube E16 | Filter cube | [Eight filters at the corners of a cube](#cubes-bands-bits-and-memory), and a point that moves between them |
| Bands E17 | Tuned bands | [Sixteen bands that ring](#cubes-bands-bits-and-memory), tuned to a chord, and that can trade their loudness |
| Moon Tide E14 | Moving filter | Moved by the level of the sound and by a slow wave |
| [Compass D16](EffectPanels.md#utility) | Level and width | Level, width, side, mono bass, swapped or inverted channels |
| [Boa D01](EffectPanels.md#compressor) | Compressor | [Presses what is loud, or lifts what is quiet](#more-compressors), and the other way round. With a jack for a side chain, and one that sends what it does as CV |
| [Vintage D02](EffectPanels.md#vintage_comp) | Vintage compressor | [Five kinds of compressor](#compressor-equalizer-and-what-listens-to-the-spectrum): transistor, optical, tube, VCA and diodes |
| [Dual Comp D03](EffectPanels.md#dual_compressor) | Two compressors | [One after the other, or side by side](#more-compressors), each of any of those five kinds |
| [5-Band D04](EffectPanels.md#five_band_comp) | 5-band compressor | [A compressor of another kind for each band](#more-compressors) |
| [Spectral D05](EffectPanels.md#spectral_comp) | Spectral compressor | [Evens out a thousand narrow bands](#more-compressors), or gives a sound the balance of another |
| [Ducker D07](EffectPanels.md#drawn_ducker) | Drawn ducking | [Pulls the sound down along a curve that you draw](#more-compressors), with the beat, a kick or a gate |
| [X_01 Procyon](EffectPanels.md#procyon) | Many-curve VCA | [Eight curves and overtones of one kind](#compressors-named-after-stars) |
| [X_02 Sirius](EffectPanels.md#sirius) | Feedback FET | [Very fast, and hears its own output](#compressors-named-after-stars). With all buttons in |
| [X_03 Polaris](EffectPanels.md#polaris) | Bus glue VCA | [Holds a bus together](#compressors-named-after-stars), and lets go of hits sooner than of long passages |
| [X_04 Regulus](EffectPanels.md#regulus) | Tilted-key VCA | [Does not let the bass decide](#compressors-named-after-stars) |
| [X_05 Scorpius](EffectPanels.md#scorpius) | Optical tube | [A light cell that glows on](#compressors-named-after-stars), and a triode |
| [X_06 Altair](EffectPanels.md#altair) | RMS VCA | [Lets the front of a hit through](#compressors-named-after-stars), and is quicker the louder it is |
| [X_07 Spica](EffectPanels.md#spica) | Lookahead clean | [Adds nothing of its own](#compressors-named-after-stars), with hold, range and a look ahead |
| [X_08 Algol](EffectPanels.md#algol) | Variable tube | [Four kinds of tube](#compressors-named-after-stars) and six fixed times |
| [X_09 Capella](EffectPanels.md#capella) | Diode bridge | [Thick, with steel behind it](#compressors-named-after-stars) |
| [X_10 Canopus](EffectPanels.md#canopus) | Power tube sag | [Its supply gives way](#compressors-named-after-stars) under a loud sound |
| [X_11 Deneb](EffectPanels.md#deneb) | Germanium | [Dark and soft](#compressors-named-after-stars) |
| [X_12 Arcturus](EffectPanels.md#arcturus) | Zener limiter | [Hard and bent](#compressors-named-after-stars), for rooms |
| [X_13 Perseids](EffectPanels.md#perseids) | Drum compressor | [Say which drum it is](#compressors-named-after-stars), and choose any star to do the work |
| [X_14 Almanac](EffectPanels.md#almanac) | Instrument comp | [The same for 24 instruments](#compressors-named-after-stars), from voice to horns |
| [Pebble D06](EffectPanels.md#river_stone) | Peak smoother | [Turns down only the tones that stick out](#compressor-equalizer-and-what-listens-to-the-spectrum), or those that a second sound needs |
| [Airlock D08](EffectPanels.md#gate) | Gate | With the same two jacks |
| [Firmament D09](EffectPanels.md#limiter) | Limiter | Looks 1.5 to 6 ms ahead, so nothing passes **CEILING**. With **PEAKS** on **Between**, neither does what the wave does between two samples. **AUTO** lets go quickly after a single peak and slowly in a loud passage, and **SPLIT** takes more from the band that causes a peak |
| [Chimera D12](EffectPanels.md#multiband) | 3-band compressor | Presses each band down from above and lifts it from below |
| [Stampede D13](EffectPanels.md#drum_bus) | Drum punch | Drive, crunch, transients and a low boom |
| [Finch D10](EffectPanels.md#microdynamics) | Microdynamics | Makes starts and tails stronger or weaker, in nine bands by themselves. **DELTA** plays only what it changes |
| [Timber D11](EffectPanels.md#clipper) | Clipper | Cuts peaks off at **CEILING**, and **KEEP** holds on to the detail that rides on top of the bass |
| Bedrock E18 | Bass management | A subsonic cut, mono below a chosen pitch, overtones and an octave below, and turned phases that even out a lopsided wave |
| [Tidemark D14](EffectPanels.md#loudness) | Loudness meter | Loudness in LUFS, its range, the true peak, and how alike the two sides are |
| [Hush D18](EffectPanels.md#denoiser) | Noise reduction | Takes steady noise out of a recording: hiss, a fan, and with **WHAT** at **Hum too** also mains hum |
| [Conflux X01](EffectPanels.md#console) | Console | An amplifier for every track, a supply that they share, and the amplifier and transformer of the bus |
| [Glowworm X02](EffectPanels.md#preamp) | Preamp | [Thirteen circuits](EffectPanels.md#preamp), from a triode to discrete transistors, one to three in a row, between two transformers |
| Lodestone X03 | Tape machine | Three kinds of tape at five speeds, with wow, flutter, hiss and age |
| [Transient D15](EffectPanels.md#transient) | Attack shaper | Makes the start of a sound stronger or softer. **Hit** sends a signal at each start |
| [Color X13](EffectPanels.md#color) | Tubes and iron | Tubes, transistors and transformer iron, in eight models |
| Hearth X04 | Saturation | Eight curves, from a warm one to folds and a hard clip |
| Kiln X22 | Clean saturator | [Adds only what it changes](#a-saturator-that-leaves-the-sound-alone), for voices, buses and mixes. Keeps the bass clean and lets you hear the change alone |
| Dragon X05 | Drive and fuzz | Overdrive, distortion and fuzz with tone controls |
| Pedals X06 | Circuit pedals | [Six drive and fuzz pedals](#pedals-amplifier-and-cabinet), each solved as its circuit |
| Tube Amp X07 | Amplifier | [Six kinds of amplifier](#pedals-amplifier-and-cabinet), with the tone network solved and a supply that sags |
| Cabinet X08 | Speaker cabinet | [Six boxes and three microphones](#pedals-amplifier-and-cabinet) that you move |
| Buttes X18 | Two guitar amplifiers | [Two heads side by side](#two-amplifiers-at-once), in mono or with a cabinet on each side, built from the parts of fifteen amplifiers |
| Whales X19 | Two bass amplifiers | [The same for bass](#two-amplifiers-at-once), with lows and highs through different heads if you like |
| Wildfire X09 | 3-band drive | [Bends bass, middle and treble each for itself](#compressor-equalizer-and-what-listens-to-the-spectrum), and can follow how loud they are |
| Crusher X10 | Fewer bits | Fewer bits and fewer samples |
| Bit Logic X11 | Bit logic | [Treats each sample as eight bits](#cubes-bands-bits-and-memory), and turns, swaps and compares them |
| Garnet X20 | Wave grinder | [Holds, swaps, turns or replaces the single waves of a sound](#five-gemstones) without making it longer |
| Regolith X12 | Noise and grit | Noise or a tone that roughens the sound |
| Fold X15 | Wave folder | [Turns the tops of a wave back on themselves](#west-coast-and-undertones), so that a plain tone grows overtones |
| Lumen E19 | Low-pass gate | [Opens and darkens as one thing](#west-coast-and-undertones), and rings out like something that was struck |
| Flock M01 | Chorus | Chorus, string ensemble, vibrato, a wide one that hardly wavers, and a choir of several voices |
| Binary M02 | Chorus | Two clocked bucket-brigade delays for stereo chorus or ensemble |
| Grass M08 | Modular chorus | [Two choruses that you build from parts](#two-choruses-and-two-flangers): chips, tape or coils, five kinds of motion and four ways to wire them |
| Jetstream M03 | Flanger | Classic, through zero, or rising or falling without end. Free or in time with the song |
| Twin Jets M09 | Dual flanger | [Two flangers after five old machines](#two-choruses-and-two-flangers), behind each other, side by side or feeding each other, with a tape that goes through zero |
| Mercury M04 | Phaser | Up to twelve notches |
| Vane M05 | Pan and tremolo | Free or in time with the song |
| Maple M06 | Turning speaker | A horn and a drum that turn before two microphones, each with its own weight. A gate on **Fast** speeds them up |
| Steps M07 | Drawn steps | [Sixteen steps that you draw](#time-that-is-drawn-stopped-and-held) move the level, a filter, the place or the drive |
| Warble M10 | Tape transport | [Only the movement of a tape machine](#a-tape-that-wobbles): wow, flutter, scrape, snags and holes, the same on every track that shares a reel |
| Doppler P01 | Frequency shift | Shifts every overtone by the same number of hertz, or rings |
| [Valley T01](EffectPanels.md#echo) | Echo | In time or free, ping pong, worn tape, and ducked by the sound itself |
| [Binary T02](EffectPanels.md#twin_delay) | Delay | A time of its own for each side, as a clean, tape, bucket brigade or sampler delay. **HOLD** keeps what is in it, and it can play backwards |
| [Pollen T03](EffectPanels.md#pollen) | Grain echo | Plays short pieces of what it heard again, each from a moment, at a pitch and on a side of its own. **CHORD** keeps scattered pitches in tune, **GLIDE** bends each grain, **FLOCK** has them follow one another in waves, and **FREEZE** holds the sound and goes on over it |
| [Canyon T04](EffectPanels.md#echo_canyon) | Tape head echo | [Four heads on a tape or a drum](#three-more-echoes). Turning the time bends the echoes, and **STOP** drags them down |
| [Cricket T05](EffectPanels.md#cricket) | Multitap echo | [Up to 32 taps in a pattern](#three-more-echoes) |
| [CL1 Repeat](EffectPanels.md#cl1_repeat) | Spectral repeat | Listen to a track and hold one band or the whole signal. |
| [CL1 Memory](EffectPanels.md#cl1_memory) | Three-band repeater | Give each frequency range its own timing, direction and level. |
| [Rev](EffectPanels.md#rev) | Neural room | Size the room and choose separate wall, ceiling and floor materials. |
| [Mimic T06](EffectPanels.md#mockingbird) | Pitch echo | [Answers in another voice](#three-more-echoes): climbing, in chords or backwards |
| [North P07](#north-p07) | Chromatic tuner | Measures a single note, shows its frequency and cents from the target, and sends pitch, gate and error to the rack |
| Starling P06 | Sound to notes | [Hears the notes in a sound](#notes-from-a-sound) and plays a MIDI track with them |
| Concord P16 | Pitch mapping | [Moves the notes inside a chord, a loop or a mix](#pitch-mapping) to a scale, the song's chords or what another track plays |
| [Temple R01](EffectPanels.md#reverb) | Reverb | Up to a minute long, and **FREEZE** holds it |
| [Basin R03](EffectPanels.md#great_basin) | Decay EQ hall | Bass, middle and treble each last as long as you say, up to a minute. The first echoes are those of a room of your size and walls |
| [Cistern R04](EffectPanels.md#cistern) | Vintage tank | The tank of early digital reverbs, at the sample rate and word length of its time if you like |
| [Glacier R05](EffectPanels.md#frozen_lake) | Metal plate | A sheet of steel, aluminum, brass or gold, with a driver and two pickups that you move |
| [Spring R06](EffectPanels.md#hot_spring) | Spring tank | Four springs that chirp. A pulse on **Kick** hits the tank |
| [Freeze R09](EffectPanels.md#spectral_freeze) | Spectral freeze | [Holds, blurs and delays a sound frequency by frequency](#time-that-is-drawn-stopped-and-held) |
| [Fossil R07](EffectPanels.md#fossil) | Convolution | Eight built-in spaces, or any sound file as one |
| [Sapphire R10](EffectPanels.md#sapphire) | Around the head | [Puts a sound anywhere around you](#five-gemstones), for headphones, and lets it circle, swing or fly past |
| [Caves R02](EffectPanels.md#crystal_caves) | Reverb | 14 rooms from [Caves R02](https://github.com/deastrobooking/Crystal-Caves), among them halls, plates, a spring and a neural one, with shimmer, freeze, gated and reversed tails, ducking, dynamics and EQ |
| [Wolf Echo R08](EffectPanels.md#wolf_space) | Echo and reverb | The 16-bit memory echo and the reverb of [Wolf 16](https://github.com/deastrobooking/Wolf-16-Sampler) |
| [Rattle T07](EffectPanels.md#beat_repeat) | Stutter | Repeats slices in time with the song. A gate on **Hold** repeats for as long as it lasts |
| [Slice X4](SliceX4/README.md) | Four-lane clip reslicer | Cut a clip at transients or capture live audio. Lock the slice, pitch, roll, filter, spectrum and effects on individual steps. |
| [DICE T11](EffectPanels.md#dice) | Modular stutter | [Throws repeats at places of the song or by cable](#dice), in drawn steps, with five dice that change them |
| [Scramble T08](EffectPanels.md#memory_scramble) | Memory scrambler | [Puts pieces of the sound in the wrong places](#cubes-bands-bits-and-memory), by chance but always the same way |
| [Bender T09](EffectPanels.md#time_bender) | Time bender | [Half speed, backwards, tape stop and scratch](#time-that-is-drawn-stopped-and-held), and back in time afterwards |
| [Ricochet T15](EffectPanels.md#ricochet) | Bouncing echo | [A run of echoes](#ricochet-flecks-and-grain) with shorter or longer gaps, ending on the chosen division |
| [Flecks T16](EffectPanels.md#flecks) | Micro splicer | [Tiny cuts and pitched pings](#ricochet-flecks-and-grain) with a new Position signal on each strike |
| Wind Harp P02 | Tuned strings | Five strings that the sound makes ring. **Pitch** plays them |
| Cobweb P03 | Singing strings | Up to sixteen strings on one bridge that sing along with what they hear, as in a sitar or a piano with the pedal down. **BUZZ** lets them rattle on the bridge |
| Shell P04 | Resonant body | A string, beam, marimba, membrane, plate or pipe that the sound strikes. **Pitch** plays it |
| Larynx P05 | Vocoder | Up to 40 bands. **Voice** speaks through **In**, through noise or through its own saws |
| Magpie P09 | Vintage vocoder | [Four banks of bands and carriers of its own](#voices), with an ensemble behind them. It can play the chords of the song |
| Howler P10 | Modular talk box | [A driver, a tube, a mouth and a microphone](#voices). A voice moves the mouth, or a phrase in time with the song |
| Utterance P14 | Talking toy | [Says a voice again as an old speech chip would](#voices), or says and spells the song's lyrics in time |
| Narrator P15 | Spoken voice | [Says the song's lyrics in a clear voice](#voices), a word or a line at each step |
| Philomel P11 | Voice tuning | [Sings a voice in tune](#voices), hard or unnoticed, by a scale, the chords of the song or a cable, and changes the size of the throat |
| Chorale P12 | Harmony singers | [Up to four more singers](#voices) for one voice, each in the key and with a throat of its own |
| Kelpie P13 | Voice disguise | [Robot, growl, whisper or talking chip](#voices), with the words left as they are |
| Still D17 | Voice care | [Rides the level](#voices), and holds back sharp consonants, breaths and pops |
| Foghorn X21 | Voice from afar | [Telephones, radios, a megaphone and a station](#voices), each with its own noise |
| Amethyst P08 | Spectral cross | [Makes one sound out of two](#five-gemstones), or moves the voice of one and leaves its notes |
| Box Elder X16 | Whole chain | The ageing, crossed modulation, filter, delay and reverb of [Box Elder](https://github.com/deastrobooking/Box_Elder)'s drums |
| Flux X14 | Whole chain | The chorus, echo, reverb and distortion of [Z1](https://github.com/deastrobooking/Z1) |

A return track is a good place for a reverb or a delay. Turn its **LEVEL** or **MIX** all the way up there.

### North P07

Search for **tuner** or open **Audio effects → Pitch and resonance → North P07**. Drag it onto a track or into the rack. Play one note at a time and let the attack settle.

![North P07 in the rack. The 109.21 Hz input is 12.5 cents flat of the A2 string at 110 Hz.](../src/app/assets/tuner.png)

- **Guitar or bass** — On an audio track, choose the instrument’s input under **FROM** in **DEVICES**. Set **MONITOR** to **On**, or use **Auto** and arm the track. Place the tuner before distortion, chorus or delay. Choose **Guitar**, **7 string**, **Drop D**, **DADGAD**, **Open G**, **Open D**, **Bass**, **Bass 5** or **Bass 6**. There are also presets for ukulele, violin and cello.
- **Modular synth** — Connect the oscillator’s audio to **In** and use **Chromatic**. For a hardware synth, use the audio track input. Click **LOCK TO** to hold the current note while you adjust the oscillator. **TARGET** steps through fixed notes. **AUTO** returns to the nearest chromatic note or open string.
- **Tuning by ear and meter** — Click a string to lock it even when it is far out of tune. A negative reading means to raise the pitch, a positive one means to lower it. The center turns teal within two cents. The needle stops at ±50 cents and the number continues past it. **A4 HZ** changes the reference from 400 to 480 Hz in tenths, with 440 Hz as the default.
- **Quiet tuning** — **OUTPUT → Mute** silences the tuner's audio output while the meter and CV jacks keep working. Switch back to **Through** before playing or exporting. Direct monitoring on an interface is independent. **INPUT** chooses the stronger side automatically, a specific side or the mono sum. Raise **GATE DB** to exclude background noise.
- **Rack outputs** — **Pitch** follows the measured frequency in octaves relative to C4 at A4 = 440 Hz and holds the last value between notes. **Gate** is 1 while a note is detected. **Error** is zero at the target, −1 at 50 cents flat and +1 at 50 cents sharp, clipped to that range. Changing the reference changes the error while the measured pitch stays the same.

North P07 is a native Symbiosis module. It listens for a single fundamental from about 16 Hz to 4.2 kHz. Chords, beating oscillators or a loud sub-oscillator can give ambiguous readings. Isolate one string or oscillator at a time.

### The reverbs

![Basin R03 with its decay curve, Fossil with the response it plays and Glacier R05 with its sheet, Cistern and Spring R06](../src/app/assets/reverbs.png)

Five of them work in ways of their own.

- **Basin R03** is sixteen delays that feed each other. **LOW S**, **MID S** and **HIGH S** are how many seconds each band lasts, and **LOW HZ** and **HIGH HZ** are where the bands meet. The curve shows what that comes to at each frequency. **ROOM W**, **D** and **H** are a room in meters, and **EARLY** is its first echoes, worked out from where its walls mirror the sound.
- **Cistern** is the tank of two halves from Jon Dattorro's paper on reverberators. **ERA** runs it at 29.8 kHz with 16 bits, or at 20 kHz with a 12-bit converter that changes its range, and both lose the top that such machines did not have.
- **Glacier R05** builds the modes of a thin metal sheet, 512 to 2048 of them: all the low ones and a share of the high ones. Size, thickness and metal set their pitches. Moving **DRIVE** or **PICK** changes which of them you hear. A signal on **Damper** shortens the ring.
- **Spring R06** holds low notes back less than high ones, as springs do, so a click comes back as a chirp.
- **Fossil** plays a sound through the impulse response of a space. **LOAD**, or drop a file on it: up to six seconds, in stereo. The song keeps the sound itself. **LENGTH**, **FADE**, **STRETCH** and **REVERSE** reshape the response, which takes a moment to be worked out again. It adds no delay.

On one core of an Apple Silicon Mac, Cistern takes about 0.3 %, Basin R03 0.7 %, Spring R06 1 %, Glacier R05 0.6 to 2 % by its **MODES**, and Fossil 1 to 8 % by the length of its space.

### Pedals, amplifier and cabinet

![Pedals X06 with the wave of a clipped tone, Tube Amp X07 with the curve of its tone controls and Cabinet X08 with the response of its cabinet](../src/app/assets/drive.png)

Put them in this order for a guitar or a synthesizer that should sound like one.

- **Pedals X06** holds six circuits: **Mid drive** and **Uneven** with diodes around an op-amp, **Clear blend** with germanium diodes beside the untouched sound, **Hard** with diodes to ground behind a great gain, **Wall** with two clipping stages and a tone knob that leaves out the middle, and **Germanium**, a fuzz of two transistors. Where diodes or transistors bend the wave, the circuit is solved at every step, at four times the sample rate. **PICKUP** is the resistance of what plays into the germanium fuzz, which cleans up when less comes in. On one core of an Apple Silicon Mac, a pedal takes 1 to 5 % and Tube Amp X07 about 2 %. The germanium fuzz costs more, since its two transistors are solved together: about 6 % on a mono sound, and up to 27 % on two different sides full of noise.
- **Tube Amp X07** runs two to four triode stages into a tone network, two output tubes and a transformer. **BASS**, **MID** and **TREBLE** are one circuit, so each changes what the others do, as the curve shows. **SAG** lets the supply give way under loud notes. **Solid state** has transistors and no transformer.
- **Cabinet X08** is the speaker and the microphone. **EDGE** moves the microphone from the middle of the cone, **DIST CM** moves it away, **PUSH** drives the cone hard and **SPREAD** adds a second one further out on the right.

### Two amplifiers at once

![Buttes X18 with two stacks in stereo, Whales X19 with two bass amplifiers, and Buttes X18 in mono with both heads on one cabinet](../src/app/assets/twin-amps.png)

**Buttes X18** is for guitar and **Whales X19** for bass. Each holds two heads that play side by side, **A** and **B**. Click a head in the picture to see its knobs.

**MODE** decides how they are heard:

- **Mono** sends both into cabinet A. **BLEND** goes from one head to the other.
- **Stereo** gives each head its own cabinet, A on the left and B on the right. **WIDTH** brings them together.
- **Left/right** does the same, but A only hears the left side of what comes in and B only the right.

**SPLIT HZ** gives the lows to head A and the highs to head B, which keeps a bass firm under a distorted top. All the way down it is off. **DIRECT** mixes in the sound without any amplifier. If two heads sound thin together, try **PHASE B**.

| Amplifier | Circuit and response | Watts |
| --- | --- | --- |
| Prairie | Single-tone-control combo with early supply sag | 15 |
| Wheatfield | Large combo for bass or guitar | 45 |
| Salt Flat | High-headroom combo | 85 |
| Chalk Cliff | Chiming combo without feedback around its output tubes | 30 |
| Slate | Lead head designed for output-stage drive | 100 |
| Granite | Lead head with master volume | 100 |
| Lighthouse | Stiff, high-headroom output stage | 100 |
| Lava Field | Lead head with cascaded gain stages | 100 |
| Ice Shelf | Clean transistor combo | 90 |
| Old Harbor | Studio bass amplifier | 40 |
| Deep Trench | Bass head for stadiums with six output tubes | 300 |
| Peat Bog | Bass head | 100 |
| Sequoia | Heavy bass head with large transformers | 120 |
| Long Canyon | Early bass amplifier with transistors and a folded horn | 200 |
| Steel Pier | Modern bass head with transistors | 300 |

Buttes X18 offers the first nine, and Whales X19 the last six and Wheatfield.

**Build your own.** An amplifier is a set of parts, and each part can come from any of the fifteen, in both devices:

- **PREAMP**, **TONE** and **POWER** take the first stages, the tone controls and the output stage of another amplifier. **Own** goes back to what the amplifier came with. The front of the head shows the colors of all that went into it.
- **TUBES** swaps the output tubes, among six types. **BIAS** sets how much current they draw at rest.
- **SUPPLY** goes from stiff to an old rectifier tube, and **SAG** sets how far it gives way under loud notes.
- **FEEDBK** sets how strongly the output stage corrects itself. Less is looser and louder, more is tighter.
- **VOLTS** turns the mains voltage down to half, for a sound that breaks up early.
- **CAB** has ten cabinets and none at all, for a cabinet response in Fossil. **MIC** has three microphones, and **EDGE** moves them from the middle of the cone outward. **DIST CM** and **ROOM** are shared by both.

What has no effect in the current build is dimmed. An output stage with transistors, for example, has no tubes to swap.

The stages are solved in volts and amperes at four times the sample rate, from the curves of the tubes to the pull of the speaker on the output transformer. On one core of an Apple Silicon Mac, a head with tubes takes 3 to 4 % and one with transistors about 1.5 %. A head that is blended out takes nothing.

### Three more echoes

![Canyon T04 with its four heads, Cricket with its taps and Mimic T06 with the notes of its chord](../src/app/assets/echoes.png)

- **Canyon T04** keeps its tape by the length and not by the time. A change of **TIME MS** changes the speed of the motor, so what is already recorded bends until it has passed the heads, and **INERTIA** says how slowly the motor follows. A slow tape loses treble. A jack on **Speed** moves the motor from outside.
- **Cricket** puts its taps into one bar, one beat or a time of your own: evenly, rushing, dragging, by the golden ratio, at prime numbers, as a Euclidean rhythm, swung or scattered. **SHAPE** fades them in or out, **TILT** dulls or thins the later ones, and **DROP** leaves some out. The same **SEED** always gives the same pattern.
- **Mimic T06** shifts what comes back. In **Climb** every repeat goes up or down by **INTERVAL** again, in **Chord** four taps play the notes of a chord one after the other, and **Reverse** plays each echo backwards.

### Two choruses and two flangers

![Grass M08 with the strings of one machine and the scanner of another, and Twin Jets M09 with a tape and a chip side by side](../src/app/assets/sway.png)

**Grass M08** holds two choruses, **A** and **B**. **MODEL** sets the starting design. Change **LINE**, **MOTION** or **WIRING** independently. Choose **Own** to restore that part of the selected design.

| Model | Sound and motion | Line | Wiring |
| --- | --- | --- | --- |
| Big pedal | Short bucket-brigade chorus | 512 stages | One copy |
| Small pedal | Longer bucket-brigade chorus | 1024 stages | One copy |
| Poly synth | Stereo chorus with opposing sweeps | 256 stages | One copy for each side, against each other |
| Wide rack | A studio rack that widens and hardly wavers | 1024 stages | Each side also gets the other one upside down |
| Strings | Slow sway with a faster second sweep | 256 stages | Three copies, a third of a cycle apart |
| Three rack | A studio rack for guitars | 1024 stages | Three copies |
| Scanner | The vibrato of an organ: a wheel that runs over eighteen coils | Coils | One copy |
| Tape twin | A voice doubled with a second tape machine | Tape | One copy for each side |

- **SPEED** and **TIME** multiply what the machine does by itself, so 1.00 is the original. **SYNC** ties the motion to the song. **MOTION** on **Touch** follows how loud you play.
- **ROUTING** puts the two side by side, B behind A, one on each ear, or the lows through A and the highs through B, divided at **SPLIT HZ**. **BLEND** goes from one to the other. One that is blended out takes no processor time.
- A chip samples the sound at its own clock. A short one with a long **TIME** gets dull and gritty, and a long one cannot make a very short delay.
- **MIX** at 100 leaves only the copies, for vibrato. A jack on **Sway** moves both choruses.

**Twin Jets M09** does the same for flangers. **Tape TZ** has two reels that overtake each other. With **REGEN** below zero the copy is upside down, and where the reels meet, nothing is left. That needs 2.7 ms, which Symbiosis makes up for on the other tracks. **ROUTING** has series, parallel, one on each side, and **Cross FB**, where each feeds the other. **STEREO** moves the right side later than the left one, **LOW CUT** keeps the bass out of the feedback, and **ENV MOD** lets loud notes push the sweep.

The **Poly synth** rates and delays use [published chorus measurements](https://github.com/pendragon-andyh/Juno60). The remaining settings were chosen by ear. Direct hardware comparisons remain open.

### A tape that wobbles

![Warble M10](../src/app/assets/warble.png)

**Warble M10** is the part of a tape machine that moves the tape, without its sound. For the sound of the tape itself, put **Lodestone X03** in front of it and turn the **WOW** and **FLUTTER** of Lodestone down.

- **WOW** is the slow sway and **FLUTTER** the quick shiver, both in cents. The depth stays the same when you change **WOW HZ** or **FLUT HZ**. **SYNC** ties the sway to the song.
- **SHAPE** says what goes around: a reel that is off its centre, a warped record, plain waves, or only chance. **CHANCE** makes any of them less regular. A record at 33⅓ turns at 0.55 Hz.
- **SCRAPE** is the tape rubbing over the head. It roughens held notes, like a bow.
- **SNAGS** lets the tape stick and catch up again. **DROPS** makes holes that are quiet and dull, sometimes on one side only. **TILT** turns the head, so that the right side comes a little late and wanders. In mono, that takes treble away.
- **SPREAD** at 0 moves both sides together, as on a real machine. At 100 they sway against each other, which sounds wide.
- **REEL** is the tape itself. Tracks with the same number and the same settings wobble as one, as if they had been recorded on one machine, and a song bends the same way each time it starts from the same place. Another number is another tape.
- **LOOP** makes a loop of tape of one to eight bars. Each snag, hole and bend returns on every pass.
- **MIX** at 50 doubles a voice, as with two machines that run side by side.

The **Speed** jack pushes the tape from outside: one volt is two semitones with **CV AMT** at 100. It cannot hold another pitch, because the tape is always pulled back to its place. The **Pitch** jack sends the bend that you hear, one volt for an octave, so a synthesizer can wobble along.

| To get | Turn |
| --- | --- |
| A good studio machine | WOW 1, FLUTTER 1, SCRAPE 10 |
| A worn cassette | WOW 15, WOW HZ 0.8, CHANCE 60, FLUTTER 8, DROPS 30, TILT 30 |
| A warped record | SHAPE Warped disc, WOW 25, WOW HZ 0.55, CHANCE 10, FLUTTER 0 |
| A broken machine | SHAPE Chance, WOW 90, SNAGS 70, DROPS 60 |
| A lo-fi loop | The cassette, with LOOP on the length of your loop |

**ROOM** is how far the tape may run ahead or fall behind. **Usual** delays the sound by 25 ms, **Tight** by 8 and **Deep** by 90. Symbiosis makes up for that when a song plays, but not when you play live. A slow and deep sway needs a large room, and gets shallower in a small one.

The figures of these settings are set by ear and by what is known of such machines. None was measured on a real one, and nobody has judged the sound yet.

### A saturator that leaves the sound alone

![Kiln X22 with its curve](../src/app/assets/kiln.png)

**Kiln X22** works out only the difference that its curve makes, and adds that to a sound that goes past untouched. Where nothing is bent, nothing changes, and **MIX** never thins the sound. For folds and hard clips, use **Hearth X04**.

- **DRIVE DB** says how hard the peaks bend. Quiet sounds keep their level, and loud ones get quieter.
- **BIAS** moves the curve off its middle. That adds even overtones, which are warm on one sound and muddy on a mix.
- **PROTECT** keeps what lies below **BASS HZ** out of the curve, so that a kick doesn't shake everything else. The border is soft. Raise **BASS HZ** to protect more.
- **EDGE** goes from a round curve to one that bends late and ends flat.
- **FOCUS DB** drives the treble above **FOCUS HZ** more, or less. The balance of the sound itself stays as it is.
- **PUNCH** spares the hits above zero, and bends them more below it.
- **SIDES** bends left and right, the middle and the sides, or only one of those two.

The picture shows what comes out for what goes in. The yellow part is how far your sound reaches now.

**To compare fairly**, turn **MATCH** on. It makes the output as loud as the input, by up to 12 dB, and waits in silence. Then switch **LISTEN** between **Output** and **Clean**. **Change** plays only what Kiln adds or takes away. Put **LISTEN** back on **Output** before you export, because the export plays what you hear.

Places to start, for peaks near -6 dB:

| Sound | DRIVE DB | BIAS | EDGE | PROTECT | MIX | Listen for |
| --- | --- | --- | --- | --- | --- | --- |
| Synth bass | 12 | 25 | 25 | 85 | 55 | The upper notes on a small speaker |
| Drum bus | 9 | 0 | 70 | 45 | 30 | The snare against the grit of the cymbals |
| Acid lead | 18 | -35 | 80 | 10 | 65 | Whistles when the filter sweeps. Turn **EDGE** down |
| Voice | 6 | 19 | 10 | 65 | 35 | Consonants, with **LISTEN** on **Change** |
| Whole mix | 3 | 0 | 5 | 55 | 15 | The kick and the width, with **MATCH** on |

**QUALITY** is how much faster the curve runs than the song. A higher one leaves fewer false tones in loud treble. The sound comes out 63 to 75 frames later, about 1.5 ms, which Symbiosis makes up for when a song plays. On one core of an M3 Pro, **2x** takes 0.3 %, **4x** 0.4 % and **8x** 0.6 %.

It was checked against the reference it was designed from and with test tones. Nobody has judged it by ear yet.

### Compressor, equalizer and what listens to the spectrum

![Vintage D02 with its curve and Passive E12 with its response, Pebble D06 and Wildfire](../src/app/assets/badger.png)

- **Vintage D02** is five compressors by what turns the sound down in them. **Transistor** is fast and listens to its own output, and **ALL IN** presses all of its buttons. **Optical** lets go in two steps, the second one slower the longer it was lit. **Tube** gets steeper the louder it is. **VCA** is clean, and **Diodes** are slow and thick. The picture shows the curve and what **ATTACK** and **RELEASE** mean in milliseconds for that kind. **COLOR** is how far the part bends what goes through it. **KEY CUT** and **KEY TILT** change only what it listens to, **LINK** ties the sides together, and **SIDES** can press the middle and the difference instead.
- **Passive E12** solves coils, capacitors and pots as one network, after the passive equalizers of the fifties. Turn up **LOW LIFT** and **LOW CUT** together: the bass rises, and a dip appears above it. The curve shows it. **MID DB** is a bell of its own that gets narrower the more it does.
- **Pebble D06** looks at the sound 94 times a second in about a thousand bands. **Resonances** turns down what sticks out from its surroundings by more than **SPARE DB**. **Side ducks** makes room for the sound on **Side**, only where the two meet. **HEAR** plays what it takes away.
- **Wildfire** has seven curves, two of which add only a second or a third overtone. **FOLLOW** drives a band more, or less, the louder it is, and **SIDES** drives only the middle or only the difference.

Pebble D06 and Freeze R09 need 2048 frames, 43 ms at 48 kHz, to look at a sound. Tracks beside them wait for that. Each of these takes less than 1 % of a processor core.

### More compressors

![5-Band D04 with its bands, Ducker D07 with its curve, Dual Comp D03 and Spectral D05](../src/app/assets/presses.png)

- **Boa** has learned to do more. **DOES** says whether it presses what is loud, lifts what is quiet, drops what is quiet, or lifts what is loud. **RANGE DB** is the most that it may do, **HOLD MS** makes it wait before it lets go, and **AUTO** lets go quickly after a peak and slowly in a loud passage. **LISTENS** to **Back** hears its own output, as old ones did.
- **Dual Comp D03** joins two compressors of any of the kinds of Vintage D02. **ROUTE** puts B after A, sets them side by side, or lets one level drive both. **DRY** adds the sound as it was. **HEARS** is how each half measures, and **SIDE TO** says which of them listens to the side chain.
- **5-Band D04** splits the sound at four edges and gives each band a **CELL** of its own, slow light for the bass if you like, and fast transistors for the top. The picture shows the threshold of each and how far it is turned down. **AMOUNT** at 0 leaves the bands as they were, and **HEAR** plays one alone.
- **Spectral D05** does the work of a compressor in every narrow band by itself. **Line** presses towards a slope that you set with **LINE DB** and **TILT**, **Own balance** holds the sound to what it is on average, and **Side's sound** gives it the balance of the sound on **Side**. **LIFT** raises what is too quiet as well.
- **Ducker D07** ducks without listening to how loud something is. A curve starts with the beat, with a hit on **Side**, or with a gate. Draw it with the mouse. **ON** pulls only the bass down, and **AHEAD** is there before the kick is.

Spectral D05 needs 2048 frames, as Pebble D06 does, and Ducker D07 as long as **AHEAD** says. 5-Band D04 takes about 2 % of a processor core, and each of the others less than 1 %.

### Compressors named after stars

![Perseids and Almanac with their curves, and some of the twelve stars](../src/app/assets/stars.png)

Twelve compressors are each built around one part or one idea, and two more can carry any of the twelve.

- **X_13 Perseids** is for drums. Choose a **HARNESS**: kick, long kick, snare, clap and rim, toms, hats, overheads, room, hand drums, loop, drum bus or crush bus. It brings a whole setting along, and its knobs turn away from that, so in the middle they are what suits the drum. **MODEL** puts another star to work. **SQUEEZE** is how much, **SPEED** how fast. **PUNCH** lifts the front of a hit, **BODY** what follows it, and **TIGHT** shortens the tail.
- **X_14 Almanac** does the same for voices, basses, guitars, pianos, an organ, horns, strings, synths and a whole mix.
- Both find out how loud the track is and set their threshold below it, so a harness does the same to a soft and to a loud track. **LEVEL** at **Fixed** uses **THRESH** instead.
- **SIDE IS** says what a sound on **Side** does: it is the key, it joins the key, or it ducks the sound by **DUCK DB**. **HEAR** plays the key. **KEY CUT** keeps more or less bass out of it.
- **CIRCUIT** and **IRON** put another amplifier and another transformer behind any star but Spica, which adds nothing. **COLOR** is how far they bend the sound.
- **X_08 Algol** has four kinds of tube under **TUBE**. **Remote** shuts little by little and stays clean, **Sharp** shuts soon and bends more. **TIMES** has six fixed pairs of an attack and a release.

The panel shows the curve, what the attack and release are in milliseconds, and how much is held back now. They are built from equations and published figures, and nothing was measured from hardware. The [mathematics and all harnesses](compressors.md) are written down. Each takes less than 1 % of a processor core on an M3 Pro, and 15 frames plus what **LOOK MS** says.

### Slice X4

Choose **Audio effects → Delay and reverb → Slice X4** and click **EXPAND**. Select an audio clip and click **USE CLIP**, or open the [nineteen-hit example](SliceX4/Slice%20X4.symbiosis). Start playback. Choose **LOCK**, tap step 8 of row A, then tap slice 19 on the waveform. The last hit now plays backwards on step 8. Select row B at that step and change its filter to hear both locks together.

The [Slice X4 panel guide](SliceX4/README.md) covers live capture, effect assignments, per-row lengths, roll patterns and CV.

### DICE

![DICE with its sixteen drawn steps, its dice and its jacks](../src/app/assets/dice.png)

**DICE** takes a slice of the sound and plays it again and again on a grid, then lets the sound go on. Rattle T07 does this with a few knobs. DICE is the one to patch and to draw in.

- **When.** **THROW** says how often, and **OFFSET** moves it by sixteenths. As it comes, it throws on the last beat of every bar. A trigger on **Throw** starts one at any time, and with **By cable** nothing else does. A gate on **Hold** keeps the same slice for as long as you like.
- **What.** **GRID** is the length of one repeat and **LASTS** the length of the whole, in sixteenths. With **CATCH** on **Next**, the first repeat is what comes now. With **Last**, it is what has just been played, so it repeats at once.
- **Steps.** Draw how high each repeat is, up to two octaves up or down. A bar all the way down is a rest. **STEPS** says how many of the sixteen are used.
- **Shape.** **HURRY** makes the repeats quicker and quicker, or slower, and the last one still ends on the beat. **CLIMB** moves each repeat by semitones, **TAPE** speeds the tape up or lets it run down, **FADE** makes the repeats quieter or louder, **TONE** closes a filter from above or below, and **SPREAD** sends them left and right in turn. **SMOOTH** is how softly one goes over into the next.
- **Dice.** **GRIDS** takes another grid for the whole throw. **SKIPS** leaves a repeat out, **BACKS** turns it around, **JUMPS** plays it an octave, a fifth or a fourth away, and **PLACES** takes it from up to two beats earlier. Each knob says how likely that is.
- **The same again.** The same **SEED** throws the same at the same place of a song, so an export sounds like what you heard. **KEEP** throws it again after one, two, four or eight bars. Turn **SEED** for another take.
- **Jacks.** **Pitch**, **Place** and **Luck** are read when a repeat begins, and **Grid** when a throw begins. On **Pitch**, 1 is an octave. **Repeats** carries only the repeats, for an echo or a reverb of their own. **Gate** is on during a throw, **Hit** gives a short pulse with each repeat, **Step** says which one it is, and **Dice** gives a new random value each time.

### Ricochet, Flecks and Grain

Open [Glitch Lab](Glitch%20Lab.symbiosis), start playback and hold a MIDI key. **Glass Ratchets** has one Flecks moving Grain's playhead and a Ricochet tail. **Metal Cuts** uses each repeat on DICE to strike Flecks. Both clips are empty so you can record your own part.

To build a patch from scratch, look under **Delay and reverb** for both effects.

1. **A snare that bounces into the next beat.** Put **Ricochet T15** after the drum track. Set **SYNC** to **1/4**, **BOUNCES** to **5**, **REBOUND** to **60** and **ORDER** to **Falling**. Each gap is 60% of the last. At 120 BPM the fifth echo lands 500 ms after the hit. Try **Rising** for a swell with widening gaps. **DECAY** sets how much level carries from one bounce to the next. **WIDTH** moves the echoes between speakers. At **100** on **REBOUND** the gaps are even. With **SYNC** off, **TIME MS** sets the whole span.
2. **Clicks between repeats.** Feed **DICE T11** into **Flecks T16**. In the rack, connect **Hit** on DICE to **Strike** on Flecks and set **TRIGGER** to **Jack**. Pick **Both**, **SIZE MS** of **12**, **BACK MS** of **40** and **PING HZ** of **1800**. A rising edge starts one cut even when the gate stays high. Use **Splice** for cuts alone or **Ping** for a tone that follows the input level. For a drum track on its own, try **Input** and raise **THR dB** (**THRESH DB**) until only the louder hits fire.
3. **A different grain on each sixteenth.** Hold a key on **Grain 24** with transport running. Turn on **Freeze** and **Rhythm loop**, set **Grid** to **1/16** and reduce **SPRAY**. Add a separate Flecks in the rack and connect its **Position** output to Grain's **Position** input. Leave the audio jacks on Flecks empty. Use **Grid** at **1/16**, **CHANCE** at **70** and **SCATTER** at **40**. Each successful strike adds up to 40% of the sample length to Grain's position, wrapping at the end. Skipped steps hold the previous offset. Send Grain's audio through Ricochet for a tail.

On Flecks, **SCATTER** also adds up to 500 ms to **BACK MS** at full reach. **REVERSE** is the chance of reading backwards. **PITCH** moves the cut in semitones and **WIDTH** spreads cuts and pings across the stereo field. In **Grid** mode the same **SEED** and song position give the same choices. In **Input** and **Jack** modes each new hit advances the sequence. **MIX** blends the sound without changing the Position cable.

### Time that is drawn, stopped and held

![Steps M07 with its steps, Freeze R09 and Bender T09](../src/app/assets/oxbow.png)

- **Steps M07** moves something in time with the song. Draw its steps with the mouse, in one stroke if you like. Two clicks bring a step back. **MOVES** says what they move, and the jack **Steps** sends them to anything else in the rack.
- **Bender T09** plays what it heard at another **SPEED**, for as long as **LENGTH**, then catches up. **Backwards** turns each stretch around, **Stop** lets the tape or record run down, and **Scratch** moves the needle by hand or by the clip. With **RUN** on **Jack**, a gate on **Hold** says when. **KEEP HZ** leaves the bass below it alone.
- **Freeze R09** freezes the spectrum: **FREEZE** holds the moment and lets it live, **BLUR** and **SMEAR** soften it in time and in pitch. **ECHO** delays each frequency by a time of its own. **CURVE** says which ones come later, and **SPREAD** by how much.

### Cubes, bands, bits and memory

![Cube E16 with its response and the point in its cube, Bands E17 with the levels of its bands, Bit Logic X11 and Scramble T08](../src/app/assets/cube.png)

These four are after modules of modular systems.

- **Cube E16** has a filter at each corner of a cube, and **X**, **Y** and **Z** say where between them you are. There are six cubes: vowels, passes, stones, overtones, combs and hollows. **MOVE** walks the point around by itself, free or in time with the song, and **Morph** is a jack for it.
- **Bands E17** splits a sound into sixteen bands. Draw their levels. **TUNED** puts them on a chord, on the overtones of **ROOT**, or as an ear hears them, and **RING MS** says how long they sing. **SHIFT** and **MOVE** let the row of levels wander over the bands, which the light marks show. **TRADE** gives each band the loudness of another one, and with a cable on **Side**, the loudness of a second sound.
- **Bit Logic X11** writes every sample as eight bits. **BIT 1** to **BIT 8** leave them out or turn them over, **TURN** and **ORDER** move them around, and **LOGIC** joins them with the bits of the sound on **Side**, of the sound itself before all that, of a counter or of noise. **CODE** decides what a bit is worth, and that changes everything. **FOLLOW** keeps the loudness of the original, so that silence stays silent.
- **Scramble T08** cuts time into stretches of **SYNC** or **LENGTH**. With **CHANCE**, one of them is repeated, turned around, shuffled, skipped or lost, and **DOES** says which of these. The same **SEED** does the same at the same place of a song. None of it makes the sound late.

### The studio

![A console, a tape machine and a loudness meter on the master](../src/app/assets/studio.png)

- **Conflux X01** mixes the tracks itself if it is the first effect of a group or of the master. Every track then has a channel of its own, and only the bus behind them bends the sum. **SPREAD** says how much the channels differ, and a track keeps its channel when you open the song again. With **SAG**, a loud moment on one track leaves less room for the others. **BLEED** lets the two sides hear a little of each other. **Precise** only adds up. Behind another effect, or on a single track, the console has one channel.
- **Glowworm** changes the sound and hardly the level: **DRIVE DB** is made up for at the output. Its tubes and transistors are solved from their load lines. The transformers fill up with loud, low tones long before they do with high ones. The picture shows what becomes of a tone, and how loud its overtones are, the even ones in yellow.
  - **CIRCUIT** has three more: **Push-pull** tubes and **Class AB** transistors, which take turns and so make hardly any even overtones, and **Discrete** ones.
  - **STAGES** puts up to three of them in a row. **FEEDBACK** leads the output back, which makes the circuit straighter and its edge harder. **LOAD** is what hangs on the transformers, and **LOW CUT** a cut before all of it.
  - With **LEVEL** on **Driven**, **DRIVE DB** also makes it louder.
  - **SOURCE** is how weak the thing is that you plug in. A tube then loses the top, and an input transformer the lowest tones, which bend sooner as well.
  - **HEAT C** is the temperature. **Germanium** changes most: hot, it clips much sooner on one side. **Class A** changes a little, and **Class AB** gets smoother with warmth. The other circuits do not care.
  - **HUM DB** lets in the mains, with 50 or 60 Hz. **DRIVE DB** makes them louder, as it does the hiss.
- **Lodestone** magnetizes a tape that remembers what was there before. The slower it runs, the more of the highs get lost and the lower the bump in the bass is. More **BIAS** makes it cleaner and duller. **AGE** wears off the coating.
- **Tidemark** measures as streaming services and broadcasters do, after ITU-R BS.1770 and EBU R 128. It begins again with every **Play**, or when you click it. **TARGET** is only a line to aim at. It changes nothing about the sound.
- **Hush** needs no profile. In each narrow band it takes the quietest moment of the last **MEMORY S** seconds for the noise, so give it a second or two. **CUT DB** is how far the noise may go down, and **SENSE DB** makes it take more or less for noise. **CALM** keeps the rest from twittering. **HOLD** freezes what it has learned, which helps with long pads. **HEAR** at **Taken away** plays only what is removed: if you hear music there, turn **SENSE DB** down. It delays the sound by 2048 frames, which the song makes up for. It works best where the noise is within about 20 dB of the sound. On a pad or a beat whose noise is 30 dB down, it does slightly more harm than good.

## Motion

Open [Field.symbiosis](Field.symbiosis), press Play and switch to the rack to follow the cables. Gravity Seq plays a wavetable voice. Motion Field moves the filter cutoff and scans the wavetable through two separate routes in Mod Matrix. The example uses only native modules.

![Gravity Seq above Motion Field and Mod Matrix in the example rack](../src/app/assets/motion.png)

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

![Macros at the lower right, and at the left the list of what each of them turns](../src/app/assets/macros.png)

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

### Pure Data

![Two patches for Pd in the rack, an instrument and an echo. The panel at the left has EDIT, IN PD, RELOAD and ALLOW above the settings of the echo](../src/app/assets/pure-data.png)

[Pure Data](https://puredata.info) (Pd) is a free program in which people build instruments and effects by connecting boxes. Symbiosis plays such patches as devices. Pd itself is built in, as its authors have released it (0.57-1), so nobody needs it to hear a song.

- **Drop a `.pd` file** on a track, or take one from **Plug-ins > Pure Data** in the browser. It lists what is in `Music/Symbiosis/Patches` and in your plug-in folders. Three patches come with Symbiosis: **Sea Anemone** (a synth with eight voices), **Blowhole** (an echo in time with the song) and **Fiddler Crab** (plays notes by itself). **Empty Shell** and **Rock Pool** are almost empty, to begin with.
- **Knobs:** the sliders, number boxes, switches, buttons and rows of choices in the patch are its settings, under their labels. They work like those of any plug-in: knobs, CV, automation, macros, snapshots.
- **EDIT** opens the patch in the [patch editor](#the-patch-editor), which is a part of Symbiosis.
- **IN PD** in the editor and under **JACKS** opens it in Pd instead, if you have that. Each time you save it there, the device takes the new one while the song plays, and the knobs stay where they are. No file of yours is ever written over: if the song has another version than the file, you edit a copy in `Music/Symbiosis/Patches`.
- **The song keeps the patch**, with the other patches and the sounds that it uses.
- **ASKS** in the head of the device means that the patch wants something outside of its own folder: to read or write a file, or to use the network. It cannot until you press **ALLOW** under **JACKS**, and that ends when Symbiosis is closed. What the patch prints is there too.

[Pure Data in Symbiosis](PURE_DATA.md) tells how a patch gets the tempo, notes, the side chain and more outputs, and what does not work.

### The patch editor

![A synth as a patch: seven sliders at the top, and below them boxes with cords from the notes to the sound. The objects of Pd are listed at the left](../src/app/assets/patch-editor.png)

Open it with **EDIT** on a Pure Data device, or begin a new patch in **LAB** with **+ Instrument** or **+ Effect**. It reads and writes the same `.pd` text as Pd.

- **Boxes:** double-click a bare place and write the name of an object, such as `osc~ 440`, or what it shall do, such as `reverb`. **Tab** takes the first suggestion. After `r`, `delread~`, `tabread` and their like, **Tab** fills in a name that the patch has. Or drag one from the list at the left, which says what each of them does. A double click on a box writes in it again.
- **Cords:** drag from an outlet to an inlet. The dots that can take the cord light up. Sounds are blue and messages are gray. Let a new cord go on a bare place to write the box it leads to. A cord that you pull out of an inlet and let go of is gone, and **Option**-drag cuts every cord it crosses.
- **Into a cord:** double-click a cord and write, or drop a box without cords on it. The signal runs through the new box.
- **JOIN** (J) puts cords from each chosen box to the next one down. **TIDY** (T) puts them into one column or row.
- **Find:** what you write in the search field also frames the boxes of the patch that match.
- **Change what is chosen:** drag it or move it with the arrows, copy, paste, duplicate, delete. Drag on a bare place to choose several boxes. Every change is one step of Undo.
- **WRAP** puts the chosen boxes into a patch of their own. A double click opens such a patch, and its voice files as well. The path at the top leads back.
- **Knobs:** a new `hsl`, `vsl`, `nbx` or `tgl` gets a free knob on the device. Choose it to set its name and its range below the patch.
- **PLAY** lets the mouse play the patch: click messages, turn sliders, drag numbers. **BUILD** goes back.

What you change is heard at once and belongs to the song. The file that the patch came from stays as it is.

### The patch bay of a plug-in

![The patch bay at the left lists the settings of a compressor. Three of them have a jack that moves them, and one tells the rack where it is](../src/app/assets/patchbay.png)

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

![Bison 33 plug-in with its ten modules in three rows](../src/app/assets/guest.png)

Symbiosis provides 134 instruments and drums, including the eight [Cabinets](#cabinets) patches, and 109 effects as **VST3**, **Audio Unit** and **CLAP** plug-ins. Each uses the same devices as its rack counterpart.

```sh
zig build plugins -Doptimize=ReleaseFast           # zig-out/Symbiosis.vst3, .component and .clap
zig build install-plugins -Doptimize=ReleaseFast   # copies them to ~/Library/Audio/Plug-Ins
```

Each of the three is one file with all devices in it. Your program lists them one by one, by the maker Symbiosis.

- **The window** shows the panels that the device has in the rack. It can be made smaller and larger, and has an undo of its own. **Shift** turns a knob slowly.
- **Knobs:** the program can automate and store all of them, with the names from the panels.
- **Your own sounds** go into the samplers, the drum rack and Fossil. Drop a file on the window, or click where the panel asks for one.
- **In time:** echoes, LFOs and steps with a note value follow the tempo and the place in the song of the program.
- **Side chain:** compressors and other devices with a **Side** jack have a second input for it.
- **Tuning:** the instruments follow MTS-ESP, if a plug-in or a program leads.

### Akai MPC

`zig build mpc` builds 73 effects and 24 instruments for standalone Akai MPCs, where they run without a computer. The MPC Sample gets the effects, with six settings on its three knobs. Copy the folders onto a USB drive or SD card. [The MPC guide](MPC.md) says how, and what was not tried yet: they were never on a real MPC.

![A page of Whales X19 as its file describes it: one of the two bass amplifiers, with a choice and seven knobs](../src/app/assets/mpc-page.png)

## The rack

[Open the gallery of modular rack panels](RackPanels.md).

![The rack: the same song as modules with cables](../src/app/assets/rack.png)

Press **⌘6** to open the rack. **Tab** switches between the grid and the timeline. All four rack views share the same devices, controls and cables.

### Rack views and zoom

![CORE shows seven horizontal channel rows, live levels and the selected synth in the device pane](../src/app/assets/rack-core.png)

| View | What you see |
| --- | --- |
| **WIDE** | The original wide panels, with inputs and outputs together along the bottom. |
| **3U** | Tall panels between rails with all jacks visible. Inputs sit above the outputs. The **3U** button replaces **FACEPLATES**. |
| **CORE** | One horizontal row for each channel and one for the master. Each row shows the main controls of its MIDI devices, patch modules and audio inserts, in that order. The channel strip stays on the left as you scroll across the devices. |
| **STRIPS** | Just the channel strips and master. Each channel has level, pan, mute, solo and a meter. The master has level, trim and a meter. |

In **CORE** or **STRIPS**, click **+** beside a strip to show that row’s devices and **−** to fold it. Click a device title to open its full **3U** panel. Drag a MIDI device or effect by its title to move it to another row. Drop it on the left half of an existing insert to place it just before that insert, or drop it on the strip to append it. Dragging a CV helper from the browser onto a row adds it to that channel’s patch. Open **3U** to connect it.

The horizontal rows draw on [Reason’s Combinator](https://docs.reasonstudios.com/rackplugin13/the-combinator) and [Reaktor Blocks](https://docs.native-instruments.com/pdf-guides/REAKTOR_BLOCKS_Manual_English_072220.pdf). You can adjust an envelope or filter in **CORE** and switch to **3U** for the rest of the controls. Symbiosis remembers the last rack view between launches.

The toolbar’s **−** and **+** change the rack zoom by 25 percentage points, from 50% to 200%. Click the percentage to reset to 100%. To zoom around a jack or control, point at it and pinch or hold **⌘** and scroll.

At 100%, a **3U** panel stands 380 points high, following the [3U panel dimensions in this reference guide](https://vcvrack.com/manual/Panel). Each horizontal pitch (HP) is 15 points wide. Panels use as many 12 HP bays as they need, so widths start at 12, 24 and 36 HP.

### Patching in WIDE and 3U

- Drag a **cable** from jack to jack. Compatible jacks light up. To repatch a cable, pull it out at its input.
- Drag a **module** from the browser, move it by its title or remove it with **×**. When you remove an effect, the rack joins the cables on either side. Scroll or drag the background to see the rest.
- One cable carries up to eight voices. Pitch is one unit per octave with 0 at middle C, and gates run from 0 to 1.

### CV on device controls

Open [CV Modulation](CV%20Modulation.symbiosis) in **Rack** and hold a key. The LFO sweeps the wavetable position and filter cutoff in opposite directions. In **CABLES → PARAM CV**, switch the **Channel / PAN** route on to hear the same LFO move the sound from side to side. The track is ready to play with no external equipment.

![Rack showing the LFO and CV In connections, positive and negative depth, and a muted pan cable](../src/app/assets/cv-cables.png)

1. Drag a yellow CV output from an LFO, envelope, sequencer or [CV In](#cv-in). Eligible knobs and choices light up. Drop on a highlighted control.
2. Click the dot on the control to find its cable. Drag **DEPTH** to hear the amount change. **Shift** gives finer adjustment. **−** and **+** step by five percentage points, or one with **Shift**. Double-click the depth to reset it to +100%.
3. **ON** and **OFF** switch an individual connection. An inactive cable stays in the list and appears dashed. Drag its dot to another control to repatch, or choose **REMOVE** to disconnect it. **ALL**, **PARAM CV** and **PLUG-IN** filter the list. Click a source or destination to bring the device into view.

At +25%, a signal of +1 moves a control by a quarter of its range. Negative depth reverses the direction. The movements add together on top of the knob, macro or automation value, then stop at the control's limits. A frequency control follows its logarithmic scale and choices move in whole steps. Use the dedicated pitch, gate and modulation jacks for per-voice or audio-rate signals. A shared control takes the average of the source voices once per processing block of up to 64 samples.

Plug-ins use **JACKS** for assigning parameters. Macros keep their own CV inputs. Hardware routing, monitoring, master output and fixed settings stay manual. A cable can name the first 128 controls of a device. On [Drum Station](DRUM_CANYON.md) these are all mixer controls of pads 1 to 16 and the levels of pads 17 to 32. Link any other pad control to a [macro](#macros) and patch the macro's CV input. Cable switches and depths travel with a song or chain preset. Songs using the new wiring require project format 22, and chains using it require chain format 2.

### Rack modules

| Module | What it does |
| --- | --- |
| Clips | The clip's notes and the keys you play, on one jack for each lane and one for all. On an audio track, its sound |
| Voices | Turns notes into pitch, gate and velocity, for up to eight voices, and the wheels of a keyboard into **Mod** and **Press**. **UNISON** gives several voices to each key, **DETUNE** and **Spread** move them apart in pitch and place. Glides take the same time for every step, or longer for larger ones. **TOUCH**, **VIBRATO** and **VIB HZ** say what [pressure](#aftertouch) does. **CARDS** and **KEEP** [share the keys among the voices](#instruments) |
| Sol 01, Ion 02, Axis 03, Prism 04, Atlas 05, Dust 06, Lyra 07 osc | The oscillators of [GLIESE_710](https://github.com/deastrobooking/GLIESE_710). Each has jacks for pitch, gate, FM and one setting of its own |
| Katydid 11 | A pulsar oscillator: a short burst of a higher tone once in every cycle of the note. [Described below](#sounds-of-your-own-and-two-more-oscillators) |
| Aspen Grove 13 | An additive oscillator of 64 partials, [described below](#sounds-of-your-own-and-two-more-oscillators) |
| Opal, Ruby | A scanned oscillator and a stochastic one, [described below](#five-gemstones) |
| Lyrebird, Taproot | A complex oscillator and a subharmonic one, [described below](#west-coast-and-undertones) |
| Fold X15, Lumen E19 | A wave folder and a low-pass gate, [described below](#west-coast-and-undertones) |
| Trident, Geyser, Spillway, Headwaters | A [three-oscillator controller, cycling envelope, saturating mixer and dual VCA](#four-modules-to-reuse) |
| Foothills, Dandelion | A slope generator and random voltages, [described below](#west-coast-and-undertones) |
| Driftwood 17 | A body that is [struck or bowed](#driftwood) |
| Gossamer, Bulrush | A string and a pipe, [described below](#strings-pipes-and-things-that-are-hit) |
| Chameleon 20 | [Eighteen sound engines](#chameleon) behind the same three knobs |
| Tributary, River Delta, Confluence | A mixer whose levels follow voltages, and the eight voices of a cable taken apart and put together, [described below](#a-mixer-and-single-voices) |
| Orb Weaver, Cicada, Stepping Stones, Beaver, Estuary, Whirlpool, Braided River | A sequencer, a clock, a quantizer, logic, a voltage mixer, chaos and a matrix, [described below](#clocks-steps-and-decisions) |
| Dragonfly, Beehive, Centipede, Switchback, Crossroads | A filter with six outputs, a sequencer in three directions, a shift register, an envelope of up to six stretches and a switch, [described below](#a-cube-a-register-and-a-switch) |
| Burst C01, Walker C02, Quad LFO C03, Tied VCF F05 | Bursts of hits, a melody that chooses its next note by the one before, one slow wave at four places, and two filters that are tied to each other, [described below](#bursts-wandering-melodies-four-phases-and-tied-filters) |
| Bit 09 osc | Nine digital oscillator designs cover pulse waves, noise, wavetables and FM. **CHORD**, **VOLUME**, **DUTY SEQ** and **BEND** are short sequences that start with the gate and run at **SEQ HZ**. **CLOCK** and **BITS** make it rougher |
| Arc 10 osc | Nine FM models use two, four or six operators in eight arrangements. Each operator has a level, a ratio and a fade of its own |
| Flux F01 | GLIESE_710's 31 filter models |
| Flux F02 | 20 more filter designs, including chip filters, ladders, acid, formant and comb responses |
| ADSR, LFO | An envelope. 36 slow shapes, free or in time with the song. A gate on **Reset** starts them again, for each voice on its own |
| Amp, Mix, Delay | Level, sum and echo |
| Audio in | What comes in from outside, four channels at a time. **CHANNELS** says which |
| Audio out | Sends a sound straight to a pair of outputs of the [audio interface](#audio-interfaces), past the master. Earlier CV inputs are inactive. Repatch them to CV Out |
| CV In | [Pitch, gate, modulation, envelope and volts](#cv-in) from a selected hardware input |
| CV Out | [Pitch, gate, modulation, clock, run or reset](#cv-out) to a dedicated hardware channel |

LFO, Color and Transient come from [Spectre-Filter](https://github.com/deastrobooking/Spectre-Filter), and Bit 09 osc, Arc 10 osc and Flux F02 from [Z1](https://github.com/deastrobooking/Z1).

### Sounds of your own, and two more oscillators

![The Prism 04 osc with a saw as its table and the Dust 06 osc with its built-in sound, both with LOAD for sounds of your own, above Katydid with its bursts and Aspen Grove with its partials](../src/app/assets/waves.png)

The **Prism 04 osc** and the **Dust 06 osc** play a sound of yours. Press **LOAD** on the device, or drop a file on it. The song keeps the sound itself, and undo brings the one before back.

- The Prism 04 osc makes a table of up to 64 cycles of it, which becomes **Own**, the last of its tables. A sound with a pitch is cut into single cycles along its length, lined up so that they do not cancel as you scan. A file that is already a table, in cycles of 2048 frames, is taken as it is, and a very short one is a single cycle. **POSITION** and the jack **Scan** go from the first cycle to the last, and every **WARP** works on it.
- The Dust 06 osc takes its grains from up to twenty seconds of it, once **SOURCE** says **Own**. It finds the note of the sound, so that the keys play it in tune, and takes a sound without a pitch for a middle C. **POSITION** and **SCAN** move through it.
- **Grain** takes its grains from a sound of yours in the same way. Drop a file on it. With **Rhythm loop** on and the transport playing, the first grain sounds as you press a key and more follow on the **Grid** as long as you hold it. For rhythmic volume changes, enable **Gate VCA**, choose a **Trigger** division and adjust **Gate length**. Both **Grid** and **Trigger** go up to **8/1**. Rhythm loop and Gate VCA start off.

With **Stretch** on, **Speed** moves through the sample from double speed backwards to double speed forwards. **Fit to** can follow one, two, four or eight bars during playback. **Freeze** holds the scan while the **Position** cable can still move it. **Fine ct** (**Fine cents**) tunes the pitch. **Window**, **Fade in** and **Fade out** shape each grain.

For a repeating pattern, turn on **Rhythm loop** and choose a **Length** and **Seed** (**Loop seed**). **Swing** delays alternate sixteenths. **Ratchet** sets the chance of splitting a step and **Rat max** (**Ratchet max**) limits it to two, three or four strikes. Try [moving the playhead with Flecks](#ricochet-flecks-and-grain).

Two oscillators have no original in another of these projects:

- **Katydid** is pulsar synthesis: once in every cycle of the note comes a short burst of the **FORMANT**, so the key says how often and the formant says in what voice. **TRACK** lets the formant follow the keys, **GLIDE** slides it within a burst, **SECOND** and **LEVEL 2** add another, and **BURSTS** and **RESTS** leave gaps that are heard as lower notes or as rhythm.
- **Aspen Grove** adds up to 64 partials. **FROM** and **INTO** are two of ten spectra, among them organ bars, two vowels and metal, and **MORPH** goes between them. **STRETCH** pulls the partials apart as in a stiff string, **SHIFT HZ** moves them all by the same number of cycles, **COMB** takes some out, **PEAK** raises those around the **FORMANT**, and **BLOOM** lets the upper ones come late or die early.

### Five gemstones

![Opal, Garnet, Ruby, Sapphire and Amethyst](../src/app/assets/gems.png)

Two oscillators and three effects for kinds of synthesis that people know from Csound. They are written from the published ideas behind them and contain no code from it.

- **Opal** is scanned synthesis, after Bill Verplank, Max Mathews and Rob Shaw. A string, a ring or a sheet of 64 weights swings as slowly as a hand could move it. The note runs along the weights once in each cycle, and you hear the shape they have at that moment. **BEGIN**, **PLACE** and **WIDE** say how it is touched, **PACE HZ** how fast it moves, and **HOLD** pulls each weight back to its place. **WIND** keeps it moving by itself. A slow wave on the jack **Push** moves it like a hand.
- **Ruby** is stochastic synthesis, after Iannis Xenakis. A cycle is a few **POINTS** with lines between them, and after each cycle every point takes a random step. **HEIGHT** and **WIDTH** set the size of the steps, **CHANCE** and **WILD** how often a large one comes. With small steps it is a tone that breathes. With large ones, and **LOOSE** turned up, it is a storm. The same **SEED** gives the same notes again.
- **Garnet** takes a sound apart into single waves, after the wavesets of Trevor Wishart. **MODE** holds each one, leaves it out, turns it around, scrambles the order or puts a plain tone in its place. **GROUP** says how many waves belong together, and **CHANCE** how many groups are changed. It needs 40 ms to know a wave, and tracks beside it wait for that.
- **Sapphire** puts a sound around your head, for headphones: **ANGLE** to the sides, **HEIGHT** up and down, **AWAY M** in meters. **MOVE** lets it circle, swing, fly past or wander, free or in time with the song, with the **DOPPLER** shift that belongs to it. **ROOM** lets the six nearest walls answer. **HEAD CM** and **EARS** adapt it to you. It works with a model of a head and not with recordings of ears, so it is best at left, right and distance. Whether you hear above and behind depends on your ears.
- **Amethyst** makes one sound of two. Connect the second to **Other**. **Voice** lets the first speak with the voice of the second, **Morph** lies between them, **Common** keeps only what both have, **Keep** and **Carve** let through or take out what the second plays, and **Phases** gives the fine structure of the second the loudness of the first. Without a second sound, **SHIFT** moves the voice of the first up or down and leaves its notes where they are. It is 2048 frames late, 43 ms at 48 kHz, and tracks beside it wait for that.

On one core of an M3 Pro, eight voices of Opal take 1.6 % and of Ruby 0.8 %, and each of the effects less than 0.5 %.

### Pitch mapping

![Concord P16](../src/app/assets/concord.png)

**Concord P16** moves the notes inside a finished sound: a guitar loop, a piano, a pad or a mix. A loop in C minor can play in C major, or follow the chords of your song. It stands under **Pitch** in the browser. For a single voice, [Philomel P11](#voices) is better and answers sooner.

- **FOLLOW** says which notes are allowed: a scale of its own with **KEY** and **SCALE**, the key or the chords of the song, or the **Notes** jack. Connect a synthesizer to that jack, and the chord you hold on it is the chord the loop plays. After you let go, the last notes hold.
- **OTHERS** decides what happens to notes that are not allowed. They **Move** to the nearest allowed note, or fall to **Silence**. **AMOUNT** is how far.
- **PARTIALS** at 0 moves each note together with its overtones, so an instrument keeps its colour. At 100 every overtone goes to an allowed note by itself, which sounds like glass or an organ.
- **SHIFT** moves the sound first, and then it lands in the scale. With 4 and **MIX** at 50 a part gets a second one that fits. The **Shift** jack does the same, one volt for an octave.
- **HUMAN** keeps the vibrato of held notes, and **GLIDE MS** lets a held note slide when the chord changes.
- **FROM HZ** and **TO HZ** bound the notes that it touches. Raise the first to leave the bass alone. **NOISE** is how loud drums, breath and hiss stay. They are not moved.

**WINDOW** at **Fine** tells notes apart down to the bass, and the sound comes out 8192 frames later, 171 ms at 48 kHz. **Quick** halves that and hears low chords less clearly. Symbiosis makes up for the delay when a song plays, but not when you play live.

It was tested with made-up chords, and nobody has judged it by ear yet. Dense mixes, close low chords and notes that share overtones will be heard wrongly at times. A scale with few notes changes more than one with many.

### Voices

![Howler P10, Philomel P11, Chorale P12, Kelpie, Magpie, Still D17, Foghorn, Utterance P14 and Narrator P15](../src/app/assets/voices.png)

Seven effects for singing and speech. They stand under **Voice** in the browser.

- **Utterance P14** is a talking toy, in the way of the speech chips of the late 1970s. With **SOURCE** at **Voice** it takes what comes in apart into frames of 25 ms, keeps only loudness, pitch and ten rough numbers for the shape of the mouth, and says it again at 8 kHz. The other sources need nothing at the input and say one thing at every **STEP** of the song: **Alphabet**, **Numbers** and **Random** letters, **Words** says your [lyrics](#lyrics) one word at a time, and **Spell** says each word's letters and then the word. Headings, notes and `~` lines of the lyrics are left out, the first 256 words are used, and a song without lyrics gets a few words of the toy's own. A word that is longer than its step is said faster, and not cut off. In the app these words are first spoken by Symbiosis's own voice, the one of Narrator, and the toy's chip takes each recording apart as it does a voice, which is how toys of its time got their words. A song has the speech a moment after its lyrics change. In other programs, which have no lyrics, the toy puts its words together from a table of speech sounds.

  **PITCH** at **Flat** holds a voice on **NOTE**; the toy's own words are always built on it, and **LILT** sets how much they rise on a stress and fall towards their end. **SHIFT** and the **Pitch** jack (one volt for an octave) move the pitch. **SPEED %** stretches the words, **CLOCK %** runs the chip faster or slower, which makes its mouth smaller or larger without moving the pitch, **BEND** is a wire soldered where it should not be, and **SPEAKER** puts it all into a small plastic case. A synthesizer connected to **Buzz** takes the place of the voice's own cords. Lyrics are only there in the app itself, not where the device runs as a plug-in.
- **Howler P10** is a talk box. Put it behind a synthesizer or a guitar. It speaks a **PHRASE** in time with the song at once. Connect a voice to **Voice**, and the instrument says what the voice says. **MODEL** chooses a whole rig, and **DRIVER**, **TUBE** and **MIC** exchange single parts of it. **MOTION** decides who moves the mouth: the voice, the **MORPH** knob, a wave, how hard you play, or the phrase. **VOWEL A** and **VOWEL B** are the two ends of that way. **LIPS** closes the mouth between words, **CRISP** adds the consonants of the voice.
- **Philomel P11** tunes a voice. With **GLIDE MS** at 0 it jumps from note to note, and slowly it stays unnoticed. **HUMAN** keeps the vibrato of held notes. **FOLLOW** takes the notes from a scale, from the key or the chords of the song, or from the **Note** jack. **THROAT** makes the singer larger or smaller without changing the note, and **SHIFT** moves the note without changing the singer. The jack **Pitch** sends what is sung to a synthesizer.
- **Chorale P12** adds up to four singers. **STEP** counts notes of the scale, so 2 is a third that fits, and with **Song chords** it counts notes of the chord. A step of 0 doubles the voice. **HUMAN** lets them come in late and a little off, **VARIETY** gives each another throat, and **BREATH** keeps five people from saying the same S.
- **Narrator P15** says the song's [lyrics](#lyrics) in a voice of our own, built by formant synthesis: resonances that move as a mouth does, after Dennis Klatt's published work. It sounds like a machine that speaks, not like a person. **SAY** takes a word or a line at every **STEP**, which is a bar to begin with, and a line that is longer than its step is finished first. **SHIFT** and the **Pitch** jack play it faster and higher or slower and lower, like tape. A song without lyrics gets a few words of its own. Its voice joins whatever comes into it, and it is not among the plug-ins, as another program has no lyrics for it. Cable it into Utterance P14 to hear it through the toy's chip.
- **Kelpie** keeps the words and exchanges the voice. **CORDS** are clean, a buzz, a growl, none for a whisper, or a chip as in the first talking toys. **TUNE** sings as it was sung, in a scale, or everything on one **NOTE**. **SIZE** makes a giant or a mouse, and **LAZY** slurs the words.
- **Magpie** is a vocoder with four banks, from ten broad bands to twenty narrow ones. It needs no second track: strings, saws, pulses and breath are inside, and **CHORD** at **Song** plays the chords of the song. Connect a synthesizer to **Carrier** and set **CARRIER** to **External** to use that. **PATCH** connects the bands of the voice to other bands, and **HOLD** keeps a vowel.
- **Still D17** makes a voice easy to mix. **RIDE** brings it to **GOAL DB** as a hand on the fader would, **ESSES** holds back only the highs of a sharp S, **BREATHS** and **POPS** turn down what their names say. **HEAR** at **Taken away** lets you listen to what it removes.
- **Foghorn** sends a voice through one of eight machines. **CODEC** is the coding of a digital telephone, **SQUEEZE** and **DRIVE DB** push it, and **SPACE** adds the other loudspeakers of a hall. The noise is there only while somebody speaks.

Philomel P11 and Chorale P12 expect one voice at a time. They need two waves of the lowest note to be sure of it, so the sound comes out later: 13 ms with **RANGE** at **High**, 22 ms at **Middle** and 33 ms at **Low**. Kelpie and Still D17 take 12 ms. Other tracks wait for them. For singing live through them, choose the highest range that fits.

On one core of an M3 Pro, Chorale P12 with all four singers takes 0.7 %, and each of the others less than 0.5 %.

### West Coast and undertones

![Lyrebird and Lumen E19, Taproot and Fold X15, Dandelion and Foothills](../src/app/assets/west.png)

Start with a simple waveform. Add harmonics by folding it, build undertones by division, or use a single gate to control brightness and level together.

- **Lyrebird** is a complex oscillator. A second oscillator, the modulator, goes with the keys at a **RATIO** or runs by itself at **RATE HZ**. **FM** moves the pitch through zero, **AM** takes from the loudness and **STIR** moves the folding. **SHAPE** brightens the wave before it goes into the **FOLDER**, and **SYNC** ties the two together, hard or soft.
- **Taproot** builds undertones by dividing the input pitch. Beside the note stand up to four parts of it, a half, a third, down to a twenty-fourth, each as loud as its **LEVEL**. A formant gives them a mouth. The picture names the notes that they make of a middle C, and how many cents they are off the piano.
- **Fold X15** offers five parallel folding cells, four stages in series, triangle folding or sine folding. **FOLD** drives it, **SYMMETRY** leans it to one side, and the jack **Fold** moves it.
- **Lumen E19** opens a filter and an amplifier together. As the sound gets quieter, it also gets darker. A gate on **Strike** hits it. The **Optical** response fades slowly. **Diode** releases quickly.
- **Foothills** is a rising and falling slope generator. **Trigger** makes it an envelope, **Cycle** a slow wave, **Hold** stays up as long as the gate does, and **Slew** slows down what comes in at **In**. **Rise end** and **End** say where it is, so that one can set off the next.
- **Dandelion** generates stepped and smooth random voltages. At each tick there is a new value, in steps and gliding, while another wanders by itself, and **CHANCE** says how many ticks come out at **Gate**. **SCALE** keeps the steps on notes. **LOOP** goes round a stretch of them, and **CHANGE** replaces some each time. The same **SEED** always gives the same numbers.

### Driftwood

![Driftwood with the tones of a metal bar](../src/app/assets/driftwood.png)

**Driftwood** is a thing that you strike or bow. **BODY** is a bar of wood or metal, a tine, a reed, a tube, a plate, a bowl or a string, and the picture shows its tones: how far to the right, how high; how tall, how loud; and how wide the top, how long it rings.

- With **Mallet**, a weight with a soft tip bounces off the body. **HARD** and **WEIGHT** are the mallet, **PLACE** is where it lands. The harder the key, the harder the tip gets, so the sound is also brighter and not only louder. **VELO** says how much of that the keys do.
- With **Bow**, a tone lasts as long as the key. **HARD** is the pressure and **WEIGHT** the speed. The jack **Hard** moves the pressure.
- **PICKUP** listens through the air, through a **Magnet** sensing a moving tine, or through a charged **Plate** sensing a vibrating reed. **NEAR** brings it closer, and then loud notes bend. With **ASIDE** at 0, a magnet hears the tine twice in every swing, an octave up.

### Strings, pipes and things that are hit

![Gossamer with a bowed wave, Bulrush with a reed on a cone, Membrane P2, Cymbal Gong P1 and Shaker P1](../src/app/assets/played.png)

Nothing in these is a recording or a wave from a table. Each works out how a thing moves, and the picture shows the wave that comes of it.

- **Gossamer** is a string. Two waves run along it, and a **Finger**, a **Hammer** or a **Bow** meets them where **PLACE** says. A hammer of felt is thrown off by the waves that come back, and a bow holds the string until it slips. **STIFF** pulls the high tones apart as in a piano. With up to three **STRINGS** on one **BRIDGE**, a note first fades quickly and then rings on. **BODY** puts it on a guitar, a violin, a cello, a soundboard or a banjo.
- **Bulrush** is a pipe. A **Reed** on a **Straight** bore gives the hollow sound of a clarinet, on a **Cone** the full one of a saxophone. **Lips** make a horn of it, and an **Air jet** a flute or, on a stopped pipe, a pan flute. **BREATH** is how hard it is blown, and **BLARE** lets loud waves grow steep on their way, as in brass. The pipe corrects its own pitch the way a player does.
- **Membrane P2** is a round skin. In the middle a hit only sounds the few tones that move there, towards the rim more of them. Hard hits begin higher, by as much as **BEND** says. **KETTLE** pulls the tones towards the clear pitch of timpani, and **WIRES** make a snare of it.
- **Cymbal Gong P1** is thin metal with 64 tones. **WASH** lets the wide swing of the low ones pass their strength on to higher ones. So a hard hit gets brighter after it has begun, a soft mallet makes a tam-tam open slowly, and a soft hit does neither. **GLIDE** bends a gong, and **SIZZLE** adds rivets.
- **Shaker P1** is what beads do in a gourd: a shake puts something in, and they hit at random until it is used up. **THING** is a maraca, a shaker, a cabasa, a tambourine, sleigh bells, a guiro, a rain stick or wind chimes. **MOVE MS** is how long the hand takes, **BACK** how strong the way back is.

### Chameleon

![Glowworm with a pair of tubes, and Chameleon with a folded wave](../src/app/assets/glow.png)

One oscillator with eighteen engines, after the idea of the macro oscillators in modular systems. **HARMON** chooses what the sound is made of, **TIMBRE** how bright it is and **MORPH** its character, and what that means is different for each engine. The picture shows the wave.

- **Two waves**, **Folded**, **FM**, **Formants**, **Overtones**, **Bent phase**, **Chord**, **Vowels**, **Swarm**, **Noise**, **Dust**, **Chaos** and **Bits** sound for as long as the envelope behind them is open.
- **String**, **Bell**, **Kick**, **Snare** and **Hat** are struck by the gate and die away by themselves, after **DECAY MS**.

### Voltage Garden

![Slide M3 with Shift R8 and Gate Echo D4 patched to its oscillator and filter in the 3U rack](../src/app/assets/voltage-garden.png)

Open [Voltage Garden](Voltage%20Garden.symbiosis), start playback and play on the selected track. Both clips are empty so you can record your own part. Use **CORE** to follow the two patches and **3U** to trace the cables.

- **Slide M3** is a monophonic acid bass. Overlap two keys for legato glide. Velocity changes the accent, oscillator shape and diode ladder response. Shift R8 samples an LFO every sixteenth note. The first and third taps move the filter and waveform at different times. Play a short note to hear Gate Echo D4 raise the resonance on the tail. Inspect its **Repeat** cable in **CABLES → PARAM CV** to change the depth.
- **Drift V8** is an eight-voice stereo synth with two detuned oscillators per voice. Hold a chord to hear the opposing pulse-width movement. Fan Q7 moves the two filters and pans around the center.

Both patches are in **Instruments**. The following three polyphonic helpers live in **Envelopes and LFOs**. These native designs draw on Count Modula’s [Analogue Shift Register](https://library.vcvrack.com/CountModula/AnalogueShiftRegister), [CV Spreader](https://library.vcvrack.com/CountModula/CVSpreader) and [Tapped Gate Delay](https://library.vcvrack.com/CountModula/GateDelayMT).

| Module | Try this |
| --- | --- |
| **Shift R8** | Feed an LFO into **In**. Each clock advances the captured values by one tap. Set **STEPS** to 4 and **MODE** to Loop to repeat them. Use **REVERSE** for the opposite direction, Hold to stop and **GLIDE MS** to smooth the changes. |
| **Fan Q7** | Plug a slow ramp into **In**. Send A and D to different grain positions. **SPREAD** sets the distance from the input and **ROTATE** swaps the offsets between outputs. Choose Wrap or Fold to stay within 0 to 1. |
| **Gate Echo D4** | Connect a short gate to **Gate**. Set **SYNC** to 1/16. Taps 1 through 4 play the gate at successive sixteenths. Patch **Repeat** to an envelope for all the echoes and turn **DRY** off to skip the original gate. With sync off, **TIME MS** sets the spacing. Moving **Time** during a pulse can change its length. |

### Phase Workshop

Open [Phase Workshop](Phase%20Workshop.symbiosis) and start playback. The clips are empty. Play a low note on **Swing and Crush** and turn **SWING** through zero. The filter and oscillator follow the changing rhythm, while the odd steps change the crunch before the echo. On **Polar Drift**, hold a chord and move the mod wheel. Key pressure turns the editable **Polar J2 Lab** patch, and the wheel rotates the pair again in **Polar J2**.

These devices use phase, coordinate and amplitude processing described in [HetrickCV’s module library](https://library.vcvrack.com/HetrickCV). Find the first three in **Envelopes and LFOs** and Compand in **Drive**.

| Device | Try this | Design reference |
| --- | --- | --- |
| **Shuffle S6** | Start with eight **PAIRS** per bar. Positive **SWING** delays each offbeat, negative swing brings it forward. Patch **Even** and **Odd** to separate envelopes. | [Phasor Swing](https://library.vcvrack.com/HetrickCV/PhasorSwing) |
| **Stutter P4** | Patch Shuffle’s **Phase** to **Phase**. Try four **STEPS** with three **REPEATS** each. Send **Ramp** to grain position and switch **REVERSE** on to scan alternate repeats backwards. **Accent** marks the first repeat of each step. | [Phasor Stutter](https://library.vcvrack.com/HetrickCV/PhasorStutter) |
| **Polar J2** | Feed two LFOs to **X** and **Y**. Turn the pair with **TURN** and send **X** and **Y** to two pans. **Radius** measures distance from the center and **Angle** gives the direction in turns. | [XY ↔ Polar](https://library.vcvrack.com/HetrickCV/XYToPolar) |
| **Compand C8** | Insert after Beat Repeat. Set **BITS** to 5 and compare the two **LAW** settings. **CURVE** compresses above zero and expands below it. **DECODE** reverses the curve after bit reduction. Set **BITS** to 16 to skip bit reduction. | [Data Compander](https://library.vcvrack.com/HetrickCV/DataCompander) |

Shuffle and Stutter follow the song. Switch **SYNC** off for **RATE HZ**, or connect a rising ramp from 0 to 1 to **Phase** to take over the clock. Both process timing signals. To repeat audio, use Beat Repeat. See [the Lab](#the-lab) to build with the same functions.

### Clocks, steps and decisions

![Orb Weaver, Cicada and Whirlpool, Stepping Stones, Beaver, Estuary and Braided River](../src/app/assets/works.png)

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

![Beehive with its four floors and Scorpion, Dragonfly with its response and Centipede, Switchback with its way and Crossroads](../src/app/assets/wilds.png)

- **Dragonfly** is four gentle slopes in a row that are heard at several places at once: **Low**, **Soft**, **Band**, **High** and **Notch** have a jack each. **BLEND** moves **Out** from one to the next without a hole between them, by hand or by cable. With **RESO** all the way up it sings by itself, and with **KEY** at 100 it follows the keys.
- **Beehive** is a sequencer of four floors with four rows of four cells. Draw them. A bar all the way down is a rest. With one clock, it goes through a row, then the next row, then the next floor. With cables on **Y** and **Z**, each direction has a clock of its own. **SIZE** and **WAY** say how far and which way it goes in each, and **STRAY** sends it somewhere else now and then.
- **Centipede** passes values along: what is at **In** goes to **A** with a tick, and **APART** steps later to **B**, **C** and **D**, so that one melody becomes a canon. Without a cable at **In**, it makes its own from a row of **LONG** bits. As a **Loop** it repeats, and **CHANGE** turns a bit over now and then. In time with a song, the same place always sounds the same, unless **RULE** is **With In**: then it depends on what came in before.
- **Switchback** goes through up to six stretches, each with a level, a time and a curve. It waits at the end of **HOLD AT** until the key is let go. **LOOP** goes round while the key is held, or always. The yellow line shows where it waits. If that is the last stretch, nothing comes after it, and it stays where it is when you let go.
- **Crossroads** plays one of four sounds after the other, with every gate on **Step** or in time with the song. **PLACE** moves between them, and **BLEND** fades instead of switching. The jacks **A** to **D** do the opposite, and send one sound to four places.

### Bursts, wandering melodies, four phases and tied filters

![Burst C01 with a burst, Walker C02 with its notes, Quad LFO C03 with its four legs and Tied VCF F05 with its response](../src/app/assets/marsh.png)

- **Burst C01** answers a gate with a burst of up to 32 hits, a time in milliseconds or a part of a beat apart. **HURRY** makes them come faster and faster, as a ball that stops bouncing, or slower. **FADE** makes them softer or louder, for whatever you connect to **Level**. **CHANCE** leaves some out and **SCATTER** moves them, but the first one always comes. **MODE** says what a second gate does.
- **Walker C02** chooses each note by the one before. Draw the notes it knows. **STAY** repeats the one it has, **HOME** goes back to the first, and otherwise it goes to a neighbour, or further with **LEAP**. **RULE** on **Growth** follows a crowd that grows and starves instead, which is regular with a small **GROWTH** and chaos with a large one. After **PHRASE** steps it begins anew, and **REPEAT** says how often it then sings the first phrase again. The same place of a song always sounds the same.
- **Quad LFO C03** is one slow wave at four places. **APART** at 25 puts them a quarter of a round from each other. **LEGS** can also make each one slower than the first or faster, by two, three and four times. A round takes up to eight bars, or runs freely up to 1,000 Hz.
- **Tied VCF F05** is two of the filters in Dragonfly, **APART** half steps from each other around **CUTOFF**. **SHAPE** makes each a low-pass, a band, a high-pass or a notch. They stand in a row or beside each other, or one is taken from the other, and then **BALANCE** says how much of each you hear. **CROSS** leads each back into the other. The yellow lines show where the two are.

### Filters and voices of their own

Nine filters and effects and three oscillators that are not the usual ones. How they work is in [Voices, odd filters and faceplates](NEW_VOICES_AND_FILTERS.md).

| Module | What you hear |
| --- | --- |
| Tumbleweed 27 | A note that can fall apart into chaos and come back |
| Lark 25 | A choir that says ooh, ah and ee, and walks from one vowel to the next |
| Ammonite 26 | Early shapes: a sine from diodes, ramps, a triangle with spikes, a stepped eight-bit table |
| Icicle F55 | Chirps, egg-shaped resonance and a spring that growls |
| Resin F56 | A passive coil, or tuned bells |
| Mangrove F57 | Low, band, high and notch at once, with a peak that stays loud |
| Toad F58 | A pluck with a rubbery peak |
| Walrus F59 | A screaming studio filter, or two of them as a band or a hole |
| Shale F60 | Two early ladders, one with a band pass beside it |
| Lamprey F61 | A wet, whistling ladder of diodes |
| [Rainfall T12](EffectPanels.md#rainfall) | Echoes that come apart by pitch |
| Butte | A contour that can run round as a slow oscillator |

![The oscillators Tumbleweed with its orbit, Lark with its mouth and Ammonite](../src/app/assets/new-voices.png)

![The filters Icicle, Resin, Mangrove, Toad, Walrus, Shale and Lamprey, with Rainfall and Butte, as faceplates between two rails](../src/app/assets/filters.png)

Choose [**3U**](#rack-views-and-zoom) above the rack to see these filters between rails with the outputs along the bottom.

### A mixer and single voices

- **Tributary** mixes four sounds. Each has a level, a place between left and right and a **CV**, and **Master** moves all of them. The voltages work for each voice on its own.
- **River Delta** takes the eight voices of a cable apart and gives each a jack of its own.
- **Confluence** puts eight sounds on one cable, one for each voice. Cross the cables between the two, and the voices change places.

### A scope and three helpers

![An oscillator into Scope C04, which draws its saw and pulse and reads the pitch, beside Coin Gate C05, Recorder C06 and Multiply C07](../src/app/assets/bench.png)

- **Scope C04** is a scope with two traces and a trigger. It reads the pitch in hertz and the value as a number, and passes both sounds on.
- **Coin Gate C05** takes a gate and sends it out of **Heads** or **Tails**, by chance, by voltage or in turns.
- **Recorder C06** records a voltage for up to 32 beats and plays it again, forward, backward or at another speed. What it recorded is saved with the song.
- **Multiply C07** listens to a clock, multiplies it up to eight times and sends a second one a little later.

### Premade modules

![The rack with the shelf of premade modules, folded ones, and two that are open](../src/app/assets/premade.png)

A premade module is several modules behind one panel. The panel shows only the knobs and jacks that matter, and everything behind it is still there to change. The shelf **Premade modules** in the browser has 17. Drag one into the rack.

| Module | What it is |
| --- | --- |
| Swift | An oscillator that tears at another one, with an envelope for the scream |
| Murmuration | Three oscillators, slightly apart |
| Cuttlefish | A folded pluck through a low-pass gate |
| Woodpecker | A filter that is struck like a drum |
| Foxfire | A drone of gas tubes that slip between divisions |
| Will-o'-Wisp | Plays melodies by itself. **SEED** gives you others |
| Twin Falls | Two filters that one voltage pulls apart |
| Tide Pool | A filter that opens with the loudness of the sound |
| Grotto | An echo with a filter in its loop |
| Dragonet | A ring modulator with an oscillator of its own |
| Skein | Puts each voice at another place between left and right |
| Crosswind | Fades around four sounds |
| Ferry | An envelope and an amplifier, for the end of a voice |
| Sandpiper | Random melodies in a scale, with their gates |
| Weathervane | Four voltages that drift |
| Barnyard | A [drum machine](#drum-circuits) with eight rows, a sequencer and a mixer |
| Heron | A burst of envelopes from one gate |

**OPEN** shows the modules behind the panel, beside a narrow plate:

- **FOLD** closes it again.
- **PANEL** lets you click the knobs and jacks that belong on the front. Those that are on it have a frame.
- **KEEP** saves it for other songs in `Music/Symbiosis/Premade`. It then stands on the same shelf.
- **SPLIT** makes single modules of it again. Nothing is lost.
- A click on the name lets you change it.

To make your own, choose **WIDE** or **3U**, press **MAKE A MODULE** above the rack, click the modules you want and press **JOIN**. One can hold up to 48 modules. Cables, automation and mapped knobs stay as they were, because folding only changes what you see. A song keeps its premade modules, and they can be copied with a device or taken along to another song.

### Vintage circuits

The models track voltages and currents through the circuit. The filters solve the equations of all their capacitors together with the feedback, at twice the sample rate or more. The oscillators shape their waves from the ramp of the timing capacitor.

| Device | Sound, chip or circuit |
| --- | --- |
| Castor 43 VCO | **Bright oscillator.** Saw, pulse, triangle and a sub-oscillator, with a sharp clean edge |
| Pollux 44 VCO, Pollux F44 | **Raw oscillator** and **open four-pole filter**, which stays wide as the resonance rises |
| Mira 45 VCO | **Gliding transistors** in place of a chip. **SHAPE** goes from the triangle over the saw to the pulse |
| Castor F43 | **Smooth multimode filter.** Four poles that can also band pass and high pass |
| Mira F45 | **Airy state-variable filter.** **MORPH** goes from low pass over notch to high pass, and each of them has a jack |
| Mira F49 | **Shifting pole mix.** Four cells and a sum of what stands before and behind each of them. **MODE** takes 15 shapes: low passes, high passes and band passes, notches, filters that only turn the phase, and several of these with a low pass behind |
| Nix 49 | **Glassy integrated voice.** An oscillator, a filter with oscillator modulation and an amplifier |
| Castor A43 | **Snappy envelope**. With **KEY** high notes are over sooner, and the jack **Time** hurries all of it |
| Castor A44 | **Clean amplifier** with pan and a choice of linear or decibel gain control |
| Phase A45 | An envelope and an oscillator that bend the pitch, the pulse and the filter, for each voice on its own |
| Swoop A50 | **A dipping envelope.** It waits **DIP** below where the filter is set, rises to **PEAK** above it, comes back and stays, and goes down again once the key is up |
| Vector mixer | Four sounds and a stick between them |
| Vector path | Moves the stick with every note, along up to five points and around a loop |
| Vesta1 Drift | **Fat transistor core**, down to a slow vibrato. **ROUND** bends the saw |
| Vesta1 VCO | **Pure discrete core**, with a sine that is made of its triangle. A gate on **Start** begins the wave at **START AT** |
| Vesta1 VCF | **Deep dual ladder.** A low pass, a high pass, and a band or a gap made of the two |
| Vesta1 Env | **Soft looping envelope**, with a delay in front, a hold and a loop |
| Pluto1 DCO | **Steady clocked DCO.** A clock sets the pitch and a capacitor draws the ramp |
| Pluto1 Acid, Pluto1 Diode | **Rubbery transistors** and **squelchy diodes**: an acid oscillator and its ladder |
| Rhea 48 VCO, Rhea F48 | **Gritty transistor oscillator** and a **resonant filter** with selectable diode or OTA circuitry |
| Pluto1 OTA | **Smooth OTA filter** with 24 or 12 dB low pass, band pass or high pass |
| Vesta1 Ladder | **Fat transistor ladder** |
| Pluto1 ADSR, Pluto1 Amp | An envelope whose capacitor charges and discharges, and a **punchy amplifier** |
| Zorya F51 | **Slew-limited filter.** Current sets the response speed of the two amplifiers. Loud, fast signals push them into distortion |
| Mimosa F52 | **Inverter filter.** Logic inverters act as amplifiers and distort as input level rises |
| Nunki F53 | **Vocal diode bridge.** A string of diodes that screams from about 80 percent of **RESO** on |
| Kraz 54 osc | **Buzzing gas tubes,** as in the first electronic instruments around 1930. Two lower tubes divide the pitch by **DIVIDE 1** and **DIVIDE 2**, and with less **LOCK** they slip |
| Noise + S&H, Ring mod | White and pink noise, and a held value. Four diodes |

- **AGE** moves the parts of the eight voices a little apart, as in an instrument that was tuned a while ago. At 0 all voices are alike.
- Castor 43 and Mira 45 offer hard, soft and reversing **SYNC**. Pollux 44, Vesta1 Drift and Vesta1 VCO offer hard and soft sync.
- The jack **Lin FM** bends the pitch in cycles instead of octaves, even below zero, so that the note stays in tune.
- Pollux F44 and Castor F43 work as low passes with 24, 18, 12 or 6 dB per octave, band passes or high passes. The ladder has the four low passes. **BASS** gives back the low tones that resonance takes away.

![Four Winds: the path of its stick at the left, with a light for each voice, and the vector mixer](../src/app/assets/vector.png)

Drag the stick of the Vector mixer, or the points of the Vector path. Both are two knobs, so clips and MIDI devices can move them as well. The lights show where the voices are.

Try these combinations to build your own patches.

| Patch | Modules |
| --- | --- |
| Raw dual oscillator | 2 × Pollux 44 VCO, Pollux F44, 2 × Castor A43, Phase A45 |
| Bright sync lead | 2 × Castor 43 VCO, Castor F43, 2 × Castor A43, Phase A45. Delphi and Kestrel are patches of this kind |
| Integrated voice | Nix 49, 2 × Castor A43 |
| Vector pad | 4 × Prism 04 osc, Vector mixer, Vector path, Castor F43 with **BASS**, Castor A44 |
| Discrete oscillator pair | 2 × Mira 45 VCO, Pollux F44 |
| Wide state-variable pad | 2 × Mira 45 VCO, Mira F45. Redwood is a patch of this kind |
| Matrix synth | 2 × Castor 43 VCO, Mira F49, envelopes, LFOs and Phase A45 modules as needed. Banyan is a patch of this kind |
| Dual-layer brass | Two layers, each with an oscillator, Mira F45 as a high pass, Pluto1 OTA, Swoop A50 and Castor A43. Condor is a patch of this kind |
| Three-oscillator ladder | 3 × Mira 45 VCO, Vesta1 Ladder |
| Filtered modular voice | Vesta1 VCO, Vesta1 VCF, Vesta1 Env, Castor A44 and Causeway E15 |
| Mono bass and lead | 3 × Vesta1 Drift, Vesta1 Ladder, 2 × Vesta1 Env. Bison is a patch of this kind |
| Pedal bass | 2 × Vesta1 Drift, Vesta1 Ladder, 2 × Vesta1 Env. Mammoth is a patch of this kind |
| Hard-sync bass | 2 × Vesta1 Drift with **SYNC**, Vesta1 Ladder, 2 × Vesta1 Env |
| Polyphonic ladder | 3 × Castor 43 VCO, Vesta1 Ladder, 2 × Castor A43. Thunderhead is a patch of this kind |
| Stereo dual ladder | 3 × Mira 45 VCO or Vesta1 Drift with **ROUND**, 2 × Vesta1 Ladder, one for each side |

The models use published circuit descriptions. They still need comparisons with measured instruments.

- **Voice components.** See the data sheets for the [four-pole filter](https://bitsavers.mirrorservice.org/components/solidStateMusic/SSM2040.pdf), [oscillator](https://bitsavers.mirrorservice.org/components/solidStateMusic/SSM2033.pdf), [envelope](https://bitsavers.mirrorservice.org/components/solidStateMusic/SSM2056.pdf) and [multimode filter](https://akizukidenshi.com/goodsaffix/v3320.pdf), the [dual-oscillator service manual](https://archive.org/stream/synthmanual-sequential-circuits-prophet-5-service-manual/sequentialcircuitsprophet-5servicemanual_djvu.txt) and the [state-variable filter schematics](https://archive.org/details/Oberheim_SEM_1A_Schematics). Additional sources include Electric Druid’s [filter design study](https://electricdruid.net/cem3320-filter-designs/) and the MAME project’s [envelope model](https://raw.githubusercontent.com/mamedev/mame/master/src/devices/sound/cem3310.cpp) and [integrated voice model](https://raw.githubusercontent.com/mamedev/mame/master/src/devices/sound/cem3394.cpp).
- **Ladders and filter banks.** See the [ladder filter patent](https://patents.google.com/patent/US3475623A/en) and [modular service manual](https://synthfool.com/docs/Moog/modular/Moog_Modular_System_Service_Manual.pdf), with drawings for the [low-pass filter](https://synthfool.com/docs/Moog/modular/moog_904a.gif), [high-pass filter](https://synthfool.com/docs/Moog/modular/moog_904b.gif), [coupler](https://synthfool.com/docs/Moog/modular/moog_904c.gif), [fixed filter bank](https://synthfool.com/docs/Moog/modular/moog914schemo.gif) and [oscillator](https://synthfool.com/docs/Moog/modular/moog_921.gif). The [mono voice manual](https://synthfool.com/docs/Moog/minimoog/Minimoog_Service_Manual.pdf), [pedal bass schematic](https://synthfool.com/docs/Moog/taurus1/Moog_Taurus_Schematic.jpg), modularsynthesis.com’s [fixed filter bank notes](https://modularsynthesis.com/moog/907/907.htm) and a [measured saw waveform](https://link.springer.com/article/10.1155/2011/785103) provide further detail.
- **Voice layouts.** See the [voice component index](https://sdiy.info/wiki/CEM) and the reference configurations for the [three-oscillator poly](https://en.wikipedia.org/wiki/Memorymoog), [two-oscillator mono](https://en.wikipedia.org/wiki/Moog_Prodigy) and [stereo ladder voice](https://en.wikipedia.org/wiki/Minimoog_Voyager).
- **Zorya, Mimosa, Nunki and Kraz.** Sources include amplifier and logic-filter schematics, a 2022 DAFx paper on inverters, the Yusynth diode filter design and descriptions of gas-tube oscillators. Ignition, drift and saturation thresholds are approximate.
- **Other voices.** Sources include mono synth service notes, Tim Stinchcombe’s studies of the [diode ladder](https://www.timstinchcombe.co.uk/index.php?pge=diode) and [resonant filter](http://www.timstinchcombe.co.uk/synth/MS20_study.pdf), Thea Flowers’s work on the [clocked oscillator](https://blog.thea.codes/the-design-of-the-juno-dco/) and published [chorus measurements](https://github.com/pendragon-andyh/Juno60).

## The lab

Use [Circuit Bench](CircuitBench.md) to draw and export an RC network. **Test Bench → Stop + Test** pauses the audio interface for an [offline circuit measurement](CircuitBench.md#offline-tests) and leaves transport stopped.

![The lab: an echo as boxes and cables, and the same echo as text](../src/app/assets/lab.png)

Open **LAB → Circuit Bench** to [draw passive circuits](CircuitBench.md), test component tolerances and make a Protein effect. In an open Protein editor click **Bench**.

A **Protein** is a device that you build yourself. **LAB** at the top, or **⌘7**, is where that happens, while the song plays on.

There are four types, and each of them only offers the blocks that make sense for it:

| Type | What comes in | Where it goes |
| --- | --- | --- |
| Oscillator | `pitch`, `gate`, `fm`, `mod` | On a MIDI track, or into the rack. Eight voices |
| Filter | `in`, `cutoff`, `pitch`, `mod` | Into the rack, one for each voice |
| Effect | `in`, `side`, `mod` | On any track |
| Modulator | `gate`, `pitch`, `in`, `mod` | Into the rack, where its cable moves other modules |

Start with an empty device or one of 43 examples in **LAB → NEW** or the browser’s **Proteins** folder. **COPY** duplicates the open Protein. **EDIT** on a Protein’s panel brings you back here.

![Polar J2 Lab in Phase Workshop with its blocks, cables and editable source](../src/app/assets/phase-workshop.png)

**LAB+** on Shuffle S6, Stutter P4, Polar J2, Compand C8, Shift R8, Fan Q7, Gate Echo D4, Burst C01, Kick Trio X1, Analog Clap X1 and Flecks T16 builds a separate Protein on the same rack row. It captures the shared knob settings and opens the patch for editing. The original keeps playing through its cables. Connect the new device in **RACK** when you want to use it.

On Drum Station, choose a supported pad and click **LAB+** on the kit in Rack. On [Push 1](PUSH_1.md), **Shift + Device** does the same in drum Note mode. These four starters isolate parts of the original devices so you can edit them independently.

| Rack device | Protein | What it takes from the device |
| --- | --- | --- |
| Burst C01 | Burst C01 Lab | Pulse count, width and gap. A synced gap becomes milliseconds at the current tempo. Set **BEATS** to zero for external triggers. |
| Kick Trio X1 | Clay Pot | Pitch, sweep, hold, fall and decay. Try reshaping the fall by adding a fourth argument to `drop`. |
| Analog Clap X1 | Rain Clap | Number of hands and tail length. Change **GAP** to separate the individual strikes. |
| [Flecks T16](EffectPanels.md#flecks) | Backscatter | Threshold as a linear amplitude, grain length, reverse probability and mix level. A delayed trigger places the attack near the middle of each grain. |

Each starter has a single output. The comments in **CODE** explain how to choose a signal or turn off the built-in test modulation. Shift R8 Lab uses **STEPS** as the starting tap on an eight-stage register. Gate Echo D4 Lab takes its starting delay in milliseconds at the current tempo, up to two seconds. Set **BEATS** to zero on that starter to use only external gates.

| Block shelf | Building blocks |
| --- | --- |
| Control | `burst(gate, count, gap, width)` makes 1–32 pulses. Gap and width are in milliseconds. |
| Control | `drop(gate, ms, hold, curve)` holds at 1, then falls to zero. Multiply by a pitch interval in octaves. |
| Control | `onset(in, threshold, rearm)` detects a peak on either channel and waits for quiet before it can trigger again. |
| Delays | `grain(in, gate, ms, reverse)` replays a short stereo capture with soft edges. Set reverse to 1 to play it backwards. A voice finishes its grain before accepting another trigger. |
| Control | Feed `beat(4)` into `swingphase(phase, pairs, amount)`, then feed that result into `stutter(phase, steps, repeats, reverse)`. |
| Control | Use `shiftreg(in, clock, tap, feedback, reverse)` to sample on rising edges and `spreadcv(in, spread, offset, shift)` to move a voltage. |
| Maths | `polar(x, y, turn, output)` selects X, Y, radius or angle with output 0 through 3. |
| Shapers | `compand(in, curve, law)` uses µ-law at 0 or A-law at 1. Try two opposite curves with `crush` in between. |
| Delays | `gatedelay(gate, ms)` delays a pulse to the nearest sample. Connect several in series for more taps. |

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
- `out` is what comes out. `#` begins a comment. `# skin Tropical` near the top gives the device that [skin](#skins).
- Besides the usual oscillators, filters, delays and envelopes, there are blocks such as `lowgate` (a low-pass gate with a lamp), `ring` (something that rings when it is struck), `shift` and `tune` (other frequencies and other pitches), `slope`, `drift`, `chaos`, `euclid`, `riff` and `steps` (a row of drum steps), and circuits such as `tubes` (gas tubes) and the filters `howl`, `logic` and `bridge`. The list on the left explains all of them.
- Pitch is in octaves with 0 at middle C, and `hz` makes hertz of it. Every value has a left and a right side.

Below, there are the knobs, a picture of the box that is chosen, and the result of the trial: whether it is silent, very loud or not around zero, and what its voices cost. **TEST** tries it again and shows what the trial has heard.

**If a Protein breaks, only it falls silent**, or lets the sound through if it is a filter or an effect. The box that broke is red, and **WAKE** begins anew. The song and all other devices play on.

A song keeps the texts of its Proteins, and Undo and the versions know them. **SAVE** also puts one into `Music/Symbiosis/Proteins` as a small text file that you can use in other songs or give to somebody.

You can also open the [offline Modular Lab](Modular-Lab.html), play a starter and press **Save Protein** to keep the knob positions. The [modular guide](MODULAR.md) shows how to turn a saved file into a browser instrument, a Zig or C++ project, a rack plug-in or a hardware device.

## MIDI devices

The controls in [Settings > MIDI](#settings) and the lower MIDI panel share the same port assignments.

Plug in a keyboard and play: it plays the open track, with its wheels and pedals. Devices can come and go at any time. **MIDI** in the lower part lists them and says what each of them is there for. Symbiosis remembers that in `~/Library/Application Support/Symbiosis/midi.json`.

| | From a device | To a device |
| --- | --- | --- |
| **NOTES** | Its keys, wheels and pedals play the tracks | It plays what the MIDI tracks play |
| **SYNC**, **CLOCK** | The song can follow its clock | It follows the song |
| **MAP**, **LIGHTS** | Its knobs and keys can turn what is on the screen | Its lamps and motor faders show where that is |

- At first, every device may do all three. Nothing is sent to it until you switch it on here. Most recognized surfaces get their lamps automatically. On [APC64](APC64.md), switch on **LIGHTS** explicitly to enter DAW mode.
- **Other programs** is Symbiosis itself. They see it as a device called "Symbiosis", which they can play and listen to.
- **LATER BY** makes up for devices that sound too early or too late. It delays what a device gets by up to 300 ms, or the song behind the clock of a device. Negative values make it earlier, by up to 50 ms.
- The first MIDI track sends melody, bass and chords on channels 1 to 3, the next one on 4 to 6, and so on. After five tracks the channels start over. All drums go out on channel 10. To choose a MIDI output and channel for an individual track, add [Hardware Synth](#instruments-outside-the-computer).

### MIDI time code

A tape machine, a video program or another DAW can run Symbiosis by **MIDI time code**. It needs no switch of its own: whatever has **SYNC** on in the **MIDI** tab may send a MIDI clock or time code, and a device that does both is followed by its clock. Symbiosis turns the time into bars by the tempo of the song, with the tempo changes on the timeline, so set those first. While time code runs, the song goes by the tempo map that was there when it began. The hour is not looked at, since tapes usually begin at one o'clock: 01:00:00:00 is the start of the song. All frame rates are understood; running backwards is not followed, and a song longer than about half an hour at 120 BPM is past the end of what can be told.

To send it, turn on **MTC** for an output. It gets 30 frames a second, from zero at the start of the song. The time is that of a clock on the wall, also where the tempo changes or follows SynQ. When the song stops, the time code stops.

### SynQ

SynQ keeps computers on one network at one tempo and beat. Open **MIDI** and switch on **SYNQ**. Allow local network access if macOS asks. Switch it on in the Symbiosis of another computer on the same network. Nobody leads: the panel shows how many others are there, the tempo and where you are in the cycle. Whoever is new takes the tempo that the others have.

- **PLAY** starts at your own song cursor on the next shared **CYCLE**. Choose 1, 2, 4 or 8 beats. Four is the default. Click **WAIT** to cancel. A count-in begins on the boundary. With nobody else there, Play starts right away.
- Change the **BPM** in the header, tap **TAP**, or use a mapped tempo control to change tempo for everyone. Timeline tempo edits stay in your song. Click the teal **SYNQ** in the header to leave and return to the song’s tempo map.
- Switch on **SYNC START/STOP** on both sides if you want either player to start or stop the other. Joining leaves playback alone. Only subsequent Play and Stop gestures are shared. Each player keeps their own song position.
- SynQ takes over from incoming MIDI Clock (**EXT**). You can still send **CLOCK** to other gear. To follow MIDI Clock again, leave SynQ and click **EXT**.

SynQ and shared Start/Stop are off when the app opens. Changing songs keeps the connection. Only timing is shared. Audio, clips and arrangements stay local.

**SynQ has no code.** Anyone on your network who runs it can change the tempo, and start and stop those who share that. Use it on a network of your own. SynQ is our own and does not talk to Ableton Link or to programs that only speak it. [How it works](NEARBY.md#synq).

### Nearby

![The NEARBY panel with two Bluetooth instruments, a controller and a second computer. The devices are made up for the picture](../src/app/assets/nearby.png)

**NEARBY** in the MIDI panel finds instruments and controllers without a USB cable, and other computers that run Symbiosis.

- **SEARCH** looks for Bluetooth instruments and controllers. macOS asks for permission the first time. **CONNECT** keeps a device, and it comes back by itself. An instrument then appears among the MIDI devices, with the same switches as one on a cable.
- **NETWORK** does the same over Ethernet or Wi-Fi. A switch between two computers is enough.
- **LEAD** gives the clock of this song to others, and shows a code. On another computer, **FOLLOW** beside its name asks for that code once and then takes over its tempo and position, and starts and stops with it. Following uses **EXT**, so it takes the place of a MIDI clock.
- Controllers that speak the language of Symbiosis see the names and values of the [control surface](CONTROL.md), the mixer, the scenes and the steps. What you turn there can be undone like everything else.

A controller or tablet on the network shows a code of twelve letters and figures. **CONNECT** asks for it once: type it and press **Return**. From then on the two recognise each other, and nobody without the code can play your song or pretend to be your controller. **WRONG CODE** in the list means that the two do not match; **CODE** lets you type it again. **DISCONNECT** forgets it. Nothing on the network is encrypted, so use it only where you trust everyone. The network is off until you turn it on. Up to eight controllers work at a time, four of them over the network. [Nearby](NEARBY.md) describes the messages and the C kit for building a controller.

### Tablets and phones

![A tablet showing the song of a computer called Studio Mac](../src/app/assets/tablet-control.png)

Symbiosis for iPad, iPhone, Android and Windows tablets is an instrument with a rack and a song of its own. Tap the name of your computer in its bar, and the same pages play the song there: transport, scenes, mixer, knobs, steps and keys. The tablet's own song goes on meanwhile, and its large keyboard plays either of the two.

To connect, open **MIDI**, **NEARBY** on the computer, switch on **NETWORK**, click **CONNECT** beside the tablet and type the code that the tablet shows. Use a trusted private network. Windows supports Wi-Fi or Ethernet. iOS and Android also have [USB options](TABLETS.md#over-a-usb-cable). [Tablets](TABLETS.md) explains how to build and install the app.

### Hardware mappings

Choose **View → Mappings** to reveal the manufacturer folders in the left browser. This returns you to Grid and clears the browser search. You can browse with the hardware unplugged. If the window is locked, press **⌥⌘L** first.

| What you want to do | Where to go |
| --- | --- |
| Sequence [KOBOL Expander, K-2, Model D or CAT](BEHRINGER_ANALOG.md) | Open **View → Mappings → Behringer**, select the synth, check the MIDI channel and choose **ADD TRACK** or **ADD ALL FOUR**. Enable **NOTES** for the clip and **ON MOVE** for the pitch ribbon. **PATCH SHEET** stores physical settings locally. |
| Edit a [DeepMind 12 or 12D](DEEPMIND_12.md) | **View → Mappings → Behringer → DeepMind 12**. Match USB-CTRL to NRPN or CC. Choose **ADD TRACK → EDITOR** to see all 64 controls. |
| Edit a [Korg opsix](OPSIX.md) | **View → Mappings → Korg → opsix → ADD TRACK → EDITOR**. Choose an operator under **FINE EDIT** to adjust its level or ratio one MIDI step at a time. |
| Compare two edits | Under **Settings → SYNTHS**, choose the instrument and **SOUNDS**. Choose A or B and use **TRACK**, **LOAD** or **READ EDIT**. **APPLY** changes the disarmed track locally. **READ EDIT** requires the DeepMind NRPN panel or a compatible opsix. |
| Add a [minilogue xd](MINILOGUE_XD_MIDI.md) track | **View → Mappings → Korg → minilogue xd → ADD XD TRACK**. Stop playback and match **CHANNEL** before adding. The panel maps 40 synth controls and six USER parameters. [Editable widget](Widgets/minilogue%20xd.symbiosis-widget). |
| Browse the [xd oscillator bank](../hardware/minilogue-xd/units/README.md) | Under **View → Mappings → Korg**, choose **USR 02 Tide Pool** through **USR 15 Z1 Chip**. This opens the suggested slot without sending MIDI. Verify the installed slot before clicking **SELECT ON XD**. |
| Sequence the [SH-4d](SH-4D.md) | **View → Mappings → Roland → SH-4d → MAP 5 PARTS**. Stop playback first. Choose **OPEN** beside Rhythm for drum steps or a Tone part for melodic steps. |
| Make a [hardware widget](Widgets/README.md) | **View → Mappings → My mappings → Track widget**. Choose **+ MIDI WIDGET** on an empty MIDI track. |
| Configure connected ports | **View → MIDI Devices** (⌘3) controls notes, clock and mapping input. See [MIDI Learn](MIDI_PROFILES.md) for factory banks and bulk assignments. |
| Assign one knob or button | **View → MIDI Map** (⌘M) opens [Map mode](#map-mode). Click the target and move the hardware control. |

To revisit a mapped instrument, select its track and choose **CONTROLS → Widget**. **NOTES OFF** switches on the note output. **ARM PAGE** immediately sends all assigned values on the current page, so check the destination, channel and values first.

### Instruments outside the computer

![Hardware Synth on a MIDI track](../src/app/assets/hardware-synth.png)

Choose **Hardware Synth** from the browser’s instruments to play an external synthesizer. It sends MIDI notes to the synth and can return its audio to the same track through your interface.

1. Add **Hardware Synth** to a MIDI track. Set **PLAYS** to the MIDI output and **CHANNEL** to the channel the synth listens to.
2. Connect the audio outputs of the synth to the interface. **RETURN** is the input or the pair where its sound arrives. That opens the audio input chosen in **AUDIO**.
3. Put effects behind it, mix it and automate it like any other track.

- **It is in time.** The way out and back takes some milliseconds, and the panel says how many. The rest of the song waits for that long. If the synth itself is slow to answer, **DELAY MS** makes up for it.
- With **RETURN** at None, the sound stays outside, for a synth on a mixing desk. The notes then arrive together with what you hear from Symbiosis.
- **PROGRAM** and **BANK** ask the synth for one of its sounds. They count from 1, and 0 leaves the synth as it is. A clip can move them.
- Pitch bend, the mod wheel, pedals and both kinds of aftertouch go along, also those that a clip moves.
- **MPE**, behind channel 16, gives each note of an expressive keyboard its own channel. The synth must be in MPE mode with the same bend range. On a single channel, only the pressure of each key is kept.
- In **MIDI Devices**, the output’s **NOTES** switch reads **SYNTH** when Hardware Synth reserves that port. Only tracks explicitly routed to that output send notes there. To play several parts on one synth, add **Hardware Synth** to each track and choose a different channel for each part.
- Choose **Other programs** to send notes to an application that listens to the Symbiosis MIDI port.
- The song keeps the name of the device. If it is unplugged, its name is red until it is back.
- An export renders faster than a synth can play, so the synth is missing there. **WHAT: Live** records it, or record the track into an audio track first.

### MIDI Control

For an internal MIDI cable use **CC Line**. Put **Note Glass** after it, choose a lane, set **CC 1** to 74 and move **VALUE 1**. See [control and routing recipes](DeviceCoverage.md#midi-and-performance). The following instructions concern external hardware.

![MIDI Control with eight assigned knobs and a preview of NRPN 17 on channel 2](../src/app/assets/midi-control.png)

Add **MIDI Control** from **MIDI effects** to a MIDI track. To control an external synth, place **MIDI Control** before **Hardware Synth** and choose the same output and channel on both devices. MIDI Control can also send to a separate device, such as an effects processor. It leaves the port’s **NOTES** switch alone.

1. Choose **MIDI OUTPUT** and **CHANNEL**. Click one of the eight knobs and give it a name.
2. Choose **MESSAGE** and type its number. For a synth that uses CC 74 for cutoff, choose **CC 7-bit** and enter `74`. Return accepts an edit and Escape cancels it.
3. Check the hex preview in Devices. **ARM** sends every assigned value once, then sends changes. **SEND ALL** repeats the current values. Click **ARMED** to stop sending.
4. Turn a knob, map a hardware control, link a macro or draw a clip lane. The lane stays with the same knob through renaming and reassignment.

| Message | Number | What leaves the port |
| --- | --- | --- |
| CC 7-bit | 0–119 | One value from 0 to 127 |
| CC 14-bit | 0–31 | The coarse value on that controller and the fine value 32 controllers higher |
| NRPN | 0–16383 | Parameter selection on CC 99 and 98, then data on CC 6 and 38 |
| [BEND](BEHRINGER_ANALOG.md) | No controller number | Channel pitch bend from 0 to 16383, centered at 8192 |
| [DM NRPN](DEEPMIND_12.md) | Continuous DeepMind addresses such as 39 and 41 | The same four messages with a value limited to 0–255 |
| [xd 10-bit](MINILOGUE_XD_MIDI.md#ten-bit-knobs-and-custom-mappings) | 43, 44, 54 or 104 | CC 63 carries the low three bits, then Cutoff, Resonance, Shape or Shift Shape carries the upper seven bits |
| [xd USER](MINILOGUE_XD_MIDI.md#play-an-installed-oscillator) | 1–6 | Output to a USER oscillator parameter in the range 0–100%. Choose the installed oscillator separately. |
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
- **The ready sounds** open up, get louder or change their tone, and a **voice** around an oscillator opens its filter. Tracks in songs from before keep their cables: join **Press** to **Cutoff** there. Nightjar, Loon and Trumpeter also get a vibrato. Bluebell and Ivory Gull are pianos and stay as they are.
- **The Vela 08** opens its filter, as far as **PRESS** says. It has one voice, so the hardest key counts. Songs from before have **PRESS** at zero and sound as they did.
- **Coral Reef** opens the filter of the pressed key.
- **MIDI effects** pass the pressure of a key on to every note that they make of it: a transposed note, a whole chord, or the steps of an arpeggio.
- **Plug-ins** and devices outside get it as well, each key by itself.
- In [map mode](#map-mode), a knob that belongs to a key can follow the **PRESSURE** of that key.

- **Wolf 16** gets louder and brighter, also on a pad, and **Grain** gets louder and denser. **TOUCH** says how much, and is at zero in songs from before.

If a key and the whole keyboard are pressed, the harder one counts. The other drum synths do not listen to pressure.

### Wheels and pedals

- **Pitch bend** moves the Vela 08, Grain, Wolf 16, Coral Reef and Voices by two half steps. **BEND VCO** and **BEND** change that for the Vela 08, for Coral Reef and for Voices. **BEND VCF** also moves the filter of the Vela 08.
- **Modulation** is vibrato on the Vela 08, as much as **MOD LFO** says, and adds vibrato on Coral Reef. In the rack, Voices has it on the jack **Mod**.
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
- A key used by MAP no longer plays an instrument on that input. New assignments use the CoreMIDI input ID when available, with exact input names for devices without stable IDs. A missing named device leaves its mapping inactive. Another controller can use the same channel and CC for a different target. Unnamed legacy mappings without an ID still listen on any MAP input.
- [Hardware mappings](#hardware-mappings) include the Roland SH-4d and Korg minilogue xd. Their [widgets](Widgets/README.md) use ordinary clips and support user-defined layouts, MIDI control pages and audio returns.
- On **minilogue xd KBD/KNOB**, the [ten-bit knobs](MINILOGUE_XD_MIDI.md#ten-bit-knobs-and-custom-mappings) use CC 63 for the low bits. Learn the knob itself. An older seven-bit assignment keeps its resolution until you remap it.
- [Launch Control XL](LAUNCH_CONTROL_XL.md) keeps **A MIX** (Factory 1) and **B DEV** (User 1) separate, even on the same MIDI channel and CC. Select the layer before learning a target. F1 and U1 in MAP show which layer owns it.

- Knobs with 14 bits work too, as pairs of controllers and as numbered parameters (NRPN and RPN).

### Grids and mixers

Start with the [controller and port guide](CONTROLLER_PROFILES.md) to choose the right input and output. For [APC64](APC64.md), enable **MAP** and **LIGHTS** on the DAW pair. For [monome Grid or Arc](MONOME.md), start the serialosc bridge. The button beside **NOTES** in the list of devices says what Symbiosis takes it for. Click it to choose another one, or none. A frame in the grid shows which clips the pads are about.

![A Launchpad X in the workshop: its lamps as they are now, and what the chosen button does](../src/app/assets/surfaces.png)

| Maker | Known devices |
| --- | --- |
| Novation | [Launchpad, MK2, X, Mini MK3, Pro and Pro MK3](LAUNCHPAD.md). Launchkey MK3, Mini MK3 and MK4. [Launch Control XL and Mk2](LAUNCH_CONTROL_XL.md) and XL 3 |
| Akai | [APC64](APC64.md), APC40 and mkII, APC mini and mk2, APC Key 25 and mk2, Fire, [MIDImix](MIDIMIX.md) |
| Ableton | [Push 1](PUSH_1.md) with a four-line display, Session paging and melodic and drum sequencers. Push 2 and Push 3 as controllers without their displays |
| Pioneer DJ | [DDJ-FLX4 and DDJ-400](#dj-controllers) |
| Mixers | Mackie Control and what speaks like it, with its extender, X-Touch Compact and Mini, FaderPort 8 |
| Korg | [nanoKONTROL, nanoKONTROL2, nanoPAD and nanoPAD2](CONTROLLER_PROFILES.md#korg-nanokontrol) |
| monome | [Grid 64, Grid 128, one half of Grid 256 and Arc](MONOME.md) |
| Others | [DIY 8×8](CONTROLLER_PROFILES.md#diy-8x8), Midi Fighter 64, Twister and Spectra, MiniLab 3, [Behringer KICK](GROOVEBOX.md#as-a-controller), and any sixteen drum pads |

On the first **Push**, use the **User Port** and choose **Push**. In **Session**, hold **Select** to open a clip silently, **Stop** and a track button to stop one track, or **Shift + Stop** to stop all clips. Octave −/+ pages eight scenes. Press **Note** twice on a melodic MIDI track to sequence eight pitches, or **Shift + Note** for a split layout. [Working with Push 1 and Symbiosis](PUSH_1.md) walks through a two-bar loop. For a first run, [open the eight-track session](Push%201%20Session.symbiosis) and [print the controls](Push%201%20Quick%20Reference.pdf).

The available pages depend on the profile. Some devices reach the mixer with a second press on the clip button. APC64 has dedicated strips for mixing and uses **Fixed** for the Symbiosis step editor.

| Page | |
| --- | --- |
| **Clips** | A pad launches its clip, and an empty one stops the track. What plays is green, what waits blinks, and what records is red |
| **Keys** | The open track is played in the key of its clip, and the root is lit. Up and Down switch between eight banks of 16 drum pads. Larger grids also offer 16 velocity levels and steps for the selected drum |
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

Each surface of your own is a small text file in `Music/Symbiosis/Surfaces` that you can give to somebody. [The study](CONTROL.md) says how such devices speak, and what could come next.

## Audio interfaces

On Mac, open **Studio Consoles → Interfaces** to join up to eight Core Audio inputs with up to 256 channels total. Load an existing Mac group into the draft or build one in order. Output stays on your chosen playback device. Save up to 12 named presets. **Alignment** can measure a common reference and compensate for relative input delays across interfaces. See the [setup guide and starter projects](INTERFACES.md).

For WING Rack and TASCAM Model 24, open **Settings → Audio → Studio Consoles** or press **⌥⌘I**. See the [console setup guide](CONSOLES.md) for device connections, USB recording layouts, WING remote control and playback returns.

[Settings > Audio](#settings) lists input and output devices by name, channel count and sample rate. The routing controls are shared with the lower panel. Stop recording before changing devices.

**AUDIO** in the lower part shows what plays and listens, and which track has which of its channels. Symbiosis remembers it in `~/Library/Application Support/Symbiosis/audio.json`.

![The AUDIO tab: the choices of the interface at the left, and tracks against pairs of outputs at the right](../src/app/assets/audio.png)

| Choice | |
| --- | --- |
| **PLAYS THROUGH**, **LISTENS TO** | Two devices or the same one. **Mac** follows the Sound settings |
| **RATE** | As the device is, or any rate that it has from 44.1 to 192 kHz |
| **BUFFER** | How much sound the device takes at once. Less of it is quicker to answer and leaves the computer less time |
| **MASTER ON** | The pair of outputs with the master |
| **CLICK AND BROWSER ON** | Another pair for the metronome and what you listen to in the browser, for headphones that only you wear |

Below that is how long a sound takes to the jacks, and from the input to the output while a track listens. **DROPOUTS** counts overloads reported by the device. **MAX** is the slowest callback in microseconds. **LATE** counts callbacks that exceeded their buffer time. When the song and device rates match, **WORST** shows the largest excess and **MOST LATE IN A ROW** shows the longest run of missed deadlines. **MIDI LOST** counts rejected messages in the engine’s input, typing, output and clock queues. **INVALID** and **TINY** count nonfinite and subnormal samples replaced by silence at the output. Click **RESET** or either counter row to clear these readings.

To run six decks through the current Mac output without making sound, use `zig build run -Doptimize=ReleaseSafe -- device 10 locked`. Use `decks` for variable speed without key lock. The test leaves the device rate and buffer size alone. See [graph and playback benchmarks](Optimization.md#graph-and-playback-benchmarks) for the offline tests and how to read the numbers.

**OUT** has a row for each track and a column for each pair of outputs. Click where they meet, and the track goes there instead of the master, with its effects, its level and its pan. Click again, or on **MASTER**, and it is back. Groups and returns can do the same. A track in a group goes back to its **GROUP**. The mixer shows the pair beside **READ**, and a click on it leads here.

**IN** has the audio tracks and all the inputs, with a lamp that shows where something comes in while a track listens. Click one input for a track in mono, and its neighbor as well for a pair.

- **A device that you unplug** is not forgotten. Ordinary audio falls back to the Mac's output. CV disarms and stays off when the device returns. No other microphone is opened in its place.
- **A song keeps its rate** while it is open. If the device has another one, the song is converted, and **PLAY IT AT** builds it anew at the rate of the device. It stops for that, and undo begins anew.
- **Two devices have two clocks.** The input is resampled to follow the output, so they do not drift apart. Audio MIDI Setup can combine several audio devices. Choose physical devices by name for CV. All eight output buses share one interface.
- **The master does not have** what goes to outputs of its own, and neither does its export. The files of single tracks do.

### CV In

[CV In Practice](CV%20In%20Practice.symbiosis) lets a hardware sequencer
play a rack instrument using input 1 for pitch and input 2 for gate. Check
the interface's DC coupling and [input range](CV.md#play-the-rack-from-an-external-sequencer)
before connecting anything. In **AUDIO → CV → IN + TUNE**, choose an external
device under **LISTENS TO** and click **ENABLE CV IN**.

Add **Modules → Utilities → CV In** for each signal. Set **INPUT**, **FULL V**
and **ZERO mV** to match the channel. Watch the voltage and gate in the
module header while adjusting the trim. Patch **Pitch** and **Gate** to an
instrument, **Mod** to a parameter, or **Env** to follow a changing level.
**Volts** gives the calibrated voltage directly. Opening a song leaves CV In
disabled. Live hardware inputs are unavailable during offline export.

### CV Out

Open [CV Practice](CV%20Practice.symbiosis) in **Rack** to see the wiring.
The first three buses carry pitch, gate and the modulation wheel from **Voices**.
The next three follow the transport. The project opens silent with no physical
outputs armed. To add a signal to your own rack, choose **Modules → Utilities → CV Out**
and give it a bus letter from A to H.

Read the [setup and calibration guide](CV.md) before connecting hardware.
In **AUDIO → CV**, choose a named non-default interface with spare DC-coupled
line outputs. Keep speakers and headphones disconnected from those routes.
Use a meter alone for the test levels. Enter the measured millivolts and
limits for each output, then arm the buses you want. **CV ALL OFF** disarms
them together, including on a locked stage. The hardware assignments and
measurements stay on this Mac. Songs never grant output permissions.

### Oscillator tuning

After measuring the output with a meter, follow the [return setup](CV.md#tune-an-oscillator).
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

Try [Exchange Check](Exchange%20Check.dawproject), a short test with a tempo ramp, meter change, group, send, notes and audio. The import preview lists which installed plug-ins can restore their state, which need defaults and which stay unloaded. See [what transfers](DAWPROJECT.md) for limits, plug-in handling and verification.

## Versions

Symbiosis keeps earlier versions of the song while you work. **VERSIONS** in the lower part lists them, and you can look at each one, take something from it or go back to it.

![The versions of a song: the list in the middle, and at the right what has changed since the chosen one](../src/app/assets/versions.png)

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

![The undo steps of a song, the latest at the top](../src/app/assets/steps.png)

## From the command line

`Symbiosis` stands for `zig-out/Symbiosis.app/Contents/MacOS/Symbiosis`, or for `zig build run --`.

| Command | What it does |
| --- | --- |
| `Symbiosis song.symbiosis` | Opens a project |
| `Symbiosis dawproject import source.dawproject copy.symbiosis` | Imports a new song. Omit the destination to preview the conversion |
| `Symbiosis dawproject export song.symbiosis copy.dawproject` | Writes an exchange copy. Omit the destination to preview it |
| `Symbiosis render out.wav 8 song.symbiosis` | Writes eight bars to a file. Its name decides between WAV, AIFF, FLAC and M4A. With a style and a seed in place of a project, such as `house 42`, it plays the sequencer |
| `Symbiosis render out.flac song.symbiosis what=timeline files=both` | Exports with the choices of the window. `Symbiosis help` lists them. `saved` takes those that the project keeps |
| `Symbiosis picture out.bmp 6 rack devices 1360x820` | Draws the window on beat 6 without opening it, with the `rack`, the `lab`, the `grid`, the `timeline` or the `set-list` stage. `row-roll` and `row-notes` show the first row stacked. Instead of the devices it can show the `clip`, its `notes`, the `canyon` drum editor, its `tracker`, its `score` or its `automation`, the `chords`, the `lyrics`, the `mix`, the `midi` devices, the simulated `cv`, `cv-in` and `cv-tune` panels, the `export` or the `versions`. `settings-look` shows the skins, and `skin="Polar Night"`, `track-skin=` and `device-skin=` put one on |
| `Symbiosis picture out.bmp 6 rack-core rack-zoom=75 1360x820` | Draws the horizontal device rows at 75%. Use `rack-3u` for tall panels or `rack-strips` for just the channel strips. |
| `Symbiosis save song.symbiosis` | Writes the song that the window opens with |
| `Symbiosis modules` | Lists all modules with their jacks and settings |
| `Symbiosis readers FOLDER` | Reads every sound file in a folder with our own readers and with those of the Mac, and says where they differ |
| `Symbiosis hearing` | Has our instruments play known notes, and says how many of them [Starling](#notes-from-a-sound) gets right. `melody`, `bass`, `chords` or `hits` tests one kind |
| `Symbiosis voice in.wav out.wav 3 0 -6` | Takes one voice or one single-note instrument apart into its tone and its air. Here the tone goes up 3 semitones with no added gain, and the air gets 6 dB quieter. With enough neighbouring harmonics, the shape of the voice stays in place. A pure tone or isolated harmonics keep their levels as they move |
| `Symbiosis room response.wav` | Listens to the recorded response of a room, and says how to set Great Basin so that it lasts and builds up like it |
| `Symbiosis balance song.symbiosis` | Says how loud each track is, and where its fader would make all of them as loud as each other. It changes nothing. A number after it is the loudness to aim for, in LUFS |
| `Symbiosis scan PLUG-IN` | Says what is in a CLAP or VST3 bundle |
| `Symbiosis device` | Lists the audio interfaces with their channels and rates, runs the output without sound and says how much time is left. It names the input but does not open it |

`zig build test-app -- recording` only runs the tests with this word in their name. `test-synth`, `test-fx`, `test-analog`, `test-midi`, `test-theory`, `test-words`, `test-watershed`, `test-starling`, `test-protein`, `test-plug` and `test-drivers` test the other parts.

`zig build test-app -- SynQ` runs the transport, deck and panel checks with a simulated peer, so the test runner never joins a real session. `zig build test-control` runs two real sessions against each other over the loopback interface. The [hardware checklist](READINESS.md#needs-hardware) covers a rehearsal across two machines.

## How it works

| Folder | Contents |
| --- | --- |
| [src/motion](../src/motion) | Modulation, physics, chaos, evolving patterns, MIDI scheduling and clip capture |
| [src/rack](../src/rack) | Signals, modules, the tracks, the patch and its compiled plan, plug-ins, and the engine shared with the audio thread |
| [src/synth](../src/synth) | The oscillators, filters and envelope, ported from GLIESE_710, and the parts of Spectre-Filter and Z1 |
| [src/analog](../src/analog) | Circuit models for oscillators, filters, amplifiers, envelopes and complete voices |
| [src/fx](../src/fx) | The effects |
| [src/midi](../src/midi) | The MIDI effects |
| [src/theory](../src/theory) | Keys, chords and what follows them, how a score is engraved, and the MIDI and MusicXML files |
| [src/words](../src/words) | How English words sound, where their syllables are, what rhymes, and how words lie on notes |
| [src/drums](../src/drums) | The drum synths, ported from their plug-ins |
| [src/chrono](../src/chrono) | The sequencer's patterns and generators |
| [src/grain](../src/grain) | Grain's voice engine |
| [src/protein](../src/protein) | What Proteins are made of: the blocks, the translator, what runs them, their trial, and what the mouse does to their text |
| [src/watershed](../src/watershed) | What takes a sound apart: the bands, the way to the network and the way back |
| [src/starling](../src/starling) | What hears notes: one voice, chords, beats, and the ear that listens while you play |
| [src/plug](../src/plug) | The devices as plug-ins: what each one is, its window, and the three formats |
| [src/drivers](../src/drivers) | WASAPI, ALSA, JACK, Linux MIDI, touchscreen input and WAV recording for the [player](../src/player.zig) |
| [src/performance](../src/performance) | Hardware actions and feedback, the session adapter and the touch panel |
| [src/app](../src/app) | The project and its files, versions, recording, automation, export, undo, audio and MIDI devices, the interface and the Mac window |

- **A patch compiles to a plan.** Editing cables never touches what is playing. The main thread compiles a new plan and the audio thread changes over at its next block.
- **Feedback works.** Modules run 64 frames at a time in the order of their cables. Modules in a loop run one frame at a time, and the cable that closes the loop adds one sample. A plug-in in a loop adds 64 frames.
- **The timeline is a list.** After every edit, the main thread makes a new list of what each track plays from where to where, and nobody changes it any more. The audio thread goes on with it, in the middle of a clip if the song is there. At the end of a loop only the place on the list jumps. The clock of the song goes on, and with it the echoes, the clips of the grid and the devices that follow.
- **Clips move knobs block by block.** Before each block, the audio thread looks up where the lanes of the clips are, and the modules glide there. The setting itself stays as it was, so a lane leaves nothing behind when it goes.
- **A console sees its cables.** Everywhere else, the sounds that meet at a jack are added up before a module gets them. Conflux X01 gets each of them by itself. It runs every channel at twice the rate, adds them up there, and only comes back down behind the bus.
- **Late sounds are made up for.** Limiters and some plug-ins look ahead and are late. Where sounds meet, the others wait for the latest one. Knobs behind them move as late as the sound. Recordings, exports and MIDI out stay in time with what you hear.
- **An export plays a copy.** The project is copied with its plug-ins, and a thread of its own plays the copy. Everything first goes to files of 32-bit floats, because nobody knows how loud and how long a sound is before it is over. The files that you asked for are made of those. A 32-bit WAV without a change of level has exactly what the rack plays. **Live** has no copy. There the audio thread hands over what it plays, and does not wait for the disk.
- **A version is a copy, too.** The main thread copies the song, which takes a millisecond even with some megabytes of samples, and a thread of its own writes it down. Every file is written beside the old one and only takes its place once it is complete. When you look at a version, the two songs change places between two blocks, and what played before fades out within some milliseconds.
- **The last state costs no time.** The main thread only copies the song and gives that a thousandth of its time at most. While the song plays it does not ask the plug-ins. A note beside the settings says which song is open and since when, and it is only taken away when Symbiosis ends in order.
- **The graphics processor paints.** The interface writes down a few thousand shapes for each picture, and a Metal shader paints them with the same arithmetic that the processor would use. If that fails, the processor paints as it did before. [What the graphics processor is for](GPU.md) has the measurements, and says why the sound stays where it is.
- **A network hears, and Zig does the rest.** Watershed cuts a sound into pieces of two seconds, and each of them into 128 bands with short spectra. For every stream, the network answers with a mask that says how much of all this belongs to it. Core ML runs the network, mostly on the graphics chip. The pieces overlap and go over into each other. What belongs to nobody goes to the rest, so the streams add up to the sound again.
- **Starling hears without a network.** For a melody it compares the sound with itself, shifted by the length of one wave, and picks the most likely way through all the pitches that come into question. A bass is heard the same way, over longer stretches and only low down. For chords it lays out the spectrum by notes, takes the strongest tone with its overtones away, and looks at what is left. A beat is sorted by where its strikes have their energy.
- **Words are looked up by their sound.** A dictionary of 2 MB says how English words are spoken, so *though* rhymes with *snow* and not with *cough*. It is made by [tools/words.py](../tools/words.py). Nothing you write leaves the computer.
- **A Protein cannot take the song along.** Its text has no loops, no jumps and no memory to reach into, so what it does in a block ends, and how much memory it takes is known beforehand. Before a new version plays, it is tried on a bench of its own, with loud and strange input and its knobs everywhere. If its sound ever turns into something that is no number, the audio thread notices it within the block, stops this one Protein, and says which line it was. Effects and filters let the sound through then. A changed text takes over between two blocks, with the echoes and envelopes of the lines that kept their names.
- **Modules keep their numbers.** The number of a module decides how the parts of a vintage circuit scatter, and tells the lanes of a clip what to move. The project keeps it, so that a song sounds the same when you open it again, and so that two versions can be compared.
- **The audio thread never waits, allocates or frees.** MIDI has a thread of its own, and notes carry the time at which they are heard. The clock of an audio input drifts against that of the output, and the input is resampled to follow it.
- **A clock is a line.** The ticks of a MIDI clock come a little too early or too late. The song glides along the straight line through the last two beats of them, and a quicker line tells when the tempo has really changed. A tick that gets lost on the way is counted when the next ones prove that it is missing, so the song does not stay behind.
- **A silent rack rests.** After ten seconds of silence while stopped, the modules pause until a key, a knob, a cable or Play wakes them. Voices that nobody hears are skipped, and a pad only costs time while it sounds.
- **The sound is checked against the original.** [tests/gliese-710.txt](../tests/gliese-710.txt) holds the output of GLIESE_710 for 374 settings, written by [tests/gliese-710.cpp](../tests/gliese-710.cpp). [tests/drums.txt](../tests/drums.txt) does the same for the drum synths, with 91 settings from [tests/drums.cpp](../tests/drums.cpp), and [tests/nest.txt](../tests/nest.txt) for Drum Bank E1, with 84 from [tests/nest.cpp](../tests/nest.cpp). [tests/spectre.txt](../tests/spectre.txt) covers the parts of Spectre-Filter and comes from [tests/spectre.rs](../tests/spectre.rs). [tests/z1.txt](../tests/z1.txt) covers the parts of Z1, with 356 settings from [tests/z1.cpp](../tests/z1.cpp), and [tests/z1-chain.txt](../tests/z1-chain.txt) its effects, with 48 from [tests/z1-chain.cpp](../tests/z1-chain.cpp). [tests/caves.txt](../tests/caves.txt), [tests/elder.txt](../tests/elder.txt), [tests/wolf-space.txt](../tests/wolf-space.txt), [tests/wolf-brr.txt](../tests/wolf-brr.txt) and [tests/wolf.txt](../tests/wolf.txt) cover Caves R02, Box Elder and Wolf 16, with 120 settings and 128 blocks of samples from the C++ files beside them. The other effects, the MIDI effects and the vintage circuits are not ports. Their tests measure what they do. The loudness meter is held against tones from EBU Tech 3341 and 3342.

### What differs from the originals

- **GLIESE_710's filter** starts as a Ladder 24 without saturation. In the original, the ladder amplifies the sound inside its feedback loop, so with its default saturation of 35 it whistles by itself from a resonance of about 5 percent on. Here that gain is taken out of the loop, and it only whistles above 90 percent.
- **GLIESE_710's string** was 4 to 60 cents flat. Here it is in tune.
- **Caves R02** has neither the Custom IR model nor the presets of the original. Its EQ shapes the reverb alone unless **EQ ON** says otherwise.
- **Wolf 16** is a drum with one voice in the original. Playing it by key, its voices, **ONE SHOT** and seven of its eight built-in sounds are new.
- **Z1's** state-variable and formant filters differ at high cutoffs, where the original howls. The Arc 10 osc has no fixed pitches, key scaling or pitch envelope.
- **Mira F49** uses ideal tap weights. Different filter shapes can produce different output levels. **Coral Reef**, **Swoop A50** and **Condor** model voice behavior without simulating individual components.

## Limits

- The full editor runs on macOS. The [Windows and Linux players](PLATFORMS.md) read WAV, Wave64, AIFF, AU, CAF, FLAC and Apple Lossless media and omit plug-ins. Windows has playback only. Linux adds live input, WAV recording, MIDI and an optional performance screen. Physical hardware tests are still pending.
- Recall keeps 60 seconds of sound. A minute takes 23 MB for each track at 48 kHz and more at higher rates. All tracks share 256 MB, about ten of them at 48 kHz. Beyond that, the track that has not listened for longest gives its memory away, and a track for which there is no room keeps nothing.
- The graphics processor paints the windows on Macs with Apple silicon. Windows of our own plug-ins in other programs are still painted by the main processor. If something ever looks wrong, `defaults write com.deastrobooking.symbiosis PlainDrawing -bool YES` turns it off from the next start on.
- The control surfaces follow the makers’ documentation and measurements. [Eight Push 1 inputs were checked on hardware](PUSH_1_MAPPING.md). Its four-line display uses MIDI. Push 2 and Push 3 displays are unsupported.
- [Nearby](NEARBY.md) was tested with devices made by software and within one computer. No Bluetooth instrument, second computer, switch or Wi-Fi network was tried yet. On macOS 12, Bluetooth instruments have to be connected in Audio MIDI Setup.
- The [tablet app](TABLETS.md) has to be built from source and always opens the same song. It was tried in a window on a Mac, and not yet on an iPad or an Android device.
- One game controller works at a time, and only while Symbiosis is in front. It has no button for redo. It was tested with a controller made by software, and not yet with a real one.
- Recordings across tempo changes have no automatic warp pins. Add pins if you want to stretch a take after changing the tempo map.
- Automatic warping looks for tempos from 60 to 200 BPM in groups of four beats. It needs drums or something else with clear attacks. It was tried with made-up songs and with 408 loops whose tempo is in their name: 263 were right, 32 were counted at half or double speed, 22 were wrong, and for 91 it was not sure enough and said so. Whole recordings of bands were not among them.
- A clip can have up to 48 slices. **ATTACKS** takes the 48 strongest.
- **Mix** takes about 1 percent of a processor core for each clip that is stretched. Far beyond half or double speed, any stretching can be heard. Songs with such a clip, or with a deck whose song does not keep its tempo, need project format 28.
- Pedals X06 and Tube Amp X07 use the part values that are commonly given for such circuits, and the amplifiers are kinds of amplifier and not one certain one. Cabinet X08 is voiced by ear. None of the three was measured from hardware. For the measured sound of a cabinet, load its response into Fossil.
- Buttes X18 and Whales X19 follow published circuits where these could be found. Other part values are typical ones, above all in the bass amplifiers. Cabinets and microphones are voiced by ear, and nothing was compared with a real amplifier. The reverb, tremolo and chorus of the originals are missing. A lot of gain on tones above the fretboard folds back some overtones. Songs with one of the two need this version.
- Mimic T06 moves pitch with two reading heads, which shimmers a little and does not keep the voice of a singer.
- The tracker has no slides, arpeggios or other pattern commands, and it copies one cell at a time. Only samplers hear where a note says to begin and which way to run, and a MIDI effect in front of one drops both.
- New MIDI clips inherit their starting meter. The score still uses one meter per clip, and MusicXML export uses one meter per file. Chord and step-pattern editors retain their own grids. The score of a clip and the stacked row are long lines: there are no pages, no printing and no tablature, and triplets of quarters are written with ties. A compressed score (.mxl) has to be unpacked first.
- The chords go round for the whole song, so a verse and a chorus cannot have rounds of their own. What is proposed follows common rules of harmony and does not know the style of your song.
- The lyrics know how English is spoken, in its American way. In other languages the syllables, stresses and rhymes are guesses, and letters outside of the Latin alphabet cannot be shown. Nothing sings the words, and they cannot be matched to a recorded voice by themselves. From MusicXML only the first verse is read. The stage is in the main window and not on a second screen.
- Automation belongs to clips, on the timeline too, so nothing moves without one. A clip moves up to 64 knobs, with 4096 corners in all. **SOLO**, the switches of the devices, the knobs of an audio clip itself and what changes how late a sound is cannot be automated.
- While a clip moves a setting of a plug-in, what you turn in the plug-in's own window is not written and only lasts until the clip moves on.
- CLAP banks are listed when the provider identifies the current plug-in. Private banks may only appear in the plug-in’s own window. Symbiosis presets work in either case.
- A way between snapshots moves up to 32 settings of a plug-in in each block of 64 frames, and looks at the first 512 of them.
- As plug-ins, the devices were tested with [pluginval](https://github.com/Tracktion/pluginval), clap-validator and Symbiosis itself, and not yet in other music programs. MIDI effects, single rack modules and Proteins are not among them. The bundles are signed for the computer that built them only, and need its version of macOS or a later one. The lists behind **SOUND** and **MODEL** of Wolf 16 have grown, so automation of these two that another program kept from a bundle built before 28 December 2026 points at other choices now.
- By default, a plug-in crash during playback or editing can still close Symbiosis. [Isolated playback](#isolated-playback-and-editor-windows-experimental) is available as an experiment. Plug-in cables move a setting for all voices at once. Audio Units that only mix, pan or convert are not listed. VST2 is not supported, and neither are Audio Units that can only load in the background.
- [Tunings](#tuning) reach plug-ins on macOS only. The connection was tested with a program that listens as a plug-in does, and not yet with a plug-in of another maker. Plug-ins that macOS runs in a process of its own find the library only where it is installed. Songs with a tuning need project format 31, and songs with a stereo sample format 30.
- [Pure Data](#pure-data) patches cannot load externals. The patch editor cannot draw into arrays, or change colors and fonts. They run inside Symbiosis and not in a process of their own. The app for Mac and the player for Linux have Pd, while the tablet, Windows and the plug-ins do not. A song keeps its patches there, but they do not play. Songs with a patch need project format 29. DAWproject files leave patches out.
- The song follows MIDI Clock, [SynQ](#synq) or [another Symbiosis](#nearby). [MIDI time code](#midi-time-code) goes both ways; machine control is still missing.
- Audio interfaces were tried with the outputs built into a Mac and with ones made by software, not yet with a large one. Symbiosis does not reach the preamps, the phantom power or the mixer inside an interface. [CV input, output and automatic oscillator tuning](CV.md) have been tested with a simulated interface and oscillator. Physical levels, channel routing and tuning still need a hardware trial.
- An export does not hear audio inputs or instruments outside of the computer. Only **Live** records inputs, and a track that you add while it records is only heard in the master.
- Watershed was measured with electronic pieces that were made with Symbiosis, and not yet with recordings of singers and bands. A long, deep kick partly ends up in the bass. [The report](STEM_SEPARATION.md) has the numbers. It takes one clip apart at a time.
- Starling was measured with made-up pieces for the sampled instruments that come with macOS, where the right notes are known, and not with recordings of people. With instruments that it was not tuned on, the balance of missed and wrong notes (F1, 100 is perfect) was 87 for melodies, 74 for chords and 88 for beats, and 82 for melodies while playing. For chords, one of its settings was chosen with a look at these instruments too. It has trouble with ringing instruments such as a marimba under **MELODY** (take **CHORDS**), with chords that swell slowly, with voices that slide into each note, and with a hat that is hidden under a kick. In a trial with synthesized music that was taken apart, **BASS** found 96 of 100 notes. **DRUMS** found nearly every hit but also heard a hat on every snare. **CHORDS** found every piano note, and about one in seven of what it heard was extra. While playing, every hat is a closed one.
- A Protein has up to 8 knobs, 120 lines and one output. It works on sound and control signals, and cannot make notes, load samples or draw a panel of its own. It is translated into steps that run in blocks and not into machine code, so it takes more of the processor than the same thing built in. The lab shows how much.
- MIDI tracks cannot choose where they send their notes. Every device with **NOTES** gets all of them.
- [MPE](#mpe-and-per-note-expression) needs a compatible receiver. Instruments that only read channel-wide controls still bend their voices together.
- Conflux X01, Glowworm and Lodestone are built from the equations of such circuits and not measured from one device, so none of them is a copy of a certain console, preamp or tape machine. A console has 48 channels, and further tracks share the last one.
- Effects work on all voices together, not on each alone.
- Zones have no soft edges: a key is either in a zone or not.
- The effects in the mixer begin after the last place where sounds meet, or after another kind of module.
- A drum synth that sounds takes 0.1 to 3 percent of a processor core on an M3 Pro, and an instrument with eight notes 1 to 10 percent. Coral Reef takes under 1 percent for 61 keys.
- A table of your own is made when the file is loaded. It cannot be drawn or changed harmonic by harmonic. The Ion 02 osc has one wave and one envelope for all ten operators.
- Fold X15’s **Parallel** mode uses published resistor values for five parallel folding cells. The remaining folding modes, Lumen E19, Foothills and Dandelion use behavioral models. Hardware measurements remain open.
- Vintage D02, Passive E12 and Driftwood are built from the equations of such parts and from published figures, not measured from a compressor, an equalizer or an instrument. The modules for clocks, steps and voltages know nothing smaller than one frame, and a cable that leads back to an earlier module is one frame late.
- The steps of Steps M07, Orb Weaver and [DICE](#dice) are drawn with the mouse. Clips, MIDI devices and the keys cannot move them.
- Ricochet draws on the bouncing delay idea in [Bram’s Bouncy](https://github.com/bdejong/smartelectronix). Flecks draws on the pulses and microsplices in [DISC_X](https://github.com/deastrobooking/DISC_X). Both use native Zig processing. Flecks can play eight cuts at once. If all eight are busy, a strike can still update Position while the cuts finish.
- DICE was checked with tests and has not been judged by ear. It cannot be played from a keyboard, its shortest repeat is 1/64, and it keeps a slice of at most four seconds.
- Bowed strings of Driftwood have twelve tones and one bow, so they sound more like a simple string than a violin. Gossamer comes closer.
- Gossamer, Bulrush, Membrane P2, Cymbal Gong P1 and Shaker P1 follow published models of such instruments, with values that were chosen and not measured from one. Bulrush has no finger holes: every note is a whole pipe of another length. Blown very hard, some notes on a cone jump an octave up. The lowest bowed strings can do so too. A Gossamer moves in one direction only, and cannot be touched along its length.
- The [old equalizers](#old-equalizers) run at the rate of the session, so a hard drive on bright sounds folds back some overtones. In the channel, the lowest and highest places of some switches are out of reach of the knobs. Songs with one of them, or with a captured mix, need this version.
- The [voice effects](#voices) were measured with made-up vowels and a computer voice, and nobody has judged them by ear yet. Philomel P11 and Chorale P12 leave chords and very rough voices as they are, where they find no single pitch. Utterance P14 rounds its numbers by tables of our own, and its table of speech sounds is made from vowel figures and guesses, not from any toy. The vowels of Howler P10 are averages of men from a study of 1952. Its horns, tubes and microphones, the banks of Magpie and the machines of Foghorn have values that were chosen and not measured from devices.
- Opal, Ruby, Garnet, Sapphire and Amethyst follow published methods, with values that were chosen by calculation and tests. Garnet works on both sides together and finds its waves in their sum. Sapphire uses the same ball-shaped head for everybody.
- Dual Comp D03 and 5-Band D04 use the same five cells as Vintage D02. Ducker D07 starts with a beat, a sound or a gate, and not with a note of a clip by itself. Its curve is drawn with the mouse, and clips cannot move it.
- Chameleon, Dragonfly, Beehive, Centipede, Switchback, Crossroads, Cube E16, Bands E17, Bit Logic X11, Scramble T08, Scorpion, Burst C01, Walker C02, Quad LFO C03 and Tied VCF F05 follow the ideas of modules in modular systems. None of them is a copy of one, and nothing was measured from hardware. The levels of Bands E17, the cells of Beehive and the notes of Walker C02 are drawn with the mouse, and clips cannot move them.

## Device catalog

One line for each device and ready-made patch, grouped by what it does, with its main settings. The [device reference](DEVICE_REFERENCE.md) is written from the code and has every jack, setting and range; where the two differ, it is right.

### Catalog: Sequencing and MIDI devices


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
| Hardware Synth, Synth outside | Sends the track’s notes to an external synth on a chosen MIDI channel and returns its audio. | CHANNEL (1 to 16, MPE), RETURN, BANK, PROGRAM |
| Plugin | Hosts an outside plug-in as a device, with its own knobs, mix, level and control signal jacks. | MIX, LEVEL, KNOB 1 to 32, CV 1 to 8 AMT |

### Catalog: Oscillators and sound sources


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
| Grain 24 (Granular synth) | Note-driven granular synth with built-in sources, tempo fit, ratchets, gate VCA and reverb. | SOURCE (7), SIZE, Freeze, Stretch, Rhythm loop |
| Opal 22 (Scanned) | Physical scan of a vibrating body: a path moves across a string, ring or sheet. | BODY, PATH, BEGIN, PACE HZ |
| Ruby 23 (Stochastic) | Random-walk wave that draws a new shape each cycle from a chosen probability curve. | POINTS, CHANCE, WILD, ROOM |
| Tumbleweed 27 (Chaos) | Chaotic oscillator that wanders between ribbon or spring behaviours. | BODY (Ribbon / Spring), CHAOS, LOCK, EDGE |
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
| Vesta1 Drift (Fat transistor core) | Transistor VCO with a thick saw and sync modes, with PWM and age drift. | WAVE, ROUND, PWM AMT, SYNC |
| Vesta1 VCO (Pure discrete core) | Discrete-transistor VCO that mixes sine, triangle, saw and pulse, with start and age. | SINE, TRIANGLE, SAW, PULSE |
| Castor 43 VCO (Bright ramp core) | VCO with saw, pulse, triangle and sub levels. | SAW, PULSE, SUB TYPE, SYNC |
| Pollux 44 VCO (Raw saw core) | VCO with saw, pulse and triangle outputs and linear FM. | WIDTH, PWM AMT, LIN AMT, SYNC |
| Mira 45 VCO (Gliding transistors) | Transistor VCO with a shape control, sub oscillator and four outputs. | SHAPE, SHAPE AMT, SUB, SYNC |
| Pluto1 DCO (Steady clocked DCO) | Clocked digitally controlled oscillator with range select and a noise source. | RANGE (16', 8', 4'), SAW, PULSE, SUB |
| Pluto1 Acid (Rubbery transistors) | Simple transistor VCO with saw and square outputs and age drift. | WAVE (Saw / Square), FM AMT, AGE |
| Rhea 48 VCO (Gritty transistors) | Gritty transistor VCO with saw, pulse and triangle, curve and age. | SAW, PULSE, TRIANGLE, CURVE |
| Nix 49 (Glassy voice IC) | Glassy oscillator with its own built-in filter, cutoff and resonance. | WAVE, CUTOFF, RESO, OSC FM |

#### Shapers, gates, noise and CV sources

| Device | What it does | Key controls |
|---|---|---|
| Fold X15 (Wave folder) | Folds an incoming waveform back on itself to add harmonics, with four folding models. | MODEL (Parallel, Cascade, Triangle, Sine), FOLD, SYMMETRY, TONE HZ |
| Lumen E19 (Low-pass gate) | Low-pass gate that closes a filter and amplifier together when struck, with decay. | MODE (Both, Filter, Amp), OPEN, STRIKE, DECAY MS |
| Ring mod | Multiplies two audio inputs together to make sum and difference tones. | X, Y, DRIVE DB, LEAK |
| Noise + S&H | White and pink noise, plus a sample-and-hold that freezes noise on each clock. | RATE HZ, SLEW, Clock input |
| Foothills (Slope generator) | Control-voltage ramp generator with rise and fall times, for envelopes and sweeps (not audio). | MODE (Trigger, Cycle, Hold, Slew), RISE MS, FALL MS, CURVE |
| Dandelion (Random voltages) | Control-voltage random source with stepped, smooth and walking outputs (not audio). | SYNC, SCALE, SPREAD, CHANGE |

### Catalog: Filters, envelopes and amplifiers


#### Filters

| Device | What it does | Key controls |
| --- | --- | --- |
| Flux F01 | Multimode filter with about thirty circuit models, from plain low-pass to ladder, comb and formant. | MODEL, CUTOFF, RESO, MORPH |
| Flux F02 | Hybrid filter running many classic circuits, with low, band and high outputs mixed in any combination. | MODEL, MODE, CUTOFF, RESO |
| Vesta1 Ladder | Fat transistor ladder filter with 6, 12, 18 or 24 dB slopes and a bass control. | MODE, CUTOFF, RESO, DRIVE DB |
| Vesta1 VCF | Deep dual-ladder filter in low, high, band or reject modes, with a width control that spreads the two ladders. | MODE, CUTOFF, RESO, WIDTH |
| Pollux F44 | Open-sounding filter with low-pass slopes from 6 to 24 dB, a band mode and a high-pass mode. | MODE, CUTOFF, RESO, KEY |
| Castor F43 | Smooth multimode filter with low-pass slopes from 6 to 24 dB, a band mode and a high-pass mode. | MODE, CUTOFF, RESO, DRIVE DB |
| Mira F45 | Airy state-variable filter giving low, band and high outputs together, with a morph control. | MORPH, BAND, CUTOFF, RESO |
| Mira F49 | Filter with fifteen modes that move the resonance pole, including notch and phase blends. | MODE, CUTOFF, RESO, BASS |
| Pluto1 OTA | Four-stage OTA filter in low-pass, band or high-pass mode with smooth resonance. | MODE, CUTOFF, RESO, KEY |
| Pluto1 Diode | Squelchy diode-ladder filter, good for acid bass and snappy sweeps. | CUTOFF, RESO, DRIVE DB, CV AMT |
| Rhea F48 | Resonant filter, low-pass or high-pass, with a diode or OTA circuit choice. | MODE, CIRCUIT, CUTOFF, RESO |
| Zorya F51 | Slew-limited filter in low-pass, band, high-pass or low-plus-high mode. | MODE, CUTOFF, RESO, DRIVE DB |
| Mimosa F52 | Inverter filter in four modes, with an edgy, gritty tone. | MODE, CUTOFF, RESO, DRIVE DB |
| Nunki F53 | Vocal diode-bridge filter that gives voice-like vowel sweeps. | MODE, CUTOFF, RESO, KEY |
| Icicle F55 | Experimental filter with Lattice, Orbit and Growl models and a depth control. | MODEL, CUTOFF, DEPTH, RESO |
| Resin F56 | Filter with coil and bell models that gives metallic, ringing resonance. | MODEL, CUTOFF, RESO, TAP |
| Mangrove F57 | Variable-Q filter with low, band, high and notch outputs at the same time. | CUTOFF, RESO, HOLD GAIN, DRIVE |
| Toad F58 | Resonant gate that opens and rings when struck, for plucky, percussive sounds. | BASE HZ, OPEN, STRIKE, RESO |
| Walrus F59 | Studio filter, one or a pair of filters in a row or side by side, with low, band, high or notch. | MODEL, MODE, CUTOFF, RESO |
| Shale F60 | Early-style filter, ladder or diode with a band-pass blend. | MODEL, MODE, CUTOFF, BAND MIX |
| Lamprey F61 | Diode-ladder filter with drive and a lean control that tilts the tone. | CUTOFF, RESO, DRIVE, LEAN |
| Dragonfly F04 | Six-way filter giving low, soft, band, high, notch and main outputs together. | CUTOFF, RESO, BLEND, SPREAD |
| Tied VCF F05 | Two filters tied together in a row, beside each other, or as a difference. | TIED, APART, CUTOFF, CROSS |
| Moon Tide E14 | Moving filter whose cutoff follows an envelope and an LFO, with a side input. | MODE, CUTOFF, ENV AMT, LFO HZ |
| Causeway E15 | Bank of fourteen fixed-frequency bands that can step through patterns like up, down or rain. | PATTERN, STEP, SHIFT, COILS |
| Cube E16 | Filter cube with six vowel and resonance characters, morphed by X, Y and Z. | CUBE, X, Y, MOVE |
| Bands E17 | Bank of tuned bands set to a scale or chord that can ring, shift and trade places. | TUNED, ROOT, MOVE, TRADE |

#### Envelopes

| Device | What it does | Key controls |
| --- | --- | --- |
| ADSR | Classic attack, decay, sustain and release envelope triggered by a gate. | ATTACK, DECAY, SUSTAIN, RELEASE |
| Pluto1 ADSR | Simple RC-style envelope with an inverse output and velocity control. | ATTACK, DECAY, SUSTAIN, VELO |
| Castor A43 | Fast envelope with time and key-tracking controls. | ATTACK, DECAY, TIME AMT, KEY |
| Vesta1 Env | Soft envelope with delay and hold stages that can loop while held or always. | DELAY, HOLD, LOOP, DECAY |
| Swoop A50 | Dip envelope that falls to a set level, then rises to a peak before decaying. | DIP, PEAK, ATTACK, DECAY |
| Butte | Contour generator that runs one shape once or repeats it in a round loop from a trigger. | MODE, ATTACK MS, DECAY MS, RANGE |
| Geyser | Cycling attack-release envelope that runs while gated, once, or in a repeating cycle. | MODE, ATTACK, RELEASE, CURVE |
| Phase A45 | Turns an envelope and a second oscillator into pitch, width and filter modulation. | ENV, OSC B, FREQ, FILTER |

#### Amplifiers and mixers

| Device | What it does | Key controls |
| --- | --- | --- |
| Pluto1 Amp | Punchy amplifier stage with drive and velocity response. | LEVEL, CV AMT, VELO, DRIVE DB |
| Castor A44 | Clean amplifier with linear or decibel response and pan. | LEVEL, LAW, PAN, CV AMT |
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
| [Compass D16](EffectPanels.md#utility) | Gain, width and pan for one signal, with a gain CV input. | GAIN DB, WIDTH, PAN |
| Channel | Mixer strip with level, pan, mute, solo, 16 sends, EQ and a preamp. | LEVEL, PAN, PREAMP, EQ MODEL |
| Output | Final output stage with level, four VCA trims and a master gain. | LEVEL, VCA 1 to 4 DB, MASTER DB |
| Audio in | Brings interface inputs into a track, from a chosen group of channels. | GAIN DB, CHANNELS |
| Audio out | Sends a track to a chosen pair or group of interface outputs. | OUTPUT, GAIN DB |

### Catalog: Motion, chaos and logic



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
| Quad LFO C03 | Four legs that step around a cycle at different phases, with optional lean and speed differences. | RATE HZ, APART, LEAN, WAVE |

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
| Walker C02 | Wandering melody: a clock-driven random walk through scale notes with phrases and rests. | RULE, LEAP, PHRASE, SCALE |
| Burst C01 | Fires a burst of evenly spaced hits on each trigger, with fade, hurry and scatter. | HITS, GAP MS, FADE, MODE |
| Switchback | Six-stage envelope where each stage has its own level, time and curve; loops are optional. | STAGES, LEVEL 1-6, MS 1-6, LOOP |
| Multiply C07 | Clock follower that doubles, halves or delays incoming clock pulses by a set ratio. | TIMES, LATER %, WIDTH % |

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
| Coin Gate C05 | Coin toss: each gate sends to heads or tails by chance, or takes turns. | CHANCE, MODE, OUT |
| Recorder C06 | Records incoming CV for a set number of beats, then plays it back at any speed. | BEATS, SPEED %, RECORD |

#### Scope and helpers

| Device | What it does | Key controls |
| --- | --- | --- |
| Scope C04 | Oscilloscope: shows two audio signals against time, triggered on rising edges or free-running. | TIME MS, LEVEL, RANGE, TRIGGER |
| Audio Analysis | Reads audio and outputs level, transient, low and high band CVs to drive other devices. | ATTACK MS, FALL MS, THRESH |

#### Control and hardware

| Device | What it does | Key controls |
| --- | --- | --- |
| Macros | Eight knobs, each sending a value to several destinations through its own amount, for one-hand control. | MACRO 1-8, CV 1-8 AMT |
| State Grid | Four-corner morph: one point on a grid blends CV between corners A, B, C and D. | X, Y, A/B/C/D corner positions |
| CV In | Brings hardware CV and gate from the audio interface into the rack, with scaling and range. | INPUT, FULL V, GATE V, ROOT |
| CV Out | Sends pitch, gate, mod or clock out through an interface output, on a chosen bus. | BUS, MODE, VOICE, LEVEL V |
| Protein modulator | Build-it-yourself modulator with eight knobs; its behaviour is set by the protein you build. | KNOB 1-8, Gate, Pitch |

### Catalog: Drums


Every drum device in Symbiosis. Most take notes, a gate and velocity, and send audio to **Out**. The drum modules that begin with a hit also take **Pitch**. Settings named in capitals are the knobs in the app.

#### Hybrid, transistor, valve and electronic voices

[Kit maps and module source](../Instruments/Drums/README.md#studio-94) · [Controls for every voice](DEVICE_REFERENCE.md#drum-synths)

| Family | Modules | Try |
| --- | --- | --- |
| Hybrid | Kick, snare, tom, clap, hat and ride | **BITS** and **WASH** split the metallic attack from its tail |
| Pocket | Kick, snare, low and high tom, hat, open hat and cymbal | **SNAP** shapes the trigger |
| Box | Kick, snare, rim, two congas, two hats, cymbal, tambourine, maraca and metal | Adjust **SHIMMER** |
| Valve | Kick, tom, temple, wood, clave, triangle, maraca, brush and cymbal | Choose **WIPER → Roll** to strike four times |
| Mod Perc | Ladder and ring modes | Sweep **RATIO** in Ring mode |
| [Foundry](Foundry.md) | Fons Kick, Resin Snare, Shale Clap, Pales Hat, Driftwood Cymbal and Lyrebird Tom | Adjust **LADDER** for kick grit and **SCATTER** for clap spacing |
| Array | Partial Drum, Stack FM, Binary Hat, Morph Drum, Shell Lab, Wire Snare, Strike Kick and Hybrid Drum | Choose **ADVANCE → Rotate** in Hybrid Drum to hear all thirteen engines |

#### Circuit, optical and macro percussion

| Device | What it does | Key controls |
| --- | --- | --- |
| Analog Kick X2 | A momentary tuning switch adds a knock to a resonant bass drum. | SWEEP, SWITCH MS, KNOCK, LOSS |
| Analog Snare X2 | Two resonances with a separate wire envelope. | UPPER HZ, SNAP, WIRE MS |
| Analog Clap X2 | Up to eight separate bursts or a maraca. | SOUND, BURSTS, SPACE MS, ROOM |
| Analog Metal X1 | Closed and open hats, crash and bell. | SOUND, SPREAD, SHINE, GRIT |
| Analog Toms X1 | Three toms, three congas, rim and clave. | SOUND, BEND, STICK, SHELL |
| Optical Perc E1 | Sixteen optical rings pair harmonics with pulse counts. | RINGS, CYCLE HZ, TURNS, BLUR |
| Macro Kick E1 | Struck macro oscillator with a pitch transient. | DROP, SWEEP, DRIVE |
| Macro Snare E1 | Mix two skins and filtered wire noise. | RATIO, WIRES, RATTLE |
| Macro Hat E1 | Balance pulse oscillators and noise. | METALS, BRIGHT, NOISE |
| Modal Bell P1 | Move from a bar to a struck plate. | PLACE, BRIGHT, SHAPE |

#### Synthesised kicks, snares and hats

| Device | What it does | Key controls |
| --- | --- | --- |
| LPG Kick X1 | Kick built on a low-pass gate, with a choice of four models. | MODEL, TUNE, DROP, SUB |
| Skin Snare P1 | Snare with four models, from dry to bloom to snap. | MODEL, TUNE, TENSION, WIRES |
| Analog Snare X3 | Snare with four models, from dry and snappy to dusty. | MODEL, TUNE, WIRE, NOISE |
| Analog Hat X2 | Closed and open hi-hat in seven flavours. | MODEL, OPEN DEC, CLOSED D, METALLIC |
| Analog Kick X1 | Compact analog-style kick with pitch and decay. | PITCH HZ, DECAY MS, BEND, BEATER |
| Analog Snare X1 | Compact analog-style snare with a resonant body and noise. | PITCH HZ, DECAY MS, SNAP, TONE |
| Analog Hat X1 | Compact metallic hi-hat; short decay for closed, long for open. | PITCH HZ, DECAY MS, METAL |
| FM Kick E1 | Kick with a tuned FM body and oversampled FM. | ROOT, OCTAVE, FM MS, BEND |
| FM Snare E1 | Snare with a tuned FM body and a wire layer. | ROOT, OCTAVE, FM, WIRES |
| Kick Trio X1 | Three kick circuits: a struck network, a bent triangle and a tight sweep. | CORE, PITCH HZ, SWEEP, HOLD MS |

#### Clap, FM and chip drums

| Device | What it does | Key controls |
| --- | --- | --- |
| Analog Clap X1 | Clap made of up to twelve layered bursts, with optional room. | MODEL, LAYERS, SPREAD, SIZE |
| Chip Drum E1 | Chip-style drums with kick, snare, tom, hat, clap and zap voices. | MODEL, VOICE, SWEEP, BITS |
| FM Drum E2 | Four-operator FM drums: kick, snare, tom, hat, clap and FX voices. | MODEL, VOICE, FM, FEEDBACK |
| Arcade FX E1 | Arcade effects: lasers, blasts, coins and shards. | MODEL, TUNE, SWEEP, MOTION |
| Chip FM E3 | Chip FM drums from four operators in whole-number steps, with eight sounds. | SOUND, PITCH, WAVE, OUTPUT |
| Chip Metal E1 | Chip-style cymbals made from the phase bits of such a chip. | SOUND, PITCH HZ, SPREAD, NOISE |
| Fold FM E1 | Folded FM drum built from two sines that pass through zero. | WAY, PITCH HZ, INDEX, FOLD |

#### Sound-effect and impact drums

| Device | What it does | Key controls |
| --- | --- | --- |
| Impact E1 | Impact drum with energy, a jet burst and a resonant body. | ENERGY, JET, BODY, RATIO |
| Impact E2 | Impact drum built from a particle model, with four models from stable to singularity. | MODEL, MASS, HORIZON, IMPACT |
| Animal FX E1 | Animal voices: bird syrinx, insect, mammal larynx and reptile hiss. | FAMILY, SPECIES, GESTURE, CHAOS |
| Additive E1 | Up to eight falling tones added together; kicks, toms, cowbells and hats. | TONES OF, WAVE, TONES, FOLD |
| Disco Tom X2 | Disco tom whose slow oscillator sweeps from 0.1 Hz to 2 kHz. | WAVE, SWEEP, LFO HZ, RING |
| Noise Drum X1 | Windy tone where noise moves the frequency through zero. | WIND, WIND HZ, SWEEP, NOISE |
| Tube Drum X1 | Starved tube drum whose voltage sags on loud hits and recovers. | STARVE, SAG, BACK MS, CHAOS |
| Resonant X1 | Howling drum whose too-slow filter tears on loud hits. | HOWL, CUTOFF, F SWEEP, NOISE |
| Sweep Tom X1 | Swept tom with a four-pole filter that closes with the hit. | SWEEP, FALL MS, CUTOFF, F SWEEP |
| Metal Fold X2 | Six oscillators added together and folded, with a stick of noise. | SPREAD, SHAPE, FOLD, ATTACK |
| Bell Rim X1 | Bell, rim shot or two-tone snare, chosen by SOUND. | SOUND, PITCH, SPREAD, SNAP |
| Water P1 | Water sounds, or kick, snare, hat, rock, wave and hand slap. | VOICE, SIZE, WAVE, CAVITATE |
| Stone P1 | Struck stone in granite, slate, quartz or obsidian, or morphed between them. | STONE, MORPH, HARDNESS, STRIKE |

#### Acoustic and physical drums

| Device | What it does | Key controls |
| --- | --- | --- |
| Membrane P2 | Round drum skin with hard hits that begin higher; can be made into a snare. | PITCH HZ, BEND, KETTLE, WIRES |
| Skin Drum P1 | Modelled tom, snare or bass drum with stick and strike position. | SHELL, PITCH HZ, STICK, POSITION |
| String Drum P3 | Stiff looped skin whose overtones spread as on a stiff bar. | TENSION, STRETCH, DAMP, PLACE |
| Drum Bank E1 | Twenty-eight drums in one, chosen with MODEL: struck objects, a string, a bongo and classic analog kits. | MODEL, OBJECT, MATERIAL, STRIKER |
| Cymbal Gong P1 | Thin metal with 64 tones for cymbals and gongs. | METAL, WASH, GLIDE, SIZZLE |
| Shaker P1 | Shakers, bells and beads in a gourd, chosen with THING. | THING, BEADS, MOVE MS, BACK |

#### Drum machines and the pad rack

| Device | What it does | Key controls |
| --- | --- | --- |
| Drum Station | 128 pads in eight banks with individual effects, level, pan, choke, mute and solo. | LEVEL, PAN, CHOKE, ATTACK and SUSTAIN |
| Wolf 16 | Sampler for drum pads with your own samples, eight original sounds and fifteen Grain drums. | SOUND, START and END, MODEL, LOOP |
| Millipede | Drum sequencer: eight rows of sixteen steps and four patterns, with a clock input. | SYNC, RATE HZ, CHAIN, SWING |
| Barnyard | Premade drum machine: Millipede with eight drums and a mixer on one panel. | Out, steps, SWING |

### Catalog: Dynamics, EQ and console


#### Equalizers

| Device | What it does | Key controls |
| --- | --- | --- |
| Peaks E08 (8-band EQ) | Eight fully parametric bands, each with its own filter type, frequency, gain and Q. | TYPE 1 to 8, FREQ, GAIN, Q, MODEL |
| Rivers E03 (3-band EQ) | Simple low, mid and high control with two switchable cut filters and adjustable crossover points. | LOW, MID, HIGH, LOW HZ, HIGH HZ, CUT LOW/MID/HIGH |
| Passive E12 (passive EQ) | Passive-style EQ with a low lift and cut, a mid bell, and high lift and top cut. | LOW HZ, LOW LIFT, MID HZ, MID DB, HI LIFT, TOP CUT |

Peaks and Rivers both take a **Desk EQ** model in MODEL (Oak 73 to Clay M5, described in the README above), with AMP and DRIVE DB for the colour. The models are not described again here.

#### Compressors

| Device | What it does | Key controls |
| --- | --- | --- |
| [Boa D01](EffectPanels.md#compressor) (compressor) | General-purpose compressor with peak or RMS detection, makeup gain and a choice of what the gain does. | THRESH, RATIO, ATTACK, RELEASE, DETECT, DOES |
| [Vintage D02](EffectPanels.md#vintage_comp) (vintage compressor) | Vintage-style compressor with five circuit types, a colour control and a key filter. | CELL, THRESH, RATIO, COLOR, MAKEUP |
| [Dual Comp D03](EffectPanels.md#dual_compressor) (two compressors) | Two compressors in one device, chained, side by side or stacked, each with its own circuit and detector. | ROUTE, CELL A/B, THRESH A/B, RATIO A/B, DRY |
| [5-Band D04](EffectPanels.md#five_band_comp) (5-band compressor) | Splits the sound into five bands and compresses each one with its own threshold, ratio and circuit. | EDGE 1 to 4, THRESH 1 to 5, RATIO 1 to 5, HEAR |
| [Spectral D05](EffectPanels.md#spectral_comp) (spectral compressor) | Compresses each frequency region to match a target spectral balance, with the option of learning from a side input. | MODE, AMOUNT, TILT, RATIO, LEARN S |
| [Pebble D06](EffectPanels.md#river_stone) (peak smoother) | Tames resonant peaks in the spectrum, or ducks the sound where a side input is loud. | MODE, DEPTH, FROM HZ, TO HZ, HEAR |
| [Ducker D07](EffectPanels.md#drawn_ducker) (drawn ducking) | Ducks the sound on a rhythm you draw or set, from the beat, side hits or a gate. | START, EVERY, LASTS, DEPTH DB, MIX |
| [Chimera D12](EffectPanels.md#multiband) (3-band compressor) | Three-band compressor with crossover frequencies, downward and upward thresholds for each band, and overall press and lift. | AMOUNT, LOW HZ, HIGH HZ, PRESS, LIFT |
| [Stampede D13](EffectPanels.md#drum_bus) (drum punch) | Adds punch, crunch and low boom to drums, with a drive stage and an optional squeeze. | DRIVE, TYPE, TRANSIENT, BOOM, BOOM HZ |
| [Finch D10](EffectPanels.md#microdynamics) (microdynamics) | Shapes attack and sustain of the sound, adjusting the transients up or down without a threshold. | ATTACK, SUSTAIN, BASS, MID, HIGH |

#### Star compressors (X_01 to X_14)

These fourteen compressors share one set of controls: THRESH, RATIO, ATTACK, RELEASE, COLOR, CIRCUIT, IRON, KEY CUT, LINK, MAKEUP, GAIN DB, CV AMT and MIX. Each one has its own circuit family and its own extra control.

| Device | What it does | Key controls |
| --- | --- | --- |
| [X_01 Procyon](EffectPanels.md#procyon) (many-curve VCA) | VCA compressor with a menu of ratio curves from 1:1 to 20:1 and a harmonic colour choice. | CURVE, HARM, KEY BAND, CIRCUIT |
| [X_02 Sirius](EffectPanels.md#sirius) (feedback FET) | Fast feedback FET compressor with a button count that sets its ratio, for punchy squash. | BUTTONS, INPUT DB, ATTACK, RELEASE |
| [X_03 Polaris](EffectPanels.md#polaris) (bus glue VCA) | VCA bus compressor with set ratios and attack steps, and auto release for glueing a mix. | RATIO, ATTACK, RELEASE, KEY CUT |
| [X_04 Regulus](EffectPanels.md#regulus) (tilted-key VCA) | VCA compressor whose detector favours low or high frequencies, with a choice of knee softness. | KEY TILT, KNEE, LISTENS, RATIO |
| [X_05 Scorpius](EffectPanels.md#scorpius) (optical tube) | Optical-style levelling compressor that can switch to limiting, with a slow, programme-dependent release. | REDUCE, MODE, RELEASE, KEY TOP |
| [X_06 Altair](EffectPanels.md#altair) (RMS VCA) | VCA compressor that listens to average level (RMS) rather than peaks, with a hard or wide knee. | THRESH, RATIO, KNEE, ATTACK |
| [X_07 Spica](EffectPanels.md#spica) (lookahead clean) | Clean compressor that looks ahead before it reacts, so transients are not missed. | LOOK MS, HOLD MS, KNEE DB, RANGE DB |
| [X_08 Algol](EffectPanels.md#algol) (variable tube) | Variable-mu tube compressor with a choice of tube character and optional fixed time settings. | TUBE, TIMES, UNEVEN, RATIO |
| [X_09 Capella](EffectPanels.md#capella) (diode bridge) | Diode-bridge compressor with auto release, for a dense and gritty squeeze. | AUTO, RATIO, ATTACK, RELEASE |
| [X_10 Canopus](EffectPanels.md#canopus) (power tube sag) | Power-tube compressor where the output sags under load, softening the attack. | SAG, AUTO, RATIO, ATTACK |
| [X_11 Deneb](EffectPanels.md#deneb) (germanium) | Germanium-style compressor with a warm, rounded colour. | COLOR, RATIO, ATTACK, RELEASE |
| [X_12 Arcturus](EffectPanels.md#arcturus) (zener limiter) | Zener-style limiter that can compress or limit, driven by an input gain stage. | INPUT DB, MODE, ATTACK, RELEASE |
| [X_13 Perseids](EffectPanels.md#perseids) (drum compressor) | Drum compressor with harness presets (kick, snare, toms, hats, room and more) and a model pick from the star set. | HARNESS, MODEL, SQUEEZE, PUNCH, BODY |
| [X_14 Almanac](EffectPanels.md#almanac) (instrument compressor) | Instrument compressor with harness presets for voice, bass, guitars, keys, brass, strings and whole mixes. | HARNESS, MODEL, SQUEEZE, PUNCH, TIGHT |

#### Gates, limiters and clippers

| Device | What it does | Key controls |
| --- | --- | --- |
| [Airlock D08](EffectPanels.md#gate) (gate) | Mutes the sound below a threshold, with hold and release so the gate does not chatter. | THRESH, HOLD, RELEASE, FLOOR, FLIP |
| [Firmament D09](EffectPanels.md#limiter) (limiter) | Brick-wall limiter that stops peaks at a ceiling, with look-ahead and inter-sample peak detection. | CEILING, GAIN DB, RELEASE, LOOK, PEAKS |
| [Timber D11](EffectPanels.md#clipper) (clipper) | Clips the peaks off the sound with a soft or hard shape, keeping the bass from being clipped. | DRIVE DB, CEILING, SOFT, FROM HZ |

#### Metering and bass management

| Device | What it does | Key controls |
| --- | --- | --- |
| [Tidemark D14](EffectPanels.md#loudness) (loudness meter) | Measures loudness against a target, either from the start of playback or continuously. | TARGET, MEASURE |
| [Hush D18](EffectPanels.md#denoiser) (noise reduction) | Learns the steady noise by itself and takes it down. | CUT DB, SENSE DB, WHAT, HOLD |
| Bedrock E18 (bass management) | Splits the low end: makes the bass mono, adds harmonics and sub, and can rotate the phase. | MONO HZ, CUT HZ, HARMONIC, SUB, ROTATE |

#### Consoles and channel

| Device | What it does | Key controls |
| --- | --- | --- |
| [Conflux X01](EffectPanels.md#console) (console) | Console emulation with five desk types that adds drive, spread, bleed and sag to the sound. | CONSOLE, DRIVE DB, SPREAD, BLEED, SAG, IRON |
| Channel | The strip for each track: level, pan, mute and solo, trim, polarity and 16 sends. | LEVEL, PAN, TRIM DB, POLARITY, SEND A to P |
| Output | The output stage with four VCA groups and a master level for the mix. | LEVEL, VCA 1 to 4 DB, MASTER DB |
| Mix | Sums three inputs and a return into one output, with a level for each. | A, B, C, RETURN |
| [Conflux X01](EffectPanels.md#console) (console role) | Sums up to eight inputs into one output, so a group of voices works as one. | Inputs 1 to 8, Out |
| [Compass D16](EffectPanels.md#utility) (level and width) | Sets gain, pan, stereo width and mono bass, and can swap or invert channels. | GAIN DB, WIDTH, PAN, BASS MONO, BASS HZ |

### Catalog: Drive, tape and colour


#### Drive and fuzz

| Device | What it does | Key controls |
| --- | --- | --- |
| Dragon X05 (Rust Dragon) | Overdrive, distortion or fuzz, with bass, mid and treble tone controls and a sub option. | TYPE, GAIN, MID HZ, SUB |
| Wildfire X09 (3-band drive) | Drives low, middle and high bands separately, each with its own shape and level. | SHAPE, LOW DB / MID DB / HIGH DB, SIDES, FOLLOW |

#### Pedals and amplifiers

| Device | What it does | Key controls |
| --- | --- | --- |
| Pedals X06 (circuit pedals) | Six pedal circuits, from mid drive and hard clipping to germanium and wall-style distortion. | CIRCUIT, GAIN, TONE, PICKUP |
| Tube Amp X07 (amplifier) | One guitar amplifier in six models, with a full tone stack, presence, depth and sag. | MODEL, GAIN, MASTER, SAG |
| Cabinet X08 (Mic Cabinet, speaker cabinet) | Puts a speaker cabinet and microphone in front of any sound, with room and distance. | CAB, MIC, DIST CM, ROOM |
| Buttes X18 (Twin Buttes, two guitar amps) | Runs two guitar heads side by side, mono, stereo or left and right, split by a crossover. | MODE, SPLIT HZ, AMP A / AMP B, BLEND |
| Whales X19 (Two Whales, two bass amps) | Runs two bass heads side by side, mono, stereo or left and right, split by a crossover. | MODE, SPLIT HZ, AMP A / AMP B, BLEND |

#### Tape, preamp and saturation

| Device | What it does | Key controls |
| --- | --- | --- |
| [Glowworm X02](EffectPanels.md#preamp) (preamp) | Colours a sound with one of 13 preamp circuits, including iron transformers, hum and hiss. | CIRCUIT, DRIVE DB, IRON IN / IRON OUT, BIAS |
| Lodestone X03 (tape machine) | Records to tape at a chosen speed and formulation, adding wow, flutter, bump and age. | SPEED, TAPE, DRIVE DB, WOW / FLUTTER |
| Hearth X04 (saturation) | Adds warm saturation or hard folding, with a colour filter and soft clipping. | CURVE, DRIVE DB, COLOR HZ / COLOR DB, SOFT CLIP |
| Kiln X22 (clean saturator) | Adds saturation beside an untouched sound, with a clean bass and a matched comparison. | DRIVE DB, BIAS, PROTECT, EDGE, LISTEN, MATCH |
| [Color X13](EffectPanels.md#color) (tubes and iron) | Drives a sound through tube, transistor, germanium or hybrid stages, or an isolated transformer. | MODEL, DRIVE DB, CHAR, TONE |
| [Transient D15](EffectPanels.md#transient) (attack shaper) | Makes the attack of a sound louder or softer without changing its level. | AMOUNT, CV AMT |

#### Bit and grain damage

| Device | What it does | Key controls |
| --- | --- | --- |
| Crusher X10 | Lowers the sample rate and bit depth, with optional jitter, u-law and filters. | RATE HZ, BITS, JITTER, U-LAW |
| Bit Logic X11 (bit logic) | Combines the bits of a sound with its side input or noise using logic like XOR, AND and OR. | LOGIC, WITH, CODE, AMOUNT |
| Garnet X20 (wave grinder) | Rearranges the harmonics of a sound in groups, scrambling, muting or reshaping them. | MODE, GROUP, CHANCE, TOP HZ |
| Regolith X12 (noise and grit) | Mixes in noise, wide noise or a sine tone at a set frequency, for grit. | TYPE, FREQ, WIDTH, AMOUNT |

#### Amplifier heads used by Buttes and Whales

Choose a head with **AMP A** or **AMP B** on Buttes X18 (guitar) and Whales X19 (bass).

| Head | Circuit and response | Watts |
| --- | --- | --- |
| Prairie | Small combo with supply sag | 15 |
| Wheatfield | Large combo | 45 |
| Salt Flat | Loud and clean amplifier | 85 |
| Chalk Cliff | Chiming clean amplifier | 30 |
| Slate | Lead amplifier with output-stage drive | 100 |
| Granite | Master-volume amplifier | 100 |
| Lighthouse | Stiff, high-headroom amplifier | 100 |
| Lava Field | High-gain amplifier | 100 |
| Ice Shelf | Transistor amplifier | 90 |
| Old Harbor | Studio bass amplifier | 40 |
| Deep Trench | Stadium bass amplifier | 300 |
| Peat Bog | Bass amplifier | 100 |
| Sequoia | Big iron bass amplifier | 120 |
| Long Canyon | Old transistor bass amplifier | 200 |
| Steel Pier | Modern bass amplifier | 300 |

### Catalog: Modulation, delays and reverbs


Device names are Symbiosis names. Aliases: Mockingbird is Mimic T06; Rattlesnake is Rattle T07.

#### Modulation

| Device | What it does | Key controls |
| --- | --- | --- |
| Flock M01 (chorus) | Thickens a sound with a moving chorus, from plain chorus to ensemble, vibrato and choir. | MODE, RATE HZ, DEPTH, VOICES |
| Binary M02 (BBD chorus) | Warm bucket-brigade chorus with analogue noise and drive, in one of several chip modes. | MODE, RATE HZ, DELAY MS, DRIVE DB |
| Grass M08 (Tall Grass) | Two chorus lines wired together, each with its own model, speed and tempo sync. | MODEL A/B, ROUTING, SPEED A/B, MIX |
| Jetstream M03 (flanger) | Classic flanger with sweeps through zero, barber-pole and several LFO shapes. | MODE, RATE HZ, FEEDBACK, MANUAL MS |
| Twin Jets M09 (dual flanger) | Two vintage flangers in series, parallel or split, with cross-feedback and colour choices. | MODEL A/B, ROUTING, REGEN A/B, CROSS FB |
| Mercury M04 (phaser) | Phaser that can also switch to flanger, with adjustable notch count and feedback. | MODE, NOTCHES, FEEDBACK, RATE HZ |
| Vane M05 (pan and tremolo) | Moves the sound left and right or pulses its level on a chosen wave, free or synced. | AMOUNT, RATE HZ, SHAPE, PHASE |
| Maple M06 (turning speaker) | Models a rotating speaker with slow and fast speeds, stop, and inertia. | SPEED, INERTIA, DOPPLER, ANGLE |
| Steps M07 (drawn steps) | Steps level, filter, pan, drive or only CV through a 16-step pattern on the beat. | MOVES, STEP, STEPS, AMOUNT |
| Warble M10 (tape transport) | Bends the pitch the way an uneven tape machine, cassette or warped record does. | WOW, WOW HZ, SHAPE, CHANCE, FLUTTER, REEL, LOOP |
| Doppler P01 (frequency shift) | Shifts every frequency up or down by a set amount, or rings the sound against a tone. | MODE, FREQ, FEEDBACK, MIX |

#### Delays and echoes

| Device | What it does | Key controls |
| --- | --- | --- |
| [Valley T01](EffectPanels.md#echo) (echo) | Stereo or ping-pong echo with tone filters, drive, wobble and ducking. | MODE, TIME MS / SYNC, FEEDBACK, MIX |
| [Binary T02](EffectPanels.md#twin_delay) (twin delay) | Two delay lines with their own times, four machine types, cross feedback and reverse. | MACHINE, MS L / MS R, FEEDBACK, CROSS |
| [Pollen T03](EffectPanels.md#pollen) (grain echo) | Echo made of tiny grains that scatter, pitch and freeze into a cloud of repeats. | TIME MS, DENSITY, SPRAY, FREEZE |
| [Canyon T04](EffectPanels.md#echo_canyon) (tape head echo) | Tape or drum echo with selectable playback heads, wow, age and tape inertia. | MODEL, HEADS, TIME MS, WOW |
| [Oil Can T13](EffectPanels.md#oil_can) | Echo with a thick, viscous feel that can swell or wobble like an oil-can drum. | MODE, VISCOSITY, WOBBLE, FEEDBACK |
| [Horizon T14](EffectPanels.md#horizon80) (80s and modern delay) | Five stereo echo paths with clock motion, high-band emphasis, ducking and detuning. | MODE, ERA, BITS, TIME MS |
| [Cricket T05](EffectPanels.md#cricket) (multitap echo) | Up to 32 taps placed in patterns such as golden, primes, euclid or swing. | TAPS, PATTERN, TIME MS, PAN |
| [Mimic T06](EffectPanels.md#mockingbird) (pitch echo) | Echo whose repeats climb, reverse or stack into a chord, each one shifted in pitch. | MODE, INTERVAL, CHORD, FEEDBACK |
| [Rainfall T12](EffectPanels.md#rainfall) (16-band delay) | Splits the sound into 16 bands and delays each one, so the repeats spread out in colour. | ORDER, TIME MS, SMEAR, TILT |
| Delay T10 | A simple delay line with its time set in milliseconds. | TIME MS |

#### Reverbs

| Device | What it does | Key controls |
| --- | --- | --- |
| [Temple R01](EffectPanels.md#reverb) (reverb) | Room reverb with decay, size, damping and a freeze switch. | DECAY MS, SIZE, DAMP HZ, FREEZE |
| [Caves R02](EffectPanels.md#crystal_caves) (reverb) | Multi-model reverb with fourteen spaces, shimmer, gating and optional colour and crunch. | MODEL, DECAY, SIZE, SHIMMER |
| [Basin R03](EffectPanels.md#great_basin) (decay EQ hall) | Hall reverb where you set decay separately for low, mid and high frequencies, plus room walls. | LOW S / MID S / HIGH S, WALLS, ROOM W/D/H |
| [Cistern R04](EffectPanels.md#cistern) (vintage tank) | Reverb modelled on a vintage digital tank, with 1970s, 1980s and modern eras. | DECAY S, SIZE, ERA, MOD |
| [Glacier R05](EffectPanels.md#frozen_lake) (metal plate) | Metal plate reverb where you choose the metal and the pick and drive positions. | METAL, DECAY S, DRIVE X/Y, PICK X/Y |
| [Spring R06](EffectPanels.md#hot_spring) (spring tank) | Spring reverb with guitar, studio, dub and broken tanks, plus a kick input for splashes. | TANK, DECAY S, TENSION, KICK |
| [Chamber R11](EffectPanels.md#chamber) (acoustic tile chamber) | Reverb of a tiled echo room, with four famous room choices and a speaker control. | ROOM, DECAY MS, DISTANCE, DRIVE |
| [Vesper R12](EffectPanels.md#vesper80) (80s and modern reverb) | Hall, plate and gated reverbs in four eras, with bit depth and colour choices. | MODE, ERA, DECAY MS, SIZE |
| [Fossil R07](EffectPanels.md#fossil) (convolution) | Reverb from recorded spaces such as a cathedral, tunnel or forest, or from your own file. | SPACE, LENGTH, REVERSE, PRE MS |
| [Sapphire R10](EffectPanels.md#sapphire) (around the head) | Places the sound around the listener's head and moves it in a circle, swing or fly-past. | ANGLE, MOVE, SPEED, DOPPLER |

#### Freezes and spectral space

| Device | What it does | Key controls |
| --- | --- | --- |
| [Freeze R09](EffectPanels.md#spectral_freeze) (spectral freeze) | Freezes the sound's spectrum into a sustained, drifting pad that can keep echoing. | FREEZE, BLUR, DRIFT, FEEDBACK |

#### Stutters and time bending

| Device | What it does | Key controls |
| --- | --- | --- |
| [Rattle T07](EffectPanels.md#beat_repeat) (stutter) | Repeats a short slice of the sound on a grid while you hold, with pitch and decay. | INTERVAL, GATE, GRID, CHANCE |
| [Slice X4](SliceX4/README.md) (clip reslicer) | Sequence cuts from a clip or the previous 16 live steps and lock effects per hit. | SLICER, SENS, RATE, SWING, MIX |
| [DICE T11](EffectPanels.md#dice) (modular stutter) | Rolls dice on each step to choose when to repeat, skip, jump or change pitch. | THROW, GRID, CHANCE, KEEP |
| [Scramble T08](EffectPanels.md#memory_scramble) (memory scrambler) | Records recent audio and replays it in scrambled ways such as shuffle, reverse or skip. | DOES, LENGTH, CHANCE, PARTS |
| [Bender T09](EffectPanels.md#time_bender) (time bender) | Speeds, reverses, stops or scratches the sound like a turntable or tape deck. | MODE, SPEED, LENGTH, RUN |
| [Ricochet T15](EffectPanels.md#ricochet) (bouncing echo) | Fits a falling or rising series of stereo echoes into a chosen span. | SYNC, BOUNCES, REBOUND, ORDER |
| [Flecks T16](EffectPanels.md#flecks) (micro splicer) | Triggers short cuts and pings from a grid, input peaks or a gate. Sends a held Position CV. | MODE, TRIGGER, SIZE MS, SCATTER |

#### Whole chains

| Device | What it does | Key controls |
| --- | --- | --- |
| [Wolf Echo R08](EffectPanels.md#wolf_space) (echo and reverb) | An echo that feeds a reverb in one unit, with a memory size and a filter on the echo. | ECHO, FEEDBACK, SPACE, MEMORY |
| Box Elder X16 (delay and reverb chain) | A delay and a reverb in one chain, with a filter and resonance ahead of them. | CUTOFF, DELAY, SIZE, REVERB |
| Flux X14 (chorus to reverb chain) | Chorus, echo, reverb and drive in one chain, with two switchable routings A and B. | CHORUS, ECHO, REVERB, CHAIN |

### Catalog: Voice and resonators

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
| Utterance P14 | Talking toy: speech-chip resynthesis of a voice, or letters, numbers and lyrics in time. | SOURCE, STEP, CLOCK, LILT, BEND |
| Narrator P15 | Spoken lyrics in a clear voice, a word or a line at each step. | SAY, STEP, SHIFT |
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
| Concord P16 | Moves every note inside a whole sound to the allowed ones. | FOLLOW, KEY, SCALE, OTHERS, AMOUNT, PARTIALS, Notes (audio) jack |
| North P07 | Chromatic tuner that shows the nearest note and cents error, with guitar, bass and other tunings. | TUNING, TARGET, A4 HZ, Error (cv) jack |

### Catalog: Instruments


Every instrument that takes notes from the keyboard, a MIDI controller or a clip. Model numbers identify a design. Factory patches are built from the same modules you can open in the rack, so each one can be changed. Nobody has listened to the eight 2026 polysynths or the Celestial and Cabinets patches yet, and the descriptions of the Felucca and Pulsar voices come from their documentation, so treat the sound notes as designs, not recordings.

#### Classic and analog poly synths

| Instrument | What it sounds like | Built from |
| --- | --- | --- |
| Vela 08 | An analog bass and lead synth. Set **VOICES** from **2** to **8** for independent notes. | The Vela 08 module with Notes, Pitch and Cutoff inputs, an envelope output and an LFO. |
| Coral Reef 12 | A divide-down machine with twelve top oscillators and a resonator, so every key has its own tone. | The Coral Reef module uses frequency dividers and a Cutoff input. |
| Delphi 31 | A two-oscillator synth for brass, strings and sync sounds. | Two Castor 43 oscillators, a Castor F43 filter, a Castor A44 amplifier, two Castor A43 envelopes, two Voice modulation modules (Phase A45) and an LFO. |
| Thunderhead 35 | Polyphonic brass and strings. | Three Castor 43 oscillators, two Castor A43 envelopes, a ladder filter, a Castor A44 amplifier, two Voice modulation modules and two LFOs. |
| Four Winds 37 | A vector pad that moves between four digital wavetables as the stick travels. | Four wavetable oscillators, a Vector path, a Vector mixer, two Castor A43 envelopes, a Castor F43 filter and a Castor A44 amplifier. |
| Banyan 38 | A matrix synth with modulation and phase-notch sounds. | Two LFOs, two Castor 43 oscillators, three Castor A43 envelopes, two Voice modulation modules, a pole mixer filter (Mira F49) and a Castor A44 amplifier. |
| Condor 39 | A two-layer synth with ring modulation and expressive aftertouch. | Two layers, each with its own oscillator, filter and amplifier; a ring modulator, two swoop envelopes, two Castor A43 envelopes, two Mira F45 and two Pluto1 OTA filters, and a mixer. |

#### Recent synths (2026)

| Instrument | What it sounds like | Built from |
| --- | --- | --- |
| Hornbill 90 | A cross-modulated brass and lead patch, with two oscillators that set each other back and bend each other. | Two discrete oscillators cross-modulated and synced, a Mira F45 high pass in front of a Pluto1 OTA low pass, two Castor A43 envelopes, a Castor A44 amplifier and an LFO on the pulse width. |
| Stork 91 | A hybrid pad and brass patch whose loudness and filter follow how hard each key is struck. | Two Pluto1 DCOs, a Castor F43 filter, two Castor A43 envelopes, a Castor A44 amplifier and a slow LFO on the pulse width. |
| Fjord 92 | A routable poly in which two oscillators are multiplied together and then filtered through a band pass and a low pass. | Two Castor 43 oscillators, a ring modulator, a Mira F45 band filter, a Castor F43 low pass, two Castor A43 envelopes, a Castor A44 amplifier and an LFO on the pulse width. |
| Monsoon 93 | A sync poly: one clocked oscillator resets the other, and their product sits beside them through a low or band filter. | Two Pluto1 DCOs (one syncing the other), a ring modulator, two Castor A43 envelopes, a Castor F43 filter and a Castor A44 amplifier. |
| Tidepool 94 | An organ, a string section and a synth on the same keys, each with its own route through the instrument. | Organ and lead Pluto1 DCOs, a Castor 43 string oscillator, three Castor A43 envelopes (gate, bow, pluck), a Pluto1 OTA low pass, three Castor A44 amplifiers and a mixer. |
| Baobab 95 | A fat four-oscillator lead: the second oscillator sets the first back and the fourth shakes the third, into one filter. | Four Castor 43 oscillators, an LFO, two Castor A43 envelopes, a Pollux F44 filter and a Castor A44 amplifier. |
| Firefly 96 | A digital-analog poly: two wavetable voices feed an analog filter, so digital and analog timbres sit on one key. | Two wavetable oscillators, three Castor A43 envelopes, a Castor F43 filter, a Castor A44 amplifier and an LFO. |
| Lantern 97 | An additive poly whose two banks of harmonics each move from one spectrum to another as the note goes on. | Two Aspen Grove additive oscillators, a Swoop A50, three Castor A43 envelopes, two Castor A44 amplifiers and a mixer. |
| Nimbus | A giant eight-voice vector pad: four corner sounds (warm saw, glass bell, choir, shimmer fifth, hollow pulse, string ensemble, drawbar, sub drone) crossfade under a slow orbit, with a vowel filter and chorus. | A four-corner vector oscillator with wavetable scanning, Lissajous orbit, cross-FM, per-voice analog drift, a four-pole ladder filter, an A-E-I-O-U vowel formant filter, a BBD ensemble chorus and a shimmer bloom. Eight voices, with MPE and polyphonic aftertouch. |
| Pulsar 8 | A fixed-point acid bass with accent, waveform, drive and slide; **MONO** gives glide and **2** to **8** gives chords. | The FM-1 Pulsar engine as a native instrument: two pages of four knobs (page A: cutoff, resonance, envelope depth, decay; page B: accent, waveform, drive, slide), with MIDI Learn and modulation jacks. |
| Felucca Analog | Detuned oscillators. | The Felucca-Engines analog engine as a native FM-1 instrument, with eight knobs on two pages. |
| Felucca Lofi | Chip sounds. | The Felucca-Engines chip engine as a native FM-1 instrument, with eight knobs on two pages. |
| Felucca Noise | Noise. | The Felucca-Engines noise engine as a native FM-1 instrument, with eight knobs on two pages. |
| Felucca Phase | Phase distortion. | The Felucca-Engines phase-distortion engine as a native FM-1 instrument, with eight knobs on two pages. |
| Felucca Trio | Stacked pitches: one key sounds several pitches together. | The Felucca-Engines stacked-pitch engine as a native FM-1 instrument, with eight knobs on two pages. |
| Felucca Wheel | Tonewheels, with the register set by one knob. | The Felucca-Engines tonewheel engine as a native FM-1 instrument, with eight knobs on two pages. |
| [Ion P8](IonP8/README.md) | Layer four dual-oscillator cards per note and sequence the filters and VCOs | VARIATION, DRIFT, X-MOD, BALANCE, MACRO 1, MACRO 2 |
| [Wave 16](Wave16/README.md) | Morph two tables, import 2,048-sample cycles, and route MIDI expression or CV to the synth |
| MegaParsec | A large, evolving hybrid of up to eight slots that layer oscillator engines (modal, BBD, FM, granular, wavetable, terrain and string) into one filtered, delayed feedback bus. Twelve factory programs, from Europa Ice to Lunar Receiver. | Six oscillator engines, Karplus-Strong and modal resonators, a 62-route modulation matrix with 30 LFOs and four step lanes, an arpeggiator, an external Excite input, voice feedback, two filters, two delays and a six-node feedback bus. |

#### Pads and strings

| Instrument | What it sounds like | Built from |
| --- | --- | --- |
| Redwood 36 | Wide pads with a slow, spread body. | Two discrete oscillators, two Castor A43 envelopes, a Mira F45 filter, a Castor A44 amplifier and an LFO. |
| Luna Moth 58 | A drifting pad that wanders through chaotic motion as the note holds. | A chaos generator (Whirlpool), a six-stage slope (Switchback), two Chameleon sound engines, a six-way filter (Dragonfly) and an amplifier. |
| Nightjar 54 | Bowed strings, arco and in ensemble. | An LFO, a bowed-string model (Gossamer, two of them), an estuary mixer, an ADSR envelope, a mixer and an amplifier. |

#### Basses and leads

| Instrument | What it sounds like | Built from |
| --- | --- | --- |
| Kestrel 32 | A mono lead with hard sync and legato slides. | Two Castor 43 oscillators, a Castor F43 filter, a Castor A44 amplifier, two Castor A43 envelopes, two Voice modulation modules and an LFO. |
| Bison 33 | Thick basses and leads with a shared ladder filter. | Three Vesta1 Drift oscillators, two Vesta1 Env modules, a Voice modulation module, a ladder filter and a Castor A44 amplifier. |
| Mammoth 34 | Deep bass pedals and drones from one mono voice. | Two Vesta1 Drift oscillators, two Vesta1 Env modules, a ladder filter and a Castor A44 amplifier. |
| Red Fox 57 | An acid bass with a squelchy diode ladder and slides. | A Foothills slope generator, two Pluto1 ADSRs, a Lyrebird complex oscillator, a diode ladder (Pluto1 Diode) and a Pluto1 Amp. |
| Kelp Forest 51 | A West Coast synth: bongo-like plucks and complex, random lines through a wavefolder and a low-pass gate. | A Dandelion random source, a Foothills slope generator, an LFO, a Lyrebird complex oscillator, a Lumen low-pass gate, an ADSR envelope and an amplifier. |

#### Keys, plucks and voices

| Instrument | What it sounds like | Built from |
| --- | --- | --- |
| Bluebell 52 | An electric piano with tine and reed tone and a tremolo. | An LFO, an estuary mixer, an ADSR envelope, two Driftwood struck-and-bowed models, a mixer and two amplifiers. |
| Ivory Gull 53 | A piano with hammer attack and felt-damped strings. | An ADSR envelope, a Gossamer modelled string, a Driftwood struck model, a mixer and an amplifier. |
| Loon 55 | A woodwind with breath and reed, like a clarinet or flute. | An ADSR envelope, two Bulrush blown-pipe models, a mixer and an amplifier. |
| Trumpeter 56 | A brass section with a fanfare attack. | An ADSR envelope, two Bulrush blown-pipe models, a mixer and an amplifier. |
| Ant Colony 59 | Keys play a cube: a generative, Cartesian sequence of plucks in a 3D pattern. | A Beehive 3D sequencer, two ADSR envelopes, a Chameleon sound engine, a six-way filter (Dragonfly) and two amplifiers. |
| Marsh Frogs 60 | Keys wake a chorus of generative bursts and formant arpeggios. | A Walker C02 wandering-melody generator, a Quad LFO C03 four-phase module, a Burst C01 burst generator, two ADSR envelopes, a Lyrebird complex oscillator, a two-tied filter (Tied VCF F05) and two amplifiers. |

#### Celestial patches

| Instrument | What it sounds like | Built from |
| --- | --- | --- |
| Io 61 | A two-layer acid bass: the wheel moves between saw and square waves, and a low clocked pulse has a separate filter path. | A Pluto1 DCO, a Pluto1 Acid oscillator, two Pluto1 ADSRs, a Pluto1 OTA filter, a Vector mixer, a diode ladder and a Pluto1 Amp. |
| Titan 62 | A fat three-oscillator bass: two beating saws through a transistor ladder, with a sub that starts in phase with each attack. | Two Vesta1 Drift oscillators, a Vesta1 VCO, two Vesta1 Env modules, a Voice modulation module, a ladder filter and a Castor A44 amplifier. |
| Triton 63 | A sync lead with a second oscillator a fifth above the first. Its two filters open in opposite directions. | Two Rhea 48 gritty oscillators, a ring modulator, two Pluto1 Amps, a Castor A43, a Pluto1 ADSR and two Rhea F48 filters. |
| Mercury 64 | A hard-sync lead: a pluck bends only the slave oscillator, and the wheel holds the sweep up as the pluck dies away. | Two Pollux 44 oscillators (driver and slave), two Castor A43 envelopes, a Voice modulation module, a Pollux F44 filter and a Castor A44 amplifier. |
| Saturn 65 | An orbiting stereo pad: its two oscillators pass each other in stereo as their pulses widen and narrow, and pressure opens the low pass. | An LFO, a Pluto1 ADSR, a Castor A43, a Pluto1 DCO, a Castor 43 oscillator, two Pluto1 OTA filters, two Castor A44 amplifiers and a Pluto1 Amp. |
| Neptune 66 | Swelling brass: two swells with different attacks, with a little triangle that keeps the centre when the upper layer opens. | An LFO, a Voice modulation module, two Swoop envelopes, a Castor A43, a discrete oscillator (brass), a Pollux 44 (reed), a Pluto1 OTA filter and a Mira F45 filter, and two Castor A44 amplifiers. |
| Europa 67 | A glass choir: two Mira F45 filters, one a vowel and one a glass tone, fed from two oscillators through a vector mixer. | An LFO, two Castor A43 envelopes, two discrete oscillators, two Mira F45 filters, a Vector mixer and a Castor A44 amplifier. |
| Vega 68 | Modular bells: two phase-reset oscillators give the third and fifth harmonics in the ring, a fast strike damps only the metal, and the fundamental rings on. | Two Vesta1 VCOs, two Vesta1 Env modules, a ring modulator, a Pluto1 Amp for the hammer, a Vesta1 VCF band filter and a Castor A44 amplifier. |
| Kepler-16b | Twin keys: two voice chips of a binary system, where one filter closes as the other opens. | Two Castor A43 envelopes, an LFO, two Nix 49 voice chips, a Vector mixer and a Castor A44 amplifier. |
| Oberon 70 | A phase clav: a plucked, percussive note with a high-pass strike heard beside a slower, phase-shifted note. | A discrete oscillator, two Castor A43 envelopes, two Pole mixer filters (Mira F49), a Pluto1 Amp for the click and a Castor A44 amplifier. |
| Helix 71 | A rotary organ: three continuously running footages and a short percussion stop, with the wheel speeding the rotation. | An LFO (rotor), three Vesta1 VCOs, a Vesta1 Env, a Pluto1 ADSR, a Pluto1 Amp for the percussion stop, a ladder filter and a Castor A44 amplifier. |
| Andromeda 72 | A vector pad: each key's path passes through four generations of oscillator, with MPE timbre and the wheel on different axes. | A Vector path, two Castor A43 envelopes, four oscillators (Pollux 44, Castor 43, Pluto1 DCO, discrete), a Vector mixer, a Castor F43 filter and a Castor A44 amplifier. |

#### Cabinets patches

| Instrument | What it sounds like | Built from |
| --- | --- | --- |
| Cardea6 Brass | Three-VCO brass: a saw and a sharp pulse over a low triangle, with pink noise, and an accent that opens the ladder. | Three discrete oscillators, a noise source, a Vesta1 Mix, a Vesta1 Ladder, a Pluto1 ADSR, a Vesta1 Cycle envelope and a Vesta1 VCA. |
| Cardea6 Reed | Ring-mod reed: a triangle times its octave gives strong odd partials, and a short dry burst speaks before the reed swells. | Two discrete oscillators, a ring modulator, a Pluto1 OTA filter, a Pluto1 ADSR, a Vesta1 Cycle envelope and a Vesta1 VCA. |
| Cardea6 Tide | A tidal pulse pad: each key starts a repeating sweep of pulse width and pan. | A Vesta1 Cycle envelope, a noise source, a discrete oscillator, a Vesta1 Mix, a Vesta1 Ladder, a Pluto1 ADSR and a Vesta1 VCA. |
| Vesta1 Flare | Three-rank brass: two ranks at concert pitch and one an octave below, with the wheel moving the two pulses apart. | A Vesta1 Triad, three Vesta1 VCOs, two Vesta1 Env modules, a Vesta1 Mix, a Vesta1 VCF in ladder mode and a Vesta1 VCA. |
| Vesta1 Tine | Linear FM tines: the octave is struck against the fundamental through linear FM, and the wheel adds a third-harmonic modulator. | A Vesta1 Triad, three Vesta1 VCOs, two Vesta1 Env modules and two Vesta1 VCAs. |
| Vesta1 Choir | Reeds and flute: a moving gap between two filters cuts a pair of reeds, and a held chord brings in a high flute. | A Vesta1 Triad, three Vesta1 VCOs, an LFO, two Vesta1 Env modules, a Vesta1 VCF in gap mode and a Vesta1 VCA. |
| Vesta1 Brass | A brass pad with staggered attacks. | Three oscillators, Vesta1 Mix, Lag and Prism. |
| Vesta1 Orbit | A sequenced pad with moving overtones. | Six oscillators, three rows of modulation, fixed filters and a spring return. |

#### Other instruments

| Instrument | What it sounds like | Built from |
| --- | --- | --- |
| Grain 24 | A granular synth that plays a sample cloud, from classic grains to glass, choir, tape strings, sub drone, bowed metal or your own sample. | The Grain module: a granular engine with Notes and Position inputs, and up to eight voices. |
| Sample Keys E1 | A sampling keyboard: your own sounds, folders, `.sfz` and `.multisample` instruments, tuned and looped by listening, with up to 16 voices. | One module with Notes, Pitch, Cutoff and Sample in |
| Hardware Synth | Sends a track’s notes to an external instrument on MIDI channels 1–16 or via MPE. | One MIDI output per track with a channel selector and an optional audio return. |
| Vostok 87 | A howling duo lead: two raw oscillators beat against each other, and the wheel pushes the filter towards its howl. | Two Rhea 48 gritty oscillators, two Pluto1 ADSRs, a Zorya F51 howling filter, a Pluto1 Amp and an LFO. |
| Mimas 88 | A dirty logic bass: clocked oscillators into a filter of logic chips, driven into its ends; the wheel moves the pulse. | Two Pluto1 DCOs, two Pluto1 ADSRs, a Mimosa F52 logic filter and a Pluto1 Amp. |
| Umbriel 89 | An undertone choir: the played tone with a fourth and fifth below, through two fixed filters like formants. | A Kraz 54 gas-tube oscillator, a Pluto1 ADSR, two Nunki F53 vocal diode-bridge filters and a Pluto1 Amp. |
| Voices | Not a sound of its own: the note allocator every patch starts from, with up to eight voices, glide, legato and per-voice outputs for pitch, gate, velocity, pressure and timbre. | The Voices module, with 1 to 8 voices, glide in milliseconds and a legato switch. Every instrument above uses it as its first module. |

## The channel preamp

[See the mixer and all thirteen preamp circuits](EffectPanels.md#preamps).

Every mixer channel has a **Clean** preamp, the first thing the channel does to its input. It sits on the **TONE** page of the sidebar, in the **PRE** box beside the channel fader, and in the mixer strip next to the fader. The channel desk runs in this order: the preamp (with its **DRIVE** and **IRON**), then the channel EQ (the four bands, or an old equalizer when one is chosen), then the channel's own **TRIM**, level and pan, sends and inserts. Clean is the default and does nothing: with **IRON** at Off, the channel passes the signal through unchanged at any **DRIVE** setting. Pick one of the 13 circuits below to add colour, and **IRON** to add a transformer on top.

| Model | Circuit | What to expect |
| --- | --- | --- |
| **Clean** | Nothing. Direct, no coloration | The default. Passes the signal through unchanged, even with **DRIVE** up |
| **Triode** | Common-cathode gain stage | Single-ended tube. Warm, rounded distortion that builds with **DRIVE**, and the tube settles back after a loud hit |
| **Pentode** | Screen-grid pentode | Steadier screen than a triode, with a firmer, more even overdrive. Also tube recovery |
| **Class A** | Single-ended silicon transistor, 24 V | Clean-running transistor stage. Gentle, even colour that stays fairly steady as **DRIVE** rises. Its response changes a little with temperature |
| **Germanium** | Leaky vintage germanium transistor | Soft, leaky and dark. Gives way earlier than the others, and its character moves with temperature |
| **JFET** | Self-biased junction FET | High-impedance, with a soft, slightly asymmetric bend when driven hard |
| **Op-amp** | High-gain IC op-amp | Tight and neutral. Stays clean for longer and then clips more sharply |
| **Push-pull** | Balanced dual-triode output | Two tubes in balance. Less even-order colour than a single triode, with tube recovery |
| **Class AB** | Complementary crossover transistor pair | Crossover bend at low levels, then a firmer push. Changes a little with temperature |
| **Discrete** | Asymmetric discrete transistor gain | Transistor gain stage with an uneven bend, so the two halves of the wave are not treated alike |
| **Cascode** | Stacked dual-triode cascode | Two tubes stacked: a tighter, more forceful tube sound, with tube recovery |
| **3-Stage A** | Three-stage Class A transistor preamp | Three discrete stages in a row. Full, forward colour that changes a little with temperature |
| **Bipolar OA** | Bipolar differential-pair discrete op-amp | Discrete op-amp built from a differential pair, with a more solid, controlled top end |
| **Tube Bias** | Remote-cutoff dual triode | Gain falls as the signal gets louder, so loud hits squash more than quiet ones. Tube recovery |

The table lists the 13 circuits in [the code](../src/fx/studio.zig). Clean is the 14th choice in the PREAMP menu.

### Preamp controls

| Control | What it does | Range or choices |
| --- | --- | --- |
| **PRE** (PREAMP) | Chooses Clean or one of the 13 circuits. Opens a picker with a one-line hint for each | Clean, Triode, Pentode, Class A, Germanium, JFET, Op-amp, Push-pull, Class AB, Discrete, Cascode, 3-Stage A, Bipolar OA, Tube Bias |
| **DRIVE dB** | How hard the circuit is driven. Shown as "DRIVE" at 0 and as "+x.x" above that. Does nothing while PRE is Clean and IRON is Off | 0 to +30.0 dB, in steps of 0.1 |
| **IRON** | Puts a transformer core and winding in front of the circuit (in the same chain). Gives a magnetic, slightly darker, self-limiting colour | Off, Nickel, Steel |
| **TRIM dB** | Output trim after the preamp, for setting the level it hands on | −36.0 to +24.0 dB, in steps of 0.1 |
| **On/off** | With PRE at Clean and IRON at Off, the stage is bypassed and the channel is transparent at any DRIVE setting. Any other choice turns the preamp on; the strip lights brass and the PRE box shows the model name | Clean with Iron Off = bypass |

**IRON settings.** Nickel has a lighter core with a top end that opens to about 40 kHz. Steel has a heavier core that gets pulled harder, with more drag and a darker top at about 27 kHz.
### How the preamp differs from Glowworm and the Old equalizers

Glowworm is a separate device on the rack ([code](../src/fx/preamp.zig)), not a mixer control. It uses the same 13 circuits, the same iron transformer and the same curves as the channel preamp, but it puts a transformer before and after the stage, can stack up to three stages, can feed the output back, has its own mains hum, hiss and low-cut, and its DRIVE runs from −12 to +48 dB. The channel preamp is the cheaper, zero-latency version of the same circuit, with no hum or hiss and a DRIVE range of 0 to +30 dB.

The Old equalizers replace the channel's four-band EQ, not the preamp. They are chosen on the TONE page with Desk EQ, and they are not preamps. The preamp and the equalizer can be used together.

The circuits are reduced models made from published figures. None has been checked against a real unit or judged by ear.

## Vocoders and voice effects

A vocoder splits a voice into bands of frequency, follows how loud each band is over time, and uses those levels to shape a second sound, the carrier. The result keeps the words of the voice while the carrier supplies the tone. Symbiosis has two vocoders. **Larynx P05** is a channel vocoder with a choice of carriers, a bank of 4 to 40 bands and a noise hiss for consonants. **Magpie P09** is a vintage-style vocoder with four filter banks, a chorus ensemble and a choice of chords for the carrier. For talking boxes, pitch-following and other voice tools, see the voice family below: Howler P10, Philomel, Chorale, Kelpie, Still D17, Foghorn and Utterance P14.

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
| ATTACK | How quickly each band's level rises when the voice gets louder. | 0.1 to 100, default 4 |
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
| ATTACK | How quickly the bands open when the voice gets louder. | 0.1 to 50, default 1.8 |
| RELEASE | How quickly the bands close again. | 5 to 1500, default 55 |
| SIBILANCE | Amount of hiss that replaces the carrier on consonants. | 0 to 100 %, default 40 |
| SPREAD | Stereo spread of the bands between left and right. | 0 to 100 %, default 65 |
| ENSEMBLE | Depth of the three chorus lines behind the bank. | 0 to 100 %, default 45 |
| HOLD | Freezes the bands where they are: the voice no longer opens them and SIBILANCE is off. | Off (default), On |
| COLOR | Colour of the output circuit: a clean path or one of four models of the time. | Clean, Class A (default), Triode, Tube Bias, Germanium |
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
| Howler P10 (talk box) | A talk box built from a driver, a tube and a mouth of twelve pipes. The mouth is shaped by the voice at the side jack or by vowels. | MODEL, DRIVER, TUBE, MIC, DRIVE DB, TUBE CM, MOTION, VOWEL A |
| Philomel P11 (Nightingale) | Tunes a voice in real time, moving each pulse to the nearest allowed note. | FOLLOW, KEY, SCALE, AMOUNT, GLIDE MS, HUMAN |
| Chorale P12 (Dawn Chorus) | Adds four more singers at chosen intervals in the scale, key or chord of the song. | FOLLOW, KEY, SCALE, LEAD, SINGERS, TIGHT, HUMAN |
| Kelpie P13 | Changes the voice into a disguise: robot, whisper, monster or chipmunk. | CORDS, TUNE, NOTE, SHIFT, KEY |
| Still D17 (Still Water) | Voice care: levels the voice, reduces sibilance, breath and plosive pops. | RIDE, GOAL DB, ESSES, ESS HZ, BREATHS, POPS |
| Foghorn X21 | Makes the voice sound from afar: telephone, radio, megaphone or intercom. | MODEL, DRIVE DB, TONE, CODEC, SQUEEZE, NOISE |

Nobody has listened to the vocoders or voice effects yet. Their numbers are chosen, not measured from hardware.

## Licence

Symbiosis is under the [MIT licence](../LICENSE). Grain's sources are [Apache-2.0](../src/grain/LICENSE). The definitions of the [CLAP](../src/rack/plugin/CLAP-LICENSE.txt) and [VST3](../src/rack/plugin/VST3-LICENSE.txt) interfaces are under the MIT licence. Pure Data is by Miller Puckette and others, under [its own BSD licence](https://github.com/pure-data/pure-data/blob/0.57-1/LICENSE.txt), which is also in the app. MTS-ESP is by ODDSound, under [a licence that allows any use](https://github.com/ODDSound/MTS-ESP/blob/main/LICENSE). The app contains its library `libMTS`, which its maker publishes without the source. The typeface has [its own licence](../src/app/assets/FONT-LICENSE.txt). The signs of the score come from Bravura and are under the [SIL Open Font License](../src/app/assets/SIGNS-LICENSE.txt). The words come from the CMU Pronouncing Dictionary and from WordNet, which have [their own licences](../src/words/WORDS-LICENSE.txt). The network for Watershed is not a part of Symbiosis. Its authors put it [under the MIT licence](https://github.com/ArchiMickey/SubRoformer/blob/main/docs/checkpoints.md), but some of the songs that it has learned from are not free for commercial use. [The report](STEM_SEPARATION.md) says more about that.
