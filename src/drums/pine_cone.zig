//! Pine Cone: things that are shaken, scraped or tipped over. After Perry Cook's
//! idea nobody follows the single beads. A shake puts something in, the beads use
//! it up, and as long as there is some left they hit at random, each time as hard as
//! what is left. What they hit rings: a gourd, a skin of beads, small bells, or
//! tubes that each have a pitch.
const std = @import("std");
const Control = @import("control.zig");
const share = Control.share;
const w = @import("tones.zig");
const Self = @This();

pub const Thing = enum(i32) { maraca, shaker, cabasa, tambourine, sleigh, guiro, rain, chimes };
pub const Parameters = struct {
    thing: Thing = .shaker,
    beads: f64 = 100,
    size: f64 = 1,
    move: f64 = 0.06,
    back: f64 = 0.3,
    settle: f64 = 0.12,
    ring: f64 = 0.5,
    hard: f64 = 0.5,
    spread: f64 = 0.4,
    level: f64 = 0.8,
};
pub const controls = [_]Control{
    .{ .field = "thing", .name = "THING", .labels = &.{ "Maraca", "Shaker", "Cabasa", "Tambour", "Sleigh", "Guiro", "Rain", "Chimes" }, .initial = 1 },
    .{ .field = "beads", .name = "BEADS", .min = 2, .max = 2000, .initial = 100, .per = 1, .log = true },
    .{ .field = "size", .name = "SIZE", .min = 25, .max = 400, .initial = 100, .log = true },
    .{ .field = "move", .name = "MOVE MS", .min = 2, .max = 4000, .initial = 60, .per = 1000, .log = true },
    share("back", "BACK", 30),
    .{ .field = "settle", .name = "SETTLE", .min = 5, .max = 4000, .initial = 120, .per = 1000, .log = true },
    share("ring", "RING", 50),
    share("hard", "HARD", 50),
    share("spread", "SPREAD", 40),
    share("level", "LEVEL", 80),
};
/// What the beads hit: the pitches in it and how long they ring, in seconds. If it
/// is `one` of them at a time, every hit picks its own.
const Body = struct { hz: []const f32, ring: f32, one: bool = false, bare: f32 = 0 };
fn body(thing: Thing) Body {
    return switch (thing) {
        .maraca => .{ .hz = &.{ 2900, 4700 }, .ring = 0.006, .bare = 0.1 },
        .shaker => .{ .hz = &.{ 5200, 8200, 3100 }, .ring = 0.0025, .bare = 0.35 },
        .cabasa => .{ .hz = &.{ 3100, 6400, 9300 }, .ring = 0.0012, .bare = 0.6 },
        .tambourine => .{ .hz = &.{ 2350, 5630, 8150, 6900, 9700 }, .ring = 0.12, .one = true, .bare = 0.12 },
        .sleigh => .{ .hz = &.{ 2510, 5310, 6480, 8290, 9760, 3420, 4400 }, .ring = 0.35, .one = true },
        .guiro => .{ .hz = &.{ 2450, 3900, 1300 }, .ring = 0.008, .bare = 0.15 },
        .rain => .{ .hz = &.{ 1900, 2700, 3600, 4900, 6100, 7300, 1400, 8600 }, .ring = 0.01, .one = true, .bare = 0.05 },
        .chimes => .{ .hz = &.{ 1318, 1480, 1661, 1976, 2217, 2637, 2960, 3322 }, .ring = 2.6, .one = true },
    };
}
const n = 8;

parameters: Parameters = .{},
rate: f32 = 48000,
tones: w.Tones(n) = .{},
many: usize = 1,
about: Body = body(.shaker),
/// What the shake has put in, how far it is, and how strong it was.
has: f32 = 0,
at: f32 = 1,
strength: f32 = 0,
playing: bool = false,
/// The ridges of a guiro that have gone by.
ridge: f32 = 0,
/// The hit that is heard at the moment, and what rounds it.
grain: f32 = 0,
soft: [2]f32 = @splat(0),
seed: u32 = 0x5bd1e9,

pub fn prepare(s: *Self, rate: f64) void {
    s.rate = if (rate > 0) @floatCast(rate) else 48000;
    s.shape();
    s.reset();
}
pub fn setParameters(s: *Self, p: Parameters) void {
    if (std.meta.eql(p, s.parameters)) return;
    s.parameters = p;
    s.shape();
}
fn part(x: f64) f32 {
    return @floatCast(std.math.clamp(x, 0, 1));
}
fn shape(s: *Self) void {
    const p = &s.parameters;
    s.about = body(p.thing);
    s.many = s.about.hz.len;
    const size: f32 = @floatCast(std.math.clamp(p.size, 0.1, 10));
    const ring = s.about.ring * std.math.pow(f32, 16, part(p.ring) - 0.5);
    var l: [n]f32 = @splat(0);
    var r: [n]f32 = @splat(0);
    for (0..n) |k| {
        s.tones.keep[k] = 0;
        if (k >= s.many) continue;
        const hz = @min(s.about.hz[k] / size, 0.45 * s.rate);
        s.tones.speed[k] = std.math.tau * hz / s.rate;
        s.tones.keep[k] = w.left(ring * @sqrt(s.about.hz[0] / s.about.hz[k]), s.rate);
        const aside = part(p.spread) * (2 * w.fixed(7 * k + 2) - 1);
        l[k] = @min(1, 1 - aside);
        r[k] = @min(1, 1 + aside);
    }
    s.tones.left = l;
    s.tones.right = r;
    s.tones.bend(1);
}
pub fn trigger(s: *Self, velocity: f64) void {
    s.strength = @floatCast(std.math.clamp(velocity, 0, 1));
    s.at = 0;
    s.ridge = 0;
    s.playing = true;
}
/// How fast the hand moves, there, and then back a little later.
fn hand(s: *const Self, move: f32) f32 {
    const x = s.at / move;
    if (x < 1) return @sin(std.math.pi * x);
    if (x >= 1.4 and x < 2.4) return part(s.parameters.back) * @sin(std.math.pi * (x - 1.4));
    return 0;
}
pub fn next(s: *Self) [2]f64 {
    if (!s.playing) return @splat(0);
    const p = &s.parameters;
    const move: f32 = @floatCast(std.math.clamp(p.move, 0.001, 10));
    const settle: f32 = @floatCast(std.math.clamp(p.settle, 0.002, 10));
    const beads: f32 = @floatCast(std.math.clamp(p.beads, 1, 4000));
    const speed = s.hand(move) * s.strength;
    s.at += 1 / s.rate;
    // It follows the hand at once, and settles by itself.
    s.has = @max(speed, s.has * w.left(settle, s.rate));
    var hit: f32 = 0;
    if (p.thing == .guiro) {
        // The stick falls from ridge to ridge, as fast as the hand goes.
        const before = s.ridge;
        s.ridge += beads * speed / @max(0.05, s.strength) * std.math.pi / 2 / (move * s.rate);
        if (@floor(s.ridge) != @floor(before)) hit = s.has * (0.75 + 0.25 * w.chance(&s.seed));
    } else {
        // Few beads are heard one by one, many as a rush.
        const often = beads * 9 * @sqrt(s.has) / s.rate;
        if (often < 0.5) {
            if (w.chance(&s.seed) < often) hit = s.has * (0.3 + 0.7 * w.chance(&s.seed));
        } else hit = s.has * @sqrt(often) * 0.7 * w.chance(&s.seed);
        // Together they are louder than one, but not by as many times.
        hit *= @min(1, 3.2 / @sqrt(@sqrt(beads)));
    }
    const hard = part(p.hard);
    s.grain = @max(hit, s.grain * w.left(0.012 * std.math.pow(f32, 0.1, hard), s.rate));
    const cut = 1 - @exp(-std.math.tau * @min(0.45, (1500 * std.math.pow(f32, 14, hard)) / s.rate));
    var push: [n]f32 = @splat(0);
    var bare: [2]f32 = undefined;
    for (&bare, &s.soft) |*b, *soft| {
        soft.* += (w.noise(&s.seed) * s.grain * @sqrt(s.rate / 48000) - soft.*) * cut;
        b.* = soft.* * s.about.bare;
    }
    if (s.about.one) {
        // A single knock on one of them.
        if (hit > 0) push[@intFromFloat(w.chance(&s.seed) * @as(f32, @floatFromInt(s.many)))] = hit * (0.35 + 0.65 * hard);
    } else for (push[0..s.many], 0..) |*x, k| {
        // Shorter tones need more to be as loud.
        x.* = s.soft[k & 1] * (1 - s.tones.keep[k]) * 5;
    }
    s.tones.hit = push;
    s.tones.tick(1);
    const out = s.tones.heard();
    if (s.at > 2.4 * move and s.has < 0.0002 and s.grain < 0.0001 and s.tones.energy() < 0.0000001) {
        s.tones.quiet();
        s.playing = false;
    }
    const level: f32 = @floatCast(p.level);
    return .{ level * (out[0] + bare[0]), level * (out[1] + bare[1]) };
}
pub fn reset(s: *Self) void {
    s.tones.quiet();
    s.has = 0;
    s.at = 1;
    s.ridge = 0;
    s.grain = 0;
    s.soft = @splat(0);
    s.seed = 0x5bd1e9;
    s.playing = false;
}
pub fn isActive(s: *const Self) bool {
    return s.playing;
}
