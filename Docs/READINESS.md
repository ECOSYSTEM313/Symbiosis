# Feature readiness

**31 December 2026 · Beta review**

This compares what the [completeness roadmap](DAW_FEATURE_COMPLETENESS.md), the [feature proposals](FEATURE_PROPOSALS.md) and the other documents in this folder ask for with what the code does. The proposals were written before the timeline, groups, warp pins, MPE and plug-in isolation existed, so their list of gaps is out of date.

- **Ready**: works, is saved with the song, can be undone, and has tests.
- **Needs hardware**: finished in software, but never tried with the real thing.
- **Partial**: useful today, with a known hole.
- **Missing**: nothing of it is in the code.

## In short

Writing, recording, arranging, mixing and exporting a song have automated coverage. Third-party plug-ins have been run in real use and worked well (30 December). The next checks need real displays, an MPE keyboard, a grid and a multichannel interface. The [DAWproject exchange](DAWPROJECT.md) tests cover the portable parts of a session. A round trip in another DAW remains to be checked. SynQ still needs a rehearsal across separate machines.

## Towards a beta

The [beta checks](BETA_CHECKS.md) give the commands and the listening procedure for the latest changes. The following checks are still open.

- **Nobody has listened to much of the newest work**: the drum modules, the star compressors, DICE, the voice effects, the faceplate filters and voices, and the eight new polysynths.
- **The newest editing has not been tried by hand**: the gestures of the patch editor, Scope C04, Recorder C06 and **THEN**.
- **Hardware**, as listed under **Needs hardware**.
- **A signed and notarized app**, which needs an Apple developer account.

On 31 December the review covered [SPEC](GUIDE.md#seeing-pitch-and-clicks), normalization across tempo changes, older Hush settings, relinking stems and [MP3 files](MP3.md), MIDI time code and SynQ clocks that started at different times. For tests and hardware limits see [Beta checks](BETA_CHECKS.md).

Added on 30 December: [**THEN** on clips](GUIDE.md#what-comes-after-a-clip), [eight polysynths](GUIDE.md#eight-more-polysynths) and [Scope C04, Coin Gate C05, Recorder C06 and Multiply C07](GUIDE.md#a-scope-and-three-helpers).

## Performance and library checks

- [Main, Mixer and Stage windows](GUIDE.md#windows-and-multiple-displays) share one session. Tests cover locked project replacement, Mixer launches, prepared cues, queued repeats and timeline changes during CONTINUE.
- [Set List preflight](STAGE.md#check-the-set-before-a-show) checks the loaded project and current device state on request. Tests cover unavailable outputs, muted monitoring, stage MIDI, section timing, missing or interrupted backups, audio references and plug-in failures. Soundcheck the actual outputs and pedals before performing.
- [Settings](GUIDE.md#settings) keeps device and library preferences on the Mac. The CV tests use a simulated interface. They exercise calibration over Set List and shutdown when the controls disappear.
- Saved folder availability checks run in the background. Tests simulate blocked drives and tab changes. Adding a folder, opening Finder and indexing drum samples can still wait on the filesystem.
- [DJ Music](GUIDE.md#prepare-a-set) retries failed analysis and preserves the original preparation when relinking an unedited duplicate of the same recording. Drum Station accepts ordinary folders whose names end in “library”.
- [Recovery](GUIDE.md#after-a-sudden-end) writes the last state between two versions, brings unfinished recordings back and opens a song without its plug-ins. Tests cut the program off in the middle of writing, of recovering and of opening. The questions at the start have not been tried by crashing the real app.
- [Windows are painted by the graphics processor](GPU.md). Tests compare whole windows with the old way, pixel by pixel, and take the graphics processor away while a window is open. It ran in the real app on one Mac, an M3 Pro. Other chips and a second display have not been tried.
- The [Linux player](PLATFORMS.md#linux-performance-setup) was tried in a virtual machine next to the build before it: a take whose name is taken, a disk that fills up while recording, the status it ends with, a program that listens to MIDI Out without reading, another sender that leaves MIDI In, and panel keys that only the player gets. A real box, interface and panel have not been tried.
- The players for Windows and Linux read WAV, Wave64, AIFF, AU, CAF, FLAC and Apple Lossless with [readers of our own](../src/app/reader.zig), and MP3 with the decoder of [zig-mp3](MP3.md#in-the-players). Tests compare every sample with what the decoders of macOS give for the same files, and `Symbiosis readers FOLDER` does it for a folder of yours. AAC, Vorbis and Opus stay silent there.
- A review on 29 December went through the graph scheduler, cables to controls, the performance surface, rows with their own tempo, chords and roles, and the Linux player. What it found and what changed is in the commit of that day. Left as they are: a cable that is dropped where it cannot go is deleted (Undo brings it back), and the dots of cables to controls that are off screen lie on top of each other.
- What each of the 108 effects costs was measured on 30 December on an M3 Pro, in the release build, with first settings, noise bursts, 48 kHz and blocks of 64 frames, in percent of one core. All but five stay under 2.2 %. On average Buttes X18 takes 16.2 %, Whales X19 11.6 %, Fossil R07 5.9 % (up to 17 % in a single block), Pedals X06 3.7 % and Lodestone X03 2.3 %. [Freeze the track](GUIDE.md#freezing-a-track) if several double amplifiers play at once.
- A review on 30 December went through every system: engine, instruments, effects, saving, packs, the window, network and plug-ins. The commit of that day has the fixes. Among them were a crash of Nimbus with its first settings, a crash when an unknown object was typed after a Pd patch had been closed, chords that were too loud in five physical models, clips with **THEN** that counted wrong in another meter, a reverb that grew louder by itself (Vesper R12), a delay that detuned by octaves (Horizon T14), and MIDI on Macs with an Intel processor, which was read wrongly. Defaults of Chamber R11 and Cabinet X08 sound a little different now. Left open on purpose:
  - Nothing on the network is encrypted, as [Nearby](NEARBY.md#trust) says.
  - Spectral effects work with windows of 2048 frames at every sample rate, so they hear coarser at 96 kHz and above.
  - Coral Reef does not point out tunings that do not repeat with the octave. Its twelve top oscillators can only follow those that do.
  - The tape of Recorder C06 is not saved in sketches of premade modules.
  - Our devices as plug-ins tell every host the same time that they may ring on, not how long each of them needs.
  - The buttons of **THEN** need a window 1100 wide, and typing with an input method for Chinese or Japanese has not been built.
- Controllers, tablets and computers that follow a clock have to know a code since 30 December. It was tried between sides on one computer, not with a tablet or a second computer, and the C kit's network side not from a board.
- Isolated editor tests cover queued opens, device removal, undo, redo and project changes. The native worker test uses Apple's AULowpass. Commercial editors still need a rehearsal.

## Ready

| Area | What there is |
| --- | --- |
| Grid and timeline | The same tracks in both, scenes, launch quantization, writing a performance into the timeline |
| Editing | Piano roll, step sequencer, tracker, score, chords, lyrics, drum grid, edits across tracks, fades and crossfades |
| Audio | Recording, takes and comping, [warping by itself](GUIDE.md#in-time-by-itself), warp pins and warp edit, a stretch for whole mixes, [slicing to drum pads](GUIDE.md#slices), block fades |
| Time | Mixed meter, stepped tempo changes and ramps |
| [Set lists and stage view](STAGE.md) | Sections, cues, keys, count-ins, endings, lyric display, lock, MIDI pedal assignments and a backup mix |
| Automation | Clip lanes and song lanes, with Read, Touch, Latch and Write |
| Mixer | Groups, 16 sends, VCAs, mix scenes, cue mixes, control room, a [reference song](GUIDE.md#reference-track) to hear and compare |
| Expression | Bend, modulation, pedal, channel and polyphonic aftertouch: recorded, drawn, played, mapped and exchanged as MIDI files |
| Recall | Keeps notes after they were played, with timing that can be adjusted, and the last minute of sound of armed audio tracks and the master |
| Rack | Instruments, effects, circuits, macros, zones, presets, chains, Motion, Proteins |
| Plug-in hosting | AU, VST3 and CLAP with parameters, modulation, extra inputs and outputs, side chains, snapshots and presets |
| Own devices as plug-ins | VST3, AU and CLAP on macOS. For [Akai MPCs](MPC.md) too, tried on ARM Linux but on no MPC yet |
| Freezing | A track becomes its sound and its devices rest, until it comes back as it was or only the sound is kept |
| Songs among each other | Tracks and devices go from one to another by copying, and out of the browser |
| Samplers | Loops, sounds across the keyboard and in layers, pressure. Grain takes sounds of your own |
| Watershed and Starling | Four streams from a sound, and notes from a sound |
| [Tempo](GUIDE.md#tempo-ramps) | Steps and linear ramps, tempo-aware recording and export, [practice loop](Tempo%20Practice.symbiosis) |
| DJ decks | Two to six decks, library, key lock, capture |
| [Missing files](GUIDE.md#audio-clips) | Shown where they lie, counted when a song is opened, found again in a folder or by a single file. Collect Sounds takes along what only an earlier version plays |
| Versions and export | Whole songs, tracks, devices, single clips, notes and lanes, stems, roles, live capture |
| [Recovery](GUIDE.md#after-a-sudden-end) | The last state of the song, seconds to minutes old, unfinished recordings, songs without their plug-ins |
| [Undo steps](GUIDE.md#undo-steps) and the [finder](GUIDE.md#finding-a-command) | The undo history in words, with a click to any step. Every command, track, clip, mark and device by name |

## Needs hardware

| Area | What to try first |
| --- | --- |
| Aftertouch | A keyboard with channel and one with polyphonic pressure. The curve of **TOUCH** was chosen without one |
| MPE | Ten fingers with bends on a real controller, and the bend range of a commercial instrument |
| [SynQ](GUIDE.md#synq) | Join a second machine already playing. Check a four-beat launch against its click, change tempo from each side and try deck cues with the song stopped. Turn on shared Start/Stop on both sides, then stop from the other machine |
| [Nearby](NEARBY.md) | Connect a Bluetooth LE keyboard and play it. Connect a board with both the MIDI and the control service, and check that notes and knobs both arrive. Pull its power and bring it back. Follow a second Mac over a switch and over Wi-Fi, and record both clicks to measure the distance |
| [Tablets](TABLETS.md) | Build with the real SDKs and start the app on an iPad and an Android tablet. Listen for dropouts with ten voices, and measure the delay from finger to sound. Take over a Mac by cable and over Wi-Fi, then pull the cable while a note is held. Turn the tablet, lock it, and take a call |
| [Stage controls](STAGE.md) | Rehearse pedal presses, count-ins, loops and switching to a continuous backup through the stage interface. Tests use simulated MIDI ports and rendered audio |
| [Multiple displays](STAGE.md#save-and-verify) | Rehearse display disconnection, recovery, layout recall and plug-in placement across different display scales |
| Grids, mixers and DJ controllers | [Eight Push 1 controls](PUSH_1_MAPPING.md) were measured on hardware. Rehearse Session paging, the drum and melodic sequencers and Repeat on the controller. On [Launch Control XL](LAUNCH_CONTROL_XL.md), the two template reports and first knob were measured on USB. Check the remaining controls, LED colors and on-screen switching. For [APC64](APC64.md), check DAW release, view switching, OLED, paging and all eight touch strips. For [monome](MONOME.md), check serialosc discovery and light feedback over USB. The [controller profiles](CONTROLLER_PROFILES.md) still need hands-on checks per model. |
| [Roland SH-4d](SH-4D.md) | Main MIDI port verified for cutoff and resonance on parts 1 and 2 and drum notes on channel 5. The Mac reported 12 inputs and two outputs at 44.1 kHz. Check physical USB pairs and MIDI output on the synth. |
| Homing Pigeon | A real synth, played by a clip and by hand, with its sound coming back. So far only a simulated one |
| [CV In and Out](CV.md) | Verify channel identity, voltages, gate thresholds, stopped behavior, disconnect and re-arming with a real DC-coupled interface and meter |
| [Oscillator tuning](CV.md#tune-an-oscillator) | Verify the return level, latency, correction and pitch over several octaves with a real 1 V/octave oscillator |
| [Windows and Linux](PLATFORMS.md) | The player on a real computer of each kind: **devices**, the song that greets you, the smallest steady **--frames**, **--alone** on Windows, and an interface that is unplugged |
| Audio interfaces | More than two channels, unplugging while recording, the smallest stable buffer |
| Xbox controller | Any |

## Partial

| Area | What works | What is missing |
| --- | --- | --- |
| [DAWproject](DAWPROJECT.md) | Import and export with a conversion preview, embedded audio, notes, tempo, mixer automation, routing and the state of installed plug-ins | Playback and plug-in recall in other DAWs, tried with real files from them |
| Plug-ins in their own process | Playback, windows, saving, restarting after a crash | Off by default and marked experimental. Two buffers of delay for each plug-in in a chain |
| Failure tests | Lost workers, damaged songs, unplugged devices, random gestures with saving and opening | Faults on purpose in memory, disk and audio device, in every place |
| Notation | Eight signatures on the timeline | A change of meter within one clip or one MusicXML file, printed pages |
| Watershed | Separation, cancelling, reuse of finished work | Several clips at once, going on after a stop, measured quality with real recordings |
| [CL1 clip analysis](../CL1/Guides/Analysis.md) | Offline Drums and Rest split, Pitch and Voice to MIDI, bends, cancellation, undo and project recall | Preview. Compare with Watershed and Starling on unrelated songs, isolated vocals and instruments. Check drum bleed and count MIDI corrections per minute. |
| Sync | MIDI Clock and MIDI time code in and out, SynQ, which shares tempo and beat with optional Start/Stop | Machine control; time code was never tried with a tape or video program |
| Song lanes | Follow the song through empty bars | Editing several lanes at once, and gaps that give control back to the clip |
| [Cables to controls](GUIDE.md#cv-on-device-controls) | Each of the first 128 controls of a device takes a cable, and a test keeps their order so that saved cables stay where they were | Later controls, as most settings of pads 17 to 32 on Drum Station, only by way of a macro |
| Own devices in other hosts | Parameters, state and presets | A host that kept automation of **SOUND** or **MODEL** of Wolf 16 from a build before 28 December reads other choices from it now, because both lists have grown |

## Roadmap progress

The first twelve items have working implementations. The status column distinguishes completed work, a working core with follow-up checks and the estimated effort for open work.

| | Feature | Value | Status or effort |
| --- | --- | --- | --- |
| 1 | **MIDI output for each track, and an external instrument**. Done since: [Homing Pigeon](GUIDE.md#instruments-outside-the-computer). It still needs a trial with a real synth | High | Done |
| 2 | **Freeze and commit** a track. Done since: [Freezing a track](GUIDE.md#freezing-a-track) | High | Done |
| 3 | **Sample source of Grain**. Done since: drop a sound on it | Medium | Done |
| 4 | [MIDI Control](GUIDE.md#midi-control) sends CC, NRPN and SysEx from eight automatable knobs. Tested with virtual ports. A physical synth trial remains | High | Done |
| 5 | [SynQ](GUIDE.md#synq) for the song and DJ decks, our own in place of Ableton Link. Two engines and two sessions tested on isolated loopback. A trial with other machines remains | High | Done |
| 6 | **Copying tracks and devices between songs** and out of versions. Done since: [Taking tracks and devices into another song](GUIDE.md#taking-tracks-and-devices-into-another-song) | Medium | Done |
| 7 | **Pressure for Wolf 16, Grain and drum pads**. Done since. The other drum synths still do not listen to it | Medium | Done |
| 8 | **Loops inside samples** and samples across the keyboard. Done since | Medium | Done |
| 9 | [Tempo ramps](GUIDE.md#tempo-ramps) between timeline points, with stepped MIDI and MusicXML export | Medium | Done |
| 10 | [DAWproject 1.0](DAWPROJECT.md) import and export with a [test song](Exchange%20Check.dawproject). See Partial for remaining work | Medium | Core done |
| 11 | [Set lists and stage view](STAGE.md) for a whole show on one timeline. [Practice set](Stage%20Practice.symbiosis) | Medium | Core done |
| 12 | [CV input, output and oscillator tuning](CV.md) with [input](CV%20In%20Practice.symbiosis) and [output](CV%20Practice.symbiosis) practice racks. Hardware checks remain | Medium for modular systems | Core done |
| 13 | **Accessibility**: walking through the controls with VoiceOver and the keyboard. High contrast, [larger text and spoken values](GUIDE.md#larger-text-and-voiceover) are done, the last not yet tried by somebody who relies on it | High for those who need it | Large |
| 14 | [Linux and Windows](PLATFORMS.md). The rack plays songs there through WASAPI, ALSA and JACK, without a window, with their WAV, Wave64, AIFF, AU, CAF, FLAC, Apple Lossless and MP3 sounds. On Linux it also takes audio input, records it, has a MIDI port each way, a hardware panel and a touch screen. Input and MIDI on Windows, the editor window and plug-ins are open | High | Started. The rest is very large |
| 15 | **ARA**, collaboration, nested groups | Lower for now | Large |

What to build next for speed and workflow, with measurements, stands in the [review next to other DAWs](DAW_REVIEW.md). Ideas from other DAWs that are still open stand in the [review of open-source DAWs](OPEN_SOURCE_DAWS.md), in the order to build them. Audio that is kept before anybody pressed record was the first and is built. Clips that decide what plays next are built too, with a choice of launch timing, linked clips in the grid, a piano roll and a Scale effect that follow the key of the song, editing across the clips of a row, and first effects for single audio clips. Linked blocks on the Timeline and device chains for one clip are open.

What we took from Csound and other libraries, and what is still to be built from them, stands in [Features to build in Zig](NATIVE_FEATURES.md).

[Loop Loom](LoopLoom.md) records and overdubs stereo loops in memory. [Drum Station](DrumStation.md) supports three native inserts on every pad. [Out & Back and Pulse Pilot](LiveTools.md) have simulated loop and pulse tests. Physical round-trip measurements and clock trials are still open.

Other open ideas include a drawbar organ, drawing wavetables, a tape sampler and tracker commands for slides and arpeggios.

## Before anybody calls it 1.0

1. Rehearse with a real interface and keyboard, as described under [checking the performance tools](DAW_FEATURE_COMPLETENESS.md#checking-the-performance-tools).
2. Run plug-ins apart for an hour as well. Inside, they have been run in real use.
3. Decide whether plug-ins run apart by default. That trades delay for safety.
4. Replace the local ad hoc signature with a distribution signature and notarize the app.
5. Settle the licence questions about the Watershed network in [STEM_SEPARATION.md](STEM_SEPARATION.md).
