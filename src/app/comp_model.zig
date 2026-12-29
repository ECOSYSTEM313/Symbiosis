//! A model trained on one performance and shared by all of its answering parts.
//! Only the editing thread touches it. The result is ordinary piano-roll MIDI.
const std = @import("std");
const theory = @import("theory");
const Track = @import("../rack/track.zig");
const Clip = Track.Clip;
const Model = @This();
const tick = Track.ticks_per_step;

pub const Role = enum(u2) { melody, bass, chords, drums };
pub const Options = struct {
    seed: u32,
    part: usize,
    role: Role,
    density: u8,
    variation: u8,
    feel: u8,
};
pub const Stats = struct { notes: usize, onsets: usize, tonic: u8, minor: bool };

pulses: []Pulse,
meter: u3,
key: theory.Key = .{},
onsets: usize = 0,
all: Touch = .{},
phase: [24]Touch = @splat(.{}),
rhythm: Rhythm = .{},
motion: Motion = .{},

pub fn stats(self: *const Model) Stats {
    return .{ .notes = self.all.count, .onsets = self.onsets, .tonic = self.key.tonic, .minor = self.key.dark() };
}

pub fn deinit(self: *Model, alloc: std.mem.Allocator) void {
    alloc.free(self.pulses);
    self.* = undefined;
}

const Touch = struct {
    count: u32 = 0,
    strength: u32 = 0,
    drift: i32 = 0,
    duration: u64 = 0,

    fn add(t: *Touch, when: i32, length: u32, velocity: u7) void {
        t.count += 1;
        t.strength += velocity;
        t.drift += when;
        t.duration += length;
    }

    fn average(t: Touch) i32 {
        return @intCast(t.strength / t.count);
    }
};

const Pulse = struct {
    touch: Touch = .{},
    top: ?u7 = null,
    chord: theory.Chord = .{},

    fn hit(p: Pulse) bool {
        return p.touch.count != 0;
    }
};

/// A binary variable-order Markov chain over the last four pulses. Nodes in
/// the table are indexed by a leading 1 followed by that many history bits.
/// Each longer context borrows two observations from the shorter context.
const Rhythm = struct {
    const Counts = struct { hits: u16 = 0, total: u16 = 0 };
    states: [32]Counts = @splat(.{}),

    fn train(r: *Rhythm, history: u4, hit: bool) void {
        inline for (0..5) |order| {
            const state = &r.states[(1 << order) + (@as(usize, history) & ((1 << order) - 1))];
            state.total += 1;
            state.hits += @intFromBool(hit);
        }
    }
    fn predict(r: *const Rhythm, history: u4) i32 {
        var chance: i32 = 50;
        inline for (0..5) |order| {
            const state = r.states[(1 << order) + (@as(usize, history) & ((1 << order) - 1))];
            chance = @divTrunc(2 * chance + 100 * @as(i32, state.hits), 2 + state.total);
        }
        return chance;
    }
};

/// Learn the size and direction of the next interval given the previous
/// direction. Unseen directions back off to the whole performance.
const Motion = struct {
    counts: [4][15]u16 = @splat(@splat(0)),
    total: [4]u16 = @splat(0),

    fn direction(interval: i32) usize {
        return @intCast(2 + @as(i32, std.math.sign(interval)));
    }
    fn train(m: *Motion, previous: i32, interval: i32) void {
        for ([_]usize{ 0, direction(previous) }) |row| {
            m.counts[row][@intCast(7 + interval)] += 1;
            m.total[row] += 1;
        }
    }
    fn sample(m: *const Motion, previous: i32, random: std.Random) i32 {
        const row = if (m.total[direction(previous)] > 0) direction(previous) else 0;
        if (m.total[row] != 0) {
            var x = random.uintLessThan(u16, m.total[row]);
            for (m.counts[row], 0..) |n, i| {
                if (x < n) return @as(i32, @intCast(i)) - 7;
                x -= n;
            }
        }
        return 0;
    }
};

fn hear(self: *Model, start: u32, length: u32, pitch: u7, velocity: u7, drum: bool) void {
    const bar = theory.write.meters[self.meter].bar() / tick;
    const index = @min(self.pulses.len - 1, (start + tick / 2) / tick);
    const offset = @as(i32, @intCast(start)) - @as(i32, @intCast(index * tick));
    const p = &self.pulses[index];
    p.touch.add(offset, length, velocity);
    self.phase[index % bar].add(offset, length, velocity);
    self.all.add(offset, length, velocity);
    if (!drum) p.top = @max(p.top orelse 0, pitch);
}

fn earlier(_: void, a: theory.hear.Note, b: theory.hear.Note) bool {
    return a.start < b.start;
}

pub fn learn(alloc: std.mem.Allocator, c: *const Clip) !Model {
    if (c.steps == 0 or c.steps > Clip.max_steps) return error.NoMidi;
    var self = Model{ .pulses = try alloc.alloc(Pulse, c.steps), .meter = c.meter };
    errdefer self.deinit(alloc);
    @memset(self.pulses, .{});
    const end: u32 = @intCast(c.length());
    var tones: std.ArrayList(theory.hear.Note) = .empty;
    defer tones.deinit(alloc);

    for (c.notes()) |note| {
        if (note.start >= end or !note.comes(0) or note.velocity == 0) continue;
        const voice = c.voicing(note);
        const duration = @min(end - note.start, voice.long);
        const repeats: u32 = @min(voice.long, @as(u32, @max(1, note.repeats)));
        for (0..voice.count()) |k| {
            const tone = voice.tone(k);
            const drum = voice.lane == Track.drum_lane;
            // A roll contributes to rhythm on every attack and to the
            // chord estimate for exactly its sounding duration.
            if (!drum) try tones.append(alloc, .{ .start = note.start, .length = duration, .pitch = tone.pitch });
            var at: u32 = 0;
            for (0..repeats) |j| {
                const until: u32 = @intCast(@min(duration, @as(u64, voice.long) * (j + 1) / repeats));
                self.hear(note.start + at, until - at, tone.pitch, tone.velocity, drum);
                at = until;
                if (at == duration) break;
            }
        }
    }
    if (c.sequencer) {
        // Use the same first pass that the roll displays, including muted
        // lanes, step locks, pattern effects, song chords and favorite pads.
        const work = try alloc.create(Track.Lister);
        defer alloc.destroy(work);
        work.* = .{};
        for (work.sequence(c, 0)) |n| {
            const start: u32 = @intCast(@max(0, n.tick));
            if (start >= end or n.end <= start or n.velocity == 0) continue;
            const length: u32 = @intCast(@min(end, n.end) - start);
            const drum = n.lane == Track.drum_lane;
            self.hear(start, length, n.pitch, n.velocity, drum);
            if (!drum) try tones.append(alloc, .{ .start = start, .length = length, .pitch = n.pitch });
        }
    }
    if (self.all.count == 0) return error.NoMidi;
    std.mem.sort(theory.hear.Note, tones.items, {}, earlier);
    const row = theory.Key{ .tonic = c.settings.root, .scale = c.settings.scale };
    self.key = if (c.native_key != null or c.scene_chords.on()) row else theory.hear.keyOf(tones.items) orelse row;
    const beat = theory.write.meters[c.meter].pulse();
    var found: [Clip.max_steps]theory.hear.Found = undefined;
    const progression = if (tones.items.len == 0) found[0..0] else try theory.hear.chordsOf(alloc, tones.items, end, beat, self.key, &found);
    var chord = theory.ways.onStep(self.key, 0, 3) orelse theory.Chord{ .root = self.key.tonic, .kind = if (self.key.dark()) .minor else .major };
    var next: usize = 0;
    var previous: ?u7 = null;
    var interval: i32 = 0;
    var history: u4 = 0;
    for (self.pulses, 0..) |*p, i| {
        const at = i * tick;
        while (next < progression.len and progression[next].at <= at) : (next += 1) {
            chord = progression[next].chord;
            // A single sustained tone often yields an open fifth. Fill
            // the third in the song's key when that root is diatonic.
            if (chord.kind == .fifth) for (0..7) |degree| {
                const triad = theory.ways.onStep(self.key, degree, 3) orelse continue;
                if (triad.root == chord.root) {
                    chord = triad;
                    break;
                }
            };
        }
        p.chord = if (c.scene_chords.chordAt(@floatFromInt(at))) |exact| c.inRow(exact) else chord;
        self.rhythm.train(history, p.hit());
        history = history << 1 | @intFromBool(p.hit());
        self.onsets += @intFromBool(p.hit());
        if (p.top) |pitch| {
            if (previous) |last| {
                const by = std.math.clamp(@as(i32, pitch) - last, -7, 7);
                self.motion.train(interval, by);
                interval = by;
            }
            previous = pitch;
        }
    }
    return self;
}

fn signed(x: anytype) i32 {
    return @intCast(x);
}

fn answering(opts: Options) bool {
    // A rotating band can put the same instrument on every fourth track.
    // Use the full ordinal to choose between doubling and answering.
    return std.hash.int(@as(u64, opts.part)) & 1 != 0;
}

/// Prefer changes and strong beats in the foundation. A reply has the
/// opposite tendency, playing in the spaces between the musician's attacks.
fn bias(self: *const Model, opts: Options, i: usize, pos: usize, beat: usize, history: u4) i32 {
    const p = self.pulses[i];
    const change = i == 0 or !p.chord.same(self.pulses[i - 1].chord);
    const strong = pos % beat == 0;
    const source = if (p.hit()) @as(i32, 35) else -20;
    const prediction = self.rhythm.predict(history) - 50;
    const emphasis: i32 = switch (opts.role) {
        .melody => -source + @divTrunc(prediction, 2),
        .bass => source + prediction + @as(i32, if (strong) 30 else 0),
        .chords => prediction + @as(i32, if (strong) 10 else 0) + (if (answering(opts)) -source else source),
        .drums => @divTrunc(source, 2) + prediction + @as(i32, if (strong) 40 else 0),
    };
    const weight: i32 = if (opts.role == .melody) 0 else if (change) 90 else if (pos == 0) 45 else 0;
    return std.math.clamp(100 + weight + @divTrunc(emphasis * (200 - @as(i32, opts.variation)), 160), 15, 255);
}

fn anchorAt(self: *const Model, role: Role, i: usize, pos: usize, beat: usize) bool {
    return switch (role) {
        .bass, .chords => i == 0 or !self.pulses[i].chord.same(self.pulses[i - 1].chord),
        .drums => pos == 0 or (pos % beat == 0 and pos / beat % 2 != 0),
        .melody => false,
    };
}

/// Fixed-size output needs a density budget that covers the entire phrase.
/// Each measure receives a proportional share before any voices are written.
fn plan(self: *const Model, opts: Options, random: std.Random, out: []bool) void {
    const meter_ = theory.write.meters[self.meter];
    const bar = meter_.bar() / tick;
    const beat = meter_.pulse() / tick;
    const voices: usize = if (opts.role == .chords) 3 else 1;
    const ceiling = Clip.max_played / voices;
    const weight: usize = switch (opts.role) {
        .melody => 59,
        .bass => 65,
        .chords => 38,
        .drums => 89,
    };
    const bars = (out.len + bar - 1) / bar;
    var history: u4 = 0;
    var from: usize = 0;
    while (from < out.len) : (from += bar) {
        const end = @min(from + bar, out.len);
        const index = from / bar;
        const budget = (index + 1) * ceiling / bars - index * ceiling / bars;
        const wanted = 1 + (end - from - 1) * weight * opts.density / 10000;
        var left = @min(budget, wanted);
        // Reserve space for chord changes and drum backbeats. With a
        // sparse setting sample the landmarks across the whole measure.
        var anchors: usize = 0;
        for (from..end) |i| anchors += @intFromBool(self.anchorAt(opts.role, i, i - from, beat));
        for (from..end) |i| {
            const space = end - i;
            const pos = i - from;
            const anchor = self.anchorAt(opts.role, i, pos, beat);
            const hit = if (left == 0) false else if (left == space) true else if (anchor)
                i == 0 or left >= anchors or random.uintLessThan(usize, anchors) < left
            else if (left <= anchors) false else blk: {
                var chance = self.bias(opts, i, pos, beat, history);
                // A two-measure figure can recur over different chords.
                if (index >= 2) {
                    const motif: i32 = if (out[i - bar * 2]) 180 else -65;
                    chance = @max(8, chance + @divTrunc(motif * (100 - @as(i32, opts.variation)), 100));
                }
                break :blk random.uintLessThan(usize, (space - anchors) * 100) < (left - anchors) * @as(usize, @intCast(chance));
            };
            out[i] = hit;
            anchors -= @intFromBool(anchor);
            left -= @intFromBool(hit);
            history = history << 1 | @intFromBool(hit);
        }
    }
}

fn bit(pc: u4) u12 {
    return @as(u12, 1) << pc;
}

/// Nearest pitch in a playable register, with an optional pitch to avoid.
fn nearest(mask: u12, target: i32, low: i32, high: i32, avoid: ?u7) u7 {
    var best: i32 = low;
    var cost: u32 = std.math.maxInt(u32);
    var key = low;
    while (key <= high) : (key += 1) {
        if (mask & bit(@intCast(@mod(key, 12))) == 0) continue;
        const distance = @abs(key - target) + @as(u32, if (avoid != null and key == avoid.?) 6 else 0);
        if (distance < cost) {
            best = key;
            cost = distance;
        }
    }
    return @intCast(best);
}

const Player = struct {
    random: std.Random,
    previous: i32,
    motion: i32 = 0,
    anchor: i32,

    fn single(player: *Player, self: *const Model, opts: Options, i: usize, pos: usize, beat: usize) u7 {
        const p = self.pulses[i];
        const chord = p.chord;
        const strong = pos % beat == 0;
        if (opts.role == .drums) {
            if (pos == 0) return 36;
            if (strong and (pos / beat) % 2 == 1) return 38;
            if (strong or (p.hit() and player.random.boolean())) return 36;
            return if (pos % beat == beat / 2 and player.random.uintLessThan(u8, 100) < opts.variation / 2) 46 else 42;
        }
        var delta = self.motion.sample(player.motion, player.random);
        if (delta == 0 or player.random.uintLessThan(u8, 100) < opts.variation / 2) {
            delta = player.random.intRangeAtMost(i32, 1, 5) * @as(i32, if (player.random.boolean()) 1 else -1);
        } else if (answering(opts)) delta = -delta;
        if (@abs(player.previous + delta - player.anchor) > 9) delta = -delta;
        const key: u7 = if (opts.role == .bass)
            if (strong or (i != 0 and !chord.same(self.pulses[i - 1].chord)))
                nearest(bit(chord.lowest()), player.anchor, 29, 52, null)
            else
                nearest(chord.mask(), player.previous + delta, 30, 53, null)
        else blk: {
            const notes = if (strong or player.random.uintLessThan(u8, 100) >= opts.variation / 2) chord.mask() else self.key.mask();
            break :blk nearest(notes, player.previous + delta, 55, 89, p.top);
        };
        player.motion = @as(i32, key) - player.previous;
        player.previous = key;
        return key;
    }

    fn voicing(player: *Player, chord: theory.Chord, keys: *[3]u7, wide: bool) void {
        // Retain the root and guide tones when a seventh or extension
        // needs more voices than the instrument has. The bass takes slash notes.
        var mask = bit(chord.root);
        for (chord.tones()) |tone| if (tone[1] == 2 or tone[1] == 6) {
            mask |= bit(theory.Chord.up(chord.root, tone[0]));
        };
        for (chord.tones()) |tone| {
            if (@popCount(mask) >= 3) break;
            mask |= bit(theory.Chord.up(chord.root, tone[0]));
        }
        keys[1] = nearest(mask, player.previous, 56, 74, null);
        keys[0] = nearest(mask, keys[1] - 1, @as(i32, keys[1]) - 12, keys[1] - 1, null);
        keys[2] = nearest(mask, keys[1] + 1, keys[1] + 1, @as(i32, keys[1]) + 12, null);
        player.previous = keys[1];
        if (wide) {
            const drop = keys[1] - 12;
            keys[1] = keys[0];
            keys[0] = drop;
        }
    }
};

pub fn write(self: *const Model, clip: *Clip, opts: Options) !void {
    if (clip.count != 0) return error.Occupied;
    if (opts.density > 100 or opts.variation > 100 or opts.feel > 100) return error.InvalidPlayer;
    const seed = std.hash.int(@as(u64, opts.part)) ^ (@as(u64, opts.seed) << 2 | @backingInt(opts.role));
    var gen = std.Random.DefaultPrng.init(seed);
    const random = gen.random();
    const anchor = switch (opts.role) {
        .bass => random.intRangeAtMost(i32, 36, 44),
        .chords => random.intRangeAtMost(i32, 57, 73),
        .melody => random.intRangeAtMost(i32, 64, 81),
        .drums => 0,
    };
    var player = Player{ .random = random, .previous = anchor, .anchor = anchor };
    clip.steps = @intCast(self.pulses.len);
    clip.meter = self.meter;
    clip.sequencer = false;
    const meter_ = theory.write.meters[self.meter];
    const bar = meter_.bar() / tick;
    const beat = meter_.pulse() / tick;
    var attacks: [Clip.max_steps]bool = undefined;
    self.plan(opts, random, attacks[0..clip.steps]);
    var previous: usize = 0;
    for (self.pulses, 0..) |p, i| {
        if (!attacks[i]) continue;
        const pos = i % bar;
        const phase_ = self.phase[pos];
        const touch = if (p.hit()) p.touch else if (phase_.count != 0) phase_ else self.all;
        const drift = @divTrunc(touch.drift, signed(touch.count));
        const jitter = random.intRangeAtMost(i32, -12, 12);
        const change = pos == 0 or !p.chord.same(self.pulses[i - 1].chord);
        const offset = std.math.clamp(@divTrunc((drift + jitter) * opts.feel, 100), if (change) @as(i32, 0) else -tick / 3, tick / 3);
        const start: u32 = @intCast(signed(i * tick) + offset);
        for (clip.played[previous..clip.count]) |*n| n.length = @min(n.length, start - n.start);
        previous = clip.count;
        const duration: u32 = @intCast(touch.duration / touch.count);
        const long = switch (opts.role) {
            .chords => std.math.clamp(duration + tick, tick, beat * tick * 2),
            .bass => std.math.clamp(duration, tick / 2, beat * tick),
            .melody => std.math.clamp(duration, tick / 3, beat * tick),
            .drums => tick / 3,
        };
        var end = @min(start + long, @as(u32, @intCast(clip.length())));
        var j = i + 1;
        while (j < self.pulses.len and j * tick < end) : (j += 1) {
            if (!self.pulses[j].chord.same(p.chord)) {
                end = @intCast(j * tick);
                break;
            }
        }
        var keys: [3]u7 = undefined;
        if (opts.role == .chords) player.voicing(p.chord, &keys, answering(opts)) else keys[0] = player.single(self, opts, i, pos, beat);
        const n: usize = if (opts.role == .chords) 3 else 1;
        const accent: i32 = if (pos == 0) 7 else if (pos % beat == 0) 2 else -5;
        for (keys[0..n], 0..) |pitch, k| {
            const intensity = touch.average() + accent + random.intRangeAtMost(i32, -8, 6);
            if (!clip.add(.{
                .start = start,
                .length = end - start,
                .pitch = pitch,
                .velocity = @intCast(std.math.clamp(intensity, 1, 127)),
                .lane = @backingInt(opts.role),
                .voice = @intCast(k),
            })) return error.TooManyNotes;
        }
    }
}

const testing = std.testing;
const defaults = Options{ .role = .melody, .part = 0, .seed = 87, .density = 63, .variation = 46, .feel = 75 };

test "local comp learns played chords, ratchets, condition and favorite pads without mutating the performance" {
    const c = try testing.allocator.create(Clip);
    defer testing.allocator.destroy(c);
    c.* = .{ .sequencer = false };
    try testing.expectError(error.NoMidi, learn(testing.allocator, c));
    c.favorites.sequence = true;
    for ([_]u7{ 60, 64, 67 }) |pitch| try testing.expect(c.favorites.pads[0].add(pitch, 90));
    try testing.expect(c.add(.{ .start = 18, .length = 960, .pitch = 36, .velocity = 127, .lane = 3, .repeats = 2 }));
    try testing.expect(c.add(.{ .start = tick, .length = 120, .pitch = 49, .velocity = 60, .lane = 1, .chance = 0 }));
    try testing.expect(c.add(.{ .start = 16 * tick, .length = 120, .pitch = 40, .velocity = 78, .lane = 0 }));
    var model = try learn(testing.allocator, c);
    defer model.deinit(testing.allocator);
    try testing.expectEqual(6, model.stats().notes);
    try testing.expectEqual(2, model.stats().onsets);
    try testing.expectEqual(0, model.stats().tonic);
    try testing.expect(!model.stats().minor);
    try testing.expectEqual(90, model.all.average());
    try testing.expectEqual(3, c.count);
}

test "local comp follows transposed song changes, all parts are reproducible, ordered and inside a long loop" {
    const c = try testing.allocator.create(Clip);
    defer testing.allocator.destroy(c);
    c.* = .{ .sequencer = false, .steps = Clip.max_steps, .meter = 2 };
    try testing.expect(c.add(.{ .start = 5, .length = 300, .pitch = 43, .velocity = 99, .lane = 3 }));
    c.settings.root = 2;
    c.settings.scale = 0;
    c.scene_chords.long = 8 * tick;
    c.scene_chords.count = 2;
    c.scene_chords.steps[1] = .{ .at = 4 * tick, .chord = .{ .root = 7 } };
    var model = try learn(testing.allocator, c);
    defer model.deinit(testing.allocator);
    try testing.expectEqual(2, model.stats().tonic);
    const a = try testing.allocator.create(Clip);
    defer testing.allocator.destroy(a);
    const b = try testing.allocator.create(Clip);
    defer testing.allocator.destroy(b);
    a.* = .{};
    b.* = .{};
    for (std.enums.values(Role)) |role| {
        var opts = defaults;
        opts.role = role;
        opts.part = std.math.maxInt(usize);
        opts.density = 100;
        opts.feel = 0;
        opts.variation = 0;
        a.count = 0;
        b.count = 0;
        try model.write(a, opts);
        try model.write(b, opts);
        try testing.expectEqualDeep(a.notes(), b.notes());
        try testing.expect(!a.sequencer and a.count > 0 and a.count <= Clip.max_played);
        try testing.expect(a.notes()[a.count - 1].start >= (Clip.max_steps - 8) * tick);
        var last: u32 = 0;
        for (a.notes()) |note| {
            try testing.expect(note.start >= last and note.velocity > 0 and note.length > 0 and note.start + note.length <= c.length());
            try testing.expectEqual(0, note.start % tick);
            try testing.expectEqual(@backingInt(role), note.lane);
            if (role != .drums) {
                const mask = c.atTick(note.start).chord;
                try testing.expect(mask & bit(@intCast(note.pitch % 12)) != 0);
            }
            last = note.start;
        }
        try testing.expectError(error.Occupied, model.write(a, opts));
    }
}

test "local comp learns an enabled sequencer and varies individual parts" {
    const c = try testing.allocator.create(Clip);
    defer testing.allocator.destroy(c);
    c.* = Clip.styled(.acid, 327);
    var model = try learn(testing.allocator, c);
    defer model.deinit(testing.allocator);
    try testing.expect(model.stats().notes > 0);
    c.silent = 15;
    try testing.expectError(error.NoMidi, learn(testing.allocator, c));
    c.count = 0;
    try model.write(c, defaults);
    const a = try testing.allocator.dupe(Clip.Played, c.notes());
    defer testing.allocator.free(a);
    var opts = defaults;
    opts.part += 1;
    c.count = 0;
    try model.write(c, opts);
    for (a, c.notes()) |x, y| if (!std.meta.eql(x, y)) return;
    return error.SamePart;
}

test "local comp learns changing contours, rhythmic context and the musician's timing and dynamics" {
    const c = try testing.allocator.create(Clip);
    defer testing.allocator.destroy(c);
    c.* = .{ .sequencer = false, .steps = 32 };
    for (0..16) |i| {
        const pitch: u7 = if (i % 2 == 0) 62 else 65;
        try testing.expect(c.add(.{ .start = @intCast(i * 2 * tick + 48), .length = tick, .velocity = 94, .pitch = pitch, .lane = 0 }));
    }
    var model = try learn(testing.allocator, c);
    defer model.deinit(testing.allocator);
    try testing.expect(model.rhythm.predict(0b1010) > 80);
    try testing.expect(model.rhythm.predict(0b0101) < 20);
    var dice = std.Random.DefaultPrng.init(58);
    try testing.expectEqual(-3, model.motion.sample(3, dice.random()));
    try testing.expectEqual(3, model.motion.sample(-3, dice.random()));
    var opts = defaults;
    opts.feel = 100;
    opts.density = 0;
    c.count = 0;
    try model.write(c, opts);
    try testing.expectEqual(2, c.count);
    for (c.notes()) |note| {
        try testing.expect(note.start % tick >= 36 and note.start % tick <= 60);
        try testing.expect(note.velocity >= 81 and note.velocity <= 107);
    }
    c.count = 0;
    opts.density = 100;
    try model.write(c, opts);
    try testing.expect(c.count > 2);
}

test "local comp covers a final partial bar with all meters and density extremes" {
    const c = try testing.allocator.create(Clip);
    defer testing.allocator.destroy(c);
    c.* = .{ .sequencer = false };
    for (theory.write.meters, 0..) |meter_, i| {
        const size = meter_.bar() / tick;
        for ([_]usize{ 1, size - 1, size + 1, Clip.max_steps - 1 }) |steps| {
            c.count = 0;
            c.steps = @intCast(steps);
            c.meter = @intCast(i);
            try testing.expect(c.add(.{ .start = 0, .length = tick, .pitch = 42, .velocity = 101, .lane = 3 }));
            var model = try learn(testing.allocator, c);
            defer model.deinit(testing.allocator);
            for (std.enums.values(Role)) |role| for ([_]u8{ 0, 100 }) |amount| {
                var opts = defaults;
                opts.density = amount;
                opts.variation = amount;
                opts.part = steps;
                opts.role = role;
                c.count = 0;
                try model.write(c, opts);
                const last = (steps - 1) / size * size * tick;
                try testing.expect(c.notes()[c.count - 1].start >= last);
                var end: u32 = 0;
                for (c.notes()) |note| {
                    if (note.voice == 0) try testing.expect(note.start >= end);
                    end = note.start + note.length;
                    try testing.expect(note.start < end and end <= c.length());
                }
            };
        }
    }
}
