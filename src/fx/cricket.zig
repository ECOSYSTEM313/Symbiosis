//! Cricket: an echo of many taps in a pattern of your choosing. The pattern as
//! a whole is as long as a bar, a beat or a time of its own, and each tap has
//! its place in it, its level, its side and its own dulling or thinning. The
//! last one can go round again. The same settings give the same pattern.
const std = @import("std");
const d = @import("dsp.zig");
const Pair = d.Pair;
const both = d.both;
const Info = d.Info;
const Clock = d.Clock;
const Reader = d.Reader;
const Cricket = @This();

pub const Pattern = enum {
    even,
    rushing,
    dragging,
    golden,
    primes,
    euclid,
    swing,
    scatter,
    pub const names = [_][]const u8{ "Even", "Rushing", "Dragging", "Golden", "Primes", "Euclid", "Swing", "Scatter" };
};
pub const pans = [_][]const u8{ "Middle", "In turn", "Across", "Scattered" };
pub const most = 32;
const longest = 4.0;

pub const info = Info{ .name = "Cricket", .what = "Multitap echo", .words = "multitap delay taps rhythm pattern euclid fibonacci ultratap", .cv = "Stretch", .mix = 35, .params = &.{
    d.range("TAPS", 1, most, 8),
    d.choice("PATTERN", &Pattern.names, 0),
    d.choice("SYNC", &d.sync_names, 13),
    d.curved("TIME MS", 20, 4000, 1000),
    d.range("SHAPE", -100, 100, -40),
    d.choice("PAN", &pans, 1),
    d.range("TILT", -100, 100, -30),
    d.range("FEEDBACK", 0, 95, 0),
    d.knob("DROP", 0),
    d.range("SEED", 0, 999, 1),
    d.range("WIDTH", 0, 200, 100),
} };

pub const Tap = struct {
    /// Where in the pattern, 0 to 1.
    at: f32 = 1,
    gain: [2]f32 = .{ 0, 0 },
    /// The corner of its filter as a share per frame, and whether it thins the
    /// bass and not the treble.
    pole: f32 = 1,
    thins: bool = false,
};
/// Which taps sound, where and how.
pub const Table = struct {
    taps: [most]Tap = @splat(.{}),
    count: usize = 0,

    pub const Make = struct { taps: usize, pattern: Pattern, shape: f32, pan: usize, tilt: f32, drop: f32, seed: u32, rate: f32 };

    fn chance(seed: u32, k: usize) f32 {
        var x = seed *% 0x9e3779b9 +% @as(u32, @intCast(k)) *% 0x85ebca6b +% 0x7f4a7c15;
        x = (x ^ x >> 15) *% 0x2c1b3c6d;
        x = (x ^ x >> 12) *% 0x297a2d39;
        return @as(f32, @floatFromInt(x >> 8)) / 16777216;
    }
    /// Where each tap stands in a pattern of `n`, the last one at its end
    /// unless chance has put it elsewhere.
    pub fn places(out: []f32, pattern: Pattern, seed: u32) void {
        const n = out.len;
        const count: f32 = @floatFromInt(n);
        switch (pattern) {
            .even, .rushing, .dragging => for (out, 1..) |*at, i| {
                const x = @as(f32, @floatFromInt(i)) / count;
                at.* = switch (pattern) {
                    .rushing => std.math.pow(f32, x, 0.6),
                    .dragging => std.math.pow(f32, x, 1.7),
                    else => x,
                };
            },
            // The golden ratio puts every new one into the widest gap.
            .golden => {
                for (out, 1..) |*at, i| at.* = @mod(@as(f32, @floatFromInt(i)) * 0.6180339887, 1);
                out[n - 1] = 1;
                std.mem.sort(f32, out, {}, std.sort.asc(f32));
            },
            .primes => {
                var found: usize = 0;
                var x: u32 = 2;
                while (found < n) : (x += 1) {
                    var k: u32 = 2;
                    const prime = while (k * k <= x) : (k += 1) {
                        if (x % k == 0) break false;
                    } else true;
                    if (!prime) continue;
                    out[found] = @floatFromInt(x);
                    found += 1;
                }
                const last = out[n - 1];
                for (out) |*at| at.* /= last;
            },
            // As evenly as they go into sixteen steps, or thirty-two.
            .euclid => {
                const steps: usize = if (n > 16) 32 else 16;
                for (out, 0..) |*at, i| at.* = @as(f32, @floatFromInt(i * steps / n + 1)) / @as(f32, @floatFromInt(steps));
                // The pattern ends with a tap.
                const short = 1 - out[n - 1];
                for (out) |*at| at.* += short;
            },
            // Every second one comes late, as in a shuffle.
            .swing => for (out, 1..) |*at, i| {
                const late: f32 = if (i % 2 == 1 and i < n) 1.0 / 3.0 else 0;
                at.* = (@as(f32, @floatFromInt(i)) + late) / count;
            },
            .scatter => {
                for (out, 0..) |*at, i| at.* = 0.02 + 0.98 * chance(seed, i + 100);
                std.mem.sort(f32, out, {}, std.sort.asc(f32));
            },
        }
    }
    pub fn make(t: *Table, m: Make) void {
        var at: [most]f32 = undefined;
        const n = std.math.clamp(m.taps, 1, most);
        places(at[0..n], m.pattern, m.seed);
        t.count = 0;
        var sum: f32 = 0;
        for (at[0..n], 0..) |place, i| {
            // The first and the last stay, so the pattern keeps its length.
            if (i > 0 and i + 1 < n and chance(m.seed, i) < m.drop) continue;
            const x = if (n == 1) 0 else @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(n - 1));
            const level = if (m.shape <= 0) @exp(m.shape * 3 * x) else @exp(-m.shape * 3 * (1 - x));
            const lean: f32 = switch (m.pan) {
                0 => 0,
                1 => if (i % 2 == 0) -0.8 else 0.8,
                2 => 2 * x - 1,
                else => 2 * chance(m.seed, i + 200) - 1,
            };
            const thins = m.tilt > 0;
            const hz = if (thins) 20 * std.math.pow(f32, 2, 7 * m.tilt * x) else 18000 * std.math.pow(f32, 2, 6 * m.tilt * x);
            t.taps[t.count] = .{ .at = place, .gain = .{ level * @min(1, 1 - lean), level * @min(1, 1 + lean) }, .pole = d.corner(hz, m.rate), .thins = thins };
            sum += level * level;
            t.count += 1;
        }
        // Many taps are not louder than a few.
        const share = 1 / @sqrt(@max(1, sum));
        for (t.taps[0..t.count]) |*tap| for (&tap.gain) |*g| {
            g.* *= share;
        };
    }
};

line: d.Line,
rate: f32,
/// The pattern that plays, and the one before it while that fades out.
tables: [2]Table = @splat(.{}),
now: usize = 0,
fade: f32 = 1,
wanted: Table = .{},
states: [2][most]Pair = @splat(@splat(both(0))),
length: f32 = -1,
goal: f32 = 1,
glide: f32 = 0,
feedback: f32 = 0,
width: f32 = 1,
last: Pair = both(0),

pub fn init(alloc: std.mem.Allocator, rate: f32) !Cricket {
    return .{ .line = try .init(alloc, rate * (longest + 0.1)), .rate = rate };
}
pub fn deinit(s: *Cricket, alloc: std.mem.Allocator) void {
    s.line.deinit(alloc);
}
pub fn begin(s: *Cricket, p: Reader(info.params), c: *const Clock) void {
    const sync = p.pick("SYNC");
    var seconds = if (sync == 0) p.get("TIME MS") / 1000 else d.lengths[sync - 1] * 60 / c.tempo;
    while (seconds > longest) seconds /= 2;
    s.goal = seconds * c.rate;
    if (s.length < 0) s.length = s.goal;
    s.glide = d.reach(120, c.rate);
    s.feedback = p.part("FEEDBACK");
    s.width = p.part("WIDTH");
    s.wanted.make(.{ .taps = p.pick("TAPS"), .pattern = @fromBackingInt(@intCast(p.pick("PATTERN"))), .shape = p.part("SHAPE"), .pan = p.pick("PAN"), .tilt = p.part("TILT"), .drop = p.part("DROP"), .seed = @intCast(p.pick("SEED")), .rate = c.rate });
    if (s.tables[s.now].count == 0) s.tables[s.now] = s.wanted else if (s.fade >= 1 and !same(&s.wanted, &s.tables[s.now])) {
        s.now ^= 1;
        s.tables[s.now] = s.wanted;
        s.states[s.now] = s.states[s.now ^ 1];
        s.fade = 0;
    }
}
fn same(a: *const Table, b: *const Table) bool {
    if (a.count != b.count) return false;
    for (a.taps[0..a.count], b.taps[0..b.count]) |x, y| {
        if (x.at != y.at or x.gain[0] != y.gain[0] or x.gain[1] != y.gain[1] or x.pole != y.pole or x.thins != y.thins) return false;
    }
    return true;
}

fn play(s: *Cricket, which: usize, length: f32) Pair {
    var out = both(0);
    const table = &s.tables[which];
    for (table.taps[0..table.count], s.states[which][0..table.count]) |tap, *state| {
        const y = s.line.read(@max(1, tap.at * length - 1));
        state.* += (y - state.*) * both(tap.pole);
        out += (if (tap.thins) y - state.* else state.*) * Pair{ tap.gain[0], tap.gain[1] };
    }
    return out;
}

pub fn tick(s: *Cricket, in: Pair, _: Pair, cv: f32) Pair {
    s.length += (s.goal - s.length) * s.glide;
    const length = std.math.clamp(s.length * (if (cv == 0) 1 else @exp2(cv)), 32, s.rate * longest);
    var out = s.play(s.now, length);
    if (s.fade < 1) {
        s.fade = @min(1, s.fade + 1 / (0.03 * s.rate));
        out = out * both(s.fade) + s.play(s.now ^ 1, length) * both(1 - s.fade);
    }
    // What has come to the end of the pattern goes round.
    const round = s.line.read(@max(1, length - 1));
    s.line.push(in + d.tanh(round * both(s.feedback)));
    return d.widen(out, s.width);
}
