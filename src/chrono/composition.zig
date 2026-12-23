//! Independent of host time, audio devices and allocators. Any step can be
//! reconstructed directly after a seek, with no random stream to replay.
const std = @import("std");
pub const engines = @import("engines");
pub const Harmony = @import("harmony.zig");

pub const ppq = 960;
pub const ticks_per_step = ppq / 4;
pub const lengths = [_]u8{ 8, 12, 16, 24, 32, 48, 64 };
pub const roots = [_][]const u8{ "C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B" };
pub const modes = [_][]const u8{ "Motif", "Arpeggio", "Fibonacci", "Random" };

pub const PitchSet = struct {
    bits: u12,

    pub fn from(intervals: []const u8) PitchSet {
        var bits: u12 = 0;
        for (intervals) |i| bits |= @as(u12, 1) << @intCast(i % 12);
        return .{ .bits = bits };
    }

    pub fn contains(self: PitchSet, note: u8) bool {
        return self.bits & (@as(u12, 1) << @intCast(note % 12)) != 0;
    }

    pub fn transpose(self: PitchSet, semitones: i32) PitchSet {
        return .{ .bits = std.math.rotl(u12, self.bits, @mod(semitones, 12)) };
    }

    /// Ascending scale degrees, including the octave when wrapping.
    pub fn interval(self: PitchSet, degree: u8) u16 {
        const n = @popCount(self.bits);
        std.debug.assert(n > 0);
        var bits = self.bits;
        for (0..degree % n) |_| bits &= bits - 1;
        return @as(u16, degree / n) * 12 + @ctz(bits);
    }
};

// Order is part of CLAP automation and saved bank data. First twelve
// entries retain their original indices and pitch classes. "Diminished"
// was specifically the whole-half octatonic collection.
pub const Family = enum { core, symmetric, middle_east, east_asia, south_asia };
const Scale = struct {
    name: []const u8,
    family: Family,
    notes: PitchSet,
};
fn scaleDef(family: Family, name: []const u8, intervals: []const u8) Scale {
    const notes = PitchSet.from(intervals);
    std.debug.assert(intervals.len >= 5 and intervals.len <= 8 and intervals[0] == 0);
    std.debug.assert(@popCount(notes.bits) == intervals.len);
    return .{ .name = name, .family = family, .notes = notes };
}

// Regional presets are twelve-tone MIDI pitch collections. They do not
// change tuning or impose a tradition's melodic or ornamentation rules.
pub const catalog = [_]Scale{
    scaleDef(.core, "Major", &.{ 0, 2, 4, 5, 7, 9, 11 }),
    scaleDef(.core, "Natural minor", &.{ 0, 2, 3, 5, 7, 8, 10 }),
    scaleDef(.core, "Dorian", &.{ 0, 2, 3, 5, 7, 9, 10 }),
    scaleDef(.core, "Phrygian", &.{ 0, 1, 3, 5, 7, 8, 10 }),
    scaleDef(.core, "Lydian", &.{ 0, 2, 4, 6, 7, 9, 11 }),
    scaleDef(.core, "Mixolydian", &.{ 0, 2, 4, 5, 7, 9, 10 }),
    scaleDef(.core, "Locrian", &.{ 0, 1, 3, 5, 6, 8, 10 }),
    scaleDef(.core, "Harmonic minor", &.{ 0, 2, 3, 5, 7, 8, 11 }),
    scaleDef(.core, "Melodic minor", &.{ 0, 2, 3, 5, 7, 9, 11 }),
    scaleDef(.core, "Minor pentatonic", &.{ 0, 3, 5, 7, 10 }),
    scaleDef(.core, "Major pentatonic", &.{ 0, 2, 4, 7, 9 }),
    scaleDef(.symmetric, "Whole-Half", &.{ 0, 2, 3, 5, 6, 8, 9, 11 }),
    scaleDef(.symmetric, "Half-Whole", &.{ 0, 1, 3, 4, 6, 7, 9, 10 }),
    scaleDef(.symmetric, "Whole Tone", &.{ 0, 2, 4, 6, 8, 10 }),
    scaleDef(.symmetric, "Augmented", &.{ 0, 3, 4, 7, 8, 11 }),
    scaleDef(.middle_east, "Hijaz", &.{ 0, 1, 4, 5, 7, 8, 10 }),
    scaleDef(.middle_east, "Hijazkar", &.{ 0, 1, 4, 5, 7, 8, 11 }),
    scaleDef(.middle_east, "Nikriz", &.{ 0, 2, 3, 6, 7, 9, 10 }),
    scaleDef(.middle_east, "Nawa Athar", &.{ 0, 2, 3, 6, 7, 8, 11 }),
    scaleDef(.middle_east, "Persian", &.{ 0, 1, 4, 5, 6, 8, 11 }),
    scaleDef(.middle_east, "Saba Zamzam", &.{ 0, 1, 3, 4, 7, 8, 10 }),
    scaleDef(.east_asia, "Hirajoshi", &.{ 0, 2, 3, 7, 8 }),
    scaleDef(.east_asia, "Iwato", &.{ 0, 1, 5, 6, 10 }),
    scaleDef(.east_asia, "In Sen", &.{ 0, 1, 5, 7, 10 }),
    scaleDef(.east_asia, "Kumoi", &.{ 0, 2, 3, 7, 9 }),
    scaleDef(.east_asia, "Kumoi Joshi", &.{ 0, 1, 5, 7, 8 }),
    scaleDef(.east_asia, "Chinese Penta", &.{ 0, 4, 6, 7, 11 }),
    scaleDef(.east_asia, "Pelog", &.{ 0, 1, 3, 7, 8 }),
    scaleDef(.south_asia, "Todi Thaat", &.{ 0, 1, 3, 6, 7, 8, 11 }),
    scaleDef(.south_asia, "Marwa Thaat", &.{ 0, 1, 4, 6, 7, 9, 11 }),
    scaleDef(.south_asia, "Poorvi Thaat", &.{ 0, 1, 4, 6, 7, 8, 11 }),
    scaleDef(.south_asia, "Malkauns", &.{ 0, 3, 5, 8, 10 }),
    scaleDef(.south_asia, "Durga", &.{ 0, 2, 5, 7, 9 }),
    scaleDef(.south_asia, "Hamsadhwani", &.{ 0, 2, 4, 7, 11 }),
};
pub const scales = blk: {
    var result: [catalog.len][]const u8 = undefined;
    for (catalog, 0..) |entry, i| result[i] = entry.name;
    break :blk result;
};
pub const sets = blk: {
    var result: [catalog.len]PitchSet = undefined;
    for (catalog, 0..) |entry, i| result[i] = entry.notes;
    break :blk result;
};

pub const default_levels = [4]u7{ 65, 42, 18, 55 };
/// Temporary playback offsets. Host values use zero-based ranges.
pub const Performance = struct {
    drop: bool = false,
    roll: bool = false,
    mirror: bool = false,
    thin: u7 = 0,
    gate: u7 = 85, // +15 gives 15..100 percent
    accent: u7 = 40, // -40 gives -40..40 velocity
    /// Pads the host holds down, one bit each. See `deck.zig`.
    pads: u32 = 0,
    /// Macros and the scene belong to the whole project, not to a pattern.
    macros: [8]u7 = @splat(0),
    scene: u4 = 0,
    /// Set while a lane is asked what it would play in a fill.
    fill: bool = false,
    /// Extra hits for a lane whose rhythm counts its pulses.
    pulses: i8 = 0,
    local_mix: bool = false, // Stage has already loaded this lane’s kit mix.
};

pub const Settings = struct {
    root: u4 = 5,
    scale: u6 = 11,
    seed: u16 = 8222,
    swing: u6 = 12,
    length: u3 = 4,
    mode: u2 = 0,
    bypass: bool = false,
    melody: u7 = 65,
    bass: u7 = 42,
    chords: u7 = 18,
    drums: u7 = 55,
    // Densities of lanes 5 to 16. The word below is full, so these have
    // their own storage and automation parameters.
    levels: [12]u7 = default_levels ++ default_levels ++ default_levels,
    voices: u3 = 0, // Auto keeps the native voicing of each source.
    // The drum kit's mix: overall chance, evolution, rolls and ghosts, then
    // an amount and a chance for each of its eight instruments.
    drum: [20]u7 = [_]u7{ 100, 100, 0, 0 } ++ @as([8]u7, @splat(50)) ++ @as([8]u7, @splat(100)),

    // Performance state. Never saved with a pattern.
    performance: Performance = .{},
    slot: u5 = 0, // bank times four, plus the pattern in it
    key: ?u4 = null, // root played on the MIDI input
    chord: u12 = 0, // pitch classes played on the MIDI input

    /// The settings a pattern owns, without any performance state.
    pub fn stored(s: Settings) Settings {
        var result = s;
        result.performance = .{};
        result.slot = 0;
        result.key = null;
        result.chord = 0;
        return result;
    }

    pub fn tonic(s: Settings) u4 {
        return s.key orelse s.root;
    }

    // One atomic load still covers the original controls. Combining root and scale
    // in base 12 takes nine bits. Four base-101 percentages fit in 27.
    const Word = packed struct(u64) {
        key: u9,
        seed: u16,
        swing: u6,
        length: u3,
        mode: u2,
        bypass: bool,
        levels: u27,
    };

    pub fn bits(s: Settings) u64 {
        const levels = ((@as(u27, s.drums) * 101 + s.chords) * 101 + s.bass) * 101 + s.melody;
        return @bitCast(Word{ .key = @as(u9, s.scale) * 12 + s.root, .seed = s.seed, .swing = s.swing, .length = s.length, .mode = s.mode, .bypass = s.bypass, .levels = levels });
    }

    pub fn unpack(raw: u64) Settings {
        const w: Word = @bitCast(raw);
        return .{ .root = @intCast(w.key % 12), .scale = @intCast(w.key / 12), .seed = w.seed, .swing = w.swing, .length = w.length, .mode = w.mode, .bypass = w.bypass, .melody = @intCast(w.levels % 101), .bass = @intCast(w.levels / 101 % 101), .chords = @intCast(w.levels / (101 * 101) % 101), .drums = @intCast(w.levels / (101 * 101 * 101)) };
    }

    pub fn decode(raw: u64) ?Settings {
        const w: Word = @bitCast(raw);
        if (w.levels >= 101 * 101 * 101 * 101) return null;
        const s = unpack(raw);
        return if (s.valid()) s else null;
    }

    pub fn valid(s: Settings) bool {
        for (s.levels) |level| if (level > 100) return false;
        for (s.drum) |v| if (v > 100) return false;
        return s.root < roots.len and s.scale < sets.len and s.swing <= 50 and
            s.length < lengths.len and s.melody <= 100 and s.bass <= 100 and
            s.chords <= 100 and s.drums <= 100;
    }

    pub fn steps(s: Settings) u8 {
        return lengths[s.length];
    }

    // Heavy Water's long/short sixteenth pairs, in ticks instead of samples.
    pub fn tick(s: Settings, step: i64) i64 {
        const delay = @divTrunc(@as(i64, s.swing) * ticks_per_step + 50, 100);
        return step * ticks_per_step + if (step & 1 != 0) delay else 0;
    }
};

pub const Note = struct {
    channel: u4,
    pitch: u7,
    velocity: u7,

    pub fn midi(note: Note, on: bool) [3]u8 {
        const status: u8 = if (on) 0x90 else 0x80;
        return .{ status | note.channel, note.pitch, if (on) note.velocity else 64 };
    }
};

pub const Step = struct {
    // Melody, bass, three chord tones, kick, clap, hat.
    notes: [12]Note = undefined,
    count: usize = 0,
    duration: i64,

    pub fn slice(self: *const Step) []const Note {
        return self.notes[0..self.count];
    }

    fn add(self: *Step, channel: u4, pitch: u16, velocity: u7) void {
        self.notes[self.count] = .{ .channel = channel, .pitch = @intCast(pitch), .velocity = velocity };
        self.count += 1;
    }
};

/// Distribute k pulses as evenly as possible, starting on the downbeat.
fn hit(step: u32, length: u32, density: u32) bool {
    const k = (length * density + 50) / 100;
    return step * k % length < k;
}

pub fn random(seed: u16, index: u32) u32 {
    var x = (@as(u32, seed) << 16) | index;
    x ^= x >> 16;
    x *%= 0x7feb352d;
    x ^= x >> 15;
    x *%= 0x846ca68b;
    return x ^ (x >> 16);
}

const fibonacci = blk: {
    var seq: [64]u8 = undefined;
    seq[0] = 0;
    seq[1] = 1;
    for (2..seq.len) |i| seq[i] = (seq[i - 1] + seq[i - 2]) % 8;
    break :blk seq;
};

pub fn generate(s: Settings, index: i64) Step {
    return generateLength(s, index, s.steps(), false);
}

pub fn generateLength(s: Settings, index: i64, len: u8, advance_on_hit: bool) Step {
    return generateWith(s, index, len, .{ .advance_on_hit = advance_on_hit });
}

pub const Options = struct {
    harmony: Harmony = .{},
    clock: u8 = 0,
    advance_on_hit: bool = false,
    pulse_index: ?u32 = null,
};

pub fn generateWith(s: Settings, index: i64, len: u8, options: Options) Step {
    const i: u32 = @intCast(@mod(index, len));
    var out = Step{ .duration = @divTrunc((s.tick(index + 1) - s.tick(index)) * 3, 4) };
    if (s.bypass) return out;

    const scale = sets[s.scale];
    const h = options.harmony;
    const part = h.slot(if (h.shared) options.clock else i);
    const degree = h.degree(s, part);
    const root: u16 = s.tonic();
    const r = random(s.seed, i);
    const accent: u7 = if (i % 4 == 0) 110 else 86;
    const velocity = accent + @as(u7, @intCast(r % 16));
    if (hit(i, len, s.melody)) {
        // Number of pulses strictly before i. Derive it directly so a seek
        // gives the same arpeggio as playing from the beginning.
        const k = (@as(u32, len) * s.melody + 50) / 100;
        const phase = if (options.advance_on_hit) options.pulse_index orelse ((i * k + len - 1) / len) else i;
        const offset: u8 = switch (s.mode) {
            0 => @intCast(random(s.seed, i % 8) % 6),
            1 => @intCast((phase % 4) * 2),
            2 => fibonacci[i],
            3 => @intCast((r >> 8) % 10),
        };
        out.add(0, 60 + root + scale.interval(degree + offset), velocity);
    }
    if (hit(i, len, s.bass)) {
        const jump: u8 = if (i % 4 != 0 and r & 32 != 0) 4 else 0;
        out.add(1, 36 + root + scale.interval(degree + jump), accent);
    }
    if (hit(i, len, s.chords)) {
        for (h.voiced(s, part)[0..if (s.voices == 0) @as(usize, 3) else s.voices]) |pitch| out.add(2, pitch, velocity - 15);
    }
    // NOVABOY's GM kick, clap and hats in the fourth generator slot.
    if (i % 4 == 0 and hit(i / 4, (len + 3) / 4, @min(100, @as(u32, s.drums) * 2))) out.add(3, 36, 120);
    if (i % 8 == 4 and s.drums >= 30) out.add(3, 39, 105);
    if (hit(i + 2, len, s.drums)) out.add(3, if (i % 8 == 6) 46 else 42, velocity - 18);
    return out;
}

test "pitch classes and negative transposition" {
    const c = sets[0];
    try std.testing.expect(c.contains(60) and !c.contains(61));
    try std.testing.expect(c.transpose(-1).contains(59));
    try std.testing.expectEqual(c.bits, c.transpose(7).transpose(-7).bits);
    try std.testing.expectEqual(12, c.interval(7));
}

test "every density gives the requested rounded pulse count" {
    for (lengths) |len| for (0..101) |d| {
        var n: usize = 0;
        for (0..len) |i| n += @intFromBool(hit(@intCast(i), len, @intCast(d)));
        try std.testing.expectEqual((len * d + 50) / 100, n);
    };
}

test "every pitched note belongs to the key and the loop is deterministic across seeks" {
    var s = Settings{ .length = 6, .melody = 100, .bass = 100, .chords = 100, .drums = 100 };
    for (sets, 0..) |scale, k| for (0..4) |mode| {
        s.scale = @intCast(k);
        s.mode = @intCast(mode);
        const key = scale.transpose(s.root);
        for (0..64) |i| {
            const step: i64 = @intCast(i);
            const a = generate(s, step);
            const b = generate(s, step - 64);
            try std.testing.expectEqualSlices(Note, a.slice(), b.slice());
            for (a.slice()) |note| {
                if (note.channel != 3) try std.testing.expect(key.contains(note.pitch));
                try std.testing.expect(note.velocity > 0);
            }
        }
    };
}

test "octatonic patterns alternate through the octave and whole tone stays even" {
    for ([_]u8{ 11, 12, 13 }, [_]u8{ 2, 1, 2 }) |id, start| {
        const set = sets[id];
        const n: u8 = @popCount(set.bits);
        try std.testing.expectEqual(if (id == 13) @as(u8, 6) else 8, n);
        for (0..n) |i| {
            const step: u8 = @intCast(i);
            const distance = set.interval(step + 1) - set.interval(step);
            try std.testing.expectEqual(if (id == 13 or i % 2 == 0) start else 3 - start, distance);
        }
    }
}

test "all roots and scale choices fit the atomic settings word without changing other fields" {
    for (sets, 0..) |set, i| {
        for (sets[0..i]) |other| try std.testing.expect(set.bits != other.bits);
        for (0..12) |root| {
            const s = Settings{ .root = @intCast(root), .scale = @intCast(i), .seed = 65535, .mode = 3, .swing = 50, .length = 6, .bypass = true, .melody = 100, .bass = 0, .chords = 99, .drums = 100 };
            try std.testing.expectEqual(s, Settings.decode(s.bits()).?);
        }
    }
    try std.testing.expect(Settings.decode(0xffffffffffffffff) == null);
    try std.testing.expect(Settings.decode(12 * sets.len) == null);
    try std.testing.expect(Settings.decode(@as(u64, 101 * 101 * 101 * 101) << 37) == null);
}
