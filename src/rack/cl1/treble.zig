//! Phase-aligned upper saw partials for the positive BRIGHT trim.
//! The learned 1..32 coefficients remain independent and editable.
const std = @import("std");
const n = 2048;
const limits = [_]usize{ 40, 52, 68, 88, 116, 152, 200, 256 };
const tables = blk: {
    @setEvalBranchQuota(3000000);
    var sine: [n]f64 = undefined;
    for (&sine, 0..) |*x, i| x.* = @sin(std.math.tau * @as(f64, @floatFromInt(i)) / n);
    var data: [limits.len][n + 1]f32 = undefined;
    for (0..n) |i| {
        var acc: f64 = 0;
        var h: usize = 33;
        for (limits, 0..) |last, k| {
            while (h <= last) : (h += 1) acc += sine[(i * h) % n] / @as(f64, @floatFromInt(h));
            data[k][i] = @floatCast(acc);
        }
    }
    for (&data) |*t| t[n] = t[0];
    break :blk data;
};
fn at(k: usize, phase: f64) f32 {
    const t = &tables[k];
    const f = phase * n;
    const i: usize = @intFromFloat(f);
    return t[i] + (t[i + 1] - t[i]) * @as(f32, @floatCast(f - @as(f64, @floatFromInt(i))));
}
/// Each upper table fades in only after all its partials clear 90% of Nyquist.
pub fn read(phase: f64, hz: f32, rate: f32) f32 {
    const budget = 0.45 * rate / hz;
    if (budget < 40) return 0;
    for (limits, 0..) |limit, k| {
        const start: f32 = @floatFromInt(limit);
        const end: f32 = @floatFromInt(if (k + 1 < limits.len) limits[k + 1] else 332);
        if (budget < end) {
            const lo = if (k == 0) 0 else at(k - 1, phase);
            return lo + (at(k, phase) - lo) * ((budget - start) / (end - start));
        }
    }
    return at(limits.len - 1, phase);
}
test "S5 Studio upper bank nulls high notes and matches the 33 through 256 sum" {
    const t = std.testing;
    try t.expectEqual(@as(f32, 0), read(0.1, 880, 48000));
    for ([_]f64{ 0, 0.125, 0.5625, 0.9375 }) |phase| {
        var sum: f64 = 0;
        for (33..257) |i| {
            const h: f64 = @floatFromInt(i);
            sum += @sin(std.math.tau * h * phase) / h;
        }
        try t.expectApproxEqAbs(@as(f32, @floatCast(sum)), read(phase, 55, 48000), 1e-6);
    }
}
