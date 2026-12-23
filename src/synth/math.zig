//! Small helpers shared by the oscillators, the envelope and the filter.
const std = @import("std");
pub const pi: f32 = std.math.pi;
pub const tau: f32 = 2 * std.math.pi;
pub const Pair = @Vector(2, f32);

pub fn clamp(x: f32, lo: f32, hi: f32) f32 {
    return std.math.clamp(x, lo, hi);
}
pub fn fl(v: anytype) f32 {
    return @floatFromInt(v);
}
pub fn both(v: f32) Pair {
    return @splat(v);
}
pub fn lerp(a: f32, b: f32, t: f32) f32 {
    return a + (b - a) * t;
}
/// Into 0 up to 1.
pub fn wrap(x: f32) f32 {
    return x - @floor(x);
}
pub fn octaves(x: f32) f32 {
    return @exp2(x);
}
pub fn semitones(x: f32) f32 {
    return @exp2(x / 12);
}
/// Within 2e-7 of the exact value, in a fraction of the time. The filters call
/// this a dozen times per frame.
pub fn tanh(x: f32) f32 {
    const a = @abs(x);
    if (a < 0.3) {
        const s = x * x;
        return x * (1 + s * (-1.0 / 3.0 + s * (2.0 / 15.0 + s * (-17.0 / 315.0 + s * (62.0 / 2835.0)))));
    }
    if (!(a < 9)) return if (std.math.isNan(x)) x else std.math.sign(x);
    return std.math.copysign(1 - 2 / (1 + @exp(2 * a)), x);
}
test "the quick tanh matches the exact one" {
    var x: f32 = -12;
    while (x < 12) : (x += 0.00037) try std.testing.expectApproxEqAbs(std.math.tanh(x), tanh(x), 2e-7);
    try std.testing.expect(std.math.isNan(tanh(std.math.nan(f32))));
}
/// Reflects between -1 and 1, without end.
pub fn fold(x: f32) f32 {
    const y = 4 * wrap((x + 1) / 4);
    return if (y <= 2) y - 1 else 3 - y;
}
/// Equal power, from -1 for left to 1 for right.
pub fn pan(p: f32) Pair {
    return .{ @sqrt(0.5 - 0.5 * p), @sqrt(0.5 + 0.5 * p) };
}
/// GLIESE's generator. The whole word is the state.
pub fn random(state: *u32) u32 {
    state.* = state.* *% 1664525 +% 1013904223;
    return state.*;
}
/// 0 up to 1.
pub fn unit(state: *u32) f32 {
    return fl(random(state) >> 8) / (1 << 24);
}
pub fn bipolar(state: *u32) f32 {
    return unit(state) * 2 - 1;
}
