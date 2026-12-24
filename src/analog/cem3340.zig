//! Curtis' CEM3340, a voltage-controlled oscillator. A current charges the
//! timing capacitor up to a third of the supply and discharges it down to
//! ground. The sawtooth is that triangle with its falling half turned over, and
//! a comparator makes the pulse from the sawtooth.
const std = @import("std");
const Cem3340 = @This();
/// Where the capacitor turns around, in volts on a supply of 15.
pub const peak = 5.0;
/// The sawtooth runs over twice that.
pub const ramp = 2 * peak;

/// On the timing capacitor.
voltage: f64 = 0,
rising: bool = true,
/// The output of the comparator, which is high while the ramp is below its reference.
high: bool = false,
saw: Edges = .{},
pulse: Edges = .{},

pub const Out = struct {
    saw: f64,
    /// 1 while the comparator is high.
    pulse: f64,
    /// The sawtooth fell back, and the share of a sample that has passed since.
    reset: ?f64,
};
/// The current that brings about this frequency, in amperes.
pub fn current(hz: f64, farads: f64) f64 {
    return 2 * peak * farads * hz;
}
/// One sample. `cycles` is the frequency times the length of a sample, and
/// `width` the reference of the comparator as a share of the ramp.
pub fn tick(o: *Cem3340, cycles: f64, width: f64) Out {
    const reference = width * ramp;
    const from = if (o.rising) o.voltage else ramp - o.voltage;
    const way = std.math.clamp(cycles, 1e-9, 0.45) * ramp;
    var to = from + way;
    var reset: ?f64 = null;
    if (to >= ramp) {
        // Down to ground: the current turns, and the ramp starts again.
        const since = (to - ramp) / way;
        o.compare(reference, from, ramp, way, since);
        to -= ramp;
        o.saw.step(-ramp, since);
        // The reference may lie below ground, where the ramp never gets.
        if (!o.high and reference > 0) {
            o.high = true;
            o.pulse.step(1, since);
        }
        o.compare(reference, 0, to, way, 0);
        reset = since;
    } else o.compare(reference, from, to, way, 0);
    o.rising = to < peak;
    o.voltage = if (o.rising) to else ramp - to;
    return .{ .saw = o.saw.next(to), .pulse = o.pulse.next(if (o.high) 1 else 0), .reset = reset };
}
/// Follows the ramp over a part of the sample that ends `after` before its end.
fn compare(o: *Cem3340, reference: f64, from: f64, to: f64, way: f64, after: f64) void {
    if (o.high == (to < reference)) return;
    o.high = !o.high;
    // Where the reference has jumped across the ramp, that counts as the start.
    const at = if (o.high) from else @max(from, reference);
    o.pulse.step(if (o.high) 1 else -1, @min(1, after + (to - at) / way));
}

/// Joins steps that fall between two samples. Each is spread over the four
/// samples around it, the integral of a cubic B-spline, so that hardly
/// anything of it folds back. Everything comes out two samples late.
pub const Edges = struct {
    past: [2]f64 = @splat(0),
    fix: [4]f64 = @splat(0),
    /// `since` is the share of a sample that has passed since the step.
    pub fn step(e: *Edges, height: f64, since: f64) void {
        const t = since;
        const u = 1 - t;
        const t2 = t * t;
        const uu = u * u;
        // The integral minus the step itself, two samples before up to one after.
        e.fix[0] += height * t2 * t2 / 24;
        e.fix[1] += height * (0.5 - u * (2.0 / 3.0) + u * uu / 3 - uu * uu / 8);
        e.fix[2] += height * (-0.5 + t * (2.0 / 3.0) - t * t2 / 3 + t2 * t2 / 8);
        e.fix[3] -= height * uu * uu / 24;
    }
    pub fn next(e: *Edges, x: f64) f64 {
        const y = e.past[0] + e.fix[0];
        e.past = .{ e.past[1], x };
        e.fix = .{ e.fix[1], e.fix[2], e.fix[3], 0 };
        return y;
    }
};
