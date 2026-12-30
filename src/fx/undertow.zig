//! Drawn Ducker: pulls a sound down and lets it come up again along a curve that you
//! draw, as a bass gives way to a kick. The curve starts with the beat of the song,
//! with every hit of another sound, or with a gate. It can take only the bass
//! along, or only what lies in the middle, so that the rest does not pump. Looking
//! ahead, it is down before the hit arrives.
const std = @import("std");
const d = @import("dsp.zig");
const Pair = d.Pair;
const both = d.both;
const Clock = d.Clock;
const Reader = d.Reader;
const Undertow = @This();

pub const most = 16;
/// Where the drawn curve begins among the settings.
pub const first = 11;
const usual = [most]i32{ 0, 2, 8, 20, 36, 52, 66, 77, 86, 92, 96, 99, 100, 100, 100, 100 };
const aheads = [_]f32{ 0, 2, 5, 10 };

pub const info = d.Info{ .name = "Drawn Ducker", .what = "Drawn ducking", .words = "sidechain ducking pump kick bass volume shaper curve trigger midi lfotool kickstart gate", .side = "Side", .cv = "Gate", .whole = true, .env = "Curve", .mix = 100, .params = &([_]d.Param{
    d.choice("START", &.{ "Beat", "Side hits", "Gate" }, 0),                                                                  d.choice("EVERY", &d.length_names, 8),
    d.choice("LASTS", &([_][]const u8{"In ms"} ++ d.length_names), 9),                                                        d.curved("TIME MS", 20, 4000, 350),
    d.tenths("DEPTH DB", 0, 600, 240),                                                                                        d.choice("ON", &.{ "All", "Below HZ", "Above HZ" }, 0),
    d.curved("HZ", 40, 8000, 180),                                                                                            d.choice("SIDES", &.{ "Both", "Middle", "Edges" }, 0),
    d.fine("SOFT MS", 1, 500, 20),                                                                                            d.tenths("SENSE DB", -600, 0, -240),
    .{ .name = "AHEAD", .max = aheads.len - 1, .initial = 0, .labels = &.{ "Off", "2 ms", "5 ms", "10 ms" }, .fixed = true },
} ++ blk: {
    var a: [most]d.Param = undefined;
    for (&a, usual, 1..) |*x, v, n| x.* = .{ .name = std.fmt.comptimePrint("S {d}", .{n}), .initial = v, .hidden = true };
    break :blk a;
}) };

line: d.Line,
start: usize = 0,
every: f64 = 1,
beats: f64 = 0,
step: f64 = 0,
/// How far along the curve it is, and how far a frame goes.
place: f32 = 1,
pace: f32 = 0,
values: [most]f32 = @splat(1),
depth: f32 = 0,
on: usize = 0,
sides: usize = 0,
near: f32 = 1,
value: f32 = 1,
sense: f32 = 1,
peak: f32 = 0,
fall: f32 = 0,
slow: f32 = 0,
slows: f32 = 0,
/// Frames until another hit may count.
wait: u32 = 0,
pause: u32 = 0,
high: bool = false,
look: u32 = 0,
low: [2]d.Svf = @splat(.{}),
rest: [2]d.Svf = @splat(.{}),
setups: [2]d.Svf.Setup = @splat(.{}),
env: f32 = 1,
/// Which part of the curve is on, for the panel.
shown: std.atomic.Value(u32) = .init(0),

pub fn init(alloc: std.mem.Allocator, rate: f32) !Undertow {
    return .{ .line = try .init(alloc, rate * 0.011) };
}
pub fn deinit(s: *Undertow, alloc: std.mem.Allocator) void {
    s.line.deinit(alloc);
}
pub fn begin(s: *Undertow, p: Reader(info.params), c: *const Clock) void {
    s.start = p.pick("START");
    s.every = d.lengths[p.pick("EVERY")];
    const lasts = p.pick("LASTS");
    const seconds = if (lasts == 0) p.get("TIME MS") / 1000 else d.lengths[lasts - 1] * 60 / @max(1, c.tempo);
    s.pace = 1 / (seconds * c.rate);
    s.step = c.tempo / 60 / c.rate;
    if (c.playing) s.beats = c.position;
    for (&s.values, p.v[first..][0..most]) |*v, x| v.* = x * 0.01;
    s.depth = p.get("DEPTH DB");
    s.on = p.pick("ON");
    s.sides = p.pick("SIDES");
    s.near = d.reach(p.get("SOFT MS"), c.rate);
    s.sense = p.gain("SENSE DB");
    s.fall = 1 - d.reach(12, c.rate);
    s.slows = d.reach(60, c.rate);
    s.pause = @intFromFloat(0.05 * c.rate);
    s.look = ahead(p, c.rate);
    s.setups = .{ .init(.low, p.get("HZ"), std.math.sqrt1_2, 0, c.rate), .init(.high, p.get("HZ"), std.math.sqrt1_2, 0, c.rate) };
    s.shown.store(@intFromFloat(@min(1, s.place) * (most - 1)), .monotonic);
}
fn ahead(p: Reader(info.params), rate: f32) u32 {
    return @intFromFloat(@round(aheads[p.pick("AHEAD")] * rate / 1000));
}
/// How high the curve is at a place from 0 to 1. After its end it stays up.
pub fn curve(values: *const [most]f32, place: f32) f32 {
    if (place >= 1) return 1;
    const x = place * most;
    const i: usize = @intFromFloat(x);
    const next = if (i + 1 < most) values[i + 1] else 1;
    return values[i] + (next - values[i]) * (x - @floor(x));
}
pub fn tick(s: *Undertow, in: Pair, side: Pair, cv: f32) Pair {
    switch (s.start) {
        0 => {
            const turn = @mod(s.beats, s.every);
            s.beats += s.step;
            // Where it is follows from the beat, wherever the song begins.
            s.place = @floatCast(turn / @max(1e-9, s.step) * s.pace);
        },
        1 => {
            const now = d.loudest(side);
            s.peak = @max(now, s.peak * s.fall);
            s.slow += (s.peak - s.slow) * s.slows;
            if (s.wait > 0) s.wait -= 1 else if (s.peak > s.sense and s.peak > 1.6 * s.slow) {
                s.place = 0;
                s.wait = s.pause;
            }
        },
        else => {
            const now = cv >= 0.5;
            if (now and !s.high) s.place = 0;
            s.high = now;
        },
    }
    const want = curve(&s.values, s.place);
    if (s.start != 0) s.place = @min(1, s.place + s.pace);
    s.value += (want - s.value) * s.near;
    s.env = s.value;
    s.line.push(in);
    var x = s.line.tap(s.look);
    const g = if (s.depth >= 60) s.value * s.value else d.linear((s.value - 1) * s.depth);
    var gain = both(g);
    // With the middle and the edges apart, only one of the two moves.
    if (s.sides > 0) {
        x = Pair{ (x[0] + x[1]) * 0.5, (x[0] - x[1]) * 0.5 };
        gain = if (s.sides == 1) .{ g, 1 } else .{ 1, g };
    }
    if (s.on > 0) {
        const low = s.low[1].tick(&s.setups[0], s.low[0].tick(&s.setups[0], x));
        const high = s.rest[1].tick(&s.setups[1], s.rest[0].tick(&s.setups[1], x));
        x = if (s.on == 1) low * gain + high else low + high * gain;
    } else x *= gain;
    return if (s.sides > 0) .{ x[0] + x[1], x[0] - x[1] } else x;
}
pub fn dry(s: *const Undertow, _: Pair) Pair {
    return s.line.tap(s.look);
}
pub fn behind(p: Reader(info.params), rate: f32) u32 {
    return ahead(p, rate);
}
