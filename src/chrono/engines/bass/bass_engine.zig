const std = @import("std");
pub const ppq: u32 = 960; // ticks per quarter note
pub const Era = enum { baroque, classical, romantic, jazz_blues, latin, funk_disco, rock_pop, caribbean, electronic, odd_meter };
pub const StepKind = enum { note, rest, tie };
pub const PitchMode = enum { degree, interval, chord_tone, approach };
pub const Anchor = enum { chord, tonic };
pub const RangePolicy = enum { reject, octave_fold };
pub const ChromaticPolicy = enum { allow, strict };
pub const BassStep = struct {
    kind: StepKind = .note,
    mode: PitchMode = .degree,
    degree: i8 = 0, // parent scale degree, or chord-tone index
    accidental: i8 = 0, // semitones; interval/approach stores full displacement here
    octave: i8 = 0,
    velocity: u7 = 100,
    gate: u8 = 80,
    slide: bool = false, // intent only: host must implement glide
    pub fn n(degree: i8, velocity: u7, gate: u8) BassStep {
        return .{ .degree = degree, .velocity = velocity, .gate = gate };
    }
    pub fn c(degree: i8, accidental: i8, velocity: u7, gate: u8) BassStep {
        return .{ .degree = degree, .accidental = accidental, .velocity = velocity, .gate = gate };
    }
    pub fn r() BassStep {
        return .{ .kind = .rest, .velocity = 0, .gate = 0 };
    }
    pub fn tie() BassStep {
        return .{ .kind = .tie, .velocity = 0, .gate = 100 };
    }
};

pub const BassPattern = struct {
    id: []const u8,
    name: []const u8,
    era: Era,
    beats_per_bar: u8 = 4, // numerator, unit is denominator (6/8 = six eighths)
    beat_unit: u8 = 4,
    steps_per_beat: u8 = 4,
    swing: u8 = 50, // percent of paired subdivisions occupied by first
    anchor: Anchor = .chord,
    min_chord_tones: u8 = 0,
    steps: []const BassStep,
    description: []const u8 = "",
};
pub const Harmony = struct {
    chord_degree: i16 = 0,
    next_chord_degree: i16 = 0,
    chord_degrees: []const i8 = &.{}, // ascending subset of parent-scale degrees from chord root
};
pub const Config = struct {
    tonic_midi: u7,
    scale: []const u7,
    // One context for entire cycle, or one per grid step.
    harmony: []const Harmony,
    range: RangePolicy = .reject,
    chromatic: ChromaticPolicy = .allow,
};
pub const NoteSpan = struct {
    on_tick: u32,
    off_tick: u32,
    midi: u7,
    velocity: u7,
    slide: bool,
    step: u16,
};
pub const Result = struct {
    spans: []const NoteSpan,
    cycle_ticks: u32,
    skipped: usize,
};
pub const Error = error{ InvalidPattern, InvalidMeter, InvalidSwing, InvalidTie, InvalidStep, InvalidScale, InvalidHarmony, InsufficientChordTones, BufferTooSmall };

pub fn unitTicks(p: BassPattern) Error!u32 {
    if (p.beats_per_bar == 0 or p.steps_per_beat == 0) return error.InvalidMeter;
    switch (p.beat_unit) {
        1, 2, 4, 8, 16 => {},
        else => return error.InvalidMeter,
    }
    const beat_ticks = ppq * 4 / @as(u32, p.beat_unit);
    if (beat_ticks % @as(u32, p.steps_per_beat) != 0) return error.InvalidMeter;
    if (p.swing < 50 or p.swing > 75 or (p.swing != 50 and p.steps_per_beat % 2 != 0)) return error.InvalidSwing;
    return beat_ticks / @as(u32, p.steps_per_beat);
}
pub fn validatePattern(p: BassPattern) Error!void {
    _ = try unitTicks(p);
    if (p.steps.len == 0 or p.steps.len > 256) return error.InvalidPattern;
    var can_tie = false;
    for (p.steps) |s| {
        switch (s.kind) {
            .note => {
                if (s.velocity == 0 or s.gate == 0 or s.gate > 100) return error.InvalidStep;
                if ((s.mode == .interval or s.mode == .approach) and s.degree != 0) return error.InvalidStep;
                if (s.mode == .chord_tone and p.min_chord_tones == 0) return error.InvalidPattern;
                can_tie = true;
            },
            .rest => {
                if (s.velocity != 0 or s.gate != 0) return error.InvalidStep;
                can_tie = false;
            },
            .tie => {
                if (!can_tie) return error.InvalidTie;
                if (s.velocity != 0 or s.gate == 0 or s.gate > 100) return error.InvalidStep;
            },
        }
    }
}
pub fn validateConfig(p: BassPattern, cfg: Config) Error!void {
    if (cfg.scale.len == 0 or cfg.scale.len > 12 or cfg.scale[0] != 0) return error.InvalidScale;
    for (cfg.scale, 0..) |v, i| {
        if (v >= 12 or (i > 0 and cfg.scale[i - 1] >= v)) return error.InvalidScale;
    }
    if (cfg.harmony.len != 1 and cfg.harmony.len != p.steps.len) return error.InvalidHarmony;
    for (cfg.harmony) |h| {
        if (h.chord_degrees.len < p.min_chord_tones) return error.InsufficientChordTones;
        for (h.chord_degrees, 0..) |d, i| {
            if (d < 0 or @as(usize, @intCast(d)) >= cfg.scale.len or (i > 0 and h.chord_degrees[i - 1] >= d) or (i == 0 and d != 0)) return error.InvalidHarmony;
        }
    }
}
// For a full beat containing paired subdivisions, their total length is preserved.
// An odd-length cycle may end on the swung half-pair; see README.
pub fn tickAt(p: BassPattern, unit: u32, step: u32) u32 {
    const base = step * unit;
    if (step % 2 == 0 or p.swing == 50) return base;
    return base + (2 * unit * @as(u32, p.swing) / 100 - unit);
}
fn degreeMidi(cfg: Config, d: i32) i32 {
    const n: i32 = @intCast(cfg.scale.len);
    return @as(i32, cfg.tonic_midi) + @as(i32, cfg.scale[@intCast(@mod(d, n))]) + @divFloor(d, n) * 12;
}
fn rawMidi(p: BassPattern, cfg: Config, h: Harmony, s: BassStep) i32 {
    const anchor: i32 = if (p.anchor == .tonic) 0 else h.chord_degree;
    const n: i32 = @intCast(cfg.scale.len);
    const offset: i32 = @as(i32, s.octave) * 12 + @as(i32, s.accidental);
    return switch (s.mode) {
        .degree => degreeMidi(cfg, anchor + @as(i32, s.degree)) + offset,
        .interval => degreeMidi(cfg, anchor) + offset,
        .approach => degreeMidi(cfg, h.next_chord_degree) + offset,
        .chord_tone => blk: {
            const m: i32 = @intCast(h.chord_degrees.len);
            const d: i32 = s.degree;
            break :blk degreeMidi(cfg, anchor + @divFloor(d, m) * n + @as(i32, h.chord_degrees[@intCast(@mod(d, m))])) + offset;
        },
    };
}
fn fit(raw: i32, policy: RangePolicy) ?u7 {
    if (raw >= 0 and raw <= 127) return @intCast(raw);
    if (policy == .reject) return null;
    if (raw < 0) return @intCast(@mod(raw, 12));
    return @intCast(127 - @mod(127 - raw, 12));
}
fn inScale(cfg: Config, raw: i32) bool {
    const pc: u7 = @intCast(@mod(raw - @as(i32, cfg.tonic_midi), 12));
    return std.mem.indexOfScalar(u7, cfg.scale, pc) != null;
}
/// Validates configuration before writing; caller provides storage for every
/// note onset (including potentially rejected notes). No heap allocation.
/// A span is a single monophonic attack + release, including all following ties.
/// Slide is metadata, not a MIDI pitch-bend or overlapping-note implementation.
pub fn renderCycle(p: BassPattern, cfg: Config, out: []NoteSpan) Error!Result {
    try validatePattern(p);
    try validateConfig(p, cfg);
    const unit = try unitTicks(p);
    var needed: usize = 0;
    for (p.steps) |s| {
        if (s.kind == .note) needed += 1;
    }
    if (out.len < needed) return error.BufferTooSmall;
    const end_tick = tickAt(p, unit, @intCast(p.steps.len));
    var i: usize = 0;
    var written: usize = 0;
    var skipped: usize = 0;
    while (i < p.steps.len) {
        const s = p.steps[i];
        if (s.kind != .note) {
            i += 1;
            continue;
        }
        var end = i + 1;
        while (end < p.steps.len and p.steps[end].kind == .tie) : (end += 1) {}
        const last = end - 1;
        const gate = p.steps[last].gate;
        const on = tickAt(p, unit, @intCast(i));
        const last_on = tickAt(p, unit, @intCast(last));
        const last_end = tickAt(p, unit, @intCast(end));
        const off = last_on + @max(1, (last_end - last_on) * @as(u32, gate) / 100);
        const h = cfg.harmony[if (cfg.harmony.len == 1) 0 else i];
        const raw = rawMidi(p, cfg, h, s);
        const midi = if (cfg.chromatic == .strict and !inScale(cfg, raw)) null else fit(raw, cfg.range);
        if (midi) |note| {
            out[written] = .{ .on_tick = on, .off_tick = off, .midi = note, .velocity = s.velocity, .slide = s.slide, .step = @intCast(i) };
            written += 1;
        } else {
            skipped += 1;
        }
        i = end;
    }
    return .{ .spans = out[0..written], .cycle_ticks = end_tick, .skipped = skipped };
}
