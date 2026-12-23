//! The wave terrain oscillator of GLIESE_710. A path runs over a landscape
//! once per cycle and its height is the sound.
const std = @import("std");
const m = @import("math.zig");
const Terrain = @This();
pub const Path = enum { circle, ellipse, lissajous, spiral, line, drift };
pub const Quality = enum { off, auto, soft };
pub const Params = struct {
    path: Path = .circle,
    quality: Quality = .auto,
    x: f32 = 0.5,
    y: f32 = 0.5,
    radius_x: f32 = 0.35,
    radius_y: f32 = 0.35,
    zoom: f32 = 1,
    rotation: f32 = 0,
    size: f32 = 1,
    ratio_x: f32 = 1,
    ratio_y: f32 = 1.5,
    spiral: f32 = 0,
    drive: f32 = 1.5,
    offset: f32 = 0,
    smooth: f32 = 0,
    morph: f32 = 0,
};
const side = 128;
const blurs = 5;
const levels = 7;
/// The landscape and its blurred copies, then the same at half the size, and so on.
var land: [levels][1 + blurs][side * side]f32 = undefined;
var ready = false;
/// Main thread, before the first use.
pub fn prepare() void {
    if (ready) return;
    for (0..side) |row| for (0..side) |col| {
        const x = m.fl(col) / (side - 1);
        const y = m.fl(row) / (side - 1);
        const r = @sqrt((x - 0.5) * (x - 0.5) + (y - 0.5) * (y - 0.5));
        land[0][0][row * side + col] = m.clamp(0.52 * @sin((x * 5 + y * 2) * m.tau) + 0.34 * @sin((r * 13 - y * 1.5) * m.tau) + 0.18 * noise(x * 9, y * 9), -1, 1);
    };
    for (1..1 + blurs) |b| for (0..side) |y| for (0..side) |x| {
        const from = &land[0][b - 1];
        const up = (y + side - 1) % side * side;
        const down = (y + 1) % side * side;
        land[0][b][y * side + x] = (from[y * side + x] * 4 + from[y * side + (x + side - 1) % side] + from[y * side + (x + 1) % side] + from[up + x] + from[down + x]) * 0.125;
    };
    for (1..levels) |k| {
        const n = @as(usize, side) >> @intCast(k);
        for (0..1 + blurs) |b| for (0..n) |y| for (0..n) |x| {
            const from = &land[k - 1][b];
            const i = 2 * y * 2 * n + 2 * x;
            land[k][b][y * n + x] = (from[i] + from[i + 1] + from[i + 2 * n] + from[i + 2 * n + 1]) * 0.25;
        };
    }
    ready = true;
}
fn noise(x: f32, y: f32) f32 {
    const hash = struct {
        fn f(xi: i32, yi: i32) f32 {
            var h = @as(u32, @bitCast(xi)) *% 374761393 +% @as(u32, @bitCast(yi)) *% 668265263;
            h = (h ^ (h >> 13)) *% 1274126177;
            return m.fl((h ^ (h >> 16)) & 0xffffff) / 0xffffff;
        }
    }.f;
    const xi: i32 = @intFromFloat(@floor(x));
    const yi: i32 = @intFromFloat(@floor(y));
    const tx = x - @floor(x);
    const ty = y - @floor(y);
    const sx = tx * tx * (3 - 2 * tx);
    return m.lerp(m.lerp(hash(xi, yi), hash(xi + 1, yi), sx), m.lerp(hash(xi, yi + 1), hash(xi + 1, yi + 1), sx), ty * ty * (3 - 2 * ty)) * 2 - 1;
}
fn height(data: *const [side * side]f32, n: usize, x: f32, y: f32) f32 {
    const px = m.wrap(x) * m.fl(n);
    const py = m.wrap(y) * m.fl(n);
    const x0 = @as(usize, @intFromFloat(px)) % n;
    const y0 = @as(usize, @intFromFloat(py)) % n;
    const x1 = (x0 + 1) % n;
    const y1 = (y0 + 1) % n;
    const tx = px - @floor(px);
    return m.lerp(m.lerp(data[y0 * n + x0], data[y0 * n + x1], tx), m.lerp(data[y1 * n + x0], data[y1 * n + x1], tx), py - @floor(py));
}

phase: f32 = 0,
drift: [2]f32 = .{ 0.37, 0.61 },

pub fn restart(v: *Terrain) void {
    v.* = .{};
}
/// `morph` replaces the setting for this frame.
pub fn tick(v: *Terrain, p: *const Params, hz: f32, morph: f32, rate: f32) f32 {
    const step = m.clamp(hz, 0.01, rate * 0.45) / rate;
    const at = v.place(p);
    var level: usize = 0;
    if (p.quality != .off) {
        const reach = @max(1, m.tau * @max(p.radius_x, p.radius_y) * @max(0.25, p.size) * @max(p.ratio_x, p.ratio_y));
        const want = @log2(@max(1, step * side * reach / @max(1, p.zoom))) + @as(f32, if (p.quality == .soft) 1 else 0);
        level = @intFromFloat(@min(levels - 1, @round(want)));
    }
    const n = @as(usize, side) >> @intCast(level);
    var x = height(&land[level][0], n, at[0], at[1]);
    if (p.smooth > 0.001) x = m.lerp(x, height(&land[level][1 + @as(usize, @intFromFloat(@round(p.smooth * (blurs - 1))))], n, at[0], at[1]), p.smooth);
    if (morph > 0) {
        const r = @sqrt((at[0] - 0.5) * (at[0] - 0.5) + (at[1] - 0.5) * (at[1] - 0.5));
        const t = v.phase;
        const other = 0.45 * @sin(m.tau * (at[0] * 3 + t)) + 0.35 * @sin(m.tau * (at[1] * 5 - t * 0.5)) + 0.3 * @sin(m.tau * (r * 12 + t * 0.25));
        x = m.lerp(x, m.clamp(other, -1, 1), @min(1, morph));
    }
    v.phase = m.wrap(v.phase + step);
    return m.tanh((x + p.offset) * p.drive);
}
fn place(v: *Terrain, p: *const Params) [2]f32 {
    const t = v.phase;
    const rx = p.radius_x * p.size;
    const ry = p.radius_y * p.size;
    const ax = m.tau * t * p.ratio_x;
    const ay = m.tau * t * p.ratio_y;
    const x: f32, const y: f32 = switch (p.path) {
        .circle => .{ rx * @cos(m.tau * t), rx * @sin(m.tau * t) },
        .ellipse => .{ rx * @cos(ax), ry * @sin(ay) },
        .lissajous => .{ rx * @sin(ax + m.tau * 0.125), ry * @sin(ay) },
        .spiral => blk: {
            const r = 1 - p.spiral + p.spiral * t;
            break :blk .{ rx * r * @cos(ax), ry * r * @sin(ay) };
        },
        .line => .{ rx * (2 * t - 1), ry * 0.2 * @sin(ay) },
        .drift => blk: {
            const nx = noise(t * p.ratio_x * 4 + 11.7, v.drift[0]);
            const ny = noise(t * p.ratio_y * 4 + 23.1, v.drift[1]);
            v.drift = .{ m.wrap(v.drift[0] + 0.000073 + p.spiral * 0.0002), m.wrap(v.drift[1] + 0.000091 + p.spiral * 0.00017) };
            break :blk .{ rx * (0.72 * @cos(m.tau * t) + 0.56 * nx), ry * (0.72 * @sin(m.tau * t * 1.21) + 0.56 * ny) };
        },
    };
    const c = @cos(p.rotation * m.tau);
    const s = @sin(p.rotation * m.tau);
    return .{ m.wrap(p.x + (x * c - y * s) / p.zoom), m.wrap(p.y + (x * s + y * c) / p.zoom) };
}
