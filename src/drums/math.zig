//! What the drum synths share. They calculate in 64 bits, as the originals do.
const std = @import("std");
pub const pi = std.math.pi;
pub const tau = 2 * std.math.pi;

pub fn limit(lo: f64, hi: f64, x: f64) f64 {
    return if (x < lo) lo else if (hi < x) hi else x;
}
pub fn limitInt(lo: i32, hi: i32, x: i32) i32 {
    return if (x < lo) lo else if (hi < x) hi else x;
}
pub fn maxInt(a: i32, b: i32) i32 {
    return if (a < b) b else a;
}
pub fn minInt(a: i32, b: i32) i32 {
    return if (b < a) b else a;
}
pub fn clamp01(x: f64) f64 {
    return limit(0, 1, x);
}
pub fn fl(x: anytype) f64 {
    return @floatFromInt(x);
}
/// Drops the fraction. Never fails, whatever comes in.
pub fn int(x: f64) i32 {
    return std.math.lossyCast(i32, x);
}
// The synths compute most of their coefficients anew for each frame. These are
// within 1e-11 of the exact values and take a fraction of the time.
/// A polynomial, halved again and again so that the parts run side by side.
/// `x` may be a vector.
inline fn series(x: anytype, comptime c: []const f64) @TypeOf(x) {
    const T = @TypeOf(x);
    const n = c.len;
    var a: [(n + 1) / 2]T = undefined;
    inline for (&a, 0..) |*y, i| y.* = if (2 * i + 1 < n) all(T, c[2 * i]) + all(T, c[2 * i + 1]) * x else all(T, c[2 * i]);
    var p = x * x;
    comptime var len = a.len;
    inline while (len > 1) : (len = (len + 1) / 2) {
        inline for (0..(len + 1) / 2) |i| a[i] = if (2 * i + 1 < len) a[2 * i] + a[2 * i + 1] * p else a[2 * i];
        p *= p;
    }
    return a[0];
}
/// This number, or a vector full of it.
pub inline fn all(comptime T: type, x: f64) T {
    return if (T == f64) x else @splat(x);
}
/// 1 over the factorials from `first` on, `step` apart, with changing signs if
/// the step is 2.
fn factorials(comptime n: usize, first: usize, step: usize) [n]f64 {
    var a: [n]f64 = undefined;
    for (&a, 0..) |*x, i| {
        x.* = if (step == 2 and i % 2 == 1) -1 else 1;
        for (1..first + step * i + 1) |k| x.* /= k;
    }
    return a;
}
pub fn exp(x: f64) f64 {
    if (!(x > -708)) return if (std.math.isNan(x)) x else 0;
    if (x > 709) return std.math.inf(f64);
    // Adding this leaves the nearest whole number in the lowest bits.
    const magic = 0x1.8p52;
    const whole = x * (1.0 / std.math.ln2) + magic;
    const n = whole - magic;
    const r = (x - n * 0.693147180369123816490) - n * 1.90821492927058770002e-10;
    const power: f64 = @bitCast((@as(u64, @bitCast(whole)) +% 1023) << 52);
    return power * series(r, &comptime factorials(11, 0, 1));
}
/// Of positive, normal numbers.
fn ln(x: f64) f64 {
    const bits: u64 = @bitCast(x);
    const low = 0x3fe6a09e667f3bcd; // the root of 1/2
    const e = @as(i64, @bitCast(bits -% low)) >> 52;
    const m: f64 = @bitCast(bits -% (@as(u64, @bitCast(e)) << 52));
    const t = (m - 1) / (m + 1);
    return fl(e) * std.math.ln2 + 2 * t * series(t * t, &.{ 1, 1.0 / 3.0, 1.0 / 5.0, 1.0 / 7.0, 1.0 / 9.0, 1.0 / 11.0, 1.0 / 13.0, 1.0 / 15.0 });
}
pub fn pow(x: f64, y: f64) f64 {
    if (!(x > 1e-300 and x < 1e300)) return std.math.pow(f64, x, y);
    return exp(y * ln(x));
}
pub fn sin(x: f64) f64 {
    const turns = @round(x * (1.0 / pi));
    const r = (x - turns * 3.1415926218032836914) - turns * 3.1786509424591713469e-08;
    const odd = turns - 2 * @floor(turns * 0.5);
    return r * series(r * r, &comptime factorials(9, 1, 2)) * (1 - 2 * odd);
}
pub fn cos(x: f64) f64 {
    return sin(x + pi / 2.0);
}
pub fn tan(x: f64) f64 {
    return sin(x) / cos(x);
}
/// For numbers from -0.35 to 0.35, or a vector of them.
pub inline fn smallExp(x: anytype) @TypeOf(x) {
    return series(x, &comptime factorials(11, 0, 1));
}
/// For angles from 0 to half a turn, or a vector of them.
pub inline fn halfCos(x: anytype) @TypeOf(x) {
    const r = all(@TypeOf(x), pi / 2.0) - x;
    return r * series(r * r, &comptime factorials(9, 1, 2));
}
pub fn tanh(x: f64) f64 {
    const a = @abs(x);
    if (a < 0.1) {
        const s = x * x;
        return x * series(s, &.{ 1, -1.0 / 3.0, 2.0 / 15.0, -17.0 / 315.0, 62.0 / 2835.0, -1382.0 / 155925.0 });
    }
    if (!(a < 20)) return if (std.math.isNan(x)) x else std.math.sign(x);
    return std.math.copysign(1 - 2 / (1 + exp(2 * a)), x);
}
// For vectors of 32 bits, within 3e-7 of the exact values.
/// The nearest whole number, of numbers below four million.
pub inline fn nearest(x: anytype) @TypeOf(x) {
    const magic: @TypeOf(x) = @splat(0x1.8p23);
    return (x + magic) - magic;
}
/// The sine of a phase in turns.
pub inline fn sine(turns: anytype) @TypeOf(turns) {
    const V = @TypeOf(turns);
    const t = turns - nearest(turns);
    // The second and the third quarter are mirrored.
    const far = @as(V, @splat(0.5)) - @abs(t);
    const u = @select(@typeInfo(V).vector.child, t < @as(V, @splat(0)), -@min(@abs(t), far), @min(@abs(t), far)) * @as(V, @splat(tau));
    const q = u * u;
    var y: V = @splat(-2.3889859e-8);
    inline for (.{ 2.7525562e-6, -1.9840874e-4, 8.3333310e-3, -1.6666667e-1, 1 }) |c| y = y * q + @as(V, @splat(c));
    return u * y;
}
/// The hyperbolic tangent.
pub inline fn soften(x: anytype) @TypeOf(x) {
    const V = @TypeOf(x);
    const n = @typeInfo(V).vector.len;
    const all32 = struct {
        inline fn f(v: f32) V {
            return @splat(v);
        }
    }.f;
    const t = @max(all32(-9), @min(all32(9), x)) * all32(2 * std.math.log2e);
    const whole = nearest(t);
    const r = (t - whole) * all32(std.math.ln2);
    var y = all32(1.0 / 720.0);
    inline for (.{ 1.0 / 120.0, 1.0 / 24.0, 1.0 / 6.0, 0.5, 1, 1 }) |c| y = y * r + all32(c);
    const power: V = @bitCast((@as(@Vector(n, i32), @intFromFloat(whole)) + @as(@Vector(n, i32), @splat(127))) << @splat(23));
    const e = y * power;
    return (e - all32(1)) / (e + all32(1));
}
test "the quick functions for vectors match the exact ones" {
    var x: f32 = -20;
    while (x < 20) : (x += 0.0013) {
        const pair: @Vector(2, f32) = .{ x, -0.37 * x };
        for (@as([2]f32, pair), @as([2]f32, soften(pair)), @as([2]f32, sine(pair))) |v, a, b| {
            try std.testing.expectApproxEqAbs(std.math.tanh(v), a, 3e-7);
            try std.testing.expectApproxEqAbs(@sin(@as(f64, v) * tau), b, 4e-7);
        }
    }
}
test "the quick functions match the exact ones" {
    const near = std.testing.expectApproxEqRel;
    const close = std.testing.expectApproxEqAbs;
    var x: f64 = -40;
    while (x < 40) : (x += 0.00173) {
        try near(@exp(x), exp(x), 1e-11);
        try close(@sin(x), sin(x), 1e-11);
        try close(@cos(x), cos(x), 1e-11);
        try close(std.math.tanh(x), tanh(x), 1e-11);
        if (x > 0) for ([_]f64{ -2.5, 0.31, 0.5, 2, 3.7 }) |y| try near(std.math.pow(f64, x, y), pow(x, y), 1e-11);
        if (@abs(x) < 1.5) try near(@tan(x) + 100, tan(x) + 100, 1e-11);
        const pair: @Vector(2, f64) = .{ x, -x };
        if (@abs(x) < 0.35) for ([_]f64{ smallExp(x), smallExp(pair)[0], 1 / smallExp(pair)[1] }) |y| try near(@exp(x), y, 1e-11);
        if (x > 0 and x < pi) for ([_]f64{ halfCos(x), halfCos(@abs(pair))[1] }) |y| try close(@cos(x), y, 1e-11);
    }
    try close(@sin(9999.7), sin(9999.7), 1e-11);
    try std.testing.expectEqual(0, exp(-1000));
    try std.testing.expectEqual(0, pow(0, 0.5));
    try std.testing.expectEqual(1, tanh(1e300));
    const nan = std.math.nan(f64);
    for ([_]f64{ exp(nan), sin(nan), tanh(nan), pow(nan, 2), sin(std.math.inf(f64)) }) |y| try std.testing.expect(std.math.isNan(y));
}
/// The ratio of so many semitones.
pub fn semitones(x: f64) f64 {
    return pow(2, x / 12);
}
/// Of a MIDI note.
pub fn midiNoteToFrequency(note: i32) f64 {
    return 440 * semitones(fl(note) - 69);
}
pub fn lerp(x: f64, lo: f64, hi: f64) f64 {
    return lo + x * (hi - lo);
}
pub fn map01(x: f64, lo: f64, hi: f64) f64 {
    return lo + (hi - lo) * clamp01(x);
}
pub fn smoothStep(x: f64) f64 {
    const y = clamp01(x);
    return y * y * (3 - 2 * y);
}
pub fn layerGain(x: f64) f64 {
    const y = clamp01(x);
    return y * y;
}
/// What to multiply by per frame to fall to 1/e in this time.
pub fn coefficientFromSeconds(seconds: f64, rate: f64) f64 {
    return exp(-1 / (@max(1, rate) * @max(0.000001, seconds)));
}
/// Into 0 up to a full turn. For phases that only grow.
pub fn wrapPhase(phase: f64) f64 {
    return if (phase >= tau) phase - tau * @floor(phase / tau) else phase;
}

/// JUCE's generator, so that a port makes the same noise as its original.
pub const Random = struct {
    seed: u64,

    fn next(r: *Random) u32 {
        r.seed = (r.seed *% 0x5deece66d +% 11) & 0xffff_ffff_ffff;
        return @truncate(r.seed >> 16);
    }
    /// 0 up to 1.
    pub fn double(r: *Random) f64 {
        return fl(r.next()) / (1 << 32);
    }
    pub fn float(r: *Random) f64 {
        const x: f32 = @floatFromInt(r.next());
        return @min(x / (1 << 32), 1 - std.math.floatEps(f32));
    }
    /// 0 up to `n`.
    pub fn below(r: *Random, n: i32) i32 {
        return @intCast(@as(u64, r.next()) * @as(u32, @intCast(n)) >> 32);
    }
};
pub fn bipolarNoise(random: *Random) f64 {
    return random.double() * 2 - 1;
}
