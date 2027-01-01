//! Wave 16's factory tables. Fill them once during preparation. All frames share a
//! phase reference so moving the playhead interpolates partials continuously.
const std = @import("std");

pub const names = [_][]const u8{ "Analog Arc", "Solar Wind", "Glass Bell", "Vox Drift", "Fold Engine", "Pulse Loom", "User" };
pub const frames = 16;
const size = 2048;
const tau = std.math.tau;

fn fl(x: usize) f32 {
    return @floatFromInt(x);
}

fn mix(a: f32, b: f32, t: f32) f32 {
    return a + t * (b - a);
}

fn bell(x: f32, center: f32, width: f32) f32 {
    const d = (x - center) / width;
    return @exp(-0.5 * d * d);
}

/// The three formants move independently. Two upper formants converge as the
/// lowest moves down, opening into a higher vowel at the far end.
fn vowel(h: f32, pos: f32) f32 {
    const path = [_][3]f32{ .{ 2.4, 6.2, 20.0 }, .{ 4.7, 8.0, 19.0 }, .{ 6.3, 11.0, 22.0 }, .{ 3.5, 17.4, 21.4 }, .{ 2.4, 20.0, 24.6 } };
    const t = pos * (path.len - 1);
    const i: usize = @min(path.len - 2, @as(usize, @intFromFloat(t)));
    var v: f32 = 0;
    for (path[i], path[i + 1], [_]f32{ 0.80, 1.18, 1.7 }, [_]f32{ 0.73, 0.46, 0.23 }) |a, b, width, gain| {
        v += gain * bell(h, mix(a, b, t - fl(i)), width);
    }
    return v;
}

fn partials(frame: *[size]f32, which: usize, p: f32, sine: *const [size]f32) void {
    @memset(frame, 0);
    for (2..65) |k| {
        const h = fl(k);
        const gain = switch (which) {
            // A moving resonant ridge over a thinning harmonic bed.
            1 => 0.55 / h + 0.46 * bell(h, 3 + 37 * p * p, 1.1 + 2.6 * p),
            // Sparse overtones, with the emphasis passing from low to high.
            2 => switch (k) {
                2, 5, 7, 11, 14, 19, 26, 37, 51 => 0.07 + 0.65 * bell(@log2(h), 1.2 + 4.35 * p, 0.72),
                else => 0,
            },
            3 => vowel(h, p),
            else => unreachable,
        };
        if (gain < 0.0001) continue;
        // Stagger partial phases to avoid isolated impulse peaks.
        const shift = (k * k * 127 + k * 309) % size;
        for (frame, 0..) |*v, i| v.* += gain * sine[(i * k + shift) % size];
    }
    for (frame, sine) |*v, s| v.* += s;
}

fn analog(x: f32, p: f32, sine: f32) f32 {
    const t = p * 4;
    const tri = 1 - 4 * @abs(@min(x, 1.5 - x) - 0.25);
    const saw = 1 - 2 * x;
    const square: f32 = if (x < 0.5) 1 else -1;
    if (t < 1) return mix(sine, tri, t);
    if (t < 2) return mix(tri, saw, t - 1);
    if (t < 3) return mix(saw, square, t - 2);
    const width = mix(0.5, 0.14, t - 3);
    return if (@abs(x - 0.25) < width * 0.5) 1 else -1;
}

fn pulse(x: f32, center: f32, half: f32) f32 {
    const d = @abs(x - center);
    if (d >= half) return 0;
    return 0.5 + 0.5 * @cos(std.math.pi * d / half);
}

pub fn fill(which: usize, out: []f32) void {
    std.debug.assert(which < names.len - 1 and out.len == frames * size);
    var sine: [size]f32 = undefined;
    for (&sine, 0..) |*v, i| v.* = @sin(tau * fl(i) / size);
    for (0..frames) |f| {
        const p = fl(f) / (frames - 1);
        const frame = out[f * size ..][0..size];
        if (which >= 1 and which <= 3) {
            partials(frame, which, p, &sine);
        } else {
            for (frame, 0..) |*v, i| {
                const x = fl(i) / size;
                const s = sine[i];
                v.* = switch (which) {
                    0 => analog(x, p, s),
                    4 => 0.88 * s + @sin((1.2 + 12.6 * p) * s + 1.9 * p * sine[(2 * i) % size]),
                    5 => 0.52 * s + pulse(x, 0.16, 0.14 - p * 0.11) - pulse(x, 0.84, 0.14 - p * 0.11) +
                        0.78 * (pulse(x, 0.32 + p * 0.26, 0.08) - pulse(x, 0.68 - p * 0.26, 0.08)) +
                        0.44 * p * sine[(7 * i) % size],
                    else => unreachable,
                };
            }
        }
        var sum: f64 = 0;
        for (frame) |v| sum += v;
        const mean: f32 = @floatCast(sum / size);
        var peak: f32 = 0;
        for (frame) |v| peak = @max(peak, @abs(v - mean));
        for (frame) |*v| v.* = (v.* - mean) * (0.95 / peak);
    }
}

test "Wave 16 factory tables have stable fundamentals, distinct frames and no DC" {
    const a = std.testing.allocator;
    const data = try a.alloc(f32, frames * size);
    defer a.free(data);
    for (0..names.len - 1) |which| {
        fill(which, data);
        for (0..frames) |f| {
            var dc: f64 = 0;
            var first: f64 = 0;
            var peak: f32 = 0;
            var difference: f64 = 0;
            for (data[f * size ..][0..size], 0..) |v, i| {
                try std.testing.expect(std.math.isFinite(v));
                dc += v;
                peak = @max(peak, @abs(v));
                first += @sin(tau * fl(i) / size) * v;
                if (f != 0) difference += @abs(v - data[(f - 1) * size + i]);
            }
            try std.testing.expectApproxEqAbs(@as(f32, 0.95), peak, 1e-5);
            try std.testing.expect(@abs(dc / size) < 1e-6 and first / size > 0.035);
            if (f != 0) try std.testing.expect(difference / size > 0.001);
        }
    }
}
