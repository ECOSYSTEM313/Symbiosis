//! Master readings before the live output ceiling. The audio thread owns the
//! meter. The editor takes complete snapshots at ten readings per second.
const std = @import("std");
const fx = @import("fx");
const d = fx.dsp;
const Pair = d.Pair;
const Meter = fx.Loudness.Meter;
const Analysis = @This();
pub const Reading = struct {
    integrated: f32 = -100,
    short: f32 = -100,
    momentary: f32 = -100,
    peak: f32 = -100,
    range: f32 = 0,
    correlation: f32 = 0,
    crest: f32 = 0,
    bands: [3]f32 = @splat(-100),

    /// Gain alone can meet the target only if it fits below the ceiling.
    pub fn advice(r: Reading, target: f32) ?f32 {
        if (r.integrated <= -70) return null;
        return @min(target - r.integrated, -1 - r.peak);
    }
};
enabled: std.atomic.Value(bool) = .init(false),
reset: std.atomic.Value(bool) = .init(false),
readings: @import("exchange.zig").Exchange(Reading) = .{ .slots = @splat(.{}) },
meter: Meter,
low: Pair = @splat(0),
body: Pair = @splat(0),
coeff: [2]f32,
energy: [3]f64 = @splat(0),
program: [3]f64 = @splat(0),
active: f64 = 0,
lr: [3]f64 = @splat(0),
peak: f32 = 0,
/// The sound itself, for a window that looks at it.
tap: @import("tap.zig") = .{},

pub fn init(rate: f32) Analysis {
    return .{ .meter = .init(rate), .coeff = .{ 1 - @exp(-std.math.tau * 200 / rate), 1 - @exp(-std.math.tau * 4000 / rate) } };
}
pub fn begin(a: *Analysis, rate: f32) bool {
    if (!a.enabled.load(.monotonic)) return false;
    if (a.reset.swap(false, .acquire)) {
        a.meter = .init(rate);
        a.low = @splat(0);
        a.body = @splat(0);
        a.program = @splat(0);
        a.active = 0;
        a.clear();
        a.readings.publish(&.{});
    }
    return true;
}
fn clear(a: *Analysis) void {
    a.energy = @splat(0);
    a.lr = @splat(0);
    a.peak = 0;
}
pub fn next(a: *Analysis, x: Pair) void {
    a.low += (x - a.low) * d.both(a.coeff[0]);
    a.body += (x - a.body) * d.both(a.coeff[1]);
    for ([3]Pair{ a.low, a.body - a.low, x - a.body }, &a.energy) |b, *sum| sum.* += @reduce(.Add, b * b);
    a.lr[0] += x[0] * x[0];
    a.lr[1] += x[1] * x[1];
    a.lr[2] += x[0] * x[1];
    a.peak = @max(a.peak, d.loudest(x));
    if (!a.meter.next(x)) return;
    const samples: f64 = @floatFromInt(2 * a.meter.tenth);
    const rms: f32 = @floatCast(@sqrt((a.lr[0] + a.lr[1]) / samples));
    const scale = @sqrt(a.lr[0] * a.lr[1]);
    var r = Reading{ .integrated = a.meter.integrated(), .short = a.meter.short(), .momentary = a.meter.momentary(), .peak = d.decibels(a.meter.peak), .range = a.meter.range(), .correlation = if (scale > 1e-9) @floatCast(a.lr[2] / scale) else 0, .crest = d.decibels(a.peak) - d.decibels(rms) };
    // Compare the program as a whole. Silent gaps during an audition
    // should not replace a reference with the spectrum of the noise floor.
    if (rms > 0.0001) {
        for (&a.program, a.energy) |*sum, p| sum.* += p;
        a.active += samples;
    }
    if (a.active > 0) for (&r.bands, a.program) |*b, p| {
        b.* = d.decibels(@floatCast(@sqrt(p / a.active)));
    };
    a.readings.publish(&r);
    a.clear();
}
