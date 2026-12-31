# MP3 in Symbiosis

State on 31 December 2026.

## What works today

| Where | MP3 | How |
| --- | --- | --- |
| macOS app: tracks, sampler, DJ decks | Plays | Apple's decoder, through `ExtAudioFile` in [sound.zig](../src/app/sound.zig). The whole file is decoded into memory |
| Windows and Linux players | Plays, since 31 December 2026 | The decoder of zig-mp3, through [mp3.zig](../src/app/mp3.zig). The whole file is decoded into memory |

## In the players

The decoder is [zig-mp3](https://git.jcollie.dev/jeff/zig-mp3) by Jeffrey C. Ollie, under the MIT licence, pinned to a commit in [build.zig.zon](../build.zig.zon). Its notice goes with the app, the players and the plug-ins.

A song must not shift when it changes computers, so [mp3.zig](../src/app/mp3.zig) keeps what the decoder of macOS keeps. This is what was measured, sample by sample, on 52 files made with LAME and ffmpeg and on 136 files of one Mac:

| The file | What the Mac does |
| --- | --- |
| Has an `iTunSMPB` note | Drops the noted priming and 529, and keeps the noted length |
| Has a `LAME` tag with a right checksum | Drops the tag's delay and 529, and keeps the frames of the tag without delay and padding |
| Has a tag with a wrong checksum, or none | Drops 529, and adds 529 frames of silence at the end |
| Starts with a frame that borrows from one that is not there | Gives a frame of silence for it |
| Goes past full scale | Cuts it at full scale |

`ffmpeg` writes a wrong checksum into the tag of a file with one channel, so the Mac does not believe those tags.

All 130 files of the Mac that it can open came out with the same length and every sample within 0.0001. The other six it does not open itself. Of the made files, 50 were the same. One at 8 kHz with a constant bit rate is 576 frames shorter here, and a free-format file opens on neither side.

Not built: seeking, MP3 packets inside of an MP4 or CAF file, and free format. Windows and Linux were cross-built, and the player has not played an MP3 on a real computer of either kind.

`Symbiosis readers FOLDER` compares the two decoders on a folder of yours.

**Open, about Rekordbox:** [lead.zig](../src/DJ/lead.zig) takes off the delay of a `Lavc` tag whatever its checksum says. By the table above, the Mac drops nothing when the checksum is wrong, as in a mono file from ffmpeg. An imported beat grid of such a file would then be about 13 ms early. No such file has been compared with Rekordbox, so nothing was changed.

On the DJ decks:

- **Hot cues** already start on the next sample. The track is in memory.
- **Speed, reverse and scratching** are read by [tape.zig](../src/rack/tape.zig) with a 16-point interpolator that filters according to the speed.
- **Memory** is the price. A six-minute stereo track at 48 kHz is about 138 MB as `f32`.

## The delay at the start of an MP3

An MP3 does not begin where its recording began.

| Part | Samples | From |
| --- | --- | --- |
| Encoder delay | Written in the file, usually 576 with LAME | The `LAME` tag in the first frame |
| Decoder delay | 529 | The filters of Layer III |
| Padding at the end | Written in the file | The same tag |

1105 samples are 25.1 ms at 44.1 kHz. DJ programs disagree about which files get this correction, which is the known shift of about 26 ms between them. A [community guide to collection converters](https://dj-kb.readthedocs.io/dj_collection_converters/) found it in 6 % of files going from Traktor to Rekordbox, depending on the tag:

| First frame of the file | Shift from Traktor to Rekordbox |
| --- | --- |
| No `Xing` or `Info` header | None |
| `Xing` or `Info` without a LAME tag, or with a `Lavc` tag | 26 ms |
| LAME tag with a zero or wrong checksum | 26 ms |
| LAME tag with a right checksum | None |

This is one group's finding, not a statement of either maker.

### What Apple's decoder does

Measured on 500 MP3 files of a real DJ library, by comparing each file's tag with what `afinfo` reports:

| First frame | Files | Apple drops at the start | Apple drops at the end |
| --- | --- | --- | --- |
| LAME tag | 245 | The tag's delay, 576 (all but 3, where nothing is dropped) | The tag's padding |
| No header frame | 214 | Nothing is stated for most; a few say 528 | |
| `Lavc` tag | 33 | 576 | The tag's padding |
| `Lavf` tag | 4 | Nothing is stated | |
| `Xing` or `Info` without an encoder tag | 4 | 576 where stated | |

These are Apple's counts, not its samples. The next part says what they do not show.

### Rekordbox grids against what we decode

A Rekordbox stick carries the time of every beat and cue. For 200 tracks with a steady grid, the drum hits in our decoded sound were compared with those times. WAV and FLAC agreed to within 0.2 to 1 ms. MP3 and M4A did not: the grid ran late.

| File | Grid ran late by | Frames that explain it | After the correction |
| --- | --- | --- | --- |
| WAV, FLAC | 0 ms | none | 0 to 1 ms |
| MP3, LAME tag with a right checksum | 50.4 ms | 576 + 529 + 1152 | 0.5 ms |
| MP3, `Lavc` or `Lame` tag | 24 to 27 ms | 576 + 529 | -3 to 0.5 ms |
| MP3, no header frame | 11 ms | 529 | -1 to 0 ms |
| MP3 with an `iTunSMPB` note | 22 ms | 528 + 529 | 1 ms |
| M4A | 45.4 ms | 2112 | 2 ms |

So Rekordbox counts its time from the first sample that a decoder of its own gives, with nothing taken off, and with the tag frame counted when it is a LAME frame with a right checksum. [lead.zig](../src/DJ/lead.zig) works the number out from the start of each file, and the import takes it off every beat and cue. That has been checked on one library and one version of Rekordbox. Two cases rest on little: a LAME tag with a zero or wrong checksum (54 files of 3,190, treated as having no extra frame, as the guide above says), and MPEG-2 files.

For a decoder of our own this also answers the open question above, by inference: Apple's output seems to begin after the 529 as well as the tag's delay, which is what `leadIn()` of a decoder should give.

## A decoder for the other players

| Candidate | What its pages say | Unknown |
| --- | --- | --- |
| [zig-mp3](https://git.jcollie.dev/jeff/zig-mp3) | Zig. MPEG-1, 2 and 2.5, layers I to III. Reports LAME's delay and padding, with `leadIn()` and `playableSamples()` for the trims. Needs Zig 0.17.0. No seek call: the caller resets the decoder. MIT by the page's summary | Read the licence file before pinning it |
| [zig-audio](https://github.com/zig-utils/zig-audio) | MIT, pure Zig, lists MPEG-1, 2 and 2.5 Layer III. Needs Zig 0.17.1 | Young: 50 commits, no release. Nothing about gapless or seeking |
| [minimp3](https://github.com/lieff/minimp3) | C, single header, widely used | Against the rule of no C of ours |
| Our own | The pieces below | Most Huffman tables, the 512 window values, side information, reservoir, scale factors, reordering: most of the work |

**Recommendation:** pin zig-mp3, as [NATIVE_FEATURES.md](NATIVE_FEATURES.md) already says. Before that, compare its output with Apple's on files with each kind of first frame.

## Reference code

In [mp3/](mp3/). It was handed in as a proposal and is **not part of the build**. What was checked: every file compiles with Zig 0.17.1 after the changes below, the fast DCT matches the direct sum to 0.000001, Table 1 reads a made-up stream of its four pairs back, and the windowing and butterfly indices were read against the standard's formulas. Nothing was run on a real MP3, and there is no complete decoder here.

| File | What it is |
| --- | --- |
| [huffman.zig](mp3/huffman.zig) | Bit reader, two-level lookup tables, the pair and quadruple loops, two of the tables |
| [index.zig](mp3/index.zig) | Frame index, `Xing`/`Info` and LAME tag, seek with pre-roll |
| [dsp.zig](mp3/dsp.zig) | Decoder state, `x^(4/3)` table, mid/side, alias reduction, a window pass |
| [imdct.zig](mp3/imdct.zig) | The inverse transform for all four block types, eight subbands at a time |
| [polyphase.zig](mp3/polyphase.zig) | The synthesis filterbank with Lee's DCT |
| [streamer.zig](mp3/streamer.zig) | A deck that decodes while it plays, with a ring and cached heads for eight cues |
| [resampler.zig](mp3/resampler.zig) | Four-point Hermite playback in both directions |

Changes made so that they compile: `**` became `@splat` (Zig 0.17 has no array repetition), the table's compile-time branch quota was raised, and `std.Thread.sleep` became a spin hint. The last one is not fit for use: a worker needs to sleep through `std.Io`.

### To fix before any of it is used

| File | Problem | Effect |
| --- | --- | --- |
| huffman | Table 1 had three of its four codewords wrong. **Fixed here** after comparing with another decoder's table | Noise or lost sync |
| huffman | A table without a second level did not compile. **Fixed here** | |
| huffman | A quadruple that runs past `part2_3_length` is kept; the standard drops it | A wrong value or two at the top of the spectrum |
| huffman | Only table 1 and count1 table A are written out. About 13 more codebooks are needed, each to be checked against the standard | No decoder yet |
| streamer | The worker starts at frame 0 without a seek | The first play includes the delay, so every beat is late |
| streamer | `prepareHotCue` uses the decoder and scratch buffers of the worker | A data race if a cue is set while the deck plays |
| streamer | `requestSeek` leaves a running cue cache in place | After a scrub the old cue plays on first |
| index | Only MPEG-1 | Files at 22.05 or 24 kHz give an empty index |
| index | A frame sync is trusted without looking for the next one; a frame that runs past the end stops the scan | Wrong or short indexes on damaged files |
| index | 529 is taken off files without any tag | Right or wrong depends on who reads them, see above |
| index | Three frames of pre-roll | The reservoir reaches back 511 bytes: enough from 128 kbit/s up, up to eight frames at 32 kbit/s |
| index | `VBRI` headers are not read | That frame is played as sound |
| resampler | Its advice is to low-pass after a fast backspin | What has folded down is already in the band. The filter has to work while reading, as tape.zig does |
| dsp | Alias reduction covers long blocks only | Mixed blocks need the first boundary alone |

### How the pieces work

- **Seeking.** A frame can borrow bits from the frames before it, and the filters keep state. So a decoder starts a few frames early and throws that sound away.
- **Instant cues without the whole track.** The first 8192 frames of each cue are decoded ahead. The pad plays those while a worker seeks to where they end. A counter of seeks keeps old sound out of the ring. This would matter if a deck ever streamed, for example on a small machine of [HARDWARE.md](HARDWARE.md).
- **Stages of a decoder.** Side information and reservoir, then scale factors and Huffman codes (serial), then requantising, stereo and alias reduction, the inverse transform with overlap, and the filterbank. All but the second vectorize.
- **Inverse transform.** Eight subbands share a vector, so no sum across lanes is needed. Odd samples of odd subbands change sign, which undoes the filterbank's frequency inversion.
- **Filterbank.** A 32-point DCT of about 80 multiplications replaces a 64 by 32 matrix, and its result unfolds into 64 samples by symmetry. The FIFO moves a head instead of its memory.
- **Testing a decoder.** Compare with a reference decoder on a sine and on real music. ISO 11172-4 calls a decoder fully accurate below an RMS error of 1/(32768·√12).
