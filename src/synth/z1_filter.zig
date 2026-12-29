//! The filter of Z1: both SID chips, ladders after eleven synthesizers, and
//! some that are none of these. One channel.
const std = @import("std");
const Filter = @This();
const clamp = std.math.clamp;
const tanh = std.math.tanh;
const pow = std.math.pow;

pub const names = [_][]const u8{ "Bit I", "Bit II", "Ladder", "Mira F45", "Rhea F48", "Formant", "Comb", "Acid", "Prism", "Lyra I", "Lyra II", "Orbit I", "Orbit II", "Pollux F44", "Castor F43", "Pulse I", "Pulse II", "Castor II", "Alt ladder", "Phys ladder" };
pub const Model = enum(u8) { sid6581, sid8580, ladder, sem, ms, formant, comb, acid, prism, juno106, juno60, jupiter4, jupiter8, prophet5_2, prophet5_3, prophet600, prophet6, pro_one, alt, physical };
pub const mode_names = [_][]const u8{ "Low", "Band", "High", "Low+Band", "Low+High", "Band+High", "All" };
pub const Mode = enum(u8) { low, band, high, low_band, low_high, band_high, all };

const Character = struct { scale: f32, ratio: f32, feedback: f32, curve: f32, base: f32, drive: f32, sat: f32, stage: f32, leak: f32, slew: f32, back: f32, spread: f32, bass: f32, high: f32, gain: f32, bias: f32 };
const characters = blk: {
    const rows = [_][16]f32{
        .{ 0.95, 0.40, 3.55, 0.94, 0.84, 3.10, 0.18, 0.10, 0.99925, 0.48, 0.52, 0.025, 0.26, 0.010, 0.96, 0.000 },
        .{ 0.86, 0.38, 3.68, 1.02, 0.78, 2.70, 0.25, 0.16, 0.99895, 0.34, 0.42, 0.045, 0.34, 0.004, 0.94, 0.012 },
        .{ 0.78, 0.36, 3.95, 0.78, 0.96, 4.60, 0.34, 0.20, 0.99880, 0.28, 0.36, 0.060, 0.30, 0.020, 0.98, 0.020 },
        .{ 1.06, 0.43, 3.82, 0.88, 0.92, 3.35, 0.16, 0.10, 0.99960, 0.80, 0.76, 0.020, 0.18, 0.030, 1.02, 0.000 },
        .{ 0.88, 0.39, 3.48, 1.14, 0.76, 2.50, 0.30, 0.18, 0.99910, 0.38, 0.42, 0.052, 0.42, 0.006, 0.96, 0.006 },
        .{ 1.02, 0.42, 3.92, 0.90, 0.94, 3.45, 0.18, 0.11, 0.99965, 0.82, 0.88, 0.016, 0.26, 0.018, 1.03, 0.000 },
        .{ 0.72, 0.36, 3.28, 1.06, 0.68, 2.25, 0.25, 0.17, 0.99875, 0.22, 0.34, 0.042, 0.36, 0.002, 0.90, 0.010 },
        .{ 1.00, 0.43, 3.76, 0.98, 0.94, 2.95, 0.15, 0.10, 0.99970, 0.78, 0.82, 0.022, 0.20, 0.020, 1.00, 0.000 },
        .{ 1.04, 0.42, 4.05, 0.72, 1.05, 5.20, 0.34, 0.20, 0.99985, 0.94, 0.92, 0.010, 0.22, 0.034, 1.05, 0.018 },
        .{ 1.00, 0.43, 4.34, 0.58, 0.98, 4.85, 0.28, 0.17, 0.99978, 0.90, 0.78, 0.075, 0.32, 0.026, 1.02, 0.000 },
        .{ 0.96, 0.40, 4.18, 0.72, 0.88, 6.10, 0.38, 0.24, 0.99905, 0.16, 0.34, 0.115, 0.48, 0.040, 0.98, 0.032 },
    };
    var out: [rows.len]Character = undefined;
    for (&out, rows) |*c, row| for (std.meta.fieldNames(Character), row) |name, v| {
        @field(c, name) = v;
    };
    break :blk out;
};
/// All from 0 to 1.
pub const Params = struct { model: Model = .sid6581, mode: Mode = .low, resonance: f32 = 0.25, drive: f32 = 0.2, mix: f32 = 1 };
/// What stays the same until a knob moves.
pub const Setup = struct {
    p: Params,
    rate: f32,
    c: Character = characters[0],
    curve: f32 = 0,
    slew: f32 = 0,
    back: f32 = 0,
    leak: f32 = 0,
    /// The slow follower that some models have.
    follow: f32 = 0,
    block: f32,
    pub fn init(p: Params, rate: f32) Setup {
        var s = Setup{ .p = p, .rate = rate, .block = @exp(-std.math.tau * 35 / rate) };
        const r = p.resonance;
        switch (p.model) {
            .ladder => s.curve = pow(f32, r, 0.72) * 4.05,
            .acid => {
                s.curve = pow(f32, r, 0.55) * 3.8;
                s.follow = pole(120 + p.drive * 500, rate);
            },
            .ms => s.back = alpha(0.25 + r * 0.35, rate),
            else => if (@backingInt(p.model) >= @backingInt(Model.juno106)) {
                s.c = characters[@backingInt(p.model) - @backingInt(Model.juno106)];
                s.curve = pow(f32, r, s.c.curve);
                s.slew = alpha(s.c.slew, rate);
                s.back = alpha(s.c.back, rate);
                s.leak = 1 - alpha(1 - s.c.leak, rate);
                s.follow = pole(65 + p.drive * 260 + r * 120, rate);
            },
        }
        return s;
    }
};
/// The numbers of the original were chosen at 44.1 kHz.
fn alpha(x: f32, rate: f32) f32 {
    return 1 - pow(f32, 1 - clamp(x, 0.000001, 0.999999), 44100 / rate);
}
fn pole(hz: f32, rate: f32) f32 {
    const g = @tan(std.math.pi * clamp(hz, 20, rate * 0.45) / rate);
    return g / (1 + g);
}
fn warp(hz: f32, rate: f32) f32 {
    return clamp(@tan(std.math.pi * hz / rate), 0.0001, 4);
}

const State = struct {
    /// The integrators and what a model keeps from the last frame.
    z: [6]f32 = @splat(0),
    low: f32 = 0,
    band: f32 = 0,
    high: f32 = 0,
    dc: [2]f32 = @splat(0),
    back: f32 = 0,
    bass: f32 = 0,
    last: f32 = 0,
};
const longest = 2560;
s: State = .{},
/// The cutoff of a ladder on its way.
hz: f32 = 1000,
/// Coefficients of up to four stages, and the frequencies that they are for.
at: [4]f32 = @splat(-1),
g: [4]f32 = @splat(0),
line: [longest]f32 = @splat(0),
head: usize = 0,
/// Frames until everything in the line has come out.
ringing: usize = 0,
silent: u32 = 0,
fade: f32 = 1,
resting: bool = false,

fn reset(f: *Filter) void {
    f.s = .{};
    f.hz = 1000;
    if (f.ringing > 0) @memset(&f.line, 0);
    f.ringing = 0;
    f.silent = 0;
    f.fade = 1;
}
/// `cutoff` in Hz.
pub fn tick(f: *Filter, s: *const Setup, x: f32, cutoff: f32) f32 {
    const quiet = @abs(x) < 0.0000001;
    if (quiet and f.resting) return 0;
    f.resting = false;
    var energy = @abs(f.s.low) + @abs(f.s.band) + @abs(f.s.high) + @abs(f.s.back) + @abs(f.s.bass) + @abs(f.s.last);
    for (f.s.z) |z| energy += @abs(z);
    if (!std.math.isFinite(energy) or !std.math.isFinite(x)) {
        f.reset();
        return 0;
    }
    if (quiet and energy < 0.0000001 and f.ringing == 0) {
        f.reset();
        f.resting = true;
        return 0;
    }
    const hz = clamp(cutoff, 20, s.rate * 0.45);
    const wet = switch (s.p.model) {
        .sid6581, .sid8580 => f.sid(s, x, hz),
        else => |m| tanh(1.35 * clamp(switch (m) {
            .ladder => f.ladder(s, x, hz),
            .sem => f.sem(s, x, hz),
            .ms => f.ms(s, x, hz),
            .formant => f.formant(s, x, hz),
            .comb => f.comb(s, x, hz),
            .acid => f.acid(s, x, hz),
            .prism => f.prism(s, x, hz),
            else => f.analog(s, x, hz),
        }, -1.5, 1.5)) * 0.92,
    };
    const out = x + (wet - x) * s.p.mix;
    if (!std.math.isFinite(out)) {
        f.reset();
        return 0;
    }
    return f.settle(out, quiet, s.rate);
}
/// Some models ring for good. After 0.4 s without input they fade out.
fn settle(f: *Filter, x: f32, quiet: bool, rate: f32) f32 {
    f.silent = if (quiet) f.silent +| 1 else 0;
    const over = f.silent > @as(u32, @intFromFloat(rate * 0.40));
    if (over) f.fade = @max(0, f.fade - 1 / @floor(rate * 0.06)) else if (f.fade < 1) f.fade = @min(1, f.fade + 1 / (rate * 0.005));
    if (over and f.fade <= 0.0001) {
        f.reset();
        f.resting = true;
        return 0;
    }
    return x * f.fade;
}
fn mixed(mode: Mode, low: f32, band: f32, high: f32) f32 {
    return switch (mode) {
        .low => low,
        .band => band,
        .high => high,
        .low_band => (low + band) * 0.62,
        .low_high => (low + high) * 0.62,
        .band_high => (band + high) * 0.62,
        .all => (low + band + high) * 0.42,
    };
}
fn clip(x: f32, amount: f32) f32 {
    const drive = 1 + clamp(amount, 0, 1) * 5;
    return tanh(x * drive) / tanh(drive);
}
fn lean(x: f32, amount: f32, bias: f32) f32 {
    const k = clamp(amount, 0, 1);
    if (k <= 0.0001) return x;
    const drive = 1 + k * 5.25;
    return tanh((x + bias * k) * drive) / drive - bias * k * 0.55;
}
fn to(x: f32, a: f32, b: f32) f32 {
    return a + (b - a) * x;
}
/// Tangents are slow, and most frames repeat the last cutoff.
fn onePole(f: *Filter, i: usize, hz: f32, rate: f32) f32 {
    if (f.at[i] != hz) {
        f.at[i] = hz;
        f.g[i] = pole(hz, rate);
    }
    return f.g[i];
}
fn twoPole(f: *Filter, i: usize, hz: f32, rate: f32) f32 {
    // Below zero, so that a change of the model cannot mistake one for the other.
    if (f.at[i] != -hz) {
        f.at[i] = -hz;
        f.g[i] = warp(hz, rate);
    }
    return f.g[i];
}

fn sid(f: *Filter, s: *const Setup, x: f32, cutoff: f32) f32 {
    const z = &f.s;
    const r = s.p.resonance;
    const old = s.p.model == .sid6581;
    // The older chip opens late and unevenly.
    const hz = if (old) clamp(15 * @exp2(clamp((@log(cutoff) - @log(@as(f32, 20))) / (@log(@as(f32, 18000)) - @log(@as(f32, 20))), 0, 1) * 10.35), 18, 16000) else cutoff;
    const g = f.twoPole(0, hz, s.rate);
    const damp = if (old) to(r, 1.18, 0.12) else to(r, 1.05, 0.035);
    const ring = z.band * if (old) 4 * r * r else 2.5 * r;
    const pushed = if (!old) tanh(ring * 2) * 0.84 else blk: {
        const v = ring + 0.045;
        break :blk clamp(if (v > 1) 1 + (v - 1) * 0.10 else if (v < -1) -1 + (v + 1) * 0.12 else v, -1.18, 1.18);
    };
    const bias = (if (old) @as(f32, 0.035) else 0.006) * clamp(@abs(x) * 12, 0, 1);
    const in = burn(x * (1 + s.p.drive * 5) + pushed + bias, old);
    z.high = (in - damp * z.z[0] - z.z[1]) / (1 + damp * g + g * g);
    const band = g * z.high + z.z[0];
    const low = g * band + z.z[1];
    // Its amplifiers can only move so fast.
    const slew = (if (old) 0.018 + (0.12 - 0.018) * (hz - 20) / (16000 - 20) else @as(f32, 0.35)) * 44100 / s.rate;
    z.band += clamp(band - z.band, -slew, slew);
    z.low += clamp(low - z.low, -slew, slew);
    z.z[0] = g * z.high + z.band;
    z.z[1] = g * z.band + z.low;
    const y = mixed(s.p.mode, z.low, z.band, z.high) * if (old) @as(f32, 0.72) else 0.62;
    z.dc[1] = y - z.dc[0] + s.block * z.dc[1];
    z.dc[0] = y;
    return burn(z.dc[1] * (1 + s.p.drive * 1.35), old);
}
fn burn(x: f32, old: bool) f32 {
    if (!old) return tanh(x * 1.35) * 0.92;
    if (@abs(x) < 0.004) return 0;
    return if (x >= 0) tanh(x * 1.65) * 1.05 else tanh(x * 1.25) * 0.92;
}
fn ladder(f: *Filter, s: *const Setup, x: f32, hz: f32) f32 {
    const z = f.s.z[0..4];
    const g = f.onePole(0, hz, s.rate);
    const drive = s.p.drive;
    var in = clip(x * (0.95 + drive * 6) - z[3] * s.curve, 0.22 + drive * 0.45);
    for (z) |*stage| {
        const v = (in - stage.*) * g;
        const y = v + stage.*;
        stage.* = y + v;
        in = clip(y, 0.12 + drive * 0.18);
    }
    const r = s.p.resonance;
    return mixed(s.p.mode, z[3], (z[1] - z[3]) * (1 + r * 0.75), x - z[0] * (0.45 + r * 0.30) - z[3]);
}
fn analog(f: *Filter, s: *const Setup, x: f32, cutoff: f32) f32 {
    const c = &s.c;
    const z = f.s.z[0..4];
    const r = s.p.resonance;
    const drive = s.p.drive;
    const physical = s.p.model == .physical;
    const want = clamp(cutoff * c.scale, 20, s.rate * c.ratio);
    f.hz += (want - f.hz) * s.slew;
    const hz = if (physical) f.hz else want;
    const tap = if (physical) z[3] * 0.84 + z[2] * 0.16 else z[3] * 0.72 + z[2] * 0.28;
    f.s.back += (tap - f.s.back) * s.back;
    const back = lean(f.s.back * c.feedback * s.curve, c.sat + r * 0.12, c.bias);
    var in = lean(x * (c.base + drive * c.drive) - back, c.sat + drive * 0.48, c.bias);
    for (z, 0..) |*stage, i| {
        const g = f.onePole(i, clamp(hz * (1 + ([4]f32{ -0.34, -0.08, 0.16, 0.31 })[i] * (c.spread + drive * 0.035)), 20, s.rate * c.ratio), s.rate);
        const v = (in - stage.*) * g;
        const y = v + stage.*;
        stage.* = (y + v) * s.leak;
        if (@abs(stage.*) < 1e-18) stage.* = 0;
        in = lean(y, c.stage + drive * 0.18 + r * 0.035, c.bias * (@as(f32, @floatFromInt(i)) + 1) * 0.35);
    }
    const low = z[3] * c.gain;
    f.s.bass += s.follow * (low - f.s.bass);
    const high = x - z[0] * (0.52 + r * 0.20) - low * 0.34 + (low - f.s.last) * c.high;
    f.s.last = lean(mixed(s.p.mode, low + f.s.bass * c.bass * r, (z[2] - z[3]) * (0.92 + r * 1.05), high), c.sat * 0.50 + drive * 0.22, c.bias * 0.50);
    return f.s.last;
}
const Three = struct { low: f32, band: f32, high: f32 };
/// A state variable filter on two of the integrators.
fn variable(z: *[2]f32, x: f32, g: f32, damp: f32) Three {
    // The original leaves out this g, and howls once g is above the damping.
    const high = (x - (damp + g) * z[0] - z[1]) / (1 + damp * g + g * g);
    const band = g * high + z[0];
    const low = g * band + z[1];
    z.* = .{ g * high + band, g * band + low };
    return .{ .low = low, .band = band, .high = high };
}
fn sem(f: *Filter, s: *const Setup, x: f32, hz: f32) f32 {
    const drive = s.p.drive;
    const y = variable(f.s.z[0..2], clip(x * (1 + drive * 4), drive * 0.55), f.twoPole(0, hz, s.rate), to(s.p.resonance, 1.35, 0.10));
    return mixed(s.p.mode, y.low, y.band, if (s.p.mode == .all) (y.low + y.high) * 0.62 else y.high);
}
fn ms(f: *Filter, s: *const Setup, x: f32, hz: f32) f32 {
    const z = &f.s.z;
    const r = s.p.resonance;
    const drive = s.p.drive;
    z[0] += f.onePole(0, clamp(hz * 0.38, 25, s.rate * 0.35), s.rate) * (x - z[0]);
    const high = x - z[0];
    f.s.back += (z[1] - f.s.back) * s.back;
    const in = clip((high + x * 0.25) * (1 + drive * 5) - f.s.back * r * 2.8, 0.25 + drive * 0.55);
    z[1] += f.onePole(1, hz, s.rate) * (in - z[1]);
    const low = clip(z[1], drive * 0.25);
    return mixed(s.p.mode, low, (in - low) * (0.65 + r * 0.75), high * (0.70 + r * 0.35));
}
fn formant(f: *Filter, s: *const Setup, x: f32, hz: f32) f32 {
    const r = s.p.resonance;
    var sum: f32 = 0;
    for ([_]f32{ 0.72, 1.55, 2.65 }, [_]f32{ 0.78, 0.62, 0.42 }, 0..) |ratio, weight, i| {
        sum += weight * variable(f.s.z[2 * i ..][0..2], x, f.twoPole(i, clamp(hz * ratio, 80, s.rate * 0.42), s.rate), to(r, 1.45, 0.18)).band;
    }
    const vowel = clip(sum * (1 + r * 1.4), 0.18 + s.p.drive * 0.55);
    return mixed(s.p.mode, (vowel + x * 0.22) * 0.82, vowel, x - vowel * (0.55 + r * 0.25));
}
fn comb(f: *Filter, s: *const Setup, x: f32, hz: f32) f32 {
    const r = s.p.resonance;
    const back = clamp(s.rate / clamp(hz, 80, 9000), 4, longest - 2);
    const whole = @ceil(back);
    const a = (f.head + longest - @as(usize, @intFromFloat(whole))) % longest;
    const late = f.line[a] + (f.line[(a + 1) % longest] - f.line[a]) * (whole - back);
    const sign: f32 = if (s.p.mode == .high or s.p.mode == .low_high) -1 else 1;
    const in = clip(x + late * to(r, 0.08, 0.84) * sign, 0.10 + s.p.drive * 0.42);
    f.line[f.head] = in;
    f.head = (f.head + 1) % longest;
    f.ringing = if (@abs(in) > 0.0000001) longest else f.ringing -| 1;
    return mixed(s.p.mode, (x + late) * 0.5, (late - x) * (0.50 + r * 0.45), x - late * (0.55 + r * 0.30));
}
fn acid(f: *Filter, s: *const Setup, x: f32, hz: f32) f32 {
    const z = f.s.z[0..3];
    const r = s.p.resonance;
    const drive = s.p.drive;
    // The sound moves its own cutoff.
    const g = f.onePole(0, clamp(hz * (0.75 + drive * 0.65) + f.s.last * r * (180 + drive * 640), 35, s.rate * 0.36), s.rate);
    f.s.back += s.follow * (z[2] - f.s.back);
    var in = clip(x * (0.85 + drive * 6) - (z[2] - f.s.back) * s.curve, 0.34 + drive * 0.42);
    for (z) |*stage| {
        const v = (in - stage.*) * g;
        const y = v + stage.*;
        stage.* = (y + v) * 0.9996;
        in = clip(y, 0.18 + drive * 0.25);
    }
    f.s.last = mixed(s.p.mode, z[2], (z[1] - z[2]) * (1.1 + r * 1.2), x - z[0] - z[2] * 0.25);
    return clip(f.s.last, 0.12 + drive * 0.30);
}
fn prism(f: *Filter, s: *const Setup, x: f32, hz: f32) f32 {
    const z = &f.s.z;
    const r = s.p.resonance;
    const drive = s.p.drive;
    z[0] += f.onePole(0, hz * 0.67, s.rate) * (x - z[0]);
    z[1] += f.onePole(1, hz * (1.22 + r * 0.58), s.rate) * ((x - z[0]) - z[1]);
    z[2] += f.onePole(2, hz * (2.35 + drive * 0.90), s.rate) * ((z[1] - z[0] * 0.35) - z[2]);
    z[3] += f.onePole(3, 180 + hz * 0.08, s.rate) * (x - z[3]);
    return clip(mixed(s.p.mode, z[0] + z[3] * r * 0.35, (z[1] + z[2] * 0.75) * (0.80 + r * 0.70), x - z[0] + z[2] * (0.65 + drive * 0.45)), 0.20 + drive * 0.50);
}
