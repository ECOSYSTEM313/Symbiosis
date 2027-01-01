//! Band-limited resampling with a windowed sinc. The kernel is symmetric and
//! centred, so there is no delay to compensate: output sample n is the input
//! at time n / out_rate.
const std = @import("std");
const Watch = @import("model.zig").Watch;
const A = std.mem.Allocator;

/// Zero crossings kept on each side.
const half_width = 24;

fn kernel(d: f64, cutoff: f64, reach: f64) f64 {
    if (@abs(d) >= reach) return 0;
    const a = std.math.pi * cutoff * d;
    const sinc = if (d == 0) 1 else @sin(a) / a;
    const u = std.math.pi * d / reach;
    return sinc * (0.42 + 0.5 * @cos(u) + 0.08 * @cos(2 * u));
}

pub fn length(frames: usize, from: u32, to: u32) !usize {
    if (from == 0 or to == 0) return error.SampleRate;
    return @intCast((try std.math.mul(u64, frames, to) + from - 1) / from);
}

/// The caller frees the result. Outside the input is silence.
pub fn resample(gpa: A, x: []const f32, from: u32, to: u32) ![]f32 {
    return resampleWatched(gpa, x, from, to, .{});
}

pub fn resampleWatched(gpa: A, x: []const f32, from: u32, to: u32, watch: Watch) ![]f32 {
    try watch.pass(0, 1);
    const out = try gpa.alloc(f32, try length(x.len, from, to));
    errdefer gpa.free(out);
    if (from == to) {
        @memcpy(out, x);
        return out;
    }
    // Cut a little below the lower Nyquist frequency.
    const cutoff: f64 = 0.94 * @min(1, @as(f64, @floatFromInt(to)) / @as(f64, @floatFromInt(from)));
    const reach: f64 = half_width / cutoff;
    const span: i64 = @intFromFloat(@ceil(reach));
    // The integer time grid repeats after this many output samples.
    // Cache at most 512 KiB of coefficients, keeping sum order unchanged.
    const phases = to / std.math.gcd(from, to);
    const taps: usize = @intCast(2 * span + 2);
    const cache: []f64 = if (phases < out.len and taps <= 65536 / phases)
        try gpa.alloc(f64, taps * phases)
    else
        &.{};
    defer gpa.free(cache);
    for (out, 0..) |*y, n| {
        if (n % 2048 == 0) try watch.pass(n, out.len);
        // Exact in integers, so the grid cannot drift.
        const scaled = @as(u64, n) * from;
        const base: i64 = @intCast(scaled / to);
        const part = @as(f64, @floatFromInt(scaled % to)) / @as(f64, @floatFromInt(to));
        const offset = n % phases * taps;
        var sum: f64 = 0;
        var weight: f64 = 0;
        var k: i64 = base - span;
        while (k <= base + span + 1) : (k += 1) {
            const index = offset + @as(usize, @intCast(k - base + span));
            const h = if (cache.len > 0 and n >= phases) cache[index] else blk: {
                const value = kernel(@as(f64, @floatFromInt(k - base)) - part, cutoff, reach);
                if (cache.len > 0) cache[index] = value;
                break :blk value;
            };
            if (h == 0) continue;
            weight += h;
            if (k >= 0 and k < x.len) sum += h * x[@intCast(k)];
        }
        y.* = @floatCast(sum / weight);
    }
    return out;
}

const T = std.testing;

test "a passband sine keeps its timing and level; an alias is removed" {
    var x: [4800]f32 = undefined;
    for ([_]struct { hz: f64, keep: bool }{ .{ .hz = 440, .keep = true }, .{ .hz = 6000, .keep = true }, .{ .hz = 11000, .keep = false } }) |case| {
        for (&x, 0..) |*v, i| v.* = @floatCast(@sin(2 * std.math.pi * case.hz * @as(f64, @floatFromInt(i)) / 48000));
        const y = try resample(T.allocator, &x, 48000, 16000);
        defer T.allocator.free(y);
        try T.expectEqual(@as(usize, 1600), y.len);
        for (y[200..1400], 200..) |v, n| {
            const want: f64 = if (case.keep) @sin(2 * std.math.pi * case.hz * @as(f64, @floatFromInt(n)) / 16000) else 0;
            try T.expectApproxEqAbs(want, @as(f64, v), 2e-3);
        }
    }
    try T.expectEqual(@as(usize, 3), try length(7, 44100, 16000));
}
