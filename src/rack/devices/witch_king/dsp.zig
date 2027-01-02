//! Three independent voice cards. The Voices allocator handles last-key
//! priority, bend, legato and time-based pitch slew upstream of Source.
const std = @import("std");
const analog = @import("analog");
const parts = analog.parts;
const lib = @import("../workbench/primitives.zig");
const Filter = @import("filters.zig").Filter;
pub const Bank = [2]Filter;
const clamp = lib.clamp;
const Self = @This();

osc: lib.Osc = .{},
chip: analog.Cem3340 = .{},
coupling: analog.circuits.Coupling = .{},
blend: f32 = 0,
adsr: analog.circuits.Envelope = .{},
sweep: f32 = 0,
hit: bool = false,
charge: f64 = 0,
boost: f32 = 0,
filters: ?*Bank = null,
active: usize = 0,
previous: usize = 0,
fade: f32 = 1,
started: bool = false,

pub fn tick(s: *Self, k: lib.Kind, p: lib.Params, x: lib.Frame, fs: f32, connected: [2]bool) lib.Frame {
    switch (k) {
        .dl_source => {
            const step = lib.hz(261.62557 * @exp2(clamp(x[0] + p[1] / 12, -12, 7)), fs) / fs;
            const w = clamp(p[2] * 0.01 + x[1] * p[3] * 0.005, 0.08, 0.92);
            // Both cores track pitch during a change. The sub follows the RC resets.
            const rc = s.osc.tick(step, w, true);
            const c = s.chip.tick(step, w);
            const tilted: f32 = @floatCast(s.coupling.tick(rc.pulse, 1 - parts.retention(parts.pulse_ohm, parts.pulse_nf, fs)));
            if (!s.started) s.blend = p[0];
            s.started = true;
            s.blend += (p[0] - s.blend) * lib.coeff(6, fs);
            const saw = rc.saw + s.blend * (@as(f32, @floatCast(c.saw * 0.2 - 1)) - rc.saw);
            const pulse = tilted + s.blend * (@as(f32, @floatCast(2 * (c.pulse - w))) - tilted);
            const tri: f32 = @floatCast(s.chip.voltage * 0.4 - 1);
            const mix = (saw * p[4] + pulse * p[5] + tri * p[6] + rc.sub * p[7]) * 0.007;
            return .{ mix, saw, pulse, rc.sub, tri };
        },
        .dl_env => {
            const gate = x[0] > 0.45;
            const rising = gate and !s.adsr.open;
            const vel = if (connected[1]) clamp(x[1], 0, 1) else 1;
            const hit = x[3] > 0.45;
            const impulse = if ((hit and !s.hit) or (rising and vel * 127 + 0.001 >= p[1])) p[2] * 0.01 else 0;
            s.hit = hit;
            if (rising) s.sweep = 1;
            s.adsr.gate(gate);
            const env: f32 = @floatCast(s.adsr.tick(&.{
                .attack = @exp(-1.60944 / (@as(f64, p[4]) * 0.001 * fs)),
                .aim = 1.25,
                .decay = @exp(-4600 / (@as(f64, p[5]) * fs)),
                .sustain = p[6] * 0.01,
                .release = @exp(-4600 / (@as(f64, p[7]) * fs)),
            }));
            s.sweep *= @exp(-2200 / (p[5] * fs));
            const touch = clamp(x[2], 0, 1) * p[3] * 0.01;
            const mod = s.sweep + (env - s.sweep) * p[0];
            return .{ mod + touch * 0.6, env * (0.6 + vel * 0.4) * (1 + touch * 0.34), impulse, env, 0 };
        },
        .dl_filter => {
            const filters = s.filters.?;
            const mode: usize = @intFromFloat(@round(clamp(p[0], 0, 3)));
            const res = p[2] * 0.01;
            const drive = p[4] * 0.01;
            // Edge-triggered charge injection, also usable from a clock or Accent jack.
            const hit = x[3] > 0;
            if (hit and !s.hit) {
                const dose = clamp(x[3], 0, 1);
                s.charge += dose * (1.45 - s.charge) * 0.72;
                s.boost = dose;
            }
            s.hit = hit;
            s.charge *= parts.retention(90000 + 160000 * res, p[6], fs);
            s.boost *= @exp(-1 / (0.110 * fs));
            const q: f32 = @floatCast(s.charge);
            const hz = p[1] * @exp2(clamp(x[1] * p[3] * 0.1 + q * 2.6 + x[4] * 3, -10, 10));
            const r = clamp(res + q * 0.19, 0, 1);
            if (!s.started) s.active = mode;
            s.started = true;
            // Finish each 5 ms blend before accepting another transition.
            if (mode != s.active and s.fade >= 1) {
                s.previous = s.active;
                s.active = mode;
                filters[1] = filters[0];
                filters[0] = .{};
                s.fade = 0;
            }
            filters[0].setCaps(p[5], parts.diode_caps_nf[1]);
            var v = filters[0].tick(s.active, x[0], hz, r, drive, fs);
            if (s.fade < 1) {
                const old = filters[1].tick(s.previous, x[0], hz, r, drive, fs);
                v = old + (v - old) * s.fade;
                s.fade = @min(1, s.fade + 200 / fs);
            }
            return .{ 0.68 * lib.sat(v * clamp(x[2], 0, 2) * p[7] * 0.009 * (1 + 0.55 * s.boost)), v, q, 0, 0 };
        },
        else => unreachable,
    }
}

test "Witch King legato keeps the sweep falling and Hit adds charge once per edge" {
    var env: Self = .{};
    var bank: Bank = .{ .{}, .{} };
    var forge: Self = .{ .filters = &bank };
    const e = lib.Params{ 0, 100, 80, 54, 3, 260, 86, 76 };
    const p = lib.Params{ 0, 180, 72, 35, 42, 18, 1000, 72 };
    const live = [2]bool{ true, true };
    const low = env.tick(.dl_env, e, .{ 1, 0.4, 0, 0, 0 }, 48000, live);
    try std.testing.expectEqual(0, low[2]);
    const legato = env.tick(.dl_env, e, .{ 1, 1, 0, 0, 0 }, 48000, live);
    try std.testing.expect(legato[0] < low[0] and legato[2] == 0);
    const edge = env.tick(.dl_env, e, .{ 1, 1, 0, 1, 0 }, 48000, live);
    try std.testing.expect(edge[2] > 0);
    const held = env.tick(.dl_env, e, .{ 1, 1, 0, 1, 0 }, 48000, live);
    try std.testing.expectEqual(0, held[2]);
    const x = lib.Frame{ 0, 0, 1, edge[2], 0 };
    const a = forge.tick(.dl_filter, p, x, 48000, live)[2];
    const b = forge.tick(.dl_filter, p, x, 48000, live)[2];
    try std.testing.expect(b < a);
    _ = forge.tick(.dl_filter, p, @splat(0), 48000, live);
    const c = forge.tick(.dl_filter, p, x, 48000, live)[2];
    try std.testing.expect(c > a);
    for (0..4800) |_| _ = forge.tick(.dl_filter, p, @splat(0), 48000, live);
    try std.testing.expectApproxEqAbs(@as(f64, c) * @exp(-0.1 / 0.2052), forge.charge, 1e-6);
}

test "Witch King filter changes use the outgoing sample then settle on the selected core" {
    var bank: Bank = .{ .{}, .{} };
    var s: Self = .{ .filters = &bank };
    var p = lib.Params{ 0, 240, 86, 37, 43, 18, 1000, 72 };
    const x = lib.Frame{ 0.5, 0.2, 1, 0, 0 };
    const on = [2]bool{ true, true };
    for (0..360) |_| _ = s.tick(.dl_filter, p, x, 48000, on);
    var reference = s;
    var other = bank;
    reference.filters = &other;
    const old = reference.tick(.dl_filter, p, x, 48000, on);
    p[0] = 3;
    try std.testing.expectEqual(old, s.tick(.dl_filter, p, x, 48000, on));
    for (0..250) |_| _ = s.tick(.dl_filter, p, x, 48000, on);
    try std.testing.expect(s.active == 3 and s.fade == 1);
}
