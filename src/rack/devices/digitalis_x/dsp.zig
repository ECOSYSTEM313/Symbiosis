const lib = @import("../workbench/primitives.zig");
const Lane = @import("../workbench/diy.zig");
const sat = lib.sat;
const clamp = lib.clamp;
pub fn tick(s: *Lane, k: lib.Kind, p: lib.Params, x: lib.Frame, fs: f32) lib.Frame {
    var y: lib.Frame = @splat(0);
    switch (k) {
        .dx_osc => {
            // Soft sync nudges the slave toward the closest cycle boundary.
            if (s.resetEdge(x[1])) {
                if (p[5] == 2) s.osc.phase = 0;
                if (p[5] == 1) s.osc.phase = @mod(s.osc.phase - 0.42 * (s.osc.phase - @round(s.osc.phase)), 1);
            }
            const step = lib.hz(Lane.pitch(p, x[0]) * (1 + x[3] * p[4] * 0.01), fs) / fs;
            const before = s.osc.phase;
            const w = lib.wave(&s.osc, step, (p[2] + x[2] * p[3]) * 0.01, false);
            y = .{ w[3], w[1], w[2], w[4], if (s.osc.phase < before) 1 else 0 };
        },
        .dx_lfo => {
            if (s.resetEdge(x[0])) s.phase = p[2] / 360;
            _ = Lane.advance(&s.phase, p[0] * 0.1 * @exp2(clamp(x[1], -6, 6)) / fs);
            const a = p[1] * 0.01;
            y = .{ a * @sin(s.phase * 6.2831853), a * @cos(s.phase * 6.2831853), a * Lane.tri(s.phase), if (s.phase < p[3] * 0.01) a else -a, 0 };
        },
        .dx_sum => {
            const bal = clamp(x[3] * 0.32, -1, 1);
            y[1] = x[0] * x[1];
            y[0] = sat((x[0] * p[0] * (1 + bal) + x[1] * p[1] * (1 - bal) + x[2] * p[2] + y[1] * p[3]) * 0.01);
        },
        .dx_vcf => {
            // Four trapezoidal OTA cells with band feedback from taps two and four.
            // Solve the unsaturated loop before limiting the differential drive.
            const g = @tan(3.14159265 * Lane.cutoff(p, x, fs) / fs);
            const a = g / (1 + g);
            const b = 1 - a;
            const two = b * (a * s.z[0] + s.z[1]);
            const four = a * a * two + b * (a * s.z[2] + s.z[3]);
            const r = p[1] * 0.014;
            var u = (x[0] * (1 + p[2] * 0.025) + r * (two - four)) / (1 - r * a * a * (1 - a * a));
            for (&s.z, 1..) |*z, i| {
                const delta = a * (sat(u) - z.*);
                u = z.* + delta;
                z.* = clamp(u + delta, -2, 2);
                y[i] = u;
            }
            y[0] = y[1 + @as(usize, @intFromFloat(p[3]))];
        },
        .dx_vca => {
            const linear = clamp(x[1] + p[0] * 0.01, 0, 1.5);
            const expo = @exp2(clamp(x[4] * p[1] * 0.02, -3, 2));
            y[0] = sat(x[0] * (1 + p[2] * 0.04)) * linear * expo * Lane.velocity(x) * p[3] * 0.004;
        },
        else => unreachable,
    }
    return y;
}
