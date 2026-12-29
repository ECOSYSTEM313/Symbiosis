# Inspect Tracker patterns

Use the `.mtp` files in a project's `patterns` folder. For example, open Terminal in the extracted Mac tools folder and use the following commands. Replace the quoted paths with your own.

```sh
./symbiosis-pattern inspect "My Project/patterns/pattern_01.mtp"
./symbiosis-pattern check "My Project/patterns/"*.mtp
./symbiosis-pattern tsv "My Project/patterns/pattern_01.mtp" overview.tsv
```

**Inspect** shows each track's active length, note count, stop count, cells with either FX type set and notes stored past that track's active length. **Check** continues through all paths. Exit status 1 indicates at least one failure, 2 means invalid arguments and 0 means all requested operations succeeded. **TSV** creates a new file exclusively and never overwrites a previous export. The source patterns are read-only.

Every track exports all 128 stored steps. Track and step numbers are one-based. Filter on `active=1` for the playing region. A pitch of 0 is valid. Codes −1, −2, −3 and −4 mean empty, fade, cut and off respectively. Instrument numbers, effect IDs and their values remain raw. Version 6 adds signed volume and micromove bytes, with −1 as their default. Those two columns stay blank for earlier versions. No project, instrument library or sound is inferred.

## What is checked

The tool requires a KS or PM signature, pattern type 2, a consistent four-byte structure version, an exact supported length and at most 128 steps per track. Sizes include the four bytes for CRC-32.

| Version | Step bytes | 8 tracks | 12 tracks | 16 tracks |
| --- | --- | --- | --- | --- |
| 1–5 | 6 | 6,184 | 9,260 | 12,336 |
| 6 | 8 | 8,232 | 12,332 | 16,432 |

A nonzero CRC must match the preceding bytes. `CRC verified` means it matched. `CRC zero` and `CRC omitted` mean the content is **unverified**. Only legacy files can omit the final word, and the declared size must still include it. The inspector applies extra header and checksum checks beyond the firmware's layout check. Validation cannot establish that a particular device will play all effects or that the referenced samples exist.

The byte layout follows the [Community Edition size checks](https://github.com/polyend/tracker-ce/blob/24e7d401c815c6336936ddaae8dbd4f7a5e30388/core/include/patternFileValidation.h), [sequencer structures](https://github.com/polyend/tracker-ce/blob/24e7d401c815c6336936ddaae8dbd4f7a5e30388/core/source/mtSequencer.h#L307-L350) and [pattern header writer](https://github.com/polyend/tracker-ce/blob/24e7d401c815c6336936ddaae8dbd4f7a5e30388/core/source/mtSequencer_patternEdit.cpp#L1390-L1408). Tests use synthetic buffers. No real Tracker SD card was used for this build.

## Standalone build

From the source root, use Zig 0.17.1 on your host platform.

```sh
zig test hardware/tracker/pattern.zig
zig build-exe hardware/tracker/pattern.zig -O ReleaseSafe -femit-bin=symbiosis-pattern
```

On macOS, run `python3 hardware/tracker/package.py` for both universal binaries, both guides and their sources in `zig-out/Symbiosis-Tracker-macOS.zip`.
