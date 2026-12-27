const std = @import("std");
const Audio = @import("wav.zig").Audio;
fn f(x: usize) f64 {
    return @floatFromInt(x);
}
// Normalized overlap correlation summed across channels, sharing one lag.
fn match(s: Audio, out: []i16, at: usize, start: usize, n: usize) f64 {
    var xy: f64 = 0;
    var xx: f64 = 0;
    var yy: f64 = 0;
    var j: usize = 0;
    while (j < n) : (j += 4) {
        for (0..s.channels) |c| {
            const x: f64 = @floatFromInt(out[(at + j) * s.channels + c]);
            const y: f64 = @floatFromInt(s.data[(start + j) * s.channels + c]);
            xy += x * y;
            xx += x * x;
            yy += y * y;
        }
    }
    return xy / @sqrt(1 + xx * yy);
}
pub fn render(a: std.mem.Allocator, s: Audio, ratio: f64) ![]i16 {
    if (!std.math.isFinite(ratio) or ratio < 0.5 or ratio > 2) return error.InvalidDurationRatio;
    if (ratio == 1) return a.dupe(i16, s.data);
    const hop = s.rate / 50;
    const radius = s.rate / 100;
    if (s.frames() < 4 * hop) return error.TooShort;
    const frames: usize = @intFromFloat(@round(f(s.frames()) * ratio));
    const out = try a.alloc(i16, frames * s.channels);
    @memcpy(out[0 .. 2 * hop * s.channels], s.data[0 .. 2 * hop * s.channels]);
    var at = hop;
    while (at + hop < frames) : (at += hop) {
        const n = @min(2 * hop, frames - at);
        const nominal: usize = @intFromFloat(@round(f(at) / ratio));
        const center = @min(nominal, s.frames() - n);
        const lo = center -| radius;
        const hi = @min(s.frames() - n, center + radius);
        var best = center;
        var score: f64 = -2;
        for ([_]usize{ 8, 1 }) |step| {
            var k = if (step == 8) lo else @max(lo, best -| 8);
            const end = if (step == 8) hi else @min(hi, best + 8);
            while (k <= end) : (k += step) {
                const v = match(s, out, at, k, hop) - 0.025 * @abs(f(k) - f(center)) / f(radius);
                if (v > score) {
                    score = v;
                    best = k;
                }
            }
        }
        for (0..n) |j| {
            const weight = if (j < hop) 0.5 - 0.5 * @cos(std.math.pi * f(j) / f(hop)) else 1;
            for (0..s.channels) |c| {
                const p = (at + j) * s.channels + c;
                const y: f64 = @floatFromInt(s.data[(best + j) * s.channels + c]);
                if (j >= hop) {
                    out[p] = s.data[(best + j) * s.channels + c];
                    continue;
                }
                const x: f64 = @floatFromInt(out[p]);
                out[p] = @intFromFloat(@round(x + (y - x) * weight));
            }
        }
    }
    return out;
}
