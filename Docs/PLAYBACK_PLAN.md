# Any music file on Windows and Linux: project plan

Written for: the owner and the developers who will build the readers, encoders and players.

State on 31 December 2026. Sources: [PLATFORMS.md](PLATFORMS.md), [MP3.md](MP3.md), [NATIVE_FEATURES.md](NATIVE_FEATURES.md), [READINESS.md](READINESS.md), and the code in [sound.zig](../src/app/sound.zig), [writer.zig](../src/app/writer.zig), [wave.zig](../src/app/wave.zig), [aiff.zig](../src/app/aiff.zig), [flac.zig](../src/app/flac.zig).

**Built on 31 December 2026**

- **WP0:** `Symbiosis readers FOLDER` reads a folder with our readers and with Apple's and names every difference. On the sound folders of one Mac, 400 files were the same. Eleven WAV files were 32 frames longer with ours: their outer length was never corrected after a part was added, and ours reads the sound to its end.
- **WP1, in part:** [reader.zig](../src/app/reader.zig) decides by content and is the one place where a format is registered. Streaming is not built. A track keeps all its frames in memory, so a reader that streams would save nothing by itself.
- **WP2, without Vorbis:** AU, CAF, Apple Lossless in M4A and CAF, µ-law and A-law. Wave64 was listed as done, but it was not; it is now. Vorbis waits, because this Mac has no reference decoder to compare with.
- **WP8, in part:** the player says which format a silent file has, and the documents name the platforms.
- **WP3, without seeking:** MP3 plays through zig-mp3 (D2 decided). What was measured stands in [MP3.md](MP3.md#in-the-players).
- **Waiting for a decision:** AAC, Vorbis and Opus (D3). Conversion (WP6), long files (WP7) and real machines (WP9) are open.

## 1. The goal, and what "any" has to mean

The goal is that a Windows or Linux player can **open and play** any music file that a Mac can, and that a user can **convert** any such file into a format the project uses. Read literally, "any music file ever" is not a finite target. Some formats are proprietary with no open specification, and some are DRM-locked. So the plan needs a definition the owner signs off on before the work starts:

| Tier | Formats | Who needs it |
| --- | --- | --- |
| A. Already done | WAV, RF64, Wave64, AIFF, AIFC (also µ-law and A-law), FLAC, ID3-tagged FLAC | Everyone, today on Windows and Linux |
| B. Open and small | AU/SND, CAF with PCM, ALAC in M4A, Ogg Vorbis | Phone and old-studio files |
| C. Common and large | MP3 (MPEG-1/2/2.5 Layer I–III), AAC in M4A/MP4 | Most music people own |
| D. Open but large | Opus in Ogg, Opus in CAF | Voice notes, some streaming rips |
| E. Out of scope | DRM-protected files (FairPlay, Spotify and similar), WMA, Monkey's Audio, DSD, AC-3/E-AC-3 in video, MIDI files as audio | Decide one by one; see decisions D1 and D5 |

Proposed definition for the owner to accept or change: **every format in tiers A to D plays and converts on all three platforms, with its start and length equal to what macOS gives, and anything in tier E says so clearly instead of staying silent.**

## 2. Where we are

- **Play:** macOS reads every format through Apple's decoders (`ExtAudioFile`, whole file into memory). Windows and Linux read tier A only. Everything else is silent, and the player names what it did not find.
- **Convert:** on macOS, `writer.zig` writes WAV, AIFF, FLAC, ALAC and AAC through the system encoders. On Windows and Linux nothing exports. The file picker on those platforms still offers every extension in `sound.zig`'s `kinds` list.
- **Sample-accurate start:** MP3 and AAC start with an encoder delay that Apple removes. Rekordbox counts the time from that point. `lead.zig` and [MP3.md](MP3.md) hold the measured rule. Any decoder on Windows and Linux has to match it.
- **Memory:** both readers load the whole file. That is acceptable for a sample, but not for an hour-long mix on a small Linux box.

## 3. Principles

1. **Native first, dependencies by decision.** The project's rule is to build native and to ask before adding a dependency. Every library in this plan is proposed, not assumed (see section 6).
2. **Macintosh is the reference.** A file is correct when the Windows and Linux output matches Apple's decoder sample for sample, or within a stated tolerance, including the start and the length.
3. **Nothing silent.** A file that cannot be read is named in the UI and the player's log, with its format.
4. **Tests use real files, not only synthetic ones.** The owner's library is the most useful corpus. Test fixtures can be generated on the Mac, where Apple's output is the expected result.

## 4. Work packages

Each package ends with tests that run on Windows and Linux, and with an update to [PLATFORMS.md](PLATFORMS.md).

### WP0. Reference corpus and harness (first; blocks everything else)

- Collect a corpus of files: one per format and per encoder family (LAME, Lavc, Lavf, iTunes, Fraunhofer, Xing, phone recorders), with and without tags, mono and stereo, 8 to 96 kHz, with a few hours of long files.
- On the Mac, write a tool that decodes each file with `ExtAudioFile` and stores a reference: frame count, start offset, length, and a hash of the samples at fixed positions. Store the expected results in the repository, not the audio itself, unless the owner agrees to ship fixtures.
- Write a comparison test that any platform can run. It reports the first differing sample and the maximum error.
- **Done when:** the harness runs on the Mac and reports the current Windows and Linux readers as "passes tier A, fails the rest".

### WP1. Common reader interface

- One `Reader` interface shared by every format: open by content, not extension; report rate, channels, bit depth, frames, the start trim and the end trim; read in blocks; seek to a frame.
- Route by magic bytes in one place. Replace the two-way `Plain` branch in `sound.zig` with the table, so new formats register once.
- Change `Plain.open` to stream instead of reading the whole file, at least for long files. Keep the whole-file path for samples.
- **Done when:** the four existing readers use the interface and every existing test still passes on all three platforms.

### WP2. Tier B: open and small

- **CAF and AU/SND (PCM):** simple containers. Add readers and tests against the corpus.
- **ALAC in M4A:** needs an MP4 box parser (moov, trak, stsz, stco, stsc, alac atom) and an ALAC decoder. ALAC is lossless and far smaller than AAC. Decoder is native Zig work; it is the first real test of the MP4 parser that AAC will need.
- **Ogg Vorbis:** Ogg page and packet parser plus a Vorbis decoder. Medium size; native work, with the Vorbis specification as the source.
- **Done when:** the corpus shows exact sample agreement for PCM and ALAC, and agreement within the tolerance for Vorbis.

### WP3. Tier C, part 1: MP3

- Follow [MP3.md](MP3.md). Compare zig-mp3 (MIT, pure Zig, MPEG-1/2/2.5 Layer III) on the corpus, grouped by first-frame kind: LAME tag, no header, `Lavc`, `Lavf`, `Xing`/`Info`, `iTunSMPB`, and MPEG-2.
- Use its lead-in and padding values, then check them against the measured Apple table and the Rekordbox rule in `lead.zig`.
- Add seeking, so a deck can jump without decoding from the start.
- **Done when:** every corpus group matches Apple's start and length; sample error is below 1/(32768·√12), the limit ISO 11172-4 uses.
- **State:** built, except seeking. The licence is MIT, and the version is pinned in [build.zig.zon](../build.zig.zon).

### WP4. Tier C, part 2: AAC in M4A and MP4

- Reuse the MP4 parser from WP2. Add AAC-LC first; HE-AAC and multichannel later, and say so in the picker when a file uses them.
- This is the largest single decoder in the plan. Decide D3 before starting: write it natively, or use a licensed library.
- The priming samples of AAC (`iTunSMPB`, the edit list atom `elst`) must match Apple, as for MP3.
- **Done when:** corpus files from iTunes, phones and YouTube rips match Apple.

### WP5. Tier D: Opus

- Ogg Opus and CAF Opus, with the pre-skip and the output gain from the header.
- Large, because SILK and CELT are both needed. Schedule after WP4, and only if D1 keeps Opus in scope.

### WP6. Conversion on every platform

Conversion is separate from playing. It needs encoders:

| Output | Windows and Linux | Notes |
| --- | --- | --- |
| WAV, AIFF | Native | Easy; use the existing writers and add tests |
| FLAC | Native encoder | Medium; the decoder is already here, so round-trip tests are cheap |
| ALAC in M4A | Native encoder | Medium; shares the MP4 writer with AAC |
| MP3 | zig-mp3 encoder, or a library | Quality must be compared with LAME before it is offered (see [NATIVE_FEATURES.md](NATIVE_FEATURES.md#files-and-devices)) |
| AAC in M4A | Decision D3 | Encoder is the hardest part; may stay Mac-only for a long time |
| Ogg Vorbis, Opus | Decision D3 | Encoders are large |

- Add a **Convert** command that takes a file or folder, writes WAV, AIFF, FLAC or ALAC, copies the tags it reads, and names any file it cannot read.
- Add the same command to the Mac app, so that conversion is one path on every platform.
- **Done when:** a converted file decodes back to the same samples (lossless formats), and the MP3 or AAC output is compared with the Mac's encoder on the corpus.

### WP7. Long files and memory

- Stream every reader (WP1). The Mac path loads whole files today, and the README's twelve-minute limit comes from that. Decide whether the limit stays after streaming.
- Test an hour-long file on the smallest Linux target in [HARDWARE.md](HARDWARE.md) with the `--frames` values in [PLATFORMS.md](PLATFORMS.md).
- **Done when:** memory of a one-hour stereo file stays under an agreed bound, and playback has no dropouts on the reference box.

### WP8. Picker, docs and messages

- The file picker on Windows and Linux shows only what the player can read, or marks the rest. It is in `ui.zig` and `sound.zig` (`isSound`).
- Update the claims in README.md line 148 and USER_MANUAL.md line 172, which do not name the platforms.
- Update [PLATFORMS.md](PLATFORMS.md) "What does not work there" after each tier lands.
- Correct the effort rating for "MP3 on Windows and Linux" in [NATIVE_FEATURES.md](NATIVE_FEATURES.md) (now listed as Small; it is WP3 and is not small).

### WP9. Hardware and real-world testing

- Owner runs the Windows player and the Linux player on real machines with a real library and real MP3, AAC and FLAC files.
- Report playback start, length and dropouts. Nothing in this plan is verified on a real device until this step.

## 5. Order and rough size

| Step | Work | Size | Depends on |
| --- | --- | --- | --- |
| 0 | WP0 corpus and harness | Small–medium | Decision D1 |
| 1 | WP1 reader interface and streaming | Medium | WP0 |
| 2 | WP2 CAF, AU, ALAC, Ogg Vorbis | Medium | WP1 |
| 3 | WP3 MP3 with zig-mp3 | Small–medium | D2, WP0 |
| 4 | WP6 WAV, AIFF, FLAC, ALAC conversion | Medium | WP1, WP2 |
| 5 | WP4 AAC in M4A | Large | D3, WP2 |
| 6 | WP8 picker and docs (in parallel with 2–5) | Small | WP1 |
| 7 | WP6 MP3 and AAC encoders | Medium–large | D3, WP3, WP4 |
| 8 | WP5 Opus | Large | D1, WP4 |
| 9 | WP7 long files | Medium | WP1 |
| 10 | WP9 hardware tests | Ongoing | each step |

Steps 2 and 3 can run in parallel if two people work on it. Step 5 is the longest single item.

## 6. Decisions for the owner

These change the plan. Each has a default, which the plan follows until the owner answers.

- **D1. Scope of "any".** Default: tiers A–D. Tier E stays out, and the picker names it. Alternative: a broader target that includes WMA and Monkey's Audio, which needs far more native work.
- **D2. MP3 decoder.** Default: pin zig-mp3 after the licence check and the corpus comparison in WP3. Alternatives: our own decoder (see [MP3.md](MP3.md) for its state, which is not finished), or minimp3 (C, against the rule of no C of ours).
- **D3. AAC, Vorbis and Opus (decode and encode).** Options:
  1. Write natively in Zig. Keeps the rule. Large, and months of work for AAC.
  2. Use FFmpeg (libavcodec) for these only. Covers every format at once and makes "any" realistic. It is C, is large, and its licence (LGPL or GPL depending on the build) must be checked against the MIT licence of the project. It also needs a build decision for Windows and Linux.
  3. Use the OS: Windows Media Foundation and Linux GStreamer or FFmpeg at run time. No licence problem for the app, and the decoders come with the system, but the sample-accurate start has to be checked on each system and the players depend on what is installed.
  
  Default: option 1 for ALAC, Vorbis and MP3; ask the owner before anything else. A dependency on any of the three needs approval first, as the project's rule says.
- **D4. Encoders.** Default: WAV, AIFF, FLAC and ALAC convert everywhere. MP3 is added when zig-mp3's quality is measured against LAME. AAC, Vorbis and Opus encoders wait for D3.
- **D5. DRM and proprietary formats.** Default: not supported, with a clear message. The project does not circumvent DRM.
- **D6. Memory limit.** Default: stream every reader. Decide whether the twelve-minute limit is kept.
- **D7. Windows recording and MIDI input.** Not in this plan. [NATIVE_FEATURES.md](NATIVE_FEATURES.md) item 9 covers them. Confirm they stay separate.

## 7. Done means

The plan is complete when all of these hold on Windows and Linux:

1. Every file in the corpus for tiers A–C plays, with the start and length of Apple's output, within the stated tolerance.
2. Tier D plays if D1 keeps it in scope.
3. Conversion to WAV, AIFF, FLAC and ALAC works, and the converted lossless files match their sources sample for sample.
4. No file is silent: every file the player cannot read is named with its format.
5. A one-hour stereo file plays without dropouts on the reference Linux box.
6. The picker, README, user manual and [PLATFORMS.md](PLATFORMS.md) say exactly what works.

## 8. Risks

| Risk | Effect | Mitigation |
| --- | --- | --- |
| AAC decoder is large and easy to get subtly wrong | Late start, wrong length, or noise | Corpus first (WP0); compare every group; keep the Mac as the reference |
| Encoder delay differs between encoders, as measured in [MP3.md](MP3.md) | A song shifts when it changes computers | Same rule as the Rekordbox counts; test each first-frame kind |
| Licence of a chosen library clashes with MIT | The app cannot ship that code | Check the licence before pinning; decision D3 |
| Test corpus is too small | Bugs appear only in the owner's library | Owner runs WP9 with real files; ask for a few hard cases |
| "Any" grows without limit | Never finished | D1 is settled first; tier E is named, not silently ignored |
| Windows and Linux decoders drift from the Mac | Same project sounds different | WP0 harness runs on all three platforms in each step |

## 9. Open questions

1. Do you accept the definition in section 1, or should tier E be in scope?
2. Which option in D3 do you want for AAC, Vorbis and Opus?
3. Is the twelve-minute limit on the Mac still wanted once streaming exists?
4. Which real files should go into the corpus first? Two or three from the library that already fail would be the most useful start.
