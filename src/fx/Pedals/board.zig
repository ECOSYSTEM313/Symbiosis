//! A pair of independent rack nodes. The sends and returns are ordinary audio
//! jacks so cable edits, latency compensation and project recall see both paths.
const std = @import("std");
const Module = @import("../../rack/module.zig");
const Pair = @import("../../rack/signal.zig").Pair;
const Self = @This();

low: Pair = @splat(0),
mix: Module.Glide = .{},
a: Module.Glide = .{},
b: Module.Glide = .{},
on: Module.Glide = .{},
invert: Module.Glide = .{},

fn both(x: f32) Pair {
    return @splat(x);
}
fn mono(x: Pair) f32 {
    return (x[0] + x[1]) * 0.5;
}
fn split(mode: i32, x: Pair, low: Pair) [2]Pair {
    return switch (mode) {
        1 => .{ both(mono(x)), both(mono(x)) },
        2 => .{ both(x[0]), both(x[1]) },
        3 => .{ low, x - low },
        4 => .{ both(mono(x)), both(0.5 * (x[0] - x[1])) },
        else => .{ x, x },
    };
}
fn join(mode: i32, a: Pair, b: Pair, mix: f32) Pair {
    // Unity reconstruction at 50 percent for all matched split modes.
    const l = a * both(1 - mix);
    const r = b * both(mix);
    return switch (mode) {
        1 => .{ 2 * mono(l), 2 * mono(r) },
        2 => (l + r) * both(2),
        3 => .{ 2 * (mono(l) + mono(r)), 2 * (mono(l) - mono(r)) },
        4 => both(mono(l + r)),
        else => l + r,
    };
}

pub fn process(self: *Self, m: *Module, in: *const Module.Inputs, from: usize, to: usize) void {
    const active: f32 = if (m.off.load(.monotonic)) 0 else 1;
    const mode = m.nearest(0);
    if (m.kind == .board_split) {
        const k = 1 - @exp(-std.math.tau * m.heard(2) / m.rate);
        const send_a = m.heard(3) * 0.01;
        const send_b = m.heard(4) * 0.01;
        const depth = m.heard(5) * 0.01;
        for (from..to) |i| {
            const x = Module.finite(in.sum(0, i));
            self.low += both(k) * (x - self.low);
            const taps = split(mode, x, self.low);
            const on = self.on.next(active, m.rate);
            const amount = both(self.mix.next(depth, m.rate) * on);
            const l = self.a.next(send_a, m.rate);
            const r = self.b.next(send_b, m.rate);
            m.out[0].audio.data[0][i] = (x + (taps[0] - x) * amount) * both(1 + on * (l - 1));
            m.out[1].audio.data[0][i] = (x + (taps[1] - x) * amount) * both(1 + on * (r - 1));
        }
    } else {
        const inv: f32 = if (m.nearest(1) == 0) 0 else 1;
        const width = m.heard(2) * 0.01;
        const level = @exp2(m.heard(3) / 6.0206);
        const share = m.heard(4) * 0.01;
        for (from..to) |i| {
            const a = Module.finite(in.sum(0, i));
            const b = Module.finite(in.sum(1, i)) * both(1 - 2 * self.invert.next(inv, m.rate));
            const y = join(mode, a, b, self.mix.next(share, m.rate));
            const center = both(mono(y));
            const wide = center + (y - center) * both(self.a.next(width, m.rate));
            const result = wide * both(self.b.next(level, m.rate));
            m.out[0].audio.data[0][i] = Module.finite(a + (result - a) * both(self.on.next(active, m.rate)));
        }
    }
}

test "pedalboard split and decode reconstruct a stereo source at center" {
    const input = Pair{ 0.7, -0.3 };
    for ([_]i32{ 0, 2, 3, 4 }, [_]i32{ 0, 1, 2, 3 }) |send, receive| {
        const branches = split(send, input, .{ 0.26, -0.47 });
        const out = join(receive, branches[0], branches[1], 0.5);
        inline for (0..2) |i| try std.testing.expectApproxEqAbs(input[i], out[i], 0.00001);
    }
    const dry = split(1, .{ 1, -1 }, @splat(0));
    try std.testing.expectEqual(both(0), dry[0]);
    try std.testing.expectEqual(both(0), dry[1]);
    try std.testing.expectEqual(input, join(0, input, @splat(0), 0));
    try std.testing.expectEqual(input, join(0, @splat(0), input, 1));
}
