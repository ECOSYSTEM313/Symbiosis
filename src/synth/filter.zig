//! The filter of GLIESE_710 with all of its models. One of these filters one
//! channel, because the driven models depend on what passes through them.
const std = @import("std");
const m = @import("math.zig");
const Filter = @This();
pub const Mode = enum { lp12, lp24, hp12, hp24, band, notch, peak, low_shelf, high_shelf, comb, am, ring, ladder12, ladder18, ladder24, sem, ms, formant, juno106, juno60, jupiter4, jupiter8, tb303, prophet5_2, prophet5_3, prophet600, prophet6, pro_one, prism, alt_ladder, warm_ladder };
pub const names = [_][]const u8{ "LP 12", "LP 24", "HP 12", "HP 24", "Band", "Notch", "Peak", "Low shelf", "High shelf", "Comb", "AM", "Ring", "Ladder 12", "Ladder 18", "Ladder 24", "Mira F45", "Rhea F48", "Formant", "Lyra I", "Lyra II", "Orbit I", "Orbit II", "Ion F47", "Pollux F44", "Castor F43", "Pulse I", "Pulse II", "Castor II", "Prism", "Alt ladder", "Warm ladder" };
pub const Params = struct {
    mode: Mode = .lp12,
    resonance: f32 = 0,
    drive: f32 = 0,
    morph: f32 = 0.5,
    saturation: f32 = 0.35,
    bass: f32 = 0,
    mix: f32 = 1,
    /// Runs of the driven models per sample.
    over: u32 = 1,
};
const comb_size = 4096;

z: [4]f32 = @splat(0),
/// Slow memories. Each model gives them its own meaning.
a: f32 = 0,
b: f32 = 0,
c: f32 = 0,
d: f32 = 0,
/// Where the cutoff has crept to, in the models whose cutoff takes time.
crept: f32 = 1000,
mode: Mode = .lp12,
head: usize = 0,
comb: [comb_size]f32 = @splat(0),
tangent: Tangent = .{},

/// Most frames ask for the same few cutoffs again, and tangents are slow.
const Tangent = struct {
    known: [4]f32 = @splat(-1),
    value: [4]f32 = @splat(0),
    fn at(t: *Tangent, slot: usize, cutoff: f32, rate: f32) f32 {
        const x = m.pi * cutoff / rate;
        if (t.known[slot] != x) {
            t.known[slot] = x;
            t.value[slot] = @tan(x);
        }
        return t.value[slot];
    }
    fn pole(t: *Tangent, slot: usize, cutoff: f32, rate: f32) f32 {
        const g = t.at(slot, cutoff, rate);
        return g / (1 + g);
    }
};

pub fn clear(f: *Filter, mode: Mode) void {
    f.z = @splat(0);
    f.a = 0;
    f.b = 0;
    f.c = 0;
    f.d = 0;
    f.crept = if (mode == .tb303) 900 else 1000;
    f.mode = mode;
    f.head = 0;
    @memset(&f.comb, 0);
}
/// `side` is the second signal that the AM and ring modes multiply with.
pub fn tick(f: *Filter, p: *const Params, x: f32, cutoff: f32, side: f32, rate: f32) f32 {
    if (f.mode != p.mode) f.clear(p.mode);
    const cut = m.clamp(cutoff, 20, rate * 0.49);
    const y = switch (p.mode) {
        .lp12, .lp24, .hp12, .hp24, .band, .notch => f.clean(p, driven(p, x), cut, rate),
        .peak, .low_shelf, .high_shelf => f.equal(p, driven(p, x), cut, rate),
        .comb => f.combed(p, x, cut, rate),
        .formant => f.vowel(p, x, cut, rate),
        .am => blk: {
            const d = driven(p, x);
            const own = (2 * @abs(d) - 1) * p.resonance * 0.45;
            break :blk saturate(d * (1 + side * (0.5 + p.resonance) + own), p.saturation * 0.45 + p.resonance * 0.2);
        },
        .ring => blk: {
            const d = driven(p, x);
            const by = m.clamp(side * (1 + p.resonance) + (2 * @abs(d) - 1) * p.resonance, -1, 1);
            break :blk saturate(d * by * (1 + p.resonance * 0.5), p.saturation * 0.45 + p.resonance * 0.2);
        },
        else => blk: {
            var out: f32 = 0;
            const fast = rate * m.fl(p.over);
            for (0..p.over) |_| out = switch (p.mode) {
                .ladder12, .ladder18, .ladder24 => f.ladder(p, x, cut, fast),
                .alt_ladder, .warm_ladder => f.other(p, x, cut, fast),
                .tb303 => f.acid(p, x, cut, fast),
                .prophet5_2, .prophet5_3, .prophet600, .prophet6, .pro_one => f.sequential(p, x, cut, fast),
                .juno106, .juno60, .jupiter4, .jupiter8 => f.roland(p, x, cut, fast),
                .sem => f.oberheim(p, x, cut, fast),
                .ms => f.korg(p, x, cut, fast),
                else => f.prism(p, x, cut, fast),
            };
            break :blk out;
        },
    };
    const out = x + (y - x) * p.mix;
    return if (std.math.isFinite(out)) m.clamp(out, -1.5, 1.5) else blk: {
        f.clear(p.mode);
        break :blk 0;
    };
}

fn driven(p: *const Params, x: f32) f32 {
    return if (p.drive > 0) m.tanh(x * (1 + p.drive * 4)) else x;
}
fn saturate(x: f32, raw: f32) f32 {
    const amount = m.clamp(raw, 0, 1);
    if (amount <= 0.0001) return x;
    const gain = 1 + amount * 5;
    return m.tanh(x * gain) / m.tanh(gain);
}
/// A limiter whose gain at rest is one. `lean` shifts it off centre.
fn limit(x: f32, raw: f32, k: f32, lean: f32, back: f32) f32 {
    const amount = m.clamp(raw, 0, 1);
    if (amount <= 0.0001) return x;
    const drive = 1 + amount * k;
    return m.tanh((x + lean) * drive) / drive - back;
}
fn safe(x: f32) f32 {
    return m.clamp(x, -8, 8);
}
fn slow(cutoff: f32, rate: f32) f32 {
    return m.clamp(1 - @exp(-m.tau * cutoff / rate), 0.0001, 0.995);
}
fn power(x: f32, e: f32) f32 {
    return if (x <= 0) 0 else @exp2(@log2(x) * e);
}

const Bands = struct { low: f32, band: f32, high: f32 };
fn variable(f: *Filter, i: usize, x: f32, g: f32, damping: f32) Bands {
    const s1 = &f.z[i];
    const s2 = &f.z[i + 1];
    const high = (x - s1.* * (g + damping) - s2.*) / (1 + g * (g + damping));
    const band = high * g + s1.*;
    s1.* = high * g + band;
    const low = band * g + s2.*;
    s2.* = band * g + low;
    return .{ .low = low, .band = band, .high = high };
}
fn clean(f: *Filter, p: *const Params, x: f32, cut: f32, rate: f32) f32 {
    const damping = 1 / m.clamp(0.5 + p.resonance * 19.5, 0.5, 20);
    const g = f.tangent.at(0, cut, rate);
    const first = f.variable(0, x, g, damping);
    return switch (p.mode) {
        .lp12 => first.low,
        .hp12 => first.high,
        .band => first.band,
        .lp24 => f.variable(2, first.low, g, damping).low,
        .hp24 => f.variable(2, first.high, g, damping).high,
        else => (first.low + first.high) * 0.5,
    };
}
fn equal(f: *Filter, p: *const Params, x: f32, cut: f32, rate: f32) f32 {
    const w = m.tau * cut / rate;
    const cos = @cos(w);
    const curve = power(p.resonance, 1.15);
    const gain: f32 = if (p.mode == .peak) 1 + p.drive * 12 + curve * 5.5 else 1 + p.drive * 6 + curve * 2.2;
    const A = @sqrt(gain);
    var b: [3]f32 = undefined;
    var a: [3]f32 = undefined;
    if (p.mode == .peak) {
        const alpha = @sin(w) / (2 * (0.707 + p.resonance * 12));
        b = .{ 1 + alpha * A, -2 * cos, 1 - alpha * A };
        a = .{ 1 + alpha / A, -2 * cos, 1 - alpha / A };
    } else {
        const beta = @sin(w) * @sqrt(A) / (0.55 + p.resonance * 3.5);
        // A high shelf is a low shelf seen in a mirror.
        const s: f32 = if (p.mode == .low_shelf) 1 else -1;
        b = .{ A * (A + 1 - s * (A - 1) * cos + beta), s * 2 * A * (A - 1 - s * (A + 1) * cos), A * (A + 1 - s * (A - 1) * cos - beta) };
        a = .{ A + 1 + s * (A - 1) * cos + beta, -s * 2 * (A - 1 + s * (A + 1) * cos), A + 1 + s * (A - 1) * cos - beta };
    }
    const y = (b[0] * x + f.z[0]) / a[0];
    f.z[0] = b[1] * x - a[1] * y + f.z[1];
    f.z[1] = b[2] * x - a[2] * y;
    return y;
}
fn combed(f: *Filter, p: *const Params, x: f32, cut: f32, rate: f32) f32 {
    const n: usize = @intFromFloat(m.clamp(rate / cut, 1, comb_size - 1));
    const out = safe(saturate(x * (1 + p.drive * 4), p.saturation) + f.comb[(f.head + comb_size - n) % comb_size] * m.clamp(0.25 + p.resonance * 0.72, 0, 0.97));
    f.comb[f.head] = out;
    f.head = (f.head + 1) % comb_size;
    return out;
}
fn vowel(f: *Filter, p: *const Params, x: f32, cut: f32, rate: f32) f32 {
    const vowels = [5][3]f32{ .{ 800, 1150, 2900 }, .{ 400, 1700, 2600 }, .{ 350, 2000, 2800 }, .{ 450, 800, 2830 }, .{ 325, 700, 2530 } };
    const at = m.clamp(p.morph, 0, 1) * 4;
    const i: usize = @intFromFloat(at);
    const in = saturate(x * (1 + p.drive * 5), p.saturation);
    const state = [3][2]*f32{ .{ &f.z[0], &f.z[1] }, .{ &f.z[2], &f.z[3] }, .{ &f.a, &f.b } };
    var out: f32 = 0;
    for (state, [_]f32{ 1, 0.62, 0.35 }, 0..) |z, gain, k| {
        const hz = m.lerp(vowels[i][k], vowels[@min(4, i + 1)][k], at - m.fl(i)) * m.clamp(cut / 1000, 0.45, 2.5);
        const w = m.tau * m.clamp(hz, 40, rate * 0.45) / rate;
        const alpha = @sin(w) / (2 * (4 + p.resonance * 28));
        const b0 = alpha / (1 + alpha);
        const y = b0 * in + z[0].*;
        z[0].* = 2 * @cos(w) / (1 + alpha) * y + z[1].*;
        z[1].* = -b0 * in - (1 - alpha) / (1 + alpha) * y;
        out += safe(y) * gain;
    }
    return safe(out * 0.45);
}
/// The feedback from which on ladders of three and of four stages sound by
/// themselves, for cutoffs from 0 up to the highest one. It comes half a frame
/// late, so less of it is enough when the cutoff is high.
var limits: [2][65]f32 = undefined;
var known = std.atomic.Value(bool).init(false);
const highest = 0.43;
/// Main thread, before a filter is made.
pub fn prepare() void {
    if (known.load(.acquire)) return;
    for (&limits, [_]f64{ 3, 4 }) |*list, poles| for (list, 0..) |*y, i| {
        const g = @tan(std.math.pi * highest * @max(0.001, @as(f64, @floatFromInt(i)) / 64));
        // The frequency at which all of it together turns by half a cycle.
        var low: f64 = 0;
        var high: f64 = std.math.pi;
        for (0..50) |_| {
            const w = (low + high) / 2;
            if (poles * std.math.atan(@tan(w / 2) / g) + w / 2 < std.math.pi) low = w else high = w;
        }
        const t = @tan(low / 2) / g;
        y.* = @floatCast(@cos(low / 2) * std.math.pow(f64, 1 + t * t, poles / 2));
    };
    known.store(true, .release);
}
/// The resonance from which on a ladder sounds by itself, if this is one. The
/// stages of the original amplify quiet sounds as soon as they saturate, which
/// brings it down from the end of the knob to 5 % of it.
pub fn whistles(p: *const Params, cutoff: f32, rate: f32) ?f32 {
    const list = switch (p.mode) {
        .ladder18 => &limits[0],
        .ladder24 => &limits[1],
        else => return null,
    };
    const at = m.clamp(cutoff / (rate * m.fl(p.over) * highest), 0, 1) * 64;
    const i: usize = @intFromFloat(@min(63, at));
    return m.lerp(list[i], list[i + 1], at - m.fl(i)) / (3.85 * amplifies(p.saturation) * std.math.pow(f32, amplifies(p.saturation * 0.45), if (p.mode == .ladder18) 2 else 3));
}
fn amplifies(amount: f32) f32 {
    return if (amount <= 0.0001) 1 else (1 + amount * 5) / m.tanh(1 + amount * 5);
}
fn ladder(f: *Filter, p: *const Params, x: f32, cut: f32, rate: f32) f32 {
    const poles: usize = switch (p.mode) {
        .ladder12 => 2,
        .ladder18 => 3,
        else => 4,
    };
    const G = f.tangent.pole(0, m.clamp(cut, 20, rate * 0.43), rate);
    var in = saturate(x * (1 + p.drive * 8) - p.resonance * 3.85 * f.z[poles - 1], p.saturation);
    for (f.z[0..poles]) |*z| {
        const v = (in - z.*) * G;
        const y = v + z.*;
        z.* = y + v;
        in = saturate(y, p.saturation * 0.45);
    }
    return safe(f.z[poles - 1] * (1 + p.bass * p.resonance * 0.85));
}
fn other(f: *Filter, p: *const Params, x: f32, cut: f32, rate: f32) f32 {
    const warm = p.mode == .warm_ladder;
    const res = p.resonance;
    const morph = p.morph;
    const sat = p.saturation;
    const shaped = struct {
        fn s(v: f32, amount: f32, bias: f32) f32 {
            const b = bias * m.clamp(amount, 0, 1);
            return limit(v, amount, 4.75, b, b * 0.55);
        }
    }.s;
    const top = rate * @as(f32, if (warm) 0.40 else 0.43);
    const target = m.clamp(cut * @as(f32, if (warm) 0.96 else 1), 20, top);
    f.crept = if (warm) f.crept + (target - f.crept) * (0.12 + morph * 0.42) else target;
    const base = m.clamp(f.crept, 20, top);
    const tap = if (warm) f.z[3] * 0.82 + f.z[2] * 0.18 else f.z[3] * 0.70 + f.z[2] * 0.30;
    f.a += (tap - f.a) * (if (warm) 0.38 + morph * 0.36 else 1);
    const curve = power(res, if (warm) 0.72 else 0.58);
    const feedback = curve * @as(f32, if (warm) 4.18 else 4.45) + morph * res * @as(f32, if (warm) 0.60 else 0.42);
    const gain = if (warm) 0.88 + p.drive * 6.8 + morph * 0.55 else 0.95 + p.drive * 5.1 + morph * 0.20;
    var in = x * gain - shaped(f.a * feedback, if (warm) sat * 0.42 + res * 0.10 else sat * 0.16 + res * 0.035, if (warm) 0.055 else 0);
    in = shaped(in, sat * @as(f32, if (warm) 0.75 else 0.55) + p.drive * 0.12, if (warm) 0.045 else 0);
    for (&f.z, [_]f32{ -0.34, -0.08, 0.16, 0.31 }, 0..) |*z, spread, i| {
        const offset = 1 + spread * (if (warm) 0.08 + morph * 0.22 else morph * 0.08);
        const v = (in - z.*) * f.tangent.pole(i, m.clamp(base * offset, 20, top), rate);
        const y = v + z.*;
        z.* = (y + v) * (if (warm) 0.9991 - morph * 0.00035 else 0.99985);
        in = shaped(y, sat * @as(f32, if (warm) 0.34 else 0.24) + res * 0.03, if (warm) 0.018 * (m.fl(i) + 1) else 0);
    }
    const z = f.z;
    var out = if (morph < 0.5) m.lerp(z[1], z[2], morph * 2) else m.lerp(z[2], z[3], (morph - 0.5) * 2);
    const between = (z[0] - z[1]) * 0.20 + (z[1] - z[2]) * (0.52 + morph * 0.20) + (z[2] - z[3]) * (0.32 + morph * 0.28);
    out += if (warm) (z[1] - z[3]) * res * 0.34 else between * curve * (0.82 + morph * 0.46);
    f.b += slow(55 + p.bass * 180, rate) * (z[3] - f.b);
    out += f.b * p.bass * res * @as(f32, if (warm) 0.82 else 0.55);
    if (warm) out += (out - f.c) * (0.012 + morph * 0.020);
    f.c = out;
    return safe(shaped(out * (1 + res * @as(f32, if (warm) 0.10 else 0.18)), if (warm) sat * 0.42 + morph * 0.10 else sat * 0.30 + morph * 0.04, if (warm) 0.020 else 0));
}
fn acid(f: *Filter, p: *const Params, x: f32, cut: f32, rate: f32) f32 {
    const accent = p.morph;
    const res = p.resonance;
    const sat = p.saturation;
    const curve = power(res, 0.54);
    const diode = struct {
        fn d(v: f32, amount: f32, lean: f32) f32 {
            const bias = m.clamp(amount, 0, 1) * lean * 0.075;
            return limit(v, amount, 5.75, bias, bias * 0.45);
        }
    }.d;
    const top = @min(15500, rate * 0.36);
    const norm = m.clamp(@log(m.clamp(cut, 20, 20000) / 20) / @log(1000.0), 0, 1);
    const range = 48 * power(230, power(norm, 0.92));
    // The output moves its own cutoff.
    const own = f.a * (180 + p.drive * 720 + accent * 880) * (0.20 + res * 0.80);
    const target = m.clamp(range * m.semitones(accent * 11.4) + own, 25, top);
    f.crept += (target - f.crept) * (0.10 + accent * 0.42 + p.drive * 0.08);
    const base = m.clamp(f.crept, 25, top);
    const z = &f.z;
    const from = z[2] * 0.72 + f.a * 0.28;
    f.b += slow(110 + accent * 760 + p.drive * 140, rate) * (from - f.b);
    var amount = curve * (3.40 + accent * 1.45 + p.drive * 0.30);
    if (res > 0.92) amount += (res - 0.92) * (1.40 + accent * 1.20);
    const feedback = diode((from - f.b) * amount + (z[1] - z[2]) * curve * (0.65 + accent * 0.55), 0.20 + sat * 0.38 + accent * 0.22, 0.85);
    var in = diode(x * (0.82 + p.drive * 5.80 + accent * 1.55) - feedback, 0.30 + sat * 0.55 + accent * 0.26, 0.72);
    for (z[0..3], [_]f32{ 0.88, 1 + accent * 0.04, 1.16 + accent * 0.34 }, 0..) |*s, tilt, i| {
        const v = (in - s.*) * f.tangent.pole(i, m.clamp(base * tilt * (1 + sat * (m.fl(i) - 1) * 0.035), 25, rate * 0.42), rate);
        const y = v + s.*;
        s.* = (y + v) * 0.99965;
        in = diode(y, 0.13 + sat * 0.33 + accent * 0.13, 0.45);
    }
    var out = z[2] * (1 + res * 0.10 + accent * 0.14) + ((z[1] - z[2]) + (z[0] - z[2]) * 0.10) * curve * (1.80 + accent * 0.92);
    f.c += slow(70 + p.bass * 130, rate) * (z[2] - f.c);
    out += f.c * p.bass * (0.38 + res * 0.42);
    out = diode(out, sat * 0.30 + accent * 0.18, 0.52);
    f.a = out;
    return safe(out);
}
const Prophet = struct { scale: f32, top: f32, feedback: f32, feedback_morph: f32, curve: f32, max_res: f32, in: f32, in_range: f32, in_sat: f32, stage_sat: f32, leak: f32, slew: f32, feedback_slew: f32, smooth: f32, high: f32, gain: f32, bass: f32, squash: f32, spread: f32 };
fn sequential(f: *Filter, p: *const Params, x: f32, cut: f32, rate: f32) f32 {
    const c: Prophet = switch (p.mode) {
        .prophet5_2 => .{ .scale = 0.90, .top = 18000, .feedback = 3.55, .feedback_morph = 0.20, .curve = 1.12, .max_res = 0.98, .in = 0.78, .in_range = 2.45, .in_sat = 0.30, .stage_sat = 0.18, .leak = 0.9992, .slew = 0.34, .feedback_slew = 0.36, .smooth = 0.035, .high = 0.07, .gain = 0.98, .bass = 0.48, .squash = 0.16, .spread = 0.018 },
        .prophet5_3 => .{ .scale = 1, .top = 20000, .feedback = 3.90, .feedback_morph = 0.28, .curve = 0.92, .max_res = 1, .in = 0.92, .in_range = 3.25, .in_sat = 0.18, .stage_sat = 0.10, .leak = 0.9998, .slew = 0.82, .feedback_slew = 1, .smooth = 0.01, .high = 0.11, .gain = 1.02, .bass = 0.35, .squash = 0.035, .spread = 0.006 },
        .prophet600 => .{ .scale = 0.72, .top = 16500, .feedback = 3.35, .feedback_morph = 0.10, .curve = 1.05, .max_res = 0.92, .in = 0.66, .in_range = 2.15, .in_sat = 0.24, .stage_sat = 0.16, .leak = 0.9987, .slew = 0.16, .feedback_slew = 0.42, .smooth = 0.18, .high = 0, .gain = 0.88, .bass = 0.42, .squash = 0.08, .spread = 0.012 },
        .prophet6 => .{ .scale = 1, .top = 22000, .feedback = 3.78, .feedback_morph = 0.12, .curve = 0.98, .max_res = 0.99, .in = 0.92, .in_range = 2.80, .in_sat = 0.16, .stage_sat = 0.10, .leak = 0.9997, .slew = 0.78, .feedback_slew = 1, .smooth = 0.015, .high = 0.025, .gain = 1, .bass = 0.30, .squash = 0.025, .spread = 0.004 },
        else => .{ .scale = 1.02, .top = 20000, .feedback = 4.02, .feedback_morph = 0.42, .curve = 1.35, .max_res = 1, .in = 1.08, .in_range = 4.90, .in_sat = 0.32, .stage_sat = 0.20, .leak = 0.9999, .slew = 1, .feedback_slew = 1, .smooth = 0, .high = 0.08, .gain = 1.04, .bass = 0.32, .squash = 0.02, .spread = 0.006 },
    };
    const hot = p.mode == .pro_one;
    const clip = struct {
        fn s(v: f32, amount: f32, skewed: bool) f32 {
            const bias: f32 = if (skewed) amount * 0.025 else 0;
            return limit(v, amount, 3.5, bias, bias * 0.65);
        }
    }.s;
    const morph = p.morph;
    const sat = p.saturation;
    const top = @min(c.top, rate * 0.42);
    const norm = m.clamp(@log(m.clamp(cut, 20, 22000) / 20) / @log(1100.0), 0, 1);
    const wanted = if (hot) 20 * power(c.top / 20, power(norm, 1.18)) else cut * c.scale;
    const target = m.clamp(wanted * m.semitones((morph - 0.5) * c.spread * 60), 20, top);
    f.crept += (target - f.crept) * c.slew;
    const base = m.clamp(f.crept, 20, top);
    const poles: usize = if (p.mode == .prophet6) 2 + @as(usize, @intFromFloat(@round(m.clamp(morph, 0, 1) * 2))) else 4;
    const res = @min(p.resonance, c.max_res);
    f.a += (f.z[poles - 1] - f.a) * c.feedback_slew;
    var in = x * (c.in + p.drive * c.in_range + morph * 0.35) - clip(f.a * power(res, c.curve) * (c.feedback + morph * c.feedback_morph), sat * 0.35 + c.stage_sat, false);
    in = clip(in, sat * @as(f32, if (hot) 0.65 else 0.55) + c.in_sat, hot);
    for (f.z[0..poles], 0..) |*z, i| {
        const offset = 1 + (morph - 0.5) * c.spread * (m.fl(i) - 1.5);
        const v = (in - z.*) * f.tangent.pole(i, m.clamp(base * offset, 20, rate * 0.42), rate);
        const y = v + z.*;
        z.* = (y + v) * c.leak;
        in = clip(y, sat * @as(f32, if (hot) 0.35 else 0.30) + c.stage_sat, hot);
    }
    var out = f.z[poles - 1] * c.gain;
    out += (out - f.b) * c.high;
    out = out * (1 - c.smooth) + f.b * c.smooth;
    if (hot and res > 0.78) out += out * out * out * (res - 0.78) * 0.45;
    out *= 1 + p.bass * res * c.bass;
    out /= 1 + @abs(out) * c.squash;
    f.b = out;
    return safe(clip(out, sat * @as(f32, if (hot) 0.3 else 0.25) + c.stage_sat, hot));
}
const Roland = struct { scale: f32, top: f32, feedback: f32, curve: f32, in: f32, in_range: f32, in_sat: f32, stage_sat: f32, leak: f32, gain: f32, memory: f32, bass: f32, squash: f32, slew: f32, spread: f32, feedback_slew: f32, couple_hz: f32, couple: f32, tap: f32, high: f32, morph: f32, skew: f32 };
fn roland(f: *Filter, p: *const Params, x: f32, cut: f32, rate: f32) f32 {
    const c: Roland = switch (p.mode) {
        .juno106 => .{ .scale = 0.94, .top = 18500, .feedback = 3.52, .curve = 1.06, .in = 0.78, .in_range = 3.05, .in_sat = 0.26, .stage_sat = 0.135, .leak = 0.9995, .gain = 0.99, .memory = 0.035, .bass = 0.38, .squash = 0.16, .slew = 0.92, .spread = 0.030, .feedback_slew = 0.54, .couple_hz = 18, .couple = 0.07, .tap = 0.90, .high = 0.006, .morph = 0.10, .skew = 0.08 },
        .juno60 => .{ .scale = 0.86, .top = 17200, .feedback = 3.74, .curve = 0.98, .in = 0.88, .in_range = 3.45, .in_sat = 0.30, .stage_sat = 0.17, .leak = 0.9991, .gain = 0.96, .memory = 0.075, .bass = 0.50, .squash = 0.09, .slew = 0.24, .spread = 0.070, .feedback_slew = 0.30, .couple_hz = 24, .couple = 0.11, .tap = 1.02, .high = 0, .morph = 0.18, .skew = 0.17 },
        .jupiter4 => .{ .scale = 0.70, .top = 12500, .feedback = 4.04, .curve = 0.88, .in = 1.05, .in_range = 5.05, .in_sat = 0.52, .stage_sat = 0.30, .leak = 0.9972, .gain = 0.88, .memory = 0.14, .bass = 0.64, .squash = 0.055, .slew = 0.12, .spread = 0.115, .feedback_slew = 0.20, .couple_hz = 42, .couple = 0.19, .tap = 1.24, .high = -0.020, .morph = 0.30, .skew = 0.34 },
        else => .{ .scale = 1.04, .top = 21000, .feedback = 3.92, .curve = 0.95, .in = 0.82, .in_range = 2.85, .in_sat = 0.20, .stage_sat = 0.105, .leak = 0.99975, .gain = 1.04, .memory = 0.018, .bass = 0.40, .squash = 0.025, .slew = 0.92, .spread = 0.040, .feedback_slew = 0.74, .couple_hz = 14, .couple = 0.045, .tap = 0.88, .high = 0.020, .morph = 0.08, .skew = 0.06 },
    };
    const uneven = p.mode == .jupiter4;
    const jupiter = uneven or p.mode == .jupiter8;
    const clip = struct {
        fn s(v: f32, amount: f32, skewed: bool) f32 {
            return if (skewed) limit(v + amount * 0.045, amount, 3, 0, 0) - amount * 0.025 else limit(v, amount, 3, 0, 0);
        }
    }.s;
    const lean = p.morph * 2 - 1;
    const res = p.resonance;
    const sat = p.saturation;
    const top = @min(c.top, rate * 0.42);
    f.crept += (m.clamp(cut * c.scale * m.octaves(lean * c.morph), 20, top) - f.crept) * c.slew;
    const base = m.clamp(f.crept, 20, top);
    const curve = power(res, c.curve * 0.78);
    f.a += slow(c.couple_hz, rate) * (x - f.a);
    const z = &f.z;
    f.b += (z[3] + (z[2] - z[3]) * c.tap * 0.45 - f.b) * c.feedback_slew;
    const feedback = clip(f.b * curve * (c.feedback + if (jupiter) lean * 0.22 else 0), sat * 0.5 + c.stage_sat, false);
    var in = clip((x - f.a * c.couple) * (c.in + p.drive * c.in_range) - feedback, sat * @as(f32, if (uneven) 0.75 else 0.65) + c.in_sat, uneven);
    for (z, [_]f32{ -0.55, 0.22, -0.12, 0.45 }, 0..) |*s, trim, i| {
        const n = m.fl(i) - 1.5;
        var offset = 1 + c.spread * 0.06 * trim + lean * c.spread * n * 0.18;
        if (jupiter) offset *= 1 + res * 0.018 * n;
        const G = f.tangent.pole(i, m.clamp(base * offset, 20, rate * 0.42), rate);
        const v = (in - s.*) * G;
        const y = v + s.* + c.skew * s.* * s.* * G * 0.20;
        s.* = (y + v) * c.leak;
        in = clip(y, sat * 0.35 + c.stage_sat, uneven);
    }
    var out = (z[3] + ((z[2] - z[3]) * c.tap + (z[1] - z[2]) * 0.30) * curve * (0.80 + c.stage_sat)) * c.gain;
    out += (out - f.d) * c.high;
    out *= 1 + p.bass * res * c.bass;
    out /= 1 + @abs(out) * c.squash;
    out = out * (1 - c.memory) + f.d * c.memory;
    f.d = out;
    return safe(clip(out, if (uneven) sat * 0.24 + c.stage_sat * 0.55 else sat * 0.20 + c.stage_sat * 0.50, uneven));
}
fn oberheim(f: *Filter, p: *const Params, x: f32, cut: f32, rate: f32) f32 {
    const g = f.tangent.at(0, m.clamp(cut, 20, rate * 0.45), rate);
    const s = f.variable(0, saturate(x * (1 + p.drive * 5), p.saturation), g, m.clamp(1.85 - p.resonance * 1.82, 0.015, 2));
    const notch = s.low + s.high;
    const out = if (p.morph < 0.5) m.lerp(s.low, notch, p.morph * 2) else m.lerp(notch, s.high, (p.morph - 0.5) * 2);
    return safe(saturate(out * (1 + p.resonance * 0.18), p.saturation * 0.35));
}
fn korg(f: *Filter, p: *const Params, x: f32, cut: f32, rate: f32) f32 {
    const base = m.clamp(cut, 20, rate * 0.35);
    const pole = struct {
        fn g(hz: f32, r: f32) f32 {
            return m.clamp(1 - @exp(-m.tau * hz / r), 0.0001, 0.99);
        }
    }.g;
    const in = saturate(x * (1 + p.drive * 9), p.saturation);
    f.z[0] += pole(m.clamp(base * (0.15 + p.morph * 0.6), 20, rate * 0.20), rate) * (in - f.z[0]);
    const high = in - f.z[0];
    const g = pole(base, rate);
    f.z[1] = saturate(f.z[1] + g * (saturate(high - p.resonance * 2.4 * f.z[2], p.saturation) - f.z[1]), p.saturation * 0.4);
    f.z[2] += g * (f.z[1] - f.z[2]);
    const band = f.z[1] - f.z[2];
    const out = if (p.morph < 0.5) m.lerp(f.z[2], band, p.morph * 2) else m.lerp(band, high, (p.morph - 0.5) * 2);
    return safe(out * (1 + p.bass * p.resonance * 0.4));
}
fn prism(f: *Filter, p: *const Params, x: f32, cut: f32, rate: f32) f32 {
    const morph = p.morph;
    const res = p.resonance;
    const sat = p.saturation;
    const base = m.clamp(cut, 20, rate * 0.40);
    const in = saturate((x + f.c * res * (0.06 + morph * 0.10)) * (0.92 + p.drive * 5.6), sat * 0.70 + p.drive * 0.18);
    const ga = f.tangent.at(0, m.clamp(base * m.octaves(-0.18 - morph * 0.34), 20, rate * 0.43), rate);
    const gb = f.tangent.at(1, m.clamp(@min(base * m.octaves(0.35 + morph * 1.75), rate * 0.42), 20, rate * 0.43), rate);
    const a = f.variable(0, in, ga, m.clamp(1.52 - res * 1.43, 0.035, 2));
    const b = f.variable(2, saturate(in + a.band * res * (0.24 + morph * 0.38), sat * 0.35), gb, m.clamp(1.28 - res * 1.16 + (0.5 - morph) * 0.22, 0.035, 2));
    const low = m.lerp(a.low, (a.low + b.low) * 0.5, morph * 0.65);
    var out = low + (a.band - b.band) * (0.28 + morph * 0.78) * res + (b.low - a.low + b.high * 0.18) * morph * res * 0.55;
    f.a += slow(42 + p.bass * 160, rate) * (low - f.a);
    out += f.a * p.bass * (0.45 + res * 0.30);
    f.b += slow(850 + base * 0.18, rate) * (@abs(out) - f.b);
    out /= 1 + f.b * (sat * 0.40 + p.drive * 0.18);
    out = saturate(out * (1 + res * 0.16), sat * 0.42 + morph * 0.10);
    f.c = out;
    return safe(out);
}
