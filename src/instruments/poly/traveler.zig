//! Traveler 01. Circuit-inspired approximations from the supplied design notes.
const std = @import("std");
const c = @import("circuits.zig");
const clamp = std.math.clamp;
const tau = std.math.tau;

// One master per pitch class. Start below MIDI 0 to allow the cello tap.
pub const Choir = struct {
    const divisors = [_]f64{ 478, 451, 426, 402, 379, 358, 338, 319, 301, 284, 268, 253 };
    phases: [12]f64 = @splat(0),
    pub fn advance(t: *Choir, sr: f32, vibrato: f32) void {
        for (&t.phases, divisors) |*p, d| {
            p.* += 2000240 * @as(f64, vibrato) / (d * 1024 * sr);
            p.* -= @floor(p.*);
        }
    }
    pub fn phase(t: *const Choir, note: u7) f32 {
        const p = t.phases[note % 12] * @as(f64, @floatFromInt(@as(u16, 1) << @intCast(note / 12)));
        return @floatCast(p - @floor(p));
    }
};
fn counter(f: f32) f32 {
    return 125000 / @max(2, @round(125000 / @max(8, f)));
}
// Primitive of a centered staircase. Differencing averages all edges
// crossed in a sample, including at wrap where the integral is zero.
fn integral(p: f32, n: f32) f32 {
    const k = @floor(p * n);
    return k * (k - n) / (n * (n - 1)) + (p - k / n) * (2 * k / (n - 1) - 1);
}
fn steps(p: f32, d: f32, n: f32) f32 {
    const b = p + d;
    return (integral(b - @floor(b), n) - integral(p, n)) / d;
}
fn wave(o: *c.Osc, f: f32, sr: f32, w: f32, model: i32, lock: bool) c.Waves {
    const d = clamp((if (lock) counter(f) else f) / sr, 0.00001, 0.42);
    const p = o.phase;
    var y = o.tick(d, w, false);
    if (model < 2) {
        y.saw = steps(p, d, if (model == 0) 32 else 15);
        y.tri = @round(y.tri * 15) / 15;
    }
    return y;
}
const State = struct {
    b: f32 = 0,
    l: f32 = 0,
    fn tick(s: *State, sr: f32, input: f32, fc: f32, res: f32, mode: i32) f32 {
        const g = @tan(std.math.pi * clamp(fc, 18, sr * 0.4) / sr);
        const k = 1.75 - 1.61 * res;
        const x = c.sat(input);
        const bp = (s.b + g * (x - s.l)) / (1 + g * (g + k));
        const lp = s.l + g * bp;
        const hp = x - lp - k * bp;
        s.b = clamp(2 * bp - s.b, -4, 4);
        s.l = clamp(2 * lp - s.l, -4, 4);
        return switch (mode) {
            0 => lp,
            1 => hp,
            2 => bp,
            else => c.sat(bp * 3),
        };
    }
};
pub const Voice = struct {
    osc: [2]c.Osc = @splat(.{}),
    upper: [2]State = @splat(.{}),
    lower: State = .{},
    brass: c.Filter = .{},
    bit: c.Filter = .{},
    hammer: f32 = 0,
    body: f32 = 0,
    fn upperPass(v: *Voice, sr: f32, x: f32, fc: f32, res: f32, steep: bool) f32 {
        const y = v.upper[0].tick(sr, x, fc, res, 0);
        const z = v.upper[1].tick(sr, y, fc, res * 0.65, 0);
        return if (steep) z else y;
    }
    pub fn tick(v: *Voice, p: []const f32, sr: f32, hz: f32, fc: f32, lf: f32, phase: f32, start: bool, vel: f32, pressure: f32) f32 {
        const model: i32 = @intFromFloat(p[2]);
        const pwm = lf * p[35] * 0.004;
        const a = wave(&v.osc[0], hz, sr, p[14] * 0.01 + pwm, model, p[48] > 0);
        const b = wave(&v.osc[1], hz * @exp2((p[19] + p[20] * 0.01) / 12), sr, p[18] * 0.01 - pwm, model, p[48] > 0);
        const raw = (a.saw * p[12] + a.pulse * p[13] + a.sub * p[15] + b.saw * p[16] + b.pulse * p[17] + b.tri * p[21] + a.saw * b.pulse * p[22]) * 0.005;
        const res = p[25] * 0.01;
        const drive = 0.65 + p[26] * 0.026;
        const f2 = p[50] * clamp(fc / p[24], 0.25, 4);
        const mode: i32 = @intFromFloat(p[51] + 1);
        const steep = p[53] > 0;
        const path: i32 = @intFromFloat(p[49]);
        const y = switch (path) {
            0 => v.bit.tick(if (p[23] > 0) .ota else .chip, sr, raw, fc, res, drive),
            1 => v.lower.tick(sr, v.upperPass(sr, raw * drive, fc, res, steep), f2, p[52] * 0.01, mode),
            2 => v.upperPass(sr, v.lower.tick(sr, raw * drive, f2, p[52] * 0.01, mode), fc, res, steep),
            else => 0.5 * (v.upperPass(sr, raw * drive, fc, res, steep) + v.lower.tick(sr, raw * drive, f2, p[52] * 0.01, mode)),
        };
        // A common ripple chain supplies both footages and the struck partials.
        const oct = 2 * phase - @floor(2 * phase);
        const cello = @min(7, @floor(phase * 8)) * (2.0 / 7.0) - 1;
        const violin = @min(7, @floor(oct * 8)) * (2.0 / 7.0) - 1;
        if (start) v.hammer = 0.5 + 0.5 * vel;
        v.hammer *= @exp(-4605 / (sr * p[58]));
        // Aftertouch swells the sustained section and brings forward the
        // struck overtones even with both main oscillators muted.
        const touch = pressure * p[33] * 0.01;
        const piano = v.hammer * (@sin(tau * oct) + (0.5 + 0.5 * touch) * v.hammer * @sin(2 * tau * oct) + (0.18 + 0.32 * touch) * @sin(3 * tau * oct));
        const horn = v.brass.tick(.ladder, sr, violin + 0.36 * cello, fc, 0.55 * res, drive);
        const mix = (violin * p[54] + cello * p[55] + piano * p[56] + horn * p[57]) * 0.009 * (1 + 0.45 * touch);
        v.body += (mix - v.body) * (1 - @exp(-tau * (650 + p[59] * 92) / sr));
        return y + v.body;
    }
};
test "Traveler shared octave and timer stepping" {
    var t: Choir = .{};
    for (0..4096) |_| {
        t.advance(48000, 1);
        const a = t.phase(60);
        try std.testing.expectApproxEqAbs(@mod(a * 2, 1), t.phase(72), 0.000001);
    }
    try std.testing.expectEqual(counter(1044), counter(1045));
    for ([_]f32{ 15, 32 }) |n| {
        var dc: f32 = 0;
        for (0..256) |i| dc += steps(@as(f32, @floatFromInt(i)) / 256, 1.0 / 256.0, n);
        try std.testing.expect(@abs(dc) < 0.001);
    }
}

test "Traveler all dual filter paths and orchestra taps stay bounded at maximum resonance" {
    var p: [60]f32 = @splat(0);
    p[12] = 80;
    p[14] = 47;
    p[18] = 49;
    p[24] = 1200;
    p[25] = 100;
    p[26] = 100;
    p[50] = 2300;
    p[52] = 100;
    p[58] = 400;
    p[59] = 60;
    for ([_]f32{ 32000, 48000, 96000 }) |sr| {
        var v: Voice = .{};
        var t: Choir = .{};
        for (0..4) |route| for (0..3) |mode| for (0..2) |slope| {
            p[49] = @floatFromInt(route);
            p[51] = @floatFromInt(mode);
            p[53] = @floatFromInt(slope);
            p[2] = @floatFromInt(mode);
            p[48] = p[53];
            var power: f64 = 0;
            for (0..1024) |i| {
                t.advance(sr, 1);
                const y = v.tick(&p, sr, 440, if (i % 37 == 0) 17900 else 1350, 0, t.phase(69), i == 0, 1, 0);
                try std.testing.expect(@abs(y) < 12);
                power += y * y;
            }
            try std.testing.expect(power > 0.000001);
        };
        p[12] = 0;
        for (54..58) |j| {
            p[j] = 100;
            var solo: Voice = .{};
            var power: f64 = 0;
            for (0..1024) |i| {
                t.advance(sr, 1);
                const y = solo.tick(&p, sr, 440, 1200, 0, t.phase(69), i == 0, 1, 0);
                power += y * y;
            }
            try std.testing.expect(power > 0.1);
            p[j] = 0;
        }
        p[12] = 80;
    }
}
