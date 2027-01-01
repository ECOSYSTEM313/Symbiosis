const lib = @import("../workbench/primitives.zig");
const Lane = @import("../workbench/diy.zig");
const sat = lib.sat;
const clamp = lib.clamp;
pub fn tick(s: *Lane, k: lib.Kind, p: lib.Params, x: lib.Frame, fs: f32) lib.Frame {
    var y: lib.Frame = @splat(0);
    switch (k) {
        .st_osc => {
            const key = clamp(x[0] + x[2] * p[5] * 0.01, -10, 8);
            if (!s.trig or p[3] == 0) s.held = key else s.held += (key - s.held) * lib.coeff(p[3], fs);
            s.trig = true;
            const step = lib.hz(Lane.pitch(p, s.held), fs) / fs;
            const before = s.osc.phase;
            const w = s.osc.tick(step, (p[2] + p[4] * x[1]) * 0.01, true);
            y = .{ w.saw, w.pulse, w.sub, w.tri, if (s.osc.phase < before) 1 else 0 };
        },
        .st_lfo => {
            if (s.resetEdge(x[0])) s.phase = 0;
            _ = Lane.advance(&s.phase, 0.1 * p[0] * @exp2(clamp(x[1], -6, 6)) / fs);
            const a = p[1] * 0.01;
            const white = s.noise(fs);
            y = .{ Lane.tri(s.phase) * a, if (s.phase < p[2] * 0.01) a else -a, white, white + (s.pink - white) * p[3] * 0.01, 0 };
        },
        .st_mix => {
            var sum: f32 = 0;
            for (0..4) |j| sum += p[j] * x[j] * 0.012;
            y[0] = sat(sum);
        },
        .st_vcf => {
            // Recover some low end as band feedback increases.
            const input = sat(x[0] * (1 + p[2] * 0.035));
            s.held += (input - s.held) * (1 - @exp(-6.2831853 * 125 / fs));
            y = s.filter.tick(input, Lane.cutoff(p, x, fs), p[1] * 0.01, fs);
            y[1] += s.held * p[1] * p[3] * 0.00008;
            y[0] = sat(y[1 + @as(usize, @intFromFloat(p[6]))] * (1 + 0.02 * p[7]));
        },
        .st_vca => {
            const bias = p[2] * 0.004;
            const gain = clamp(x[1] + p[0] * 0.01, 0, 1.5) * Lane.velocity(x);
            y[0] = (sat(x[0] * (1 + 0.045 * p[1]) + bias) - sat(bias)) * gain * p[3] * 0.004;
        },
        else => unreachable,
    }
    return y;
}
