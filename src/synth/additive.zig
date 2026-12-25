//! Aspen Grove: additive synthesis, many trunks from one root. Up to sixty-four
//! partials, eight at a time, each with its own loudness and place. What a
//! wavetable cannot do is done here while the note sounds: partials that are
//! stretched out of tune, shifted all by the same number of cycles, combed, or
//! left to come in one after the other.
const std = @import("std");
const m = @import("math.zig");
const Pair = m.Pair;
const Additive = @This();

pub const lanes = 8;
pub const groups = 8;
pub const partials = lanes * groups;
/// Frames between two looks at the settings.
const block = 64;
const V = @Vector(lanes, f32);

pub const Spectrum = enum { saw, square, triangle, organ, bright, hollow, vowel_a, vowel_o, glass, metal };
pub const names = [_][]const u8{ "Saw", "Square", "Triangle", "Organ", "Bright", "Hollow", "Vowel A", "Vowel O", "Glass", "Metal" };
pub const Params = struct {
    from: Spectrum = .saw,
    into: Spectrum = .organ,
    morph: f32 = 0,
    count: u32 = 48,
    /// -1 for dull to 1 for flat.
    tilt: f32 = 0,
    /// How loud the even partials are, 0 to 1.
    even: f32 = 1,
    /// -1 squeezes the partials together, 1 pulls them apart as in a stiff string.
    stretch: f32 = 0,
    /// Added to every partial, in cycles per second.
    shift: f32 = 0,
    comb: f32 = 0,
    /// Partials from one tooth of the comb to the next.
    teeth: f32 = 4,
    formant: f32 = 1200,
    peak: f32 = 0,
    /// Above nothing, high partials come late. Below, they die early.
    bloom: f32 = 0,
    shimmer: f32 = 0,
    /// Odd partials to the left and even ones to the right.
    spread: f32 = 0,
};

phase: [groups]V = @splat(@splat(0)),
left: [groups]V = @splat(@splat(0)),
right: [groups]V = @splat(@splat(0)),
left_step: [groups]V = @splat(@splat(0)),
right_step: [groups]V = @splat(@splat(0)),
ratio: [groups]V = @splat(@splat(1)),
/// Frames until the settings are looked at again.
wait: u32 = 0,
/// Seconds since the key went down.
age: f32 = 0,
/// Groups with anything to say.
live: usize = 0,

pub fn restart(v: *Additive) void {
    v.wait = 0;
    v.age = 0;
}

/// Where the partial `h`, from one, stands above the note.
pub fn place(p: *const Params, h: f32) f32 {
    if (p.stretch >= 0) return h * @sqrt(1 + 0.004 * p.stretch * p.stretch * (h * h - 1));
    return std.math.pow(f32, h, 1 + 0.35 * p.stretch);
}

fn vowel(f: f32, at: [3]f32) f32 {
    var sum: f32 = 0.04;
    for (at, [_]f32{ 1, 0.6, 0.25 }, [_]f32{ 90, 120, 180 }) |middle, gain, wide| {
        const x = (f - middle) / wide;
        sum += gain * @exp(-0.5 * x * x);
    }
    return sum;
}

fn shape(s: Spectrum, n: u32, f: f32) f32 {
    const h: f32 = @floatFromInt(n);
    const odd = n & 1 == 1;
    return switch (s) {
        .saw => 1 / h,
        .square => if (odd) 1 / h else 0,
        .triangle => if (odd) 1 / (h * h) else 0,
        // The drawbars of an organ with tone wheels.
        .organ => switch (n) {
            1 => 1,
            2 => 0.75,
            3 => 0.55,
            4 => 0.45,
            6 => 0.32,
            8 => 0.28,
            10 => 0.12,
            12 => 0.16,
            16 => 0.14,
            else => 0,
        },
        .bright => 1 / @sqrt(h),
        .hollow => if (odd) std.math.pow(f32, h, -0.7) else 0.04 / h,
        .vowel_a => vowel(f, .{ 730, 1090, 2440 }) / std.math.pow(f32, h, 0.35),
        .vowel_o => vowel(f, .{ 570, 840, 2410 }) / std.math.pow(f32, h, 0.35),
        // Only the square numbers.
        .glass => blk: {
            const root: u32 = @intFromFloat(@round(@sqrt(h)));
            break :blk if (root * root == n) 1 / @sqrt(h) * 1.6 else 0;
        },
        // Loud and soft with no rule to be heard, the same every time.
        .metal => @as(f32, @floatFromInt((n *% 2654435761) >> 24)) / 255 / std.math.pow(f32, h, 0.55),
    };
}

/// How loud each partial is for a note of `hz`, `age` seconds after its key.
/// Nothing above what the rate can hold.
pub fn amplitudes(p: *const Params, hz: f32, age: f32, rate: f32, out: *[partials]f32) void {
    const count = std.math.clamp(p.count, 1, partials);
    for (out, 0..) |*a, i| {
        const n: u32 = @intCast(i + 1);
        if (n > count) {
            a.* = 0;
            continue;
        }
        const h: f32 = @floatFromInt(n);
        const f = @abs(place(p, h) * hz + p.shift);
        var x = m.lerp(shape(p.from, n, f), shape(p.into, n, f), m.clamp(p.morph, 0, 1));
        if (p.tilt != 0) x *= std.math.pow(f32, h, p.tilt);
        if (n & 1 == 0) x *= p.even;
        if (p.comb > 0) x *= 1 - p.comb * (0.5 - 0.5 * @cos(m.tau * (h - 1) / @max(2, p.teeth)));
        if (p.peak > 0) {
            const d = (f - p.formant) / (p.formant * 0.16 + 40);
            x *= 1 + p.peak * 7 * @exp(-0.5 * d * d);
        }
        const up = (h - 1) / (partials - 1);
        if (p.bloom > 0) {
            const due = p.bloom * p.bloom * 4 * up;
            if (due > 0) x *= m.clamp(age / due, 0, 1);
        } else if (p.bloom < 0) x *= @exp(-age * p.bloom * p.bloom * 24 * up);
        if (p.shimmer > 0) x *= @max(0, 1 + p.shimmer * @sin(m.tau * age * (0.6 + 0.37 * @as(f32, @floatFromInt((n *% 40503) % 11))) + h * 2.4));
        // Gone before it could fold back.
        x *= m.clamp((0.47 - f / rate) / 0.07, 0, 1);
        a.* = x;
    }
}

fn set(v: *Additive, p: *const Params, hz: f32, rate: f32) void {
    var wanted: [partials]f32 = undefined;
    amplitudes(p, hz, v.age, rate, &wanted);
    // As loud as the spectrum is, whatever has not come in yet.
    var full: [partials]f32 = undefined;
    var still = p.*;
    still.bloom = 0;
    still.shimmer = 0;
    amplitudes(&still, hz, v.age, rate, &full);
    var power: f32 = 0;
    for (full) |a| power += a * a;
    const gain = 0.5 / @max(0.35, @sqrt(power));
    v.live = 0;
    for (0..groups) |g| {
        var l: [lanes]f32 = undefined;
        var r: [lanes]f32 = undefined;
        var ratio: [lanes]f32 = undefined;
        for (0..lanes) |k| {
            const i = g * lanes + k;
            const h: f32 = @floatFromInt(i + 1);
            ratio[k] = place(p, h);
            const side: f32 = if (i & 1 == 0) -1 else 1;
            const at = m.pan(side * p.spread * @min(1, (h - 1) / 6));
            l[k] = wanted[i] * gain * at[0];
            r[k] = wanted[i] * gain * at[1];
        }
        v.ratio[g] = ratio;
        v.left_step[g] = (@as(V, l) - v.left[g]) / @as(V, @splat(block));
        v.right_step[g] = (@as(V, r) - v.right[g]) / @as(V, @splat(block));
        if (@reduce(.Add, @as(V, l) + @as(V, r)) > 0 or @reduce(.Add, v.left[g] + v.right[g]) > 0) v.live = g + 1;
    }
    v.age += block / rate;
    v.wait = block;
}

/// `mod` moves the morph for this block.
pub fn tick(v: *Additive, p: *const Params, hz: f32, mod: f32, rate: f32) Pair {
    if (v.wait == 0) {
        var now = p.*;
        now.morph = m.clamp(p.morph + mod, 0, 1);
        v.set(&now, hz, rate);
    }
    v.wait -= 1;
    const step: V = @splat(hz / rate);
    const shift: V = @splat(p.shift / rate);
    var left: V = @splat(0);
    var right: V = @splat(0);
    for (0..v.live) |g| {
        v.left[g] += v.left_step[g];
        v.right[g] += v.right_step[g];
        const next = v.phase[g] + v.ratio[g] * step + shift;
        v.phase[g] = next - @floor(next);
        // A parabola, bent once more, is a sine to one part in a thousand.
        const x = v.phase[g] - @round(v.phase[g]);
        var y = x * @as(V, @splat(8)) - x * @abs(x) * @as(V, @splat(16));
        y += (y * @abs(y) - y) * @as(V, @splat(0.225));
        left += y * v.left[g];
        right += y * v.right[g];
    }
    return .{ @reduce(.Add, left), @reduce(.Add, right) };
}
