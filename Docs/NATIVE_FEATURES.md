# Features to build in Zig

**29 December 2026**

A review of Csound and of well-known C and C++ audio libraries ended with this decision: Symbiosis does not take in another engine. Where one of them can do something useful that Symbiosis and Pure Data cannot, we build it ourselves in Zig. This page lists what that is, and in which order.

**Rules for all of it**

- Work from papers, specifications and our own measurements. A library's code may be read where its licence allows that. Csound is LGPL and Rubber Band is GPL, so we use their documentation and not their code.
- A new part has tests, stays quiet on silence, gives the same result for every buffer size and is measured on one core.
- Pure Data and Ableton Link stay as they are. They are the agreed exceptions.

## Built

| Feature | Comes from | In Symbiosis |
| --- | --- | --- |
| Scanned synthesis | Csound (`scanu`, `scans`) | [Opal](../README.md#five-gemstones) |
| Stochastic synthesis | Csound (`gendy`) | [Ruby](../README.md#five-gemstones) |
| Wavesets | Csound (`waveset`), CDP | [Garnet](../README.md#five-gemstones) |
| Sound around the head | Csound (`hrtfmove`) | [Sapphire](../README.md#five-gemstones), with a model instead of recorded ears |
| Spectral crossing and formant shift | Csound (`pvscross`, `pvsmorph`, `pvstencil`) | [Amethyst](../README.md#five-gemstones) |
| Spectra of several tracks and a spectrogram | Ardour, analyser plug-ins | [Emerald](../README.md#emerald-the-sound-analyser) |

## Next

Ordered by what they give for the work they take.

| | Feature | What it gives | What is there today | Size |
| --- | --- | --- | --- | --- |
| 1 | **MP3 on Windows and Linux** | Songs that contain MP3 files play there too | macOS reads them with Apple's decoder. The players read WAV, AIFF and FLAC | Small |
| 2 | **Tunings** | Scala files for the whole song, followed by our own instruments, and by plug-ins and synths over MPE | Temperaments in one circuit only | Medium |
| 3 | **SoundFont and SFZ files** | Thousands of free instruments in Wolf 16 | Wolf 16 has loops, key ranges and layers. Nothing reads the files | Medium |
| 4 | **Voice cleanup** | Takes noise, hum and breath out of a recording | Gates, and Watershed for whole songs | Medium |
| 5 | **Voice tuning** | Corrects or redraws the pitch of a sung line and keeps its formants | Starling finds the notes. Amethyst moves formants | Large |
| 6 | **Clips as spectrograms** | Finds a click or a wrong note inside a clip | Emerald has the analysis and the drawing | Small |
| 7 | **Live convolution** | One track becomes the room or the body of another while it plays | Fossil plays a fixed response | Medium |
| 8 | **Recording and MIDI on Windows** | The player records and listens to keyboards there | It plays only. Linux has both | Medium |

**MP3** does not need a new decoder. The one in our game engine is [zig-mp3](https://git.jcollie.dev/jeff/zig-mp3) by Jeffrey C. Ollie. It is written in Zig and under the MIT licence, so it can be pinned as it is. Its notice has to come with the app and the players. The start and length of a decoded file must match what Apple's decoder gives, or a song shifts when it changes computers. That has to be compared first.

## Sounds and instruments

| Feature | Idea from | Why |
| --- | --- | --- |
| **PADsynth** | Csound `padsynth`, ZynAddSubFX | Wide, soft pads from one table for each range of keys. Fits the Wavetable osc as a way to make a table |
| **Prepared piano, bar and plate** | Csound `prepiano`, `barmodel`, `platerev` | Strings with rattles and rubbers on them, solved step by step. Driftwood and Frozen Lake use modes, which cannot rattle |
| **VOSIM** | Csound `vosim` | A voice-like tone of a few numbers. Small, and could be another engine in Chameleon |
| **More for grains** | Csound `partikkel` | A different sound, pitch course and output for each grain, and grains in sync with the note |
| **Beat cutter** | Csound `bbcut` | Cuts loops into new phrases in time. Slices and Packrat have most of the parts |
| **Linear prediction** | Csound `lpc` opcodes | Another kind of talking instrument, rougher than a vocoder |

## Effects

| Feature | Idea from | Why |
| --- | --- | --- |
| **Waveset stretch** | CDP | The rough stretch of early computer music. Needs a sound file, since it changes the length |
| **Panning over many speakers** | Csound `vbap`, ambisonics | For more than two outputs. Needs a song with surround channels first |
| **Selected single effects** | [Airwindows](https://github.com/airwindows/airwindows), [DaisySP](https://github.com/electro-smith/DaisySP), [Mutable Instruments](https://github.com/pichenettes/eurorack) (mostly MIT) | One at a time, when a sound is missing. Check first whether a device of ours does it already |

## Files and devices

| Feature | Idea from | Why |
| --- | --- | --- |
| **MOD, XM, S3M and IT files** | [libopenmpt](https://lib.openmpt.org) | The tracker opens old songs with their samples |
| **MP3 export** | The encoder of zig-mp3 | For sending a sketch. Off until its quality has been compared |
| **M4A on Windows and Linux** | | Many recordings from phones. An AAC decoder is a large piece of work |
| **MIDI 2.0** | The specification | Finer values and per-note control, once more devices speak it |

## Quality to measure

These may need no work at all. A measurement comes first.

- **Stretching:** our time stretch against [Signalsmith Stretch](https://github.com/Signalsmith-Audio/signalsmith-stretch) and Rubber Band, with drums, voice and full songs, by ear and by number.
- **Transforms:** the speed of ours against [PFFFT](https://bitbucket.org/jpommier/pffft). Watch for Fossil, the spectral effects and Emerald.
- **Rate conversion:** noise and lost highs against a good offline converter.

## Left out on purpose

- **Csound itself.** It is a language with its own scheduler and memory. The useful parts are a few dozen methods, and those fit our rack better as devices with knobs and jacks.
- **Another plug-in or window framework.** Symbiosis has its own for both.
- **Sound on the graphics processor.** [Measured](GPU.md): our processors are quicker for everything we have.

Ideas about songs, clips and editing stand in the [review of open-source DAWs](OPEN_SOURCE_DAWS.md).
