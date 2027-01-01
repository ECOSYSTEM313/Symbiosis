//! A2 Motion. Fixed-size, offline inference on one explicit clip.
const std = @import("std");
const a1 = @import("gesture.zig");
pub const Note = struct { start: u32, length: u32, pitch: u7, velocity: u7 };
pub const Input = [8]f32;
pub const Output = [6]f32;
pub const hidden = 12;
pub const Weights = [9 * hidden + (hidden + 1) * 6]f32;
fn f(n: anytype) f32 {
    return @floatFromInt(n);
}

pub fn features(notes: []const Note, length: u32) !Input {
    if (length == 0 or notes.len == 0 or notes.len > 256) return error.InvalidPhrase;
    var x: Input = @splat(0);
    var first = length;
    var last: u32 = 0;
    for (notes) |n| {
        if (n.start >= length or n.length == 0 or n.velocity == 0) return error.InvalidPhrase;
        first = @min(first, n.start);
        last = @max(last, n.start);
    }
    var count: [2]u32 = @splat(0);
    var pitch: [2]u32 = @splat(0);
    var velocity: [2]u32 = @splat(0);
    for (notes) |n| {
        const end = @min(length, n.start +| n.length);
        for (0..4) |q| {
            if (@as(u64, n.start) * 4 < (q + 1) * length and @as(u64, end) * 4 > q * length)
                x[q] = @max(x[q], f(n.velocity) / 127);
        }
        for ([_]u32{ first, last }, 0..) |tick, i| if (n.start == tick) {
            count[i] += 1;
            pitch[i] += n.pitch;
            velocity[i] += n.velocity;
        };
        x[6] = @max(x[6], f(end) / f(length));
    }
    x[4] = std.math.clamp((f(pitch[1]) / f(count[1]) - f(pitch[0]) / f(count[0])) / 12, -1, 1);
    x[5] = (f(velocity[1]) / f(count[1]) - f(velocity[0]) / f(count[0])) / 127;
    x[7] = @min(1, f(notes.len) / 16);
    return x;
}

pub fn predict(w: *const Weights, x: Input) Output {
    var y: Output = w[w.len - 6 ..].*;
    for (0..hidden) |i| {
        var z = w[8 * hidden + i];
        for (x, 0..) |a, j| z += a * w[j * hidden + i];
        const h = std.math.tanh(z);
        for (&y, 0..) |*v, j| v.* += h * w[9 * hidden + i * 6 + j];
    }
    return y;
}

pub const Picks = struct {
    count: usize = 0,
    choices: [3]a1.Request = undefined,
};

/// Keep the best three distinct audible curves, including when depth clips.
pub fn rank(y: Output, length: u32, grid: u32, rest: f32) !Picks {
    if (grid == 0 or !(rest >= 0 and rest <= 1)) return error.BadRequest;
    for (y) |v| if (!std.math.isFinite(v)) return error.BadRequest;
    var picks = Picks{};
    var scores: [3]f32 = @splat(-std.math.inf(f32));
    var curves: [3]a1.Curve = undefined;
    for (std.enums.values(a1.Shape)) |shape| for ([_]u8{ 25, 50, 75 }) |depth| for ([_]bool{ false, true }) |late| for ([_]bool{ false, true }) |short| {
        const r = a1.Request{ .shape = shape, .depth = depth, .late = late, .return_early = short };
        const c = a1.propose(length, grid, rest, r) catch continue;
        const d = (f(depth) - 50) / 25 - y[3];
        const score = y[@backingInt(shape)] - 0.32 * d * d + 0.2 * (if (late) y[4] else -y[4]) + 0.2 * (if (short) y[5] else -y[5]);
        var at = picks.count;
        for (curves[0..picks.count], 0..) |saved, i| if (std.meta.eql(saved, c)) {
            at = i;
            break;
        };
        if (at < picks.count and score <= scores[at]) continue;
        if (at == 3 and score <= scores[2]) continue;
        if (at == picks.count) picks.count = @min(3, picks.count + 1);
        at = @min(at, 2);
        while (at > 0 and score > scores[at - 1]) : (at -= 1) {
            scores[at] = scores[at - 1];
            curves[at] = curves[at - 1];
            picks.choices[at] = picks.choices[at - 1];
        }
        scores[at] = score;
        curves[at] = c;
        picks.choices[at] = r;
    };
    if (picks.count == 0) return error.CoarseGrid;
    return picks;
}

pub fn suggest(notes: []const Note, length: u32, grid: u32, rest: f32) !Picks {
    return rank(predict(&@import("phrase_weights.zig").values, try features(notes, length)), length, grid, rest);
}

test "A2 follows opposing contours and respects loop edges and limited travel" {
    const rise = [_]Note{ .{ .start = 0, .length = 12, .pitch = 50, .velocity = 35 }, .{ .start = 48, .length = 16, .pitch = 67, .velocity = 120 } };
    const fall = [_]Note{ .{ .start = 0, .length = 12, .pitch = 67, .velocity = 120 }, .{ .start = 48, .length = 16, .pitch = 50, .velocity = 35 } };
    const t = std.testing;
    try t.expectEqual(a1.Shape.lift, (try suggest(&rise, 64, 1, 0.5)).choices[0].shape);
    try t.expectEqual(a1.Shape.dip, (try suggest(&fall, 64, 1, 0.5)).choices[0].shape);
    try t.expectError(error.InvalidPhrase, suggest(&.{}, 64, 1, 0.5));
    try t.expectError(error.CoarseGrid, suggest(&rise, 64, 32, 0.5));
    for ([_]f32{ 0, 0.5, 1 }) |rest| {
        const p = try suggest(&rise, 64, 1, rest);
        try t.expectEqual(3, p.count);
        for (p.choices, 0..) |r, i| {
            const c = try a1.propose(64, 1, rest, r);
            try t.expectEqual(c[0].share, c[4].share);
            for (p.choices[0..i]) |other| try t.expect(!std.meta.eql(c, try a1.propose(64, 1, rest, other)));
        }
    }
}
