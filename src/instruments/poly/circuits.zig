//! Normalized circuit approximations. All storage belongs to the instrument.
const std = @import("std");
const clamp = std.math.clamp;
const tau = std.math.tau;
pub fn sat(x: f32) f32 {
    const a = clamp(x, -3, 3);
    return a * (27 + a * a) / (27 + 9 * a * a);
}
fn edge(p: f32, d: f32) f32 {
    if (p < d) {
        const x = p / d - 1;
        return -x * x;
    }
    if (p > 1 - d) {
        const x = (p - 1) / d + 1;
        return x * x;
    }
    return 0;
}
pub const Waves = struct { saw: f32, pulse: f32, tri: f32, sub: f32 };
pub const Osc = struct {
    phase: f32 = 0,
    odd: bool = false,
    pub fn tick(o: *Osc, step: f32, width: f32, rc: bool) Waves {
        const d = clamp(step, 0.000001, 0.42);
        const p = o.phase;
        const w = clamp(width, 0.06, 0.94);
        const t = p - w;
        const b = edge(p, d);
        const subphase = (p + @as(f32, @floatFromInt(@intFromBool(o.odd)))) * 0.5;
        const sub = @as(f32, if (o.odd) -1 else 1) + edge(subphase, d * 0.5) - edge(if (o.odd) subphase - 0.5 else subphase + 0.5, d * 0.5);
        o.phase += d;
        if (o.phase >= 1) {
            o.phase -= 1;
            o.odd = !o.odd;
        }
        // Curved charge between resets, with its analytic mean removed.
        const ramp = if (rc) 2 * ((1 - @exp(-0.82 * p)) / (1 - @exp(-0.82)) - (1.0 / (1 - @exp(-0.82)) - 1.0 / 0.82)) else 2 * p - 1;
        return .{ .saw = ramp - b, .pulse = @as(f32, if (t < 0) 1 else -1) - (2 * w - 1) + b - edge(if (t < 0) t + 1 else t, d), .tri = 1 - 4 * @abs(p - 0.5), .sub = sub };
    }
};
pub const Shape = enum { ladder, ota, chip, diode };
pub const Filter = struct {
    z: [4]f32 = @splat(0),
    dc: f32 = 0,
    pub fn tick(f: *Filter, shape: Shape, sr: f32, input: f32, hz: f32, res: f32, drive: f32) f32 {
        // Solve the linear part of the four trapezoidal stages simultaneously.
        // The saturating feedback derivative is bounded by one, so Newton's
        // denominator stays positive even with a hot input and full resonance.
        const g = @tan(std.math.pi * clamp(hz, 12, 0.39 * sr) / sr);
        const a = g / (1 + g);
        const k = res * switch (shape) {
            .ladder => @as(f32, 3.85),
            .ota => 3.42,
            .chip => 3.7,
            .diode => 3.78,
        };
        const bias = (1 - a) * (f.z[3] + a * (f.z[2] + a * (f.z[1] + a * f.z[0])));
        const h = k * a * a * a * a;
        const x = input * drive * (if (shape == .diode) 1 + k * 0.48 else 1 + k * 0.14) - k * bias;
        const hardness: f32 = switch (shape) {
            .ladder => 1.28,
            .ota => 0.47,
            .chip => 0.82,
            .diode => 1.06,
        };
        var u = sat(x * hardness / (1 + h)) / hardness;
        for (0..2) |_| {
            const t = sat((x - h * u) * hardness);
            u -= (u - t / hardness) / (1 + h * (1 - t * t));
        }
        var y = u;
        for (&f.z) |*z| {
            const v = (y - z.*) * a;
            y = z.* + v;
            z.* = clamp(y + v, -5, 5);
        }
        f.dc += (y - f.dc) * (1 - @exp(-tau * 18 / sr));
        return y - f.dc;
    }
};
pub const Env = struct {
    value: f32 = 0,
    rise: bool = false,
    pub fn tick(e: *Env, sr: f32, gate: bool, start: bool, a: f32, d: f32, s: f32, r: f32) f32 {
        if (start) e.rise = true;
        if (!gate) e.rise = false;
        const target: f32 = if (e.rise) 1.1 else if (gate) s else 0;
        const rate: f32 = if (e.rise) 2398 / a else if (gate) 4605 / d else 9210 / r;
        e.value += (target - e.value) * (1 - @exp(-rate / sr));
        if (e.value >= 1) {
            e.rise = false;
            e.value = 1;
        }
        if (!gate and e.value < 0.00001) e.value = 0;
        return e.value;
    }
};
const Line = struct {
    cells: [256]f32 = @splat(0),
    pos: u8 = 0,
    phase: f32 = 0,
    pre: f32 = 0,
    post: f32 = 0,
    hold: f32 = 0,
    fn tick(l: *Line, sr: f32, x: f32, hz: f32) f32 {
        const alpha = 1 - @exp(-tau * @min(7200, hz * 0.35) / sr);
        const prev = l.pre;
        l.pre += (x - l.pre) * alpha;
        const dt = 2 * hz / sr;
        l.phase += dt;
        while (l.phase >= 1) {
            l.phase -= 1;
            l.hold = l.cells[l.pos];
            l.cells[l.pos] = 0.93 * sat(prev + (l.pre - prev) * (1 - l.phase / dt));
            l.pos +%= 1;
        }
        l.post += (l.hold - l.post) * alpha;
        return l.post;
    }
};
pub const Ensemble = struct {
    lines: [3]Line = @splat(.{}),
    independent: [3]f32 = .{ 0, 0.32, 0.69 },
    slow: f32 = 0,
    fast: f32 = 0,
    pub fn tick(e: *Ensemble, sr: f32, x: @Vector(2, f32), mode: i32, depth: f32, wet: f32) @Vector(2, f32) {
        const Pair = @Vector(2, f32);
        e.slow += 0.61 / sr;
        e.slow -= @floor(e.slow);
        e.fast += 5.9 / sr;
        e.fast -= @floor(e.fast);
        var taps: [3]f32 = undefined;
        for (&e.lines, 0..) |*l, i| {
            const p = @as(f32, @floatFromInt(i)) / 3;
            // Three free-running clock modulators for the string ensemble.
            const rates = [_]f32{ 0.54, 0.71, 0.83 };
            if (mode == 3) {
                e.independent[i] += rates[i] / sr;
                e.independent[i] -= @floor(e.independent[i]);
            }
            const motion = if (mode == 3) 0.31 * @sin(tau * e.independent[i]) else 0.28 * @sin(tau * (e.slow + p)) + if (mode == 2) 0.044 * @sin(tau * (e.fast - p)) else 0;
            taps[i] = l.tick(sr, if (i == 1) (x[0] + x[1]) * 0.5 else if (i == 0) x[0] else x[1], 18000 * (1 + depth * motion));
        }
        const y = Pair{ taps[0] + 0.55 * taps[1], taps[2] + 0.55 * taps[1] };
        return x + (y - x) * @as(Pair, @splat(if (mode == 0) 0 else wet));
    }
};
test "Poly cards keep bounded states through cutoff and resonance extremes" {
    for ([_]f32{ 22050, 44100, 48000, 96000 }) |sr| for (std.enums.values(Shape)) |shape| {
        var f: Filter = .{};
        for (0..16000) |i| {
            const y = f.tick(shape, sr, if (i < 12000) @sin(@as(f32, @floatFromInt(i))) else 0, if (i % 11 == 0) 12 else 19000, 1, 4);
            try std.testing.expect(@abs(y) < 8);
        }
    };
}
test "Poly cards clock each bucket twice per cycle and preserve delay through bypass" {
    var e: Ensemble = .{};
    for (0..340) |i| {
        const x: f32 = if (i < 4) 1 else 0;
        const out = e.tick(48000, @splat(x), if (i < 10) 0 else 1, 0, 1);
        if (i >= 10) try std.testing.expect(@abs(out[0]) < 0.00001);
    }
    for (0..10) |_| if (e.tick(48000, @splat(0), 1, 0, 1)[0] > 0.01) return;
    return error.NoBucketReturn;
}
