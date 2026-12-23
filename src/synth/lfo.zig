//! The low-frequency shapes of Spectre-Filter.
const std = @import("std");
pub const names = [_][]const u8{
    "Sine",      "Triangle", "Saw up",  "Saw down", "Square",    "Pulse 10", "Pulse 25",   "Pulse 75", "Ramp expo", "Ramp log", "Sine fold",  "Sine abs",
    "Sine half", "Sine x2",  "Sine x3", "Cosine",   "Step 2",    "Step 3",   "Step 4",     "Step 5",   "Step 8",    "Stair up", "Stair down", "Rnd hold",
    "Rnd glide", "Chaos",    "Drift",   "Bounce",   "Ping pong", "Spike up", "Spike down", "Gate",     "Trapezoid", "S&H soft", "Wobble",     "Complex",
};
/// Beats per cycle.
pub const divisions = [_]f32{ 0.0625, 0.125, 0.25, 0.5, 1, 2, 4, 8, 16, 32 };
pub const division_names = [divisions.len][]const u8{ "1/64", "1/32", "1/16", "1/8", "1/4", "1/2", "1 bar", "2 bars", "4 bars", "8 bars" };

fn sin(turns: f32, offset: f32) f32 {
    return @sin(std.math.tau * turns + offset);
}
/// From -1 to 1, for a phase from 0 to 1.
pub fn value(shape: usize, p: f32) f32 {
    const s = sin(p, 0);
    const x = switch (shape) {
        1 => triangle(p),
        2 => 2 * p - 1,
        3 => 1 - 2 * p,
        4 => pulse(p, 0.5),
        5 => pulse(p, 0.10),
        6 => pulse(p, 0.25),
        7 => pulse(p, 0.75),
        8 => 2 * std.math.pow(f32, p, 2.35) - 1,
        9 => 1 - 2 * std.math.pow(f32, 1 - p, 2.35),
        10 => @sin(s * 2),
        11 => @abs(s) * 2 - 1,
        12 => @max(s, 0) * 2 - 1,
        13 => sin(p * 2, 0),
        14 => sin(p * 3, 0),
        15 => sin(p, std.math.pi / 2.0),
        16 => step(p, 2),
        17 => step(p, 3),
        18 => step(p, 4),
        19 => step(p, 5),
        20, 21 => step(p, 8),
        22 => -step(p, 8),
        23 => hold(p, 16),
        24 => glide(p, 16),
        25 => s * 0.52 + sin(p * 2.71, 0.4) * 0.31 + sin(p * 5.83, 1.7) * 0.17,
        26 => s * 0.55 + sin(p * 0.37, 1.2) * 0.3 + sin(p * 0.13, 2.5) * 0.15,
        27 => std.math.pow(f32, 1 - @abs(2 * p - 1), 0.42) * 2 - 1,
        28 => if (p < 0.5) 4 * p - 1 else 3 - 4 * p,
        29 => spike(p),
        30 => -spike(p),
        31 => if (p < 0.5) @as(f32, 1) else -0.35,
        32 => if (p < 0.18) p / 0.18 * 2 - 1 else if (p < 0.42) @as(f32, 1) else if (p < 0.68) 1 - (p - 0.42) / 0.26 * 2 else -1,
        33 => hold(p, 12) * 0.72 + triangle(fract(p * 12)) * 0.28,
        34 => s * 0.7 + sin(p * 5, 0) * 0.3,
        35 => s * 0.45 + triangle(fract(p * 2)) * 0.35 + glide(p, 8) * 0.2,
        else => s,
    };
    return std.math.clamp(x, -1, 1);
}
fn fract(x: f32) f32 {
    return x - @trunc(x);
}
fn pulse(p: f32, width: f32) f32 {
    return if (p < width) 1 else -1;
}
fn triangle(p: f32) f32 {
    return 1 - 4 * @abs(p - 0.5);
}
fn step(p: f32, comptime steps: f32) f32 {
    return 2 * @min(@floor(p * steps), steps - 1) / (steps - 1) - 1;
}
fn hold(p: f32, comptime steps: f32) f32 {
    return random(@floor(p * steps));
}
fn glide(p: f32, comptime steps: f32) f32 {
    const x = p * steps;
    const f = fract(x);
    const a = random(@floor(x));
    return a + (random(@floor(x) + 1) - a) * (f * f * (3 - 2 * f));
}
/// The same number for the same cell, so every cycle repeats.
fn random(cell: f32) f32 {
    // Small errors of the sine grow here, so it is rounded only once.
    const s: f32 = @floatCast(@sin(@as(f64, (cell + 1) * @as(f32, 12.9898))));
    return @abs(fract(s * @as(f32, 43758.547))) * 2 - 1;
}
fn spike(p: f32) f32 {
    const attack = std.math.pow(f32, 1 - @min(p / 0.08, 1), 0.18);
    return (attack * 0.45 + std.math.pow(f32, 1 - p, 5) * 0.55) * 2 - 1;
}
