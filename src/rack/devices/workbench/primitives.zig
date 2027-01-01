//! Mono signal primitives. One instance per voice. Times in ms, frequency in Hz.
const std = @import("std");
pub const Kind = @import("kinds.zig").Kind;
pub const clamp = std.math.clamp;
pub const Frame = [5]f32;
pub const Params = [8]f32;
pub const Osc = @import("../../../instruments/poly/circuits.zig").Osc;
pub fn sat(x: f32) f32 {
    return x / @sqrt(1 + x * x);
}
pub fn hz(x: f32, fs: f32) f32 {
    return clamp(x, 1, fs * 0.38);
}
pub fn coeff(ms: f32, fs: f32) f32 {
    return 1 - @exp(-4600 / (ms * fs));
}
pub fn wave(o: *Osc, step: f32, width: f32, rc: bool) Frame {
    const sine = @sin(o.phase * 6.2831853);
    const a = o.tick(step, width, rc);
    return .{ 0, a.saw, a.pulse, a.tri, sine };
}
pub const Random = struct {
    seed: u32 = 1,
    pub fn next(r: *Random) f32 {
        r.seed = r.seed *% 1664525 +% 1013904223;
        return @as(f32, @floatFromInt(r.seed >> 8)) / 8388608 - 1;
    }
};
pub const Filter = struct {
    a: f32 = 0,
    b: f32 = 0,
    // Trapezoidal state variable loop. Return low, band, high and notch together.
    pub fn tick(s: *Filter, input: f32, f: f32, q: f32, fs: f32) Frame {
        const g = @tan(3.14159265 * hz(f, fs) / fs);
        const r = 1.8 - 1.73 * clamp(q, 0, 1);
        const band = (s.a + g * (input - s.b)) / (1 + g * (g + r));
        const low = s.b + g * band;
        s.a = clamp(2 * band - s.a, -8, 8);
        s.b = clamp(2 * low - s.b, -8, 8);
        const high = input - r * band - low;
        return .{ 0, low, band, high, low + high };
    }
};
pub fn gain(p: Params, x: Frame) f32 {
    const cv = clamp(x[1] + p[0] * 0.01, 0, 1.5);
    const level = if (p[2] == 0) cv else cv * cv;
    return level * p[3] * 0.004 * (0.4 + 0.6 * clamp(x[3], 0, 1)) * (1 + 0.38 * clamp(x[2], 0, 1));
}
