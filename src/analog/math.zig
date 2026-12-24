//! Numbers that all circuits share.
const std = @import("std");
pub const V4 = @Vector(4, f64);
pub fn all(x: f64) V4 {
    return @splat(x);
}
/// kT/q at room temperature, in volts.
pub const thermal = 0.02585;

/// The law of a differential pair, for one value or four. Within 1.1e-4 of the
/// exact one everywhere, and within 2e-8 for inputs up to 2.
pub fn tanh(x: anytype) @TypeOf(x) {
    const T = @TypeOf(x);
    const c = struct {
        fn f(v: f64) T {
            return if (T == f64) v else @splat(v);
        }
    }.f;
    const y = @min(c(4.97), @max(c(-4.97), x));
    const s = y * y;
    return y * (c(135135) + s * (c(17325) + s * (c(378) + s))) / (c(135135) + s * (c(62370) + s * (c(3150) + s * c(28))));
}
/// A logarithmic pot, which has 15 % of its resistance in the middle.
pub fn taper(x: f64) f64 {
    const base = 32.11;
    return (@exp(x * @log(base)) - 1) / (base - 1);
}
/// What reaches four loads through the wipers of linear pots of 100k.
pub fn slider(x: V4, load: V4) V4 {
    return x / (all(1) + x * (all(1) - x) * all(100e3) / load);
}
/// The share of the way to a new value that remains after `dt`.
pub fn remains(dt: f64, tau: f64) f64 {
    return @exp(-dt / tau);
}
/// Marsaglia's generator. The state is never zero.
pub const Random = struct {
    state: u32,
    pub fn init(seed: u32) Random {
        var r = Random{ .state = (seed *% 0x9e3779b9) | 1 };
        for (0..8) |_| _ = r.next();
        return r;
    }
    pub fn next(r: *Random) u32 {
        r.state ^= r.state << 13;
        r.state ^= r.state >> 17;
        r.state ^= r.state << 5;
        return r.state;
    }
    /// From -1 up to 1.
    pub fn bipolar(r: *Random) f64 {
        return @as(f64, @floatFromInt(@as(i32, @bitCast(r.next())))) * (1.0 / 2147483648.0);
    }
};
