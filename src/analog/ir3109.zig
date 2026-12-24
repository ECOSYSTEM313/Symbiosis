//! Roland's IR3109: four transconductance amplifiers in a row. Each one charges
//! a capacitor with a current that follows the difference between its input and
//! that capacitor, but never exceeds what the converter for the cutoff grants.
//! The instrument around it supplies the feedback that makes it resonate.
const std = @import("std");
const m = @import("math.zig");
const V4 = m.V4;
const all = m.all;
const Ir3109 = @This();
pub const Parts = struct {
    /// What the resistors around each amplifier leave of its input voltages.
    share: V4,
    /// What the capacitors deviate from their value by, as a factor.
    farads: V4 = all(1),
    /// How far apart the two inputs of each amplifier are when it is at rest,
    /// in volts at the input of the stage.
    offset: V4 = all(0),
    /// The slope at the origin, per volt.
    fn slope(p: *const Parts) V4 {
        return p.share / all(2 * m.thermal);
    }
};
/// Newton's method needs one or two of these for most sounds.
pub const most = 16;

/// The voltages on the capacitors, now and a sample ago.
y: V4 = all(0),
past: V4 = all(0),
/// The same plus half a sample of the current at that moment.
held: V4 = all(0),
/// How many rounds the last sample took.
rounds: usize = 0,

/// Turns a cutoff into what `tick` wants. The rule that integrates the current
/// bends frequencies, and this bends them back.
pub fn tune(hz: f64, rate: f64) f64 {
    return @tan(std.math.pi * @min(hz / rate, 0.24));
}
/// One sample by the trapezoidal rule, solved together with the feedback.
/// `loop.at(y)` gives the voltage that the last output subtracts from the
/// input, and its slope.
pub fn tick(f: *Ir3109, p: *const Parts, x: f64, tuning: f64, loop: anytype) f64 {
    const a = p.slope();
    // All four amplifiers get the same current.
    const reach = all(tuning) / (all(p.share[1] / (2 * m.thermal)) * p.farads);
    const last = f.y;
    // The straight line through the last two samples is a good first guess.
    var y = last + (last - f.past);
    f.rounds = 0;
    while (f.rounds < most) {
        f.rounds += 1;
        const back = loop.at(y[3]);
        const from = V4{ x - back.volts, y[0], y[1], y[2] };
        const t = m.tanh(a * (from - y + p.offset));
        const g = reach * a * (all(1) - t * t);
        const step = solve(g, f.held + reach * t - y, back.slope);
        y += step;
        // What is left after a step goes with its square.
        if (@reduce(.Max, @abs(step)) < 1e-4) break;
    }
    // A sample that went wrong must not stay in the loop for good.
    if (!std.math.isFinite(@reduce(.Add, y))) y = last;
    f.held = y + y - f.held;
    f.past = last;
    f.y = y;
    return y[3];
}
/// Where all four can come to rest, for the start.
pub fn clear(f: *Ir3109) void {
    f.* = .{};
}
/// Solves for the step that Newton's method takes. Each stage only depends on
/// the one before it, and the first on the last through the feedback.
pub fn solve(g: V4, r: V4, k: f64) V4 {
    const q = all(1) / (all(1) + g);
    const b1 = r[1] * q[1];
    const c1 = g[1] * q[1];
    const b2 = (r[2] + g[2] * b1) * q[2];
    const c2 = g[2] * c1 * q[2];
    const b3 = (r[3] + g[3] * b2) * q[3];
    const c3 = g[3] * c2 * q[3];
    const back = k * g[0];
    const x = (r[0] - back * b3) / (1 + g[0] + back * c3);
    return .{ x, b1 + c1 * x, b2 + c2 * x, b3 + c3 * x };
}
/// Plain feedback without a limit of its own.
pub const Wire = struct {
    gain: f64,
    pub fn at(w: Wire, y: f64) struct { volts: f64, slope: f64 } {
        return .{ .volts = w.gain * y, .slope = w.gain };
    }
};
