# **MEGA Score — Native Zig Sheet Music & MIDI Sequencer**

For our DAW, I want to approach sheet music as a **fully interactive composition and sequencing environment**, not simply a notation editor that exports MIDI.

Imagine the editing capabilities of Ableton's piano roll combined with the notation capabilities of Dorico, MuseScore and Sibelius. You could compose directly on a musical staff, switch to a piano roll to adjust individual notes, open the same composition in MEGA Tracker, and play everything through our native synthesizers.

All editors would operate on the same underlying musical data.

This would be particularly powerful when combined with our MEGA Harmony chord generator, classical pattern algorithms, counterpoint engine and eventual hardware groovebox.

## **1. Unified composition architecture**

The key architectural rule is that **the sheet music, piano roll and tracker must not maintain separate copies of the composition**. They are different projections of the same musical document, with additional notation and performance metadata where necessary.

## **2. Professional software research targets**

| Software         | Features to incorporate                                      |
| ---------------- | ------------------------------------------------------------ |
| Dorico           | Intelligent engraving, independent voices, rhythmic notation |
| MuseScore Studio | Score editing, notation library, orchestral playback         |
| Sibelius         | Magnetic layout, score navigation, articulation              |
| Finale           | Detailed engraving and notation customization                |
| Logic Pro        | Integrated score and MIDI editing                            |
| Cubase           | Score editor, expression maps and MIDI sequencing            |
| Ableton Live     | Loop-based MIDI clips, note transformations                  |
| FL Studio        | Piano roll editing and procedural note manipulation          |
| Bitwig Studio    | Per-note expression and modular note processing              |
| StaffPad         | Pen-based notation input                                     |
| Guitar Pro       | Tablature and instrument-specific articulation               |
| Notion           | Notation-driven composition and playback                     |
| Hookpad          | Harmony-aware melodic composition                            |
| LilyPond         | Algorithmic music engraving                                  |
| REAPER           | MIDI notation and flexible event editing                     |

These are design research references, not a freshly verified audit of every product's current capabilities.

# **Part I — The sheet music clip**

## **3. A new type of DAW clip**

I would introduce a **Score Clip** that behaves exactly like a MIDI clip in the arrangement and session views, but opens a complete notation editor.

### **MEGA Score — Clip 01**

4/4 · 120 BPM

ScorePiano rollTracker

Insert position

Beat 1

Note duration

𝅝𝅗𝅥♩♪

C

D

E

F

G

A

B

Select nextTranspose +Transpose −

Tempo

120 BPM

Clear clipExport note data

Interactive editor prototype. All three views share the same note data. This demonstration uses simplified engraving and exports JSON event data rather than playing audio.

The production version would allow direct mouse, keyboard, touchscreen, stylus and MIDI keyboard input.

# **Part II — Master feature specification**

## **4. Score editing features**

| Category      | Requirements                                           |
| ------------- | ------------------------------------------------------ |
| Note entry    | Whole through 128th notes, dotted notes, tuplets       |
| Pitch         | Accidentals, enharmonic spelling, octave displacement  |
| Staff         | Treble, bass, alto, tenor, percussion and custom clefs |
| Voices        | Independent rhythmic voices on each staff              |
| Chords        | Simultaneous notes, inversions, chord symbols          |
| Rhythm        | Rests, ties, syncopation, nested tuplets               |
| Articulation  | Staccato, legato, marcato, accents, tenuto             |
| Dynamics      | ppp–fff, crescendos, diminuendos, hairpins             |
| Ornamentation | Trills, mordents, turns, grace notes                   |
| Expression    | Vibrato, glissando, portamento, tremolo                |
| Pedals        | Sustain, sostenuto and soft pedal                      |
| Structure     | Repeats, endings, codas, rehearsal marks               |
| Meter         | Simple, compound, asymmetric and changing meters       |
| Key           | Key signatures, modal scales, custom accidentals       |
| Tempo         | Tempo changes, ramps, ritardando, accelerando          |
| Lyrics        | Syllables, melisma, multiple verses                    |
| Instruments   | Transposing instruments, ranges and articulations      |
| Tablature     | Guitar, bass and configurable string instruments       |
| Percussion    | Drum maps and specialized noteheads                    |
| Microtonality | Quarter tones, custom tunings and accidentals          |
| Engraving     | Beams, stems, slurs, spacing and collision avoidance   |

## **5. DAW-specific sequencing features**

| Feature              | Implementation                                |
| -------------------- | --------------------------------------------- |
| Clip looping         | Repeat score fragments                        |
| Clip launch          | Quantized session triggering                  |
| Note probability     | Conditional notation playback                 |
| Velocity editing     | Independent performance lane                  |
| Microtiming          | Performance offsets without changing notation |
| Groove               | Swing and extracted rhythmic feel             |
| Ratchets             | Repeated performance events                   |
| Parameter locks      | Per-note synthesizer control                  |
| MPE                  | Independent note expression                   |
| Chord following      | MEGA Harmony integration                      |
| Scale-degree editing | Relative melodic composition                  |
| Generative phrases   | Algorithmic note insertion                    |
| Clip automation      | Instrument and effect parameters              |
| Audio rendering      | Freeze and bounce score clips                 |
| MIDI recording       | Real-time transcription into notation         |
| Step recording       | Enter notes with predetermined durations      |
| Linked editing       | Multiple instances of a score clip            |
| Polymeter            | Independent staff and track meters            |
| Comping              | Multiple recorded performance takes           |

# **Part III — Musical time mathematics**

## **6. Integer musical time**

We should not store note positions as floating-point seconds.

Instead, use integer musical ticks with a high-resolution project timebase.

For our native engine, I propose:

\\[ PPQ=960000 \\]

PPQ means pulses per quarter note.

| Note duration           | Quarter-note units | Internal ticks |
| ----------------------- | ------------------ | -------------- |
| Whole                   | 4                  | 3,840,000      |
| Half                    | 2                  | 1,920,000      |
| Quarter                 | 1                  | 960,000        |
| Eighth                  | 1/2                | 480,000        |
| Sixteenth               | 1/4                | 240,000        |
| Thirty-second           | 1/8                | 120,000        |
| Sixty-fourth            | 1/16               | 60,000         |
| Dotted quarter          | 3/2                | 1,440,000      |
| Eighth-note triplet     | 1/3                | 320,000        |
| Quarter-note quintuplet | 4/5                | 768,000        |

A high PPQ supports precise timing, but cannot represent every possible tuplet ratio exactly. Therefore, the notation model should also support rational durations.

### `musical_time.zig`

```zig
pub const Tick = i64;
pub const PPQ: Tick = 960_000;

pub const Duration = enum(u8) {
    whole,
    half,
    quarter,
    eighth,
    sixteenth,
    thirty_second,
    sixty_fourth,
    one_twenty_eighth,

    pub fn ticks(self: Duration) Tick {
        return @divExact(
            PPQ * 4,
            @as(Tick, 1) <<
                @as(u6, @intCast(@intFromEnum(self))),
        );
    }
};
```

## **7. Rational note durations**

A musical duration can be represented as a fraction of a quarter note:

\\[ D=\frac{a}{b} \\]

For a dotted note:

\\[ D\_{\mathrm{dotted}}= D\left(2-\frac{1}{2^n}\right) \\]

For a tuplet containing \\(p\\) notes in the time normally occupied by \\(q\\):

\\[ D\_{\mathrm{tuplet}}=D\frac{q}{p} \\]

### `rational.zig`

```zig
pub const Rational = struct {
    numerator: i64,
    denominator: i64,

    pub fn toTicks(self: Rational) Tick {
        const scaled =
            @as(i128, self.numerator) * PPQ;

        return @intCast(
            @divTrunc(
                scaled,
                self.denominator,
            ),
        );
    }

    pub fn asFloat(self: Rational) f64 {
        return
            @as(f64, @floatFromInt(self.numerator)) /
            @as(f64, @floatFromInt(self.denominator));
    }
};
```

Example definitions:

```zig
const quarter = Rational{
    .numerator = 1,
    .denominator = 1,
};

const dotted_eighth = Rational{
    .numerator = 3,
    .denominator = 4,
};

const eighth_triplet = Rational{
    .numerator = 1,
    .denominator = 3,
};
```

The production rational library should normalize fractions, validate denominators and detect arithmetic overflow. Tuplet boundaries should be calculated from absolute rational positions rather than repeatedly adding rounded tick durations.

# **Part IV — Universal note representation**

## **8. Separate notation pitch from sounding pitch**

MIDI note 61 could represent C♯ or D♭.

Although these have the same frequency in twelve-tone equal temperament, they have different musical notation and harmonic meaning.

We must preserve the spelling.

### `pitch.zig`

```zig
pub const Letter = enum(u8) {
    c, d, e, f, g, a, b,
};

pub const SpelledPitch = struct {
    letter: Letter,
    octave: i8,

    // -2 = double flat
    // -1 = flat
    //  0 = natural
    // +1 = sharp
    // +2 = double sharp
    accidental: i8 = 0,

    cents: f32 = 0.0,

    pub fn midi(self: SpelledPitch) i16 {
        const natural = [7]i16{
            0, 2, 4, 5, 7, 9, 11,
        };

        return
            12 * (@as(i16, self.octave) + 1) +
            natural[@intFromEnum(self.letter)] +
            self.accidental;
    }

    pub fn diatonicIndex(
        self: SpelledPitch,
    ) i16 {
        return
            @as(i16, self.octave) * 7 +
            @as(i16, @intFromEnum(self.letter));
    }

    pub fn frequency(
        self: SpelledPitch,
    ) f64 {
        const pitch =
            @as(f64, @floatFromInt(self.midi())) +
            @as(f64, self.cents) / 100.0;

        return 440.0 *
            @exp2((pitch - 69.0) / 12.0);
    }
};
```

For example, C♯4 and D♭4 both produce MIDI note 61, but occupy different positions on the staff.

## **9. Separate written rhythm from performed rhythm**

This is one of the most important design decisions.

A musician may write a quarter note but perform it slightly early, with a shortened gate and varying velocity.

The notation should remain a quarter note.

```zig
pub const Performance = struct {
    velocity: u8 = 100,

    timing_offset: Tick = 0,

    gate_ratio: f32 = 1.0,

    pitch_offset_cents: f32 = 0.0,

    probability: u8 = 255,

    pressure: f32 = 0.0,
    timbre: f32 = 0.0,
};

pub const Articulation = enum(u8) {
    normal,
    staccato,
    staccatissimo,
    tenuto,
    accent,
    marcato,
    legato,
    pizzicato,
    tremolo,
};

pub const ScoreNote = struct {
    id: u64,

    staff_id: u32,
    voice: u8 = 0,

    pitch: SpelledPitch,

    start: Tick,
    duration: Tick,

    written_duration: Duration = .quarter,
    dots: u2 = 0,

    tuplet_id: ?u32 = null,

    tie_next: ?u64 = null,

    articulation: Articulation = .normal,

    performance: Performance = .{},
};
```

This gives us two independent editing layers:

| Notation layer      | Performance layer        |
| ------------------- | ------------------------ |
| Written pitch       | Exact sounding pitch     |
| Written duration    | Gate length              |
| Rhythmic position   | Microtiming              |
| Dynamic marking     | MIDI velocity            |
| Articulation symbol | Synthesizer articulation |
| Slur                | Legato behavior          |
| Crescendo           | Continuous automation    |
| Trill symbol        | Generated note events    |

# **Part V — Staff geometry and rendering mathematics**

## **10. Musical staff coordinate system**

A staff consists of five lines separated by a constant distance \\(s\\).

Every diatonic pitch moves by half that distance.

\\[ y(p)=y\_{\mathrm{ref}}- \frac{s}{2}(d(p)-d\_{\mathrm{ref}}) \\]

Where \\(d(p)\\) is the diatonic pitch index.

### `staff_geometry.zig`

```zig
pub const Clef = enum {
    treble,
    bass,
    alto,
    tenor,
};

pub fn bottomLinePitch(clef: Clef) i16 {
    // Diatonic index = octave * 7 + letter.
    return switch (clef) {
        .treble => 4 * 7 + 2, // E4
        .bass   => 2 * 7 + 4, // G2
        .alto   => 3 * 7 + 3, // F3
        .tenor  => 3 * 7 + 1, // D3
    };
}

pub const StaffGeometry = struct {
    bottom_y: f32,
    line_spacing: f32 = 12.0,

    clef: Clef = .treble,

    pub fn pitchToY(
        self: StaffGeometry,
        pitch: SpelledPitch,
    ) f32 {
        const distance =
            pitch.diatonicIndex() -
            bottomLinePitch(self.clef);

        return self.bottom_y -
            @as(f32, @floatFromInt(distance)) *
            self.line_spacing * 0.5;
    }

    pub fn yToDiatonic(
        self: StaffGeometry,
        y: f32,
    ) i16 {
        const distance =
            (self.bottom_y - y) /
            (self.line_spacing * 0.5);

        return bottomLinePitch(self.clef) +
            @as(i16, @intFromFloat(@round(distance)));
    }
};
```

This supports direct mouse or touchscreen note entry.

## **11. Ledger line generation**

Notes above or below the staff require additional short lines.

```zig
pub fn ledgerLines(
    relative_step: i16,
    output: []i16,
) usize {
    var count: usize = 0;

    if (relative_step < 0) {
        var step: i16 = -2;

        while (step >= relative_step and
            count < output.len)
        {
            output[count] = step;
            count += 1;
            step -= 2;
        }
    } else if (relative_step > 8) {
        var step: i16 = 10;

        while (step <= relative_step and
            count < output.len)
        {
            output[count] = step;
            count += 1;
            step += 2;
        }
    }

    return count;
}
```

The returned values are diatonic steps relative to the bottom staff line.

# **Part VI — Piano roll projection**

## **12. Shared note geometry**

The piano roll uses chromatic pitch instead of diatonic pitch.

\\[ x=t\cdot S_x \\]

\\[ y=(p\_{\max}-p)\cdot S_y \\]

\\[ w=D\cdot S_x \\]

### `piano_roll.zig`

```zig
pub const Rect = struct {
    x: f32,
    y: f32,
    width: f32,
    height: f32,
};

pub const PianoRoll = struct {
    pixels_per_beat: f64 = 100.0,
    pixels_per_note: f32 = 14.0,

    highest_note: i16 = 96,
    origin_tick: Tick = 0,

    pub fn noteRect(
        self: PianoRoll,
        note: ScoreNote,
    ) Rect {
        const start =
            @as(f64, @floatFromInt(
                note.start - self.origin_tick,
            )) / @as(f64, @floatFromInt(PPQ));

        const length =
            @as(f64, @floatFromInt(note.duration)) /
            @as(f64, @floatFromInt(PPQ));

        return .{
            .x = @floatCast(
                start * self.pixels_per_beat,
            ),

            .y = @as(f32, @floatFromInt(
                self.highest_note - note.pitch.midi(),
            )) * self.pixels_per_note,

            .width = @floatCast(
                length * self.pixels_per_beat,
            ),

            .height = self.pixels_per_note,
        };
    }
};
```

The piano roll can optionally display either written timing or performed timing.

This would allow us to edit a humanized performance without corrupting the engraved score.

# **Part VII — Two horizontal layout modes**

## **13. Linear timeline versus professional engraving**

Traditional sheet music does not distribute notes uniformly according to their duration. Engraving systems allocate space based on rhythmic complexity, symbols and readability.

Our editor should support both modes.

**Sequencer layout**

Exact time alignment with the DAW playhead and automation lanes.

**Engraved layout**

Rhythmic spacing optimized for readability rather than exact temporal distance.

The sequencer layout should be the default inside a clip. Engraved layout should be available for score preparation, printing and professional notation.

## **14. Rhythmic spacing law**

A useful starting point for engraving:

\\[ w_i=w\_{\min}+k\left(\frac{D_i}{D\_{\mathrm{ref}}}\right)^\alpha \\]

Where \\(\alpha\\) is typically less than one in a compressed rhythmic-spacing model.

```zig
pub fn rhythmicSpacing(
    duration_beats: f64,
    minimum_width: f64,
    scale: f64,
    exponent: f64,
) f64 {
    const d = @max(duration_beats, 1e-9);

    return minimum_width +
        scale * @exp(
            exponent * @log(d),
        );
}
```

This is an initial spacing heuristic. Professional engraving also requires simultaneous onset alignment across staves and collision-aware minimum distances.

# **Part VIII — Automatic notation generation**

## **15. Measure and time signature mathematics**

For a time signature \\(N/D\\):

\\[ T\_{\mathrm{measure}}= PPQ\frac{4N}{D} \\]

```zig
pub const TimeSignature = struct {
    numerator: u8 = 4,
    denominator: u8 = 4,

    pub fn measureTicks(
        self: TimeSignature,
    ) Tick {
        return @divExact(
            PPQ * 4 * @as(Tick, self.numerator),
            @as(Tick, self.denominator),
        );
    }
};
```

| Time signature | Quarter-note beats |
| -------------- | ------------------ |
| 4/4            | 4                  |
| 3/4            | 3                  |
| 6/8            | 3                  |
| 7/8            | 3.5                |
| 5/4            | 5                  |
| 9/8            | 4.5                |
| 11/16          | 2.75               |

The time signature alone is not sufficient to determine rhythmic grouping. For example, 7/8 could be grouped as 2+2+3, 3+2+2 or 2+3+2.

```zig
pub const Meter = struct {
    signature: TimeSignature,

    groups: [16]u8 = @splat(0),
    group_count: u8 = 0,
};
```

The grouping controls beaming, metronome accents, rest notation and rhythmic quantization.

## **16. Automatic ties across measures**

A note that begins near the end of a measure and continues into the next must be divided into written segments.

For example, a half note beginning on beat four of a 4/4 measure becomes two tied quarter notes.

```zig
pub const NoteSegment = struct {
    start: Tick,
    duration: Tick,
    tied_from_previous: bool,
    tied_to_next: bool,
};

pub fn splitAtBarlines(
    start: Tick,
    duration: Tick,
    measure_ticks: Tick,
    output: []NoteSegment,
) usize {
    if (measure_ticks <= 0 or duration <= 0)
        return 0;

    var position = start;
    var remaining = duration;
    var count: usize = 0;

    while (remaining > 0 and count < output.len) {
        const offset =
            @mod(position, measure_ticks);

        const available =
            measure_ticks - offset;

        const length =
            @min(available, remaining);

        output[count] = .{
            .start = position,
            .duration = length,
            .tied_from_previous = count > 0,
            .tied_to_next = remaining > length,
        };

        position += length;
        remaining -= length;
        count += 1;
    }

    return count;
}
```

This handles a constant meter. The complete engine should query a time-signature map and report insufficient output capacity explicitly.

A tie should compile into one continuous sounding note, not multiple retriggered notes.

## **17. Automatic duration spelling**

A raw MIDI duration can have multiple valid notation representations.

For example:

\\[ 1.5\text{ beats} = \text{dotted quarter} = \text{quarter tied to eighth} \\]

The notation engine should choose the most readable representation according to beat boundaries.

We can formulate this as a dynamic programming problem:

\\[ C(t)=\min\_{d\in D} \left[C(t-d)+P(d,t)\right] \\]

The penalty function can account for:

| Penalty           | Purpose                         |
| ----------------- | ------------------------------- |
| Number of symbols | Prefer simpler notation         |
| Number of ties    | Avoid unnecessary fragmentation |
| Beat crossing     | Preserve rhythmic readability   |
| Tuplet complexity | Avoid unnecessary tuplets       |
| Dot count         | Prefer conventional durations   |
| Meter grouping    | Respect rhythmic accents        |

This should become the core of our MIDI-to-sheet transcription system.

# **Part IX — Automatic beaming and stem direction**

## **18. Stem direction**

For a single voice, a basic rule is that notes on or above the middle staff line generally have downward stems.

```zig
pub const StemDirection = enum {
    up,
    down,
};

pub fn stemDirection(
    relative_staff_step: i16,
    voice: u8,
    multiple_voices: bool,
) StemDirection {
    if (multiple_voices) {
        return if (voice % 2 == 0)
            .up
        else
            .down;
    }

    return if (relative_staff_step >= 4)
        .down
    else
        .up;
}
```

Chord stems and beamed groups require additional rules based on the complete note group.

## **19. Beam slope calculation**

For a group of notes, use linear regression to estimate a natural beam slope.

\\[ m= \frac{\sum_i(x_i-\bar x)(y_i-\bar y)} {\sum_i(x_i-\bar x)^2} \\]

```zig
pub fn beamSlope(
    x: []const f64,
    y: []const f64,
) f64 {
    if (x.len < 2 or x.len != y.len)
        return 0.0;

    var sx: f64 = 0;
    var sy: f64 = 0;

    for (x, y) |a, b| {
        sx += a;
        sy += b;
    }

    const n: f64 = @floatFromInt(x.len);

    const mx = sx / n;
    const my = sy / n;

    var numerator: f64 = 0;
    var denominator: f64 = 0;

    for (x, y) |a, b| {
        numerator += (a - mx) * (b - my);
        denominator += (a - mx) * (a - mx);
    }

    if (denominator <= 1e-12)
        return 0.0;

    return @max(
        -0.25,
        @min(0.25, numerator / denominator),
    );
}
```

The slope is then adjusted to enforce minimum stem lengths and avoid collisions.

# **Part X — Quantization and performance preservation**

## **20. Quantization mathematics**

For grid size \\(G\\):

\\[ Q(t)=G\operatorname{round}(t/G) \\]

Partial quantization:

\\[ t'=t+\alpha(Q(t)-t) \\]

```zig
pub fn quantize(
    position: Tick,
    grid: Tick,
    strength: f64,
) Tick {
    if (grid <= 0)
        return position;

    const q = @divFloor(position, grid);
    const r = @mod(position, grid);

    const nearest =
        if (r >= grid - r)
            (q + 1) * grid
        else
            q * grid;

    const amount =
        @max(0.0, @min(1.0, strength));

    const delta: f64 =
        @floatFromInt(nearest - position);

    return position +
        @as(Tick, @intFromFloat(
            @round(delta * amount),
        ));
}
```

## **21. Non-destructive notation quantization**

Suppose a musician plays a note 12,000 ticks late.

Instead of destroying the original timing:

```zig
pub fn quantizeNotation(
    note: *ScoreNote,
    grid: Tick,
) void {
    const original =
        note.start +
        note.performance.timing_offset;

    note.start = quantize(
        original,
        grid,
        1.0,
    );

    note.performance.timing_offset =
        original - note.start;
}
```

The score becomes clean and readable while the original performance remains intact.

This should be one of the flagship features.

## **22. Swing and shuffle**

For a pair of eighth notes occupying one quarter-note beat, swing delays the second note.

\\[ t\_{\mathrm{offbeat}}=T\_{\mathrm{beat}}s \\]

Where \\(s=0.5\\) is straight timing and \\(s=2/3\\) is triplet swing.

Swing ratio

58:42

The notation remains unchanged while the performance timing follows the selected swing ratio.

```zig
pub fn swingPosition(
    position: Tick,
    pair_length: Tick,
    ratio: f64,
) Tick {
    if (pair_length <= 0)
        return position;

    const base =
        @divFloor(position, pair_length) *
        pair_length;

    const phase =
        @as(f64, @floatFromInt(
            @mod(position, pair_length),
        )) /
        @as(f64, @floatFromInt(pair_length));

    const s = @max(0.5, @min(0.75, ratio));

    const warped =
        if (phase < 0.5)
            phase * 2.0 * s
        else
            s + (phase - 0.5) * 2.0 * (1.0 - s);

    return base +
        @as(Tick, @intFromFloat(
            @round(
                warped *
                @as(f64, @floatFromInt(pair_length)),
            ),
        ));
}
```

# **Part XI — Tempo map and sample-accurate playback**

## **23. Constant tempo conversion**

For musical tick \\(t\\):

\\[ s(t)= \frac{t}{PPQ} \frac{60}{BPM} f_s \\]

```zig
pub fn ticksToSamples(
    ticks: Tick,
    bpm: f64,
    sample_rate: f64,
) i64 {
    const beats =
        @as(f64, @floatFromInt(ticks)) /
        @as(f64, @floatFromInt(PPQ));

    return @intFromFloat(
        @round(beats * 60.0 / bpm * sample_rate),
    );
}
```

## **24. Continuous tempo ramps**

If tempo changes linearly with beat position:

\\[ B(b)=B_0+kb \\]

The elapsed time is:

\\[ T(b)=\int_0^b\frac{60}{B_0+kx}dx \\]

Therefore:

\\[ T(b)= \frac{60}{k} \ln\left(\frac{B_0+kb}{B_0}\right) \\]

### `tempo_map.zig`

```zig
pub fn tempoRampSeconds(
    beats: f64,
    initial_bpm: f64,
    bpm_per_beat: f64,
) f64 {
    if (@abs(bpm_per_beat) < 1e-9)
        return beats * 60.0 / initial_bpm;

    const final_bpm =
        initial_bpm + bpm_per_beat * beats;

    return 60.0 / bpm_per_beat *
        @log(final_bpm / initial_bpm);
}
```

Tempo values must remain positive throughout the ramp.

This allows notation-based accelerandos and ritardandos to drive the same sample-accurate transport used by the rest of the DAW.

# **Part XII — Compile notation into expressive performance**

## **25. Articulation engine**

A staccato marking should not simply shorten the written note.

It should modify the generated performance.

| Articulation  | Example gate multiplier | Velocity multiplier |
| ------------- | ----------------------- | ------------------- |
| Normal        | 0.90                    | 1.00                |
| Staccato      | 0.45                    | 1.00                |
| Staccatissimo | 0.25                    | 1.05                |
| Tenuto        | 0.98                    | 1.00                |
| Accent        | 0.90                    | 1.20                |
| Marcato       | 0.70                    | 1.25                |
| Legato        | 1.03                    | 1.00                |

These are illustrative playback defaults, not universal rules of musical performance.

```zig
pub const ArticulationProfile = struct {
    gate: f64,
    velocity: f64,
};

pub fn articulationProfile(
    articulation: Articulation,
) ArticulationProfile {
    return switch (articulation) {
        .normal => .{ .gate = 0.9, .velocity = 1.0 },
        .staccato => .{ .gate = 0.45, .velocity = 1.0 },
        .staccatissimo => .{ .gate = 0.25, .velocity = 1.05 },
        .tenuto => .{ .gate = 0.98, .velocity = 1.0 },
        .accent => .{ .gate = 0.9, .velocity = 1.2 },
        .marcato => .{ .gate = 0.7, .velocity = 1.25 },
        .legato => .{ .gate = 1.03, .velocity = 1.0 },
        .pizzicato => .{ .gate = 0.5, .velocity = 1.0 },
        .tremolo => .{ .gate = 0.9, .velocity = 1.0 },
    };
}
```

Tremolo, pizzicato and legato should additionally trigger instrument-specific articulation mechanisms.

## **26. Dynamic markings**

| Marking | Example MIDI velocity |
| ------- | --------------------- |
| ppp     | 20                    |
| pp      | 35                    |
| p       | 48                    |
| mp      | 62                    |
| mf      | 78                    |
| f       | 95                    |
| ff      | 110                   |
| fff     | 124                   |

For a crescendo between two dynamic levels:

\\[ v(t)=v_0+(v_1-v_0)t^\alpha \\]

```zig
pub fn crescendo(
    start: f64,
    end: f64,
    position: f64,
    curvature: f64,
) f64 {
    const t =
        @max(0.0, @min(1.0, position));

    if (t == 0.0) return start;
    if (t == 1.0) return end;

    return start +
        (end - start) *
        @exp(@max(curvature, 0.01) * @log(t));
}
```

For sustained instruments, crescendos should also be capable of generating continuous expression automation rather than only modifying note-on velocity.

## **27. Native MIDI event compiler**

```zig
pub const EventKind = enum {
    note_on,
    note_off,
};

pub const PerformanceEvent = struct {
    tick: Tick,

    note_id: u64,
    pitch: f64,
    velocity: u8,

    kind: EventKind,
};

pub fn compileNote(
    note: ScoreNote,
) [2]PerformanceEvent {
    const profile =
        articulationProfile(note.articulation);

    const start =
        note.start +
        note.performance.timing_offset;

    const gate =
        profile.gate *
        @as(f64, note.performance.gate_ratio);

    const duration: Tick =
        @max(1, @as(Tick, @intFromFloat(
            @round(
                @as(f64, @floatFromInt(note.duration)) *
                gate,
            ),
        )));

    const velocity: u8 =
        @intFromFloat(@max(
            1.0,
            @min(
                127.0,
                @round(
                    @as(f64, @floatFromInt(
                        note.performance.velocity,
                    )) * profile.velocity,
                ),
            ),
        ));

    const pitch =
        @as(f64, @floatFromInt(note.pitch.midi())) +
        (
            @as(f64, note.pitch.cents) +
            @as(f64, note.performance.pitch_offset_cents)
        ) / 100.0;

    return .{
        .{
            .tick = start,
            .note_id = note.id,
            .pitch = pitch,
            .velocity = velocity,
            .kind = .note_on,
        },
        .{
            .tick = start + duration,
            .note_id = note.id,
            .pitch = pitch,
            .velocity = 0,
            .kind = .note_off,
        },
    };
}
```

This is the basic single-note compiler. Ties, ornaments, probability, expression curves and repeat structures must be resolved by higher-level compiler passes.

# **Part XIII — Classical ornament synthesis**

## **28. Programmable ornaments**

Rather than storing a trill as a fixed series of MIDI notes, store it as a musical instruction that can be rendered differently depending on tempo and instrument.

| Ornament     | Performance algorithm                        |
| ------------ | -------------------------------------------- |
| Trill        | Alternate principal and auxiliary pitches    |
| Mordent      | Principal–neighbor–principal                 |
| Turn         | Upper–principal–lower–principal              |
| Appoggiatura | Grace note taking part of principal duration |
| Acciaccatura | Short grace-note articulation                |
| Tremolo      | Rapid repeated notes or alternating pitches  |
| Glissando    | Discrete or continuous pitch trajectory      |
| Arpeggiation | Staggered chord note-on events               |

### `ornaments.zig`

```zig
pub fn trillPitch(
    principal: i16,
    auxiliary: i16,
    step: usize,
) i16 {
    return if (step % 2 == 0)
        principal
    else
        auxiliary;
}

pub fn turnPattern(
    principal: i16,
    upper: i16,
    lower: i16,
) [4]i16 {
    return .{
        upper,
        principal,
        lower,
        principal,
    };
}
```

Auxiliary pitches should be determined by the active key, accidental markings or user-defined ornament settings.

This integrates directly with our classical degree-based pattern library.

# **Part XIV — Intelligent harmonic score writing**

## **29. MEGA Harmony integration**

The sheet editor should expose our entire chord-generation engine directly on the staff.

| Operation              | Result                                             |
| ---------------------- | -------------------------------------------------- |
| Harmonize melody       | Generate supporting chords                         |
| Expand triad           | Add sevenths, ninths and extensions                |
| Generate bass          | Follow harmonic roots or inversions                |
| Voice lead             | Minimize movement between chords                   |
| Generate counterpoint  | Add independent melodic voices                     |
| Borrow chord           | Introduce modal interchange                        |
| Negative harmony       | Reflect selected pitch classes                     |
| Transpose diatonically | Preserve scale-degree relationships                |
| Generate variations    | Mutate selected phrases                            |
| Orchestrate            | Assign chord voices to instruments                 |
| Analyze                | Identify chord symbols and tonal centers           |
| reharmonize            | Replace underlying harmony while preserving melody |

For example, a simple melody could be expanded into a four-part score:

## **30. Relative degree sequencing**

Rather than storing every generated melody as absolute MIDI notes, we can store a harmonic-relative representation.

```zig
pub const RelativeNote = struct {
    degree: i16,

    accidental: i8 = 0,

    octave_offset: i8 = 0,

    start: Tick,
    duration: Tick,

    velocity: u8 = 100,
};

pub fn resolveRelativePitch(
    scale: Scale,
    root: i32,
    note: RelativeNote,
) i32 {
    return scale.degree(
        root,
        note.degree,
    ) +
        @as(i32, note.accidental) +
        @as(i32, note.octave_offset) * 12;
}
```

Here `Scale` refers to our previously designed MEGA Harmony scale structure.

This would let a user write a melody in D Dorian and instantly audition it in A Phrygian, C Lydian or a custom scale.

# **Part XV — Advanced score transformations**

## **31. Mathematical composition tools**

| Transformation     | Mathematical operation           |
| ------------------ | -------------------------------- |
| Transposition      | \\(p'=p+k\\)                     |
| Melodic inversion  | \\(p'=2a-p\\)                    |
| Retrograde         | \\(t'=L-t-d\\)                   |
| Augmentation       | \\(d'=kd,\ t'=kt\\)              |
| Diminution         | \\(d'=d/k,\ t'=t/k\\)            |
| Canon              | \\(t'=t+\Delta t\\)              |
| Pitch rotation     | Circular permutation             |
| Rhythmic rotation  | Modular time displacement        |
| Interval expansion | \\(p'=a+k(p-a)\\)                |
| Quantization       | Grid projection                  |
| Humanization       | Bounded timing variation         |
| Euclidean rhythm   | Modular pulse distribution       |
| Chord expansion    | Additional scale-degree stacking |
| Negative harmony   | Pitch-class reflection           |

### **Retrograde timing**

```zig
pub fn retrogradeStart(
    start: Tick,
    duration: Tick,
    clip_length: Tick,
) Tick {
    return clip_length - start - duration;
}
```

### **Rhythmic augmentation**

```zig
pub fn scaleRhythm(
    value: Tick,
    numerator: i64,
    denominator: i64,
) Tick {
    return @intCast(
        @divTrunc(
            @as(i128, value) * numerator,
            denominator,
        ),
    );
}
```

### **Melodic inversion**

```zig
pub fn invertMelodyPitch(
    pitch: i32,
    axis: i32,
) i32 {
    return 2 * axis - pitch;
}
```

After chromatic transformations, the notation engine should respell pitches according to the current key and harmonic context.

# **Part XVI — Native GPU notation rendering**

## **32. Use SMuFL music fonts**

We should not draw every musical symbol ourselves.

The **Standard Music Font Layout (SMuFL)** specification provides standardized mappings for thousands of musical symbols.

| Glyph category | Examples                           |
| -------------- | ---------------------------------- |
| Clefs          | Treble, bass, alto, tenor          |
| Noteheads      | Standard, diamond, cross, triangle |
| Accidentals    | Sharp, flat, natural, microtonal   |
| Rests          | All conventional durations         |
| Dynamics       | Forte, piano, crescendo components |
| Articulations  | Accents, staccato, tenuto          |
| Flags          | Eighth through extended durations  |
| Ornaments      | Trills, mordents, turns            |
| Repeats        | Segno, coda, repeat marks          |

Recommended resources:

- [SMuFL specification](https://w3c.github.io/smufl/latest/?utm_source=chatgpt.com)
- [Bravura music font](https://github.com/steinbergmedia/bravura?utm_source=chatgpt.com)
- [MusicXML specification](https://www.w3.org/2021/06/musicxml40/?utm_source=chatgpt.com)
- [FreeType](https://freetype.org/?utm_source=chatgpt.com)
- [HarfBuzz](https://harfbuzz.github.io/?utm_source=chatgpt.com)

Bravura is an excellent starting point for our native score editor.

## **33. GPU rendering primitives**

```zig
pub const DrawCommand = union(enum) {
    line: struct {
        x1: f32,
        y1: f32,
        x2: f32,
        y2: f32,
        thickness: f32,
    },

    glyph: struct {
        codepoint: u32,
        x: f32,
        y: f32,
        size: f32,
    },

    rectangle: Rect,

    bezier: struct {
        points: [4][2]f32,
        thickness: f32,
    },
};
```

For our native Zig GPU interface:

| Element     | Rendering technique            |
| ----------- | ------------------------------ |
| Staff lines | Instanced rectangles           |
| Noteheads   | Font glyph atlas               |
| Accidentals | SMuFL glyph atlas              |
| Stems       | Batched line geometry          |
| Beams       | Quadrilateral meshes           |
| Ties        | Bézier curves                  |
| Slurs       | Variable-width Bézier geometry |
| Selection   | Transparent rectangles         |
| Playhead    | Instanced vertical line        |
| Lyrics      | Shaped text                    |
| Dynamics    | Glyph and vector geometry      |

A cached glyph atlas combined with batched geometry should make the editor lightweight enough for desktop, ARM64 and tablet use.

## **34. Slur and tie geometry**

A cubic Bézier curve:

\\[ B(t)= (1-t)^3P_0+ 3(1-t)^2tP_1+ 3(1-t)t^2P_2+ t^3P_3 \\]

```zig
pub const Vec2 = @Vector(2, f32);

pub fn bezier(
    points: [4]Vec2,
    t: f32,
) Vec2 {
    const u = 1.0 - t;

    const a: Vec2 = @splat(u * u * u);
    const b: Vec2 = @splat(3.0 * u * u * t);
    const c: Vec2 = @splat(3.0 * u * t * t);
    const d: Vec2 = @splat(t * t * t);

    return
        a * points[0] +
        b * points[1] +
        c * points[2] +
        d * points[3];
}
```

The final engraving system should automatically adjust control points to avoid noteheads, stems, beams and other symbols.

# **Part XVII — Notation collision detection**

## **35. Bounding box mathematics**

Every graphical object should expose a bounding rectangle.

Two objects overlap when their horizontal and vertical ranges intersect.

```zig
pub fn overlaps(a: Rect, b: Rect) bool {
    return
        a.x < b.x + b.width and
        a.x + a.width > b.x and
        a.y < b.y + b.height and
        a.y + a.height > b.y;
}
```

### **Collision priorities**

| Element                  | Resolution                              |
| ------------------------ | --------------------------------------- |
| Adjacent chord noteheads | Horizontal displacement                 |
| Accidentals              | Stagger into columns                    |
| Dynamics                 | Vertical repositioning                  |
| Lyrics                   | Increase horizontal spacing             |
| Slurs                    | Modify curve geometry                   |
| Beams                    | Adjust height and slope                 |
| Multiple voices          | Independent stem and notehead placement |
| Chord symbols            | Increase spacing or move vertically     |

For large scores, use spatial indexing rather than checking every object against every other object.

# **Part XVIII — MIDI recording and automatic transcription**

## **36. Real-time score recording**

```plaintext
MIDI keyboard
      │
      ▼
Timestamped note-on / note-off events
      │
      ▼
Pair events by note ownership
      │
      ▼
Convert sample positions to musical time
      │
      ▼
Detect chords and independent voices
      │
      ▼
Quantize written rhythm
      │
      ▼
Spell pitches and durations
      │
      ▼
Generate rests, ties and beams
      │
      ▼
Score Clip
```

The original performance should remain available underneath the notation.

## **37. Automatic voice separation**

When recording piano music, the engine must determine which notes belong to which staff and melodic voice.

A basic implementation can use a fixed split point.

```zig
pub fn pianoStaff(
    midi_note: i16,
    split_note: i16,
) u8 {
    return if (midi_note >= split_note)
        0
    else
        1;
}
```

A professional version should instead use a voice assignment objective:

\\[ J= w_mD\_{\mathrm{motion}}+ w_cD\_{\mathrm{crossing}}+ w_rD\_{\mathrm{register}}+ w_oD\_{\mathrm{overlap}} \\]

This would allow melodic voices to move between registers without unnecessarily jumping between staves.

# **Part XIX — Instrument expression maps**

## **38. Articulation-driven synthesizers**

Our DAW controls its own synthesis engines, which gives us a significant opportunity beyond ordinary MIDI notation playback.

An articulation could modify the actual physical model of an instrument.

| Written articulation | Native synthesis response                  |
| -------------------- | ------------------------------------------ |
| Pizzicato            | Plucked-string excitation                  |
| Arco                 | Bowed-string excitation                    |
| Staccato             | Shorter amplitude envelope                 |
| Legato               | Continuous excitation and pitch transition |
| Marcato              | Increased attack pressure                  |
| Tremolo              | Repeated excitation                        |
| Harmonics            | Modified string excitation position        |
| Flutter tongue       | Periodic breath modulation                 |
| Vibrato              | Pitch and amplitude modulation             |
| Glissando            | Continuous pitch movement                  |
| Sul ponticello       | Bow position near bridge                   |
| Sul tasto            | Bow position toward fingerboard            |

For electronic instruments:

| Score marking | Electronic interpretation              |
| ------------- | -------------------------------------- |
| Accent        | Acid filter accent and VCA boost       |
| Slur          | Analog portamento                      |
| Tremolo       | VCA modulation                         |
| Trill         | Oscillator pitch alternation           |
| Crescendo     | Filter opening and amplitude           |
| Harmonics     | FM or additive spectral change         |
| Glissando     | Continuous oscillator frequency        |
| Custom symbol | Arbitrary Studio Lab parameter mapping |

Imagine writing a score for a physically modeled TB-303, Buchla complex oscillator, modular percussion instrument or FM synthesizer with custom notation symbols for their individual performance behaviors.

That would be a genuinely interesting extension of traditional sheet music.

# **Part XX — MEGA Electronic Score**

## **39. A new notation system for electronic music**

Traditional notation is excellent at representing pitch and rhythm, but it does not describe synthesizer modulation particularly well.

We should create optional electronic performance staves.

This would combine conventional notation with:

| Staff type       | Musical information                  |
| ---------------- | ------------------------------------ |
| Pitch staff      | Conventional notes                   |
| Filter staff     | Cutoff and resonance                 |
| Waveform staff   | Oscillator shape                     |
| FM staff         | Operator modulation                  |
| Granular staff   | Grain density and position           |
| Spectral staff   | Frequency-band transformations       |
| Sample staff     | Sample slices and playback direction |
| Circuit staff    | Physical component modulation        |
| Spatial staff    | Pan, depth and position              |
| Rhythm staff     | Gates and triggers                   |
| Harmony staff    | Chord symbols and scale changes      |
| Automation staff | Arbitrary parameter curves           |

Users could define custom symbols and assign them to native parameter IDs through Studio Lab.

# **Part XXI — Score clip data architecture**

## **40. Native document structure**

```zig
pub const ScoreClip = struct {
    id: u64,

    length: Tick,

    loop_start: Tick,
    loop_end: Tick,

    notes: []ScoreNote,

    meter: Meter,

    transpose: i16 = 0,

    loop_enabled: bool = true,

    follow_project_harmony: bool = false,
};
```

The production clip document should additionally contain references to:

| Asset               | Purpose                      |
| ------------------- | ---------------------------- |
| Tuplet definitions  | Exact rhythmic grouping      |
| Tempo map           | Musical time conversion      |
| Meter map           | Changing time signatures     |
| Key map             | Pitch spelling               |
| Expression curves   | Continuous performance       |
| Articulation map    | Instrument-specific behavior |
| Staff definitions   | Instrument and clef          |
| Lyrics              | Vocal notation               |
| Chord symbols       | Harmonic context             |
| Repeat graph        | Playback structure           |
| Automation lanes    | Synthesizer parameters       |
| Engraving overrides | Manual layout adjustments    |

Mutable document arrays belong to the editing layer. The audio engine should receive immutable compiled playback snapshots.

## **41. Undo and redo**

```zig
pub const EditCommand = union(enum) {
    insert_note: ScoreNote,

    delete_note: ScoreNote,

    move_note: struct {
        id: u64,
        old_start: Tick,
        new_start: Tick,
    },

    resize_note: struct {
        id: u64,
        old_duration: Tick,
        new_duration: Tick,
    },

    change_pitch: struct {
        id: u64,
        old_pitch: SpelledPitch,
        new_pitch: SpelledPitch,
    },
};
```

A single edit command should update every projection of the clip.

If a note is moved in the piano roll, its sheet music and tracker representations should update immediately.

# **Part XXII — File format interoperability**

## **42. Import and export**

| Format              | Purpose                      | Priority |
| ------------------- | ---------------------------- | -------- |
| Standard MIDI File  | Performance exchange         | P0       |
| MusicXML            | Structured score exchange    | P0       |
| Compressed MusicXML | Packaged notation            | P1       |
| MEI                 | Rich music encoding          | P2       |
| ABC notation        | Lightweight textual notation | P1       |
| LilyPond            | Engraving workflow           | P2       |
| SVG                 | Vector score export          | P1       |
| PDF                 | Printable sheet music        | P1       |
| Native Score Clip   | Complete DAW-specific data   | P0       |
| WAV / FLAC          | Rendered performance         | P0       |

MusicXML should preserve notation, while MIDI should preserve the generated performance as far as the format supports.

Neither format should be expected to preserve every proprietary modulation or physical synthesis feature of our DAW.

# **Part XXIII — Native repository architecture**

```plaintext
packages/
├── music-core/
│   ├── pitch.zig
│   ├── rational.zig
│   ├── musical_time.zig
│   ├── meter.zig
│   ├── tempo_map.zig
│   ├── key_signature.zig
│   └── note.zig
│
├── mega-score/
│   ├── document/
│   │   ├── score.zig
│   │   ├── clip.zig
│   │   ├── staff.zig
│   │   ├── voice.zig
│   │   ├── measure.zig
│   │   ├── tuplet.zig
│   │   ├── tie.zig
│   │   └── articulation.zig
│   │
│   ├── engraving/
│   │   ├── staff_geometry.zig
│   │   ├── rhythmic_spacing.zig
│   │   ├── noteheads.zig
│   │   ├── accidentals.zig
│   │   ├── stems.zig
│   │   ├── beams.zig
│   │   ├── slurs.zig
│   │   ├── rests.zig
│   │   ├── collision.zig
│   │   ├── system_layout.zig
│   │   └── page_layout.zig
│   │
│   ├── performance/
│   │   ├── compiler.zig
│   │   ├── articulation_map.zig
│   │   ├── dynamics.zig
│   │   ├── ornaments.zig
│   │   ├── swing.zig
│   │   ├── groove.zig
│   │   └── expression.zig
│   │
│   ├── transcription/
│   │   ├── midi_capture.zig
│   │   ├── quantization.zig
│   │   ├── duration_spelling.zig
│   │   ├── pitch_spelling.zig
│   │   └── voice_separation.zig
│   │
│   ├── editor/
│   │   ├── score_editor.zig
│   │   ├── piano_roll.zig
│   │   ├── tracker_view.zig
│   │   ├── note_entry.zig
│   │   ├── selection.zig
│   │   ├── keyboard.zig
│   │   └── undo.zig
│   │
│   ├── rendering/
│   │   ├── smufl.zig
│   │   ├── glyph_atlas.zig
│   │   ├── geometry.zig
│   │   ├── batching.zig
│   │   └── hit_testing.zig
│   │
│   ├── electronic_score/
│   │   ├── modulation_staff.zig
│   │   ├── custom_symbols.zig
│   │   └── parameter_mapping.zig
│   │
│   ├── formats/
│   │   ├── midi.zig
│   │   ├── musicxml.zig
│   │   ├── abc.zig
│   │   └── native.zig
│   │
│   └── tests/
│
├── mega-harmony/
├── mega-tracker/
├── music-engine/
├── audio-engine/
└── studio-lab/
```

# **Part XXIV — Open-source engineering research**

## **43. Notation and engraving references**

| Project                                                                                                        | Engineering application                    |
| -------------------------------------------------------------------------------------------------------------- | ------------------------------------------ |
| [MuseScore](https://github.com/musescore/MuseScore?utm_source=chatgpt.com)                                     | Complete notation application architecture |
| [LilyPond](https://lilypond.org/?utm_source=chatgpt.com)                                                       | Algorithmic engraving and spacing          |
| [Verovio](https://github.com/rism-digital/verovio?utm_source=chatgpt.com)                                      | MEI rendering and notation layout          |
| [VexFlow](https://github.com/vexflow/vexflow?utm_source=chatgpt.com)                                           | Programmatic music notation                |
| [OpenSheetMusicDisplay](https://github.com/opensheetmusicdisplay/opensheetmusicdisplay?utm_source=chatgpt.com) | MusicXML rendering                         |
| [music21](https://github.com/cuthbertLab/music21?utm_source=chatgpt.com)                                       | Symbolic music analysis                    |
| [Partitura](https://github.com/CPJKU/partitura?utm_source=chatgpt.com)                                         | Score and performance representation       |
| [Tonal](https://github.com/tonaljs/tonal?utm_source=chatgpt.com)                                               | Harmonic mathematics                       |
| [Bravura](https://github.com/steinbergmedia/bravura?utm_source=chatgpt.com)                                    | Standardized music glyphs                  |
| [SMuFL](https://w3c.github.io/smufl/latest/?utm_source=chatgpt.com)                                            | Music font layout specification            |

I would study their engraving algorithms and document models while keeping our runtime implementation native Zig. Third-party code and font licensing should be reviewed before distribution.

# **Part XXV — Professional validation**

## **44. Native Zig unit tests**

```zig
const std = @import("std");

test "quarter note duration" {
    try std.testing.expectEqual(
        @as(Tick, 960_000),
        Duration.quarter.ticks(),
    );
}

test "4/4 measure duration" {
    const meter = TimeSignature{
        .numerator = 4,
        .denominator = 4,
    };

    try std.testing.expectEqual(
        PPQ * 4,
        meter.measureTicks(),
    );
}

test "middle C frequency" {
    const pitch = SpelledPitch{
        .letter = .c,
        .octave = 4,
    };

    try std.testing.expectEqual(
        @as(i16, 60),
        pitch.midi(),
    );

    try std.testing.expectApproxEqAbs(
        @as(f64, 261.625565),
        pitch.frequency(),
        1e-5,
    );
}

test "enharmonic pitch equivalence" {
    const sharp = SpelledPitch{
        .letter = .c,
        .octave = 4,
        .accidental = 1,
    };

    const flat = SpelledPitch{
        .letter = .d,
        .octave = 4,
        .accidental = -1,
    };

    try std.testing.expectEqual(
        sharp.midi(),
        flat.midi(),
    );

    try std.testing.expect(
        sharp.diatonicIndex() !=
        flat.diatonicIndex(),
    );
}

test "quarter note at 120 bpm" {
    try std.testing.expectEqual(
        @as(i64, 24000),
        ticksToSamples(
            PPQ,
            120.0,
            48000.0,
        ),
    );
}

test "note crossing barline" {
    var segments: [4]NoteSegment = undefined;

    const count = splitAtBarlines(
        PPQ * 3,
        PPQ * 2,
        PPQ * 4,
        &segments,
    );

    try std.testing.expectEqual(
        @as(usize, 2),
        count,
    );

    try std.testing.expect(
        segments[0].tied_to_next,
    );

    try std.testing.expect(
        segments[1].tied_from_previous,
    );
}
```

## **45. Engineering acceptance requirements**

| Test                   | Requirement                                     |
| ---------------------- | ----------------------------------------------- |
| Editor synchronization | All views reflect the same note edits           |
| Pitch spelling         | Preserve enharmonic distinctions                |
| Tuplets                | No accumulated rounding drift                   |
| Measure boundaries     | Correct ties and rests                          |
| Voice independence     | Independent rhythms per voice                   |
| Tempo ramps            | Accurate sample scheduling                      |
| Quantization           | Preserve original performance when requested    |
| MIDI lifecycle         | No stuck or duplicated notes                    |
| Engraving              | Avoid graphical collisions                      |
| MusicXML               | Preserve supported notation through round trips |
| Rendering              | Virtualized large-score navigation              |
| Real-time playback     | Zero audio-thread allocations                   |
| Undo/redo              | Restore exact document state                    |
| Export                 | Correct written and performed representations   |

# **Part XXVI — Development roadmap**

## **46. Implementation phases**

| Phase | Deliverable                                  |
| ----- | -------------------------------------------- |
| P0    | Unified note and musical time representation |
| P0    | Basic treble and bass staff renderer         |
| P0    | Piano roll projection                        |
| P0    | Mouse and keyboard note entry                |
| P0    | Selection, movement, resizing and deletion   |
| P0    | MIDI event compiler                          |
| P0    | Score Clip looping and DAW integration       |
| P0    | Undo and redo                                |
| P1    | Automatic rests, ties, accidentals and beams |
| P1    | Multiple voices and grand staff              |
| P1    | MIDI recording and transcription             |
| P1    | MusicXML import/export                       |
| P1    | Chord generation and harmonic followers      |
| P1    | Articulation and expression maps             |
| P2    | Professional engraving and pagination        |
| P2    | Orchestral score management                  |
| P2    | Electronic modulation staves                 |
| P2    | Microtonal notation                          |
| P2    | Algorithmic counterpoint                     |
| P2    | Stylus and handwriting recognition           |
| P2    | Studio Lab custom notation symbols           |

# **Part XXVII — Original flagship modules**

## **47. MEGA Score collection**

| Module                 | Function                                     |
| ---------------------- | -------------------------------------------- |
| **Score Clip**         | Loop-based sheet music sequencer             |
| **Score Studio**       | Complete notation workstation                |
| **Score Roll**         | Unified piano roll editor                    |
| **Score Tracker**      | Tracker projection of notation               |
| **Score Harmony**      | Chord generation directly on staves          |
| **Score Counterpoint** | Independent melodic voice generation         |
| **Score Orchestra**    | Automatic orchestration and divisi           |
| **Score Expression**   | Performance and articulation compiler        |
| **Score Transcribe**   | MIDI and eventual audio transcription        |
| **Score Rhythm**       | Complex rhythmic notation and sequencing     |
| **Score Electronic**   | Synthesizer modulation notation              |
| **Score Geometry**     | Geometric and graphical composition          |
| **Score Microtonal**   | Custom tuning and notation                   |
| **Score Guitar**       | Tablature and fretboard sequencing           |
| **Score Drum**         | Percussion notation and drum-machine control |
| **Score Lab**          | Programmable notation and performance rules  |

## **48. The larger vision**

Our composition engine would eventually provide six interchangeable editing environments:

**Sheet music**

Traditional composition and expressive notation.

**Piano roll**

Precise MIDI timing, velocity and expression.

**Tracker**

Hexadecimal commands and sample manipulation.

**Harmonic geometry**

Tonnetz, chord graphs and musical torus.

**Electronic score**

Synthesis, spectral and modulation notation.

**Algorithmic score**

Programmable composition through native Zig.

The feature I would prioritize above everything else is the **dual representation of written music and performed music**. This allows a composer to work with clean, traditional notation while retaining the microtiming, modulation, expression and rhythmic complexity that electronic music production demands.

**Implementation status:** The interactive editor is a simplified shared-data demonstration. The Zig functions are uncompiled reference kernels. I selected a 960,000 PPQ internal timebase, separate notation and performance representations, and SMuFL-based rendering as proposed architectural defaults. Complete engraving, rational tuplet arithmetic, repeat expansion, MusicXML compatibility, GPU integration and real-time playback still require implementation and validation.