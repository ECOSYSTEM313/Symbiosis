//! Ruby: stochastic synthesis, after Iannis Xenakis and his program GENDYN. A cycle is
//! nothing but a few points with lines between them. After each cycle, every point goes a
//! random step up or down and to one side, and turns around at the walls. So the wave is
//! never the same twice, and how wild the steps are decides between a tone and a storm.
const std = @import("std");
const m = @import("math.zig");
const Pair = m.Pair;
const Walk = @This();

pub const Chance = enum { even, cauchy, logistic, cosine, arcsine };
pub const Line = enum { straight, round, steps };
pub const Params = struct {
    chance: Chance = .cauchy,
    /// How much further than usual a step may go now and then.
    wild: f32 = 0.5,
    points: u32 = 12,
    line: Line = .straight,
    /// The steps up and down, and to the sides.
    height: f32 = 0.1,
    width: f32 = 0.05,
    /// How far a point may come from its place.
    room: f32 = 0.5,
    /// How far the note may wander with its points.
    loose: f32 = 0,
    /// Cycles between two steps.
    every: u32 = 1,
    /// The steps themselves go a random way, as in the later pieces.
    twice: bool = false,
    seed: u32 = 1,
    /// A new key begins with the same wave, or goes on with the one that is there.
    goes_on: bool = false,
    spread: f32 = 0,
};
pub const most = 24;

const Shape = struct { up: [most]f32 = @splat(0), long: [most]f32 = @splat(1) };
const Side = struct {
    now: Shape = .{},
    /// Where the first point goes next, known as the last line begins.
    next: Shape = .{},
    fast: Shape = .{ .long = @splat(0) },
    /// The line it is on, how far along, and how much of the cycle each one takes.
    at: u32 = 0,
    along: f32 = 0,
    whole: f32 = 1,
    seed: u32 = 1,
    count: u32 = 0,
    many: u32 = 0,

    fn begin(s: *Side, p: *const Params, seed: u32) void {
        s.* = .{ .seed = seed };
        s.many = std.math.clamp(p.points, 2, most);
        // The first few numbers of the generator resemble each other.
        for (0..8) |_| _ = m.random(&s.seed);
        for (0..most) |i| {
            s.now.up[i] = m.bipolar(&s.seed);
            s.now.long[i] = 1 + m.bipolar(&s.seed) * m.clamp(p.room, 0, 0.95) * 0.5;
        }
        s.next = s.now;
        s.measure(p);
    }
    fn measure(s: *Side, p: *const Params) void {
        var sum: f32 = 0;
        for (s.now.long[0..s.many]) |l| sum += l;
        const own = sum / m.fl(s.many);
        s.whole = sum / m.lerp(1, own, m.clamp(p.loose, 0, 1));
    }
    fn step(s: *Side, p: *const Params, height: f32) void {
        s.next = s.now;
        const n = std.math.clamp(p.points, 2, most);
        s.count += 1;
        if (s.count < @max(1, p.every)) return;
        s.count = 0;
        const room = m.clamp(p.room, 0, 0.95);
        for (0..n) |i| {
            s.next.up[i] = walk(s.now.up[i], &s.fast.up[i], height, p, &s.seed, -1, 1);
            s.next.long[i] = walk(s.now.long[i], &s.fast.long[i], p.width * room, p, &s.seed, 1 - room, 1 + room);
        }
    }
    /// The average over this frame, worked out exactly, so that a corner between two
    /// frames is heard where it is.
    fn tick(s: *Side, p: *const Params, height: f32, cycle: f32) f32 {
        var left = cycle * s.whole;
        const all = left;
        var sum: f32 = 0;
        // No more lines than two whole cycles have.
        for (0..2 * most) |_| {
            const long = s.now.long[s.at];
            const from = s.now.up[s.at];
            const last = s.at + 1 >= s.many;
            const to = if (last) s.next.up[0] else s.now.up[s.at + 1];
            const end = @min(1, s.along + left / long);
            sum += long * (area(p.line, from, to, end) - area(p.line, from, to, s.along));
            left -= (end - s.along) * long;
            s.along = end;
            if (end < 1) break;
            s.along = 0;
            s.at += 1;
            if (last) {
                s.at = 0;
                s.now = s.next;
                s.many = std.math.clamp(p.points, 2, most);
                s.measure(p);
            }
            if (s.at + 1 >= s.many) s.step(p, height);
            if (left <= 0) break;
        }
        return if (all > 0) sum / all else 0;
    }
};
/// What lies under a line from its beginning up to `u`.
fn area(line: Line, from: f32, to: f32, u: f32) f32 {
    return from * u + (to - from) * switch (line) {
        .straight => 0.5 * u * u,
        .round => 0.5 * u - @sin(m.pi * u) / m.tau,
        .steps => 0,
    };
}
/// From -1 to 1. Without `wild` all of them are even.
pub fn draw(chance: Chance, wild: f32, u: f32) f32 {
    const x = 2 * u - 1;
    const w = m.clamp(wild, 0, 1) * 0.995;
    if (w < 0.01) return x;
    return switch (chance) {
        .even => x,
        .cauchy => @tan(m.pi / 2.0 * w * x) / @tan(m.pi / 2.0 * w),
        .logistic => @log((1 + w * x) / (1 - w * x)) / @log((1 + w) / (1 - w)),
        .cosine => @log(@tan(m.pi / 4.0 * (1 + w * x))) / @log(@tan(m.pi / 4.0 * (1 + w))),
        .arcsine => @sin(m.pi / 2.0 * w * x) / @sin(m.pi / 2.0 * w),
    };
}
fn walk(x: f32, fast: *f32, size: f32, p: *const Params, seed: *u32, low: f32, high: f32) f32 {
    const by = draw(p.chance, p.wild, m.unit(seed)) * size;
    if (!p.twice) {
        fast.* = 0;
        return mirror(x + by, low, high);
    }
    fast.* = mirror(fast.* + by * 0.5, -size, size);
    return mirror(x + fast.*, low, high);
}
fn mirror(x: f32, low: f32, high: f32) f32 {
    if (high - low < 1e-6) return low;
    if (x >= low and x <= high) return x;
    return low + (high - low) * 0.5 * (1 + m.fold(2 * (x - low) / (high - low) - 1));
}

sides: [2]Side = @splat(.{}),
rest: Pair = @splat(0),
began: bool = false,

pub fn start(v: *Walk, p: *const Params) void {
    if (v.began and p.goes_on) return;
    for (&v.sides, 0..) |*s, i| s.begin(p, (p.seed *% 2 +% @as(u32, @intCast(i))) *% 0x9e3779b9 +% 0x1234567);
    v.rest = @splat(0);
    v.began = true;
}
/// `mod` makes the steps up and down larger.
pub fn tick(v: *Walk, p: *const Params, hz: f32, mod: f32, rate: f32) Pair {
    if (!v.began) v.start(p);
    const cycle = m.clamp(hz, 0.5, rate * 0.25) / rate;
    const height = m.clamp(p.height + (if (std.math.isFinite(mod)) mod else 0), 0, 1);
    const left = v.sides[0].tick(p, height, cycle);
    // The other side also walks while nobody hears it, so that the knob does not jump.
    const other = v.sides[1].tick(p, height, cycle);
    const x = Pair{ left, m.lerp(left, other, m.clamp(p.spread, 0, 1)) };
    v.rest += (x - v.rest) * m.both(m.tau * 8 / rate);
    return (x - v.rest) * m.both(0.7);
}
