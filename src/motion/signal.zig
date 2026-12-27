const std = @import("std");
const c = @import("common.zig");
const Works = @import("../rack/works.zig");
const Signal = @This();
out: [4]f32 = @splat(0),
held: [4]f32 = @splat(0),
prev: [4]f32 = @splat(0),
high: bool = false,
lp: f32 = 0,
fn grid(x: f32, y: f32, a: f32, b: f32, d: f32, e: f32) f32 {
    return c.mix(c.mix(a, b, x), c.mix(d, e, x), y);
}
pub fn tick(s: *Signal, k: c.Kind, p: *const c.Params, inputs: [6]f32, rate: f32) [4]f32 {
    const x = inputs[0];
    const y = inputs[1];
    const ctrl = inputs[4];
    const mod = inputs[5];
    const u = c.unit(0.5 + 0.5 * (p.unit(0) + if (k == .state_grid) x else ctrl));
    const v = c.unit(0.5 + 0.5 * (p.unit(1) + if (k == .state_grid) y else mod));
    switch (k) {
        .motion_mixer => s.out[0] = grid(u, v, x, y, inputs[2], inputs[3]),
        .state_grid => for (0..2) |j| {
            s.out[j] = grid(u, v, p.unit(2 + j), p.unit(4 + j), p.unit(6 + j), p.unit(8 + j));
        },
        .slew => s.out[0] = c.mix(s.out[0], x, c.glide(p.f(@intFromBool(x < s.out[0])), rate)),
        .comparator => {
            const prev = s.high;
            const d = x - y - p.unit(0);
            s.high = if (prev) d >= -p.unit(1) else d >= p.unit(1);
            s.out = .{ if (s.high) 1 else 0, if (s.high) 0 else 1, if (s.high and !prev) 1 else 0, if (prev and !s.high) 1 else 0 };
        },
        .quantizer => {
            const mask: u12 = switch (p.n(3)) {
                1 => 0x91,
                2 => 0x89,
                else => Works.scales[p.n(0)][1],
            };
            const key = c.quantize(@intFromFloat(@round(60 + x * 12)), @intCast(p.n(1)), mask);
            s.out[0] = if (p.n(2) > 1) c.steps(x, p.n(2)) else (c.num(key) - 60) / 12;
        },
        .math_lab => {
            s.out[0] = p.unit(1) + switch (p.n(0)) {
                0 => x + y,
                1 => x - y,
                2 => x * y,
                3 => if (@abs(y) > 0.00001) x / y else 0,
                4 => @min(x, y),
                5 => @max(x, y),
                6 => 1 - @abs(@mod(x + 1, 4) - 2),
                7 => @abs(x),
                else => c.sin(x),
            };
        },
        .audio_analysis => {
            s.lp += (@min(1, 1508 / rate)) * (x - s.lp);
            const old = s.out[0];
            for ([_]f32{ @abs(x), @abs(s.lp), @abs(x - s.lp) }, [_]usize{ 0, 2, 3 }) |value, i| {
                s.out[i] = c.mix(s.out[i], value, c.glide(p.f(@intFromBool(value < s.out[i])), rate));
            }
            s.out[1] = if (s.out[0] > p.unit(2) and old <= p.unit(2)) 1 else 0;
        },
        .mod_matrix => {
            for (0..4) |i| {
                const j = i * 11;
                var a = c.clip(inputs[p.n(j)]);
                const mode = p.n(j + 10);
                if (mode == 2) a *= ctrl;
                if (mode == 3) {
                    if (ctrl > 0 and !s.high) s.held[i] = a;
                    a = s.held[i];
                }
                if (@abs(a) <= p.unit(j + 6)) a = 0;
                if (@abs(a - s.prev[i]) >= p.unit(j + 7)) s.prev[i] = a;
                a = c.clip(s.prev[i]);
                var z = c.bend((a + 1) * 0.5, p.unit(j + 5));
                z = (c.steps(2 * z - 1, p.n(j + 8)) + 1) * 0.5;
                const lo = if (mode == 1) @max(0, p.unit(j + 3)) else p.unit(j + 3);
                const hi = if (mode == 1) @max(0, p.unit(j + 4)) else p.unit(j + 4);
                const depth = p.unit(j + 1);
                const scaled = if (mode == 1 and depth < 0) c.mix(lo, hi, 1 - z) * -depth else c.mix(lo, hi, z) * depth;
                const mapped = scaled + p.unit(j + 2);
                const value = c.mix(s.out[i], mapped, c.glide(p.f(j + 9), rate));
                s.out[i] = std.math.clamp(value, @min(lo, hi), @max(lo, hi));
            }
            s.high = ctrl > 0;
        },
        else => unreachable,
    }
    for (&s.out) |*z| z.* = c.finite(z.*);
    return s.out;
}
