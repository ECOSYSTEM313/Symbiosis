//! Joins the steps and the corners of a wave where they fall between two
//! samples. Drawn straight onto the samples, they would fold back as tones that
//! have nothing to do with the note. Here each of them is spread over the 32
//! samples around it, as a filter just below half the rate would do it.
//! Everything comes out 16 samples late.
const std = @import("std");
const Joint = @This();
pub const late = 16;
const taps = 2 * late;
const phases = 128;
const size = 64;
const Row = @Vector(taps, f32);
const Table = [phases + 1][taps]f32;

/// What a step and a corner lack, by the time since they happened.
var steps: Table = undefined;
var corners: Table = undefined;
var ready = false;
/// Main thread, before the first use.
pub fn prepare() void {
    if (ready) return;
    const parts = 8;
    const fine = phases * parts;
    const dt = 1.0 / @as(f64, fine);
    // The integral of the filter's response, and the integral of what that
    // lacks of a step, both added up from the left.
    var sum: f64 = 0;
    var lack: f64 = 0;
    const total = whole: {
        var x: f64 = 0;
        for (0..taps * fine) |i| x += kernel((@as(f64, @floatFromInt(i)) + 0.5) * dt - late) * dt;
        break :whole x;
    };
    for (0..taps * fine + 1) |i| {
        const t = @as(f64, @floatFromInt(i)) * dt - late;
        const missing = sum - @as(f64, if (t >= 0) 1 else 0);
        if (i % parts == 0) {
            const at = i / parts;
            const tap = at / phases;
            // The last column of one row is the first of the next.
            if (tap < taps) {
                steps[at % phases][tap] = @floatCast(missing);
                corners[at % phases][tap] = @floatCast(lack);
            }
            if (at % phases == 0 and tap > 0) {
                // Just before the step has happened, seen from the left.
                steps[phases][tap - 1] = @floatCast(if (tap == late) missing + 1 else missing);
                corners[phases][tap - 1] = @floatCast(lack);
            }
        }
        const more = kernel(t + dt / 2) * dt / total;
        lack += (sum + more / 2 - @as(f64, if (t >= 0) 1 else 0)) * dt;
        sum += more;
    }
    ready = true;
}
/// A sine over its angle under a Kaiser window: flat up to 0.38 of the rate,
/// and 80 dB down from 0.54 on.
fn kernel(t: f64) f64 {
    const u = t / late;
    if (@abs(u) >= 1) return 0;
    const w = std.math.tau * 0.46 * t;
    const sine = if (@abs(w) < 1e-9) 1 else @sin(w) / w;
    return 0.92 * sine * bessel(7.9 * @sqrt(1 - u * u)) / comptime bessel(7.9);
}
fn bessel(x: f64) f64 {
    @setEvalBranchQuota(10000);
    var sum: f64 = 1;
    var part: f64 = 1;
    for (1..40) |k| {
        const half = x / 2 / @as(f64, @floatFromInt(k));
        part *= half * half;
        sum += part;
    }
    return sum;
}

line: [size]f32 = @splat(0),
at: usize = 0,

fn add(j: *Joint, table: *const Table, amount: f32, since: f32) void {
    const x = std.math.clamp(since, 0, 1) * phases;
    const i: usize = @intFromFloat(@min(x, phases - 1));
    const t: Row = @splat(x - @as(f32, @floatFromInt(i)));
    const a: Row = table[i];
    const b: Row = table[i + 1];
    const row: [taps]f32 = (a + (b - a) * t) * @as(Row, @splat(amount));
    if (j.at + taps <= size) {
        const here = j.line[j.at..][0..taps];
        here.* = @as(Row, here.*) + @as(Row, row);
    } else for (row, 0..) |v, k| {
        j.line[(j.at + k) % size] += v;
    }
}
/// The wave jumped by `height`, and `since` is the share of a sample that has
/// passed since then.
pub fn step(j: *Joint, height: f32, since: f32) void {
    j.add(&steps, height, since);
}
/// The wave took a turn: its way per sample changed by `slope`.
pub fn corner(j: *Joint, slope: f32, since: f32) void {
    j.add(&corners, slope, since);
}
/// Takes the wave as it is and gives the one from 16 samples ago, joined.
pub fn next(j: *Joint, x: f32) f32 {
    j.line[(j.at + late) % size] += x;
    const y = j.line[j.at];
    j.line[j.at] = 0;
    j.at = (j.at + 1) % size;
    return y;
}
