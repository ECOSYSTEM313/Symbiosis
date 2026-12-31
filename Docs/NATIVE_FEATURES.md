# Features to build in Zig

**29 December 2026**

A review of Csound and of well-known C and C++ audio libraries ended with this decision: Symbiosis does not take in another engine. Where one of them can do something useful that Symbiosis and Pure Data cannot, we build it ourselves in Zig. This page lists what that is, and in which order.

**Rules for all of it**

- Work from papers, specifications and our own measurements. A library's code may be read where its licence allows that. Csound is LGPL and Rubber Band is GPL, so we use their documentation and not their code.
- A new part has tests, stays quiet on silence, gives the same result for every buffer size and is measured on one core.
- Pure Data stays as it is. It is the agreed exception. Ableton Link was taken out on 31 December 2026, because it is under the GPL, and our own [SynQ](NEARBY.md#synq) took its place.

## Built

| Feature | Comes from | In Symbiosis |
| --- | --- | --- |
| Scanned synthesis | Csound (`scanu`, `scans`) | [Opal](GUIDE.md#five-gemstones) |
| Stochastic synthesis | Csound (`gendy`) | [Ruby](GUIDE.md#five-gemstones) |
| Wavesets | Csound (`waveset`), CDP | [Garnet](GUIDE.md#five-gemstones) |
| Sound around the head | Csound (`hrtfmove`) | [Sapphire](GUIDE.md#five-gemstones), with a model instead of recorded ears |
| Spectral crossing and formant shift | Csound (`pvscross`, `pvsmorph`, `pvstencil`) | [Amethyst](GUIDE.md#five-gemstones) |
| Linear prediction of speech | Csound (`lpanal`, `lpreson`), [vocoder research](vocoder.md) | [Howler Monkey and Kelpie](GUIDE.md#voices) |
| Pitch moved pulse by pulse, with the throat kept | [Vocoder research](vocoder.md) (PSOLA) | [Nightingale and Dawn Chorus](GUIDE.md#voices) |
| Vintage vocoder with band patching and the chords of the song | [Vocoder research](vocoder.md) | [Magpie](GUIDE.md#voices) |
| Spectra of several tracks and a spectrogram | Ardour, analyser plug-ins | [Emerald](GUIDE.md#emerald-the-sound-analyser) |

## Next

Ordered by what they give for the work they take. The list was checked against the code and the libraries again on 29 December 2026.

| | Feature | What it gives | What is there today | Size |
| --- | --- | --- | --- | --- |
| 1 | **MP3 on Windows and Linux** | Songs that contain MP3 files play there too | macOS reads them with Apple's decoder. The players read WAV, Wave64, AIFF, AU, CAF, FLAC and Apple Lossless | Medium: start and length have to match Apple's |
| 2 | **Tunings**. Done since | Scala files for the whole song, a pitch for A4, followed by our own instruments and by plug-ins with MTS-ESP | The [TUNING page](GUIDE.md#tuning). Synths outside do not follow yet, which would work over MPE | Done |
| 3 | **Clips as spectrograms** | Finds a click or a wrong note inside a clip | Emerald has the analysis and the drawing | Small |
| 4 | **Clean rates for clips** | Files at another rate than the song keep their highs | Sixteen points for every speed. See the measurement below | Medium |
| 5 | **SoundFont and SFZ files** | Thousands of free instruments | Not in Wolf 16, which stays a drum sampler: see below. They would need an instrument of their own | Large |
| 6 | **Voice cleanup** | Takes noise, hum and breath out of a recording | Gates, and Watershed for whole songs. A log-spectral estimate with a learnt noise print, and notches for hum | Medium |
| 7 | **Live convolution** | One track becomes the room or the body of another while it plays. Longer rooms for less work | Fossil plays a fixed response of up to 6 seconds in blocks of one size. Blocks that grow need about a seventeenth of the arithmetic, by count | Medium |
| 8 | **PADsynth** | Wide, soft pads from one long loop for each octave | Nothing. Our wavetables have 2048 frames for a cycle, and this needs about 262,144 in one loop, so it is an oscillator of its own | Small |
| 9 | **Voice tuning** | Corrects or redraws the pitch of a sung line and keeps its formants | Starling finds the notes, but does not say how sure it is, which this needs. Grains in step with the pitch keep the formants | Large |
| 10 | **Better stretching** | Voices keep their formants, and large changes sound cleaner | One window size, no formants. Tested from 0.8 to 1.25 times only. A measuring program comes first | Medium |
| 11 | **Recording and MIDI on Windows** | The player records and listens to keyboards there | It plays only. Linux has both | Medium |

**MP3** does not need a new decoder. The one in our game engine is [zig-mp3](https://git.jcollie.dev/jeff/zig-mp3) by Jeffrey C. Ollie. It is written in Zig and under the MIT licence, so it can be pinned as it is. Its notice has to come with the app and the players. The start and length of a decoded file must match what Apple's decoder gives, or a song shifts when it changes computers. That has to be compared first. [MP3.md](MP3.md) has the research, what Apple's decoder drops at the start, and reference code.

## Sounds and instruments

| Feature | Idea from | Why |
| --- | --- | --- |
| **Prepared piano, bar and plate** | Csound `prepiano`, `barmodel`, `platerev` | Strings with rattles and rubbers on them, solved step by step. Driftwood and Frozen Lake use modes, which cannot rattle |
| **VOSIM** | Csound `vosim` | A voice-like tone of a few numbers. Small, and could be another engine in Chameleon |
| **More for grains** | Csound `partikkel` | A different sound, pitch course and output for each grain, and grains in sync with the note |
| **Beat cutter** | Csound `bbcut` | Cuts loops into new phrases in time. Slices and Scramble T08 have most of the parts |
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
| **MOD, XM, S3M and IT files** | [libopenmpt](https://lib.openmpt.org) | The tracker opens old songs with their samples. It has no slides and arpeggios yet, so a renderer for MOD comes first and shows what the import should sound like |
| **MP3 export** | The encoder of zig-mp3 | For sending a sketch. Off until its quality has been compared |
| **AAC, Ogg Vorbis and Opus on Windows and Linux** | | Many recordings from phones. An AAC decoder is a large piece of work. CAF and Apple Lossless are read since 31 December 2026 |
| **MIDI 2.0** | The specification | Finer values and per-note control, once more devices speak it |

## Measured

- **Transforms need no work.** Ours take 1.4 to 2.6 times as long as Apple's, which is under 0.3 % of a core for a spectral effect by estimate.
- **Wolf 16 Clean is fixed.** It read on a curve through four frames, without a filter. A tone of 10 kHz in a file at 44.1 kHz brought a false one at 13.9 kHz with it, only 27 dB below. Now 24 to 96 frames count, depending on the pitch, and everything false in the tested tones lies at least 70 dB below. Eight voices took 5 to 7 % of a core at first. After the work below they take 1.3 to 1.7 %. Songs with this model sound a little cleaner than before. The other models fold on purpose.
- **Wolf 16 costs less, and plays in stereo.** The two sides are computed together, and coefficients are only worked out again when a knob or a note moves them. Eight voices in mono took between 1.3 and 6.1 % of a core before, depending on the model and the pitch. In stereo they take 1.2 to 2.2 %.
- **Clips at another rate lose highs.** By the formulas, they are clean up to 16 kHz. From 48 to 44.1 kHz a tone of 20 kHz loses 5.5 dB, and from a file at 96 kHz a tone of 28 kHz folds to 20 kHz at -13 dB. Watershed has a converter that is good enough. Pins and warp markers count frames of the file, so a converted copy has to hide behind the reader.
- **Stretching** is still to be compared with [Signalsmith Stretch](https://github.com/Signalsmith-Audio/signalsmith-stretch) and Rubber Band, from half to double length, with drums, voice and full songs, by ear and by number.

## Decided

- **MTS-ESP** is part of the app since 30 December 2026. The sources of its interface are pinned to a commit in [build.zig.zon](../build.zig.zon) and compiled by our build without changes. The library that all plug-ins share, `libMTS`, comes from the same commit. Its maker publishes it only as a program, without its source, under a licence that allows passing it on. The app loads its copy itself, so nobody has to install anything.
- **Wolf 16 stays a drum sampler.** It has models to switch between, and no stacked zones, envelopes for each zone or SoundFont import.
- **Tunings are for melodies.** Synths, pianos, tuned percussion and sequencers follow them, and drums do not.

## Left out on purpose

- **Csound itself.** It is a language with its own scheduler and memory. The useful parts are a few dozen methods, and those fit our rack better as devices with knobs and jacks.
- **Another plug-in or window framework.** Symbiosis has its own for both.
- **Sound on the graphics processor.** [Measured](GPU.md): our processors are quicker for everything we have.

Ideas about songs, clips and editing stand in the [review of open-source DAWs](OPEN_SOURCE_DAWS.md).
