# What open-source DAWs do that Symbiosis does not

**28 December 2026**

This review reads other open-source music programs for features worth having. Every idea was checked against the Symbiosis code first, so nothing here exists already unless the text says so. Symbiosis takes ideas and behavior from these projects and writes its own code.

## The order to build them in

| | Feature | Seen in | What Symbiosis has today | Size |
| --- | --- | --- | --- | --- |
| 1 | [Keep audio that was just played](#1-keep-audio-that-was-just-played) | Bespoke | **Built** on 28 December 2026 | Medium |
| 2 | [Clips that decide what comes next](#2-clips-that-decide-what-comes-next) | Ardour, Tracktion | **Built** on 30 December 2026: **THEN**. Launch timing is still always the next bar | Medium |
| 3 | [Linked clips](#3-linked-clips) | Ardour, Qtractor, openDAW | Every copy is independent | Large |
| 4 | [Note tools and notes of other tracks](#4-note-tools-and-notes-of-other-tracks) | Helio, Ardour, LMMS, openDAW | Move, copy, duplicate and timing | Small to medium |
| 5 | [A key that the editors follow](#5-a-key-that-the-editors-follow) | Ardour, openDAW | One key for the song, shown in the piano roll and the score | Medium |
| 6 | [Measured recording delay](#6-measured-recording-delay) | openDAW | The delay that the device reports | Small |
| 7 | [One spectrum for several tracks](#7-one-spectrum-for-several-tracks) | Ardour | **Built** on 29 December 2026 | Medium |
| 8 | [Effects on a single clip](#8-effects-on-a-single-clip) | Ardour, Tracktion | Fades, gain and polarity | Large |
| 9 | [Tunings](#9-tunings) | LMMS, Helio | **Built** on 30 December 2026 | Medium |
| 10 | [SFZ and SoundFont files](#10-sfz-and-soundfont-files) | openDAW | None. Not planned for Wolf 16 | Large |
| 11 | [Open Sound Control](#11-open-sound-control) | Ardour, Bespoke, ossia score | None | Medium |

Items 1 to 3 change how a song is made in a clip grid. Item 6 is small and makes every recording more exact, so it fits in between.

## The features

### 1. Keep audio that was just played

Bespoke's [looper recorder](https://www.bespokesynth.com/docs/) always listens, and a click keeps the last 1, 2, 4 or 8 measures. Its buffer holds 60 seconds.

- **Built:** [RECALL](GUIDE.md#recall-sound) opens on audio tracks and on the master, with the same choice of bars and the same keys. An audio track can listen to any other track, so any of them can be a source.
- **Cost:** 60 seconds of stereo at 48 kHz take 23 MB for each source, so it keeps armed tracks and the master, not everything.
- **Rule:** it only keeps inputs that a track is already listening to. It never opens a microphone by itself, and nothing reaches the disk before somebody keeps it.

### 2. Clips that decide what comes next

In [Ardour](https://manual.ardour.org/cue/setting-up-cues/clip-follow-actions/), a clip that has played a set number of times can stop, play again, go to the clip above or below, or jump to a scene. Two choices with a probability between them add variation. [Tracktion Engine](https://github.com/Tracktion/tracktion_engine) adds first, last, any, any other and round robin, each with a weight.

- **Built:** [**THEN** on a clip](GUIDE.md#what-comes-after-a-clip), with a number of repeats, two choices and their odds. Exporting a clip or a row plays that clip only, so there is no chance in an export.
- **Launch timing is built:** at once, a fraction of a bar, a bar or up to eight, for the song and for a single clip. A clip that plays only while a pad is held is still open.
- **WRITE** puts what follows on the timeline, as it does for a launch by hand. No test covers that for **THEN** yet.

### 3. Linked clips

In Ardour and [Qtractor](https://github.com/rncbc/qtractor), copies can share their notes, so a change to one changes all. openDAW calls them mirrored regions. All three can separate a copy again.

- **For Symbiosis:** **DUPLICATE LINKED**, a mark on linked clips, and **UNLINK**. Position, name and launch settings stay with each copy.
- **Why it is large:** it touches saving, undo, takes, song exchange and versions. Zrythm lists clip linking among the parts that are [not yet carried over](https://github.com/zrythm/zrythm) to its version 2.

### 4. Note tools and notes of other tracks

- **Tools for marked notes:** legato, staccato, reverse, invert, an arpeggio from a chord ([Helio](https://github.com/helio-fm/helio-sequencer)), strum ([LMMS](https://github.com/LMMS/lmms/releases)) and splitting a note into repeats that get closer or softer (openDAW).
- **Notes of other tracks** stand faintly behind the open clip, as in [Ardour 9.5](https://ardour.org/news/9.5.html). Symbiosis shows the other lanes of the same clip, but no other track.
- **Chance for a group:** openDAW can let a whole chord play or rest together, or pick one of its notes each time round.

The tools are independent of each other, so they can come a few at a time. **Built** by 31 December 2026: legato, reverse, humanize, added intervals and the notes of the other clips in the row.

### 5. A key that the editors follow

The song already has a key, in **CHORDS**. What is missing is everything that could follow it:

- Writing and moving notes only within the key, and a command that moves marked notes into it. [Ardour 9.8](https://ardour.org/news/9.8.html) added this, with a key for single tracks.
- Changes of key along the timeline, as openDAW has them. Ardour does not have those yet.
- Sheepdog, the scale effect, with **SONG KEY** as one of its scales.

### 6. Measured recording delay

Symbiosis moves recordings by the delay that the audio device reports. openDAW plays three short bursts, listens for them and [uses the measured time](https://github.com/andremichelle/openDAW/blob/main/packages/app/manual/public/latency-calibration.md) for that pair of devices. Its manual gives Bluetooth headphones as the worst case, where a reported 90 ms can really be 300 ms.

The measurement uses a cable or a microphone, so it runs only after a click on **MEASURE**.

### 7. One spectrum for several tracks

**Built** as [Emerald](GUIDE.md#emerald-the-sound-analyser), a window with up to eight tracks in their own colors, a spectrogram and the names of tracks that share a range. The idea:

[Ardour 9.0](https://ardour.org/news/9.0.html) draws the live spectra of several tracks over each other, which shows where two of them fight for the same range. A window with the chosen tracks in their own colors would also close the open point *a spectrum analyzer while mixing*. Since the windows are [painted by the graphics processor](GPU.md), a large moving picture costs little.

### 8. Effects on a single clip

**The first step is built:** an audio clip has a chopper, a tape stop and a filter besides reverse, transpose and fades. See [Effects of one clip](GUIDE.md#effects-of-one-clip). Device chains for one clip are still open.

Ardour's region effects belong to one piece of audio, move along with it, and are computed ahead so that they cost nothing while playing. Tracktion Engine has a fixed set for clips: volume steps, pitch, filter, reverse, tape start and stop, and others.

Freezing already computes sound ahead in Symbiosis. The smaller first step is Tracktion's: a few effects that belong to the clip, before whole device chains do.

### 9. Tunings

**Done since**, with Scala files, keyboard maps and plug-ins through MTS-ESP: see [Tuning](GUIDE.md#tuning).

LMMS 1.3 alpha has other tunings and keyboard maps, and Helio is built around unusual temperaments. Loading Scala files for the song, with Symbiosis' own instruments following them, would suit a modular DAW. Plug-ins and hardware need MPE or their own tuning support to follow.

### 10. SFZ and SoundFont files

openDAW plays SoundFonts, and users ask for SFZ in [LMMS](https://github.com/LMMS/lmms/issues/3277) and [Hydrogen](https://github.com/hydrogen-music/hydrogen/issues/987). The owner has decided against it for Wolf 16, which stays a drum sampler. These files would need an instrument of their own.

### 11. Open Sound Control

Ardour, Bespoke and [ossia score](https://ossia.io) can be controlled over the network by phones, tablets and stage software. MIDI Map already names every target. It should be off at first, and listen only to this Mac until somebody allows more.

## Smaller finds

- **Remove silence:** Ardour cuts a recording into the parts above a level, with short fades.
- **Numbered names:** naming a new track `Voice 1..8` makes eight of them (Ardour 9.10).
- **Notes in the rack:** a text box beside the modules explains a patch (Bespoke).
- **A delay that follows notes:** its time is the pitch that you play (Bespoke).
- **Looper:** overdub, multiply, insert and replace ([SooperLooper](https://github.com/essej/sooperlooper)). It can share the buffer of item 1.

## Left out on purpose

- **Autonomous edits to the song.** The [scope of Symbiosis](DAW_FEATURE_COMPLETENESS.md) keeps local accompaniment under the musician’s control. Mix review produces listening suggestions only.
- **Working on one song over the network,** as in openDAW. It needs servers and touches everything. It stays at the end of the [road map](READINESS.md).

## What others ask for and Symbiosis has

Some of the open requests elsewhere are finished here: VST3 and CLAP hosting and a tracker for the piano roll (LMMS), gradual tempo changes and MusicXML (Hydrogen), hardware synths with their sound brought back in time, tracks copied between songs, and frozen tracks that stay frozen (openDAW).

## How this was done

- **Read closely:** Ardour's release notes from 9.0 to 9.11 and parts of its manual, openDAW's newsletters, manuals and issues, Tracktion Engine's feature list and clip code, and Bespoke's module descriptions.
- **Read in part:** Zrythm, LMMS, Qtractor, Helio, Hydrogen, Audacity, Giada and Radium, mostly release notes and public requests.
- **Only skimmed:** MusE, ossia score, Luppp, SooperLooper, Stargate, Mixxx, Furnace and Shortcircuit XT.
- None of the programs was run, so nothing here says how well a feature works in practice. Votes on requests come from the small group of people who use those trackers.
