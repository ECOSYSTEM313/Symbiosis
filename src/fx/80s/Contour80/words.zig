//! Independent input, delay-write and reflection arithmetic models.
//! The selected analogue constants and fixed point formats are hypotheses.
const std = @import("std");
const Pair = @Vector(2, f32);
const Self = @This();
pub const Mode = enum { float, range12, fixed28 };
mode: Mode = .float,
channels: [2]Acquisition = @splat(.{}),

pub const Code = struct {
    mantissa: i12,
    exponent: u2,

    pub fn linear16(c: Code) i16 {
        return @as(i16, c.mantissa) << (4 - @as(u4, c.exponent));
    }
    pub fn decode(c: Code) f32 {
        return @as(f32, @floatFromInt(c.linear16())) / 32768;
    }
};

pub const Acquisition = struct {
    // Precomputed exp(-t/tau). One time constant is 100 ns on the
    // sample capacitor and 200 ns on the gain stage in this experiment.
    cap_memory: f32 = @exp(-6.0),
    amp_memory: f32 = @exp(-5.0),
    trim: [4]f32 = .{ 1, 1.0007, 0.9989, 1.0015 },
    held: f32 = 0,
    amplified: f32 = 0,

    pub fn convert(s: *Acquisition, sample: f32) Code {
        const x = if (std.math.isFinite(sample)) std.math.clamp(sample, -1, 1) else 0;
        s.held = x + (s.held - x) * s.cap_memory;
        var scaled = s.held;
        var e: u2 = 0;
        while (e < 3 and @abs(scaled) < 0.49) : (e += 1) scaled *= 2;
        scaled *= s.trim[e];
        s.amplified = scaled + (s.amplified - scaled) * s.amp_memory;
        return .{
            .mantissa = @intFromFloat(std.math.clamp(@round(s.amplified * 2048), -2048, 2047)),
            .exponent = e,
        };
    }
};

fn q15(x: f32) i16 {
    if (!std.math.isFinite(x)) return 0;
    return @intFromFloat(std.math.clamp(@round(32768 * x), -32768, 32767));
}
pub fn acquire(s: *Self, x: Pair) Pair {
    if (s.mode == .float) return x;
    return .{ s.channels[0].convert(x[0]).decode(), s.channels[1].convert(x[1]).decode() };
}
pub fn store(s: Self, x: Pair) Pair {
    if (s.mode != .fixed28) return x;
    return .{ @as(f32, @floatFromInt(q15(x[0]))) / 32768, @as(f32, @floatFromInt(q15(x[1]))) / 32768 };
}

pub const Mac = struct {
    sum: [2]i32 = @splat(0),

    fn add(mac: *Mac, channel: usize, value: i16, coeff: i16) f32 {
        // Q1.15 x Q1.15 -> Q2.30. Drop three fractional bits with
        // symmetric rounding, then saturate on each Q1.27 addition.
        const product = @as(i64, value) * coeff;
        const term = (product + @as(i64, if (product < 0) 3 else 4)) >> 3;
        const result = std.math.clamp(mac.sum[channel] + term, -134217728, 134217727);
        mac.sum[channel] = @intCast(result);
        return @as(f32, @floatFromInt(result)) / 134217728;
    }
};
pub fn mix(s: *const Self, mac: *Mac, out: *Pair, source: Pair, gain: Pair) void {
    if (s.mode == .fixed28) {
        inline for (0..2) |i| out.*[i] = mac.add(i, q15(source[i]), q15(gain[i]));
    } else {
        out.* += source * gain;
    }
}

test "Nonlinear range codes recover the input once, across all gains and both signs" {
    const t = std.testing;
    var a = Acquisition{ .cap_memory = 0, .amp_memory = 0, .trim = @splat(1) };
    for ([_]f32{ 0.75, 0.375, 0.1875, 0.09375 }, 0..) |x, e| for ([_]f32{ -x, x }) |input| {
        const code = a.convert(input);
        try t.expectEqual(e, code.exponent);
        try t.expectEqual(input, code.decode());
    };
    try t.expectEqual(@as(i16, -32768), a.convert(-2).linear16());
    try t.expectEqual(@as(i16, 32752), a.convert(2).linear16());
    try t.expectEqual(@as(i16, 0), a.convert(std.math.nan(f32)).linear16());
    var b = Self{ .mode = .range12 };
    _ = b.acquire(.{ 0.8, 0 });
    const tail = b.acquire(@splat(0));
    try t.expect(tail[0] > 0 and tail[0] < 0.01);
    try t.expectEqual(@as(f32, 0), tail[1]);
}

test "Nonlinear fixed multiply accumulates with saturating rails and recovers on cancellation" {
    const t = std.testing;
    var mac = Mac{};
    const s = Self{ .mode = .fixed28 };
    var out: Pair = @splat(0);
    const gains = Pair{ 0.5, -0.5 };
    s.mix(&mac, &out, @splat(0.5), gains);
    try t.expectEqual(Pair{ 0.25, -0.25 }, out);
    for (0..5) |_| s.mix(&mac, &out, @splat(0.5), gains);
    try t.expectEqual([2]i32{ 134217727, -134217728 }, mac.sum);
    s.mix(&mac, &out, @splat(-0.5), gains);
    try t.expectEqual(Pair{ 0.75, -0.75 }, out);
    try t.expectEqual(Pair{ -1, 0.5 }, s.store(.{ -4, 0.5 }));
}
