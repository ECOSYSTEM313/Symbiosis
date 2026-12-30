//! Razorbill: metal, wood and lasers from two sines and a folder.
//!
//! One sine moves the pitch of the other, in hertz and through zero: where it asks for
//! less than nothing, the wave turns back. So the middle of the sound stays in tune,
//! which it does not when the pitch is moved in octaves. Then comes a folder, whose own
//! envelope lets the hit begin bright. The first sine can also move itself, through the
//! mean of its last two values, which keeps it from hunting.
//!
//! All of it runs at twice the rate.
const std = @import("std");
const Control = @import("control.zig");
const math = @import("math.zig");
const x = @import("strike.zig");
const Razorbill = @This();

pub const Way = enum(i32) { through_zero, phase };
pub const Parameters = struct {
    way: Way = .through_zero,
    pitch: f64 = 180,
    sweep: f64 = 0.8,
    fall: f64 = 0.05,
    decay: f64 = 0.45,
    ratio: f64 = 1.62,
    index: f64 = 0.55,
    short: f64 = 0.16,
    feedback: f64 = 0.1,
    fold: f64 = 0.3,
    lean: f64 = 0.15,
    level: f64 = 0.8,
};
pub const controls = [_]Control{
    x.choice("way", "WAY", &.{ "Through 0", "Phase" }),
    x.pitch(25, 2000, 180),
    x.octaves("sweep", "SWEEP", -300, 500, 80),
    x.time("fall", "FALL MS", 3, 1500, 50),
    x.time("decay", "DECAY MS", 20, 5000, 450),
    .{ .field = "ratio", .name = "RATIO", .min = 10, .max = 1600, .initial = 162, .digits = 2, .log = true },
    x.percent("index", "INDEX", 55),
    x.time("short", "INDEX MS", 3, 3000, 160),
    x.percent("feedback", "FEEDBACK", 10),
    x.percent("fold", "FOLD", 30),
    x.percent("lean", "LEAN", 15),
    x.level,
};
parameters: Parameters = .{},
rate: f64 = 48000,
tuned: f64 = 1,
tail: x.Tail = .{},
phases: [2]f64 = @splat(0),
past: [2]f64 = @splat(0),
env: f64 = 0,
env_keep: f64 = 0,
drop: f64 = 0,
drop_keep: f64 = 0,
bright: f64 = 0,
bright_keep: f64 = 0,
halve: x.Halve = .{},
steady: x.Pole = .{},
velocity: f64 = 0,

pub fn prepare(s: *Razorbill, rate: f64) void {
    s.rate = x.safeRate(rate);
    s.reset();
}
pub fn reset(s: *Razorbill) void {
    s.* = .{ .rate = s.rate, .parameters = s.parameters, .tuned = s.tuned };
    s.tail.prepare(s.rate);
    s.shape();
}
pub fn setParameters(s: *Razorbill, p: Parameters) void {
    if (std.meta.eql(p, s.parameters)) return;
    s.parameters = p;
    s.shape();
}
fn shape(s: *Razorbill) void {
    s.env_keep = x.keep(s.parameters.decay, s.rate);
    s.drop_keep = x.keep(s.parameters.fall, s.rate);
    s.bright_keep = x.keep(s.parameters.short, s.rate);
}
/// Octaves away from the knob.
pub fn tune(s: *Razorbill, by: f64) void {
    s.tuned = @exp2(std.math.clamp(by, -6, 6));
}
pub fn trigger(s: *Razorbill, velocity: f64) void {
    const v = math.clamp01(velocity);
    if (v == 0) return;
    s.tail.hit();
    s.velocity = v;
    s.env = 1;
    s.drop = 1;
    s.bright = 0.35 + 0.65 * v;
    s.phases = @splat(0);
    s.past = @splat(0);
    // What they still hold is in the tail.
    s.halve = .{};
    s.steady = .{};
}
pub fn isActive(s: *const Razorbill) bool {
    return s.env >= x.silence;
}
pub fn next(s: *Razorbill) f64 {
    if (!s.isActive()) return 0;
    const p = &s.parameters;
    const fast = 2 * s.rate;
    const hz = @min(0.3 * s.rate, p.pitch * s.tuned * @exp2(p.sweep * s.drop));
    const mod = @min(0.4 * s.rate, hz * p.ratio);
    // Radians, as in every book about it, up to twelve. The outer pairs of tones that
    // this makes must stay below the end of the fast rate.
    const index = @min(12 * p.index * p.index * s.bright, @max(0, (0.8 * s.rate - hz) / mod));
    const back = 0.24 * p.feedback * p.feedback;
    const fold = 5 * p.fold * p.fold * (0.25 + 0.75 * s.bright);
    var pair: [2]f64 = undefined;
    for (&pair) |*o| {
        const m = x.sine(x.turn(&s.phases[0], mod / fast) + back * (s.past[0] + s.past[1]));
        s.past = .{ m, s.past[0] };
        const c = switch (p.way) {
            .through_zero => x.sine(x.turn(&s.phases[1], (hz + index * mod * m) / fast)),
            .phase => x.sine(x.turn(&s.phases[1], hz / fast) + index * m / std.math.tau),
        };
        // A sine as the folder: what goes past its top comes down again.
        o.* = math.sin(0.5 * std.math.pi * (c * (1 + fold) + 0.9 * p.lean * p.fold));
    }
    var y = s.halve.next(pair[0], pair[1]);
    y = s.steady.high(y, x.Pole.amount(10, s.rate));
    const gain = p.level * s.velocity * s.env;
    s.env *= s.env_keep;
    s.drop = x.fall(s.drop, s.drop_keep);
    s.bright = x.fall(s.bright, s.bright_keep);
    return s.tail.next(gain * x.saturate(1.4 * y));
}
