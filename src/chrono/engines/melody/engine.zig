const std = @import("std");

pub const Transform = enum { prime, retrograde, inversion, retrograde_inversion };
pub const Traversal = enum { forward, ping_pong };
pub const Space = enum { scale, chord };
pub const RangePolicy = enum { reject, octave_fold };
pub const Category = enum { scalar, intervals, arpeggio, accompaniment, ornament, pedal, virtuoso, counterpoint };
pub const Pattern = struct {
    id: []const u8,
    name: []const u8,
    category: Category,
    offsets: []const i8,
    // Optional per-note octave displacement. Empty means all zero.
    octaves: []const i8 = &.{},
    space: Space = .scale,
    sequence_step: i8 = 0, // ALWAYS parent-scale degrees per traversal cycle.
    min_chord_tones: u8 = 0,
    description: []const u8 = "",
};

pub const Scale = []const u7;
// Chord offsets are ascending parent-scale degree indices within a single octave,
// relative to the anchor. E.g. .{0,2,4} for a heptatonic tertian triad.
pub const Config = struct {
    scale: Scale,
    root_midi: u7,
    pattern: Pattern,
    chord_degrees: []const i8 = &.{},
    base_degree: i32 = 0,
    transform: Transform = .prime,
    traversal: Traversal = .forward,
    range_policy: RangePolicy = .reject,
    cycles: u32 = 1,
    invert_sequence: bool = true,
};

pub const Event = struct {
    degree: i64,
    raw_midi: i64,
    // null = out of MIDI range; event is consumed but no note should be emitted.
    midi: ?u7,
    cycle: u32,
    cell_index: usize,
};
pub const InitError = error{ EmptyScale, InvalidScale, EmptyPattern, InvalidOctaves, InvalidChord, TooFewChordTones };

pub const Generator = struct {
    config: Config,
    cursor: usize = 0,
    cycle: u32 = 0,

    pub fn init(c: Config) InitError!Generator {
        if (c.scale.len == 0) return error.EmptyScale;
        if (c.scale.len > 12 or c.scale[0] != 0) return error.InvalidScale;
        for (c.scale, 0..) |v, i| {
            if (v >= 12 or (i != 0 and v <= c.scale[i - 1])) return error.InvalidScale;
        }
        if (c.pattern.offsets.len == 0) return error.EmptyPattern;
        if (c.pattern.octaves.len != 0 and c.pattern.octaves.len != c.pattern.offsets.len) return error.InvalidOctaves;
        if (c.pattern.space == .chord) {
            if (c.chord_degrees.len == 0 or c.chord_degrees[0] != 0) return error.InvalidChord;
            if (c.chord_degrees.len < c.pattern.min_chord_tones) return error.TooFewChordTones;
            for (c.chord_degrees, 0..) |d, i| {
                if (d < 0 or @as(usize, @intCast(d)) >= c.scale.len or (i != 0 and d <= c.chord_degrees[i - 1])) return error.InvalidChord;
            }
        }
        return .{ .config = c };
    }

    pub fn reset(self: *Generator) void {
        self.cursor = 0;
        self.cycle = 0;
    }

    pub fn traversalLength(self: *const Generator) usize {
        const n = self.config.pattern.offsets.len;
        return if (self.config.traversal == .ping_pong and n > 1) n + (n - 2) else n;
    }

    fn reversed(self: *const Generator) bool {
        return switch (self.config.transform) {
            .retrograde, .retrograde_inversion => true,
            else => false,
        };
    }

    fn inverted(self: *const Generator) bool {
        return switch (self.config.transform) {
            .inversion, .retrograde_inversion => true,
            else => false,
        };
    }

    // One bounded event per call; no allocation, I/O, locks, or search loops.
    // The caller owns all backing slices and keeps them alive and immutable.
    pub fn next(self: *Generator) ?Event {
        if (self.cycle >= self.config.cycles) return null;
        const c = self.config;
        const pat = c.pattern;
        const n = pat.offsets.len;
        const forward_index = if (self.cursor < n) self.cursor else 2 * (n - 1) - self.cursor;
        const idx = if (self.reversed()) n - 1 - forward_index else forward_index;

        const N: i64 = @intCast(c.scale.len);
        const S: i64 = if (pat.space == .chord) @intCast(c.chord_degrees.len) else N;
        const octave: i64 = if (pat.octaves.len == 0) 0 else pat.octaves[idx];
        var index: i64 = @as(i64, pat.offsets[idx]) + octave * S;
        if (self.inverted()) index = -index;
        const offset: i64 = if (pat.space == .scale) index else @divFloor(index, S) * N + c.chord_degrees[@intCast(@mod(index, S))];

        const seq_sign: i64 = if (self.inverted() and c.invert_sequence) -1 else 1;
        const anchor = @as(i64, c.base_degree) + @as(i64, self.cycle) * @as(i64, pat.sequence_step) * seq_sign;
        const degree = anchor + offset;
        const raw = @as(i64, c.root_midi) + @as(i64, c.scale[@intCast(@mod(degree, N))]) + @divFloor(degree, N) * 12;
        const midi: ?u7 = switch (c.range_policy) {
            .reject => if (raw < 0 or raw > 127) null else @intCast(raw),
            .octave_fold => fold(raw),
        };
        const event: Event = .{ .degree = degree, .raw_midi = raw, .midi = midi, .cycle = self.cycle, .cell_index = idx };

        self.cursor += 1;
        if (self.cursor == self.traversalLength()) {
            self.cursor = 0;
            self.cycle += 1;
        }
        return event;
    }
};

fn fold(raw: i64) u7 {
    if (raw < 0) return @intCast(@mod(raw, 12));
    if (raw > 127) return @intCast(127 - @mod(127 - raw, 12));
    return @intCast(raw);
}

pub const scales = struct {
    pub const major = [_]u7{ 0, 2, 4, 5, 7, 9, 11 };
    pub const natural_minor = [_]u7{ 0, 2, 3, 5, 7, 8, 10 };
    pub const harmonic_minor = [_]u7{ 0, 2, 3, 5, 7, 8, 11 };
    pub const dorian = [_]u7{ 0, 2, 3, 5, 7, 9, 10 };
    pub const phrygian = [_]u7{ 0, 1, 3, 5, 7, 8, 10 };
    pub const lydian = [_]u7{ 0, 2, 4, 6, 7, 9, 11 };
    pub const mixolydian = [_]u7{ 0, 2, 4, 5, 7, 9, 10 };
    pub const locrian = [_]u7{ 0, 1, 3, 5, 6, 8, 10 };
    pub const major_pentatonic = [_]u7{ 0, 2, 4, 7, 9 };
    pub const minor_pentatonic = [_]u7{ 0, 3, 5, 7, 10 };
    pub const whole_tone = [_]u7{ 0, 2, 4, 6, 8, 10 };
    pub const octatonic = [_]u7{ 0, 1, 3, 4, 6, 7, 9, 10 };
    pub const chromatic = [_]u7{ 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11 };
};

pub const FillKind = enum { octave_up, leap_and_fill };
pub const FillError = error{ InvalidScaleLength, BufferTooSmall };
// Caller-owned storage; octave_up includes both root and octave.
// leap_and_fill emits root, octave, N-1 ... 1, then ends.
pub fn fillOctavePattern(out: []i8, scale_len: usize, kind: FillKind) FillError![]const i8 {
    if (scale_len == 0 or scale_len > 12) return error.InvalidScaleLength;
    if (out.len < scale_len + 1) return error.BufferTooSmall;
    for (0..scale_len + 1) |i| {
        out[i] = @intCast(switch (kind) {
            .octave_up => i,
            .leap_and_fill => if (i == 0) 0 else scale_len + 1 - i,
        });
    }
    return out[0 .. scale_len + 1];
}
