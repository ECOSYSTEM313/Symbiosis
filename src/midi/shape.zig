//! Devices that change what a key plays, and leave alone when it does.
const std = @import("std");
const flow = @import("flow.zig");
const Flow = flow.Flow;
const Key = flow.Key;
const Clock = flow.Clock;
const choice = flow.choice;
const knob = flow.knob;

/// What each key that is down has set off, so that the same notes end with it,
/// whatever the knobs did in between.
const Held = struct {
    const most = 7;
    const Set = struct { count: u8 = 0, wait: [most]f64 = undefined, pitch: [most]u7 = undefined };
    sets: [flow.lanes][128]Set = @splat(@splat(.{})),
    fn begin(h: *Held, f: *Flow, key: Key) *Set {
        // Another source may still hold the same key.
        h.end(f, key);
        return &h.sets[key.lane][key.pitch];
    }
    fn end(h: *Held, f: *Flow, key: Key) void {
        const s = &h.sets[key.lane][key.pitch];
        for (s.pitch[0..s.count], s.wait[0..s.count]) |p, w| f.end(w, .{ .lane = key.lane, .pitch = p, .drum = key.drum });
        s.count = 0;
    }
    fn add(s: *Set, f: *Flow, key: Key, pitch: ?u7, velocity: u7, wait: f64) void {
        const p = pitch orelse return;
        if (s.count == most) return;
        s.pitch[s.count] = p;
        s.wait[s.count] = wait;
        s.count += 1;
        f.start(wait, .{ .lane = key.lane, .pitch = p, .drum = key.drum }, velocity);
    }
};
fn through(f: *Flow, key: Key, on: bool, velocity: u7) void {
    if (on) f.press(key, velocity) else f.lift(key);
}

pub const Chord = struct {
    pub const name = "Orion's Belt";
    pub const what = "Chords";
    pub const words = "harmony strum";
    const sets = [_][]const i32{ &.{}, &.{12}, &.{7}, &.{ 7, 12 }, &.{ 4, 7 }, &.{ 3, 7 }, &.{ 2, 7 }, &.{ 5, 7 }, &.{ 4, 7, 11 }, &.{ 3, 7, 10 }, &.{ 4, 7, 10 }, &.{ 3, 7, 10, 14 }, &.{ 4, 7, 11, 14 }, &.{ 3, 6, 9 }, &.{ 4, 8 } };
    pub const params = [_]flow.Param{
        choice("TYPE", &.{ "Knobs", "Octave", "Fifth", "Power", "Major", "Minor", "Sus 2", "Sus 4", "Maj 7", "Min 7", "Dom 7", "Min 9", "Maj 9", "Dim", "Aug" }, 5),
        knob("SHIFT 1", -36, 36, 0),
        knob("SHIFT 2", -36, 36, 0),
        knob("SHIFT 3", -36, 36, 0),
        knob("SHIFT 4", -36, 36, 0),
        knob("SHIFT 5", -36, 36, 0),
        knob("LEVEL", 1, 100, 85),
        knob("STRUM MS", 0, 250, 0),
        knob("INVERT", 0, 4, 0),
    };
    held: Held = .{},
    pub fn clear(d: *Chord) void {
        d.held = .{};
    }
    pub fn note(d: *Chord, f: *Flow, v: anytype, clock: *const Clock, key: Key, on: bool, velocity: u7) void {
        if (key.drum) return through(f, key, on, velocity);
        if (!on) return d.held.end(f, key);
        var more: [5]i32 = undefined;
        var n: usize = 0;
        const kind: usize = @intCast(v.get("TYPE"));
        if (kind > 0) {
            n = sets[kind].len;
            @memcpy(more[0..n], sets[kind]);
        } else inline for (1..6) |i| {
            more[n] = v.get(std.fmt.comptimePrint("SHIFT {d}", .{i}));
            if (more[n] != 0) n += 1;
        }
        // The lowest notes move up an octave.
        var root: i32 = 0;
        for (0..@intCast(v.get("INVERT"))) |_| {
            var low: *i32 = &root;
            for (more[0..n]) |*x| if (x.* < low.*) {
                low = x;
            };
            low.* += 12;
        }
        const set = d.held.begin(f, key);
        const wait = @as(f64, @floatFromInt(v.get("STRUM MS"))) * clock.rate / 1000;
        const soft: u7 = @intFromFloat(@max(1, @as(f64, @floatFromInt(velocity)) * v.part("LEVEL")));
        Held.add(set, f, key, flow.shift(key.pitch, root), velocity, 0);
        for (more[0..n], 1..) |by, i| Held.add(set, f, key, flow.shift(key.pitch, by), soft, wait * @as(f64, @floatFromInt(i)));
    }
};

pub const Scale = struct {
    pub const name = "Sheepdog";
    pub const what = "Scale";
    pub const words = "key quantize";
    /// The keys of each scale above C, the lowest bit first.
    const masks = [_]u12{ of(&.{ 0, 2, 4, 5, 7, 9, 11 }), of(&.{ 0, 2, 3, 5, 7, 8, 10 }), of(&.{ 0, 2, 3, 5, 7, 9, 10 }), of(&.{ 0, 1, 3, 5, 7, 8, 10 }), of(&.{ 0, 2, 4, 6, 7, 9, 11 }), of(&.{ 0, 2, 4, 5, 7, 9, 10 }), of(&.{ 0, 1, 3, 5, 6, 8, 10 }), of(&.{ 0, 2, 3, 5, 7, 8, 11 }), of(&.{ 0, 2, 3, 5, 7, 9, 11 }), of(&.{ 0, 2, 4, 7, 9 }), of(&.{ 0, 3, 5, 7, 10 }), of(&.{ 0, 3, 5, 6, 7, 10 }), of(&.{ 0, 2, 4, 6, 8, 10 }), of(&.{ 0, 1, 3, 4, 6, 7, 9, 10 }), of(&.{ 0, 1, 4, 5, 7, 8, 10 }), of(&.{ 0, 1, 4, 5, 7, 8, 11 }), of(&.{ 0, 2, 3, 7, 8 }), of(&.{ 0, 1, 5, 7, 10 }) };
    fn of(comptime steps: []const u4) u12 {
        var m: u12 = 0;
        for (steps) |s| m |= 1 << s;
        return m;
    }
    pub const params = [_]flow.Param{
        choice("KEY", &.{ "C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B" }, 9),
        choice("SCALE", &.{ "Major", "Minor", "Dorian", "Phrygian", "Lydian", "Mixolydian", "Locrian", "Harm minor", "Mel minor", "Maj penta", "Min penta", "Blues", "Whole tone", "Diminished", "Phryg dom", "Byzantine", "Hirajoshi", "In sen" }, 1),
        choice("OTHERS", &.{ "Nearest", "Down", "Up", "Silent" }, 0),
        knob("TRANSPOSE", -36, 36, 0),
        choice("FROM", &.{ "Knobs", "Song" }, 0),
    };
    held: Held = .{},
    pub fn clear(d: *Scale) void {
        d.held = .{};
    }
    /// The key of the scale that this one becomes.
    pub fn fit(pitch: i32, root: i32, mask: u12, way: i32) ?i32 {
        for (0..12) |i| {
            const by: i32 = @intCast(i);
            const down = mask >> @intCast(@mod(pitch - by - root, 12)) & 1 != 0;
            const up = mask >> @intCast(@mod(pitch + by - root, 12)) & 1 != 0;
            if (way != 2 and down) return pitch - by;
            if (way != 1 and way != 3 and up) return pitch + by;
            if (way == 3) return null;
        }
        return null;
    }
    pub fn note(d: *Scale, f: *Flow, v: anytype, clock: *const Clock, key: Key, on: bool, velocity: u7) void {
        if (key.drum) return through(f, key, on, velocity);
        if (!on) return d.held.end(f, key);
        Held.add(d.held.begin(f, key), f, key, map(v, key.pitch, clock), velocity, 0);
    }
    pub fn map(v: anytype, pitch: u7, clock: *const Clock) ?u7 {
        // The key of the song, which knows its own tonic.
        const song = if (v.get("FROM") != 0) clock.chords else null;
        const to = fit(pitch, if (song != null) 0 else v.get("KEY"), if (song) |h| h.home.mask() else masks[@intCast(v.get("SCALE"))], v.get("OTHERS")) orelse return null;
        return std.math.cast(u7, to + v.get("TRANSPOSE"));
    }
};

pub const Pitch = struct {
    pub const name = "Updraft";
    pub const what = "Transpose";
    pub const words = "pitch octave range";
    pub const params = [_]flow.Param{
        knob("SHIFT", -48, 48, 0),
        knob("LOWEST", 0, 127, 0),
        knob("HIGHEST", 0, 127, 127),
        choice("OUTSIDE", &.{ "Silent", "Octave" }, 0),
    };
    held: Held = .{},
    pub fn clear(d: *Pitch) void {
        d.held = .{};
    }
    pub fn note(d: *Pitch, f: *Flow, v: anytype, clock: *const Clock, key: Key, on: bool, velocity: u7) void {
        if (key.drum) return through(f, key, on, velocity);
        if (!on) return d.held.end(f, key);
        Held.add(d.held.begin(f, key), f, key, map(v, key.pitch, clock), velocity, 0);
    }
    pub fn map(v: anytype, pitch: u7, _: *const Clock) ?u7 {
        const low = v.get("LOWEST");
        const high = v.get("HIGHEST");
        var p = @as(i32, pitch) + v.get("SHIFT");
        if (v.get("OUTSIDE") == 1) {
            while (p < low) p += 12;
            while (p > high) p -= 12;
        }
        if (p < low or p > high) return null;
        return std.math.cast(u7, p);
    }
};

pub const Velocity = struct {
    pub const name = "Bear Paw";
    pub const what = "Velocity";
    pub const words = "loudness accent";
    pub const params = [_]flow.Param{
        knob("DRIVE", -100, 100, 0),
        knob("LOWEST", 1, 127, 1),
        knob("HIGHEST", 1, 127, 127),
        knob("RANDOM", 0, 100, 0),
        choice("MODE", &.{ "Follow", "Fixed" }, 0),
    };
    random: flow.Random = .{},
    pub fn shaped(v: anytype, velocity: u7, dice: f64) u7 {
        const x = if (v.get("MODE") == 1) 1 else std.math.pow(f64, @as(f64, @floatFromInt(velocity)) / 127, @exp2(-v.part("DRIVE") * 2));
        const low: f64 = @floatFromInt(v.get("LOWEST"));
        const high: f64 = @floatFromInt(v.get("HIGHEST"));
        return @intFromFloat(std.math.clamp(@round(low + x * (high - low) + dice * 64 * v.part("RANDOM")), 1, 127));
    }
    pub fn note(d: *Velocity, f: *Flow, v: anytype, _: *const Clock, key: Key, on: bool, velocity: u7) void {
        const dice = @as(f64, @floatFromInt(d.random.below(2001))) / 1000 - 1;
        through(f, key, on, if (on) shaped(v, velocity, dice) else 0);
    }
};

pub const Random = struct {
    pub const name = "Tumbleweed";
    pub const what = "Random pitch";
    pub const words = "notes";
    pub const params = [_]flow.Param{
        knob("CHANCE", 0, 100, 35),
        knob("CHOICES", 1, 24, 1),
        knob("INTERVAL", 1, 24, 12),
        choice("SIGN", &.{ "Up", "Down", "Both" }, 0),
    };
    held: Held = .{},
    random: flow.Random = .{},
    pub fn clear(d: *Random) void {
        d.held = .{};
    }
    pub fn note(d: *Random, f: *Flow, v: anytype, _: *const Clock, key: Key, on: bool, velocity: u7) void {
        if (key.drum) return through(f, key, on, velocity);
        if (!on) return d.held.end(f, key);
        var by: i32 = 0;
        if (d.random.yes(v.get("CHANCE"))) {
            by = v.get("INTERVAL") * @as(i32, @intCast(1 + d.random.below(@intCast(v.get("CHOICES")))));
            if (v.get("SIGN") == 1 or v.get("SIGN") == 2 and d.random.yes(50)) by = -by;
        }
        // Past the end of the keyboard it stays where it was.
        Held.add(d.held.begin(f, key), f, key, flow.shift(key.pitch, by) orelse key.pitch, velocity, 0);
    }
};

/// Lets some notes through and not others.
pub const Chance = struct {
    pub const name = "Wishbone";
    pub const what = "Chance";
    pub const words = "probability skip";
    pub const params = [_]flow.Param{
        knob("CHANCE", 0, 100, 75),
        knob("EVERY", 1, 16, 1),
        knob("OFFSET", 0, 15, 0),
        choice("CHORDS", &.{ "Together", "Each" }, 0),
    };
    held: Held = .{},
    random: flow.Random = .{},
    /// Notes that begin on one frame share a decision.
    at: ?u64 = null,
    passes: bool = false,
    count: i32 = -1,
    pub fn clear(d: *Chance) void {
        d.held = .{};
    }
    pub fn note(d: *Chance, f: *Flow, v: anytype, _: *const Clock, key: Key, on: bool, velocity: u7) void {
        if (!on) return d.held.end(f, key);
        if (d.at != f.time() or v.get("CHORDS") == 1) {
            d.at = f.time();
            d.count +%= 1;
            d.passes = @mod(d.count - v.get("OFFSET"), v.get("EVERY")) == 0 and d.random.yes(v.get("CHANCE"));
        }
        const set = d.held.begin(f, key);
        if (d.passes) Held.add(set, f, key, key.pitch, velocity, 0);
    }
};
