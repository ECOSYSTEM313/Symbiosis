//! What the tests of the circuits measure with.
const std = @import("std");
const testing = std.testing;
const w = @import("wide.zig");
const vcf = @import("vcf.zig");
const all = w.all;
const tau = std.math.tau;

pub fn near(want: f64, got: f64, off: f64) !void {
    if (!(@abs(want - got) <= off)) {
        std.debug.print("expected {d} within {d}, found {d}\n", .{ want, off, got });
        return error.TooFar;
    }
}
pub fn db(x: f64) f64 {
    return 20 * std.math.log10(@max(x, 1e-15));
}
/// What a sound has of one frequency, as the peak of a sine. The window lets
/// nothing through from beside it that is above -92 dB.
pub fn strength(x: []const f32, cycles: f64) f64 {
    var a: f64 = 0;
    var b: f64 = 0;
    var weight: f64 = 0;
    for (x, 0..) |v, i| {
        const t: f64 = @floatFromInt(i);
        const u = tau * t / @as(f64, @floatFromInt(x.len));
        const window = 0.35875 - 0.48829 * @cos(u) + 0.14128 * @cos(2 * u) - 0.01168 * @cos(3 * u);
        a += v * window * @cos(tau * cycles * t);
        b += v * window * @sin(tau * cycles * t);
        weight += window;
    }
    return 2 * @sqrt(a * a + b * b) / weight;
}

/// How strong each multiple of rate / size is in a sound that repeats after
/// `size` samples, as the peak of a sine.
pub const size = 32768;
pub const Spectrum = struct {
    level: [size / 2]f64,
    pub fn init(x: *const [size]f32) *Spectrum {
        const S = struct {
            var re: [size]f64 = undefined;
            var im: [size]f64 = undefined;
            var out: Spectrum = undefined;
        };
        for (x, 0..) |v, i| {
            const to = @bitReverse(@as(u15, @intCast(i)));
            S.re[to] = v;
            S.im[to] = 0;
        }
        var half: usize = 1;
        while (half < size) : (half *= 2) {
            for (0..half) |k| {
                const angle = -std.math.pi * @as(f64, @floatFromInt(k)) / @as(f64, @floatFromInt(half));
                const wr = @cos(angle);
                const wi = @sin(angle);
                var i = k;
                while (i < size) : (i += 2 * half) {
                    const j = i + half;
                    const a = S.re[j] * wr - S.im[j] * wi;
                    const b = S.re[j] * wi + S.im[j] * wr;
                    S.re[j] = S.re[i] - a;
                    S.im[j] = S.im[i] - b;
                    S.re[i] += a;
                    S.im[i] += b;
                }
            }
        }
        for (&S.out.level, S.re[0 .. size / 2], S.im[0 .. size / 2]) |*o, a, b| o.* = @sqrt(a * a + b * b) * 2 / size;
        return &S.out;
    }
    /// The strongest thing up to 17 kHz that is no multiple of `step`.
    pub fn between(s: *const Spectrum, step: usize) f64 {
        var most: f64 = 0;
        for (s.level[1 .. size * 17 / 48], 1..) |v, i| if (i % step != 0) {
            most = @max(most, v);
        };
        return most;
    }
};

pub const Complex = std.math.Complex(f64);
pub fn gain(z: Complex) f64 {
    return z.magnitude();
}
/// The product of s + corner, for corners in radians per second.
pub fn roots(s: Complex, list: []const f64) Complex {
    var p = Complex.init(1, 0);
    for (list) |x| p = p.mul(s.add(.init(x, 0)));
    return p;
}
pub fn poly(s: Complex, factors: []const f64) Complex {
    var p = Complex.init(0, 0);
    for (factors) |x| p = p.mul(s).add(.init(x, 0));
    return p;
}
pub const inner = 96000;
/// The gain of a filter for eight quiet sines at once, one per voice.
pub fn response(comptime Core: type, control: vcf.Control, cutoff: f64, hz: [w.lanes]f64) ![w.lanes]f64 {
    var f = Core{};
    const g = w.tune(all(@floatCast(cutoff)), control.rate) * all(Core.bend);
    const n = 19200;
    const skip = 10000;
    var a: [w.lanes]f64 = @splat(0);
    var b: [w.lanes]f64 = @splat(0);
    var weight: f64 = 0;
    for (0..skip + n) |i| {
        const t: f64 = @floatFromInt(i);
        var x: [w.lanes]f32 = undefined;
        for (&x, hz) |*v, h| v.* = @floatCast(0.002 * @sin(tau * @mod(h * t / control.rate, 1)));
        const y: [w.lanes]f32 = f.tick(x, g, &control);
        if (i < skip) continue;
        const u = tau * @as(f64, @floatFromInt(i - skip)) / n;
        const window = 0.5 - 0.5 * @cos(u);
        weight += window;
        for (0..w.lanes) |k| {
            const p = tau * @mod(hz[k] * t / control.rate, 1);
            a[k] += y[k] * window * @cos(p);
            b[k] += y[k] * window * @sin(p);
        }
    }
    var out: [w.lanes]f64 = undefined;
    for (&out, a, b) |*o, p, q| o.* = 2 * @sqrt(p * p + q * q) / weight / 0.002;
    return out;
}
/// Where the trapezoidal rule puts a frequency, in terms of one at this cutoff.
pub fn bent(hz: f64, cutoff: f64) f64 {
    return @tan(std.math.pi * hz / inner) / @tan(std.math.pi * cutoff / inner);
}
pub const tones = [w.lanes]f64{ 40, 110, 300, 700, 1000, 1500, 3000, 6500 };

/// A quiet kick at `from` times the feedback that it takes: it dies away, or it
/// goes on, `up` cents from the cutoff.
pub fn whistle(comptime Core: type, control: vcf.Control, from: f32, whistles: bool, up: f64) !void {
    var core = Core{};
    const cutoff = 1000.0;
    const g = w.tune(all(cutoff), inner) * all(Core.bend);
    var x: [8192]f32 = undefined;
    const length = 40000;
    const con = vcf.Control{ .k = control.k * all(from), .mode = control.mode, .rate = inner };
    var first: f32 = 0;
    for (0..length) |i| {
        const kick: f32 = if (i < 20) 0.05 else 0;
        const y = core.tick(all(kick), g, &con)[2];
        if (i > 2000 and i < 5000) first = @max(first, @abs(y));
        x[i % x.len] = y;
    }
    const last = std.mem.max(f32, &x);
    if (!whistles) return testing.expect(last < first * 0.5);
    try testing.expect(last > 0.02);
    // Count where it goes up through nothing.
    var n: f64 = 0;
    var at: [2]f64 = undefined;
    const start = length % x.len;
    for (1..x.len) |i| {
        const a = x[(start + i - 1) % x.len];
        const b = x[(start + i) % x.len];
        if (a < 0 and b >= 0) {
            const t = @as(f64, @floatFromInt(i)) - b / (b - a);
            if (n == 0) at[0] = t;
            at[1] = t;
            n += 1;
        }
    }
    const hz = (n - 1) * inner / (at[1] - at[0]);
    try near(up, 1200 * std.math.log2(hz / cutoff), 25);
}
