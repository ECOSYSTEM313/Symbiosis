//! From the inner rate down to the outer one, or up. Two chains of allpass
//! filters per halving, whose sum cancels everything above the new range. Nearly no
//! delay, for a few operations per sample.
const std = @import("std");

/// One halving. `transition` is the width of the slope around half the new
/// rate, as a share of the old rate.
pub fn Half(comptime count: usize, comptime transition: f64) type {
    return Band(f64, count, transition);
}
/// The same for any float or vector of them, and the other way around.
pub fn Band(comptime T: type, comptime count: usize, comptime transition: f64) type {
    return struct {
        x: [count]T = @splat(constant(0)),
        y: [count]T = @splat(constant(0)),
        const factors: [count]T = blk: {
            var a: [count]T = undefined;
            for (&a, design(count, transition)) |*to, v| to.* = constant(v);
            break :blk a;
        };
        fn constant(v: f64) T {
            return if (@typeInfo(T) == .vector) @splat(@floatCast(v)) else v;
        }
        /// One of the two chains, which hold every other factor.
        fn pass(h: *@This(), in: T, comptime side: usize) T {
            var v = in;
            comptime var i = side;
            inline while (i < count) : (i += 2) {
                const next = (v - h.y[i]) * factors[i] + h.x[i];
                h.x[i] = v;
                h.y[i] = next;
                v = next;
            }
            return v;
        }
        pub fn tick(h: *@This(), first: T, second: T) T {
            return (h.pass(second, 0) + h.pass(first, 1)) * comptime constant(0.5);
        }
        /// Two samples for one. Do not use the same one in both directions.
        pub fn up(h: *@This(), x: T) [2]T {
            return .{ h.pass(x, 0), h.pass(x, 1) };
        }
    };
}
/// An elliptic half-band filter as allpass factors, after Laurent de Soras.
fn design(comptime count: usize, comptime transition: f64) [count]f64 {
    @setEvalBranchQuota(100000);
    const edge = @tan((1 - transition * 2) * std.math.pi / 4.0);
    const k = edge * edge;
    const root = @sqrt(@sqrt(1 - k * k));
    const e = 0.5 * (1 - root) / (1 + root);
    const e4 = e * e * e * e;
    const q = e * (1 + e4 * (2 + e4 * (15 + 150 * e4)));
    const order: f64 = @floatFromInt(count * 2 + 1);
    var out: [count]f64 = undefined;
    for (&out, 1..) |*o, c| {
        const angle = @as(f64, @floatFromInt(c)) * std.math.pi / order;
        var top: f64 = 0;
        var under: f64 = 0.5;
        var sign: f64 = 1;
        for (0..12) |i| {
            const n: f64 = @floatFromInt(i);
            top += sign * @exp(@log(q) * n * (n + 1)) * @sin((2 * n + 1) * angle);
            if (i > 0) under += sign * @exp(@log(q) * n * n) * @cos(2 * n * angle);
            sign = -sign;
        }
        const w = top * @sqrt(@sqrt(q)) / under;
        const ww = w * w;
        const x = @sqrt((1 - ww * k) * (1 - ww / k)) / (1 + ww);
        o.* = (1 - x) / (1 + x);
    }
    return out;
}
