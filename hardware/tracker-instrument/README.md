# Symbiosis sample instruments for Tracker+

Use `sym-pti` to move a recording, a drum kit or a sliced loop from Symbiosis to a Tracker+ running Community Edition. You can inspect a sample instrument and recover its embedded PCM as a WAV. Work in a new folder and back up your SD card before moving files.

## Build or run

The tool is standalone Zig 0.17.1. It has no runtime dependencies. Run these commands from this source folder.

```sh
zig build-exe main.zig -O ReleaseSafe -femit-bin=sym-pti
zig test main.zig -O ReleaseSafe
./sym-pti --help
```

You can also run `zig run main.zig -- inspect "1 Kick.pti"` directly. No Tracker firmware, device connection or developer kit is needed.

## Four common tasks

**Make a one-shot.** Export a WAV from Symbiosis. The input file stem supplies the default title. Choose a short name if you want one that fits the hardware screen.

```sh
./sym-pti pack "Take 03.wav" "1 Kick.pti" --name Kick --mono --tune -2
./sym-pti inspect "1 Kick.pti"
```

**Make a bank.** Give the files in the order you want them on the Tracker. The command creates a fresh directory with up to 48 one-shots, numbered from 1. For example, these files become `1 Kick.pti`, `2 Snare.pti` and `3 Hat.pti`.

```sh
./sym-pti bank "New kit" Kick.wav Snare.wav Hat.wav
./sym-pti inspect "New kit"/*.pti
```

The files use the Tracker project naming convention. Load one through the instrument browser before moving a whole bank. A bank contains instruments only. It does not create or edit a `project.mt` file. An invalid input stops the batch and identifies the slot. Completed slots remain in the new directory.

**Slice a loop or set sustain points.** Choose one playback mode. Use `--beats N` for equal beat slices, `--slices N` for equal regular slices or `--cues` for regular slices from WAV cue markers. Markers are sorted and the start of the recording counts as the first slice. Use 2–48 distinct starts. A cue must reference the data chunk directly.

```sh
./sym-pti pack Break.wav "4 Break.pti" --beats 16 --stream
./sym-pti pack Hits.wav "5 Hits.pti" --cues
./sym-pti pack Pad.wav "6 Pad.pti" --mode pingpong --loop 12000 60000 --fine 7
```

Loop endpoints are frame numbers at the **source WAV rate**, counting from zero. The second is exclusive. A stereo frame contains one left and one right sample. The tool stores normalized positions on the Tracker's 0–65535 scale. Loop points stay inside the sample bounds. You can use `forward`, `backward` or `pingpong` without explicit endpoints for a whole-sample loop. Volume and pan run from 0 to 100, with defaults of 50. Tune runs from −24 to +24 semitones and fine tuning from −100 to +100 cents. The streaming flag requests the firmware's streaming preference. Available sample memory and firmware settings still apply.

**Recover the audio.** This writes the original embedded PCM as an interleaved 44.1 kHz WAV. Playback settings such as pitch, gain, slice positions and envelopes remain in the PTI.

```sh
./sym-pti extract "4 Break.pti" Recovered.wav
```

## Format and limits

- All destinations must be new. The converter reads local files and never writes to the source. The preset title and automatically generated bank names use at most 31 printable ASCII characters. Unsupported bytes and FAT-reserved punctuation become underscores.
- Input can be mono or stereo, little-endian RIFF WAV at 8–384 kHz, with 8-, 16-, 24- or 32-bit integer PCM or 32-/64-bit IEEE floating point. Standard extensible WAV subtypes are supported. Each file is limited to 256 MiB and must fit in memory alongside its conversion. The limit describes the desktop utility. It says nothing about available RAM on the Tracker.
- Same-rate 16-bit PCM is preserved exactly unless mixed to mono. Rate conversion uses an interpolated Blackman-windowed sinc filter, with wider support for downsampling. Quantization after precision reduction, resampling or mixing uses deterministic triangular dither and keeps digital silence at zero. A warning reports full-scale overshoots. There is no automatic normalization.
- New instruments are version 9. Inspection and extraction cover full-size v8/v9 layouts. The metadata is 392 bytes including a CRC-32 over the first 388 bytes. A zero or omitted checksum is reported as absent. A mismatch triggers a warning. Only the metadata is covered. A metadata-only instrument can be inspected but has no embedded audio to extract.
- There is no channel-count field. Exactly two or four bytes per declared frame select mono or stereo. Stereo is stored as the left plane followed by the right plane. A truncated stereo file missing exactly its right plane cannot be distinguished from a mono instrument.
- The converter follows the [engineering guide](../../Docs/polyend-tracker-plus-zig-dev-guide.md) and pinned CE revision `24e7d40`. The [firmware writer](https://github.com/polyend/tracker-ce/blob/24e7d401c815c6336936ddaae8dbd4f7a5e30388/core/FileManager/fileManagerInstrument.cpp#L781-L805) repeats the major version as its fourth firmware byte. With [this revision's build settings](https://github.com/polyend/tracker-ce/blob/24e7d401c815c6336936ddaae8dbd4f7a5e30388/version.mk), those four header bytes are 1, 2, 0, 1. Its [instrument defaults](https://github.com/polyend/tracker-ce/blob/24e7d401c815c6336936ddaae8dbd4f7a5e30388/core/source/mtStructs.h#L737-L781) use triangle LFOs. The guide's example uses a different firmware tag and leaves the LFO shape at zero.
- An independent check ran the pinned [CE header validator](https://github.com/polyend/tracker-ce/blob/24e7d401c815c6336936ddaae8dbd4f7a5e30388/core/FileManager/instrumentFileValidation.cpp) on 128 generated instruments, including a 48-slot bank. The unit tests also cover planar order, malformed chunks, clipping, checksums, exact PCM recovery, antialiasing and cue placement. Physical-device playback remains unverified.

## Sharing

This is an independent Zig implementation. No firmware, factory engine, external validator, commercial patch or sample library is bundled. Use recordings you have permission to share. Keep the [Symbiosis license](../../LICENSE) with its source. If you add upstream code, review the [Tracker Community Edition license](https://github.com/polyend/tracker-ce/blob/24e7d401c815c6336936ddaae8dbd4f7a5e30388/LICENSE) and [third-party notices](https://github.com/polyend/tracker-ce/blob/24e7d401c815c6336936ddaae8dbd4f7a5e30388/NOTICE.md) for that code before redistribution.
