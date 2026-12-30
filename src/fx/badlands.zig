//! Five-Band Comp: five compressors, one for each of five bands, and each of them of
//! another kind if you like: a VCA for the bass, a light cell for the voice, a
//! transistor for the edge. Their parts bend the bands for themselves, at twice
//! the rate. The bands add up to the sound again, turned in phase but not in
//! level. A band moves no faster than its own waves do.
const std = @import("std");
const d = @import("dsp.zig");
const studio = @import("studio.zig");
const Core = @import("cell.zig");
const Pair = d.Pair;
const both = d.both;
const Clock = d.Clock;
const Reader = d.Reader;
const Badlands = @This();

pub const bands = 5;
const usual = [bands]struct { cell: i32, thresh: i32, ratio: i32 }{
    .{ .cell = 3, .thresh = -240, .ratio = 30 }, .{ .cell = 3, .thresh = -240, .ratio = 25 },
    .{ .cell = 1, .thresh = -260, .ratio = 25 }, .{ .cell = 0, .thresh = -280, .ratio = 30 },
    .{ .cell = 2, .thresh = -320, .ratio = 25 },
};
/// The edges come first, then four settings for each band.
pub const first = bands - 1;
pub const each = 4;

pub const info = d.Info{ .name = "Five-Band Comp", .what = "5-band comp", .words = "multiband compressor dynamics mastering crossover vintage fet optical vca tube diode bands", .cv = "Thresh", .env = "Reduce", .params = &([_]d.Param{
    d.curved("EDGE 1", 30, 300, 90),     d.curved("EDGE 2", 100, 1000, 280),
    d.curved("EDGE 3", 400, 4000, 1200), d.curved("EDGE 4", 2000, 14000, 5000),
} ++ blk: {
    var a: [bands * each]d.Param = undefined;
    for (usual, 0..) |u, k| {
        const n = std.fmt.comptimePrint(" {d}", .{k + 1});
        a[k * each ..][0..each].* = .{ d.choice("CELL" ++ n, &Core.Cell.names, u.cell), d.tenths("THRESH" ++ n, -600, 0, u.thresh), d.fine("RATIO" ++ n, 10, 200, u.ratio), d.tenths("DB" ++ n, -240, 240, 0) };
    }
    break :blk a;
} ++ [_]d.Param{
    d.knob("QUICK", 60), d.knob("BACK", 35), d.knob("COLOR", 20), d.knob("LINK", 100), d.choice("HEAR", &.{ "All", "Band 1", "Band 2", "Band 3", "Band 4", "Band 5" }, 0), d.knob("AMOUNT", 100), d.tenths("GAIN DB", -240, 240, 0),
}) };

/// What one edge does: below, above, and to those that lie lower and only have
/// to turn along.
const Edge = struct {
    low: [2]d.Svf = @splat(.{}),
    high: [2]d.Svf = @splat(.{}),
    along: [bands]d.Svf = @splat(.{}),
    setup: [3]d.Svf.Setup = @splat(.{}),
};

twice: d.Twice = .{},
edges: [bands - 1]Edge = @splat(.{}),
cores: [bands]Core = @splat(.{}),
gains: [bands]f32 = @splat(1),
last: [bands]Pair = @splat(both(1)),
color: f32 = 0,
link: f32 = 1,
only: ?usize = null,
/// How much of the bands as they were stands under them.
amount: f32 = 1,
out: f32 = 1,
steady: Pair = both(0),
creep: f32 = 0,
env: f32 = 0,
/// How far each band is turned down, in tenths of a dB, for the panel.
shown: [bands]std.atomic.Value(u32) = @splat(.init(0)),

pub fn init(_: std.mem.Allocator, _: f32) !Badlands {
    _ = studio.curves();
    return .{};
}
pub fn begin(s: *Badlands, p: Reader(info.params), c: *const Clock) void {
    var hz = [_]f32{ p.get("EDGE 1"), p.get("EDGE 2"), p.get("EDGE 3"), p.get("EDGE 4") };
    // They stay in their order, however the knobs stand.
    for (1..hz.len) |i| hz[i] = @max(hz[i], hz[i - 1] * 1.3);
    const flat = std.math.sqrt1_2;
    for (&s.edges, hz) |*e, f| e.setup = .{ .init(.low, f, flat, 0, 2 * c.rate), .init(.high, f, flat, 0, 2 * c.rate), .init(.all, f, flat, 0, 2 * c.rate) };
    s.color = p.part("COLOR");
    s.link = p.part("LINK");
    const hear = p.pick("HEAR");
    s.amount = p.part("AMOUNT");
    s.only = if (hear == 0) null else hear - 1;
    s.out = p.gain("GAIN DB");
    s.creep = d.corner(4, c.rate);
    inline for (0..bands) |k| {
        const n = comptime std.fmt.comptimePrint(" {d}", .{k + 1});
        const core = &s.cores[k];
        core.cell = @fromBackingInt(@intCast(p.pick("CELL" ++ n)));
        core.threshold = p.get("THRESH" ++ n);
        core.ratio = p.get("RATIO" ++ n);
        core.automatic = core.cell == .optical;
        core.pace(p.part("QUICK"), p.part("BACK"), c.rate);
        const low = if (k == 0) 40 else hz[k - 1];
        core.attack = @min(core.attack, d.reach(150 / low, c.rate));
        core.release = @min(core.release, d.reach(4000 / low, c.rate));
        s.gains[k] = p.gain("DB" ++ n);
        s.shown[k].store(@intFromFloat(@max(core.cut[0], core.cut[1]) * 10), .monotonic);
    }
}
fn split(s: *Badlands, x: Pair) [bands]Pair {
    var out: [bands]Pair = undefined;
    var rest = x;
    for (&s.edges, 0..) |*e, k| {
        out[k] = e.low[1].tick(&e.setup[0], e.low[0].tick(&e.setup[0], rest));
        rest = e.high[1].tick(&e.setup[1], e.high[0].tick(&e.setup[1], rest));
        for (out[0..k], e.along[0..k]) |*y, *f| y.* = f.tick(&e.setup[2], y.*);
    }
    out[bands - 1] = rest;
    return out;
}
pub fn tick(s: *Badlands, in: Pair, _: Pair, cv: f32) Pair {
    var halves: [2][bands]Pair = undefined;
    for (&halves, s.twice.rise(in)) |*h, x| h.* = s.split(x);
    var sums: [2]Pair = @splat(both(0));
    var most: f32 = 0;
    for (&s.cores, &s.last, 0..) |*core, *last, k| {
        const peak = @max(@abs(halves[0][k]), @abs(halves[1][k]));
        const levels = [2]f32{ d.decibels(peak[0]) - cv * 24, d.decibels(peak[1]) - cv * 24 };
        const top = @max(levels[0], levels[1]);
        for (0..2) |i| core.follow(i, levels[i] + (top - levels[i]) * s.link);
        most = @max(most, @max(core.cut[0], core.cut[1]));
        const now = Pair{ d.linear(-core.cut[0]), d.linear(-core.cut[1]) };
        const ways = [2]Pair{ (last.* + now) * both(0.5), now };
        last.* = now;
        for (&sums, halves, ways) |*sum, h, g| {
            if (s.only) |o| if (o != k) continue;
            const y = Core.part(.{ .cell = core.cell, .gain = g, .color = s.color, .all_in = false }, h[k]) * both(s.gains[k]);
            sum.* += h[k] + (y - h[k]) * both(s.amount);
        }
    }
    s.env = @min(1, most / 24);
    var y = s.twice.fall(sums);
    s.steady += (y - s.steady) * both(s.creep);
    y -= s.steady;
    return y * both(s.out);
}
pub fn behind(_: Reader(info.params), _: f32) u32 {
    return d.Twice.delay;
}
