//! S5.3 per-note harmonic band and parallel nonlinear state-variable filter.
const std = @import("std");
const tau = std.math.tau;
pub const Params = [16]f32;
const count = 16;
fn soft(x: f32) f32 {
    return x / @sqrt(1 + x * x);
}
fn unit(x: f32) f32 {
    return std.math.clamp(x, 0, 1);
}
pub const State = struct {
    phase: f64 = 0,
    sweep: f32 = 0,
    delta: f32 = 0,
    amps: [count]f32 = @splat(0),
    steps: [count]f32 = @splat(0),
    active: bool = false,
    g: f32 = 0,
    k: f32 = 0,
    dc: f32 = 0,
    dc_coeff: f32 = 0,
    last: f32 = 0,
    low: f32 = 0,
    band: f32 = 0,
    // Refresh every 64 samples. Ramp amplitudes over the entire control interval.
    pub fn control(s: *State, p: Params, hz: f32, rate: f32, age: f32, velocity: f32, pressure: f32, cut: f32, res: f32) void {
        const center = 1 + 15 * unit(p[1] + 0.48 * p[4] * @sin(tau * s.sweep) + p[6] * @exp(-age / (0.008 + 2 * p[7] * p[7])) + p[9] * pressure + p[10] * (velocity - 0.5));
        s.sweep += (0.025 + 7 * p[5] * p[5]) * 64 / rate;
        s.sweep -= @floor(s.sweep);
        s.delta = hz / rate * @exp2(p[8] * 18 / 1200);
        const width = 0.55 + 7 * p[2] * p[2];
        var energy: f32 = 0;
        var target: [count]f32 = undefined;
        for (&target, 1..) |*a, i| {
            const h: f32 = @floatFromInt(i);
            const d = (h - center) / width;
            const mix = if (i % 2 == 0) 1 + p[3] else 1 - p[3];
            a.* = mix / ((1 + d * d) * @sqrt(h));
            energy += a.* * a.*;
        }
        // Normalize before the guard so a vanishing upper band cannot be amplified.
        const scale = 0.32 * p[0] * velocity / @sqrt(0.08 + energy);
        s.active = false;
        for (&s.amps, &s.steps, target, 1..) |*a, *step, t, i| {
            const f = s.delta * @as(f32, @floatFromInt(i));
            if (f >= 0.49) a.* = 0;
            const goal = scale * t * unit((0.49 - f) / 0.07);
            if (goal == 0 and @abs(a.*) < 0.000001) a.* = 0;
            step.* = (goal - a.*) / 64;
            s.active = s.active or goal != 0 or a.* != 0;
        }
        // Two trapezoidal substeps per output sample.
        s.g = @tan(std.math.pi * @min(0.21, 55 * @exp2(8.4 * cut) / (2 * rate)));
        s.k = 2 - 1.84 * res;
        s.dc_coeff = 1 - @exp(-tau * 14 / rate);
    }
    pub fn oscillator(s: *State) f32 {
        s.phase += s.delta;
        s.phase -= @floor(s.phase);
        if (!s.active) return 0;
        const angle: f32 = @floatCast(tau * s.phase);
        var prev: f32 = 0;
        var cur = @sin(angle);
        const twice = 2 * @cos(angle);
        var sum: f32 = 0;
        for (&s.amps, s.steps) |*a, step| {
            a.* += step;
            sum += a.* * cur;
            const next = twice * cur - prev;
            prev = cur;
            cur = next;
        }
        return sum;
    }
    fn substep(s: *State, input: f32, p: Params) f32 {
        const bias = p[13] * 0.85;
        const drive = 1 + 6 * p[12];
        const fb = 0.45 * s.k * p[14] * soft(2 * s.band);
        const x = soft(drive * input + bias + fb) - soft(bias);
        const bp = (s.band + s.g * (x - s.low)) / (1 + s.g * (s.g + s.k));
        const lp = s.low + s.g * bp;
        const hp = x - lp - s.k * bp;
        s.band = std.math.clamp(2 * bp - s.band, -2, 2);
        s.low = std.math.clamp(2 * lp - s.low, -2, 2);
        const z = 2 * p[15];
        return soft(lp * @max(0, 1 - z) + bp * (1 - @abs(z - 1)) + hp * @max(0, z - 1)) / @sqrt(drive);
    }
    pub fn filter(s: *State, input: f32, p: Params) f32 {
        const a = s.substep(0.5 * (s.last + input), p);
        const b = s.substep(input, p);
        s.last = input;
        const y = 0.5 * (a + b);
        s.dc += s.dc_coeff * (y - s.dc);
        return y - s.dc;
    }
};

test "S5.3 harmonics fall away above the guard and velocity changes focus" {
    var p: Params = @splat(0);
    p[0] = 1;
    p[10] = 1;
    p[1] = 0.5;
    var s = State{};
    s.control(p, 220, 48000, 0, 0.1, 0, 0.5, 0.3);
    for (0..64) |_| _ = s.oscillator();
    const quiet = s.amps;
    s.control(p, 220, 48000, 1, 0.9, 0, 0.5, 0.3);
    for (0..64) |_| _ = s.oscillator();
    try std.testing.expect(quiet[1] > quiet[13] and s.amps[13] > s.amps[1]);
    s.control(p, 6000, 48000, 2, 1, 0, 1, 1);
    for (s.amps[3..]) |a| try std.testing.expectEqual(0, a);
    s.control(p, 24000, 48000, 2, 1, 0, 1, 1);
    try std.testing.expect(!s.active);
}

test "S5.3 maximum feedback and bias settle across rates" {
    var p: Params = @splat(1);
    for ([_]f32{ 32000, 44100, 48000, 96000, 192000 }) |rate| {
        var s = State{};
        for (0..96000) |i| {
            if (i % 64 == 0) {
                p[15] = @as(f32, @floatFromInt(i % 1024)) / 1024;
                s.control(p, 330, rate, @as(f32, @floatFromInt(i)) / rate, 1, 1, if (i < 8192) p[15] else 0.85, 1);
            }
            const wave = s.oscillator();
            const y = s.filter(if (i < 8192) wave else 0, p);
            try std.testing.expect(std.math.isFinite(y) and @abs(y) < 1);
            if (i > 95900) try std.testing.expect(@abs(y) < 0.001);
        }
    }
}

fn probe(p: Params) [1024]f32 {
    var s = State{};
    var buf: [1024]f32 = undefined;
    for (&buf, 0..) |*out, i| {
        if (i % 64 == 0) s.control(p, 330, 48000, @as(f32, @floatFromInt(i)) / 48000, 0.82, 0.45, 0.63, 0.4);
        const dry = s.oscillator();
        out.* = dry + p[11] * (s.filter(dry, p) - dry);
    }
    return buf;
}
test "S5.3 each Color knob changes a pressure-sensitive note" {
    const p = Params{ 0.8, 0.24, 0.32, -0.25, 0.23, 0.32, 0.18, 0.3, 0.3, 0.12, 0.25, 0.68, 0.42, -0.33, 0.56, 0.24 };
    const base = probe(p);
    for (0..p.len) |i| {
        var changed = p;
        changed[i] = 0;
        const result = probe(changed);
        var diff: f32 = 0;
        for (base, result) |a, b| diff += @abs(a - b);
        try std.testing.expect(std.math.isFinite(diff) and diff > 0.0001);
    }
}
