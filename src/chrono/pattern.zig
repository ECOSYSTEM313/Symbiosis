//! Main-thread edits and a bounded, immutable playback view. Each step may
//! follow the generator or carry an explicit chord, drum group, note or rest.
const std = @import("std");
const music = @import("chrono");
const Settings = music.Settings;
const rhythm = @import("rhythm.zig");
pub const Rhythm = rhythm.Mode;
const Pattern = @This();
const Generator = @import("generator.zig");
const Flavor = @import("flavor.zig");
const Kit = @import("kit.zig");
const Nuance = @import("nuance.zig");
const Motion = @import("motion.zig");
/// The lane the drum kit plays.
pub const kit_lane = 3;
pub const capacity = 16;
pub const max_voices = capacity * 8;
pub const Role = enum(u2) { melody, bass, chords, drums };
pub const Link = enum(u3) { free, sync, gaps, follow, third, contrary };
pub const Track = packed struct(u32) {
    channel: u4,
    role: Role,
    density: u7 = 0, // Saved files only. See Settings.levels.
    source: u4 = 0,
    link: Link = .free,
    octave: i3 = 0,
    reserved: u9 = 0,

    pub fn kind(self: Track) usize {
        return @backingInt(self.role);
    }
};
const defaults = blk: {
    var tracks: [capacity]Track = undefined;
    for (&tracks, 0..) |*track, i| {
        const role: u2 = @truncate(i);
        track.* = .{ .channel = @intCast(i), .role = @fromBackingInt(role), .source = if (i == 0) 1 else 0 };
    }
    break :blk tracks;
};
pub const names = [4][]const u8{ "Melody", "Bass", "Chords", "Drums" };
pub const Target = struct { lane: usize, step: u8, clock: ?u8 = null, index: ?i64 = null };
pub const Property = enum { toggle, lock, reset, pitch, velocity, gate, chance, repeats };
pub const Variation = enum { pitch, rhythm, velocity, walk };

/// Gates up to 100 are a percentage of each hit. Above that, the last hit
/// holds for 2 to 16 whole steps, or ties into the lane's next hit.
pub const tie = 116;
pub const max_hold = tie - 100;

/// Serialized as one legacy word plus an optional extension. A manual zero is an
/// explicit rest. A lock freezes the entire group, including its velocities.
pub const Cell = packed struct(u128) {
    pitches: u49 = 0,
    velocities: u49 = 0,
    count: u3 = 0,
    manual: bool = false,
    locked: bool = false,
    gate: u7 = 75,
    chance: u7 = 100,
    repeats: u2 = 0, // extra attacks
    varied: bool = false, // written by Vary, so a new seed may replace it
    fill: bool = false, // only plays while Fill is held

    reserved: u7 = 0,

    // The first three voices and flags keep their original bit positions on disk.
    pub fn legacy(c: Cell) u64 {
        const bits: u128 = @bitCast(c);
        return @as(u21, @truncate(c.pitches)) | (@as(u64, @as(u21, @truncate(c.velocities))) << 21) | (@as(u64, @min(3, c.count)) << 42) | (@as(u64, @truncate(bits >> 101)) << 44);
    }
    pub fn fromLegacy(word: u64) Cell {
        return @bitCast(@as(u128, @as(u21, @truncate(word))) | (@as(u128, @as(u21, @truncate(word >> 21))) << 49) | (@as(u128, @as(u2, @truncate(word >> 42))) << 98) | (@as(u128, word >> 44) << 101));
    }
    pub fn upper(c: Cell) u64 {
        return (c.pitches >> 21) | (@as(u64, c.velocities >> 21) << 28) | (@as(u64, c.count) << 56);
    }
    pub fn extend(c: *Cell, word: u64, lane: usize) bool {
        if (word >> 59 != 0) return false;
        const count: u3 = @truncate(word >> 56);
        if ((count != 0 and count <= 3) or c.count != @min(3, count)) return false;
        c.count = count;
        c.pitches |= @as(u49, @as(u28, @truncate(word))) << 21;
        c.velocities |= @as(u49, @as(u28, @truncate(word >> 28))) << 21;
        return c.velocity(3) > 0 and c.valid(lane);
    }
    pub fn valid(c: Cell, lane: usize) bool {
        if (c.reserved != 0) return false;
        if (c.gate == 0 or c.gate > tie or c.chance > 100) return false;
        // A silent cell can retain voices for a later toggle. Validate those
        // too, so restoring a rest cannot exceed the playback voice budget.
        var voices: u8 = 0;
        for (0..7) |i| {
            if (c.velocity(i) == 0) {
                if (c.pitch(i) != 0) return false;
                continue;
            }
            if (voices != i) return false;
            for (0..i) |j| if (c.pitch(i) == c.pitch(j)) return false;
            voices += 1;
        }
        if (!c.manual and (c.locked or c.varied or c.fill or voices != 0)) return false;
        if (lane < 2 and voices > 1) return false;
        return c.count == 0 or c.count == voices;
    }

    fn offset(i: usize) u6 {
        return @intCast(i * 7);
    }
    pub fn pitch(c: Cell, i: usize) u7 {
        return @truncate(c.pitches >> offset(i));
    }
    pub fn velocity(c: Cell, i: usize) u7 {
        return @truncate(c.velocities >> offset(i));
    }
    pub fn put(c: *Cell, i: usize, p: u7, v: u7) void {
        const shift = offset(i);
        const mask = ~(@as(u49, 127) << shift);
        c.pitches = (c.pitches & mask) | (@as(u49, p) << shift);
        c.velocities = (c.velocities & mask) | (@as(u49, v) << shift);
    }
    pub fn add(c: *Cell, p: u7, v: u7) void {
        c.put(c.count, p, v);
        c.count += 1;
    }
    /// Set by hand, so neither a new seed nor Vary may clear it.
    pub fn edited(c: Cell) bool {
        return c.manual and !c.varied;
    }
    fn has(c: Cell, p: u7) bool {
        for (0..c.count) |i| if (c.pitch(i) == p) return true;
        return false;
    }
};

pub const Lane = packed struct(u32) {
    length: u7 = 0,
    rotate: u6 = 0,
    mute: bool = false,
    solo: bool = false,
    advance: bool = false,
    rhythm_mode: Rhythm = .classic,
    hold: u5 = 0, // Generated steps use gate 100 + hold. Zero keeps 75%.
    reserved: u9 = 0,
    pub fn steps(l: Lane, s: Settings) u8 {
        return if (l.length == 0) s.steps() else @min(l.length, s.steps());
    }
};

/// The original drum mix remains in Settings for host automation.
pub const ExtraKit = struct {
    kit: Kit = .{},
    mix: @FieldType(Settings, "drum") = (Settings{}).drum,
};

/// A local generator key uses the same tonic and scale catalogue as the clip.
pub const Key = struct {
    tonic: u4,
    scale: u6,

    pub fn valid(k: Key) bool {
        return k.tonic < music.roots.len and k.scale < music.scales.len;
    }
};

score: @import("score.zig") = .{},
generator: Generator = .{},
/// Melody and Bass follow the clip and any live harmony unless pinned here.
keys: [2]?Key = @splat(null),
harmony: music.Harmony = .{},
flavor: Flavor = .{},
kit: Kit = .{},
extra_kits: [capacity - 4]ExtraKit = @splat(.{}),
count: u8 = 4,
tracks: [capacity]Track = defaults,
lanes: [capacity]Lane = @splat(.{}),
cells: [capacity][64]Cell = @splat(@splat(.{})),
nuance: [capacity]Nuance = @splat(.{}),
motion: [capacity]Motion = @splat(.{}),
variation_seed: u16 = 0,

pub fn keyFor(self: *const Pattern, lane: usize) ?Key {
    return if (lane < self.keys.len) self.keys[lane] else null;
}

pub fn settingsFor(self: *const Pattern, s: Settings, lane: usize) Settings {
    const key = self.keyFor(lane) orelse return s;
    var local = s;
    local.root = key.tonic;
    local.scale = key.scale;
    local.key = null;
    local.chord = 0;
    return local;
}

pub fn density(s: Settings, lane: usize) u7 {
    return switch (lane) {
        0 => s.melody,
        1 => s.bass,
        2 => s.chords,
        3 => s.drums,
        else => s.levels[lane - 4],
    };
}

pub fn add(self: *Pattern) bool {
    if (self.count >= capacity) return false;
    const i = self.count;
    var used: u16 = 0;
    for (self.tracks[0..i]) |track| used |= @as(u16, 1) << track.channel;
    self.tracks[i] = defaults[i];
    self.tracks[i].channel = @intCast(@ctz(~used));
    self.count += 1;
    return true;
}

pub fn remove(self: *Pattern, index: usize) void {
    if (index < 4 or index >= self.count) return;
    self.count -= 1;
    for (index..self.count) |i| {
        self.generator.lanes[i] = self.generator.lanes[i + 1];
        self.tracks[i] = self.tracks[i + 1];
        self.lanes[i] = self.lanes[i + 1];
        self.cells[i] = self.cells[i + 1];
        self.nuance[i] = self.nuance[i + 1];
        self.motion[i] = self.motion[i + 1];
        self.extra_kits[i - 4] = self.extra_kits[i - 3];
    }
    self.generator.lanes[self.count] = .{};
    self.tracks[self.count] = defaults[self.count];
    self.lanes[self.count] = .{};
    self.cells[self.count] = @splat(.{});
    self.nuance[self.count] = .{};
    self.motion[self.count] = .{};
    self.extra_kits[self.count - 4] = .{};
    for (self.tracks[0..self.count], 0..) |*track, i| {
        if (track.source == index) {
            track.link = .free;
            track.source = if (i == 0) 1 else 0;
        } else if (track.source > index) track.source -= 1;
    }
}

/// A flavor plays another take of itself. Without one, give every unlinked
/// part a different rhythm for this seed. Drums keep their beat there, so
/// only their generator can change.
pub fn reseed(self: *Pattern, s: Settings, seed: u16) void {
    self.settle();
    if (self.flavor.id != .free) {
        self.flavor.reharmonize(s, seed, &self.harmony);
        return;
    }
    for (self.lanes[0..self.count], 0..) |*lane, l| {
        const r = music.random(seed, @intCast(1200 + l));
        const drums = self.tracks[l].role == .drums;
        lane.rhythm_mode = if (drums and r & 1 == 0) .classic else @fromBackingInt(@as(u2, @truncate(r >> 1)));
        const len = lane.steps(s);
        lane.rotate = if (lane.rhythm_mode == .classic and !drums and len > 1) @intCast(1 + (r >> 8) % (len - 1)) else 0;
    }
}

/// Whether the kit writes this lane. Scores, library choices and links to
/// another lane come first.
pub fn drumming(self: *const Pattern, lane: usize) bool {
    return lane < self.count and self.tracks[lane].role == .drums and self.kitAt(lane).active() and self.tracks[lane].link == .free and !self.score.owns(lane) and !Generator.enabled(self, lane);
}
pub fn kitAt(self: *const Pattern, lane: usize) *const Kit {
    return if (lane == kit_lane) &self.kit else &self.extra_kits[lane - 4].kit;
}
pub fn editKit(self: *Pattern, lane: usize) *Kit {
    return if (lane == kit_lane) &self.kit else &self.extra_kits[lane - 4].kit;
}
pub fn drumKey(self: *const Pattern, lane: usize, voice: usize) u7 {
    if (self.drumming(lane)) return self.kitAt(lane).voices[voice].key;
    return switch (voice) {
        1 => 38,
        3 => 42,
        4 => 46,
        else => unreachable,
    };
}
pub fn isHat(self: *const Pattern, lane: usize, pitch: u7) bool {
    return pitch == self.drumKey(lane, 3) or pitch == self.drumKey(lane, 4);
}
pub fn allowsDrum(self: *const Pattern, lane: usize, voice: usize) bool {
    return if (self.drumming(lane)) self.kitAt(lane).audible(voice) else lane == kit_lane;
}

pub fn kitPlace(self: *const Pattern, settings: Settings, index: usize) Kit.Place {
    var s = settings;
    if (index >= 4 and !s.performance.local_mix) s.drum = self.extra_kits[index - 4].mix;
    // Without a style a break still keeps the hats and percussion.
    const part = Flavor{ .id = if (self.flavor.id == .free) .techno else self.flavor.id, .part = self.flavor.part };
    const lane = self.lanes[index];
    return .{ .s = s, .density = part.level(.drums, density(s, index)), .len = lane.steps(s), .rotate = lane.rotate, .alternate = self.flavor.alts[3], .sparse = self.flavor.part == .strip };
}

pub fn route(self: *Pattern, index: usize, channel: u4) void {
    // Swap occupied channels to keep releases and exports unambiguous.
    for (self.tracks[0..self.count]) |*track| {
        if (track.channel == channel) {
            track.channel = self.tracks[index].channel;
            break;
        }
    }
    self.tracks[index].channel = channel;
}

pub fn canLink(self: *const Pattern, lane: usize, source: usize) bool {
    var i = source;
    for (0..self.count) |_| {
        if (i >= self.count or i == lane) return false;
        if (self.tracks[i].link == .free) return true;
        i = self.tracks[i].source;
    }
    return false;
}

pub fn audible(self: *const Pattern, lane: usize) bool {
    if (lane >= self.count or self.lanes[lane].mute) return false;
    for (self.lanes[0..self.count]) |l| if (l.solo) return self.lanes[lane].solo;
    return true;
}

pub fn at(self: *const Pattern, s: Settings, lane: usize, index: i64) Target {
    return .{ .index = index, .lane = lane, .step = @intCast(@mod(index, self.lanes[lane].steps(s))), .clock = @intCast(@mod(index, s.steps())) };
}

/// The steps a lane hits, if something other than its style decides.
fn onsets(self: *const Pattern, s: Settings, l: usize, len: u8, level: u7) ?u64 {
    const e = self.motion[l].euclid;
    if (e.on) return if (level == 0) 0 else e.mask(len, s.performance.pulses);
    const mode = self.lanes[l].rhythm_mode;
    return if (mode == .classic) null else rhythm.mask(mode, s.seed, l, len, level);
}

pub fn generated(self: *const Pattern, settings: Settings, t: Target, force: bool) Cell {
    const lane = self.lanes[t.lane];
    const len = lane.steps(settings);
    const index = @mod(@as(i64, t.step) - lane.rotate, len);
    var s = self.settingsFor(settings, t.lane);
    s.bypass = false;
    var options = music.Options{ .advance_on_hit = lane.advance, .harmony = self.harmony, .clock = t.clock orelse t.step };
    const track = self.tracks[t.lane];
    const level = self.flavor.level(track.role, density(s, t.lane));
    if (self.flavor.id != .free or self.flavor.alts[track.kind()] != 0) {
        var place = Flavor.Place{ .lane = t.lane, .role = track.role, .index = @intCast(index), .clock = if (self.harmony.shared) options.clock else @intCast(index), .len = len, .harmony = self.harmony, .density = density(s, t.lane), .force = force };
        if (self.onsets(s, t.lane, len, level)) |mask| {
            if (!force and mask & rhythm.bit(@intCast(index)) == 0) return .{};
            place.force = true;
        }
        var flavor = self.flavor;
        if (flavor.id == .free and track.role == .drums) flavor.id = .techno;
        var c = flavor.cell(s, place);
        if (lane.hold != 0) c.gate = 100 + @as(u7, lane.hold);
        return c;
    }
    if (t.lane >= 4) s.seed ^= @truncate(music.random(99, @intCast(t.lane)));
    const hits = self.onsets(s, t.lane, len, level);
    if (hits) |mask| {
        const current = rhythm.bit(@intCast(index));
        if (!force and mask & current == 0) return .{};
        options.pulse_index = @popCount(mask & (current - 1));
    }
    // Only synthesize the requested lane. Alternate masks already chose
    // the onset, so ask the generator for a full note group at that step.
    const strength = if (force or hits != null) 100 else level;
    s.melody = if (track.kind() == 0) strength else 0;
    s.bass = if (track.kind() == 1) strength else 0;
    s.chords = if (track.kind() == 2) strength else 0;
    s.drums = if (track.kind() == 3) strength else 0;
    const data = music.generateWith(s, index, len, options);
    var c = Cell{};
    for (data.slice()) |n| {
        if (n.channel == track.kind()) c.add(n.pitch, n.velocity);
    }
    if (lane.hold != 0) c.gate = 100 + @as(u7, lane.hold);
    return c;
}

// Resolve one dependency path at the same absolute step. No mutable
// playback history is needed after a seek, loop or polymeter wrap.
pub fn cell(self: *const Pattern, s: Settings, t: Target) Cell {
    const stored = self.cells[t.lane][t.step];
    if (stored.manual) return stored;
    if (self.score.owns(t.lane)) return self.score.window(s, t.lane, t.index orelse t.step, self.tracks[t.lane].octave).cell();
    if (Generator.enabled(self, t.lane)) {
        var batch: Generator.Window = .{};
        Generator.window(self, s, t.lane, t.index orelse t.step, &batch);
        return batch.cell();
    }
    const track = self.tracks[t.lane];
    if (self.drumming(t.lane)) {
        // A summary for the grid and for linked lanes. Playback uses `attacks`.
        var all: [Kit.count]Kit.Hit = undefined;
        var c = Cell{ .gate = 50 };
        for (self.kitAt(t.lane).hits(self.kitPlace(s, t.lane), t.index orelse t.step, &all)) |h| {
            if (c.count == 3) break;
            c.add(h.key, h.velocity);
        }
        return c;
    }
    var c: Cell = undefined;
    if (track.link == .free) {
        c = self.generated(s, t, false);
    } else {
        // Extra hits belong to the lane that asked for them.
        var plain = s;
        plain.performance.pulses = 0;
        const src = self.cell(plain, self.at(s, track.source, t.index orelse t.step));
        const source_hit = self.passes(s, track.source, t.index orelse t.step, src);
        if (track.link == .gaps) {
            if (src.count > 0 and source_hit) return .{};
            c = self.generated(s, t, false);
        } else {
            if (!source_hit or src.count == 0 or density(s, t.lane) == 0) return .{};
            c = self.generated(s, t, true);
            if (self.lanes[t.lane].hold == 0) c.gate = src.gate;
            c.repeats = src.repeats;
            if (track.link != .sync) harmonize(&c, self.settingsFor(s, t.lane), track, src);
        }
    }
    self.finish(&c, s, t.lane);
    return c;
}

/// The notes a step has, or would have if it played. A pitch loop reads
/// them from steps that may rest.
pub fn sung(self: *const Pattern, s: Settings, lane: usize, index: i64) Cell {
    const t = self.at(s, lane, index);
    const c = self.cell(s, t);
    const track = self.tracks[lane];
    if (c.count > 0 or track.link != .free or self.score.owns(lane) or Generator.enabled(self, lane)) return c;
    var would = self.generated(s, t, true);
    self.finish(&would, s, lane);
    return would;
}

/// Apply the lane register and any chord input to a generated step, including
/// the one offered when a musician turns a rest into a note.
pub fn finish(self: *const Pattern, c: *Cell, s: Settings, lane: usize) void {
    const track = self.tracks[lane];
    transpose(c, track.octave);
    if (s.chord != 0 and self.keyFor(lane) == null) perform(c, s, track);
}

/// Fit generated notes to the chord held on the MIDI input. Chords play its
/// voices, an unlinked bass plays its lowest note and other parts move to
/// the nearest chord tone. Rhythm, accents and manual pads stay put.
fn perform(c: *Cell, s: Settings, track: Track) void {
    const held = music.PitchSet{ .bits = s.chord };
    const octave = 12 * @as(i16, track.octave);
    switch (track.role) {
        .drums => {},
        .chords => {
            const voicing = held.transpose(-@as(i32, s.tonic()));
            const n = @popCount(voicing.bits);
            var root: i16 = 48 + octave + s.tonic();
            while (root + @as(i16, @intCast(voicing.interval(c.count -| 1))) > 127) root -= 12;
            for (0..c.count) |i| {
                // Keep the root, third and highest extension of big chords.
                const degree: u8 = if (c.count == 3 and i == 2 and n > 3) n - 1 else @intCast(i);
                c.put(i, @intCast(root + @as(i16, @intCast(voicing.interval(degree)))), c.velocity(i));
            }
        },
        .melody, .bass => for (0..c.count) |i| {
            const old: i16 = if (track.role == .bass and track.link == .free) @max(0, 36 + octave) + s.tonic() else c.pitch(i);
            const pitch = for (0..12) |d| {
                const distance: i16 = @intCast(d);
                if (old >= distance and held.contains(@intCast(old - distance))) break old - distance;
                if (old + distance <= 127 and held.contains(@intCast(old + distance))) break old + distance;
            } else old;
            c.put(i, @intCast(pitch), c.velocity(i));
        },
    }
}

pub fn transpose(c: *Cell, octave: i3) void {
    if (octave == 0) return;
    var shift = 12 * @as(i16, octave);
    for (0..c.count) |i| {
        while (@as(i16, c.pitch(i)) + shift < 0) shift += 12;
        while (@as(i16, c.pitch(i)) + shift > 127) shift -= 12;
    }
    for (0..c.count) |i| c.put(i, @intCast(@as(i16, c.pitch(i)) + shift), c.velocity(i));
}

// Use the lowest source voice as the bass or cantus. Map it into the
// destination register, then follow, add a diatonic third or invert the
// scale motion. The inverted voice favors consonant vertical intervals.
fn harmonize(c: *Cell, s: Settings, track: Track, source: Cell) void {
    var low = source.pitch(0);
    for (1..source.count) |i| low = @min(low, source.pitch(i));
    const scale = music.sets[s.scale];
    const n: i16 = @popCount(scale.bits);
    const base: i16 = @as(i16, s.tonic()) + switch (track.role) {
        .bass => @as(i16, 36),
        .chords => 48,
        .melody => 60,
        .drums => return,
    };
    const relative = @as(i16, low) - s.tonic();
    var degree: i16 = 0;
    while (scale.interval(@intCast(degree + 1)) <= @mod(relative, 12)) degree += 1;
    if (track.link == .third) degree += 2;
    if (track.link == .contrary) {
        degree = n - degree;
        for ([_]i16{ 0, -1, 1, -2, 2 }) |shift| {
            const candidate = degree + shift;
            if (candidate < 0) continue;
            const pitch = base + @as(i16, @intCast(scale.interval(@intCast(candidate))));
            switch (@mod(pitch - low, 12)) {
                0, 3, 4, 5, 7, 8, 9 => {
                    degree = candidate;
                    break;
                },
                else => {},
            }
        }
    }
    for (0..c.count) |i| {
        const interval = scale.interval(@as(u8, @intCast(degree)) + @as(u8, @intCast(2 * i)));
        c.put(i, @intCast(@as(u16, @intCast(base)) + interval), c.velocity(i));
    }
}

fn adjust(v: u7, delta: i16, min: u7, max: u7) u7 {
    return @intCast(std.math.clamp(@as(i16, v) + delta, min, max));
}

// Percentages move by the requested amount, whole steps one at a time.
fn adjustGate(v: u7, delta: i16) u7 {
    if (v > 100 or (v == 100 and delta > 0)) return adjust(v, std.math.sign(delta), 100, tie);
    return adjust(v, delta, 1, 100);
}

/// A gesture on the piano roll. Whatever the generator played at the step
/// becomes the player's own, with this one thing changed.
pub const Note = union(enum) {
    add: struct { pitch: u7, velocity: u7, gate: u7 },
    remove: u7,
    gate: u7,
    velocity: u7,
    chance: u7,
    repeats: u2,
    move: struct { pitch: u7, to: Target, to_pitch: u7 },
};
/// Notes one step can hold in this lane.
pub fn polyphony(self: *const Pattern, lane: usize) u8 {
    return if (lane < 2 or self.tracks[lane].role == .melody or self.tracks[lane].role == .bass) 1 else if (self.tracks[lane].role == .chords) 7 else 3;
}
pub fn note(self: *Pattern, s: Settings, t: Target, op: Note) void {
    const dest = &self.cells[t.lane][t.step];
    if (dest.locked) return;
    var c = self.cell(s, t);
    if (c.count == 0) c = .{};
    c.manual = true;
    c.varied = false;
    switch (op) {
        .add => |n| {
            const voice = for (0..c.count) |i| {
                if (c.pitch(i) == n.pitch) break i;
            } else if (self.polyphony(t.lane) == 1) one: {
                c.pitches = 0;
                c.velocities = 0;
                c.count = 1;
                break :one 0;
            } else if (c.count < self.polyphony(t.lane)) more: {
                c.count += 1;
                break :more c.count - 1;
            } else nearest: {
                var best: usize = 0;
                for (0..c.count) |i| {
                    if (@abs(@as(i16, c.pitch(i)) - n.pitch) < @abs(@as(i16, c.pitch(best)) - n.pitch)) best = i;
                }
                break :nearest best;
            };
            c.put(voice, n.pitch, @max(1, n.velocity));
            c.gate = n.gate;
        },
        .remove => |pitch| {
            const voice = for (0..c.count) |i| {
                if (c.pitch(i) == pitch) break i;
            } else return;
            // The last note stays stored, so switching the step on finds it.
            if (c.count > 1) {
                for (voice..c.count - 1) |i| c.put(i, c.pitch(i + 1), c.velocity(i + 1));
                c.put(c.count - 1, 0, 0);
            }
            c.count -= 1;
        },
        .gate => |gate| {
            if (c.count == 0) return;
            c.gate = gate;
        },
        .velocity => |v| for (0..c.count) |i| c.put(i, c.pitch(i), @max(1, v)),
        .chance => |v| {
            c.chance = @min(100, v);
            c.fill = false;
        },
        .repeats => |v| c.repeats = v,
        .move => |m| {
            const voice = for (0..c.count) |i| {
                if (c.pitch(i) == m.pitch) break i;
            } else return;
            const to = &self.cells[m.to.lane][m.to.step];
            if (to.locked) return;
            const velocity = c.velocity(voice);
            self.note(s, t, .{ .remove = m.pitch });
            self.note(s, m.to, .{ .add = .{ .pitch = m.to_pitch, .velocity = velocity, .gate = c.gate } });
            to.chance = c.chance;
            to.repeats = c.repeats;
            return;
        },
    }
    dest.* = c;
}

pub fn edit(self: *Pattern, s: Settings, t: Target, prop: Property, delta: i16, voice: usize) void {
    const dest = &self.cells[t.lane][t.step];
    if (dest.locked and prop != .lock) return;
    if (prop == .reset) {
        dest.* = .{};
        return;
    }
    var c = self.cell(s, t);
    switch (prop) {
        .lock => c.locked = !c.locked,
        .toggle => {
            if (c.count > 0) c.count = 0 else if (c.velocities != 0) {
                while (c.count < 7 and c.velocity(c.count) > 0) c.count += 1;
            } else {
                var hit = self.generated(s, t, true);
                self.finish(&hit, s, t.lane);
                c.pitches = hit.pitches;
                c.velocities = hit.velocities;
                c.count = hit.count;
                if (!c.manual) c.gate = hit.gate;
            }
        },
        .pitch, .velocity => {
            if (c.count == 0) return;
            const i = @min(voice, c.count - 1);
            if (prop == .pitch) {
                const p = adjust(c.pitch(i), delta, 0, 127);
                if (c.has(p)) return;
                c.put(i, p, c.velocity(i));
            } else c.put(i, c.pitch(i), adjust(c.velocity(i), delta, 1, 127));
        },
        .gate => c.gate = adjustGate(c.gate, delta),
        // Past a hundred percent lies the step that waits for a fill.
        .chance => if (c.fill) {
            if (delta < 0) c.fill = false;
        } else if (c.chance == 100 and delta > 0) {
            c.fill = true;
        } else {
            c.chance = adjust(c.chance, delta, 0, 100);
        },
        .repeats => c.repeats = @intCast(adjust(c.repeats, delta, 0, 3)),
        .reset => unreachable,
    }
    c.manual = true;
    c.varied = false;
    dest.* = c;
}

/// Drop what Vary wrote, except for locked steps.
pub fn settle(self: *Pattern) void {
    for (&self.cells) |*lane| for (lane) |*c| {
        if (c.varied and !c.locked) c.* = .{};
    };
    self.kit.vary(0, 0);
    for (&self.extra_kits) |*extra| extra.kit.vary(0, 0);
}

/// Another take of this pattern, for Vary to borrow steps from.
const Take = struct { pattern: Pattern, settings: Settings };
fn take(self: *const Pattern, s: Settings, n: u32) Take {
    var other = Take{ .pattern = self.*, .settings = s };
    other.settings.seed = @truncate(music.random(s.seed ^ self.variation_seed, 40_000 + n));
    for (&other.pattern.cells) |*lane| lane.* = @splat(.{});
    return other;
}

/// Vary every free lane at once. Each press starts from the groove again,
/// then swaps some of its steps for the same steps of another take. Both
/// follow the same chords and accents, so the mix does too.
pub fn mutate(self: *Pattern, s: Settings, amount: u8) usize {
    self.settle();
    self.variation_seed +%= 1;
    var total: usize = 0;
    for (0..self.count) |lane| {
        if (self.drumming(lane)) {
            if (amount == 0 or !self.audible(lane)) continue;
            self.editKit(lane).vary(self.variation_seed, amount);
            total += 1;
            continue;
        }
        if (self.tracks[lane].link != .free or self.score.owns(lane) or Generator.enabled(self, lane) or !self.audible(lane)) continue;
        total += self.borrow(s, lane, amount);
    }
    return total;
}

fn borrow(self: *Pattern, s: Settings, lane: usize, amount: u8) usize {
    const len = self.lanes[lane].steps(s);
    for (0..8) |n| {
        const other = self.take(s, @intCast(n * 16 + lane));
        var steps: [64]u8 = undefined;
        var left: u32 = 0;
        for (0..len) |i| {
            const t = self.at(s, lane, @intCast(i));
            if (self.cells[lane][i].manual) continue;
            const a = self.cell(s, t);
            const b = other.pattern.cell(other.settings, t);
            if (a.count == b.count and a.pitches == b.pitches) continue;
            steps[left] = @intCast(i);
            left += 1;
        }
        if (left == 0) continue;
        const count_steps = @max(1, (left * amount + 50) / 100);
        for (0..count_steps) |i| {
            const choice = music.random(other.settings.seed, @intCast(41_000 + i)) % left;
            const step = steps[choice];
            left -= 1;
            steps[choice] = steps[left];
            const t = self.at(s, lane, step);
            var c = other.pattern.cell(other.settings, t);
            c.manual = true;
            c.varied = true;
            self.cells[lane][step] = c;
        }
        return count_steps;
    }
    return 0;
}

/// Choose exactly the rounded fraction of eligible cells, without replacement.
/// Restrict a page to unique underlying positions, even for short polymeters.
pub const Candidates = struct {
    targets: [64]Target = undefined,
    len: u8 = 0,

    pub fn affected(self: *const Candidates, amount: u8) u8 {
        return @intCast((@as(u16, self.len) * @min(amount, 100) + 50) / 100);
    }
};

pub fn candidates(self: *const Pattern, s: Settings, lane: usize, first: i64, end: i64, mode: Variation) Candidates {
    var list = Candidates{};
    if (mode == .walk and self.tracks[lane].kind() > 1) return list;
    var seen: [64]bool = @splat(false);
    var index = first;
    while (index < end) : (index += 1) {
        const t = self.at(s, lane, index);
        if (seen[t.step]) continue;
        seen[t.step] = true;
        const c = self.cell(s, t);
        if (c.locked or (mode == .walk and c.count > 1) or (mode != .rhythm and c.count == 0)) continue;
        list.targets[list.len] = t;
        list.len += 1;
    }
    return list;
}

pub fn vary(self: *Pattern, s: Settings, lane: usize, first: i64, end: i64, mode: Variation, amount: u8) u8 {
    var list = self.candidates(s, lane, first, end, mode);
    const count = list.affected(amount);
    var n = list.len;
    if (count == 0) return 0;
    self.variation_seed +%= 1;
    if (mode == .walk) {
        self.walk(s, &list, count);
        return count;
    }
    const local = self.settingsFor(s, lane);
    const key = music.sets[local.scale].transpose(local.tonic());
    for (0..count) |i| {
        const r = music.random(s.seed ^ self.variation_seed, @intCast(i + lane * 64));
        const choice = r % n;
        const t = list.targets[choice];
        n -= 1;
        list.targets[choice] = list.targets[n];
        if (mode == .rhythm) {
            const mine = self.cells[lane][t.step].edited();
            self.edit(s, t, .toggle, 0, 0);
            self.cells[lane][t.step].varied = !mine;
            continue;
        }
        var c = self.cell(s, t);
        for (0..c.count) |j| {
            const old = c.pitch(j);
            if (mode == .velocity) {
                const v = c.velocity(j);
                const diff: i16 = @intCast(6 + (r >> 10) % 18);
                const up = v <= 24 or (v < 104 and r & 256 != 0);
                c.put(j, old, adjust(v, if (up) diff else -diff, 1, 127));
            } else if (self.tracks[lane].role == .drums) {
                const family = related(old);
                for (0..family.len) |k| {
                    const p = family[((r >> 8) + k) % family.len];
                    if (!c.has(p)) {
                        c.put(j, p, c.velocity(j));
                        break;
                    }
                }
            } else {
                const dir: i16 = if (r & 256 == 0) 1 else -1;
                search: for ([_]i16{ dir, -dir }) |direction| {
                    for (1..25) |distance| {
                        const pitch = @as(i16, old) + direction * @as(i16, @intCast(distance));
                        if (pitch < 0 or pitch > 127) break;
                        const p: u7 = @intCast(pitch);
                        if (key.contains(p) and !c.has(p)) {
                            c.put(j, p, c.velocity(j));
                            break :search;
                        }
                    }
                }
            }
        }
        // A step edited by hand stays the player's own.
        c.varied = !c.edited();
        c.manual = true;
        self.cells[lane][t.step] = c;
    }
    return @intCast(count);
}

/// Drums that can stand in for each other without moving the beat.
fn related(pitch: u7) []const u7 {
    return switch (pitch) {
        35, 36 => &.{ 36, 41 },
        37...40 => &.{ 38, 39, 37 },
        42, 44, 46 => &.{ 42, 46, 44 },
        49, 51...53, 57, 59 => &.{ 51, 49, 53 },
        else => &.{ 45, 48, 41, 37 },
    };
}

/// Walk in time order over a seeded subset. Reflect at the octave limits
/// and choose a neighbouring degree if a step would keep its old pitch.
fn walk(self: *Pattern, s: Settings, list: *const Candidates, count: u8) void {
    const local = self.settingsFor(s, list.targets[0].lane);
    const scale = music.sets[local.scale];
    const limit: i16 = @popCount(scale.bits);
    var remaining = count;
    var degree = @divTrunc(limit, 2);
    for (list.targets[0..list.len], 0..) |t, i| {
        const r = music.random(s.seed ^ self.variation_seed, @intCast(768 + i + t.lane * 64));
        if (r % (list.len - i) >= remaining) continue;
        var c = self.cell(s, t);
        const base: u16 = @intCast((if (self.tracks[t.lane].role == .melody) @as(i16, 60) else 36) + local.tonic() + 12 * @as(i16, self.tracks[t.lane].octave));
        const direction: i16 = if (r & 256 == 0) 1 else -1;
        const distance: i16 = if (r & 0x600 == 0) 2 else 1;
        var next = degree + direction * distance;
        if (next < 0 or next > limit) next = degree - direction * distance;
        if (base + scale.interval(@intCast(next)) == c.pitch(0)) next += if (next == limit) @as(i16, -1) else 1;
        degree = next;
        c.put(0, @intCast(base + scale.interval(@intCast(degree))), c.velocity(0));
        c.varied = !c.edited();
        c.manual = true;
        self.cells[t.lane][t.step] = c;
        remaining -= 1;
        if (remaining == 0) break;
    }
}

/// A grace note leads into the hit after it and means nothing without one.
pub const Attack = struct { grace: bool = false, manual: bool = false, roll: bool = false, mirror_pitch: ?u7 = null, rank: ?u7 = null, tick: i64, end: i64, note: music.Note, lane: u8, drum: bool, independent: bool = false };
pub const Attacks = struct {
    // A swung step spans at most 360 ticks. Reserve three extra 32nd-note candidates.
    items: [max_voices * 24 + 3 * capacity]Attack = undefined,
    count: usize = 0,
    pub fn slice(self: *const Attacks) []const Attack {
        return self.items[0..self.count];
    }
    /// The attacks sharing the tick of item i. They start as one group.
    pub fn group(self: *const Attacks, i: usize) []const Attack {
        var n = i;
        while (n < self.count and self.items[n].tick == self.items[i].tick) n += 1;
        return self.items[i..n];
    }
    pub fn push(self: *Attacks, a: Attack) void {
        var i = self.count;
        while (i > 0 and self.items[i - 1].tick > a.tick) : (i -= 1) self.items[i] = self.items[i - 1];
        self.items[i] = a;
        self.count += 1;
    }
};

/// Sounding notes, shared by playback and export. A lane owns its channel
/// and its next hit always ends the previous one, so eight voices per lane
/// is the limit however long the notes are.
pub const Voices = struct {
    const Voice = struct { note: music.Note, drum: bool, start: i64, end: i64 };
    const never = std.math.maxInt(i64);
    items: [max_voices]Voice = undefined,
    count: usize = 0,
    due: i64 = never,

    pub fn add(self: *Voices, a: Attack) void {
        self.items[self.count] = .{ .note = a.note, .drum = a.drum, .start = a.tick, .end = a.end };
        self.count += 1;
        self.due = @min(self.due, a.end);
    }
    /// Only accepted notes, using the role at attack even if a channel is reassigned.
    pub fn pitches(self: *const Voices) u12 {
        var bits: u12 = 0;
        for (self.items[0..self.count]) |voice| {
            if (!voice.drum) bits |= @as(u12, 1) << @intCast(voice.note.pitch % 12);
        }
        return bits;
    }
    /// The earliest voice that has ended, oldest first at equal ticks.
    pub fn ended(self: *const Voices, position: f64) ?usize {
        if (self.count == 0 or @as(f64, @floatFromInt(self.due)) > position) return null;
        for (self.items[0..self.count], 0..) |v, i| if (v.end == self.due) return i;
        unreachable;
    }
    pub fn remove(self: *Voices, i: usize) void {
        self.count -= 1;
        std.mem.copyForwards(Voice, self.items[i..self.count], self.items[i + 1 .. self.count + 1]);
        self.due = never;
        for (self.items[0..self.count]) |v| self.due = @min(self.due, v.end);
    }
    /// End every sounding note on these channels no later than the given
    /// tick. A pattern with less swing can place its step just before a note
    /// the previous pattern already started. That one ends at once.
    pub fn cut(self: *Voices, mask: u16, tick: i64) void {
        for (self.items[0..self.count]) |*v| {
            if (mask >> v.note.channel & 1 != 0) self.end(v, tick);
        }
    }
    fn end(self: *Voices, v: *Voice, tick: i64) void {
        v.end = @min(v.end, @max(v.start, tick));
        self.due = @min(self.due, v.end);
    }
    pub fn cutGroup(self: *Voices, group: []const Attack) void {
        var mask: u16 = 0;
        for (group) |a| {
            if (!a.independent) {
                mask |= @as(u16, 1) << a.note.channel;
                continue;
            }
            // Simultaneous kit voices share one channel. Retriggering a hat
            // must not cut a kick that is still sounding.
            for (self.items[0..self.count]) |*v| {
                if (v.note.channel == a.note.channel and v.note.pitch == a.note.pitch) self.end(v, a.tick);
            }
        }
        if (group.len > 0) self.cut(mask, group[0].tick);
    }
    /// Stop, seek and bypass: everything is overdue, wherever time goes next.
    pub fn cutAll(self: *Voices) void {
        for (self.items[0..self.count]) |*v| v.end = std.math.minInt(i64);
        if (self.count > 0) self.due = std.math.minInt(i64);
    }
};

/// Channels of every lane that can currently sound.
pub fn channels(self: *const Pattern) u16 {
    var mask: u16 = 0;
    for (0..self.count) |l| {
        if (self.audible(l)) mask |= @as(u16, 1) << self.tracks[l].channel;
    }
    return mask;
}

/// Whole steps a hit occupies. A tie lasts one lane cycle at most, where
/// the same step comes around again.
pub fn span(self: *const Pattern, s: Settings, lane: usize, gate: u7) u8 {
    if (gate <= 100) return 1;
    return if (gate == tie) self.lanes[lane].steps(s) else gate - 99;
}

// Linked lanes use the source's actual probability decision, including
// the source's own polymeter cycle and lock status.
fn passes(self: *const Pattern, s: Settings, l: usize, index: i64, c: Cell) bool {
    // A fill is the moment when every maybe becomes a yes.
    if (c.fill and !s.performance.fill) return false;
    if (c.chance == 100 or s.performance.fill) return true;
    const cycle: u16 = @truncate(@as(u64, @bitCast(@divFloor(index, self.lanes[l].steps(s)))));
    const step = self.at(s, l, index).step;
    return music.random(cycle ^ (if (c.locked) @as(u16, 0) else s.seed), @intCast(l * 64 + step)) % 100 < c.chance;
}

/// One source of timing for playback and MIDI export. The index counts from
/// the pattern's start, which a chain places at an even base step.
pub fn attacks(self: *const Pattern, s: Settings, index: i64, base: i64, out: *Attacks) void {
    out.count = 0;
    for (0..self.count) |l| self.laneAttacks(s, l, index, base, out);
}
/// Adds what one lane plays. In a song every lane can come from another pattern.
pub fn laneAttacks(self: *const Pattern, s: Settings, l: usize, index: i64, base: i64, out: *Attacks) void {
    if (self.audible(l)) self.laneNotes(s, l, index, base, out);
}
/// The same for a lane that someone else decided to hear.
pub fn laneNotes(self: *const Pattern, s: Settings, l: usize, index: i64, base: i64, out: *Attacks) void {
    if (s.bypass) return;
    const start = s.tick(base + index);
    const width = s.tick(base + index + 1) - start;
    const t = self.at(s, l, index);
    if (!self.cells[l][t.step].manual and self.score.owns(l)) {
        const w = self.score.window(s, l, index, self.tracks[l].octave);
        for (w.notes[0..w.len]) |n| out.push(.{
            .lane = @intCast(l),
            .mirror_pitch = n.mirror_pitch,
            .rank = n.rank,
            .independent = self.tracks[l].role == .drums,
            .drum = self.tracks[l].role == .drums,
            .tick = base * music.ticks_per_step + n.tick,
            .end = base * music.ticks_per_step + n.end,
            .note = .{ .pitch = n.pitch, .velocity = n.velocity, .channel = self.tracks[l].channel },
        });
        return;
    }
    if (!self.cells[l][t.step].manual and Generator.enabled(self, l)) {
        var batch: Generator.Window = .{};
        Generator.window(self, s, l, index, &batch);
        const origin = base * music.ticks_per_step;
        for (batch.groups[0..batch.len]) |group| {
            for (group.notes[0..group.len]) |pitch| out.push(.{
                .lane = @intCast(l),
                .drum = self.tracks[l].role == .drums,
                .tick = origin + group.tick,
                .end = origin + group.end,
                .note = .{ .pitch = pitch, .velocity = group.velocity, .channel = self.tracks[l].channel },
            });
        }
        return;
    }
    if (!self.cells[l][t.step].manual and self.drumming(l)) {
        var all: [Kit.count]Kit.Hit = undefined;
        for (self.kitAt(l).hits(self.kitPlace(s, l), index, &all)) |h| {
            const n = @as(i64, h.repeats) + 1;
            for (0..@intCast(n)) |i| {
                const tick = start + @divTrunc(width * @as(i64, @intCast(i)), n);
                const next = start + @divTrunc(width * @as(i64, @intCast(i + 1)), n);
                // Rolls lean into the next beat.
                const soft: u8 = if (n == 1) 0 else @intCast(7 * (n - 1 - @as(i64, @intCast(i))));
                out.push(.{
                    .lane = @intCast(l),
                    .drum = true,
                    .independent = true,
                    .tick = tick,
                    .end = tick + @max(1, @divTrunc((next - tick) * 3, 5)),
                    .note = .{ .channel = self.tracks[l].channel, .pitch = h.key, .velocity = @max(1, h.velocity -| @as(u7, @intCast(soft))) },
                });
            }
        }
        return;
    }
    const c = self.cell(s, t);
    if (c.count == 0 or !self.passes(s, l, index, c)) return;
    const hits = @as(i64, c.repeats) + 1;
    for (0..@intCast(hits)) |i| {
        const sub: i64 = @intCast(i);
        const tick = start + @divTrunc(width * sub, hits);
        const next = start + @divTrunc(width * (sub + 1), hits);
        const end = if (c.gate > 100 and sub + 1 == hits)
            s.tick(base + index + self.span(s, l, c.gate))
        else
            tick + @max(1, @divTrunc((next - tick) * @min(c.gate, 100), 100));
        const voices = if (self.tracks[l].role == .chords and s.voices != 0) @min(c.count, s.voices) else c.count;
        for (0..voices) |j| {
            out.push(.{ .manual = c.manual, .lane = @intCast(l), .drum = self.tracks[l].role == .drums, .tick = tick, .end = end, .note = .{ .channel = self.tracks[l].channel, .pitch = c.pitch(j), .velocity = c.velocity(j) } });
        }
    }
}
