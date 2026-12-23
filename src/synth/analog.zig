//! The virtual analogue oscillator of GLIESE_710: band-limited shapes that
//! morph into each other, up to eight detuned copies, and five characters.
const std = @import("std");
const m = @import("math.zig");
const Pair = m.Pair;
const Analog = @This();
pub const copies = 8;
pub const Model = enum { native, moog, roland, oberheim, sequential };
pub const Params = struct {
    model: Model = .native,
    /// 0 sine, 1 saw, 2 reversed saw, 3 square, 4 triangle, 5 pulse.
    shape: f32 = 1,
    width: f32 = 0.5,
    /// Semitones from the lowest copy to the highest.
    detune: f32 = 0,
    copies: usize = 1,
    spread: f32 = 0.5,
    ring: f32 = 0,
    fold: f32 = 0,
};
/// What follows from the settings alone, shared by all voices.
pub const Setup = struct {
    p: Params,
    ratio: [copies]f32 = @splat(1),
    aux: [copies]f32 = @splat(1),
    pan: [copies]Pair = undefined,
    scale: f32,
    pub fn init(raw: Params) Setup {
        var p = raw;
        p.copies = std.math.clamp(p.copies, 1, copies);
        p.shape = m.clamp(p.shape, 0, 5);
        p.width = m.clamp(p.width, 0.05, 0.95);
        p.ring = m.clamp(p.ring, 0, 1);
        p.fold = m.clamp(p.fold, 0, 1);
        var s = Setup{ .p = p, .scale = 1 / @sqrt(m.fl(p.copies)) };
        const offsets = [copies]f32{ -0.72, 0.41, -0.18, 0.93, -0.56, 0.24, 0.68, -0.35 };
        const looseness: f32 = switch (p.model) {
            .native => 0,
            .moog => 1.65,
            .roland => 0.28,
            .oberheim => 1.25,
            .sequential => 0.95,
        };
        for (0..p.copies) |i| {
            const place = if (p.copies == 1) 0 else m.fl(i) / m.fl(p.copies - 1) * 2 - 1;
            const angle = (place * p.spread + 1) * 0.25 * m.pi;
            s.pan[i] = .{ @cos(angle), @sin(angle) };
            s.ratio[i] = m.semitones(place * p.detune * 0.5 + offsets[i] * looseness / 100);
            const cents: f32 = switch (p.model) {
                .oberheim => 6.5 + 0.4 * m.fl(i % 3),
                .sequential => 3 + 0.25 * m.fl((i + 1) % 4),
                .moog => -1.2,
                else => 0,
            };
            s.aux[i] = m.semitones(cents / 100);
        }
        return s;
    }
};

phase: [copies]f32 = @splat(0),
aux: [copies]f32 = @splat(0.173),
sub: [copies]f32 = @splat(0),
drift: [copies]f32 = blk: {
    var d: [copies]f32 = undefined;
    for (&d, 1..) |*x, i| x.* = @mod(0.137 * @as(f32, i), 1);
    break :blk d;
},
last_in: [copies]f32 = @splat(0),
last_out: [copies]f32 = @splat(0),

fn blep(phase: f32, step: f32) f32 {
    if (phase < step) {
        const t = phase / step;
        return t + t - t * t - 1;
    }
    if (phase > 1 - step) {
        const t = (phase - 1) / step;
        return t * t + t + t + 1;
    }
    return 0;
}
fn saw(phase: f32, step: f32) f32 {
    return 2 * phase - 1 - blep(phase, step);
}
fn pulse(phase: f32, step: f32, width: f32) f32 {
    const late = if (phase < width) phase - width + 1 else phase - width;
    return @as(f32, if (phase < width) 1 else -1) + blep(phase, step) - blep(late, step);
}
fn triangle(phase: f32) f32 {
    return 2 * @abs(2 * phase - 1) - 1;
}
fn basic(which: usize, width: f32, phase: f32, step: f32) f32 {
    return switch (which) {
        0 => @sin(phase * m.tau),
        1 => saw(phase, step),
        2 => -saw(phase, step),
        3 => pulse(phase, step, 0.5),
        4 => triangle(phase),
        else => pulse(phase, step, width),
    };
}
fn shaped(shape: f32, width: f32, phase: f32, step: f32) f32 {
    const low: usize = @intFromFloat(shape);
    const t = shape - @floor(shape);
    const a = basic(low, width, phase, step);
    return if (t == 0) a else m.lerp(a, basic(low + 1, width, phase, step), t);
}
fn soft(x: f32, comptime drive: f32) f32 {
    const g = 1 + drive * 8;
    return m.tanh(x * g) / comptime std.math.tanh(@as(f32, g));
}
fn skew(x: f32, amount: f32) f32 {
    return x + amount * (x * x - 0.3333333);
}

/// `bend` moves the shape for this frame only.
pub fn tick(v: *Analog, s: *const Setup, hz: f32, bend: f32, rate: f32) Pair {
    const p = &s.p;
    const base = m.clamp(hz, 1, rate * 0.49) / rate;
    const shape = m.clamp(p.shape + bend, 0, 5);
    var out = m.both(0);
    for (0..p.copies) |i| {
        const step = base * s.ratio[i] * v.wander(p.model, i, rate);
        const aux_step = base * s.ratio[i] * s.aux[i];
        const phase = v.phase[i];
        var x = shaped(shape, p.width, phase, step);
        switch (p.model) {
            .native => {},
            .moog => x = m.clamp(soft(skew(x * 1.04, 0.055) * 1.08, 0.12) * 0.92, -1.35, 1.35),
            .roland => {
                x = x * 0.84 + @as(f32, if (v.sub[i] < 0.5) 0.26 else -0.26);
                const y = x - v.last_in[i] + 0.995 * v.last_out[i];
                v.last_in[i] = x;
                v.last_out[i] = y;
                x = soft(y, 0.035) * 0.96;
            },
            .oberheim => {
                const width = m.clamp(p.width + @as(f32, if (i & 1 == 0) 0.075 else -0.075), 0.08, 0.92);
                x = x * 0.74 + shaped(shape, width, m.wrap(v.aux[i] + 0.083), aux_step) * 0.36;
                x = soft(skew(x, 0.025) * 1.04, 0.07) * 0.9;
            },
            .sequential => {
                x = x * 0.78 + saw(v.aux[i], aux_step) * 0.16 + triangle(m.wrap(v.aux[i] + 0.25)) * 0.10;
                x = soft(skew(x, 0.015) * 1.02, 0.055) * 0.94;
            },
        }
        if (p.ring > 0) x += (x * @sin(phase * m.tau * 2) - x) * p.ring;
        if (p.fold > 0) x += (m.fold(x * (1 + p.fold * 8)) - x) * p.fold;
        v.phase[i] = m.wrap(phase + step);
        v.sub[i] = m.wrap(v.sub[i] + base * s.ratio[i] * 0.5);
        // The second oscillator of this one restarts with the first.
        if (p.model == .sequential) {
            v.aux[i] = if (phase + step >= 1) 0 else m.wrap(v.aux[i] + aux_step * 1.002);
        } else v.aux[i] = m.wrap(v.aux[i] + aux_step);
        out += m.both(x) * s.pan[i];
    }
    return out * m.both(s.scale);
}
fn wander(v: *Analog, model: Model, i: usize, rate: f32) f32 {
    const n = m.fl(i);
    const speed: f32, const cents: f32 = switch (model) {
        .native => return 1,
        .moog => .{ 0.075 + 0.011 * n, 1.45 },
        .roland => .{ 0.045 + 0.006 * n, 0.18 },
        .oberheim => .{ 0.095 + 0.013 * n, 0.85 },
        .sequential => .{ 0.065 + 0.009 * n, 0.55 },
    };
    v.drift[i] = m.wrap(v.drift[i] + speed / rate);
    const wobble = @sin(v.drift[i] * m.tau) + 0.35 * @sin((v.drift[i] * 0.37 + 0.11 * n) * m.tau);
    return m.semitones(cents * wobble / 100);
}
