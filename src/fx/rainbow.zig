//! Tuned Bands: sixteen bands that ring, tuned to a chord, to the overtones of a note or to
//! what an ear tells apart. How loud each of them is, is drawn. The row of levels can
//! wander over the bands, and the bands can trade their loudness: what happens at the
//! bottom of a sound is then heard at its top, or what happens in a second sound.
const std = @import("std");
const d = @import("dsp.zig");
const Pair = d.Pair;
const both = d.both;
const Clock = d.Clock;
const Reader = d.Reader;
const Rainbow = @This();

pub const bands = 16;
pub const first = 12;
pub const Tuning = enum {
    bark,
    octaves,
    overtones,
    odd,
    major,
    minor,
    seventh,
    pentatonic,
    fifths,
    bells,
    pub const names = [_][]const u8{ "Ear", "Even", "Overtones", "Odd ones", "Major", "Minor", "Seventh", "Pentatonic", "Fifths", "Bells" };
};
const trade_names = [_][]const u8{ "Off", "Neighbors", "Mirror", "Upward", "Downward", "Halves" };
pub const info = d.Info{ .name = "Tuned Bands", .what = "Tuned bands", .words = "resonator bank filter bank buchla 296 spectral processor transfer vocoder smr rings chord bark serge resonant eq", .side = "Side", .cv = "Shift", .mix = 100, .params = &(knobs ++ levels) };
const knobs = [_]d.Param{
    d.choice("TUNED", &Tuning.names, 4), d.range("ROOT", 24, 72, 36),                                                            d.curved("RING MS", 5, 10000, 300), d.choice("TRADE", &trade_names, 0),
    d.knob("BY", 100),                   d.curved("SPEED MS", 2, 500, 25),                                                       d.range("SHIFT", -16, 16, 0),       d.choice("MOVE", &d.shapes, 0),
    d.knob("DEPTH", 0),                  .{ .name = "RATE HZ", .min = 1, .max = 2000, .initial = 25, .log = true, .digits = 2 }, d.knob("SPREAD", 40),               d.tenths("OUT DB", -240, 240, 0),
};
const levels = blk: {
    var a: [bands]d.Param = undefined;
    for (&a, 0..) |*p, i| p.* = .{ .name = std.fmt.comptimePrint("L {d}", .{i + 1}), .initial = 75, .hidden = true };
    break :blk a;
};
const bark = [bands]f32{ 60, 150, 250, 350, 450, 570, 700, 1000, 1370, 1850, 2500, 3400, 4800, 7000, 10500, 14500 };
const bells = [bands]f32{ 0.5, 1, 1.183, 1.506, 2, 2.514, 2.662, 3.011, 4.166, 5.433, 6.796, 8.215, 9.7, 11.2, 12.8, 14.4 };
/// Where a band stands, for a root as the number of a key.
pub fn place(tuning: Tuning, root: f32, i: usize) f32 {
    const low = 440 * @exp2((root - 69) / 12);
    const n: f32 = @floatFromInt(i);
    const steps: []const u8 = switch (tuning) {
        .bark => return bark[i] * @exp2((root - 36) / 12),
        .octaves => return low * @exp2(n / 2),
        .overtones => return low * (n + 1),
        .odd => return low * (2 * n + 1),
        .bells => return low * 2 * bells[i],
        .major => &.{ 0, 7, 12, 16 },
        .minor => &.{ 0, 7, 12, 15 },
        .seventh => &.{ 0, 7, 10, 15 },
        .pentatonic => &.{ 0, 2, 4, 7, 9 },
        .fifths => &.{ 0, 7 },
    };
    // Chords open upwards: the first four are wide, and the rest close.
    const wide = tuning == .major or tuning == .minor or tuning == .seventh;
    if (wide) {
        const close: [4]u8 = switch (tuning) {
            .major => .{ 19, 24, 28, 31 },
            .minor => .{ 19, 24, 27, 31 },
            else => .{ 19, 22, 27, 31 },
        };
        const half: f32 = if (i < 4) @floatFromInt(steps[i]) else blk: {
            const k = i - 4;
            const add: f32 = @floatFromInt(k / 3 * 12);
            break :blk @as(f32, @floatFromInt(close[k % 3])) + add;
        };
        return low * @exp2(half / 12);
    }
    return low * @exp2((@as(f32, @floatFromInt(steps[i % steps.len])) + 12 * @as(f32, @floatFromInt(i / steps.len))) / 12);
}
/// Whose loudness a band gets.
pub fn giver(trade: usize, i: usize) usize {
    return switch (trade) {
        1 => i ^ 1,
        2 => bands - 1 - i,
        3 => (i + bands - 4) % bands,
        4 => (i + 4) % bands,
        5 => (i + bands / 2) % bands,
        else => i,
    };
}

own: [bands]d.Svf = @splat(.{}),
other: [bands]d.Svf = @splat(.{}),
setups: [bands]d.Svf.Setup = @splat(.{}),
/// The sound of a tone that is held is as loud as that of noise.
lift: [bands]f32 = @splat(1),
sizes: [2][bands]f32 = @splat(@splat(0)),
gains: [bands]Pair = @splat(both(0)),
goals: [bands]Pair = @splat(both(0)),
drawn: [bands]f32 = @splat(0),
trade: usize = 0,
by: f32 = 1,
follow: f32 = 0,
shift: f32 = 0,
shape: usize = 0,
depth: f32 = 0,
lfo: d.Lfo = .{},
spread: f32 = 0,
sided: bool = false,
out: f32 = 1,
turn: u8 = 0,
known: [4]f32 = @splat(-1),
/// How far the row has wandered, for the panel, in hundredths of a band.
shown: std.atomic.Value(i32) = .init(0),
const pace = 16;

pub fn begin(s: *Rainbow, p: Reader(info.params), c: *const Clock) void {
    const now = [4]f32{ @floatFromInt(p.pick("TUNED")), p.get("ROOT"), p.get("RING MS"), c.rate };
    if (!std.mem.eql(f32, &now, &s.known)) for (&s.setups, &s.lift, 0..) |*setup, *lift, i| {
        const hz = std.math.clamp(place(@fromBackingInt(@intCast(p.pick("TUNED"))), p.get("ROOT"), i), 20, 0.45 * c.rate);
        const q = std.math.clamp(std.math.pi * hz * p.get("RING MS") * 0.001 / 6.9078, 0.7, 2000);
        setup.* = .init(.band, hz, q, 0, c.rate);
        lift.* = std.math.pow(f32, q, 0.3);
    };
    s.known = now;
    inline for (&s.drawn, 0..) |*l, i| {
        const x = p.part(std.fmt.comptimePrint("L {d}", .{i + 1}));
        l.* = x * x * 1.78;
    }
    s.trade = p.pick("TRADE");
    s.by = p.part("BY");
    s.follow = d.reach(p.get("SPEED MS"), c.rate);
    s.shift = p.get("SHIFT");
    s.shape = p.pick("MOVE");
    s.depth = p.part("DEPTH");
    s.lfo.begin(c, p.get("RATE HZ"), 0);
    s.spread = p.part("SPREAD");
    s.sided = c.sided;
    s.out = p.gain("OUT DB");
}
/// Whose loudness counts, and where the row of levels stands now.
fn weigh(s: *Rainbow, cv: f32) void {
    const moved = s.shift + cv * 8 + s.depth * 8 * s.lfo.at(s.shape, 0);
    s.shown.store(@intFromFloat(moved * 100), .monotonic);
    const giving = &s.sizes[if (s.sided) 1 else 0];
    for (&s.goals, 0..) |*g, i| {
        const at = @mod(@as(f32, @floatFromInt(i)) - moved, bands);
        const k: usize = @min(bands - 1, @as(usize, @intFromFloat(at)));
        const t = at - @floor(at);
        var level = s.drawn[k] + (s.drawn[(k + 1) % bands] - s.drawn[k]) * t;
        if (s.trade > 0 or s.sided) {
            const change = giving[giver(s.trade, i)] / (s.sizes[0][i] + 1e-4);
            level *= 1 + (@min(change, 30) - 1) * s.by;
        }
        const pan = s.spread * (if (i % 2 == 0) @as(f32, -1) else 1) * @min(1, 0.4 + @as(f32, @floatFromInt(i)) / 8);
        g.* = Pair{ @min(1, 1 - pan), @min(1, 1 + pan) } * both(level * s.lift[i] * s.out * 0.5);
    }
}
pub fn tick(s: *Rainbow, x: Pair, side: Pair, cv: f32) Pair {
    if (s.turn == 0) s.weigh(cv);
    s.turn = (s.turn + 1) % pace;
    s.lfo.next();
    const trades = s.trade > 0 or s.sided;
    var y = both(0);
    for (&s.own, &s.setups, &s.gains, s.goals, &s.sizes[0]) |*f, *setup, *g, goal, *size| {
        const v = f.tick(setup, x);
        g.* += (goal - g.*) * both(0.02);
        y += v * g.*;
        if (trades) size.* += (d.loudest(v) - size.*) * s.follow;
    }
    if (s.sided) for (&s.other, &s.setups, &s.sizes[1]) |*f, *setup, *size| {
        size.* += (d.loudest(f.tick(setup, side)) - size.*) * s.follow;
    };
    return d.limit(y, 8);
}
