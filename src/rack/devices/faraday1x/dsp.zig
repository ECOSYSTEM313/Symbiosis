const lib = @import("../workbench/primitives.zig");
const Self = @This();
const clamp = lib.clamp;
const sat = lib.sat;
osc: lib.Osc = .{},
random: lib.Random = .{},
phase: [3]f32 = @splat(0),
pink: [3]f32 = @splat(0),
poles: [4]f32 = @splat(0),
bank: [3]lib.Filter = @splat(.{}),
held: bool = false,
trigger: bool = false,
rising: bool = false,
env: f32 = 0,
pub fn tick(s: *Self, k: lib.Kind, p: lib.Params, x: lib.Frame, fs: f32, _: [2]bool) lib.Frame {
    var y: lib.Frame = @splat(0);
    switch (k) {
        .fx_core => {
            const pitch = clamp(x[0] + p[0] / 12 + p[1] / 1200 + x[1] * p[3] * 0.01, -10, 8);
            y = lib.wave(&s.osc, lib.hz(261.62557 * @exp2(pitch), fs) / fs, p[2] * 0.01 + x[2] * 0.38, true);
            for (1..5) |i| y[0] += y[i] * p[3 + i] * 0.01;
            y[0] = sat(y[0] * 1.24);
        },
        .fx_air => {
            for (&s.phase, 0..) |*phase, i| {
                if (x[0] > 0.5 and !s.held) phase.* = 0;
                phase.* += 0.1 * p[i] / fs;
                phase.* -= @floor(phase.*);
                y[i] = if (p[3] == 0) @sin(6.2831853 * phase.*) else if (p[3] == 1) 1 - 4 * @abs(phase.* - 0.5) else if (phase.* < 0.5) 1 else -1;
            }
            s.held = x[0] > 0.5;
            y[3] = s.random.next();
            for (&s.pink, [_]f32{ 50, 500, 5000 }, [_]f32{ 3, 1, 0.35 }) |*z, f, w| {
                z.* += (y[3] - z.*) * (1 - @exp(-6.2831853 * f / fs));
                y[4] += z.* * w;
            }
        },
        .fx_ring => {
            y[1] = x[0] * x[1];
            y[0] = sat((x[0] * p[0] + x[1] * p[1] + x[2] * p[2]) * 0.01 + y[1] * clamp(p[3] * 0.01 + x[3], -1, 1));
        },
        .fx_poles => {
            // Resolve linear instantaneous feedback before each bounded OTA transfer.
            const f = lib.hz(p[0] * @exp2(clamp(x[1] * p[4] * 0.04 + x[2] * p[5] * 0.01 + x[3] * 2, -10, 10)), fs);
            const g = @tan(3.14159265 * f / fs);
            const a = g / (1 + g);
            const fb = p[1] * 0.038;
            var memory: f32 = 0;
            for (s.poles) |z| memory = a * memory + (1 - a) * z;
            var u = (x[0] * (1 + p[2] * 0.025) - fb * memory) / (1 + fb * a * a * a * a);
            for (&s.poles, 1..) |*z, i| {
                const d = (sat(u) - z.*) * a;
                u = z.* + d;
                z.* = clamp(u + d, -2, 2);
                y[i] = u;
            }
            y[0] = y[1 + @as(usize, @intFromFloat(p[3]))];
        },
        .fx_modes => {
            const shift = @exp2(clamp(x[1], -6, 6));
            var mix: f32 = 0;
            for (&s.bank, 0..) |*filter, i| {
                const b = filter.tick(x[0], p[i] * shift, p[3] * 0.01, fs);
                mix += b[2] * p[4 + i];
                if (i == 1) y = b;
            }
            y[0] = x[0] + (sat(mix * 0.01) - x[0]) * p[7] * 0.01;
        },
        .fx_env => {
            const gate = x[0] > 0.4;
            const trig = x[1] > 0.4;
            if (gate and (!s.held or (trig and !s.trigger))) s.rising = true;
            s.held = gate;
            s.trigger = trig;
            if (!gate) s.rising = false;
            const target = if (!gate) @as(f32, 0) else if (s.rising) 1.01 else p[2] * 0.01;
            s.env += (target - s.env) * lib.coeff(if (!gate) p[3] else if (s.rising) p[0] else p[1], fs);
            if (s.env >= 1) {
                s.env = 1;
                s.rising = false;
            }
            if (!gate and s.env < 0.00001) {
                if (s.env > 0) y[2] = 1;
                s.env = 0;
            }
            y[0] = s.env;
            y[1] = 1 - s.env;
        },
        .fx_gain => y[0] = sat(x[0] * (1 + p[1] * 0.04)) * lib.gain(p, x),
        else => unreachable,
    }
    return y;
}
