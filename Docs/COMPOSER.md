# Composer: the whole song as sheet music

Research of 31 December 2026. Built so far: one row stacked, to look at and to edit, as **ROLL** and **NOTES** on the ROW page ([Guide](GUIDE.md#the-whole-row-stacked)). Next is PDF export per instrument. The rest is not built.

The wish: in the session view, see all MIDI clips merged into one scrollable score, export it as PDF, the full score or one instrument at a time, and have a theory sidebar that turns our music knowledge into a library of lessons and exercises, with tablature.

## What is there already

| Piece | Where | What it does |
| --- | --- | --- |
| Engraver | [theory/write.zig](../src/theory/write.zig) | Notes as played become notes as written: grid per beat, triplets, voices, ties, rests, beams, stems, accidentals, drum staff |
| Score editor | [app/ui/score.zig](../src/app/ui/score.zig) | One clip as one long line, editable |
| Whole song | [app/papers.zig](../src/app/papers.zig) | `collectFrom(.timeline)` merges every MIDI track of the Timeline into parts, with chords, tempo changes and meter changes (MusicXML writes only one meter so far) |
| Files | [theory/xml.zig](../src/theory/xml.zig), [theory/midi.zig](../src/theory/midi.zig) | MusicXML and MIDI, in and out |
| Music signs | [tools/signs.py](../tools/signs.py) | Baked from Bravura, whose [licence](../src/app/assets/SIGNS-LICENSE.txt) is in the app |
| Theory | [chrono/engines/harmony/catalog.zig](../src/chrono/engines/harmony/catalog.zig), [theory](../src/theory) | 38 scales, 75 chord formulas, 118 progressions, naming and spelling in a key, chord suggestions, voice leading |
| Words | [words](../src/words) | Lyrics on notes |

So import, merging and MusicXML export of a whole Timeline work today. A user can already open that file in MuseScore and print it.

## What is missing

1. **Pages.** The score has no systems, line breaks, pages, margins or titles.
2. **Alignment between parts.** Each part is engraved alone. A full score needs one width for each moment, shared by all staves, so that beat 3 stands under beat 3.
3. **PDF.** There is none.
4. **A score from the grid.** The merge reads the Timeline, or one clip. Grid clips have no order in time.
5. **One meter.** The engraver takes one meter for a part. The Timeline can change it.
6. **Instruments.** A part has a name and a drum flag. It has no transposition (B♭ trumpet, E♭ saxophone), range, clef choice or tab tuning.
7. **Tablature.** None.

## Design

### One song, seen all at once

The new view keeps no copy of the music. It reads and writes the clips, as the piano roll, tracker and score do. [sheet_music.md](research/sheet_music.md) set that rule. What belongs to the page only (line breaks, part names, transposition, tab choices) is saved beside the tracks.

It is the counterpart of **CLIP**: where CLIP fills the window with one clip, this fills it with every track on one time axis. It opens from **SESSION**. The piano roll already does a small part of this: its **ROW** button shows the other clips of the row as outlines, and moves and deletes across them.

**Scope**, what is in sight:

| Scope | Shows |
| --- | --- |
| Row | The clips of one row, which play together. A row is a section of the song |
| Song | The Timeline when it has music, and otherwise the rows from top to bottom |

**Lens**, how it is drawn. The same notes and the same selection in each:

| Lens | For |
| --- | --- |
| Roll | One lane for each track, or all on top of each other in track colours, to see clashes and doubled notes |
| Score | One staff or pair of staves for each instrument, with the chords on top |
| Tab | For fretted instruments, under the staff or alone |

### Writing in it

All the notes can be worked on, not only looked at.

- Enter notes on any staff with the mouse or the keys, as in the SCORE tab, or play them in over MIDI.
- Mark across tracks and bars, then move, transpose, copy or delete them together.
- Drawing in an empty place makes the clip for that track and row.
- A clip that goes round several times in a row is written out each time. The repeats are dim, and changing one changes the clip, so all of them follow. A repeat that should differ has to be written out on the Timeline.
- Notes outside the chord or key can be lit up, and a track that leaves the range of its instrument is marked.
- Tracks can be hidden or shown alone, and the rest still plays.

A row's order in the Song scope is top to bottom, with a repeat count for each row (decided 31 December 2026). **THEN** chains are not followed.

### In and out

In: notation typed or clicked on the staff, MIDI played in, MIDI and MusicXML files, and sound turned into notes by Starling. Each of these exists for one clip or one file today. Out: PDF, and the MIDI and MusicXML that exist. Project files of other score programs are not read.

### Layout, then paper

A new layout module in `src/theory`, with no screen code:

1. Engrave each part with `write`, with meter changes added.
2. Make a list of moments across all parts. Give each a width from the shortest value that starts there.
3. Fill systems with whole bars, justify them, and fill pages.
4. Return drawing commands: lines, signs at positions, beams, slurs and text.

The screen and the PDF draw the same commands, so what is seen is what is printed. The layout can be tested without a window.

**PDF:** our own writer in Zig. It needs lines, filled paths, text and pages, with no library. The signs need outlines, and today we only have pixel masks. `tools/signs.py` can also bake outlines from Bravura. That needs the Python package fontTools on the machine that bakes, not in the app.

**Parts:** the same layout with one part, its transposition applied, and long rests joined ("8 bars"). Export offers the full score, chosen parts, or every part as its own file.

### Tablature

A string and fret for each note, chosen over the whole phrase at once, so that the hand moves little. [theory/voices.zig](../src/theory/voices.zig) solves the same kind of problem for keyboard voicings.

- Tunings for guitar, bass, ukulele and mandolin, plus own ones and a capo.
- A note that no string can play is marked. It is never moved to some other fret without a word.
- The user can pin a note to a string, and the rest is worked out around it.
- Tab stands under the normal staff or alone, from the same notes.

### Theory sidebar and lesson library

The sidebar lists what we know: scales, chords, progressions, rhythms. Picking one shows it on a staff, on a keyboard and on a fretboard, and plays it.

A lesson is a small recipe, not a stored picture:

```
scale: dorian    key: D    instrument: guitar (standard)
pattern: in thirds, up and down    octaves: 2    tempo: 60 to 100    tab: yes
```

From a recipe the app makes notes, and the same layout prints them. So a lesson can be moved to another key or instrument with one click. Recipes are a few lines each, so a library of hundreds is small and easy to share.

- **Exercises:** scales straight, in thirds and in groups of four; arpeggios and inversions; progressions with voice leading; rhythm reading.
- **From your song:** a lesson for one instrument from a passage that you mark.
- **Modules:** a lesson sheet is a row of blocks (text, staff, tab, chord diagram, keyboard) that can be moved and repeated.
- **Into the song:** drag a lesson to a track and it becomes a clip.

## Order of work

| Step | Result |
| --- | --- |
| 1 | Layout of many parts, as one long scroll and as pages, with tests |
| 2 | The all-notes view: Row and Song, Roll and Score lenses, read and scroll |
| 3 | Writing in it: enter, mark and move across tracks |
| 4 | PDF writer and sign outlines: full score and parts |
| 5 | Instruments: transposition, range, clefs |
| 6 | Tablature |
| 7 | Theory sidebar and lesson library |

Step 2 is the first one that can be tried by hand, and step 4 the first that gives paper.

## Limits to expect

Engraving as good as MuseScore or Dorico is years of work. A first version should print clear parts that a musician can play from. These are left for later: slurs that avoid collisions, grace notes, repeats and codas, hairpins, cross-staff beams, more than two voices on a staff, and tuplets other than triplets.

Played MIDI does not say what was meant. Spelling, voices and the split between hands are guesses, so the page needs ways to correct them.

## Sources and licences

MuseScore is under the GPL. Symbiosis is under MIT. We can learn from how MuseScore behaves and read its handbook, but take no code, and need not read its source. MusicXML is the way between the two.

The notes on the old web app (ScoreFlow) are useful as a list of mistakes to avoid: three score models that did not agree, MIDI import that lost timing and chords, tab that fell back to string 1 fret 0, and an export button connected to nothing. Its parts for web servers and collaboration do not apply here.
