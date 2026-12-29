# Symbiosis DJ

The DJ view uses ordinary Symbiosis audio tracks and the system's audio decoders. A deck can play a local record through the same effects, sends and rack connections as other tracks. The Relay design documents in this folder describe earlier standalone prototypes.

See [DJ decks](../../README.md#dj-decks) for the controls, mixer, controller setup and remix workflow.

## Live audio and editing

- The DJ tab creates ordinary audio strips on demand. The six letters stay with their tape modules when tracks move. Deck audio joins the strip before the inserts. Headphone cue uses the dry recording and the first control room cue bus. The crossfader only changes the live deck contribution.
- `deck.zig` publishes source changes and controls from the interface to the callback. A short fixed queue carries gestures. Inputs from the previous song have an obsolete serial number. On overflow the deck releases held gestures. The interface reclaims retired recordings after the audio thread is done.
- The native-speed path uses vector operations followed by a scalar tail. Key lock uses the spectral stretch of audio clips in [`stretch.zig`](../rack/stretch.zig) of the rack, one window of 4,096 frames at a time. Both sides and all separated stems share its phases, and attacks keep their own speed. The overview caches 1,024 peak pairs per deck. Decoding, analysis and file writes stay outside the audio callback. These choices apply the [optimization notes](../../Docs/Optimization.md) to the performance path.
- `src/app/decks.zig` makes source-backed clips and aligned timeline blocks. `print.zig` instead holds 14 seconds of the post-master signal once DJ has been opened. A reader copies the last eight whole beats from atomic stereo frames. It rejects a missed interval, overwritten window or project change. The recording writer stores the result on a new track.
- Projects use format 16 for deck strips. A deck opens paused and with headphone cue off. Format 15 adds expressive MIDI. Projects that use neither feature continue to use the earliest format that can store their content.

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

Use **FOLDERS** in the library or **⌘, → DJ Music** to register collection folders on this Mac. Symbiosis checks all their subfolders on the first DJ visit in a session, when the list changes and on **RESCAN**. It skips hidden entries, symbolic links, apps and library packages. A folder dropped directly on **LIBRARY** imports only the files immediately inside it and can add them to the selected crate.

The directory worker passes results to the library in batches. Overlapping paths do not duplicate tracks or reset preparation. Removing a folder stops scanning it and leaves existing records intact. Removing an individual track saves its path in the optional `excluded` list in `DJ Library.json`. Automatic scans skip it until a manual import or relink brings it back. Older builds may be unable to read a library with this field.

If a file was incomplete or unavailable during analysis, restore it and click **RESCAN**. Each scan retries unfinished records once, even with overlapping folders. Use **ANALYZE** to check an already analyzed file again.

If you move or rename a prepared song, select its original library entry, press **RELINK** and drop the moved file. If a scan already found the new path, Symbiosis can combine the entries when both analyses identify the same recording and the new entry has no manual edits. The original ID, beat grid, cues, tags, rating and crate pins stay together. Eject the new entry from any deck first. If both entries have edits, Symbiosis leaves both intact. Only if you want to discard the new entry’s preparation, **REMOVE** it and repeat **RELINK** on the original.

One decoder handles records in the background, prioritizing pending deck loads over the next analysis job. It keeps the loaded audio in memory and reports an error for records beyond the rack's twelve-minute limit. It never writes tags to the audio file. Library saves use the same temporary-file replacement as project saves. The autosave worker writes a snapshot while the collection remains editable. Changes made during that write wait for the next snapshot.

[`beatmap.zig`](../rack/beatmap.zig) of the rack finds the beats, as it does for audio clips. It listens for kick, snare and highs apart from each other, follows the beat through the record and looks for the first beat of the bar. A steady record gets a tempo and a first beat. One that drifts also gets `pins` in the library, each with a frame of the record and where it is in even time. The deck reads speed, phase, loops and jumps from them. A manual correction survives a fresh analysis.

Where that is not sure enough, `beats.zig` guesses. It measures rises in stereo RMS, tests tempos from 60 to 180 BPM, then refines the strongest period and fits aligned attacks over the whole record. That estimate assumes steady tempo and can land at half or double speed. It does not identify the first beat of a bar.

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

`zig build test-app -- "DJ"` runs the integrated tests, including background WAV loading, superseded deck loads, relinking, search and persistence. The standalone tests cover synthetic click grids, isolated triads, silence, malformed data, stretch duration and phase, and the original controller primitives in `controls.zig`. Real-world accuracy and listening quality depend on the material.

On macOS a separate smoke check reopened a six-deck project with WAV, AIFF, FLAC, MP3, M4A and CAF test signals at 44.1 and 48 kHz. The tracks also passed through the library worker. Codec availability depends on the system decoder. For a hardware rehearsal, monitor Cue 1 on a separate output, move the crossfader end to end, release a held jog while switching pairs and check the audio panel for missed deadlines. Compare a printed passage with the master on headphones.

The original prototype consulted Mixxx's [beat analyzer](https://github.com/mixxxdj/mixxx/blob/main/src/analyzer/analyzerbeats.h) and [key analyzer](https://github.com/mixxxdj/mixxx/blob/main/src/analyzer/analyzerkey.h) interfaces for module separation.
