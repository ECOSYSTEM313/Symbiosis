//! Four groups of four matched, trapezoidal state-variable sections.
//! Coefficients change with Q or sample rate. Both banks use the same poles.
const std = @import("std");
const V = @Vector(4, f64);
const Quad = [4]V;
const zero: Quad = @splat(@splat(0));
pub const centers = [16]f64{ 80, 115, 165, 235, 335, 475, 675, 960, 1360, 1930, 2740, 3890, 5520, 7400, 9100, 10500 };
const Memory = struct { band: Quad = zero, low: Quad = zero };
const Self = @This();
analysis: Memory = .{},
synthesis: Memory = .{},
env: Quad = zero,
g: Quad = zero,
norm: Quad = zero,
fs: f32 = 0,
q: f32 = 0,
attack: f32 = 0,
release: f32 = 0,
up: f64 = 0,
down: f64 = 0,
pub fn prepare(s: *Self, fs: f32, q: f32, attack: f32, release: f32) void {
    if (fs != s.fs or q != s.q) {
        inline for (centers, 0..) |hz, i| {
            const g = @tan(std.math.pi * @min(hz, 0.45 * @as(f64, fs)) / fs);
            s.g[i / 4][i % 4] = g;
            s.norm[i / 4][i % 4] = 1 / (1 + g * (g + 1 / @as(f64, q)));
        }
        s.q = q;
    }
    if (fs != s.fs or s.attack != attack or s.release != release) {
        s.up = 1 - @exp(-1000 / (@as(f64, fs) * attack));
        s.down = 1 - @exp(-1000 / (@as(f64, fs) * release));
        s.attack = attack;
        s.release = release;
    }
    s.fs = fs;
}
fn bands(s: *const Self, m: *Memory, x: f32) Quad {
    var result: Quad = undefined;
    const v: V = @splat(x);
    const damp: V = @splat(1 / @as(f64, s.q));
    for (0..4) |i| {
        const b = (m.band[i] + s.g[i] * (v - m.low[i])) * s.norm[i];
        const l = m.low[i] + s.g[i] * b;
        m.band[i] = b + b - m.band[i];
        m.low[i] = l + l - m.low[i];
        result[i] = b * damp;
    }
    return result;
}
pub fn bank(s: *Self, x: f32, levels: [16]f32, tilt: f32) [4]f32 {
    const signals = s.bands(&s.analysis, x);
    var groups: [4]f32 = undefined;
    for (signals, 0..) |v, i| {
        var weights: V = undefined;
        inline for (0..4) |j| {
            const n = i * 4 + j;
            weights[j] = levels[n] * 0.01 * (1 + tilt * (@as(f32, @floatFromInt(n)) / 7.5 - 1));
        }
        groups[i] = @floatCast(@reduce(.Add, v * weights));
    }
    return groups;
}
pub fn vocode(s: *Self, mod: f32, carrier: f32, route: [16]f32, shift: i32, freeze: bool, drive: f32, floor: f32) [2]f32 {
    const input = s.bands(&s.analysis, mod);
    const output = s.bands(&s.synthesis, carrier);
    if (!freeze) for (0..4) |i| {
        const rect = @abs(input[i]);
        const rate = @select(f64, rect > s.env[i], @as(V, @splat(s.up)), @as(V, @splat(s.down)));
        s.env[i] += (rect - s.env[i]) * rate;
    };
    var sum: f64 = 0;
    var peak: f64 = 0;
    for (output, 0..) |x, i| {
        var weights: V = undefined;
        inline for (0..4) |j| {
            const src: i32 = @intFromFloat(@round(route[4 * i + j]));
            const n: usize = @intCast(@mod(src - 1 + shift, 16));
            const row: [4]f64 = s.env[n / 4];
            const e = row[n % 4];
            peak = @max(peak, e);
            weights[j] = if (src == 0) 0 else @min(1.5, @max(0, e - floor) * drive);
        }
        sum += @reduce(.Add, x * weights);
    }
    return .{ @floatCast(sum), @floatCast(peak) };
}
