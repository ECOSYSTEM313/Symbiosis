//! Modular percussion: pulse-driven four-pole ladder, or two oscillators
//! through a multiplier and a sweeping filter with white and pink noise.
const std = @import("std");
const x = @import("strike.zig");
const c = @import("pulse_common.zig");
const Control = @import("control.zig");
const Self = @This();
const Sound = enum(i32) { ladder, ring };
pub const Params = struct {
    sound: Sound = .ladder,
    pitch: f64 = 62,
    ratio: f64 = 1.47,
    sweep: f64 = 2.4,
    fall: f64 = 0.14,
    decay: f64 = 0.72,
    reso: f64 = 0.90,
    noise: f64 = 0.42,
    pink: f64 = 0.5,
    touch: f64 = 0.45,
    drive: f64 = 0.25,
    level: f64 = 0.8,
};
pub const knobs = [_]Control{
    x.choice("sound", "SOUND", &.{ "Ladder", "Ring" }),
    x.pitch(30, 1400, 62),
    .{ .field = "ratio", .name = "RATIO", .min = 20, .max = 800, .initial = 147, .digits = 2, .log = true },
    x.octaves("sweep", "SWEEP", 0, 460, 240),
    x.time("fall", "FALL MS", 12, 800, 140),
    x.time("decay", "DECAY MS", 25, 2600, 720),
    x.percent("reso", "RESO", 90),
    x.percent("noise", "NOISE", 42),
    x.percent("pink", "PINK", 50),
    x.percent("touch", "TOUCH", 45),
};

rate: f64 = 48000,
hz: f64 = 62,
step_a: f64 = 0,
step_b: f64 = 0,
phase_a: f64 = 0,
phase_b: f64 = 0,
dust: c.Dust = .{},
filter: x.Poles = .{},
state: [4]f64 = @splat(0),
last: f64 = 0,
velocity: f64 = 0,
pitch: c.Env = .{},
level: c.Env = .{},
ping: c.Env = .{},

pub fn configure(s: *Self, p: *const Params, rate: f64, tuned: f64) void {
    s.rate = rate;
    s.hz = p.pitch * tuned;
    s.step_a = @min(0.44 / (1 + p.ratio), s.hz / rate);
    s.step_b = s.step_a * p.ratio;
    s.dust.set(rate);
    s.pitch.set(p.fall, rate);
    s.level.set(p.decay, rate);
    s.ping.set(0.0104, rate);
}
pub fn hit(s: *Self, _: *const Params, v: f64) void {
    s.velocity = v;
    s.pitch.value = 1;
    s.level.value = 1;
    s.ping.value = 1;
    s.state = @splat(0);
    s.last = 0;
    s.phase_a = 0;
    s.phase_b = 0;
    s.filter = .{};
}

/// Solve the same-sample feedback voltage before advancing any capacitor.
/// The derivative of u/sqrt(1+u²) is (1+u²)^(-3/2). All slopes are positive,
/// so the implicit denominator stays at least one.
fn ladder(s: *Self, u: f64, hz: f64, k: f64) f64 {
    const g = @tan(std.math.pi * @min(0.42, hz / s.rate));
    const a = g / (1 + g);
    var trial = s.last;
    for (0..2) |_| {
        var d: f64 = 1;
        var z = u - k * trial;
        for (s.state) |charge| {
            const slope = 1 / @sqrt(1 + z * z);
            d *= a * slope * slope * slope;
            z = charge + a * (z * slope - charge);
        }
        trial += (z - trial) / (1 + k * d);
    }
    var y = u - k * trial;
    for (&s.state) |*q| {
        const delta = a * (x.saturate(y) - q.*);
        y = q.* + delta;
        q.* += 2 * delta;
    }
    s.last = y;
    return y;
}
pub fn tick(s: *Self, p: *const Params) f64 {
    const ping = s.ping.next();
    const env = s.level.next();
    const touch = p.touch * s.velocity;
    const hz = s.hz * @exp2(p.sweep * s.pitch.next() * (1 + touch * 0.5));
    const white = s.dust.white();
    const air = std.math.lerp(white, s.dust.pink(), p.pink);
    if (p.sound == .ladder) {
        // Use the modulator as a pitched beater while the ladder rings.
        const beater = x.sine(x.turn(&s.phase_b, s.step_b));
        const spark = 1.9 + 0.9 * beater + air * p.noise * 3;
        return env * 8 * s.ladder(spark * ping, hz, 3.3 + 0.68 * p.reso);
    }
    const a = x.sine(x.turn(&s.phase_a, s.step_a));
    const b = x.sine(x.turn(&s.phase_b, s.step_b));
    const signal = std.math.lerp(a * b, air, p.noise);
    const focus = x.Poles.Set.at(hz * 5, 1.5 - 1.3 * p.reso, s.rate);
    const y = s.filter.next(signal, &focus);
    return 4 * env * (y[1] + 0.44 * y[2]);
}
pub fn active(s: *const Self) bool {
    return s.level.active();
}
