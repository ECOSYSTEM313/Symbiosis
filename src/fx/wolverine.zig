//! Dual Compressor: two compressors in one box, and a choice of how they stand to each
//! other. One after the other, a quick one can catch the peaks before a slow one
//! levels the rest. Side by side, both are mixed under the sound as it was. Or
//! both only listen, and one part turns down by what the two ask for together, or
//! by the deeper one. What each listens to, how fast it hears, and which part it
//! turns are choices of their own, so that a light cell can follow the average, or
//! a tube the peaks.
const std = @import("std");
const d = @import("dsp.zig");
const studio = @import("studio.zig");
const Core = @import("cell.zig");
const Pair = d.Pair;
const both = d.both;
const Clock = d.Clock;
const Reader = d.Reader;
const Wolverine = @This();

pub const Route = enum { chain, beside, together, deeper };
pub const route_names = [_][]const u8{ "A into B", "Side by side", "Both on A", "Deeper on A" };
const hears = [_][]const u8{ "Peaks", "RMS", "Average" };
fn half(comptime n: []const u8, cell: i32, hear: i32, thresh: i32, ratio: i32, quick: i32, back: i32) [7]d.Param {
    return .{ d.choice("CELL" ++ n, &Core.Cell.names, cell), d.choice("HEARS" ++ n, &hears, hear), d.tenths("THRESH" ++ n, -600, 0, thresh), d.fine("RATIO" ++ n, 10, 200, ratio), d.knob("QUICK" ++ n, quick), d.knob("BACK" ++ n, back), d.tenths("DB" ++ n, -600, 240, 0) };
}
pub const info = d.Info{ .name = "Dual Compressor", .what = "Two compressors", .words = "compressor serial parallel new york hybrid dual vintage fet optical rack dynamics laboratory detector topology", .side = "Side", .cv = "Thresh", .env = "Reduce", .params = &([_]d.Param{d.choice("ROUTE", &route_names, 0)} ++
    half(" A", 0, 0, -160, 40, 30, 20) ++ half(" B", 1, 2, -240, 30, 40, 40) ++ [_]d.Param{
    d.knob("DRY", 0),                                         d.knob("COLOR", 30),      d.curved("KEY CUT", 20, 500, 20),  d.knob("LINK", 100),
    d.choice("SIDE TO", &.{ "Both", "Only A", "Only B" }, 0), d.toggle("MAKEUP", true), d.tenths("GAIN DB", -240, 360, 0),
}) };

twice: d.Twice = .{},
past: d.Line,
cores: [2]Core = @splat(.{}),
route: Route = .chain,
hear: [2]usize = @splat(0),
levels: [2]f32 = @splat(1),
slow: [2]Pair = @splat(both(0)),
rates: [2]f32 = @splat(1),
takes: [2]bool = @splat(false),
link: f32 = 1,
direct: f32 = 0,
color: f32 = 0,
gain: f32 = 1,
key: [2]d.Svf = @splat(.{}),
key_setup: d.Svf.Setup = .{},
last: [2]Pair = @splat(both(1)),
steady: Pair = both(0),
creep: f32 = 0,
env: f32 = 0,

pub fn init(alloc: std.mem.Allocator, _: f32) !Wolverine {
    _ = studio.curves();
    return .{ .past = try .init(alloc, d.Twice.delay + 1) };
}
pub fn deinit(s: *Wolverine, alloc: std.mem.Allocator) void {
    s.past.deinit(alloc);
}
pub fn begin(s: *Wolverine, p: Reader(info.params), c: *const Clock) void {
    s.route = @fromBackingInt(@intCast(p.pick("ROUTE")));
    inline for (.{ " A", " B" }, 0..) |n, i| {
        const k = &s.cores[i];
        k.cell = @fromBackingInt(@intCast(p.pick("CELL" ++ n)));
        k.threshold = p.get("THRESH" ++ n);
        k.ratio = p.get("RATIO" ++ n);
        k.automatic = k.cell == .optical;
        k.pace(p.part("QUICK" ++ n), p.part("BACK" ++ n), c.rate);
        s.hear[i] = p.pick("HEARS" ++ n);
        const db = p.get("DB" ++ n);
        s.levels[i] = if (db <= -60) 0 else d.linear(db);
        const to = p.pick("SIDE TO");
        s.takes[i] = c.sided and (to == 0 or to == i + 1);
    }
    s.rates = .{ d.reach(8, c.rate), d.reach(35, c.rate) };
    s.link = p.part("LINK");
    s.direct = p.part("DRY");
    s.color = p.part("COLOR");
    s.key_setup = .init(.high, p.get("KEY CUT"), std.math.sqrt1_2, 0, c.rate);
    const a = s.cores[0].most();
    const b = s.cores[1].most();
    const lost = switch (s.route) {
        .chain, .together => a + b,
        .beside => @min(a, b),
        .deeper => @max(a, b),
    };
    s.gain = d.linear(p.get("GAIN DB") + if (p.on("MAKEUP")) 0.4 * lost else 0);
    s.creep = d.corner(4, c.rate);
}
/// How loud a sound is for one of the two, on each side.
fn level(s: *Wolverine, i: usize, x: Pair, cv: f32) Pair {
    const key = s.key[i].tick(&s.key_setup, x);
    const heard = switch (s.hear[i]) {
        0 => @abs(key),
        // A sine is 3 dB lower here than its peaks, and the average nearly 4.
        1 => blk: {
            s.slow[i] += (key * key - s.slow[i]) * both(s.rates[0]);
            break :blk @sqrt(@max(both(0), s.slow[i]) * both(2));
        },
        else => blk: {
            s.slow[i] += (@abs(key) - s.slow[i]) * both(s.rates[1]);
            break :blk s.slow[i] * both(std.math.pi / 2.0);
        },
    };
    return .{ d.decibels(heard[0]) - cv * 24, d.decibels(heard[1]) - cv * 24 };
}
/// Lets one of them listen, and returns its gain in both halves of the frame.
fn listen(s: *Wolverine, i: usize, x: Pair, side: Pair, cv: f32) [2]Pair {
    const l = s.level(i, if (s.takes[i]) side else x, cv);
    const top = @max(l[0], l[1]);
    const k = &s.cores[i];
    k.follow(0, l[0] + (top - l[0]) * s.link);
    k.follow(1, l[1] + (top - l[1]) * s.link);
    const now = Pair{ d.linear(-k.cut[0]), d.linear(-k.cut[1]) };
    defer s.last[i] = now;
    return .{ (s.last[i] + now) * both(0.5), now };
}
fn bend(s: *const Wolverine, i: usize, g: Pair, x: Pair) Pair {
    return Core.part(.{ .cell = s.cores[i].cell, .gain = g, .color = s.color, .all_in = false }, x) * both(s.levels[i]);
}
pub fn tick(s: *Wolverine, in: Pair, side: Pair, cv: f32) Pair {
    s.past.push(in);
    const x = s.twice.rise(in);
    const a = s.listen(0, in, side, cv);
    var y: [2]Pair = undefined;
    switch (s.route) {
        .chain => {
            const mid = [2]Pair{ s.bend(0, a[0], x[0]), s.bend(0, a[1], x[1]) };
            // The second one hears what the first one leaves.
            const b = s.listen(1, mid[1], side, cv);
            y = .{ s.bend(1, b[0], mid[0]), s.bend(1, b[1], mid[1]) };
        },
        .beside => {
            const b = s.listen(1, in, side, cv);
            for (&y, x, a, b) |*o, v, ga, gb| o.* = s.bend(0, ga, v) + s.bend(1, gb, v);
        },
        .together, .deeper => {
            const b = s.listen(1, in, side, cv);
            for (&y, x, a, b) |*o, v, ga, gb| o.* = s.bend(0, if (s.route == .together) ga * gb else @min(ga, gb), v);
        },
    }
    const cuts = [2]f32{ @max(s.cores[0].cut[0], s.cores[0].cut[1]), @max(s.cores[1].cut[0], s.cores[1].cut[1]) };
    s.env = @min(1, (if (s.route == .chain or s.route == .together) cuts[0] + cuts[1] else @max(cuts[0], cuts[1])) / 24);
    var out = s.twice.fall(y);
    s.steady += (out - s.steady) * both(s.creep);
    out -= s.steady;
    return out * both(s.gain) + s.past.tap(d.Twice.delay) * both(s.direct);
}
pub fn behind(_: Reader(info.params), _: f32) u32 {
    return d.Twice.delay;
}
