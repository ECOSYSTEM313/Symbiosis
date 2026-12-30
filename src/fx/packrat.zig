//! Memory Scramble: carries pieces of the sound away and puts others in their place. The time
//! is cut into stretches. For each, the dice say whether it plays on as it is, or
//! whether its pieces are repeated, turned around, shuffled, skipped as by a scratched
//! disc, or lost. All of that only decides from where in the memory a frame is read,
//! so it adds no delay, and the same SEED always does the same at the same place of a
//! song.
const std = @import("std");
const d = @import("dsp.zig");
const Pair = d.Pair;
const both = d.both;
const Clock = d.Clock;
const Reader = d.Reader;
const Packrat = @This();

pub const Does = enum {
    anything,
    repeat,
    backward,
    shuffle,
    scramble,
    skip,
    stepped,
    speed,
    gap,
    pub const names = [_][]const u8{ "Anything", "Repeat", "Backward", "Shuffle", "Scramble", "Skip", "Stepped", "Speed", "Gap" };
};
pub const info = d.Info{ .name = "Memory Scramble", .what = "Memory scrambler", .words = "glitch data bender buffer corruption stutter shuffle slice cd skip dropout bit flip address random", .cv = "Chance", .mix = 100, .params = &.{
    d.choice("SYNC", &d.sync_names, 9), d.curved("LENGTH", 20, 4000, 500), d.choice("DOES", &Does.names, 0), d.knob("CHANCE", 60),
    d.range("PARTS", 1, 32, 8),         d.knob("BITS", 0),                 d.knob("LOSS", 0),                d.range("AGAIN", 0, 95, 0),
    d.fine("SMOOTH", 1, 300, 20),       d.range("SEED", 0, 999, 1),
} };

/// From where a frame is read: a place and a way, or the present.
const Way = struct {
    live: bool = true,
    /// Where it began, on the clock of this effect and in the memory.
    since: f64 = 0,
    from: f64 = 0,
    speed: f64 = 1,
    /// Only every so many frames move on, and after so many frames it starts again.
    step: f64 = 1,
    round: f64 = 0,
    mute: bool = false,
    /// Bits of the 16 that are turned over.
    flips: u16 = 0,

    /// How far back the frame `now` is read, or null for the present.
    fn back(w: *const Way, now: f64) f64 {
        if (w.live) return 0;
        var t = now - w.since;
        if (w.round > 0) t = @mod(t, w.round);
        if (w.step > 1) t = @floor(t / w.step) * w.step;
        return now - (w.from + t * w.speed);
    }
};

line: d.Line,
/// Frames since it was made.
now: u64 = 0,
way: Way = .{},
old: Way = .{},
/// How far the way from the old one to the new one has gone.
fade: f32 = 1,
fade_by: f32 = 1,
/// The stretch and the piece that are on, and how far the stretch has come.
stretch: ?i64 = null,
piece: usize = 0,
share: f64 = 0,
begun: f64 = 0,
does: ?Does = null,
/// Where a piece that skips keeps going back to.
stuck: f64 = 0,
free: f64 = 0,
last: Pair = both(0),
wish: Does = .anything,
chance: f32 = 0,
parts: usize = 8,
bits: f32 = 0,
loss: f32 = 0,
again: f32 = 0,
seed: u64 = 1,
clock: Clock = .{ .rate = 48000 },
/// The present stretch in frames, and where the song is.
long: f64 = 24000,
beats: f64 = 0,
place: f64 = 0,

const longest = 9;
pub fn init(alloc: std.mem.Allocator, rate: f32) !Packrat {
    return .{ .line = try .init(alloc, longest * rate) };
}
pub fn deinit(s: *Packrat, alloc: std.mem.Allocator) void {
    s.line.deinit(alloc);
}
pub fn begin(s: *Packrat, p: Reader(info.params), c: *const Clock) void {
    s.clock = c.*;
    const sync = p.pick("SYNC");
    s.beats = if (sync == 0) 0 else d.lengths[sync - 1];
    s.long = if (sync == 0) p.get("LENGTH") * 0.001 * c.rate else s.beats * 60 / c.tempo * c.rate;
    // Not more than the memory holds, with room to go back over it once. A stretch that
    // is too long is cut in half until it fits, so that it stays in time.
    const room = @as(f64, s.line.most()) / 2 - 8;
    while (s.long > room) {
        s.long /= 2;
        s.beats /= 2;
    }
    s.long = @max(64, s.long);
    s.place = c.position;
    s.wish = @fromBackingInt(@intCast(p.pick("DOES")));
    s.chance = p.part("CHANCE");
    s.parts = std.math.clamp(p.pick("PARTS"), 1, 32);
    s.bits = p.part("BITS");
    s.loss = p.part("LOSS");
    s.again = p.part("AGAIN");
    // One fade has to be over when the next piece begins.
    s.fade_by = @floatCast(1 / std.math.clamp(p.get("SMOOTH") * 0.001 * c.rate, 1, @max(1, s.long / @as(f64, @floatFromInt(s.parts)) - 1)));
    s.seed = p.pick("SEED");
}
/// The same number from 0 to 1 for the same place in a song.
fn lot(s: *const Packrat, stretch: i64, piece: usize, what: u64) f32 {
    var x = @as(u64, @bitCast(stretch)) *% 0x9e3779b97f4a7c15 +% (s.seed +% 1) *% 0xbf58476d1ce4e5b9 +% (@as(u64, piece) << 32) +% what *% 0x94d049bb133111eb;
    x = (x ^ (x >> 30)) *% 0xbf58476d1ce4e5b9;
    x = (x ^ (x >> 27)) *% 0x94d049bb133111eb;
    x ^= x >> 31;
    return @as(f32, @floatFromInt(x >> 40)) / (1 << 24);
}
fn number(s: *const Packrat, stretch: i64, piece: usize, what: u64, below: usize) usize {
    return @min(below - 1, @as(usize, @intFromFloat(s.lot(stretch, piece, what) * @as(f32, @floatFromInt(below)))));
}
fn go(s: *Packrat, w: Way) void {
    // The present that goes on needs no fade.
    if (w.live and s.way.live and !w.mute and !s.way.mute and w.flips == 0 and s.way.flips == 0) return;
    s.old = s.way;
    s.way = w;
    s.fade = 0;
}
/// A piece begins. The first one need not be the one a stretch begins with, for a song
/// can jump into the middle.
fn cut(s: *Packrat, k: i64, j: usize, first: bool) void {
    const now: f64 = @floatFromInt(s.now);
    const each = s.long / @as(f64, @floatFromInt(s.parts));
    var w = Way{ .since = now, .from = now };
    const does = s.does orelse {
        s.go(.{});
        return;
    };
    w.live = false;
    switch (does) {
        .anything => w.live = true,
        // The first pieces of the stretch over and over.
        .repeat => {
            const many = @as(usize, 1) << @intCast(s.number(k, 0, 3, 3));
            const inside = j % many;
            if (inside > 0 and !first) return;
            w.from = s.begun + each * @as(f64, @floatFromInt(inside));
        },
        // Back from where it began. The whole stretch is one piece.
        .backward => {
            if (!first) return;
            w.speed = -1;
        },
        .shuffle => w.from = now - each * @as(f64, @floatFromInt(s.number(k, j, 4, s.parts))),
        // The piece before, with the bits of its number turned over.
        .scramble => {
            const mask = 1 + s.number(k, 0, 5, @max(1, s.parts - 1));
            w.from = s.begun - s.long + each * @as(f64, @floatFromInt((j ^ mask) % s.parts));
        },
        .skip => {
            if (first or s.lot(k, j, 6) < 0.3) s.stuck = now - each * 0.5 * s.lot(k, j, 7);
            w.from = s.stuck;
            w.round = each * (0.3 + 0.7 * @as(f64, s.lot(k, j, 8)));
        },
        // Like the present, but only some of the frames.
        .stepped => w.step = @floatFromInt(@as(usize, 4) << @intCast(s.number(k, j, 9, 5))),
        .speed => {
            if (!first) return;
            const ways = [_]f64{ 0.5, 0.25, 0.75, 1.5, 2, -2 };
            w.speed = ways[s.number(k, 0, 10, ways.len)];
            // Those that hurry have to begin further back.
            if (w.speed > 1) w.from = now - s.long * (w.speed - 1);
            if (w.speed < -1) w.round = s.long / 2;
        },
        .gap => w.mute = j % 2 == 1 or s.parts == 1,
    }
    if (does == .gap and !w.mute) w.live = true;
    // What was before the first sound cannot be brought back.
    const least = if (w.speed < 0) w.from + w.speed * (if (w.round > 0) w.round else s.long) else w.from;
    if (least < 0) w.live = true;
    s.spoil(&w, k, j);
    s.go(w);
}
/// What BITS and LOSS do to a piece.
fn spoil(s: *const Packrat, w: *Way, k: i64, j: usize) void {
    if (s.loss > 0 and s.lot(k, j, 11) < s.loss * 0.8) w.mute = true;
    if (s.bits > 0 and s.lot(k, j, 12) < 0.3 + 0.7 * s.bits) {
        const deep: u4 = @intFromFloat(2 + 12.9 * s.bits);
        const mask = @as(u16, 1) << deep;
        w.flips = @as(u16, @intFromFloat(s.lot(k, j, 13) * 65535)) & (mask - 1);
    }
}
fn read(s: *const Packrat, w: *const Way) Pair {
    if (w.mute) return both(0);
    const far = std.math.clamp(w.back(@floatFromInt(s.now)), 0, @as(f64, s.line.most()));
    const x = if (far == @floor(far)) s.line.tap(@intFromFloat(far)) else s.line.smooth(@floatCast(far));
    if (w.flips == 0) return x;
    var y: [2]f32 = x;
    for (&y) |*v| {
        const code: i16 = @intFromFloat(std.math.clamp(v.*, -1, 1) * 32767);
        // Silence stays silent.
        v.* = if (code == 0) 0 else @as(f32, @floatFromInt(@as(i16, @bitCast(@as(u16, @bitCast(code)) ^ w.flips)))) / 32767;
    }
    return y;
}
pub fn tick(s: *Packrat, x: Pair, _: Pair, cv: f32) Pair {
    const kept = !s.way.live and !s.way.mute and s.way.back(@floatFromInt(s.now)) > 256;
    s.line.push(if (s.again > 0 and kept) d.limit(x + s.last * both(s.again), 4) else x);
    s.now += 1;
    // Where the stretch is, by the song or by itself.
    var share: f64 = undefined;
    var k: i64 = undefined;
    if (s.beats > 0 and s.clock.playing) {
        const at = s.place / s.beats + 1e-9;
        k = @intFromFloat(@floor(at));
        share = at - @floor(at);
        s.place += s.clock.step;
    } else {
        k = @intFromFloat(@floor(s.free));
        share = s.free - @floor(s.free);
        s.free += 1 / s.long;
    }
    const j: usize = @min(s.parts - 1, @as(usize, @intFromFloat(share * @as(f64, @floatFromInt(s.parts)))));
    // Back to a place in the same stretch is a jump too. The song and this one's own
    // count may only differ by a hair.
    const back = share < s.share - 0.01;
    s.share = share;
    if (s.stretch != k or back) {
        s.stretch = k;
        s.piece = j;
        s.begun = @as(f64, @floatFromInt(s.now)) - if (j == 0) 0 else share * s.long;
        const all = std.enums.values(Does).len - 1;
        s.does = if (s.lot(k, 0, 1) >= std.math.clamp(s.chance + cv, 0, 1)) null else if (s.wish != .anything) s.wish else @fromBackingInt(@intCast(1 + s.number(k, 0, 2, all)));
        s.cut(k, j, true);
    } else if (j != s.piece) {
        s.piece = j;
        if (s.does != null) s.cut(k, j, false);
    }
    var y = s.read(&s.way);
    if (s.fade < 1) {
        s.fade = @min(1, s.fade + s.fade_by);
        y = s.read(&s.old) * both(1 - s.fade) + y * both(s.fade);
    }
    s.last = y;
    return y;
}
