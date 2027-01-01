//! Normalized voice-card approximations. All frequency controls are in Hz.
const std = @import("std");
const c = @import("circuits.zig");
const clamp = std.math.clamp;
const State = struct {
    a: f32 = 0,
    b: f32 = 0,
    fn tick(s: *State, input: f32, sr: f32, hz: f32, q: f32, mode: i32) f32 {
        const g = @tan(std.math.pi * clamp(hz * (1 - 0.09 * q), 10, 0.4 * sr) / sr);
        const k = 2 - 1.91 * q;
        const band = (s.a + g * (input - s.b)) / (1 + g * (g + k));
        const low = s.b + g * band;
        s.a = clamp(2 * band - s.a, -8, 8);
        s.b = clamp(2 * low - s.b, -8, 8);
        const high = input - low - k * band;
        return switch (mode) {
            1 => high,
            2 => band,
            3 => high + low,
            else => low,
        };
    }
};
pub const Voice = struct {
    a: c.Osc = .{},
    b: c.Osc = .{},
    sv: [2]State = @splat(.{}),
    poles: c.Filter = .{},
    cutoff: f32 = 0,
    edge: f32 = 0,
    seed: u32 = 17,
    pub fn tick(v: *Voice, p: []const f32, sr: f32, hz: f32, fc: f32, lf: f32, start: bool, engine: i32) f32 {
        const pwm = lf * p[35] * 0.004;
        const before = v.a.phase;
        const a = v.a.tick(hz / sr, p[14] * 0.01 + pwm, false);
        const ratio = @exp2((p[19] + p[20] * 0.01) / 12);
        const b = v.b.tick(hz * ratio / sr, p[18] * 0.01 - pwm, false);
        if (p[48] > 0.5 and v.a.phase < before) {
            v.edge = 0.18 * (v.b.phase - v.a.phase * ratio);
            v.b.phase = @mod(v.a.phase * ratio, 1);
        }
        v.seed = v.seed *% 1664525 +% 1013904223;
        const noise = @as(f32, @floatFromInt(v.seed >> 8)) / 8388608 - 1;
        const mix = (a.saw * p[12] + a.pulse * p[13] + a.sub * p[15] + b.saw * p[16] + b.pulse * p[17] + b.tri * p[21] + a.saw * b.pulse * p[22] + noise * p[23]) * 0.004 + v.edge;
        v.edge *= 0.27;
        const target = clamp(fc * @exp2(b.tri * p[49] * 0.025), 10, sr * 0.42);
        if ((start and p[50] > 0.5) or v.cutoff == 0) v.cutoff = target;
        v.cutoff += (target - v.cutoff) * (1 - @exp(-1000 / (sr * @max(p[51], 0.01))));
        const q = p[25] * 0.01;
        const drive = 1 + p[26] * 0.023;
        const input = c.sat(mix * drive);
        const sv = v.sv[0].tick(input, sr, v.cutoff, q, @intFromFloat(@round(p[52])));
        const second = v.sv[1].tick(if (p[53] > 1.5) input else c.sat(sv), sr, v.cutoff * @exp2(p[54] / 12), p[55] * 0.01, @intFromFloat(@round(p[56])));
        const dual = if (p[53] < 0.5) sv else if (p[53] < 1.5) second else (sv + second) * 0.5;
        const steps = [_]f32{ 0, 0.16, 0.32, 0.48, 0.63, 0.77, 0.93, 1.13 };
        const ladder = engine == 2;
        const res = if (!ladder and p[57] > 0.5) steps[@intFromFloat(@round(clamp(q, 0, 1) * 7))] else q;
        // Compensate passband loss on the Curtis path. The stock ladder
        // limits cutoff and saturates inside the implicit feedback solve.
        const poles = v.poles.tick(if (ladder) .ladder else .chip, sr, mix, if (ladder and p[58] < 0.5) @min(v.cutoff, 12000) else v.cutoff, res, drive * if (ladder) @as(f32, 1) else (1 + 3.7 * res) / (1 + 0.518 * res));
        const blend = if (engine == 1) 1 - p[59] * 0.01 else p[59] * 0.01;
        return c.sat(poles + (dual - poles) * blend) * 0.58;
    }
};
test "Octavia bounds sync and all feedback paths at extreme settings" {
    var v: Voice = .{};
    var p: [60]f32 = @splat(100);
    p[19] = 12;
    p[51] = 0;
    p[52] = 1;
    p[56] = 2;
    p[54] = 0;
    for ([_]f32{ 32000, 44100, 96000 }) |sr| for (0..3) |i| {
        for (0..5000) |j| {
            p[59] = if (j % 2 == 0) 0 else 100;
            const y = v.tick(&p, sr, 330, if (j % 97 < 42) 20 else 20000, 1, j == 0, @intCast(i));
            try std.testing.expect(@abs(y) <= 0.59);
        }
    };
}
