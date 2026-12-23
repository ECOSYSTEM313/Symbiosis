//! The plucked string of GLIESE_710, after Karplus and Strong. A burst of
//! noise circles in a delay line that is one period long.
const std = @import("std");
const m = @import("math.zig");
const String = @This();
pub const Params = struct {
    decay: f32 = 0.996,
    brightness: f32 = 0.5,
    stiffness: f32 = 0,
    /// From noise to a hard digital burst.
    morph: f32 = 0,
    position: f32 = 0.3,
};
const size = 8192;

line: [size]f32 = @splat(0),
head: usize = 0,
low: f32 = 0,
pass_in: f32 = 0,
pass_out: f32 = 0,
active: bool = false,
quiet: usize = 0,
seed: u32 = 12345,

fn period(hz: f32, rate: f32) f32 {
    return m.clamp(rate / m.clamp(hz, 20, 20000), 2, size - 3);
}
pub fn pluck(v: *String, p: *const Params, hz: f32, velocity: f32, rate: f32) void {
    const len: usize = @intFromFloat(period(hz, rate));
    const comb = std.math.clamp(@as(usize, @intFromFloat(m.fl(len) * p.position)), 1, len - 1);
    for (0..len) |i| {
        const noise = m.fl(@as(i32, @bitCast(m.random(&v.seed)))) / 2147483648.0;
        const hard: f32 = if (i % 4 > 1) 1 else -1;
        const x = m.lerp(noise, hard, p.morph) - 0.5 * v.line[(v.head + size - comb) % size];
        v.line[v.head] = x * velocity;
        v.head = (v.head + 1) % size;
    }
    v.low = 0;
    v.pass_in = 0;
    v.pass_out = 0;
    v.active = true;
    v.quiet = 0;
}
pub fn tick(v: *String, p: *const Params, hz: f32, rate: f32) f32 {
    if (!v.active) return 0;
    const len = period(hz, rate);
    const at = @max(1, len - 0.5);
    const n: usize = @intFromFloat(at);
    var x = m.lerp(v.line[(v.head + size - n) % size], v.line[(v.head + size - n - 1) % size], at - m.fl(n));
    const g = p.stiffness;
    const y = if (g == 0) x else -g * x + v.pass_in + g * v.pass_out;
    v.pass_in = x;
    v.pass_out = y;
    x = y * p.brightness + v.low * (1 - p.brightness);
    v.low = x;
    x *= p.decay;
    v.line[v.head] = x;
    v.head = (v.head + 1) % size;
    v.quiet = if (@abs(x) < 1e-6) v.quiet + 1 else 0;
    if (m.fl(v.quiet) > len + 3) v.active = false;
    return x;
}
