const lib = @import("../workbench/primitives.zig");
const Self = @This();
const sat = lib.sat;
const clamp = lib.clamp;
osc: lib.Osc = .{},
random: lib.Random = .{},
a: Slope = .{},
b: Slope = .{},
smooth: f32 = 0,
held: f32 = 0,
clock: f32 = 0,
high: bool = false,
filter: lib.Filter = .{},
phases: [6]f32 = @splat(0),
last: f32 = 0,
pub const Slope = struct {
    value: f32 = 0,
    up: bool = false,
    previous: bool = false,
    pub fn tick(s: *Slope, gate: bool, target: f32, rise: f32, fall: f32, mode: f32, bend: f32, fs: f32) [2]f32 {
        if (mode == 1 and s.value == 0) s.up = true;
        if (mode == 3 and gate and !s.previous) s.up = true;
        s.previous = gate;
        const dest = if (mode == 2) target else if (mode == 0) @as(f32, @floatFromInt(@intFromBool(gate))) else if (s.up) @as(f32, 1) else 0;
        const d = dest - s.value;
        const step = 1000 / (fs * if (d > 0) rise else fall) * @exp2(bend * 0.02 * (clamp(@abs(d), 0, 1) - 0.5));
        s.value += clamp(d, -step, step);
        var end: f32 = 0;
        if (@abs(d) <= step) {
            s.value = dest;
            if (dest == 1) s.up = false;
            if (d < 0 and dest == 0) {
                end = 1;
                if (mode == 1) s.up = true;
            }
        }
        return .{ s.value, end };
    }
};
pub fn tick(s: *Self, k: lib.Kind, p: lib.Params, x: lib.Frame, fs: f32, connected: [2]bool) lib.Frame {
    var y: lib.Frame = @splat(0);
    switch (k) {
        .ve_core => {
            const base = 261.62557 * @exp2(clamp(x[0] + p[0] / 12 + p[1] / 1200, -10, 8));
            const t = clamp(p[3] * 0.01 + x[2], 0, 1);
            const w = lib.wave(&s.osc, lib.hz(base * (1 + x[1] * p[2] * 0.01), fs) / fs, 0.5 - 0.42 * t, false);
            y = .{ w[4] + (w[1] - w[4]) * t, w[4], w[3], w[2], w[1] };
        },
        .ve_slope => {
            const speed = @exp2(clamp(-x[4], -5, 5));
            const a = s.a.tick(x[0] > 0.5, x[1], p[0] * speed, p[1] * speed, p[2], p[3], fs);
            const b = s.b.tick(x[3] > 0.5, x[2], p[4] * speed, p[5] * speed, p[6], p[7], fs);
            y = .{ a[0], b[0], a[1], b[1], 0 };
        },
        .ve_step => {
            y[3] = s.random.next();
            s.clock += p[1] * 0.1 / fs;
            const edge = if (connected[1]) x[1] > 0.5 and !s.high else s.clock >= 1;
            s.clock -= @floor(s.clock);
            s.high = x[1] > 0.5;
            if (edge and x[2] < 0.5) {
                const voltage = if (connected[0]) x[0] else y[3];
                s.held = (if (p[2] == 0) voltage else @round(voltage * p[2]) / p[2]) * p[3] * 0.01;
            }
            s.smooth += (s.held - s.smooth) * lib.coeff(p[0], fs);
            y[0] = s.smooth;
            y[1] = s.held;
            y[2] = s.held - s.smooth;
        },
        .ve_math => {
            y[0] = (p[0] * x[0] + p[1] * x[1] + p[4]) * 0.01;
            y[1] = (p[2] * x[2] + p[3] * x[3] + p[5]) * 0.01;
            y[2] = y[0] + y[1];
            y[3] = y[0] - y[1];
        },
        .ve_fold => {
            const bias = clamp(p[1] * 0.01 + x[3], -1, 1) * 0.42;
            const drive = clamp(p[0] * 0.01 + x[2], 0, 2);
            y[3] = x[0] * x[1];
            var u = x[0] + (y[3] - x[0]) * p[3] * 0.01;
            for (0..3) |i| {
                // Alternating bias across three current-limited folding stages.
                const offset = if (i == 1) -bias else bias;
                const z = u * (1 + drive * 1.85) + offset;
                u = sat(1.55 * (1 - @abs(@mod(z + 1, 4) - 2) - offset));
                if (i < 2) y[i + 1] = u;
                if (p[2] == @as(f32, @floatFromInt(i))) y[0] = u;
            }
        },
        .ve_q => {
            const ping = x[3] > 0.4;
            const input = x[0] + @as(f32, if (ping and !s.high) 2 else 0);
            s.high = ping;
            y = s.filter.tick(input, p[0] * @exp2(clamp(x[1] * p[3] * 0.04, -9, 9)), p[1] * 0.01 + x[2], fs);
            y[0] = sat(y[1 + @as(usize, @intFromFloat(p[2]))]);
        },
        .ve_phase => {
            var u = sat(x[0] + s.last * p[2] * 0.01);
            const f = p[0] * @exp2(clamp(x[1] * p[1] * 0.04, -8, 8));
            for (&s.phases, [_]f32{ 0.35, 0.61, 0.92, 1.35, 1.9, 2.4 }) |*z, r| {
                const g = @tan(3.14159265 * lib.hz(f * r, fs) / fs);
                const a = (g - 1) / (g + 1);
                const next = a * u + z.*;
                z.* = u - a * next;
                u = next;
            }
            s.last = u;
            y[1] = u;
            y[0] = x[0] + (u - x[0]) * p[3] * 0.01;
        },
        .ve_gain => {
            const f = lib.hz(150 + (p[1] * 180 + 3000) * clamp(x[1] + p[0] * 0.01, 0, 1), fs);
            s.last += (x[0] - s.last) * (1 - @exp(-6.2831853 * f / fs));
            y[0] = sat(2.4 * s.last) * lib.gain(p, x);
        },
        else => unreachable,
    }
    return y;
}
