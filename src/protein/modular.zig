//! Scalar building blocks shared by the rack and the Protein interpreter.
//! Phase and angle are measured in turns. A ramp wraps at 1, including
//! when it runs backwards or the playhead jumps to a different beat.
const std = @import("std");
const Pair = @Vector(2, f32);

fn unit(x: f32) f32 {
    return x - @floor(x);
}

/// Stretch the first step of each pair and compress the second, keeping
/// both endpoints fixed. Even full swing leaves room for both steps.
pub fn swingphase(phase: f32, pairs: f32, amount: f32) f32 {
    const n = @round(std.math.clamp(pairs, 1, 16));
    const p = unit(phase) * n;
    const u = unit(p);
    const split = 0.5 + 0.45 * std.math.clamp(amount, -1, 1);
    const bent = if (u < split) 0.5 * u / split else 0.5 + 0.5 * (u - split) / (1 - split);
    return (@floor(p) + bent) / n;
}

/// Local playhead inside the repeat. Reversal starts over on each step.
pub fn stutter(phase: f32, steps: f32, repeats: f32, reverse: f32) f32 {
    const n = @round(std.math.clamp(steps, 1, 32));
    const count = @round(std.math.clamp(repeats, 1, 16));
    const at = unit(unit(phase) * n) * count;
    if (reverse >= 0.5 and @mod(@floor(at), 2) == 1) return 1 - unit(at);
    return unit(at);
}

pub const XY = struct { x: f32, y: f32, radius: f32, angle: f32 };

/// Rotate a coordinate pair counterclockwise. A stationary point at the
/// origin has a defined angle even when one input carries negative zero.
pub fn polar(x: f32, y: f32, turn: f32) XY {
    const tau = 2 * std.math.pi;
    const t = unit(turn);
    const radians = t * tau;
    const c = @cos(radians);
    const s = @sin(radians);
    return .{
        .x = x * c - y * s,
        .y = x * s + y * c,
        .radius = std.math.hypot(x, y),
        .angle = if (x == 0 and y == 0) 0 else unit(std.math.atan2(y, x) / tau + t),
    };
}

/// A continuous family of mu-law and A-law curves. Positive settings
/// encode, negative settings undo the same curve. Preserve headroom and
/// avoid precision loss as either curve approaches a straight line.
pub fn compand(sample: f32, curve: f32, law: f32) f32 {
    const x = @abs(sample);
    const strength = @min(@abs(curve), 1);
    if (x == 0 or x >= 1 or strength < 0.0001) return sample;
    const y = if (law < 0.5) blk: {
        const k = 8 * strength;
        const mu = @exp2(k) - 1;
        if (curve < 0) break :blk (@exp2(x * k) - 1) / mu;
        break :blk @log2(1 + mu * x) / k;
    } else blk: {
        const log_a = @log(@as(f32, 87.6)) * strength;
        const a = @exp(log_a);
        const norm = 1 + log_a;
        if (curve < 0) {
            const v = x * norm;
            break :blk if (v < 1) v / a else @exp(v - norm);
        }
        const v = a * x;
        break :blk (if (v < 1) v else 1 + @log(v)) / norm;
    };
    return std.math.copysign(y, sample);
}

pub fn spreadcv(input: f32, spread: f32, offset: f32, bias: f32) f32 {
    return input + bias + std.math.clamp(spread, -1, 1) * offset;
}

fn advance(row: anytype, input: @TypeOf(row[0]), feedback: f32, reverse: bool) void {
    const T = @TypeOf(input);
    const last = row.len - 1;
    const old = row[if (reverse) 0 else last];
    const amount = std.math.clamp(feedback, 0, 1);
    const f: T = if (T == Pair) @splat(amount) else amount;
    const one: T = if (T == Pair) @splat(1) else 1;
    const write = if (amount == 1) old else input * (one - f) + old * f;
    if (reverse) {
        std.mem.copyForwards(T, row[0..last], row[1..]);
        row[last] = write;
    } else {
        std.mem.copyBackwards(T, row[1..], row[0..last]);
        row[0] = write;
    }
}

pub fn shiftRow(row: []f32, input: f32, feedback: f32, reverse: bool) void {
    advance(row, input, feedback, reverse);
}

pub fn shift(values: *[8]Pair, input: Pair, feedback: f32, reverse: bool) void {
    advance(values, input, feedback, reverse);
}

test "phase transforms lock to pair boundaries and restart ping pong per step" {
    const near = std.testing.expectApproxEqAbs;
    for ([_]f32{ -1, 0, 1 }) |amount| {
        try near(@as(f32, 0.25), swingphase(0.25, 4, amount), 1e-6);
        try near(@as(f32, 0.125), swingphase((0.5 + 0.45 * amount) / 4, 4, amount), 1e-6);
    }
    try near(@as(f32, 0.75), stutter(0.15625, 4, 2, 1), 1e-6);
    try near(@as(f32, 0.25), stutter(-0.71875, 4, 2, 1), 1e-6);
}

test "companding reverses each curve and keeps the sign and stereo headroom" {
    for ([_]f32{ 0, 1 }) |law| for ([_]f32{ 0, 0.05, 0.7, 1 }) |strength| {
        for ([_]f32{ -1.2, -1, -0.72, -0.001, 0, 0.001, 0.5, 1 }) |x| {
            const y = compand(x, strength, law);
            try std.testing.expect(@abs(y) >= @abs(x) - 1e-6);
            try std.testing.expectApproxEqAbs(x, compand(y, -strength, law), 0.000002);
        }
    };
}

test "rotating preserves radius and both register formats advance the same way" {
    const xy = polar(0, 1, -0.25);
    try std.testing.expectApproxEqAbs(@as(f32, 1), xy.x, 1e-6);
    try std.testing.expectEqual(@as(f32, 0), xy.angle);
    try std.testing.expectEqual(@as(f32, 1), xy.radius);
    var mono: [8]f32 = @splat(0);
    var stereo: [8]Pair = @splat(@splat(0));
    for (0..30) |i| {
        const v: f32 = @floatFromInt(i);
        shiftRow(&mono, v, 0.3, i >= 15);
        shift(&stereo, .{ v, -v }, 0.3, i >= 15);
        for (mono, stereo) |a, b| try std.testing.expectEqual(Pair{ a, -a }, b);
    }
}
