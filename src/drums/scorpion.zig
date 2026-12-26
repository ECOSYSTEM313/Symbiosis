//! Scorpion: a drum from up to eight tones that fall and fade each in its own time, and
//! go through a wave folder together. Whether the tones are those of a string, a skin
//! or a piece of metal, how far they reach and how soon the upper ones are gone makes
//! a kick, a tom, a bell or a hat of it.
const std = @import("std");
const Control = @import("control.zig");
const share = Control.share;
const w = @import("tones.zig");
const Self = @This();

pub const Of = enum(i32) { string, skin, metal, glass, close };
pub const Wave = enum(i32) { sine, triangle, saw, square };
pub const Parameters = struct {
    pitch: f64 = 55,
    of: Of = .string,
    wave: Wave = .sine,
    tones: i32 = 4,
    reach: f64 = 0.4,
    decay: f64 = 0.35,
    high: f64 = 0.4,
    sweep: f64 = 0.45,
    fall: f64 = 0.03,
    fold: f64 = 0.25,
    noise: f64 = 0.1,
    click: f64 = 0.3,
    spread: f64 = 0.2,
    level: f64 = 0.8,
};
pub const controls = [_]Control{
    .{ .field = "pitch", .name = "PITCH HZ", .min = 20, .max = 4000, .initial = 55, .per = 1, .log = true },
    .{ .field = "of", .name = "TONES OF", .max = 4, .initial = 0, .labels = &.{ "String", "Skin", "Metal", "Glass", "Cluster" } },
    .{ .field = "wave", .name = "WAVE", .max = 3, .initial = 0, .labels = &.{ "Sine", "Triangle", "Saw", "Square" } },
    .{ .field = "tones", .name = "TONES", .min = 1, .max = most, .initial = 4 },
    share("reach", "REACH", 40),
    .{ .field = "decay", .name = "DECAY MS", .min = 10, .max = 6000, .initial = 350, .per = 1000, .log = true },
    share("high", "HIGH", 40),
    share("sweep", "SWEEP", 45),
    .{ .field = "fall", .name = "FALL MS", .min = 2, .max = 1000, .initial = 30, .per = 1000, .log = true },
    share("fold", "FOLD", 25),
    share("noise", "NOISE", 10),
    share("click", "CLICK", 30),
    share("spread", "SPREAD", 20),
    share("level", "LEVEL", 80),
};
const most = 8;
/// How far the tones lie above the first one.
const sets = [_][most]f32{
    .{ 1, 2, 3, 4, 5, 6, 7, 8 },
    .{ 1, 1.593, 2.136, 2.295, 2.653, 2.917, 3.156, 3.5 },
    .{ 1, 1.47, 2.31, 4.19, 5.13, 6.21, 7.41, 9.02 },
    .{ 1, 2.32, 4.25, 6.63, 9.38, 12.4, 15.8, 19.5 },
    .{ 1, 1.06, 1.12, 1.19, 1.26, 1.33, 1.41, 1.5 },
};

parameters: Parameters = .{},
rate: f32 = 48000,
phases: [most]f32 = @splat(0),
levels: [most]f32 = @splat(0),
keeps: [most]f32 = @splat(0),
ratios: [most]f32 = @splat(1),
louds: [most]f32 = @splat(0),
sides: [2][most]f32 = @splat(@splat(0)),
bend: f32 = 0,
bend_keep: f32 = 0,
click: f32 = 0,
click_keep: f32 = 0,
hiss: f32 = 0,
hiss_keep: f32 = 0,
velocity: f32 = 0,
seed: u32 = 0x51ab3c7,
before: [2]f32 = @splat(0),
rest: [2]f32 = @splat(0),
last: [2]f32 = @splat(0),
playing: bool = false,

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
    const decay: f32 = @floatCast(std.math.clamp(p.decay, 0.005, 10));
    const count: usize = @intCast(std.math.clamp(p.tones, 1, most));
    const reach = part(p.reach);
    var sum: f32 = 0;
    for (0..most) |i| {
        const n: f32 = @floatFromInt(i);
        s.ratios[i] = sets[@intCast(@backingInt(p.of))][i];
        // Down to nothing but the first one, or as far as all alike.
        const loud = if (i < count) std.math.pow(f32, @max(0.0001, reach), n * (1.3 - reach)) else 0;
        s.louds[i] = if (reach == 0 and i > 0) 0 else loud;
        sum += s.louds[i];
        // The upper ones are gone sooner, or last longer than the first.
        s.keeps[i] = w.left(decay * @exp2((part(p.high) - 0.6) * n * 0.9), s.rate);
        const pan = part(p.spread) * (if (i % 2 == 0) @as(f32, -1) else 1) * @min(1, n / 2);
        s.sides[0][i] = @min(1, 1 - pan);
        s.sides[1][i] = @min(1, 1 + pan);
    }
    for (&s.louds) |*l| l.* /= @sqrt(sum);
    s.bend_keep = w.left(@floatCast(3 * std.math.clamp(p.fall, 0.001, 2)), s.rate);
    s.click_keep = w.left(0.012, s.rate);
    s.hiss_keep = w.left(decay * (0.3 + part(p.high)), s.rate);
}
pub fn trigger(s: *Self, velocity: f64) void {
    s.velocity = @floatCast(std.math.clamp(velocity, 0, 1));
    @memset(&s.phases, 0);
    s.levels = s.louds;
    s.bend = 1;
    s.click = part(s.parameters.click) * s.velocity;
    s.hiss = part(s.parameters.noise);
    s.playing = true;
}
fn wave(kind: Wave, t: f32) f32 {
    return switch (kind) {
        .sine => @sin(std.math.tau * t),
        .triangle => 1 - 4 * @abs(@mod(t + 0.25, 1) - 0.5),
        .saw => 1.3 * (t - 0.5) * (1 - std.math.pow(f32, @abs(2 * t - 1), 24)),
        .square => std.math.clamp(6 * @sin(std.math.tau * t), -0.7, 0.7),
    };
}
/// Reflects between -1 and 1.
fn folded(x: f32) f32 {
    const y = 4 * (((x + 1) / 4) - @floor((x + 1) / 4));
    return if (y <= 2) y - 1 else 3 - y;
}
pub fn next(s: *Self) [2]f64 {
    if (!s.playing) return @splat(0);
    const p = &s.parameters;
    const pitch: f32 = @floatCast(std.math.clamp(p.pitch, 10, 8000));
    // Hard hits fall further and fold more.
    const hz = pitch * @exp2(5 * part(p.sweep) * (0.5 + 0.5 * s.velocity) * s.bend);
    const drive = 1 + 5 * part(p.fold) * part(p.fold) * (0.3 + 0.7 * s.velocity);
    var sum: [2]f32 = @splat(0);
    // Twice as often, for what the folder makes.
    for (0..2) |_| {
        var x: [2]f32 = @splat(0);
        for (0..most) |i| {
            if (s.levels[i] == 0) continue;
            const step = hz * s.ratios[i] / (2 * s.rate);
            s.phases[i] += @min(0.5, step);
            s.phases[i] -= @floor(s.phases[i]);
            if (step > 0.225) continue;
            const y = s.levels[i] * wave(p.wave, s.phases[i]);
            x[0] += y * s.sides[0][i];
            x[1] += y * s.sides[1][i];
        }
        for (&sum, x) |*a, y| a.* += 0.5 * if (drive > 1.001) folded(y * drive) * @min(1, 0.4 + 0.6 / drive + 0.4) else y;
    }
    var loudest: f32 = 0;
    for (&s.levels, s.keeps) |*l, k| {
        l.* *= k;
        if (l.* < 0.00002) l.* = 0;
        loudest = @max(loudest, l.*);
    }
    const hiss = w.noise(&s.seed) * s.hiss * 0.6;
    const click = w.noise(&s.seed) * s.click;
    s.bend *= s.bend_keep;
    s.click *= s.click_keep;
    s.hiss = if (s.hiss < 0.00002) 0 else s.hiss * s.hiss_keep;
    if (s.click < 0.00002) s.click = 0;
    const gain = @as(f32, @floatCast(p.level)) * s.velocity;
    var out: [2]f64 = undefined;
    for (&out, sum, &s.before, &s.rest, &s.last) |*o, x, *b, *rest, *last| {
        const y = gain * (0.5 * (x + b.*) + hiss) + click * 0.625 * @as(f32, @floatCast(p.level));
        b.* = x;
        // A folded wave that leans stands off centre.
        rest.* = y - last.* + (1 - std.math.tau * 8 / s.rate) * rest.*;
        last.* = y;
        o.* = rest.*;
    }
    if (loudest == 0 and s.hiss == 0 and s.click == 0 and @abs(s.rest[0]) + @abs(s.rest[1]) < 0.0001) {
        s.playing = false;
        s.last = @splat(0);
        s.rest = @splat(0);
        s.before = @splat(0);
    }
    return out;
}
pub fn reset(s: *Self) void {
    s.levels = @splat(0);
    s.phases = @splat(0);
    s.before = @splat(0);
    s.rest = @splat(0);
    s.last = @splat(0);
    s.bend = 0;
    s.click = 0;
    s.hiss = 0;
    s.seed = 0x51ab3c7;
    s.playing = false;
}
pub fn isActive(s: *const Self) bool {
    return s.playing;
}
