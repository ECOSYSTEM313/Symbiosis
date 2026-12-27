# Symbiosis DJ

The DJ view uses ordinary Symbiosis audio tracks and the system's audio decoders. A deck can play a local record through the same effects, sends and rack connections as other tracks. The Relay design documents in this folder describe earlier standalone prototypes.

## Record preparation

`library.zig` keeps the DJ's collection separate from projects. Entries have stable IDs, source paths, eight cue positions in source seconds, a beat grid, a five-star rating and membership in up to eight crates. Relinking a moved record keeps this preparation. Removing an entry leaves the audio file alone.

A library search combines space-separated terms. Search is case-insensitive for ASCII. Each additional term narrows the results.

| Search | Matches |
| --- | --- |
| `warehouse` | File paths or tags containing the word |
| `rating:4` | Four or five stars |
| `bpm:119-124` | Known tempos in this range, including the endpoints |
| `key:Am` or `key:8A` | A minor |
| `near:1A` | 12A, 1A, 2A or 1B on the Camelot wheel |
| `tag:warm rating:3` | Tags containing “warm” and three or more stars |

The library API also accepts a saved filter for each crate. Changing a rating, tag or tempo changes the results of a saved filter. Manually pinned records remain members. Empty rules leave only pinned records.

The directory worker lists local audio files directly inside the chosen folder. One decoder handles records in the background, prioritizing pending deck loads over the next analysis job. It keeps the loaded audio in memory and reports an error for records beyond the rack's twelve-minute limit. It never writes tags to the audio file. Library saves use the same temporary-file replacement as project saves. The autosave worker writes a snapshot while the collection remains editable. Changes made during that write wait for the next snapshot.

`beats.zig` measures rises in stereo RMS, tests tempos from 60 to 180 BPM, then refines the strongest period and fits aligned attacks over the whole record. The estimate assumes steady tempo and can land at half or double speed. It does not identify the first beat of a bar. A manual correction survives a fresh analysis.

`key.zig` samples up to 64 half-second windows. A Hann window and a bank of Goertzel filters measure the pitch classes across MIDI notes 36–95. Each SIMD group evaluates four filters. The strongest major or minor triad provides a key and Camelot code when there is enough evidence. Ambiguous records can have no result. Check records by ear, especially when the harmony changes or the recording has drifted out of tune.

## Offline WAV utility

From the repository root, use Zig 0.17.1. The utility uses only the Zig standard library.

    zig test src/DJ/tests.zig
    mkdir -p zig-out
    zig build-exe src/DJ/main.zig -O ReleaseFast -femit-bin=zig-out/relay
    zig-out/relay analyze input.wav > analysis.json
    zig-out/relay grid input.wav 128 0.137 > corrected.json
    zig-out/relay stretch input.wav slower.wav 1.25

The utility reads standard mono or stereo PCM16 RIFF WAV at 8–96 kHz on little-endian machines. The input limit is 1 GiB. A grid correction sets the BPM and first beat in seconds in the JSON output. Stretch writes a new file and refuses to replace an existing one. Extra metadata chunks do not carry over.

`stretch.zig` implements offline stereo WSOLA with 20 ms hops, a shared alignment lag and raised-cosine crossfades. Set the duration ratio to the original BPM divided by the target BPM. For 120 to 128 BPM, use 0.9375. The range is 0.5–2, and a speed change needs about 80 ms of input. Check transients and cue positions by ear after changing duration.

## Verification

`zig build test-app -- "DJ."` runs the integrated tests, including background WAV loading, superseded deck loads, relinking, search and persistence. The standalone tests cover synthetic click grids, isolated triads, silence, malformed data, stretch duration and phase, and the original controller primitives in `controls.zig`. Real-world accuracy and listening quality depend on the material.

The original prototype consulted Mixxx's [beat analyzer](https://github.com/mixxxdj/mixxx/blob/main/src/analyzer/analyzerbeats.h) and [key analyzer](https://github.com/mixxxdj/mixxx/blob/main/src/analyzer/analyzerkey.h) interfaces for module separation.
