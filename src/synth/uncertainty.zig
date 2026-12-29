//! Dandelion: random voltages, after the Source of Uncertainty that Don Buchla
//! built and the random samplers that came after it. At each tick of its clock
//! it has a new value, in steps and also gliding, it wanders all the time, and
//! it lets ticks through or holds them back. It can keep a stretch of what it
//! made and go round it, changing a little at a time. The same seed always
//! gives the same numbers.
const std = @import("std");
const m = @import("math.zig");
const Uncertainty = @This();

pub const Scale = enum { off, chromatic, major, minor, pentatonic, fifths, octaves };
pub const scale_names = [_][]const u8{ "Off", "Chromatic", "Major", "Minor", "Pentatonic", "Fifths", "Octaves" };
/// The longest stretch that is kept.
pub const longest = 16;
const moment = 0.001;

pub const Params = struct {
    /// How far from the middle the values go, 0 to 1.
    spread: f32 = 1,
    /// Towards the bottom or the top, -1 to 1.
    bias: f32 = 0,
    /// Which notes the steps may take.
    scale: Scale = .off,
    /// How high the steps reach, in octaves.
    range: f32 = 1,
    /// So many steps are kept and gone round. Below 2 every one is new.
    loop: u32 = 0,
    /// The share of kept steps that are replaced when they come round.
    change: f32 = 0,
    /// The share of a step that the gliding output takes to arrive.
    smooth: f32 = 1,
    /// The share of ticks that come out at the gate.
    chance: f32 = 0.5,
    /// Seconds per tick when the host supplies a synchronized clock.
    period: ?f32 = null,
    seed: u32 = 1,
};
pub const Out = struct {
    stepped: f32,
    smooth: f32,
    /// -1 to 1, on its own, at any speed of the clock.
    walk: f32,
    gate: bool,
};

state: u32 = 0,
/// Which seed `state` came from.
seeded: ?u32 = null,
memory: [longest]f32 = undefined,
/// How many places of the memory have a value.
filled: u32 = 0,
at: u32 = 0,
target: f32 = 0,
glide: f64 = 0,
walk: f32 = 0,
/// Time since the walk last moved.
slice: f32 = 0,
/// The noise that pushes the walk, smoothed once, so that it bends and does not
/// jitter.
push: f32 = 0,
through: bool = false,
/// Seconds since the last tick, and between the last two.
since: f64 = 0,
period: f32 = 0.25,
started: bool = false,

pub fn restart(u: *Uncertainty, seed: u32) void {
    u.* = .{ .state = seed *% 2654435761 +% 1, .seeded = seed };
}

/// Where a value between 0 and 1 comes to lie.
fn shaped(p: *const Params, x: f32) f32 {
    const y = 0.5 + (x - 0.5) * m.clamp(p.spread, 0, 1);
    const b = m.clamp(p.bias, -1, 1);
    return m.clamp(y + b * (if (b > 0) 1 - y else y), 0, 1);
}
/// In octaves above the note that it starts from.
fn pitched(p: *const Params, x: f32) f32 {
    const up = x * p.range;
    const steps: []const u8 = switch (p.scale) {
        .off => return up,
        .chromatic => &.{ 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11 },
        .major => &.{ 0, 2, 4, 5, 7, 9, 11 },
        .minor => &.{ 0, 2, 3, 5, 7, 8, 10 },
        .pentatonic => &.{ 0, 2, 4, 7, 9 },
        .fifths => &.{ 0, 7 },
        .octaves => &.{0},
    };
    // As many steps in every octave as the scale has, each as likely.
    const n: f32 = @floatFromInt(steps.len);
    const k: u32 = @intFromFloat(@round(@max(0, up) * n));
    return @as(f32, @floatFromInt(k / steps.len)) + @as(f32, @floatFromInt(steps[k % steps.len])) / 12;
}
fn step(u: *Uncertainty, p: *const Params) void {
    const length = @min(p.loop, longest);
    var x: f32 = undefined;
    if (length < 2) {
        x = m.unit(&u.state);
        // What has just been heard is there when a loop begins.
        u.memory[u.at % longest] = x;
        u.filled = @min(longest, u.filled + 1);
        u.at = (u.at + 1) % longest;
    } else {
        const i = u.at % length;
        if (i >= u.filled or m.unit(&u.state) < p.change) {
            u.memory[i] = m.unit(&u.state);
            u.filled = @max(u.filled, i + 1);
        }
        x = u.memory[i];
        u.at = (i + 1) % length;
    }
    u.target = shaped(p, x);
    u.through = m.unit(&u.state) < p.chance;
}

/// `tick` is true in the frame in which the clock ticks.
pub fn next(u: *Uncertainty, p: *const Params, tick: bool, rate: f32) Out {
    if (u.seeded != p.seed) u.restart(p.seed);
    u.since += 1 / @as(f64, rate);
    if (tick) {
        if (u.started) u.period = m.clamp(@floatCast(u.since), 0.001, 8) else {
            // The first step has nowhere to glide from.
            u.step(p);
            u.glide = u.target;
        }
        if (u.started) u.step(p);
        u.started = true;
        u.since = 0;
    }
    const period = p.period orelse u.period;
    const time = period * m.clamp(p.smooth, 0, 1);
    const gap = u.target - u.glide;
    const most = if (time > 0) 1 / (@as(f64, time) * rate) else 1;
    u.glide += std.math.clamp(gap, -most, most);
    // A walk that is drawn back to the middle, at about the speed of the clock.
    // It is moved every thousandth of a second, so that it wanders alike at
    // every sample rate.
    u.slice += 1 / rate;
    if (u.slice >= moment) {
        u.slice -= moment;
        const pull = 1 / @max(0.02, period);
        u.push += (m.bipolar(&u.state) - u.push) * @min(1, pull * 4 * moment);
        u.walk += -u.walk * pull * 0.5 * moment + u.push * @sqrt(0.75 * pull * moment);
    }
    u.walk = m.clamp(u.walk, -1, 1);
    return .{
        .stepped = if (u.started) pitched(p, u.target) else 0,
        .smooth = @floatCast(u.glide * p.range),
        .walk = u.walk * m.clamp(p.spread, 0, 1),
        .gate = u.through and u.since < period * 0.5,
    };
}
