//! Lark: a singer for each key. A soft pulse as of the glottis, with breath and a
//! trace of the octave above, goes through four resonators side by side, which stand
//! where the mouth and throat of a singer have theirs for a vowel.
//!
//! The vowel can stay, or walk a path of four: each is held and then slides into the
//! next. Between two vowels the resonators move in octaves and not in hertz.
const std = @import("std");
const m = @import("math.zig");
const Pair = m.Pair;
const Choir = @This();

pub const Vowel = enum { ooh, oh, ah, eh, ee };
pub const Path = enum { still, round, to_and_fro, once };
pub const Params = struct {
    /// Where it stands without a path: from "ooh" at 0 over "oh", "ah" and "eh" to
    /// "ee" at 1.
    vowel: f32 = 0,
    /// From a low voice at 0 to a high one at 1.
    voice: f32 = 0.75,
    /// Smaller and larger heads, in octaves.
    size: f32 = 0,
    sharp: f32 = 0.5,
    breath: f32 = 0.2,
    halo: f32 = 0.2,
    pressed: f32 = 0.35,
    vibrato: f32 = 0.3,
    path: Path = .still,
    stages: [4]Vowel = .{ .ooh, .ah, .ee, .oh },
    hold: f32 = 0.5,
    glide: f32 = 0.4,
    spread: f32 = 0.6,
};

const Formant = struct { hz: [4]f32, wide: [4]f32, loud: [4]f32 };
/// Low and high voice, each in the order of `Vowel`. Frequencies and widths in hertz,
/// levels as factors.
const mouths = [2][5]Formant{
    .{
        .{ .hz = .{ 310, 740, 2240, 3250 }, .wide = .{ 65, 85, 125, 160 }, .loud = .{ 1, 0.45, 0.13, 0.06 } },
        .{ .hz = .{ 460, 840, 2360, 3300 }, .wide = .{ 75, 95, 130, 165 }, .loud = .{ 1, 0.53, 0.16, 0.08 } },
        .{ .hz = .{ 680, 1140, 2450, 3380 }, .wide = .{ 85, 110, 140, 175 }, .loud = .{ 1, 0.63, 0.2, 0.1 } },
        .{ .hz = .{ 500, 1750, 2500, 3400 }, .wide = .{ 70, 100, 140, 180 }, .loud = .{ 1, 0.5, 0.25, 0.12 } },
        .{ .hz = .{ 280, 2120, 2780, 3520 }, .wide = .{ 60, 105, 145, 180 }, .loud = .{ 1, 0.56, 0.28, 0.16 } },
    },
    .{
        .{ .hz = .{ 375, 920, 2680, 3780 }, .wide = .{ 72, 95, 145, 185 }, .loud = .{ 1, 0.47, 0.16, 0.09 } },
        .{ .hz = .{ 560, 1040, 2760, 3840 }, .wide = .{ 82, 108, 148, 188 }, .loud = .{ 1, 0.56, 0.2, 0.11 } },
        .{ .hz = .{ 860, 1360, 2860, 3920 }, .wide = .{ 95, 125, 155, 195 }, .loud = .{ 1, 0.67, 0.25, 0.14 } },
        .{ .hz = .{ 600, 2200, 2950, 3950 }, .wide = .{ 75, 115, 155, 195 }, .loud = .{ 1, 0.53, 0.3, 0.16 } },
        .{ .hz = .{ 340, 2580, 3190, 3980 }, .wide = .{ 68, 120, 160, 200 }, .loud = .{ 1, 0.6, 0.33, 0.2 } },
    },
};

phase: f32 = 0,
above: f32 = 0,
wobble: f32 = 0,
/// Seconds since the key. A small number would count slower after two minutes, and
/// stop after eight.
age: f64 = 0,
z: [4][2]f32 = @splat(@splat(0)),
g: [4]f32 = @splat(0),
k: [4]f32 = @splat(1),
gain: [4]f32 = @splat(0),
air: f32 = 0,
seed: u32 = 0x51a7,
/// Frames until the resonators are tuned again.
wait: u32 = 0,
/// Where the singer stands, from left to right.
place: f32 = 0,

/// Where the singers of one to eight keys stand.
const places = [8]f32{ -0.15, 0.2, -0.55, 0.5, -0.85, 0.8, 0.05, -0.35 };

pub fn start(v: *Choir, p: *const Params, voice: usize) void {
    _ = p;
    v.* = .{ .seed = 0x51a7 +% @as(u32, @intCast(voice)) *% 7919, .wobble = m.fl(voice) * 0.37, .place = places[voice % places.len] };
}

/// Where the path is after this many seconds: from which vowel, to which, and how far.
pub fn at(p: *const Params, seconds: f32) struct { from: f32, to: f32, part: f32 } {
    if (p.path == .still) return .{ .from = p.vowel * 4, .to = p.vowel * 4, .part = 0 };
    const hold = @max(p.hold, 0.02);
    const glide = @max(p.glide, 0.02);
    const each = hold + glide;
    const count = @floor(seconds / each);
    const into = seconds - count * each;
    const n: u32 = @intFromFloat(@min(count, 1e6));
    const here = stageOf(p.path, n);
    const next = stageOf(p.path, n + 1);
    const t = m.clamp((into - hold) / glide, 0, 1);
    return .{
        .from = m.fl(@intFromEnum(p.stages[here])),
        .to = m.fl(@intFromEnum(p.stages[next])),
        .part = t * t * (3 - 2 * t),
    };
}
fn stageOf(path: Path, n: u32) usize {
    return switch (path) {
        .still => 0,
        .round => n % 4,
        .to_and_fro => if (n % 6 < 4) n % 6 else 6 - n % 6,
        .once => @min(n, 3),
    };
}
/// The mouth between two vowels of the table, at a place from 0 to 4.
fn mouth(sex: usize, place: f32) Formant {
    const x = m.clamp(place, 0, 4);
    const i: usize = @intFromFloat(@min(x, 3));
    const t = x - m.fl(i);
    var out: Formant = undefined;
    for (0..4) |f| {
        const a = &mouths[sex][i];
        const b = &mouths[sex][i + 1];
        out.hz[f] = a.hz[f] * @exp2(t * std.math.log2(b.hz[f] / a.hz[f]));
        out.wide[f] = m.lerp(a.wide[f], b.wide[f], t);
        out.loud[f] = m.lerp(a.loud[f], b.loud[f], t);
    }
    return out;
}
/// How loud a tone of this pitch comes out of a mouth that stands still, in dB.
pub fn response(p: *const Params, hz: f32) f32 {
    const low = mouth(0, p.vowel * 4);
    const up = mouth(1, p.vowel * 4);
    const high = m.clamp(p.voice, 0, 1);
    const sharp = 0.5 + 1.8 * m.clamp(p.sharp, 0, 1);
    var re: f32 = 0;
    var im: f32 = 0;
    for (0..4) |f| {
        const mid = low.hz[f] * @exp2(high * std.math.log2(up.hz[f] / low.hz[f]) + p.size);
        const q = m.clamp(mid * sharp / m.lerp(low.wide[f], up.wide[f], high), 1.5, 40);
        // A band of the second order, which lets its middle through at its level.
        const off = q * (hz / mid - mid / hz);
        const level = m.lerp(low.loud[f], up.loud[f], high) / (1 + off * off);
        re += level;
        im -= level * off;
    }
    return 10 * std.math.log10(re * re + im * im + 1e-9);
}
/// Sets the four resonators. `mod` moves the vowel.
fn shape(v: *Choir, p: *const Params, mod: f32, rate: f32) void {
    const way = at(p, @floatCast(v.age));
    const shift = if (std.math.isFinite(mod)) mod * 4 else 0;
    var voices: [2]Formant = undefined;
    for (&voices, 0..) |*o, sex| {
        const a = mouth(sex, way.from + shift);
        const b = mouth(sex, way.to + shift);
        for (0..4) |f| {
            o.hz[f] = a.hz[f] * @exp2(way.part * std.math.log2(b.hz[f] / a.hz[f]));
            o.wide[f] = m.lerp(a.wide[f], b.wide[f], way.part);
            o.loud[f] = m.lerp(a.loud[f], b.loud[f], way.part);
        }
    }
    const high = m.clamp(p.voice, 0, 1);
    const sharp = 0.5 + 1.8 * m.clamp(p.sharp, 0, 1);
    for (0..4) |f| {
        const hz = m.clamp(voices[0].hz[f] * @exp2(high * std.math.log2(voices[1].hz[f] / voices[0].hz[f]) + p.size), 60, rate * 0.42);
        const q = m.clamp(hz * sharp / m.lerp(voices[0].wide[f], voices[1].wide[f], high), 1.5, 40);
        v.g[f] = @tan(m.pi * hz / rate);
        v.k[f] = 1 / q;
        // A band of this form lets its middle through at Q times its input.
        v.gain[f] = m.lerp(voices[0].loud[f], voices[1].loud[f], high) / q;
    }
}

/// `mod` moves the vowel, and `bend` is what else moves the pitch.
pub fn tick(v: *Choir, p: *const Params, hz: f32, mod: f32, rate: f32) Pair {
    if (v.wait == 0) {
        v.shape(p, mod, rate);
        v.wait = 32;
    }
    v.wait -= 1;
    const dt = 1 / rate;
    v.age += dt;
    // Singers begin straight and let the voice sway afterwards.
    v.wobble = m.wrap(v.wobble + 5.3 * dt);
    const bloom = m.clamp((@as(f32, @floatCast(v.age)) - 0.25) / 0.6, 0, 1);
    const sway = @sin(m.tau * v.wobble) * p.vibrato * bloom * 0.012;
    const step = m.clamp(hz * (1 + sway), 20, rate * 0.2) * dt;
    v.phase = m.wrap(v.phase + step);
    v.above = m.wrap(v.above + 2 * step);
    // The breath of the glottis: open for a part of the cycle, then shut.
    const open = 0.7 - 0.35 * m.clamp(p.pressed, 0, 1);
    const t = v.phase;
    const pulse: f32 = if (t < open) blk: {
        const u = t / open;
        break :blk 6.75 * u * u * (1 - u);
    } else 0;
    // What the pulses are is how fast that air changes.
    const u = t / open;
    const flow: f32 = if (t < open) 6.75 * (2 * u - 3 * u * u) / 8 else 0;
    v.air += (m.bipolar(&v.seed) - v.air) * 0.55;
    const x = flow + 0.25 * (pulse - 0.29 * open) + p.halo * 0.18 * @sin(m.tau * v.above) + v.air * p.breath * (0.12 + 0.3 * pulse);
    var y: f32 = 0;
    for (0..4) |f| {
        const g = v.g[f];
        const a1 = 1 / (1 + g * (g + v.k[f]));
        const a2 = g * a1;
        const a3 = g * a2;
        const v3 = x - v.z[f][1];
        const band = a1 * v.z[f][0] + a2 * v3;
        const low = v.z[f][1] + a2 * v.z[f][0] + a3 * v3;
        v.z[f] = .{ 2 * band - v.z[f][0], 2 * low - v.z[f][1] };
        y += band * v.gain[f];
    }
    const side = v.place * m.clamp(p.spread, 0, 1);
    return Pair{ @min(1, 1 - side), @min(1, 1 + side) } * m.both(std.math.tanh(y * 2.2));
}
