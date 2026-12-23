//! The maths of Butterfly Nest, which rounds to 32 bits after every step.
//! A difference in the last bit of a decay adds up over a long sound, and C
//! libraries differ there. These round the 64-bit result, on every system.
const std = @import("std");
const math = @import("../math.zig");
pub const pi = math.pi;
pub const tau = math.tau;
pub const int = math.int;
pub const limitInt = math.limitInt;

pub fn limit(lo: f32, hi: f32, x: f32) f32 {
    return if (x < lo) lo else if (hi < x) hi else x;
}
pub fn fl(x: anytype) f32 {
    return @floatFromInt(x);
}
pub fn exp(x: f32) f32 {
    return @floatCast(math.exp(x));
}
pub fn exp2(x: f32) f32 {
    return @floatCast(math.pow(2, x));
}
pub fn exp10(x: f32) f32 {
    return @floatCast(math.pow(10, x));
}
pub fn pow(x: f32, y: f32) f32 {
    return @floatCast(math.pow(x, y));
}
pub fn sin(x: f32) f32 {
    return @floatCast(math.sin(x));
}
pub fn cos(x: f32) f32 {
    return @floatCast(math.cos(x));
}
pub fn tanh(x: f32) f32 {
    return @floatCast(math.tanh(x));
}
pub fn log10(x: f32) f32 {
    return @floatCast(@log10(@as(f64, x)));
}
pub fn asin(x: f32) f32 {
    return @floatCast(std.math.asin(@as(f64, x)));
}
/// The generator of the other synths, rounded.
pub const Random = struct {
    seed: u64,

    pub fn float(r: *Random) f32 {
        var wide = math.Random{ .seed = r.seed };
        defer r.seed = wide.seed;
        return @floatCast(wide.float());
    }
};
