//! Boar: a drum of six oscillators that are added up and then folded. SPREAD moves them
//! from the overtones of a string to places that have no common pitch, SHAPE turns all
//! six from sine over triangle and saw to square, a short burst of noise is the stick,
//! and FOLD turns what is loud back on itself.
//!
//! It runs at twice the rate, as the folding makes high tones.
const std = @import("std");
const x = @import("strike.zig");
const math = @import("math.zig");
const Control = @import("root.zig").Control;
const noise = @import("tones.zig").noise;
const Boar = @This();

pub const Parameters = struct {
    pitch: f64 = 70,
    spread: f64 = 0.35,
    shape: f64 = 0.2,
    sweep: f64 = 1.2,
    fall: f64 = 0.05,
    decay: f64 = 0.5,
    attack: f64 = 0.3,
    fold: f64 = 0.3,
    level: f64 = 0.8,
};
pub const controls = [_]Control{
    x.pitch(20, 1000, 70),
    x.percent("spread", "SPREAD", 35),
    x.percent("shape", "SHAPE", 20),
    x.octaves("sweep", "SWEEP", 0, 500, 120),
    x.time("fall", "FALL MS", 5, 600, 50),
    x.time("decay", "DECAY MS", 20, 4000, 500),
    x.percent("attack", "ATTACK", 30),
    x.percent("fold", "FOLD", 30),
    x.level,
};
parameters: Parameters = .{},
rate: f64 = 48000,
tuned: f64 = 1,
tail: x.Tail = .{},
phases: [6]f64 = @splat(0),
env: f64 = 0,
env_keep: f64 = 0,
drop: f64 = 0,
drop_keep: f64 = 0,
tick: f64 = 0,
tick_keep: f64 = 0,
halve: x.Halve = .{},
steady: x.Pole = .{},
seed: u32 = 0x5b0a,
velocity: f64 = 0,

pub fn prepare(s: *Boar, rate: f64) void {
    s.rate = x.safeRate(rate);
    s.reset();
}
pub fn reset(s: *Boar) void {
    s.* = .{ .rate = s.rate, .parameters = s.parameters, .tuned = s.tuned };
    s.tail.prepare(s.rate);
    s.shape();
}
pub fn setParameters(s: *Boar, p: Parameters) void {
    if (std.meta.eql(p, s.parameters)) return;
    s.parameters = p;
    s.shape();
}
fn shape(s: *Boar) void {
    s.env_keep = x.keep(s.parameters.decay, s.rate);
    s.drop_keep = x.keep(s.parameters.fall, s.rate);
    s.tick_keep = x.keep(0.012, s.rate);
}
/// Octaves away from the knob.
pub fn tune(s: *Boar, by: f64) void {
    s.tuned = @exp2(std.math.clamp(by, -6, 6));
}
pub fn trigger(s: *Boar, velocity: f64) void {
    const v = math.clamp01(velocity);
    if (v == 0) return;
    s.tail.hit();
    s.velocity = v;
    s.env = 1;
    s.drop = 1;
    s.tick = 1;
    s.phases = @splat(0);
    s.halve = .{};
    s.steady = .{};
}
pub fn isActive(s: *const Boar) bool {
    return s.env >= x.silence;
}
/// From sine over triangle and saw to square.
fn wave(t: f64, step: f64, at: f64) f64 {
    const size = @abs(step);
    const places = 3 * at;
    if (places < 1) return std.math.lerp(x.sine(t), x.triangle(t), places);
    if (places < 2) return std.math.lerp(x.triangle(t), x.saw(t, size), places - 1);
    return std.math.lerp(x.saw(t, size), x.square(t, size), places - 2);
}
pub fn next(s: *Boar) f64 {
    if (!s.isActive()) return 0;
    const p = &s.parameters;
    const fast = 2 * s.rate;
    const root = p.pitch * s.tuned * @exp2(p.sweep * s.drop * (0.6 + 0.4 * s.velocity));
    var steps: [6]f64 = undefined;
    var weights: [6]f64 = undefined;
    for (&steps, &weights, 0..) |*step, *w, i| {
        const n: f64 = @floatFromInt(i + 1);
        // From whole overtones to stretched ones with a root of two in them.
        const ratio = std.math.lerp(n, std.math.pow(f64, n, 1.42), p.spread);
        step.* = @min(0.4 * s.rate, root * ratio) / fast;
        w.* = 1 / (1 + 0.6 * @as(f64, @floatFromInt(i)));
    }
    const fold = 1 + 6 * p.fold * p.fold;
    var pair: [2]f64 = undefined;
    for (&pair) |*o| {
        var sum: f64 = 0;
        for (&s.phases, steps, weights) |*phase, step, w| sum += w * wave(x.turn(phase, step), step, p.shape);
        const stick = p.attack * s.tick * (@as(f64, noise(&s.seed)));
        // What goes past the top of the sine comes down again.
        o.* = math.sin(0.5 * std.math.pi * (sum * 0.45 + stick) * fold);
    }
    var y = s.halve.next(pair[0], pair[1]);
    y = s.steady.high(y, x.Pole.amount(10, s.rate));
    const gain = p.level * s.velocity * s.env;
    s.env *= s.env_keep;
    s.drop = x.fall(s.drop, s.drop_keep);
    s.tick = x.fall(s.tick, s.tick_keep);
    return s.tail.next(gain * x.saturate(1.2 * y));
}
