//! Numbers for eight voices side by side. A polyphonic instrument has the same
//! circuit once for each voice, so the same steps can serve all of them.
const std = @import("std");
pub const lanes = 8;
pub const V = @Vector(lanes, f32);
pub fn all(x: f32) V {
    return @splat(x);
}
/// The law of a differential pair, within 1.1e-4 of the exact one.
pub fn tanh(x: V) V {
    const y = @min(all(4.97), @max(all(-4.97), x));
    const s = y * y;
    return y * (all(135135) + s * (all(17325) + s * (all(378) + s))) / (all(135135) + s * (all(62370) + s * (all(3150) + s * all(28))));
}
/// Within 3e-7 of the exact value, relative to it.
pub fn exp2(x: V) V {
    const y = @min(all(126), @max(all(-126), x));
    const whole = @round(y);
    const f = (y - whole) * all(std.math.ln2);
    const p = all(1) + f * (all(1) + f * (all(1.0 / 2.0) + f * (all(1.0 / 6.0) + f * (all(1.0 / 24.0) + f * (all(1.0 / 120.0) + f * all(1.0 / 720.0))))));
    const power: @Vector(lanes, i32) = @intFromFloat(whole);
    const scale: V = @bitCast((power + @as(@Vector(lanes, i32), @splat(127))) << @splat(23));
    return p * scale;
}
pub fn exp(x: V) V {
    return exp2(x * all(1.0 / std.math.ln2));
}
/// What is gone of a way after so many halvings, also after very few.
pub fn gone(halvings: V) V {
    const x = halvings * all(std.math.ln2);
    const few = x * (all(1) - x * (all(1.0 / 2.0) - x * (all(1.0 / 6.0) - x * (all(1.0 / 24.0) - x * all(1.0 / 120.0)))));
    return @select(f32, x < all(0.2), few, all(1) - exp2(-halvings));
}
/// For angles from 0 to 0.8.
pub fn tan(x: V) V {
    const s = x * x;
    return x * (all(945) - s * (all(105) - s)) / (all(945) - s * (all(420) - s * all(15)));
}
/// What the trapezoidal rule wants for a corner at this frequency. The rule
/// bends frequencies, and this bends them back.
pub fn tune(hz: V, rate: f32) V {
    return tan(@min(all(0.24), hz / all(rate)) * all(std.math.pi));
}
pub fn largest(x: V) f32 {
    return @reduce(.Max, @abs(x));
}
/// Eight of Marsaglia's generators. None of them is ever at zero.
pub const Random = struct {
    state: @Vector(lanes, u32),
    pub fn init(seed: u32) Random {
        var states: [lanes]u32 = undefined;
        for (&states, 0..) |*x, i| x.* = ((seed +% @as(u32, @intCast(i)) *% 7919) *% 0x9e3779b9) | 1;
        var r = Random{ .state = states };
        for (0..12) |_| _ = r.bipolar();
        return r;
    }
    /// From -1 up to 1.
    pub fn bipolar(r: *Random) V {
        const U = @Vector(lanes, u32);
        const by = struct {
            fn f(comptime n: u5) @Vector(lanes, u5) {
                return @splat(n);
            }
        }.f;
        var x: U = r.state;
        x ^= x << by(13);
        x ^= x >> by(17);
        x ^= x << by(5);
        r.state = x;
        const signed: @Vector(lanes, i32) = @bitCast(x);
        return @as(V, @floatFromInt(signed)) * all(1.0 / 2147483648.0);
    }
};
/// A capacitor and a resistor, solved by the trapezoidal rule.
pub const Pole = struct {
    charge: V = @splat(0),
    /// What it holds back below its corner. `g` comes from `tune`.
    pub fn high(p: *Pole, x: V, g: f32) V {
        const h = (x - p.charge) * all(1 / (1 + g));
        p.charge += h * all(2 * g);
        return h;
    }
    pub fn low(p: *Pole, x: V, g: f32) V {
        return x - p.high(x, g);
    }
};
