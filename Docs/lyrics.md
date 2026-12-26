# **MEGA Lyric — Poetry-Aware Songwriting & Vocal Sequencing Engine in Zig**

This should become an entirely new composition lane inside our DAW: a **poetically aware text editor that understands syllables, phonetics, rhyme, poetic meter, musical rhythm, melody and vocal performance.**

Rather than treating lyrics as static annotations attached to MIDI notes, we should treat language as another sequencable musical asset.

Imagine combining a professional poetry editor, a rhyming dictionary, a musical score editor, a vocal production workstation and Ableton's clip-based workflow.

The songwriter could write an entire poem, analyze its rhythmic structure, synchronize its syllables to a melody, rearrange verses alongside audio clips, and eventually send the composition into our physical vocal synthesizer and vocoder engines.

# **Part I — The lyric lane**

## **1. DAW arrangement integration**

Proposed arrangement view with independent lyric clips, song sections and recorded vocal takes.

Lyric clips should support the same editing operations as MIDI and audio clips: move, duplicate, split, consolidate, loop, stretch, launch, transpose their linked melody and create alternate versions.

A lyric clip can exist before any melody has been written. Likewise, a melody can exist before lyrics are assigned.

## **2. Five interconnected editing environments**

| Workspace             | Purpose                                               |
| --------------------- | ----------------------------------------------------- |
| **Lyric Studio**      | Full poetic text editor                               |
| **Lyric Timeline**    | Lyrics aligned with arrangement clips                 |
| **Lyric Roll**        | Individual syllables positioned against musical time  |
| **Lyric Score**       | Traditional notation with lyrics beneath notes        |
| **Lyric Performance** | Recording, pronunciation, phrasing and vocal delivery |

All five should share one authoritative lyric document.

# **Part II — Software research targets**

There are several distinct categories of software whose capabilities we should combine.

| Software      | Engineering concepts to investigate                  |
| ------------- | ---------------------------------------------------- |
| MasterWriter  | Rhymes, phrases, synonyms and songwriting vocabulary |
| RhymeZone     | Phonetic rhyme discovery                             |
| Rhymer        | Multiple rhyme classifications                       |
| LyricStudio   | Context-aware songwriting suggestions                |
| Songcraft     | Song structure, lyrics and chords                    |
| Hookpad       | Harmonic and melodic composition                     |
| MuseScore     | Syllable-to-note notation                            |
| Dorico        | Lyric spacing, melisma and engraving                 |
| Sibelius      | Professional vocal notation                          |
| Logic Pro     | Integrated lyric and score workflows                 |
| Synthesizer V | Phoneme timing and singing synthesis                 |
| Vocaloid      | Syllable-based vocal sequencing                      |
| OpenUtau      | Phoneme mapping and voice synthesis                  |
| Melodyne      | Note and syllable-level vocal editing                |
| RePitch       | Vocal pitch and timing manipulation                  |
| VocAlign      | Performance alignment                                |
| ELAN          | Time-aligned linguistic annotation                   |
| Praat         | Phonetic and acoustic analysis                       |
| Audacity      | Time-aligned label tracks                            |
| Obsidian      | Linked writing documents and organization            |

These are research references rather than a freshly verified audit of their current feature sets.

# **Part III — Master feature inventory**

## **3. Poetry and songwriting capabilities**

| Category       | Features                                                 |
| -------------- | -------------------------------------------------------- |
| Syllables      | Automatic counting, boundaries, manual overrides         |
| Phonetics      | IPA, ARPABET, pronunciation alternatives                 |
| Stress         | Primary, secondary and unstressed syllables              |
| Rhyme          | Perfect, slant, internal, multisyllabic and mosaic       |
| Meter          | Iambic, trochaic, anapestic, dactylic and free verse     |
| Structure      | Verse, chorus, bridge, refrain, pre-chorus               |
| Poetic devices | Alliteration, assonance, consonance, repetition          |
| Vocabulary     | Synonyms, antonyms, related words, rhyme suggestions     |
| Semantics      | Themes, imagery, metaphor and emotional direction        |
| Musical fit    | Syllables per beat, stress alignment and phrase duration |
| Vocal fit      | Breath points, sustained vowels, consonant density       |
| Performance    | Rap, spoken word, singing, chanting and vocoding         |
| Arrangement    | Linked lyric clips and reusable refrains                 |
| Editing        | Version history, alternate lines, annotations            |
| Collaboration  | Comments, songwriter credits and revisions               |
| Export         | LRC, SRT, WebVTT, MusicXML, MIDI lyrics, plain text      |
| Synthesis      | Phoneme events for native vocal instruments              |

# **Part IV — Interactive poetry editor prototype**

## **4. Syllable-aware writing environment**

The editor should provide immediate visual feedback without forcing the songwriter to conform to rigid poetic rules.

### **MEGA Lyric Studio**

Verse 01

Target syllables per line

8

01

7/8

A

through 1

the 1

city 2

through 1

the 1

night 1

02

7/8

A

we 1

become 2

electric 3

light 1

03

7/8

B

every 2

shadow 2

fades 1

away 2

04

7/8

B

we 1

are 1

waiting 2

for 1

the 1

day 1

&#x20;Add line

Rhyme scheme

Tempo

128 BPM

Quarter-note beats per line

24816

Total syllables

# **28**

Estimated rhyme scheme

# **AABB**

Section duration

## **7.50 sec**

Average syllables/sec

## **3.73**

Export lyric clip dataEditable prototype using a small pronunciation lookup and heuristic syllable and rhyme detection. The production version should use a phonetic dictionary rather than spelling-based estimates.

# **Part V — Native text editor architecture**

## **5. A specialized writing document**

Unlike an ordinary text editor, every linguistic element should have a stable identity.

```plaintext
Song
 ├── Theme and creative notes
 ├── Verse 1
 │    ├── Stanza
 │    │    ├── Line
 │    │    │    ├── Word
 │    │    │    │    ├── Syllable
 │    │    │    │    │    └── Phoneme
 ├── Chorus
 ├── Verse 2
 ├── Bridge
 └── Alternate lyrics
```

The underlying text should use UTF-8. Cursor movement and selection should respect Unicode grapheme boundaries rather than individual bytes.

For the native Zig implementation:

| Component                | Architecture                           |
| ------------------------ | -------------------------------------- |
| Text storage             | Piece table or rope                    |
| Editing                  | Command-based undo and redo            |
| Text shaping             | HarfBuzz                               |
| Font rendering           | FreeType and GPU glyph atlas           |
| Unicode                  | Grapheme and word segmentation         |
| Linguistic analysis      | Incremental background processing      |
| Pronunciation dictionary | Immutable indexed asset                |
| Musical alignment        | Stable syllable and note IDs           |
| Rendering                | Virtualized text and timeline geometry |

Editing one word should only invalidate the affected linguistic analysis, not reanalyze the entire song.

## **6. Native linguistic document types**

```zig
pub const TextSpan = struct {
    start_byte: u32,
    end_byte: u32,
};

pub const Stress = enum(u8) {
    unstressed,
    primary,
    secondary,
    unknown,
};

pub const Syllable = struct {
    id: u64,
    word_id: u64,

    text: TextSpan,

    phoneme_start: u32,
    phoneme_count: u16,

    stress: Stress = .unknown,

    manual_override: bool = false,
};

pub const Word = struct {
    id: u64,

    text: TextSpan,

    syllable_start: u32,
    syllable_count: u16,

    pronunciation_id: ?u32 = null,
};

pub const LyricLine = struct {
    id: u64,

    text: TextSpan,

    word_start: u32,
    word_count: u32,

    syllable_count: u32,

    rhyme_group: ?u16 = null,
};
```

Text spans are derived indices. Stable IDs and edit-aware anchors should preserve musical links when text is inserted or removed.

# **Part VI — Phonetic mathematics**

## **7. Phonemes rather than spelling**

English spelling is not a reliable representation of pronunciation.

Consider:

| Word     | Pronunciation         | Syllables |
| -------- | --------------------- | --------- |
| Light    | L AY1 T               | 1         |
| Night    | N AY1 T               | 1         |
| Electric | IH0 L EH1 K T R IH0 K | 3         |
| Music    | M Y UW1 Z IH0 K       | 2         |
| Through  | TH R UW1              | 1         |
| Though   | DH OW1                | 1         |
| Thought  | TH AO1 T              | 1         |

A phonetic dictionary allows the editor to understand why words rhyme even when their spelling differs.

I would initially support ARPABET for efficient internal English-language processing and IPA for human-readable pronunciation.

## **8. Native phoneme representation**

```zig
pub const PhonemeKind = enum(u8) {
    vowel,
    stop,
    fricative,
    affricate,
    nasal,
    liquid,
    glide,
    silence,
};

pub const Phoneme = struct {
    symbol_id: u16,

    kind: PhonemeKind,

    stress: Stress = .unknown,

    voiced: bool = false,
    syllabic: bool = false,
};
```

A phoneme library should additionally store articulatory features:

| Feature               | Examples                          |
| --------------------- | --------------------------------- |
| Place of articulation | Bilabial, dental, alveolar, velar |
| Manner                | Stop, fricative, nasal            |
| Voicing               | Voiced or unvoiced                |
| Vowel height          | Close, mid, open                  |
| Vowel backness        | Front, central, back              |
| Lip rounding          | Rounded or unrounded              |
| Nasality              | Oral or nasal                     |

These features become useful for rhyme similarity, singing synthesis and physical vocal-tract modeling.

# **Part VII — Syllable detection**

## **9. Dictionary-based syllable counting**

In standard ARPABET dictionary pronunciations, stressed and unstressed vowel phonemes identify syllable nuclei.

\\[ N\_{\mathrm{syllables}}= \sum\_{i=1}^{N}\mathbf1[p_i\text{ is a syllable nucleus}] \\]

```zig
pub fn countSyllables(
    phonemes: []const Phoneme,
) usize {
    var count: usize = 0;

    for (phonemes) |p| {
        if (p.syllabic)
            count += 1;
    }

    return count;
}
```

The dictionary importer would mark vowel nuclei as syllabic.

This is more reliable than counting vowel letters, although syllabic consonants, dialects and alternative pronunciations require additional handling.

## **10. Syllable structure**

A syllable can be decomposed into:

\\[ S=O+N+C \\]

Where:

- \\(O\\) is the onset.
- \\(N\\) is the nucleus.
- \\(C\\) is the coda.

The vowel nucleus is normally the sustained portion when singing the syllable.

This decomposition is extremely important for synchronizing lyrics to melody.

# **Part VIII — Advanced rhyme engine**

## **11. Rhyme classifications**

| Type                | Original examples              |
| ------------------- | ------------------------------ |
| Perfect rhyme       | Light / Night                  |
| Slant rhyme         | Shape / Sleep                  |
| Assonance           | Rain / Fade                    |
| Consonance          | Dark / Work                    |
| Alliteration        | Silver skies                   |
| Feminine rhyme      | Motion / Ocean                 |
| Masculine rhyme     | Day / Way                      |
| Multisyllabic rhyme | Creation / Vibration           |
| Internal rhyme      | Bright lights ignite the night |
| Mosaic rhyme        | Some day / Sun ray             |
| Eye rhyme           | Love / Move                    |
| Identical rhyme     | Repetition of the same word    |

The editor should allow the writer to select which rhyme types are desirable.

## **12. Perfect rhyme detection**

For English, a useful starting point is comparing the phoneme sequence beginning at the final stressed vowel.

```zig
pub fn rhymeStart(
    phonemes: []const Phoneme,
) ?usize {
    var i = phonemes.len;

    while (i > 0) {
        i -= 1;

        const p = phonemes[i];

        if (p.syllabic and
            (p.stress == .primary or
             p.stress == .secondary))
        {
            return i;
        }
    }

    return null;
}

pub fn perfectRhyme(
    a: []const Phoneme,
    b: []const Phoneme,
) bool {
    const ia = rhymeStart(a) orelse return false;
    const ib = rhymeStart(b) orelse return false;

    const x = a[ia..];
    const y = b[ib..];

    if (x.len != y.len)
        return false;

    for (x, y) |p, q| {
        if (p.symbol_id != q.symbol_id or
            p.stress != q.stress)
            return false;
    }

    return true;
}
```

This detects matching rhyme tails. A higher-level classifier should distinguish perfect rhymes from identical rhymes and account for pronunciation variants.

## **13. Slant rhyme using phonetic edit distance**

We can use weighted Levenshtein distance between phoneme sequences.

\\[ D(i,j)=\min \begin{cases} D(i-1,j)+c_d\\\ D(i,j-1)+c_i\\\ D(i-1,j-1)+c_s \end{cases} \\]

The substitution cost should depend on phonetic similarity.

Replacing one voiced stop with its unvoiced counterpart should generally cost less than replacing a vowel with an unrelated consonant.

### `phonetic_distance.zig`

```zig
pub fn phonemeCost(
    a: Phoneme,
    b: Phoneme,
) f64 {
    if (a.symbol_id == b.symbol_id)
        return 0.0;

    var cost: f64 = 0.25;

    if (a.kind != b.kind)
        cost += 0.4;

    if (a.voiced != b.voiced)
        cost += 0.15;

    if (a.syllabic != b.syllabic)
        cost += 0.2;

    return @min(cost, 1.0);
}

pub fn phoneticDistance(
    a: []const Phoneme,
    b: []const Phoneme,
    row: []f64,
) ?f64 {
    if (row.len < b.len + 1)
        return null;

    for (0..b.len + 1) |j| {
        row[j] = @floatFromInt(j);
    }

    for (a, 0..) |p, i| {
        var diagonal = row[0];

        row[0] = @floatFromInt(i + 1);

        for (b, 0..) |q, j| {
            const previous = row[j + 1];

            row[j + 1] = @min(
                previous + 1.0,
                @min(
                    row[j] + 1.0,
                    diagonal + phonemeCost(p, q),
                ),
            );

            diagonal = previous;
        }
    }

    return row[b.len];
}
```

This uses only one working row, giving:

\\[ \text{Time}=O(NM) \\]

\\[ \text{Memory}=O(M) \\]

The initial phoneme costs are heuristics. Later, we can introduce articulatory-feature distances and learned rhyme preferences.

## **14. Rhyme suggestion ranking**

Instead of returning every word that rhymes, rank candidates according to the song's needs.

\\[ S(w)= w_rR(w)+ w_mM(w)+ w_sS\_{\mathrm{semantic}}(w)+ w_fF(w)+ w_vV(w) \\]

Where:

| Variable | Meaning                              |
| -------- | ------------------------------------ |
| \\(R\\)  | Phonetic rhyme similarity            |
| \\(M\\)  | Poetic meter compatibility           |
| \\(S\\)  | Semantic relevance                   |
| \\(F\\)  | Familiarity or vocabulary preference |
| \\(V\\)  | Vocal suitability                    |

For example, if the songwriter needs a two-syllable rhyme with *light*, the engine could prioritize *tonight*, *ignite* and *delight* rather than one-syllable alternatives.

# **Part IX — Poetic meter engine**

## **15. Recognizing poetic feet**

Represent stressed syllables as `1` and unstressed syllables as `0`.

| Poetic foot | Pattern | Example                  |
| ----------- | ------- | ------------------------ |
| Iamb        | 01      | a-LIGHT                  |
| Trochee     | 10      | MU-sic                   |
| Anapest     | 001     | in-the-NIGHT             |
| Dactyl      | 100     | BEAU-ti-ful              |
| Spondee     | 11      | HEART-BREAK              |
| Pyrrhic     | 00      | Two unstressed syllables |
| Amphibrach  | 010     | a-WAKE-ning              |
| Amphimacer  | 101     | Strong–weak–strong       |

The engine should recognize both repeated feet and mixed-meter poetry.

## **16. Meter compatibility**

For an observed stress sequence \\(s_i\\) and expected pattern \\(m_i\\):

\\[ E=\frac1N\sum_i|s_i-m_i| \\]

```zig
pub fn stressValue(stress: Stress) f64 {
    return switch (stress) {
        .unstressed => 0.0,
        .secondary => 0.6,
        .primary => 1.0,
        .unknown => 0.5,
    };
}

pub fn meterFit(
    syllables: []const Syllable,
    pattern: []const f64,
    phase: usize,
) f64 {
    if (syllables.len == 0 or pattern.len == 0)
        return 0.0;

    var error_sum: f64 = 0.0;

    for (syllables, 0..) |s, i| {
        const expected =
            pattern[(i + phase) % pattern.len];

        error_sum += @abs(
            stressValue(s.stress) - expected,
        );
    }

    return 1.0 - error_sum /
        @as(f64, @floatFromInt(syllables.len));
}
```

Example:

```zig
const iambic = [_]f64{ 0, 1 };
const trochaic = [_]f64{ 1, 0 };
const anapestic = [_]f64{ 0, 0, 1 };
const dactylic = [_]f64{ 1, 0, 0 };
```

Evaluate multiple patterns and starting phases to estimate the meter.

Real poetry allows substitutions, pickups, missing syllables and contextual stress changes. A professional meter analyzer should therefore use sequence alignment rather than require an exact repeating pattern.

## **17. Poetic form templates**

| Form                            | Structural constraints                         |
| ------------------------------- | ---------------------------------------------- |
| Rhyming couplet                 | AA                                             |
| Alternate rhyme                 | ABAB                                           |
| Enclosed rhyme                  | ABBA                                           |
| Ballad stanza                   | Commonly ABCB with alternating meter           |
| Heroic couplet                  | Rhymed iambic pentameter                       |
| Blank verse                     | Unrhymed iambic pentameter                     |
| Shakespearean sonnet            | ABAB CDCD EFEF GG                              |
| Petrarchan sonnet               | ABBA ABBA with variable sestet                 |
| Villanelle                      | Repeating refrains and rhyme                   |
| Sestina                         | Rotating end-word sequence                     |
| Limerick                        | AABBA                                          |
| English-language haiku exercise | 5–7–5 syllables                                |
| Free verse                      | No mandatory meter                             |
| Rap verse                       | Flexible multisyllabic rhyme and rhythmic flow |
| Electronic refrain              | Repeated short rhythmic phrases                |

Users should also be able to define custom poetic forms.

# **Part X — Musical prosody**

## **18. Aligning linguistic stress with musical rhythm**

This is where the lyric editor becomes substantially more powerful than an ordinary poetry application.

A syllable's natural stress can be compared with the musical emphasis of the note it occupies.

Prosody analysis compares word stress with musical accents. Syncopation and intentional stress displacement remain valid creative choices.

## **19. Musical accent strength**

A basic 4/4 metrical hierarchy:

| Position                   | Example strength |
| -------------------------- | ---------------- |
| Beat 1                     | 1.00             |
| Beat 3                     | 0.80             |
| Beat 2 or 4                | 0.55             |
| Eighth-note offbeat        | 0.30             |
| Sixteenth-note subdivision | 0.15             |

However, actual musical accents also depend on velocity, note length, melodic contour, drum hits and syncopation.

\\[ A_i= w_bB_i+ w_vV_i+ w_dD_i+ w_pP_i+ w_oO_i \\]

```zig
pub const MusicalAccent = struct {
    metric: f64,
    velocity: f64,
    duration: f64,
    pitch_prominence: f64,
    onset_strength: f64,

    pub fn strength(self: MusicalAccent) f64 {
        return
            0.30 * self.metric +
            0.20 * self.velocity +
            0.20 * self.duration +
            0.15 * self.pitch_prominence +
            0.15 * self.onset_strength;
    }
};

pub fn prosodyMismatch(
    stress: Stress,
    accent: MusicalAccent,
) f64 {
    return @abs(
        stressValue(stress) -
        accent.strength(),
    );
}
```

All accent features are assumed to be normalized to the range 0–1.

This gives the editor a way to identify potential awkward word stresses without automatically changing the music.

# **Part XI — The syllable roll**

## **20. Lyrics as editable musical events**

The lyric roll should behave like a piano roll, except each block represents a syllable or word.

### **MEGA Lyric Roll**

4/4 · Bar 01

SyllablesStressPhonetics

Throughthecitythroughthenight

Selected syllable onset

0.000 beats

Export syllable timingInteractive timing demonstration. The full editor would additionally support drag handles, overlap validation, note linking and audio playback.

# **Part XII — Lyric-to-melody alignment**

## **21. Three primary writing workflows**

| Workflow     | Operation                                        |
| ------------ | ------------------------------------------------ |
| Lyrics first | Generate a melody that fits the poetry           |
| Melody first | Find words and syllables that fit existing notes |
| Simultaneous | Edit both representations interactively          |

The system must handle several musical relationships.

| Relationship | Description                                      |
| ------------ | ------------------------------------------------ |
| Syllabic     | One syllable per note                            |
| Melismatic   | One syllable across multiple notes               |
| Recitative   | Flexible speech-like musical rhythm              |
| Rap          | Multiple syllables within a rhythmic subdivision |
| Spoken word  | Text timing independent of pitch                 |
| Chant        | Repeated pitches with changing syllables         |

## **22. Native syllable event**

```zig
pub const Tick = i64;
pub const PPQ: Tick = 960_000;

pub const SyllableEvent = struct {
    syllable_id: u64,

    start_tick: Tick,
    duration_ticks: Tick,

    first_note_id: ?u64 = null,

    note_count: u16 = 0,

    stress: Stress = .unknown,

    velocity: f32 = 1.0,

    breath_after: bool = false,

    pronunciation_id: ?u32 = null,
};
```

The complete implementation should use an explicit list of note links rather than assuming linked note IDs are consecutive.

## **23. Dynamic programming alignment**

Suppose we have \\(N\\) syllables and \\(M\\) musical notes.

We want to assign every syllable to one or more notes while minimizing:

\\[ J= w_sJ\_{\mathrm{stress}}+ w_dJ\_{\mathrm{duration}}+ w_mJ\_{\mathrm{melisma}}+ w_bJ\_{\mathrm{breath}} \\]

Define:

\\[ D(i,j)= \min\_{k\geq1} \left[ D(i-1,j-k)+C(i,j-k,k) \right] \\]

Here \\(k\\) is the number of notes assigned to the current syllable.

### **Native Zig alignment prototype**

```zig
pub const MelodyNote = struct {
    id: u64,
    duration_beats: f64,
    accent: f64,
};

pub const LyricUnit = struct {
    stress: f64,
    preferred_beats: f64,
};

pub fn alignmentCost(
    syllable: LyricUnit,
    notes: []const MelodyNote,
) f64 {
    var duration: f64 = 0.0;

    for (notes) |note| {
        duration += note.duration_beats;
    }

    const stress_error =
        @abs(syllable.stress - notes[0].accent);

    const duration_error =
        @abs(duration - syllable.preferred_beats);

    const melisma_cost =
        @as(f64, @floatFromInt(notes.len - 1))
        * 0.15;

    return stress_error * 2.0 +
        duration_error * 0.5 +
        melisma_cost;
}

pub fn alignLyrics(
    comptime S: usize,
    comptime N: usize,
    syllables: [S]LyricUnit,
    notes: [N]MelodyNote,
) ?[S]u16 {
    if (S == 0 or N < S or N > 65535)
        return null;

    const infinity = 1e30;

    var dp: [S + 1][N + 1]f64 =
        [_][N + 1]f64{
            [_]f64{infinity} ** (N + 1),
        } ** (S + 1);

    var parent: [S + 1][N + 1]u16 =
        [_][N + 1]u16{
            [_]u16{0} ** (N + 1),
        } ** (S + 1);

    dp[0][0] = 0.0;

    for (1..S + 1) |i| {
        for (1..N + 1) |j| {
            // Maximum four notes per syllable.
            const limit = @min(j, 4);

            for (1..limit + 1) |k| {
                const cost =
                    dp[i - 1][j - k] +
                    alignmentCost(
                        syllables[i - 1],
                        notes[j - k..j],
                    );

                if (cost < dp[i][j]) {
                    dp[i][j] = cost;
                    parent[i][j] = @intCast(k);
                }
            }
        }
    }

    if (dp[S][N] >= infinity)
        return null;

    var result: [S]u16 = undefined;
    var j: usize = N;
    var i: usize = S;

    while (i > 0) {
        const k = parent[i][j];

        if (k == 0)
            return null;

        result[i - 1] = k;
        j -= k;
        i -= 1;
    }

    return result;
}
```

This is a useful initial automatic lyric-alignment algorithm. It returns the number of consecutive melody notes assigned to each syllable.

It should run outside the audio thread. Future versions should account for rests, pickup notes, locked assignments, multiple syllables per note and phrase boundaries.

# **Part XIII — Vocal phrasing and breath analysis**

## **24. Syllable density**

For \\(N\\) syllables occupying \\(B\\) quarter-note beats:

\\[ D\_{\mathrm{beat}}=\frac NB \\]

At a given tempo:

\\[ D\_{\mathrm{second}}= \frac{N\cdot BPM}{60B} \\]

```zig
pub fn syllablesPerSecond(
    syllables: usize,
    beats: f64,
    bpm: f64,
) f64 {
    if (beats <= 0.0 or bpm <= 0.0)
        return 0.0;

    return
        @as(f64, @floatFromInt(syllables)) *
        bpm / (60.0 * beats);
}
```

### **Vocal phrase density calculator**

Syllables

16

Tempo

140 BPM

Phrase length

8 beats

Syllables per second

# **4.67**

Phrase duration

# **3.43 s**

Syllables per beat

## **2.00**

Average syllable duration

## **214.3 ms**

These are timing measurements, not fixed limits on what a vocalist can perform.

## **25. Singability analysis**

The system should estimate vocal difficulty using:

- Syllable density.
- Consecutive consonant clusters.
- Sustained vowel suitability.
- Available breath intervals.
- Pitch register.
- Melodic leaps.
- Repeated high notes.
- Phrase duration.
- Vocal articulation requirements.
- Consonant placement relative to note attacks.

These should be configurable advisory measurements rather than restrictions.

# **Part XIV — Phoneme sequencing for vocal synthesis**

## **26. Allocate time within each syllable**

When singing the word *light*, the vowel AY occupies most of the sustained note. The onset L and coda T occupy shorter intervals.

For phoneme duration weights \\(w_i\\):

\\[ d_i=T\frac{w_i}{\sum_jw_j} \\]

A more realistic model gives consonants bounded durations and allocates the remaining time to vowels.

```zig
pub fn phonemeWeight(
    phoneme: Phoneme,
) f64 {
    return switch (phoneme.kind) {
        .vowel => 6.0,
        .stop => 0.7,
        .fricative => 1.4,
        .affricate => 1.5,
        .nasal => 1.3,
        .liquid => 1.0,
        .glide => 0.8,
        .silence => 1.0,
    };
}

pub fn allocatePhonemeTime(
    phonemes: []const Phoneme,
    duration: f64,
    output: []f64,
) bool {
    if (phonemes.len == 0 or
        phonemes.len != output.len or
        duration <= 0.0)
        return false;

    var total: f64 = 0.0;

    for (phonemes) |p| {
        total += phonemeWeight(p);
    }

    for (phonemes, output) |p, *d| {
        d.* = duration *
            phonemeWeight(p) / total;
    }

    return true;
}
```

This is a reduced timing model. Production singing synthesis needs context-dependent phoneme duration, consonant anticipation, coarticulation and diphthong transitions.

## **27. Integration with MEGA Vocoder**

Our previous vocal synthesis collection can become the playback engine for lyric clips.

```plaintext
Written lyrics
      │
Pronunciation dictionary
      │
Syllable segmentation
      │
Musical note alignment
      │
Phoneme timing
      │
      ├── Physical vocal tract
      ├── Glottal oscillator
      ├── Formant synthesizer
      ├── LPC voice
      ├── Electronic choir
      └── Neural singing engine
                 │
           MEGA Vocoder
                 │
            DAW mixer
```

This would allow the user to write a chorus, assign notes and audition it through an electronic voice before recording a human vocalist.

# **Part XV — Rap and spoken-word sequencing**

## **28. Dedicated rhythmic language engine**

Rap should have its own editing mode rather than being forced into conventional sung-note notation.

| Feature              | Purpose                                     |
| -------------------- | ------------------------------------------- |
| Flow grid            | Syllable placement on rhythmic subdivisions |
| Multisyllabic rhyme  | Match longer phonetic patterns              |
| Internal rhyme       | Identify rhymes within lines                |
| Triplet flow         | Three-way rhythmic subdivision              |
| Double time          | Increase syllable event density             |
| Pocket analysis      | Compare delivery with the drum groove       |
| Rhyme chains         | Track recurring rhyme families              |
| Breath markers       | Identify phrase breaks                      |
| Punch-in regions     | Record selected lines                       |
| Emphasis lane        | Control syllable intensity                  |
| Spoken pitch contour | Optional expressive pitch                   |
| Call and response    | Multiple independent lyric lanes            |

A rap flow can be represented mathematically as:

\\[ F_i=(t_i,d_i,s_i,r_i) \\]

Where \\(t_i\\) is onset, \\(d_i\\) is duration, \\(s_i\\) is stress and \\(r_i\\) is rhyme identity.

This allows language to be manipulated by the same Euclidean, polymetric and generative rhythm algorithms we developed for MEGA Tracker.

# **Part XVI — Poetic device detection**

## **29. Linguistic analysis engine**

| Device            | Detection method                         |
| ----------------- | ---------------------------------------- |
| Alliteration      | Repeated initial consonant phonemes      |
| Assonance         | Repeated vowel nuclei                    |
| Consonance        | Repeated consonant sequences             |
| Repetition        | Repeated words or phrases                |
| Anaphora          | Repeated line beginnings                 |
| Epistrophe        | Repeated line endings                    |
| Refrain           | Recurring complete lines                 |
| Parallelism       | Similar grammatical structures           |
| Enjambment        | Sentence continuation across line breaks |
| Caesura           | Internal phrase pause                    |
| Onomatopoeia      | Lexical classification                   |
| Metaphor          | Semantic analysis                        |
| Imagery           | Sensory vocabulary classification        |
| Semantic contrast | Contextual opposition                    |

Phonetic repetition is suitable for deterministic algorithms. Metaphor, imagery and semantic interpretation require more contextual language analysis and should be presented as suggestions.

## **30. Alliteration density**

```zig
pub fn alliterationDensity(
    initial_phonemes: []const u16,
) f64 {
    if (initial_phonemes.len < 2)
        return 0.0;

    var matches: usize = 0;

    for (1..initial_phonemes.len) |i| {
        if (initial_phonemes[i] ==
            initial_phonemes[i - 1])
        {
            matches += 1;
        }
    }

    return
        @as(f64, @floatFromInt(matches)) /
        @as(f64, @floatFromInt(
            initial_phonemes.len - 1,
        ));
}
```

This measures adjacent repeated initial phonemes. A full analyzer should support nonadjacent repetitions, consonant clusters and configurable treatment of function words.

# **Part XVII — Semantic songwriting assistance**

## **31. A creative assistant that respects the writer**

I would build the intelligent writing tools around the user's own text rather than automatically replacing their lyrics.

| Tool                  | Function                                              |
| --------------------- | ----------------------------------------------------- |
| Rhyme finder          | Phonetically compatible words                         |
| Meter repair          | Suggest alternatives with the required syllable count |
| Line variation        | Preserve meaning while changing rhythm                |
| Imagery explorer      | Suggest related sensory vocabulary                    |
| Theme map             | Track recurring subjects                              |
| Emotional arc         | Compare the tone of song sections                     |
| Repetition analyzer   | Identify intentional or accidental repetition         |
| Vocabulary explorer   | Related words and associations                        |
| Hook generator        | Suggest short memorable refrains                      |
| Contrast generator    | Explore opposing ideas                                |
| Narrative continuity  | Identify potential inconsistencies                    |
| Translation assistant | Adapt meaning, rhyme and meter across languages       |

The deterministic language engine should work offline. An optional language model can provide contextual suggestions, but should not be required for basic syllable, rhyme or meter analysis.

## **32. Constrained lyric candidate ranking**

\\[ J(w)= \lambda_1E\_{\mathrm{syllables}}+ \lambda_2E\_{\mathrm{stress}}+ \lambda_3E\_{\mathrm{rhyme}}+ \lambda_4E\_{\mathrm{meaning}} \\]

For a candidate replacement word:

```zig
pub const WordCandidate = struct {
    syllables: u8,

    rhyme_similarity: f64,
    meter_similarity: f64,
    semantic_similarity: f64,
};

pub fn candidateCost(
    candidate: WordCandidate,
    target_syllables: u8,
) f64 {
    const difference = @abs(
        @as(i16, candidate.syllables) -
        @as(i16, target_syllables),
    );

    return
        2.0 * @as(f64, @floatFromInt(difference)) +
        1.5 * (1.0 - candidate.rhyme_similarity) +
        1.0 * (1.0 - candidate.meter_similarity) +
        2.0 * (1.0 - candidate.semantic_similarity);
}
```

This provides an initial ranking model. Users should be able to adjust whether meaning, rhyme or rhythmic fit is most important.

# **Part XVIII — Song structure and linked lyric clips**

## **33. Native song section types**

```zig
pub const SectionKind = enum {
    intro,
    verse,
    pre_chorus,
    chorus,
    post_chorus,
    refrain,
    bridge,
    breakdown,
    buildup,
    drop,
    interlude,
    outro,
    custom,
};

pub const LyricClip = struct {
    id: u64,

    document_id: u64,
    section: SectionKind,

    start_tick: Tick,
    duration_ticks: Tick,

    loop_enabled: bool = false,

    linked_melody_id: ?u64 = null,

    variation_id: ?u64 = null,
};
```

The chorus can be one shared lyric asset referenced by multiple arrangement clips.

Editing the shared chorus updates every occurrence. A user can also detach a particular occurrence and create an independent variation.

This mirrors linked MIDI clip editing.

## **34. Alternate writing takes**

A lyric clip should support multiple versions of individual lines.

```plaintext
VERSE 1 — LINE 3

A: Every shadow fades away
B: All the colors drift away
C: Silent echoes lead the way
D: Morning breaks across the gray
```

Each version can have independent syllable timing and melody alignment.

The songwriter can audition alternative lines without losing previous drafts.

# **Part XIX — Recording and karaoke workflow**

## **35. Vocal recording companion**

The lyric lane should also become a performance tool.

| Feature                | Function                            |
| ---------------------- | ----------------------------------- |
| Teleprompter           | Display upcoming lyrics             |
| Karaoke highlighting   | Highlight active syllables          |
| Count-in               | Show the upcoming entrance          |
| Breath indicators      | Display phrase breaks               |
| Loop recording         | Repeat selected lyric sections      |
| Automatic punch-in     | Record designated lines             |
| Take management        | Associate recordings with lyrics    |
| Vocal comping          | Select preferred phrase takes       |
| Pronunciation notes    | Display phonetic guidance           |
| Harmony display        | Show backing vocal lines            |
| Performance comparison | Compare written and recorded timing |
| Stage mode             | Full-screen lyric display           |

## **36. Audio-to-lyric alignment**

Once vocals are recorded, a forced-alignment engine can estimate the actual timing of every word and phoneme.

```plaintext
Recorded vocal
       +
Known lyric text
       │
Acoustic feature extraction
       │
Pronunciation sequence
       │
Forced alignment
       │
Observed phoneme boundaries
       │
Compare with intended timing
```

Research approaches include hidden Markov models, CTC-based alignment and neural acoustic models.

A dynamic time warping algorithm can then compare two sequences of acoustic features:

\\[ D(i,j)=d(x_i,y_j)+ \min \begin{cases} D(i-1,j)\\\ D(i,j-1)\\\ D(i-1,j-1) \end{cases} \\]

This could eventually connect lyric editing with vocal comping, timing correction and backing-vocal synchronization.

# **Part XX — Original electronic music writing tools**

## **37. Specialized creative modes**

| Mode                 | Function                                    |
| -------------------- | ------------------------------------------- |
| Electro Robot        | Short phonetic phrases for vocoders         |
| Detroit Poetry       | Refrains and rhythmic spoken word           |
| Techno Mantra        | Repeating text with evolving articulation   |
| Acid Speech          | Syllable-driven filter accents and slides   |
| Dub Echo             | Phrase repetition and delay routing         |
| Spectral Poetry      | Map phonetic features to spectral synthesis |
| Granular Words       | Break phrases into syllable grains          |
| Harmonic Choir       | Distribute syllables across harmonic voices |
| Counterpoint Lyrics  | Independent simultaneous text lines         |
| Phoneme Tracker      | Sequence individual speech sounds           |
| Generative Poetry    | Controlled poetic transformations           |
| Linguistic Polymeter | Independent phrase and musical cycles       |
| Vocal Fractal        | Recursive rhythmic phrase subdivision       |
| Poetic Morph         | Interpolate phonetic or semantic structures |
| Language Lab         | User-programmable linguistic algorithms     |

A particularly interesting original instrument would be **Phoneme Tracker**.

```plaintext
ROW   PHONEME   PITCH   DUR   STRESS   FX
00    TH        ---     02    00       ---
01    R         ---     01    00       ---
02    UW        C-3     08    FF       V02
03    DH        ---     01    00       ---
04    AH        D-3     04    40       ---
05    S         ---     02    00       N80
06    IH        E-3     06    FF       ---
07    T         ---     01    00       ---
08    IY        E-3     04    40       ---
```

This would let musicians program electronic speech as precisely as a drum machine.

# **Part XXI — Studio Lab integration**

## **38. Exposed linguistic primitives**

| Primitive                 | Function                       |
| ------------------------- | ------------------------------ |
| `text.tokenize`           | Word segmentation              |
| `text.grapheme`           | Unicode character segmentation |
| `lyric.pronounce`         | Pronunciation lookup           |
| `lyric.syllables`         | Syllable extraction            |
| `lyric.stress`            | Lexical stress                 |
| `lyric.rhyme.exact`       | Perfect rhyme                  |
| `lyric.rhyme.distance`    | Phonetic similarity            |
| `lyric.rhyme.search`      | Candidate discovery            |
| `lyric.meter.fit`         | Poetic meter scoring           |
| `lyric.prosody.fit`       | Musical stress alignment       |
| `lyric.align.notes`       | Syllable-to-note mapping       |
| `lyric.density`           | Syllable rate                  |
| `lyric.breath`            | Phrase break estimation        |
| `lyric.phoneme.time`      | Phoneme duration allocation    |
| `lyric.transform.repeat`  | Refrain generation             |
| `lyric.transform.reverse` | Experimental text sequencing   |
| `lyric.transform.mutate`  | Controlled phrase variation    |
| `lyric.synthesize`        | Native voice engine            |
| `lyric.export`            | Timed text and notation export |

## **39. Programmable poetry example**

Proposed Studio Lab DSL:

```plaintext
poem ElectricCity {

    language = english;

    tempo = project.tempo;

    verse {
        lines = 4;
        syllables_per_line = 8;

        meter = trochaic;
        rhyme_scheme = AABB;

        theme = "city, electricity, night";
    }

    performance {
        beats_per_line = 4;

        stress_alignment = 80%;
        swing = project.swing;

        breath_after_line = true;
    }

    melody {
        source = harmony.scale;

        stressed_notes = chord_tones;
        unstressed_notes = passing_tones;

        register = C3 .. C5;
    }

    voice {
        engine = physical.formant;

        excitation = analog.saw;
        formant_shift = -2 semitones;

        vocoder = analog_20_band;
    }

    output = track("Electronic Voice");
}
```

This is proposed language syntax, not executable Zig.

# **Part XXII — Export and interoperability**

## **40. Supported lyric formats**

| Format                 | Application                               |
| ---------------------- | ----------------------------------------- |
| Plain text             | Traditional songwriting                   |
| Markdown               | Structured lyric documents                |
| LRC                    | Timestamped song lyrics                   |
| Enhanced LRC           | Word-level timing                         |
| SRT                    | Subtitles                                 |
| WebVTT                 | Timed text                                |
| TTML                   | Rich timed-text interchange               |
| MusicXML               | Lyrics attached to musical notation       |
| MIDI lyric meta events | Basic sequencer interchange               |
| Praat TextGrid         | Phonetic annotation                       |
| Native Lyric Clip      | Complete linguistic and musical data      |
| JSON                   | Programmable linguistic event interchange |

### **LRC timestamp generation**

```zig
pub const LrcTime = struct {
    minutes: u64,
    seconds: u64,
    centiseconds: u64,
};

pub fn lrcTimestamp(
    total_centiseconds: u64,
) LrcTime {
    return .{
        .minutes = total_centiseconds / 6000,
        .seconds = (total_centiseconds / 100) % 60,
        .centiseconds = total_centiseconds % 100,
    };
}
```

Export timestamps should be calculated from the authoritative DAW tempo map, including tempo ramps.

# **Part XXIII — Native repository architecture**

```plaintext
packages/
├── text-core/
│   ├── rope.zig
│   ├── piece_table.zig
│   ├── utf8.zig
│   ├── grapheme.zig
│   ├── tokenizer.zig
│   └── text_anchor.zig
│
├── language-core/
│   ├── phoneme.zig
│   ├── pronunciation.zig
│   ├── dictionary.zig
│   ├── syllable.zig
│   ├── stress.zig
│   └── grapheme_to_phoneme.zig
│
├── mega-lyric/
│   ├── document/
│   │   ├── song.zig
│   │   ├── section.zig
│   │   ├── stanza.zig
│   │   ├── line.zig
│   │   ├── word.zig
│   │   └── lyric_clip.zig
│   │
│   ├── poetry/
│   │   ├── rhyme.zig
│   │   ├── rhyme_index.zig
│   │   ├── phonetic_distance.zig
│   │   ├── meter.zig
│   │   ├── poetic_forms.zig
│   │   ├── alliteration.zig
│   │   ├── assonance.zig
│   │   └── repetition.zig
│   │
│   ├── prosody/
│   │   ├── musical_accent.zig
│   │   ├── stress_alignment.zig
│   │   ├── syllable_density.zig
│   │   ├── breath.zig
│   │   └── singability.zig
│   │
│   ├── sequencing/
│   │   ├── syllable_event.zig
│   │   ├── note_alignment.zig
│   │   ├── phoneme_timing.zig
│   │   ├── lyric_scheduler.zig
│   │   └── rap_flow.zig
│   │
│   ├── editor/
│   │   ├── lyric_studio.zig
│   │   ├── lyric_lane.zig
│   │   ├── lyric_roll.zig
│   │   ├── rhyme_panel.zig
│   │   ├── meter_panel.zig
│   │   └── alternate_lines.zig
│   │
│   ├── performance/
│   │   ├── teleprompter.zig
│   │   ├── karaoke.zig
│   │   ├── vocal_takes.zig
│   │   └── forced_alignment.zig
│   │
│   ├── intelligence/
│   │   ├── candidate_rank.zig
│   │   ├── semantic_search.zig
│   │   └── writing_assistant.zig
│   │
│   ├── formats/
│   │   ├── lrc.zig
│   │   ├── srt.zig
│   │   ├── webvtt.zig
│   │   ├── musicxml.zig
│   │   └── midi_lyrics.zig
│   │
│   └── tests/
│
├── mega-score/
├── mega-harmony/
├── mega-tracker/
├── mega-vocoder/
├── mega-physical/
└── studio-lab/
```

# **Part XXIV — Open-source and academic research**

## **41. Linguistic engineering resources**

| Resource                                                                                          | Application                              |
| ------------------------------------------------------------------------------------------------- | ---------------------------------------- |
| [CMU Pronouncing Dictionary](https://github.com/cmusphinx/cmudict?utm_source=chatgpt.com)         | English phonemes and lexical stress      |
| [eSpeak NG](https://github.com/espeak-ng/espeak-ng?utm_source=chatgpt.com)                        | Multilingual pronunciation research      |
| [Phonemizer](https://github.com/bootphon/phonemizer?utm_source=chatgpt.com)                       | Grapheme-to-phoneme workflows            |
| [PanPhon](https://github.com/dmort27/panphon?utm_source=chatgpt.com)                              | Articulatory phonetic features           |
| [WordNet](https://wordnet.princeton.edu/?utm_source=chatgpt.com)                                  | Semantic relationships                   |
| [Datamuse](https://www.datamuse.com/api/?utm_source=chatgpt.com)                                  | Word discovery and related vocabulary    |
| [Montreal Forced Aligner](https://montreal-forced-aligner.readthedocs.io/?utm_source=chatgpt.com) | Speech-to-text timing alignment          |
| [Praat](https://www.fon.hum.uva.nl/praat/?utm_source=chatgpt.com)                                 | Acoustic and phonetic analysis           |
| [OpenUtau](https://github.com/stakira/OpenUtau?utm_source=chatgpt.com)                            | Singing synthesis and phoneme sequencing |
| [DiffSinger](https://github.com/MoonInTheRiver/DiffSinger?utm_source=chatgpt.com)                 | Neural singing synthesis                 |
| [Unicode UAX #29](https://unicode.org/reports/tr29/?utm_source=chatgpt.com)                       | Grapheme and word segmentation           |
| [MusicXML](https://www.w3.org/2021/06/musicxml40/?utm_source=chatgpt.com)                         | Musical lyric notation                   |

## **42. Academic foundations**

| Research area                         | Application                             |
| ------------------------------------- | --------------------------------------- |
| Generative metrics                    | Computational poetic meter              |
| Metrical phonology                    | Linguistic stress hierarchy             |
| Autosegmental phonology               | Phonological representations            |
| Articulatory phonetics                | Phoneme similarity                      |
| Musical prosody                       | Text and melody relationships           |
| Lerdahl and Jackendoff                | Musical grouping and metrical structure |
| Levenshtein distance                  | Approximate phonetic matching           |
| Dynamic time warping                  | Temporal alignment                      |
| Viterbi decoding                      | Optimal linguistic sequences            |
| Hidden Markov models                  | Pronunciation and timing                |
| Connectionist temporal classification | Neural forced alignment                 |
| Source-filter speech theory           | Vocal synthesis                         |

Licenses and dictionary redistribution rights must be reviewed before incorporating third-party resources into the commercial DAW.

# **Part XXV — Development roadmap**

### **MEGA Lyric implementation backlog**

0/23

Native UTF-8 text editor

P0

Lyric clips and arrangement lane

P0

Pronunciation dictionary importer

P0

Syllable counting and stress detection

P0

Perfect rhyme and rhyme index

P0

Poetic meter analysis

P0

Syllable timeline editor

P0

MEGA Score lyric integration

P0

Automatic lyric-to-note alignment

P0

Song sections and linked refrains

P0

Alternate lyric versions

P1

Slant rhyme and phonetic distance

P1

Musical prosody analysis

P1

Rap flow editor

P1

Teleprompter and karaoke display

P1

LRC and MusicXML export

P1

Phoneme sequencing

P1

Native formant voice playback

P1

Vocal recording alignment

P2

Semantic songwriting assistance

P2

Multilingual pronunciation

P2

Physical singing synthesis

P2

Studio Lab linguistic primitives

P2

Copy development backlog

# **Part XXVI — The complete songwriting workstation**

## **43. MEGA Lyric product family**

| Module                 | Function                           |
| ---------------------- | ---------------------------------- |
| **Lyric Studio**       | Professional poetic writing editor |
| **Lyric Lane**         | Arrangement-based text clips       |
| **Lyric Roll**         | Syllable sequencing                |
| **Lyric Rhyme**        | Phonetic rhyme discovery           |
| **Lyric Meter**        | Poetic rhythm analysis             |
| **Lyric Prosody**      | Musical stress optimization        |
| **Lyric Flow**         | Rap and spoken-word sequencing     |
| **Lyric Melody**       | Automatic melody alignment         |
| **Lyric Harmony**      | Chord-aware vocal writing          |
| **Lyric Choir**        | Independent backing-vocal lines    |
| **Lyric Phoneme**      | Speech-sound sequencing            |
| **Lyric Voice**        | Synthetic vocal performance        |
| **Lyric Align**        | Recorded vocal synchronization     |
| **Lyric Stage**        | Teleprompter and live lyrics       |
| **Lyric Intelligence** | Contextual songwriting assistance  |
| **Lyric Lab**          | Programmable poetic algorithms     |

## **44. The larger DAW vision**

**MEGA Score**

Written musical notation.

**MEGA Lyric**

Written language and poetry.

**MEGA Harmony**

Harmonic intelligence.

**MEGA Tracker**

Rhythmic event sequencing.

**MEGA Vocoder**

Electronic voice synthesis.

**Studio Lab**

Programmable composition.

The strongest differentiator would be treating **language as a first-class musical signal**.

A syllable could trigger a synthesizer. A stressed vowel could open an analog filter. A rhyme could trigger a rhythmic variation. A poetic foot could become a drum pattern. A complete stanza could become a programmable vocal instrument.

That opens up an entirely new relationship between poetry, electronic music and software-based composition.

**Implementation status:** The interactive editors demonstrate the proposed workflow using simplified linguistic analysis. The Zig functions are uncompiled reference prototypes. I selected English-first phonetic analysis, ARPABET, stable linguistic IDs and the existing 960,000 PPQ timebase as initial architectural defaults. Production pronunciation handling, contextual stress, Unicode editing, multilingual analysis, audio alignment and native singing synthesis still require implementation and validation.