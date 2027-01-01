const lib = @import("../workbench/primitives.zig");
const Lane = @import("../workbench/diy.zig");
const sat = lib.sat;
const clamp = lib.clamp;
pub fn tick(s: *Lane, k: lib.Kind, p: lib.Params, x: lib.Frame, fs: f32, connected: [2]bool) lib.Frame {
    var y: lib.Frame = @splat(0);
    switch (k) {
        .sc_osc => {
            s.drift += (s.random.next() - s.drift) * (1 - @exp(-8 / fs));
            const step = lib.hz(Lane.pitch(p, x[0] + x[2] * p[6] * 0.01 + s.drift * p[7] * 0.001), fs) / fs;
            const before = s.osc.phase;
            const w = s.osc.tick(step, (p[2] + p[3] * x[1]) * 0.01, false);
            const skew = p[5] * 0.003;
            const drive = 0.6 + p[4] * 0.016;
            const sine = (sat(drive * w.tri + skew) - sat(skew)) / sat(drive);
            y = .{ sine, w.tri, w.saw, w.pulse, if (s.osc.phase < before) 1 else 0 };
        },
        .sc_lfo => {
            if (s.resetEdge(x[0])) {
                s.phase = 0;
                s.second = 0;
            }
            const step = 0.1 * @exp2(clamp(x[1], -6, 6)) / fs;
            _ = Lane.advance(&s.phase, p[0] * step);
            const edge = Lane.advance(&s.second, p[1] * step);
            const a = p[3] * 0.01;
            y = .{ a * Lane.tri(s.phase), if (s.phase < p[2] * 0.01) a else -a, a * (2 * s.second - 1), if (edge) 1 else 0, 0 };
        },
        .sc_hold => {
            const white = s.noise(fs);
            s.phase += (@abs(white) - s.phase) * (1 - @exp(-35 / fs));
            const src = if (connected[0]) x[0] else if (p[3] == 0) white else if (p[3] == 1) s.pink else s.phase;
            // Exponential charge leakage and an independent output slew.
            if (s.resetEdge(x[1])) s.held = src * p[2] * 0.01 else s.held *= @exp(-1000 / (p[0] * fs));
            s.second += (s.held - s.second) * lib.coeff(p[1], fs);
            y = .{ s.second, s.phase, white, s.pink, 0 };
        },
        .sc_ring => {
            // The rack's normalized full scale corresponds to the nominal ten-volt range.
            y[1] = x[0] * x[1];
            y[0] = sat((x[0] * p[0] + x[1] * p[1] + y[1] * p[2] + x[2] * p[3]) * 0.01 + 0.4 * x[3] * y[1]);
        },
        .sc_vcf => {
            const f = Lane.cutoff(p, x, fs);
            const a = 1 - @exp(-6.2831853 * (22000 - 155 * p[3]) / fs);
            s.z[0] += a * (sat(x[0] * (1 + p[2] * 0.03)) - s.z[0]);
            const w = s.filter.tick(s.z[0], f, p[1] * 0.01, fs);
            for (0..3) |i| {
                s.z[i + 1] += a * (w[i + 1] - s.z[i + 1]);
                y[i] = sat(s.z[i + 1]);
            }
        },
        .sc_multi => {
            const f = p[0] * @exp2(clamp(x[1] * p[4] * 0.04 + x[3] * p[5] * 0.01, -10, 10));
            y = s.filter.tick(x[0], f, p[1] * 0.01 + x[2], fs);
            y[0] = x[0] + (sat(y[1 + @as(usize, @intFromFloat(p[2]))]) - x[0]) * p[3] * 0.01;
        },
        .sc_vca => {
            const v = sat(2 * x[0]) * Lane.velocity(x) * p[3] * 0.004;
            y[1] = v * clamp(x[1] + p[0] * 0.01, 0, 1.5) * p[1] * 0.01;
            y[2] = v * (@exp2(4 * clamp(x[4], 0, 1)) - 1) / 15 * p[2] * 0.01;
            y[0] = y[1] + y[2];
        },
        else => unreachable,
    }
    return y;
}
