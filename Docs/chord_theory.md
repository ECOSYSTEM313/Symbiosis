# **MEGA Harmony — Universal Chord Generator & Algorithmic Composition Engine in Zig**

The next major component of our native Zig DAW should be a comprehensive harmonic composition engine. Rather than building a simple chord generator that plays predefined major and minor chords, we should combine the best concepts from chord-generation plugins, classical composition systems, jazz harmony, algorithmic sequencers and modern generative music tools.

This should become the central musical intelligence layer of the DAW, connecting MEGA Tracker, our piano roll, MIDI composition tools, polyphonic synthesizers, arpeggiators and Studio Lab.

The objective is to create a system that can generate an entire musical composition from a small number of musical constraints while giving the musician complete control over the results.

## **1. Proposed native product family**

| Module                | Primary functionality                      |
| --------------------- | ------------------------------------------ |
| **MEGA Chord**        | Universal chord construction               |
| **MEGA Progression**  | Harmonic progression generation            |
| **MEGA Scale**        | Scales, modes and custom tuning            |
| **MEGA Voicing**      | Intelligent chord voicing                  |
| **MEGA Leading**      | Automatic voice leading                    |
| **MEGA Arp**          | Advanced polyphonic arpeggiator            |
| **MEGA Counterpoint** | Independent melodic voices                 |
| **MEGA Melody**       | Harmonic-aware melody generation           |
| **MEGA Bassline**     | Chord-aware bass sequencing                |
| **MEGA Strum**        | Guitar and keyboard articulation           |
| **MEGA Rhythm**       | Chord rhythm and groove generation         |
| **MEGA Torus**        | Geometric harmonic exploration             |
| **MEGA Jazz**         | Extended harmony and substitutions         |
| **MEGA Classical**    | Functional harmony and counterpoint        |
| **MEGA Techno**       | Modal and nonfunctional electronic harmony |
| **MEGA Genetics**     | Evolutionary composition                   |
| **MEGA Harmony Lab**  | Programmable musical algorithms            |

Unlike audio effects, most of these algorithms operate at musical event or control rate. That means we can implement sophisticated mathematical models without placing excessive demands on the real-time audio engine.

# **Part I — Chord generator plugin research**

## **2. Leading commercial composition systems**

### **Scaler 3**

[Official product documentation](https://scalermusic.com/products/scaler-3/?utm_source=chatgpt.com)

Scaler is arguably the most relevant architectural reference for our harmonic workstation. Its approach extends beyond chord generation into harmonic exploration, modulation, arrangement, instrumental performances and music theory education.

| Feature to study                 | Our implementation                        |
| -------------------------------- | ----------------------------------------- |
| MIDI and audio chord recognition | Harmonic analysis engine                  |
| Scale and key detection          | MEGA Scale                                |
| Chord recommendations            | Weighted harmonic graph                   |
| Borrowed chords                  | Modal interchange engine                  |
| Modulation pathways              | Key-transition graph                      |
| Negative harmony                 | Pitch-class reflection                    |
| Neo-Riemannian transformations   | PLR transformation engine                 |
| Circle of fifths                 | Interactive harmonic navigation           |
| Automatic voice leading          | Constrained voicing optimizer             |
| Guitar and drop voicings         | Instrument-specific voicing rules         |
| Chord, melody and bass tracks    | Shared harmonic timeline                  |
| Motions and performances         | Procedural phrase library                 |
| Divisi                           | Independent instrumental voice allocation |
| Scenes                           | Harmonic arrangement snapshots            |
| Sketch pads                      | Alternative progression storage           |

Scaler also supports chord exploration outside conventional scales, synchronized MIDI lanes and separate instrument routing. These are particularly important capabilities for an integrated DAW.&#x20;

[image](https://www.google.com/s2/favicons?domain=https://scalermusic.com\&sz=32)

Scaler Music



### **Captain Chords Epic**

[Technical workflow guide](https://mixedinkey.com/captain-epic-tutorials/captain-chords-epic-how-to-guide/?utm_source=chatgpt.com)

The Captain Plugins architecture is interesting because chord, melody and bass generation share a common harmonic context.

| Feature                        | Native equivalent                 |
| ------------------------------ | --------------------------------- |
| Chord progression construction | Progression editor                |
| Genre-based chord rhythms      | Rhythmic performance library      |
| Minimize leap                  | Voice-leading optimization        |
| Passing chords                 | Harmonic transition generator     |
| Chord extensions               | Configurable chord construction   |
| Bass follows harmony           | Bassline generator                |
| Melody follows harmony         | Melodic constraint engine         |
| Song section workspaces        | Arrangement-level harmonic scenes |

This connected approach is especially suitable for our DAW because we can maintain a single authoritative harmonic timeline rather than synchronize separate plugin instances.&#x20;

[image](https://www.google.com/s2/favicons?domain=https://mixedinkey.com\&sz=32)

Mixed In Key+2



### **Audiomodern Chordjam**

[Official feature documentation](https://audiomodern.com/shop/plugins/chordjam/?utm_source=chatgpt.com)

Chordjam is an important reference for controlled randomness and evolving harmonic performance.

| Feature                     | Native equivalent                |
| --------------------------- | -------------------------------- |
| Randomized chord structures | Constrained stochastic harmony   |
| Randomized voicing          | Register-aware voicing generator |
| Infinite progression mode   | Continuous harmonic generation   |
| Velocity variation          | Performance humanization         |
| Time-delay variation        | Strum and timing engine          |
| Chord pads                  | Live performance surface         |
| Arpeggiator                 | MEGA Arp                         |
| MPE chord glides            | Independent voice portamento     |
| Preset packs                | Native harmonic asset format     |

Its polyphonic gliding capabilities are particularly interesting for electronic music, where an entire chord can transform continuously into another chord.&#x20;

[image](https://www.google.com/s2/favicons?domain=https://audiomodern.com\&sz=32)

The Ultimate Chord Machine



### **ChordPrism**

[Official feature documentation](https://www.chordprism.com/pages/features?utm_source=chatgpt.com)

ChordPrism introduces a useful concept: dynamically changing the playable keyboard notes according to the active harmony.

| Feature                  | Native equivalent              |
| ------------------------ | ------------------------------ |
| One-finger chords        | Chord trigger mapping          |
| Smart Scale              | Dynamic keyboard remapping     |
| Chord-tone improvisation | Harmonic note constraints      |
| Rhythmic step sequencing | Chord performance patterns     |
| Strumming                | Per-voice event scheduling     |
| MIDI progression import  | Harmonic asset extraction      |
| Relative scales          | Chord-specific scale selection |

This would allow a performer to play freely while the keyboard's harmonic mapping evolves throughout the composition.&#x20;

[image](https://www.google.com/s2/favicons?domain=https://www.chordprism.com\&sz=32)

ChordPrism+1



## **3. Expanded competitive research inventory**

The following products form our broader research backlog. Their listed technologies are areas to investigate, rather than a freshly verified audit of every current feature.

| Plugin or application            | Engineering focus                                    |
| -------------------------------- | ---------------------------------------------------- |
| Xfer Cthulhu                     | Chord memory and advanced arpeggiation               |
| W\.A. Production InstaChord 2    | Chord triggering and playing patterns                |
| W\.A. Production InstaComposer 2 | Multitrack algorithmic composition                   |
| W\.A. Production MIDIQ           | Pattern-based harmonic generation                    |
| W\.A. Production Chord Creator   | Chord construction                                   |
| FeelYourSound ChordPotion        | Transform chords into musical phrases                |
| FeelYourSound Sundog Song Studio | Chord-driven multitrack composition                  |
| FeelYourSound HouseEngine        | Electronic music progression generation              |
| FeelYourSound TranceEngine       | Genre-specific harmonic sequencing                   |
| Hexachords Orb Producer Suite    | Algorithmic chords, melody and bass                  |
| RapidComposer                    | Hierarchical composition and phrase generation       |
| Hookpad                          | Functional harmony and melodic composition           |
| ChordPulse                       | Automatic harmonic accompaniment                     |
| ChordPolyPad                     | Custom chord pads                                    |
| Chordbot                         | Progression-based accompaniment                      |
| ChordieApp                       | Chord recognition and visualization                  |
| Plugin Boutique Chord Bundle     | Chord and MIDI workflow research                     |
| Audiomodern Riffer               | Generative pitch and rhythm                          |
| Audiomodern Playbeat             | Probabilistic rhythmic generation                    |
| Sugar Bytes Consequence          | Chord sequencing and arpeggiation                    |
| Sugar Bytes Thesys               | Multilane MIDI sequencing                            |
| Sugar Bytes Nest                 | Modular algorithmic composition                      |
| Kirnu Cream                      | Advanced pattern arpeggiation                        |
| HY-SEQ32                         | Modular step sequencing                              |
| HY-RPE2                          | Rhythmic pattern generation                          |
| Harmony Bloom                    | Geometric generative sequencing                      |
| Harvest                          | Constraint-based MIDI generation                     |
| Stochas                          | Probabilistic polyphonic sequencing                  |
| BLEASS Arpeggiator               | Expressive rhythmic arpeggiation                     |
| Rozeta Sequencer Suite           | Modular MIDI composition                             |
| Drambo                           | Programmable modular sequencing                      |
| Mozaic                           | User-programmable MIDI processing                    |
| ChordBud                         | Mobile chord generation                              |
| Progressions by 4Pockets         | Chord progression workflows                          |
| Reason Scales & Chords           | Real-time scale and chord transformation             |
| Reason Chord Sequencer           | Chord banks and progression sequencing               |
| Reason Quad Note Generator       | Multiple generative melodic voices                   |
| Reason Bassline Generator        | Harmonic bassline construction                       |
| Ableton Live                     | MIDI generators, transformations and scale awareness |
| Bitwig Studio                    | Modular note effects and generative modulation       |
| Logic Pro                        | Chord triggering and session accompaniment           |
| Cubase                           | Chord tracks, chord pads and harmonic assistance     |
| FL Studio                        | Piano roll scripting and chord tools                 |

## **4. Hardware composition research**

| Hardware              | Technology to investigate                            |
| --------------------- | ---------------------------------------------------- |
| Torso Electronics T-1 | Algorithmic sequencing and harmonic voicing          |
| OXI One               | Harmonization, chord sequencing and stochastic modes |
| Squarp Hapax          | Polyphonic sequencing and MIDI effects               |
| Squarp Pyramid        | Scale effects and polymetric composition             |
| Conductive Labs NDLR  | Chord-driven independent musical parts               |
| Conductive Labs MRCC  | MIDI routing architecture                            |
| Elektron Digitone     | Polyphonic sequencing and parameter locks            |
| Polyend Play          | Generative sequencing                                |
| Polyend Tracker       | Tracker-based harmonic sequencing                    |
| Sequentix Cirklon     | Advanced event sequencing                            |
| Arturia KeyStep Pro   | Performance sequencing                               |
| Novation SL MkIII     | Multitrack harmonic performance                      |
| Norns                 | Programmable algorithmic music                       |

The ideal MEGA Harmony engine would combine the theoretical depth of Scaler, the connected composition workflow of Captain Chords, the stochastic capabilities of Chordjam and the algorithmic sequencing philosophy of the T-1.

# **Part II — Master feature specification**

## **5. Harmonic engine capabilities**

| Category            | Features                                                        |
| ------------------- | --------------------------------------------------------------- |
| Scales              | Major, minor, modes, pentatonic, synthetic, symmetrical, custom |
| Tuning              | 12-TET, 19-TET, 24-TET, 31-TET, just intonation, Scala          |
| Chords              | Triads, sevenths, ninths, elevenths, thirteenths                |
| Extended chords     | Altered dominants, suspended, added-tone, polychords            |
| Alternative harmony | Quartal, quintal, cluster, negative harmony                     |
| Voicing             | Inversions, open, closed, drop-2, drop-3, spread                |
| Voice leading       | Minimum motion, common tones, counterpoint constraints          |
| Progressions        | Functional, modal, chromatic, stochastic                        |
| Modulation          | Pivot chords, secondary dominants, mediants, PLR                |
| Analysis            | Chord recognition, key detection, scale matching                |
| Rhythm              | Strum, ratchets, Euclidean, syncopation, swing                  |
| Performance         | Chord pads, MPE, glides, velocity and articulation              |
| Generative          | Markov chains, graph search, genetic algorithms                 |
| Melody              | Chord-tone targeting, passing notes, motifs                     |
| Bass                | Root following, walking bass, pedal tones                       |
| Arrangement         | Harmonic timeline, scenes, sections, variations                 |
| Visualization       | Circle of fifths, Tonnetz, torus, keyboard                      |
| Integration         | MIDI, CLAP, Tracker, Studio Lab, native synthesizers            |

# **Part III — Fundamental pitch mathematics**

## **6. Pitch-class representation**

In twelve-tone equal temperament, pitch classes form the cyclic group:

\\[ \mathbb Z\_{12} \\]

Every note belongs to one of twelve pitch classes.

\\[ p=n\bmod12 \\]

| Pitch class | Note    |
| ----------- | ------- |
| 0           | C       |
| 1           | C♯ / D♭ |
| 2           | D       |
| 3           | D♯ / E♭ |
| 4           | E       |
| 5           | F       |
| 6           | F♯ / G♭ |
| 7           | G       |
| 8           | G♯ / A♭ |
| 9           | A       |
| 10          | A♯ / B♭ |
| 11          | B       |

MIDI pitch to frequency:

\\[ f(n)=440\cdot2^{(n-69)/12} \\]

## **7. Native Zig pitch primitives**

### `pitch.zig`

```zig
pub const PitchClass = u4;

pub fn pitchClass(note: i32) PitchClass {
    return @intCast(@mod(note, 12));
}

pub fn midiToHz(note: f64) f64 {
    return 440.0 *
        @exp2((note - 69.0) / 12.0);
}

pub fn hzToMidi(hz: f64) f64 {
    return 69.0 +
        12.0 * @log2(hz / 440.0);
}

pub fn transpose(
    note: i32,
    semitones: i32,
) i32 {
    return note + semitones;
}

pub fn centsToRatio(cents: f64) f64 {
    return @exp2(cents / 1200.0);
}
```

The pitch-class representation should remain separate from actual MIDI note numbers and tuning frequencies.

# **Part IV — Bitmask-based harmonic mathematics**

## **8. Represent chords and scales with twelve bits**

This is one of the most efficient ways to represent pitch-class collections in Zig.

A C major chord:

\\[ C=\\{0,4,7\\} \\]

Its bitmask:

\\[ M_C=2^0+2^4+2^7=145 \\]

A C major scale:

\\[ S=\\{0,2,4,5,7,9,11\\} \\]

With bitmasks, we can perform scale membership, chord compatibility, intersections, transpositions and harmonic similarity using ordinary CPU bit operations.

### `pitch_set.zig`

```zig
pub const PitchSet = u12;

pub fn makeSet(notes: []const u8) PitchSet {
    var result: PitchSet = 0;

    for (notes) |note| {
        const shift: u4 = @intCast(note % 12);
        result |= @as(PitchSet, 1) << shift;
    }

    return result;
}

pub fn contains(
    set: PitchSet,
    note: u8,
) bool {
    const shift: u4 = @intCast(note % 12);

    return (set &
        (@as(PitchSet, 1) << shift)) != 0;
}

pub fn transposeSet(
    set: PitchSet,
    semitones: i32,
) PitchSet {
    const shift: u4 =
        @intCast(@mod(semitones, 12));

    if (shift == 0) return set;

    const reverse: u4 = 12 - shift;

    return (set << shift) |
        (set >> reverse);
}

pub fn isSubset(
    chord: PitchSet,
    scale: PitchSet,
) bool {
    return (chord & scale) == chord;
}

pub fn commonTones(
    a: PitchSet,
    b: PitchSet,
) u8 {
    return @intCast(@popCount(a & b));
}

pub fn noteCount(set: PitchSet) u8 {
    return @intCast(@popCount(set));
}
```

## **9. Harmonic similarity**

We can use Jaccard similarity to compare pitch-class collections.

\\[ J(A,B)=\frac{|A\cap B|}{|A\cup B|} \\]

```zig
pub fn harmonicSimilarity(
    a: PitchSet,
    b: PitchSet,
) f64 {
    const intersection: f64 =
        @floatFromInt(@popCount(a & b));

    const total: f64 =
        @floatFromInt(@popCount(a | b));

    if (total == 0.0) return 1.0;

    return intersection / total;
}
```

This gives us a very inexpensive harmonic similarity metric.

It does not account for register, inversion, tonal function or perceptual consonance, so we should combine it with other metrics.

# **Part V — Universal scale library**

## **10. Foundational scale inventory**

| Scale                   | Semitone offsets         |
| ----------------------- | ------------------------ |
| Ionian                  | 0, 2, 4, 5, 7, 9, 11     |
| Dorian                  | 0, 2, 3, 5, 7, 9, 10     |
| Phrygian                | 0, 1, 3, 5, 7, 8, 10     |
| Lydian                  | 0, 2, 4, 6, 7, 9, 11     |
| Mixolydian              | 0, 2, 4, 5, 7, 9, 10     |
| Aeolian                 | 0, 2, 3, 5, 7, 8, 10     |
| Locrian                 | 0, 1, 3, 5, 6, 8, 10     |
| Harmonic minor          | 0, 2, 3, 5, 7, 8, 11     |
| Melodic minor ascending | 0, 2, 3, 5, 7, 9, 11     |
| Major pentatonic        | 0, 2, 4, 7, 9            |
| Minor pentatonic        | 0, 3, 5, 7, 10           |
| Blues                   | 0, 3, 5, 6, 7, 10        |
| Whole tone              | 0, 2, 4, 6, 8, 10        |
| Half-whole diminished   | 0, 1, 3, 4, 6, 7, 9, 10  |
| Whole-half diminished   | 0, 2, 3, 5, 6, 8, 9, 11  |
| Phrygian dominant       | 0, 1, 4, 5, 7, 8, 10     |
| Hungarian minor         | 0, 2, 3, 6, 7, 8, 11     |
| Double harmonic major   | 0, 1, 4, 5, 7, 8, 11     |
| Neapolitan minor        | 0, 1, 3, 5, 7, 8, 11     |
| Enigmatic               | 0, 1, 4, 6, 8, 10, 11    |
| Hirajoshi variant       | 0, 2, 3, 7, 8            |
| In-sen variant          | 0, 1, 5, 7, 10           |
| Chromatic               | All twelve pitch classes |

Traditional scale names can have multiple regional or theoretical interpretations. The library should preserve the exact interval definition with each named preset.

## **11. Native scale structure**

```zig
pub const Scale = struct {
    intervals: [12]u8,
    count: u8,

    pub fn degree(
        self: Scale,
        root: i32,
        index: i32,
    ) i32 {
        const count: i32 = self.count;

        const octave =
            @divFloor(index, count);

        const position: usize =
            @intCast(@mod(index, count));

        return root +
            octave * 12 +
            @as(i32, self.intervals[position]);
    }

    pub fn mask(
        self: Scale,
        root: i32,
    ) PitchSet {
        return transposeSet(
            makeSet(self.intervals[0..self.count]),
            root,
        );
    }
};

pub const dorian = Scale{
    .intervals = .{
        0, 2, 3, 5, 7, 9, 10,
        0, 0, 0, 0, 0,
    },
    .count = 7,
};
```

Negative degree indices work correctly through floor division.

This is especially useful for our earlier classical pattern engine, where melodic patterns are represented as relative diatonic degrees.

# **Part VI — Universal chord construction**

## **12. Chord interval library**

| Chord             | Intervals           |
| ----------------- | ------------------- |
| Major             | 0, 4, 7             |
| Minor             | 0, 3, 7             |
| Diminished        | 0, 3, 6             |
| Augmented         | 0, 4, 8             |
| Sus2              | 0, 2, 7             |
| Sus4              | 0, 5, 7             |
| Power chord       | 0, 7                |
| Major 6           | 0, 4, 7, 9          |
| Minor 6           | 0, 3, 7, 9          |
| Dominant 7        | 0, 4, 7, 10         |
| Major 7           | 0, 4, 7, 11         |
| Minor 7           | 0, 3, 7, 10         |
| Minor-major 7     | 0, 3, 7, 11         |
| Half-diminished 7 | 0, 3, 6, 10         |
| Diminished 7      | 0, 3, 6, 9          |
| Add9              | 0, 4, 7, 14         |
| Minor add9        | 0, 3, 7, 14         |
| Dominant 9        | 0, 4, 7, 10, 14     |
| Major 9           | 0, 4, 7, 11, 14     |
| Minor 9           | 0, 3, 7, 10, 14     |
| Major 7♯11        | 0, 4, 7, 11, 18     |
| Minor 11          | 0, 3, 7, 10, 14, 17 |
| Dominant 13       | 0, 4, 7, 10, 14, 21 |
| Dominant 7♭9      | 0, 4, 7, 10, 13     |
| Dominant 7♯9      | 0, 4, 7, 10, 15     |
| Dominant 7♭5      | 0, 4, 6, 10         |
| Dominant 7♯5      | 0, 4, 8, 10         |
| Quartal           | 0, 5, 10            |
| Quintal           | 0, 7, 14            |
| Chromatic cluster | 0, 1, 2, 3          |

Compound intervals must be preserved. A ninth is not necessarily interchangeable with a second when designing voicings.

## **13. Native chord builder**

```zig
pub const Chord = struct {
    notes: [16]i16 = @splat(0),
    count: usize = 0,

    pub fn add(
        self: *Chord,
        note: i16,
    ) bool {
        if (self.count == self.notes.len)
            return false;

        self.notes[self.count] = note;
        self.count += 1;

        return true;
    }
};

pub fn buildChord(
    root: i16,
    intervals: []const i16,
) Chord {
    var result = Chord{};

    for (intervals) |interval| {
        if (!result.add(root + interval))
            break;
    }

    return result;
}
```

Example:

```zig
const chord = buildChord(
    60,
    &.{ 0, 3, 7, 10, 14 },
);

// C minor 9:
// C4 Eb4 G4 Bb4 D5
// MIDI: 60, 63, 67, 70, 74
```

## **14. Interactive chord construction laboratory**

Root noteC

Chord typeMinor 9

Root octave

3

Inversion

0

# **C Minor 9**

**C3**

MIDI 48130.8 Hz

**E♭3**

MIDI 51155.6 Hz

**G3**

MIDI 55196.0 Hz

**B♭3**

MIDI 58233.1 Hz

**D4**

MIDI 62293.7 Hz

Copy chord data

# **Part VII — Diatonic chord generation**

## **15. Generate chords directly from any scale**

Instead of hardcoding the seven chords of every key, construct them mathematically by stacking scale degrees.

For scale \\(S\\), degree \\(d\\) and chord size \\(N\\):

\\[ C(d,N)= \\{S(d),S(d+2),S(d+4),\ldots,S(d+2N-2)\\} \\]

### `diatonic.zig`

```zig
pub fn diatonicChord(
    scale: Scale,
    root: i32,
    degree: i32,
    voices: usize,
) Chord {
    var chord = Chord{};

    for (0..@min(voices, 16)) |i| {
        const offset: i32 =
            @intCast(i * 2);

        const note = scale.degree(
            root,
            degree + offset,
        );

        _ = chord.add(@intCast(note));
    }

    return chord;
}
```

For Dorian, this automatically produces:

| Degree | Triad      | Seventh chord     |
| ------ | ---------- | ----------------- |
| i      | Minor      | Minor 7           |
| ii     | Minor      | Minor 7           |
| ♭III   | Major      | Major 7           |
| IV     | Major      | Dominant 7        |
| v      | Minor      | Minor 7           |
| vi°    | Diminished | Half-diminished 7 |
| ♭VII   | Major      | Major 7           |

The major IV chord is one of the defining harmonic characteristics of Dorian and is particularly useful for soulful techno and house.

## **16. Generalized interval stacking**

We should not limit chords to stacked thirds.

```zig
pub fn stackDegrees(
    scale: Scale,
    root: i32,
    degree: i32,
    stride: i32,
    voices: usize,
) Chord {
    var chord = Chord{};

    for (0..@min(voices, 16)) |i| {
        const offset =
            @as(i32, @intCast(i)) * stride;

        _ = chord.add(@intCast(
            scale.degree(
                root,
                degree + offset,
            ),
        ));
    }

    return chord;
}
```

| Degree stride | Harmonic structure               |
| ------------- | -------------------------------- |
| 1             | Adjacent scale-note clusters     |
| 2             | Tertian harmony                  |
| 3             | Diatonic quartal harmony         |
| 4             | Diatonic quintal harmony         |
| Variable      | Experimental harmonic structures |

For exact perfect-fourth or perfect-fifth stacking, use fixed chromatic intervals instead of scale-degree strides.

# **Part VIII — Chord voicing engine**

## **17. Chord identity versus voicing**

The same chord can produce radically different musical results depending on its register and note distribution.

**Closed position**

C3 · E♭3 · G3 · B♭3

**First inversion**

E♭3 · G3 · B♭3 · C4

**Drop-2**

G2 · C3 · E♭3 · B♭3

**Open voicing**

C2 · G3 · E♭4 · B♭4

**Rootless voicing**

E♭3 · B♭3 · D4 · F4

Different C minor-family voicings. The rootless example includes extensions and omits the root.

## **18. Chord inversions**

```zig
pub fn invertChord(
    chord: *Chord,
    inversions: usize,
) void {
    if (chord.count < 2) return;

    for (0..inversions) |_| {
        var lowest = chord.notes[0];

        const highest =
            chord.notes[chord.count - 1];

        while (lowest <= highest) {
            lowest += 12;
        }

        for (0..chord.count - 1) |i| {
            chord.notes[i] =
                chord.notes[i + 1];
        }

        chord.notes[chord.count - 1] =
            lowest;
    }
}
```

This assumes the input notes are sorted from lowest to highest.

## **19. Drop voicings**

A drop-2 voicing lowers the second-highest voice by one octave.

```zig
const std = @import("std");

pub fn dropVoice(
    chord: *Chord,
    from_top: usize,
) void {
    if (from_top == 0 or
        from_top > chord.count)
        return;

    const index =
        chord.count - from_top;

    chord.notes[index] -= 12;

    std.mem.sort(
        i16,
        chord.notes[0..chord.count],
        {},
        comptime std.sort.asc(i16),
    );
}
```

This allows drop-2, drop-3 and combinations of dropped voices.

## **20. Voicing constraints**

```zig
pub const VoicingConstraints = struct {
    minimum_note: i16 = 36,
    maximum_note: i16 = 84,

    minimum_spacing: i16 = 2,
    maximum_spacing: i16 = 19,

    maximum_span: i16 = 36,

    allow_doubling: bool = true,
    allow_rootless: bool = false,

    protect_bass: bool = true,
    protect_top_voice: bool = false,

    preferred_center: f64 = 60.0,
};
```

The voicing engine should generate candidate note arrangements satisfying these constraints before choosing the most musical candidate.

# **Part IX — Intelligent voice leading**

## **21. Minimum-motion voice leading**

Suppose the previous chord is:

\\[ A=(60,64,67,71) \\]

And a candidate next chord is:

\\[ B=(62,65,69,72) \\]

A basic movement cost:

\\[ D(A,B)=\sum_i|a_i-b_i| \\]

For the example:

\\[ D=2+1+2+1=6 \\]

But minimum movement alone is not sufficient.

A professional voice-leading objective should also consider common tones, register, voice crossing, melodic direction, bass motion and harmonic function.

## **22. Weighted voice-leading objective**

\\[ J(A,B)= w_mD_m+ w_lD_l+ w_rD_r+ w_cD_c+ w_pD_p \\]

Where:

| Term      | Meaning                     |
| --------- | --------------------------- |
| \\(D_m\\) | Total voice movement        |
| \\(D_l\\) | Large melodic leaps         |
| \\(D_r\\) | Register deviation          |
| \\(D_c\\) | Voice crossing              |
| \\(D_p\\) | Parallel interval penalties |

### `voice_leading.zig`

```zig
pub const LeadingWeights = struct {
    motion: f64 = 1.0,
    large_leap: f64 = 2.0,
    register: f64 = 0.05,
    parallel_fifths: f64 = 0.0,
    parallel_octaves: f64 = 0.0,
};

pub fn leadingCost(
    previous: []const i16,
    next: []const i16,
    weights: LeadingWeights,
) f64 {
    if (previous.len != next.len)
        return 1e30;

    var cost: f64 = 0.0;

    for (previous, next) |a, b| {
        const movement: f64 =
            @floatFromInt(@abs(
                @as(i32, b) - a
            ));

        cost += weights.motion * movement;

        const leap =
            @max(0.0, movement - 5.0);

        cost +=
            weights.large_leap * leap * leap;

        const register: f64 =
            @floatFromInt(
                @as(i32, b) - 60
            );

        cost += weights.register *
            register * register;
    }

    for (0..previous.len) |i| {
        for (i + 1..previous.len) |j| {
            const old_interval = @mod(
                @as(i32, previous[j]) -
                    previous[i],
                12,
            );

            const new_interval = @mod(
                @as(i32, next[j]) - next[i],
                12,
            );

            const move_a =
                @as(i32, next[i]) - previous[i];

            const move_b =
                @as(i32, next[j]) - previous[j];

            const same_direction =
                (move_a > 0 and move_b > 0) or
                (move_a < 0 and move_b < 0);

            if (!same_direction) continue;

            if (old_interval == 7 and
                new_interval == 7)
                cost += weights.parallel_fifths;

            if (old_interval == 0 and
                new_interval == 0)
                cost += weights.parallel_octaves;
        }
    }

    return cost;
}
```

Parallel fifths and octaves should be configurable stylistic constraints, not universal prohibitions. They are often desirable in electronic music.

## **23. Voice-leading visualization**

Four independent voices following a progression. Common tones remain stationary while other voices move by small intervals.

## **24. Optimize the entire progression**

A greedy voice-leading algorithm chooses the best next chord without considering what follows it.

A better offline algorithm uses dynamic programming.

\\[ D_t(j)= \min_i \left[ D\_{t-1}(i)+C(V\_{t-1,i},V\_{t,j}) \right] \\]

This finds the minimum-cost sequence through a collection of candidate voicings.

```zig
pub fn optimizeVoicings(
    comptime Steps: usize,
    comptime Candidates: usize,
    comptime Voices: usize,
    voicings: *const
        [Steps][Candidates][Voices]i16,
    weights: LeadingWeights,
) [Steps]usize {
    if (Steps == 0 or Candidates == 0)
        @compileError("Empty voicing graph");

    var costs: [Steps][Candidates]f64 =
        undefined;

    var parent: [Steps][Candidates]usize =
        undefined;

    @memset(&costs[0], 0.0);

    for (1..Steps) |t| {
        for (0..Candidates) |j| {
            var best: f64 = 1e30;
            var best_index: usize = 0;

            for (0..Candidates) |i| {
                const cost =
                    costs[t - 1][i] +
                    leadingCost(
                        &voicings[t - 1][i],
                        &voicings[t][j],
                        weights,
                    );

                if (cost < best) {
                    best = cost;
                    best_index = i;
                }
            }

            costs[t][j] = best;
            parent[t][j] = best_index;
        }
    }

    var best_index: usize = 0;

    for (1..Candidates) |i| {
        if (costs[Steps - 1][i] <
            costs[Steps - 1][best_index])
        {
            best_index = i;
        }
    }

    var path: [Steps]usize = undefined;

    var t: usize = Steps;

    while (t > 0) {
        t -= 1;
        path[t] = best_index;

        if (t > 0)
            best_index = parent[t][best_index];
    }

    return path;
}
```

The computational complexity is:

\\[ O(TK^2V^2) \\]

Where \\(T\\) is the progression length, \\(K\\) is the candidate count and \\(V\\) is the voice count, including pairwise interval penalties.

This should run on a background worker when generating or editing progressions.

# **Part X — Functional harmonic progression generation**

## **25. Harmony as a directed graph**

Traditional tonal harmony can be approximated using harmonic functions:

- Tonic: stability.
- Predominant: preparation.
- Dominant: tension and resolution.

The graph can represent preferred transitions rather than rigid rules.

## **26. Markov transition matrix**

For harmonic states:

\\[ P\_{ij}=P(C\_{t+1}=j\mid C_t=i) \\]

An illustrative major-key transition matrix:

| From / To | I   | ii  | iii | IV  | V   | vi  | vii° |
| --------- | --- | --- | --- | --- | --- | --- | ---- |
| I         | .05 | .15 | .10 | .25 | .20 | .20 | .05  |
| ii        | .05 | .05 | .05 | .10 | .65 | .05 | .05  |
| iii       | .10 | .10 | .05 | .20 | .10 | .40 | .05  |
| IV        | .20 | .15 | .05 | .05 | .40 | .10 | .05  |
| V         | .65 | .05 | .05 | .05 | .05 | .15 | .00  |
| vi        | .10 | .30 | .10 | .30 | .15 | .05 | .00  |
| vii°      | .70 | .05 | .05 | .05 | .10 | .05 | .00  |

These are original illustrative weights, not statistical measurements of existing music.

## **27. Native weighted selection**

```zig
pub fn weightedChoice(
    weights: []const f64,
    random_unit: f64,
) ?usize {
    var total: f64 = 0.0;

    for (weights) |w| {
        total += @max(w, 0.0);
    }

    if (total <= 0.0)
        return null;

    const target =
        @min(
            0.999999999,
            @max(random_unit, 0.0),
        ) * total;

    var cumulative: f64 = 0.0;

    for (weights, 0..) |w, i| {
        cumulative += @max(w, 0.0);

        if (target < cumulative)
            return i;
    }

    return null;
}
```

### **Progression generator**

```zig
pub fn generateProgression(
    comptime Length: usize,
    comptime States: usize,
    transition: *const [States][States]f64,
    random_values: []const f64,
    starting_state: usize,
) [Length]usize {
    var result: [Length]usize = undefined;

    if (Length == 0) return result;

    result[0] = starting_state;

    for (1..Length) |i| {
        result[i] = weightedChoice(
            &transition[result[i - 1]],
            random_values[i - 1],
        ) orelse result[i - 1];
    }

    return result;
}
```

Validate the starting state and random input length before calling this kernel.

# **Part XI — Harmonic tension modeling**

## **28. Build a tension-controlled progression generator**

One of our strongest original features could be a drawable harmonic tension curve.

Instead of selecting chords individually, the user describes the desired emotional trajectory.

For example:

00.250.50.75112345678

The generator searches for chords whose tension and transition characteristics follow that trajectory.

## **29. Interval tension**

An illustrative interval-class tension table:

| Interval class | Weight |
| -------------- | ------ |
| Unison         | 0.00   |
| Minor second   | 1.00   |
| Major second   | 0.65   |
| Minor third    | 0.20   |
| Major third    | 0.15   |
| Perfect fourth | 0.30   |
| Tritone        | 0.95   |
| Perfect fifth  | 0.05   |
| Minor sixth    | 0.25   |
| Major sixth    | 0.20   |
| Minor seventh  | 0.55   |
| Major seventh  | 0.85   |

These weights are creative heuristics. Musical dissonance depends on register, timbre, context and style.

```zig
pub fn intervalTension(
    chord: Chord,
) f64 {
    const weights = [12]f64{
        0.00, 1.00, 0.65,
        0.20, 0.15, 0.30,
        0.95, 0.05, 0.25,
        0.20, 0.55, 0.85,
    };

    var total: f64 = 0.0;
    var pairs: usize = 0;

    for (0..chord.count) |i| {
        for (i + 1..chord.count) |j| {
            const interval: usize =
                @intCast(@mod(
                    @as(i32, chord.notes[j]) -
                        chord.notes[i],
                    12,
                ));

            total += weights[interval];
            pairs += 1;
        }
    }

    if (pairs == 0) return 0.0;

    return total /
        @as(f64, @floatFromInt(pairs));
}
```

## **30. Multi-objective chord scoring**

\\[ J(C)= w_t|T(C)-T\_{\mathrm{target}}| +w_vD\_{\mathrm{voice}} +w_kD\_{\mathrm{key}} +w_rD\_{\mathrm{repetition}} \\]

Additional rewards can include:

- Common tones.
- Desired bass movement.
- Melodic compatibility.
- Cadential resolution.
- Harmonic novelty.
- Stylistic transition probability.

This is the foundation for generating chords according to user-controlled musical intentions instead of merely selecting random chords from a scale.

# **Part XII — Modal interchange and borrowed chords**

## **31. Borrowing chords from parallel modes**

In C major, the parallel minor and other modes provide many alternative chords.

| Source mode      | Borrowed chord | Character                 |
| ---------------- | -------------- | ------------------------- |
| C Aeolian        | Fm             | Minor subdominant         |
| C Aeolian        | A♭             | Cinematic or soulful      |
| C Aeolian        | B♭             | Modal resolution          |
| C Phrygian       | D♭             | Dark chromatic movement   |
| C Dorian         | B♭maj7         | Modal color               |
| C Mixolydian     | Gm             | Reduced dominant tension  |
| C Lydian         | D              | Bright secondary movement |
| C harmonic minor | G7♭9           | Strong dominant tension   |

The engine should enumerate chords from parallel scales, remove duplicates and rank the remaining candidates.

### **Borrowed chord detection**

```zig
pub fn borrowedToneCount(
    chord: PitchSet,
    current_scale: PitchSet,
) u8 {
    return @intCast(
        @popCount(chord & ~current_scale)
    );
}
```

A useful complexity control is the maximum number of borrowed pitch classes permitted in each generated chord.

# **Part XIII — Secondary dominants and substitutions**

## **32. Secondary dominant construction**

For a target chord with root \\(r\\), its dominant root is:

\\[ r_D=(r+7)\bmod12 \\]

```zig
pub fn secondaryDominant(
    target_root: i16,
) Chord {
    return buildChord(
        target_root + 7,
        &.{ 0, 4, 7, 10 },
    );
}
```

Examples in C major:

| Target | Secondary dominant |
| ------ | ------------------ |
| Dm     | A7                 |
| Em     | B7                 |
| F      | C7                 |
| G      | D7                 |
| Am     | E7                 |

## **33. Tritone substitution**

Dominant seventh chords separated by six semitones share the same guide-tone pitch classes, with their functions exchanged.

\\[ r\_{\mathrm{sub}}=(r+6)\bmod12 \\]

```zig
pub fn tritoneSubstitute(
    dominant_root: i16,
) Chord {
    return buildChord(
        dominant_root + 6,
        &.{ 0, 4, 7, 10 },
    );
}
```

G7 can therefore be replaced by D♭7 in appropriate harmonic contexts.

This is particularly valuable for jazz, deep house and chromatic Detroit techno progressions.

# **Part XIV — Neo-Riemannian harmony**

## **34. PLR transformations**

Neo-Riemannian transformations provide a mathematical way to move between major and minor triads while retaining two common tones.

| Transformation | Description           | Example           |
| -------------- | --------------------- | ----------------- |
| P              | Parallel              | C major → C minor |
| R              | Relative              | C major → A minor |
| L              | Leading-tone exchange | C major → E minor |

These transformations can produce sophisticated chromatic movement without relying on traditional dominant-tonic harmony.

### `neo_riemannian.zig`

```zig
pub const Triad = struct {
    root: i32,
    minor: bool,
};

pub const Transform = enum {
    parallel,
    relative,
    leading,
};

pub fn transformTriad(
    chord: Triad,
    operation: Transform,
) Triad {
    return switch (operation) {
        .parallel => .{
            .root = chord.root,
            .minor = !chord.minor,
        },

        .relative => .{
            .root = @mod(
                chord.root +
                if (chord.minor)
                    @as(i32, 3)
                else
                    @as(i32, -3),
                12,
            ),
            .minor = !chord.minor,
        },

        .leading => .{
            .root = @mod(
                chord.root +
                if (chord.minor)
                    @as(i32, -4)
                else
                    @as(i32, 4),
                12,
            ),
            .minor = !chord.minor,
        },
    };
}
```

Repeated PLR transformations create harmonic cycles.

For example:

\\[ C\rightarrow Cm\rightarrow A\flat \rightarrow A\flat m\rightarrow E \rightarrow Em\rightarrow C \\]

This is an alternating P–L hexatonic cycle, useful for cinematic, ambient and futuristic electronic music.

# **Part XV — MEGA Torus: Geometric harmonic synthesis**

This is where we can extend the musical torus concept we previously explored into a practical composition engine.

## **35. Circle of fifths**

The circle of fifths follows:

\\[ p_k=7k\bmod12 \\]

### **Harmonic navigation**

C

G

D

A

E

B

F♯

D♭

A♭

E♭

B♭

F

Adjacent positions represent perfect-fifth relationships. The inner ring contains relative minor keys.

## **36. Tonnetz lattice**

The Tonnetz organizes pitch classes along interval relationships.

Define lattice coordinates:

\\[ p(x,y)=(7x+4y)\bmod12 \\]

One axis represents perfect fifths and the other major thirds.

```zig
pub fn tonnetzPitch(
    x: i32,
    y: i32,
) PitchClass {
    return @intCast(
        @mod(7 * x + 4 * y, 12)
    );
}
```

## **37. Toroidal harmonic coordinates**

We can embed the lattice in a periodic geometric surface.

\\[ x=(R+r\cos v)\cos u \\]

\\[ y=(R+r\cos v)\sin u \\]

\\[ z=r\sin v \\]

Conceptual toroidal harmonic navigation surface. A formal Tonnetz quotient and this visualization are related design ideas, not identical mathematical objects.

### **Native geometric primitive**

```zig
pub const Vec3 = struct {
    x: f64,
    y: f64,
    z: f64,
};

pub fn torus(
    u: f64,
    v: f64,
    major_radius: f64,
    minor_radius: f64,
) Vec3 {
    const radius =
        major_radius +
        minor_radius * @cos(v);

    return .{
        .x = radius * @cos(u),
        .y = radius * @sin(u),
        .z = minor_radius * @sin(v),
    };
}
```

### **Original musical applications**

| Geometric operation | Musical interpretation            |
| ------------------- | --------------------------------- |
| Rotation            | Transposition                     |
| Reflection          | Pitch-class inversion             |
| Lattice translation | Interval transformation           |
| Shortest path       | Harmonic navigation               |
| Orbit               | Repeating progression             |
| Spiral              | Progressive modulation            |
| Random walk         | Generative harmony                |
| Multiple particles  | Independent melodic voices        |
| Surface deformation | Experimental transition weighting |
| Attractor           | Preferred tonal center            |

We could render this directly in our native GPU interface and eventually allow users to compose by drawing paths across a harmonic surface.

# **Part XVI — Negative harmony**

## **38. Pitch-class reflection**

A reflection around a harmonic axis can be represented as:

\\[ p'=(a-p)\bmod12 \\]

For the commonly used C/G reflection pairing:

\\[ p'=(7-p)\bmod12 \\]

```zig
pub fn reflectPitch(
    note: i32,
    axis_sum: i32,
) PitchClass {
    return @intCast(
        @mod(axis_sum - note, 12)
    );
}

pub fn negativeHarmony(
    set: PitchSet,
    axis_sum: i32,
) PitchSet {
    var output: PitchSet = 0;

    for (0..12) |i| {
        const shift: u4 = @intCast(i);

        if ((set &
            (@as(PitchSet, 1) << shift)) == 0)
            continue;

        const reflected = reflectPitch(
            @intCast(i),
            axis_sum,
        );

        output |=
            @as(PitchSet, 1) << reflected;
    }

    return output;
}
```

This is a pitch-class transformation. The resulting pitches still need to be voiced and interpreted within the musical context.

# **Part XVII — Psychoacoustic chord scoring**

## **39. Timbre-aware harmonic consonance**

A particularly powerful feature for our DAW would be evaluating chords using the actual spectra of the synthesizers playing them.

A chord played through sine oscillators has different sensory roughness from the same chord played through heavily distorted sawtooth oscillators.

For two partial frequencies, a simplified Plomp–Levelt-inspired roughness model:

\\[ d=s|f_2-f_1| \\]

\\[ s=\frac{0.24}{0.0207\min(f_1,f_2)+18.96} \\]

\\[ R(f_1,f_2)=e^{-3.5d}-e^{-5.75d} \\]

### `roughness.zig`

```zig
pub fn partialRoughness(
    frequency_a: f64,
    frequency_b: f64,
    amplitude_a: f64,
    amplitude_b: f64,
) f64 {
    const minimum =
        @min(frequency_a, frequency_b);

    const scale =
        0.24 /
        (0.0207 * minimum + 18.96);

    const distance =
        scale *
        @abs(frequency_b - frequency_a);

    return amplitude_a *
        amplitude_b *
        (
            @exp(-3.5 * distance) -
            @exp(-5.75 * distance)
        );
}
```

For a complete chord:

\\[ R(C)= \sum\_{i\<j} \sum\_{h,k} A\_{i,h}A\_{j,k} R(f\_{i,h},f\_{j,k}) \\]

This could be used to optimize:

- Bass chord spacing.
- FM synthesizer harmony.
- Inharmonic metallic instruments.
- Distorted chord stacks.
- Microtonal tuning.
- Physical resonator ensembles.

Sensory roughness is only one component of perceived consonance. Familiarity, harmonicity, tonal expectations and musical style also matter.

# **Part XVIII — MEGA Techno harmonic engine**

## **40. Electronic music progression library**

Many electronic compositions do not require conventional functional chord progressions. Modal repetition, pedal tones, parallel chords and gradual harmonic mutation are often more appropriate.

| Style            | Example progression                 | Suggested harmony |
| ---------------- | ----------------------------------- | ----------------- |
| Detroit techno   | i – IV – i – ♭VII                   | Dorian            |
| Deep house       | i9 – IV9                            | Dorian            |
| Dub techno       | i7 – i9 – IV7                       | Dorian            |
| Electro          | i – ♭II – i                         | Phrygian          |
| Acid             | i – ♭VII                            | Minor/modal       |
| Industrial       | i – ♭II – ♭V                        | Chromatic         |
| Ambient          | Imaj9 – IImaj9                      | Lydian color      |
| Cosmic techno    | i9 – ♭VImaj7                        | Aeolian           |
| Cinematic techno | i – ♭VI – ♭III – ♭VII               | Minor             |
| Jazz techno      | ii7 – V7 – Imaj7                    | Functional        |
| Minimal          | Single chord with evolving voicings | Modal             |
| Experimental     | Quartal structures                  | Nonfunctional     |

These are original starting points, not prescriptions for the genres.

## **41. Parallel chord movement**

Chord planing moves an entire chord shape without changing its internal intervals.

\\[ C_t=C_0+\Delta_t \\]

```zig
pub fn planeChord(
    source: Chord,
    semitones: i16,
) Chord {
    var result = source;

    for (result.notes[0..result.count]) |*n| {
        n.* += semitones;
    }

    return result;
}
```

This is especially effective for sampled chord stabs, vintage digital house instruments and Detroit-style synthesizer pads.

We should support both chromatic planing and diatonic planing, where the chord shape is moved through scale degrees.

## **42. Pedal-tone harmony**

Keep a bass note fixed while the upper chord changes.

```zig
pub fn addPedalTone(
    chord: Chord,
    bass_note: i16,
) Chord {
    var result = Chord{};

    _ = result.add(bass_note);

    for (chord.notes[0..chord.count]) |note| {
        _ = result.add(note);
    }

    return result;
}
```

For example:

| Bass | Upper structure |
| ---- | --------------- |
| D2   | Dm9             |
| D2   | Gmaj7           |
| D2   | Cmaj9           |
| D2   | Am7             |
| D2   | Dm11            |

This provides evolving harmonic color without destabilizing the bass groove.

# **Part XIX — Interactive progression generator**

## **43. Prototype harmonic sketchpad**

The following is a small interactive demonstration of the proposed engine. It generates editable MIDI chord data using original style templates, scale-degree stacking and inversion-based voice leading.

### **MEGA Progression — harmonic sketchpad**

KeyD

ScaleDorian

Composition styleDetroit technoChord extensions

Triads7ths9ths11ths

Minimize voice movement

Degree 1Dm7D3 F3 A3 C4

Degree 4G7D3 F3 G3 B3

Degree 1Dm7D3 F3 A3 C4

Degree 7Cmaj7C3 E3 G3 B3

&#x20;Next variationExport MIDI event data

This prototype generates chord data and piano-roll representations, not audio or a downloadable MIDI file. Style presets are scale-degree templates rather than trained genre models.

# **Part XX — Arpeggiator architecture**

## **44. Universal arpeggiator modes**

| Mode         | Behavior                            |
| ------------ | ----------------------------------- |
| Up           | Lowest to highest                   |
| Down         | Highest to lowest                   |
| Up/down      | Alternating direction               |
| Down/up      | Reverse alternating direction       |
| As played    | Original input order                |
| Random       | Random chord notes                  |
| Random walk  | Nearby chord notes                  |
| Pendulum     | Symmetrical movement                |
| Outside-in   | Alternate outer voices              |
| Inside-out   | Expand from center                  |
| Fibonacci    | Fibonacci index sequence            |
| Euclidean    | Rhythmic pulse distribution         |
| Polymetric   | Independent pitch and rhythm cycles |
| Markov       | Weighted pitch transitions          |
| Classical    | Diatonic phrase patterns            |
| Harmonic     | Chord and scale-degree combinations |
| Counterpoint | Independent melodic voices          |
| User table   | Programmable note order             |

## **45. Native arpeggio index**

```zig
pub const ArpMode = enum {
    up,
    down,
    pendulum,
    outside_in,
};

pub fn arpIndex(
    mode: ArpMode,
    step: usize,
    notes: usize,
) usize {
    if (notes <= 1) return 0;

    return switch (mode) {
        .up => step % notes,

        .down =>
            notes - 1 - step % notes,

        .pendulum => blk: {
            const period = 2 * (notes - 1);
            const p = step % period;

            break :blk if (p < notes)
                p
            else
                period - p;
        },

        .outside_in => blk: {
            const p = step % notes;

            break :blk if (p % 2 == 0)
                p / 2
            else
                notes - 1 - p / 2;
        },
    };
}
```

## **46. Independent rhythm and pitch cycles**

A major improvement over conventional arpeggiators is to separate pitch order from rhythm.

\\[ p(n)=P[n\bmod N_p] \\]

\\[ r(n)=R[n\bmod N_r] \\]

For a five-note pitch cycle and seven-step rhythmic cycle:

\\[ LCM(5,7)=35 \\]

The combined pattern repeats every 35 steps.

This integrates naturally with our MEGA Tracker and T-1-inspired sequencing architecture.

# **Part XXI — Strumming and humanized performance**

## **47. Chord strumming**

For \\(N\\) voices:

\\[ t_i=t_0+D \left(\frac{i}{N-1}\right)^\alpha \\]

Where:

- \\(D\\) is total strum duration.
- \\(\alpha\\) controls acceleration or deceleration.
- Voice order determines upstroke or downstroke.

```zig
pub fn strumDelay(
    voice: usize,
    voices: usize,
    duration: f64,
    curvature: f64,
    reverse: bool,
) f64 {
    if (voices <= 1) return 0.0;

    const index = if (reverse)
        voices - 1 - voice
    else
        voice;

    const position =
        @as(f64, @floatFromInt(index)) /
        @as(f64, @floatFromInt(voices - 1));

    if (position == 0.0)
        return 0.0;

    return duration *
        @exp(
            @max(curvature, 0.01) *
            @log(position),
        );
}
```

## **48. Performance patterns**

| Pattern           | Articulation                         |
| ----------------- | ------------------------------------ |
| Piano block       | Simultaneous chord                   |
| Piano broken      | Sequential chord tones               |
| Guitar downstroke | Low-to-high string order             |
| Guitar upstroke   | High-to-low string order             |
| Funk stab         | Short syncopated chords              |
| Detroit stab      | Repeated rhythmic chord hits         |
| House piano       | Syncopated octave and chord movement |
| Classical Alberti | Low-high-middle-high                 |
| Harp              | Wide register arpeggiation           |
| Jazz comping      | Sparse offbeat chords                |
| String ensemble   | Staggered entrances                  |
| Brass section     | Accented short notes                 |
| Ambient           | Slowly emerging individual voices    |

Each performance should be stored as a reusable relative-degree pattern rather than fixed MIDI notes.

# **Part XXII — Harmonic-aware melody generation**

## **49. Candidate note scoring**

For each possible melody note \\(n\\):

\\[ S(n)= w_cC(n)+ w_sS(n)+ w_mM(n)+ w_rR(n)+ w_tT(n) \\]

Where the terms represent chord membership, scale membership, melodic movement, register and desired tension.

```zig
pub fn melodyScore(
    candidate: i32,
    previous: i32,
    chord: PitchSet,
    scale: PitchSet,
    strong_beat: bool,
) f64 {
    const pc: u8 =
        @intCast(@mod(candidate, 12));

    var score: f64 = 0.0;

    if (contains(chord, pc)) {
        score += if (strong_beat)
            @as(f64, 4.0)
        else
            2.0;
    } else if (contains(scale, pc)) {
        score += if (strong_beat)
            @as(f64, 0.5)
        else
            2.0;
    } else {
        score -= 4.0;
    }

    const movement: f64 =
        @floatFromInt(@abs(
            candidate - previous
        ));

    score -= 0.2 * movement;

    if (movement > 7.0)
        score -= 2.0;

    return score;
}
```

This provides a basic melody candidate ranking system.

A more sophisticated version should model motifs, phrase boundaries, anticipation, suspension, resolution and repeated melodic contours.

## **50. Motif representation**

```zig
pub const MotifNote = struct {
    degree_offset: i8,

    accidental: i8 = 0,

    duration_ticks: u32,

    velocity: u8 = 100,

    probability: u8 = 255,
};
```

Motif transformations:

| Transformation | Mathematical operation      |
| -------------- | --------------------------- |
| Transposition  | \\(d'=d+k\\)                |
| Inversion      | \\(d'=-d\\)                 |
| Retrograde     | Reverse sequence            |
| Augmentation   | \\(t'=kt\\)                 |
| Diminution     | \\(t'=t/k\\)                |
| Rotation       | Circular sequence shift     |
| Fragmentation  | Select subsequence          |
| Sequence       | Repeat at new degree        |
| Ornamentation  | Insert neighboring notes    |
| Mutation       | Controlled interval changes |

These connect directly to our previous classical composition algorithms.

# **Part XXIII — Counterpoint engine**

## **51. Independent melodic voices**

A true composition system should generate multiple interacting melodic lines rather than treating every voice as part of a block chord.

Each voice has its own:

- Register.
- Rhythmic pattern.
- Melodic contour.
- Motif.
- Interval preferences.
- Articulation.
- Harmonic role.

A simplified counterpoint objective:

\\[ J= w_hJ\_{\mathrm{harmony}} +w_mJ\_{\mathrm{melody}} +w_iJ\_{\mathrm{independence}} +w_rJ\_{\mathrm{resolution}} \\]

### **Voice relationship modes**

| Mode              | Behavior                                                 |
| ----------------- | -------------------------------------------------------- |
| Parallel          | Voices move together                                     |
| Contrary          | Voices move in opposite directions                       |
| Oblique           | One voice remains stationary                             |
| Similar           | Voices move in the same direction by different intervals |
| Canon             | Delayed imitation                                        |
| Inverted canon    | Delayed inverted imitation                               |
| Free counterpoint | Independently generated constrained voices               |

Classical species-counterpoint rules should be selectable profiles, not imposed on every genre.

# **Part XXIV — Chord recognition**

## **52. Detect chords from MIDI notes**

Given an observed pitch-class set \\(O\\) and candidate chord \\(C\\):

\\[ S(C)= w_i|O\cap C| -w_m|C\setminus O| -w_e|O\setminus C| \\]

### `recognition.zig`

```zig
pub fn chordMatchScore(
    observed: PitchSet,
    candidate: PitchSet,
) f64 {
    const common: f64 =
        @floatFromInt(
            @popCount(observed & candidate)
        );

    const missing: f64 =
        @floatFromInt(
            @popCount(candidate & ~observed)
        );

    const extra: f64 =
        @floatFromInt(
            @popCount(observed & ~candidate)
        );

    return common * 2.0 -
        missing * 1.5 -
        extra * 1.0;
}
```

Evaluate every supported chord quality at every root.

With 100 chord templates:

\\[ 12\times100=1200 \\]

Only 1,200 candidate comparisons are needed for a basic recognition pass.

The final ranking should also consider bass note, key, previous harmony and note duration.

## **53. Detect chords from audio**

Reuse the spectral engine to construct a chromagram.

For each spectral component:

\\[ p(f)= \operatorname{round} \left[ 69+12\log_2(f/440) \right]\bmod12 \\]

Accumulate spectral energy into twelve pitch classes.

The production system should include:

| Stage                        | Function                       |
| ---------------------------- | ------------------------------ |
| STFT or constant-Q transform | Frequency analysis             |
| Harmonic weighting           | Reduce overtone confusion      |
| Tuning estimation            | Account for detuned recordings |
| Chroma extraction            | Pitch-class energy             |
| Bass analysis                | Root and inversion evidence    |
| Template matching            | Chord candidates               |
| Temporal smoothing           | Reduce rapid false changes     |
| Viterbi decoding             | Find likely chord sequence     |
| Confidence                   | Report ambiguous results       |

This would allow users to drag a recording into the DAW and generate an editable harmonic timeline.

# **Part XXV — Microtonal chord generation**

## **54. Generalized equal temperament**

For an equal temperament with \\(N\\) divisions per octave:

\\[ f(k)=f_0\\,2^{k/N} \\]

```zig
pub fn edoFrequency(
    root_frequency: f64,
    steps: f64,
    divisions: f64,
) f64 {
    return root_frequency *
        @exp2(steps / divisions);
}
```

| Tuning          | Application                                |
| --------------- | ------------------------------------------ |
| 12-TET          | Standard Western equal temperament         |
| 19-TET          | Alternative thirds and harmonic structures |
| 24-TET          | Quarter-tone pitch grid                    |
| 31-TET          | Meantone-like interval relationships       |
| 53-TET          | Fine approximation of many just intervals  |
| Just intonation | Rational frequency relationships           |
| Bohlen–Pierce   | Non-octave repeating harmony               |
| Custom Scala    | User-defined tunings                       |

## **55. Just intonation**

A just major triad uses:

\\[ 1:\frac54:\frac32 \\]

A just minor triad can use:

\\[ 1:\frac65:\frac32 \\]

```zig
pub fn ratioToCents(
    numerator: f64,
    denominator: f64,
) f64 {
    return 1200.0 *
        @log2(numerator / denominator);
}
```

The native synth engines should receive exact frequencies or continuous pitch values rather than being restricted to integer MIDI note numbers.

For external instruments, use supported MPE, MIDI tuning or per-note pitch mechanisms.

# **Part XXVI — Polyphonic chord morphing**

## **56. Continuous movement between chords**

This is one of the most interesting features to borrow conceptually from Chordjam.

After establishing a voice assignment between two chords:

\\[ p_i(t)=(1-t)a_i+tb_i \\]

Because pitch is logarithmic, interpolating semitone values produces exponential frequency glides.

```zig
pub fn morphPitch(
    start_note: f64,
    end_note: f64,
    amount: f64,
) f64 {
    const t =
        @max(0.0, @min(1.0, amount));

    return start_note +
        t * (end_note - start_note);
}
```

### **Polyphonic chord morph**

Morph position

0%

Voice 1

**130.8 Hz**

Voice 2

**196.0 Hz**

Voice 3

**311.1 Hz**

Voice 4

**466.2 Hz**

Independent continuous pitch interpolation. More complex chord changes require optimized voice assignment and handling of entering or departing voices.

Additional morph dimensions could include chord density, inversion, register, tuning, rhythm, velocity, synthesis parameters and formant characteristics.

# **Part XXVII — Genetic harmonic composition**

## **57. Evolutionary progression generation**

Represent a progression as a musical genome.

```zig
pub const ChordGene = struct {
    degree: i8,

    quality: u8,
    inversion: u8,

    extension: u8,

    duration_ticks: u32,

    borrowed_mode: u8,

    velocity: u8,

    voicing_spread: f32,
};

pub fn ProgressionGenome(
    comptime Length: usize,
) type {
    return struct {
        genes: [Length]ChordGene,
        seed: u64,
    };
}
```

The evolutionary process:

```plaintext
Initial population
       │
       ▼
Generate candidate progressions
       │
       ▼
Evaluate harmonic fitness
       │
       ├── Voice leading
       ├── Tension curve
       ├── Style compatibility
       ├── Novelty
       ├── Melody compatibility
       └── User preferences
       │
       ▼
Select promising candidates
       │
       ▼
Mutation and crossover
       │
       └──── Repeat
```

## **58. Fitness function**

\\[ F= w_hH+ w_vV+ w_tT+ w_nN+ w_sS \\]

The user can choose which qualities to optimize.

| Mutation             | Musical result                 |
| -------------------- | ------------------------------ |
| Change degree        | Alternative harmonic function  |
| Change quality       | Major/minor or altered harmony |
| Add extension        | Increased harmonic color       |
| Remove extension     | Simplification                 |
| Change inversion     | Alternative voice leading      |
| Borrow mode          | Chromatic variation            |
| Change duration      | Harmonic rhythm                |
| Replace cadence      | Different phrase ending        |
| Insert passing chord | Increased movement             |
| Duplicate motif      | Structural repetition          |
| Transpose section    | Modulation                     |
| Apply PLR            | Chromatic transformation       |

A user rating system could gradually influence the generator without requiring a neural network.

# **Part XXVIII — Native harmonic timeline**

## **59. DAW-wide chord track**

The most important architectural decision is to make harmony a shared project-level resource.

```plaintext
                 HARMONIC TIMELINE
         Dm9 ── G13 ── Cmaj9 ── Am11
                        │
       ┌────────────────┼─────────────────┐
       ▼                ▼                 ▼
  Bass generator    Chord synth       Melody engine
       │                │                 │
       ▼                ▼                 ▼
  MEGA Tracker      MEGA Poly        MEGA Counterpoint
       │                │                 │
       └────────────────┼─────────────────┘
                        ▼
                    Arrangement
```

### `harmonic_event.zig`

```zig
pub const HarmonicEvent = struct {
    id: u64,

    start_tick: i64,
    duration_ticks: i64,

    root: u8,

    chord_mask: PitchSet,
    scale_mask: PitchSet,

    bass_note: ?i16 = null,

    voicing: Chord,

    tension: f32 = 0.0,

    locked: bool = false,
};
```

## **60. Harmonic follower modes**

Every instrument or MIDI track should be able to subscribe to the chord track.

| Follower mode   | Behavior                                |
| --------------- | --------------------------------------- |
| Root            | Follow chord root                       |
| Bass            | Follow explicit bass note               |
| Third           | Follow chord third                      |
| Seventh         | Follow guide tones                      |
| Top voice       | Follow highest voiced note              |
| Chord           | Receive complete voicing                |
| Scale           | Follow active scale                     |
| Chord tones     | Restrict notes to chord                 |
| Relative degree | Map existing motif into harmony         |
| Counterpoint    | Generate independent compatible voice   |
| Transpose       | Move existing MIDI material             |
| Preserve        | Maintain original notes                 |
| Divisi          | Assign individual voices to instruments |

This allows users to change one progression and immediately update an entire composition.

# **Part XXIX — Real-time MIDI event architecture**

## **61. Note lifecycle**

Chord generators must correctly release every note they generate. Otherwise, chord changes, sustain pedals, retriggering and overlapping triggers can produce stuck notes.

```zig
pub const NoteEvent = struct {
    sample_offset: u32,

    note_id: u32,
    channel: u8,

    pitch: f64,
    velocity: f32,

    kind: enum {
        note_on,
        note_off,
        pitch_change,
        pressure,
        timbre,
    },
};
```

Each input trigger should own the generated output note IDs.

```zig
pub const TriggerState = struct {
    input_note_id: u32,

    generated_ids: [16]u32 = @splat(0),

    generated_count: usize = 0,

    active: bool = false,
};
```

When a trigger is released, the engine releases the exact voices it created, even if the chord definition has changed since note-on.

## **62. Chord transition policies**

| Policy     | Behavior                            |
| ---------- | ----------------------------------- |
| Retrigger  | Release and restart all voices      |
| Legato     | Preserve common tones               |
| Voice lead | Move existing voices where possible |
| Glide      | Continuously interpolate pitch      |
| Hold       | Keep current chord until release    |
| Quantized  | Change at next musical boundary     |
| Crossfade  | Overlap old and new voice groups    |
| Strum      | Transition voices sequentially      |

The native DAW should use stable note IDs internally and translate them into the appropriate external MIDI representation.

# **Part XXX — Studio Lab integration**

## **63. Programmable harmony primitives**

| Primitive                     | Function                      |
| ----------------------------- | ----------------------------- |
| `harmony.pitch.class`         | Pitch-class conversion        |
| `harmony.set.transpose`       | Pitch-set transposition       |
| `harmony.set.intersect`       | Common pitch classes          |
| `harmony.scale.degree`        | Scale-degree mapping          |
| `harmony.scale.quantize`      | Scale-constrained pitch       |
| `harmony.chord.build`         | Chord construction            |
| `harmony.chord.diatonic`      | Diatonic chord generation     |
| `harmony.chord.stack`         | Generalized interval stacking |
| `harmony.chord.invert`        | Chord inversion               |
| `harmony.chord.drop`          | Drop voicing                  |
| `harmony.chord.plane`         | Parallel chord movement       |
| `harmony.chord.borrow`        | Modal interchange             |
| `harmony.chord.reflect`       | Negative harmony              |
| `harmony.chord.substitute`    | Harmonic substitution         |
| `harmony.leading.cost`        | Voice-leading scoring         |
| `harmony.leading.optimize`    | Global voicing optimization   |
| `harmony.progression.markov`  | Stochastic progressions       |
| `harmony.progression.genetic` | Evolutionary composition      |
| `harmony.progression.tension` | Tension-driven generation     |
| `harmony.geometry.tonnetz`    | Lattice-based harmony         |
| `harmony.geometry.torus`      | Geometric harmonic navigation |
| `harmony.arp.index`           | Arpeggiator ordering          |
| `harmony.strum`               | Per-voice articulation        |
| `harmony.melody.score`        | Melodic candidate evaluation  |
| `harmony.counterpoint`        | Independent melodic voices    |
| `harmony.detect.chord`        | Chord recognition             |
| `harmony.detect.key`          | Key estimation                |
| `harmony.tuning.edo`          | Equal temperament             |
| `harmony.tuning.just`         | Rational tuning               |
| `harmony.morph`               | Polyphonic chord morphing     |

## **64. Proposed programmable composition language**

```plaintext
composition MotorCity {

    harmony {
        root = D;
        scale = dorian;

        progression = [
            i9,
            IV13,
            i11,
            bVIImaj9
        ];

        bars_per_chord = 2;
    }

    voicing {
        voices = 5;
        register = C3 .. C6;

        common_tones = preserve;
        minimize_motion = true;

        spread = 0.65;
        rootless = false;
    }

    bass {
        source = harmony.root;

        rhythm = euclidean(5, 16);
        octave = -2;

        passing_notes = 15%;
    }

    melody {
        source = harmony.scale;

        chord_tone_probability = 70%;
        maximum_leap = 7 semitones;

        motif = [0, 2, 4, 2, 1, -1];
        length = 7 steps;
    }

    chords {
        rhythm = euclidean(3, 8);

        strum = 12 ms;
        velocity_variation = 8%;
    }

    modulation {
        every = 16 bars;
        method = neo_riemannian;
        probability = 25%;
    }
}
```

This is proposed Studio Lab DSL syntax, not executable Zig.

# **Part XXXI — Factory chord progression library**

## **65. Original electronic music presets**

| Preset               | Key or mode      | Progression                   |
| -------------------- | ---------------- | ----------------------------- |
| Motor City Soul      | D Dorian         | Dm9 – G13                     |
| Belleville Nights    | A Dorian         | Am7 – D9 – Am9 – Gmaj7        |
| Warehouse Dub        | C Dorian         | Cm9 – F7 – Cm11               |
| Detroit Future       | F♯ minor         | F♯m9 – Dmaj7 – E6             |
| Electro Computer     | E Phrygian       | Em – Fmaj7 – Em               |
| Cosmic Transmission  | C Lydian         | Cmaj7♯11 – Dadd9              |
| Underground Jazz     | C major          | Dm9 – G13 – Cmaj9             |
| Acid Cathedral       | A harmonic minor | Am – Fmaj7 – E7♭9             |
| Industrial Motion    | C minor          | Cm – D♭ – G♭                  |
| Midnight Stabs       | G Dorian         | Gm9 – C13                     |
| Future Funk          | F Mixolydian     | F7 – E♭maj7 – B♭maj7          |
| Magnetic Soul        | E minor          | Em9 – Am11 – Cmaj9            |
| Deep Space           | C minor          | Cm9 – A♭maj9 – E♭maj7         |
| Analog Dreams        | A major          | Amaj9 – F♯m9 – Dmaj7          |
| Warehouse Suspension | D minor          | Dsus2 – Dm11 – Dsus4          |
| Chromatic City       | Chromatic        | Cmaj7 – Emaj7 – A♭maj7        |
| Mechanical Harmony   | Quartal          | C–F–B♭–E♭ structures          |
| Subterranean         | D Phrygian       | Dm – E♭maj7 – Cm              |
| Infinite Dorian      | D Dorian         | Procedural modal variations   |
| Cosmic Torus         | Chromatic        | Geometric PLR transformations |

## **66. Factory library targets**

| Asset                         | Proposed quantity |
| ----------------------------- | ----------------- |
| Scale definitions             | 200               |
| Chord templates               | 250               |
| Voicing strategies            | 40                |
| Progression templates         | 500               |
| Jazz substitutions            | 100               |
| Classical harmonic patterns   | 200               |
| Electronic music progressions | 300               |
| Arpeggiator patterns          | 200               |
| Bassline patterns             | 200               |
| Melodic motifs                | 500               |
| Chord rhythms                 | 250               |
| Strumming profiles            | 40                |
| Generative algorithms         | 30                |
| Microtonal tuning presets     | 100               |

These are proposed content-development targets. The patterns should be original, algorithmically generated or appropriately licensed.

# **Part XXXII — Native repository architecture**

```plaintext
packages/
├── music-theory/
│   ├── pitch.zig
│   ├── pitch_set.zig
│   ├── intervals.zig
│   ├── scale.zig
│   ├── chord.zig
│   ├── chord_library.zig
│   ├── scale_library.zig
│   └── notation.zig
│
├── music-tuning/
│   ├── edo.zig
│   ├── just_intonation.zig
│   ├── scala.zig
│   └── adaptive_tuning.zig
│
├── mega-harmony/
│   ├── voicing/
│   │   ├── inversion.zig
│   │   ├── drop.zig
│   │   ├── spread.zig
│   │   ├── guitar.zig
│   │   ├── constraints.zig
│   │   └── candidate_generator.zig
│   │
│   ├── voice_leading/
│   │   ├── cost.zig
│   │   ├── assignment.zig
│   │   ├── dynamic_programming.zig
│   │   └── counterpoint.zig
│   │
│   ├── progression/
│   │   ├── functional.zig
│   │   ├── modal.zig
│   │   ├── markov.zig
│   │   ├── tension.zig
│   │   ├── genetic.zig
│   │   └── graph_search.zig
│   │
│   ├── transformations/
│   │   ├── borrowed.zig
│   │   ├── secondary_dominant.zig
│   │   ├── tritone.zig
│   │   ├── negative.zig
│   │   ├── neo_riemannian.zig
│   │   └── modulation.zig
│   │
│   ├── geometry/
│   │   ├── circle_of_fifths.zig
│   │   ├── tonnetz.zig
│   │   ├── torus.zig
│   │   └── harmonic_walk.zig
│   │
│   ├── performance/
│   │   ├── arpeggiator.zig
│   │   ├── strum.zig
│   │   ├── rhythm.zig
│   │   ├── humanize.zig
│   │   └── chord_morph.zig
│   │
│   ├── composition/
│   │   ├── melody.zig
│   │   ├── bassline.zig
│   │   ├── motif.zig
│   │   ├── counterpoint.zig
│   │   └── orchestration.zig
│   │
│   ├── analysis/
│   │   ├── chord_detection.zig
│   │   ├── key_detection.zig
│   │   ├── chroma.zig
│   │   ├── viterbi.zig
│   │   └── roughness.zig
│   │
│   ├── timeline/
│   │   ├── harmonic_event.zig
│   │   ├── chord_track.zig
│   │   ├── follower.zig
│   │   └── scenes.zig
│   │
│   ├── midi/
│   ├── presets/
│   ├── tests/
│   └── benchmarks/
│
├── mega-tracker/
├── mega-poly/
├── mega-fm/
├── mega-wave/
└── studio-lab/
```

# **Part XXXIII — Performance engineering**

## **67. Data-oriented musical processing**

Unlike nonlinear audio synthesis, most harmony operations are not computationally expensive.

| Operation                       | Complexity                         |
| ------------------------------- | ---------------------------------- |
| Pitch-set intersection          | O(1)                               |
| Scale membership                | O(1)                               |
| Pitch-set transposition         | O(1)                               |
| Chord construction              | O(V)                               |
| Chord recognition               | O(K)                               |
| Markov selection                | O(K)                               |
| Basic voice-leading score       | O(V)                               |
| Pairwise counterpoint penalties | O(V²)                              |
| Global voicing optimization     | O(TK²V²) with pairwise penalties   |
| Genetic search                  | Population and iteration dependent |

For the real-time engine:

- Precompute chord templates and scale masks.
- Compile progression assets into typed events.
- Use fixed-capacity note pools.
- Resolve parameter and instrument IDs before playback.
- Keep expensive harmonic searches off the audio thread.
- Use deterministic random seeds.
- Preserve exact sample-offset MIDI scheduling.
- Avoid allocations and locks during audio processing.

The twelve-bit representation is particularly suitable for a lightweight ARM64 groovebox implementation.

# **Part XXXIV — Native Zig validation**

## **68. Fundamental unit tests**

```zig
const std = @import("std");

test "C major pitch set" {
    const mask = makeSet(
        &.{ 0, 4, 7 },
    );

    try std.testing.expectEqual(
        @as(PitchSet, 145),
        mask,
    );
}

test "transpose chord by octave" {
    const mask = makeSet(
        &.{ 0, 4, 7 },
    );

    try std.testing.expectEqual(
        mask,
        transposeSet(mask, 12),
    );
}

test "minor ninth construction" {
    const chord = buildChord(
        60,
        &.{ 0, 3, 7, 10, 14 },
    );

    try std.testing.expectEqualSlices(
        i16,
        &.{ 60, 63, 67, 70, 74 },
        chord.notes[0..chord.count],
    );
}

test "relative transformation is involutive" {
    const original = Triad{
        .root = 0,
        .minor = false,
    };

    const relative = transformTriad(
        original,
        .relative,
    );

    const restored = transformTriad(
        relative,
        .relative,
    );

    try std.testing.expectEqual(
        original,
        restored,
    );
}

test "identical voicings have no motion cost" {
    const notes = [_]i16{
        60, 64, 67, 71,
    };

    const cost = leadingCost(
        &notes,
        &notes,
        .{ .register = 0.0 },
    );

    try std.testing.expectEqual(
        @as(f64, 0.0),
        cost,
    );
}

test "negative harmony applied twice" {
    const chord = makeSet(
        &.{ 0, 4, 7 },
    );

    const reflected =
        negativeHarmony(chord, 7);

    try std.testing.expectEqual(
        chord,
        negativeHarmony(reflected, 7),
    );
}

test "equal temperament octave" {
    try std.testing.expectApproxEqAbs(
        @as(f64, 880.0),
        edoFrequency(440.0, 19.0, 19.0),
        1e-10,
    );
}
```

## **69. Professional validation requirements**

| Test                | Acceptance requirement                 |
| ------------------- | -------------------------------------- |
| Chord construction  | Correct intervals                      |
| Scale membership    | Correct pitch-class mapping            |
| Negative degrees    | Correct octave behavior                |
| Voice leading       | Minimum cost within candidate set      |
| Chord recognition   | Correct ranking and ambiguity handling |
| Modulation          | Valid harmonic transition              |
| MIDI lifecycle      | No stuck notes                         |
| MPE                 | Independent pitch movement             |
| Arpeggiator         | Correct note ordering                  |
| Timing              | Block-size-independent events          |
| Polymeter           | Correct cycle repetition               |
| Randomization       | Deterministic seed recall              |
| Microtonality       | Correct frequency ratios               |
| Project recall      | Exact harmonic state restoration       |
| Live editing        | No interrupted note ownership          |
| Real-time execution | Zero callback allocations              |

# **Part XXXV — Academic and open-source research**

## **70. Music theory and mathematical foundations**

| Reference                                         | Application                              |
| ------------------------------------------------- | ---------------------------------------- |
| A Geometry of Music                               | Geometric chord spaces and voice leading |
| Generalized Musical Intervals and Transformations | Mathematical transformation theory       |
| The Structure of Atonal Music                     | Pitch-class set theory                   |
| Harmonic Experience                               | Harmonic relationships and tuning        |
| The Study of Counterpoint                         | Species counterpoint                     |
| Tuning, Timbre, Spectrum, Scale                   | Timbre-dependent tuning                  |
| The Jazz Theory Book                              | Extended jazz harmony                    |
| The Craft of Musical Composition                  | Harmonic and melodic organization        |
| Carol Krumhansl                                   | Cognitive key profiles                   |
| Richard Cohn                                      | Neo-Riemannian theory                    |
| Plomp and Levelt                                  | Sensory consonance                       |
| Fred Lerdahl                                      | Tonal pitch space                        |
| David Cope                                        | Algorithmic composition                  |
| Godfried Toussaint                                | Euclidean rhythms                        |

## **71. Open-source engineering references**

| Project                                                                        | Research application                                |
| ------------------------------------------------------------------------------ | --------------------------------------------------- |
| [music21](https://github.com/cuthbertLab/music21?utm_source=chatgpt.com)       | Music theory, analysis and symbolic composition     |
| [Tonal](https://github.com/tonaljs/tonal?utm_source=chatgpt.com)               | Chord and scale representations                     |
| [TidalCycles](https://github.com/tidalcycles/Tidal?utm_source=chatgpt.com)     | Algorithmic pattern transformations                 |
| [Strudel](https://strudel.cc/?utm_source=chatgpt.com)                          | Interactive generative music                        |
| [Sonic Pi](https://github.com/sonic-pi-net/sonic-pi?utm_source=chatgpt.com)    | Live algorithmic composition                        |
| [Opusmodus](https://opusmodus.com/?utm_source=chatgpt.com)                     | Symbolic composition research; commercial reference |
| [Magenta](https://github.com/magenta/magenta?utm_source=chatgpt.com)           | Machine-learning music generation                   |
| [Essentia](https://github.com/MTG/essentia?utm_source=chatgpt.com)             | Audio-based harmonic analysis                       |
| [librosa](https://github.com/librosa/librosa?utm_source=chatgpt.com)           | Chroma and spectral feature extraction              |
| [Stochas](https://github.com/surge-synthesizer/stochas?utm_source=chatgpt.com) | Probabilistic sequencing                            |
| [Orca](https://github.com/hundredrabbits/Orca?utm_source=chatgpt.com)          | Programmable musical event generation               |
| [CLAP](https://github.com/free-audio/clap?utm_source=chatgpt.com)              | Plugin integration                                  |

The current maintenance status and licenses of these projects should be reviewed before incorporating their code.

# **Part XXXVI — Master development roadmap**

## **72. MEGA Harmony development backlog**

### **MEGA Harmony implementation plan**

0/30

Pitch-class and interval mathematics

P0

Universal scale library

P0

Chord template library

P0

Diatonic chord generation

P0

Inversions and drop voicings

P0

Voicing candidate generation

P0

Voice-leading optimizer

P0

Harmonic timeline

P0

MIDI note lifecycle

P0

Chord pad performance

P0

Arpeggiator

P0

Strumming and chord rhythms

P0

Markov progression generator

P1

Modal interchange

P1

Secondary dominants and substitutions

P1

Tension-driven progressions

P1

Melody and bassline followers

P1

Neo-Riemannian transformations

P1

Negative harmony

P1

Polyphonic chord morphing

P1

MIDI chord recognition

P1

Audio chord detection

P2

Counterpoint engine

P2

Microtonal adaptive tuning

P2

Tonnetz and harmonic torus

P2

Genetic composition

P2

Timbre-aware chord optimization

P2

Studio Lab integration

P2

Standalone CLAP MIDI plugin

P2

ARM64 groovebox integration

P2

Copy development backlog

# **Part XXXVII — Original flagship composition technologies**

## **73. Features that could distinguish our DAW**

| Original technology      | Concept                                                  |
| ------------------------ | -------------------------------------------------------- |
| **Harmony Graph**        | Searchable graph of harmonic possibilities               |
| **Harmony Torus**        | Compose through geometric navigation                     |
| **Harmony Genetics**     | Evolve progressions according to user preferences        |
| **Harmony Physics**      | Optimize chords against actual instrument spectra        |
| **Harmony Morph**        | Continuous polyphonic harmonic transformations           |
| **Harmony Matrix**       | Route independent chord voices to different instruments  |
| **Harmony Counterpoint** | Generate interacting melodic lines                       |
| **Harmony Tracker**      | Harmonic-aware tracker commands                          |
| **Harmony Stem**         | Extract and follow harmony from separated audio          |
| **Harmony Material**     | Tune physical resonators to harmonic structures          |
| **Harmony Circuit**      | Map musical relationships into analog circuit modulation |
| **Harmony Fractal**      | Recursive harmonic and rhythmic structures               |
| **Harmony Motion**       | Draw tension and movement trajectories                   |
| **Harmony Swarm**        | Multiple melodic agents exploring harmonic space         |
| **Harmony Orchestra**    | Automatic instrumental voice distribution                |
| **Harmony Lab**          | User-programmable musical algorithms                     |

## **74. The complete native composition workstation**

**Chord Studio**

Chord construction, voicings, substitutions and performance pads.

**Harmonic Geometry**

Circle of fifths, Tonnetz, torus and geometric composition.

**Composition Graph**

Independent bass, melody, harmony and counterpoint generators.

**Harmonic Tracker**

Scale-degree sequencing, parameter locks and polymetric patterns.

**Generative Laboratory**

Markov chains, genetic composition and stochastic exploration.

**Studio Lab**

Programmable musical primitives and custom composition algorithms.

The most powerful aspect of this architecture is that it can exist independently of the DAW. The same native Zig library could power a standalone MIDI composition plugin, an embedded hardware groovebox, a tracker instrument and a complete desktop composition workstation.

**Implementation status:** The Zig functions above are original, uncompiled reference prototypes. Selected commercial features were verified against manufacturer documentation, while the broader plugin inventory remains a research backlog. The voicing candidate generator, full MIDI scheduler, audio chord detection, genetic search and adaptive tuning systems still require implementation. The transition probabilities, tension weights and genre profiles are illustrative rather than learned from musical datasets.

# **Recommended next collection — MEGA Rhythm & Algorithmic Sequencing**

The logical next step would be to develop the rhythm counterpart to this harmonic engine, going considerably deeper than a traditional step sequencer.

| Technology                   | Mathematical foundation                 |
| ---------------------------- | --------------------------------------- |
| Euclidean rhythms            | Modular arithmetic                      |
| Polyrhythms                  | Rational frequency relationships        |
| Polymeters                   | Least common multiples                  |
| African timeline patterns    | Cyclic rhythmic structures              |
| Swing and shuffle            | Nonlinear time mapping                  |
| Groove extraction            | Statistical timing analysis             |
| Fractal rhythms              | Recursive subdivision                   |
| Fibonacci rhythms            | Integer sequences                       |
| Cellular automata            | Discrete dynamical systems              |
| Markov rhythms               | Stochastic transitions                  |
| Chaotic sequencing           | Nonlinear dynamical systems             |
| Rhythmic genetics            | Evolutionary optimization               |
| T-1-style sequencing         | Parameterized pattern generation        |
| Rhythmic counterpoint        | Independent interacting rhythmic voices |
| Geometric sequencing         | Circular and multidimensional paths     |
| Intelligent drum programming | Instrument-aware rhythmic constraints   |

Combined with MEGA Harmony, this would give us a complete native algorithmic composition engine capable of generating harmony, melody, bass, percussion and performance articulation as interconnected musical systems.