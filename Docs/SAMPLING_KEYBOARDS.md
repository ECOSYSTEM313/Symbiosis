# Sampling keyboards and Sample Keys E1

What the well-known sampling keyboards did well, what players miss in them, and what
Sample Keys E1 takes from that. The second half is about the open formats it reads and the
free packs it was tried with. None of those packs is part of Symbiosis.

## What others do

| Instrument | Sound | Voices | Worth keeping |
| --- | --- | --- | --- |
| Fairlight CMI | 8 bit, its clock follows the key | 8 | The page that shows the sound as a picture |
| E-mu Emulator II | 8 bit companded, 27.7 kHz, analog 24 dB filter | 8 | Strength of touch moves the filter, not only the level |
| E-mu Emax, Emax II | 10 to 42 kHz, later 16 bit | 8, 16 | Finds loops by itself |
| Ensoniq Mirage | 8 bit, analog 24 dB filter | 8 | Rough sound as a choice |
| Ensoniq EPS, ASR-10 | 13 bit, later 16 bit | 12 to 31 | Loads while it plays, pressure for each key |
| Akai S612, S900, S1000 | 12 bit, later 16 bit | 6, 8, 16 | One sound and go; later key groups and FIND for loops |
| Roland S-50, S-760 | 12 bit, later 16 bit | 16, 24 | Several sounds on one key by strength |
| Casio SK-1 | 8 bit, 9.38 kHz | 4 | One button to record, then play |
| Korg DSS-1 | 12 bit, fewer bits by choice | 8 | Few bits as an effect |
| Nord Wave 2 | Samples beside synthesis | 48 | Large direct knobs, no menus |
| teenage engineering OP-XY | Short samples | 24 | Loop until the key goes up |
| Live Simpler, Quick Sampler, Kontakt, Decent Sampler | Software | Many | Drag and drop, tuning by listening, layers |

Players praise strength of touch that moves more than the level, character, portamento and
one-touch recording. They miss strength zones, sounds that keep their length, instruments
made from their own files and loops that are found for them. Three lessons shaped E1:

- Show which key was found and where the loop is, so that a mistake can be seen.
- Always offer the next best loop. The one that fits best is not always the nicest.
- Say when no clear pitch was heard, and do not invent one.

The layout borrows two ideas and no panel: the large display with soft keys and six big
knobs below it, as on the Yamaha EX5, and the purple and blue top with playful colors of
the Ensoniq Fizmo.

## What E1 does

- **One sound:** it is tuned by listening, to the cent, trimmed and looped.
- **Many sounds or a folder:** each finds its keys by its name, by what its file says or by
  its pitch. Strengths in the names become layers.
- **Three ways to play other keys:** faster and slower as tape, with the same length, or
  with the same length and the same vowels.
- **Nine characters:** the converters that Wolf 16 has modelled, and a clean reader that
  does not fold high notes back.
- **Zones:** up to 512, with keys, strengths, root, cents, gain, side, loop, four layers
  that sound together, and sounds on the same keys that take turns.
- **REC:** waits for the first note, finds its key and adds it. A few notes in a row make a
  whole instrument.

## Formats

| Format | In | Out | What is left out |
| --- | --- | --- | --- |
| WAV, AIFF, FLAC and what else the system reads | yes | WAV inside the other two | |
| SFZ | yes | yes | Sounds at the end of a key, key switches beyond the first way to play, controllers that choose sounds, effects, generated waves |
| `.multisample` (Bitwig, PreSonus) | yes | yes | Select parameters, reverse |
| SF2, SF3, DLS, Decent Sampler | not yet | | |

Everything is written for Symbiosis in Zig, from the public descriptions of the formats:
[SFZ](https://sfzformat.com/) and
[multisample](https://github.com/bitwig/multisample). Instruments live in memory, up to
about 240 MB. A larger one gets fewer strengths, and a line says how many were left out.
Each sound can have 30 seconds.

## Free packs for testing

These were downloaded to try the readers, and are neither in the repository nor in the app.

| Pack | Format | Size | Licence |
| --- | --- | --- | --- |
| [FreePats FM piano 2](https://github.com/freepats/fm-piano2) | SFZ, FLAC | 9 MB | CC0 |
| [FreePats synth bass 1](https://github.com/freepats/synth-bass-1) | SFZ | 1 MB | CC0 |
| [FreePats synth bass 2](https://github.com/freepats/synth-bass-2) | SFZ | 3 MB | CC0 |
| [FreePats upright piano KW](https://github.com/freepats/upright-piano-KW) | SFZ | 32 MB | CC0 |
| [Toy Xylophone](https://github.com/bitwig/multisample) | `.multisample` | small | MIT, as its repository |
| [VSCO 2 Community Edition](https://github.com/sgossner/VSCO-2-CE) | SFZ, WAV | 2.3 GB, only one flute was fetched | CC0 |
| [AKWF](https://github.com/KristofferKarlAxelEkstrand/AKWF-FREE) | WAV with one cycle each | 842 MB, only four waves were fetched | see its page |
| [Salamander grand piano](https://github.com/sfzinstruments/SalamanderGrandPiano) | SFZ | 713 MB, only its text was fetched | CC BY |

### What came of it

- **FM piano, both basses and the flute:** all sounds lie where the file says. E1 heard the same pitch as the file for each of them, within 7 cents.
- **Upright piano:** 66 sounds in two strengths, 34 of them with loops. E1 heard a pitch in 56 of them, and was wrong about one of the highest (F#7). The reader keeps what the file says, so that does no harm here.
- **Toy Xylophone:** all nine sounds are there. Its bars ring about two octaves above the keys that the file gives them, and some are far out of tune, as toys are.
- **AKWF:** the waves say nothing about their key. E1 tunes such a wave by its length and loops all of it.
- **Salamander and the other VSCO instruments:** not tried, as their sounds were not fetched.

Sixteen notes at once take 3 to 4 % of one core of an M3 Pro, and 5 to 7 % with **Same length**.

## Not built

SF2 and its relatives, reading long sounds from the disk while they play, sounds for the end
of a key, key switches, and a library of our own.
E1 is not among the plug-ins for other programs, as it could not load a sound there.

## Sources

- [Fairlight CMI, Sound On Sound](https://www.soundonsound.com/reviews/fairlight-cmi-retrozone)
- [E-mu Emulator II, Sound On Sound](https://www.soundonsound.com/reviews/emu-systems-emulator-ii)
- [Ensoniq Fizmo, Sound On Sound](https://www.soundonsound.com/reviews/ensoniq-fizmo)

Figures without a link come from owner's manuals. How most of the old instruments changed
their pitch inside could not be confirmed, so E1 claims no exact copy of any of them.
