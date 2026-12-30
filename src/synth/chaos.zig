//! Tumbleweed: oscillators from equations that can lose their own way, held at the
//! pitch of the key.
//!
//! "Ribbon" is the system of Rössler. It goes round once for every cycle of the note,
//! and with more CHAOS it takes two rounds to come back, then four, then never. LOCK
//! pushes it with a sine at the pitch, so that it keeps to it. "Spring" is the driven
//! oscillator of Duffing, a spring with two places to rest in. It is pushed at the pitch
//! and can therefore only answer in step with it, or in no order at all.
const std = @import("std");
const m = @import("math.zig");
const Pair = m.Pair;
const Chaos = @This();

pub const Body = enum { ribbon, spring };
pub const Params = struct {
    body: Body = .ribbon,
    chaos: f32 = 0.05,
    lock: f32 = 0.15,
    /// How much of the sudden third value of the ribbon is heard, or of the speed of
    /// the spring. Both are brighter.
    edge: f32 = 0.2,
    spread: f32 = 0.5,
};
/// A round of the ribbon takes about this much of its own time.
const round = 5.9;
/// The spring is driven this fast in its own time.
const drive = 1.2;

x: f32 = 1,
y: f32 = 0,
z: f32 = 0,
turn: f32 = 0,
rest: Pair = @splat(0),

pub fn start(v: *Chaos, p: *const Params) void {
    // Every note leaves from the same place, so that it begins the same way.
    v.* = .{ .x = if (p.body == .ribbon) 1 else 1.0 };
}

fn slope(p: *const Params, s: [3]f32, force: f32, c: f32) [3]f32 {
    return switch (p.body) {
        .ribbon => .{ -s[1] - s[2] + force, s[0] + 0.2 * s[1], 0.2 + s[2] * (s[0] - c) },
        .spring => .{ s[1], s[0] - s[0] * s[0] * s[0] - (0.22 + 0.25 * p.lock) * s[1] + force, 0 },
    };
}

/// `mod` adds to CHAOS.
pub fn tick(v: *Chaos, p: *const Params, hz: f32, mod: f32, rate: f32) Pair {
    const wild = m.clamp(p.chaos + (if (std.math.isFinite(mod)) mod else 0), 0, 1);
    const cycle = m.clamp(hz, 1, rate * 0.12) / rate;
    const c = 2.6 + 6.4 * wild;
    // Time of its own in one frame.
    const step: f32 = switch (p.body) {
        .ribbon => cycle * round,
        .spring => cycle * m.tau / drive,
    };
    const many: u32 = @intFromFloat(m.clamp(@ceil(step / 0.04), 1, 24));
    const h = step / m.fl(many);
    for (0..many) |_| {
        v.turn = m.wrap(v.turn + cycle / m.fl(many));
        const push = @sin(m.tau * v.turn);
        const force = switch (p.body) {
            .ribbon => push * p.lock * 0.9,
            .spring => push * (0.18 + 0.47 * wild),
        };
        const s = [3]f32{ v.x, v.y, v.z };
        const a = slope(p, s, force, c);
        const b = slope(p, .{ s[0] + h * a[0], s[1] + h * a[1], s[2] + h * a[2] }, force, c);
        v.x += 0.5 * h * (a[0] + b[0]);
        v.y += 0.5 * h * (a[1] + b[1]);
        v.z += 0.5 * h * (a[2] + b[2]);
    }
    // A step that was too long must not stay.
    if (!(@abs(v.x) < 60 and @abs(v.y) < 60 and @abs(v.z) < 200)) v.start(p);
    const raw: [2]f32 = switch (p.body) {
        .ribbon => blk: {
            const size = 1 / (2.5 + 1.5 * c);
            const spike = v.z * size * 1.2;
            break :blk .{ m.lerp(v.x * size * 1.3, spike, p.edge), m.lerp(v.y * size * 1.4, spike, p.edge) };
        },
        .spring => blk: {
            const size = 1 / (0.9 + 0.6 * wild);
            break :blk .{ m.lerp(v.x, v.y * 1.2, p.edge) * size, m.lerp(v.y * 0.9, v.x, p.edge) * size };
        },
    };
    const out = Pair{ raw[0], m.lerp(raw[0], raw[1], m.clamp(p.spread, 0, 1)) };
    v.rest += (out - v.rest) * m.both(m.tau * 12 / rate);
    const y = (out - v.rest) * m.both(0.8);
    // Soft at the ends, as it can leap.
    return .{ std.math.tanh(y[0]), std.math.tanh(y[1]) };
}
