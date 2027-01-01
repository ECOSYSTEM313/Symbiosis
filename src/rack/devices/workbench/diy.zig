//! Shared lane state for the DIY cabinets. Only one circuit uses a lane.
const lib = @import("primitives.zig");
const Env = @import("../../../instruments/poly/circuits.zig").Env;
const Self = @This();
osc: lib.Osc = .{},
random: lib.Random = .{},
filter: lib.Filter = .{},
env: Env = .{},
gate: bool = false,
trig: bool = false,
phase: f32 = 0,
second: f32 = 0,
held: f32 = 0,
pink: f32 = 0,
drift: f32 = 0,
z: [4]f32 = @splat(0),
pub fn tick(s: *Self, k: lib.Kind, p: lib.Params, x: lib.Frame, fs: f32, connected: [2]bool) lib.Frame {
    switch (k) {
        .dx_env, .st_env, .sc_env => {
            const gate = x[0] > 0.4;
            const trig = x[1] > 0.4;
            const prior = s.env.value;
            const v = s.env.tick(fs, gate, (gate and !s.gate) or (trig and !s.trig), p[0], p[1], 0.01 * p[2], p[3]);
            s.gate = gate;
            s.trig = trig;
            return .{ v, 1 - v, if (v == 0 and prior > 0) 1 else 0, 0, 0 };
        },
        else => return switch (@import("kinds.zig").family(k)) {
            .digitalis_x => @import("../digitalis_x/dsp.zig").tick(s, k, p, x, fs),
            .substation01 => @import("../substation01/dsp.zig").tick(s, k, p, x, fs),
            .scorpio900 => @import("../scorpio900/dsp.zig").tick(s, k, p, x, fs, connected),
            else => unreachable,
        },
    }
}
pub fn pitch(p: lib.Params, key: f32) f32 {
    return 261.62557 * @exp2(lib.clamp(key + p[0] / 12 + p[1] / 1200, -10, 8));
}
pub fn cutoff(p: lib.Params, x: lib.Frame, fs: f32) f32 {
    return lib.hz(p[0] * @exp2(lib.clamp(p[4] * 0.04 * x[1] + p[5] * 0.01 * x[2] + 2 * x[3], -10, 10)), fs);
}
pub fn velocity(x: lib.Frame) f32 {
    return (0.38 + 0.62 * lib.clamp(x[3], 0, 1)) * (1 + 0.35 * lib.clamp(x[2], 0, 1));
}
pub fn advance(phase: *f32, step: f32) bool {
    phase.* += step;
    if (phase.* < 1) return false;
    phase.* -= @floor(phase.*);
    return true;
}
pub fn resetEdge(s: *Self, v: f32) bool {
    const edge = v > 0.4 and !s.gate;
    s.gate = v > 0.4;
    return edge;
}
pub fn tri(t: f32) f32 {
    return 1 - 4 * @abs(t - 0.5);
}
pub fn noise(s: *Self, fs: f32) f32 {
    const white = s.random.next();
    var pink: f32 = 0;
    for (s.z[0..3], [_]f32{ 45, 460, 4600 }, [_]f32{ 3.2, 1, 0.36 }) |*z, f, w| {
        z.* += (white - z.*) * (1 - @exp(-6.2831853 * f / fs));
        pink += z.* * w;
    }
    s.pink = lib.sat(pink * 1.6);
    return white;
}
