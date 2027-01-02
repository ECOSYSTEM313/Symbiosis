//! Two polyphase stereo half-band stages in each direction.
//! The second runs on the stream produced by the first, including across blocks.
const std = @import("std");
const d = @import("../../dsp.zig");
const Pair = d.Pair;
const Four = @This();

pub const delay = (3 * d.Twice.delay + 1) / 2;
outer: d.Twice = .{},
inner: d.Twice = .{},
last: Pair = @splat(0),
past: [delay]Pair = @splat(@splat(0)),
pos: usize = 0,
aligned: Pair = @splat(0),

pub fn run(s: *Four, x: Pair, ctx: anytype, comptime step: fn (@TypeOf(ctx), Pair) Pair) Pair {
    s.aligned = s.past[s.pos];
    s.past[s.pos] = x;
    s.pos = (s.pos + 1) % delay;
    const up = s.outer.rise(x);
    const a = s.inner.run(up[0], ctx, step);
    const b = s.inner.run(up[1], ctx, step);
    // Round trip = 15 + 7.5 frames. Hold a 2x sample to align straight through
    // and processed audio at 23 whole host frames, including the CV-free case.
    const y = s.outer.fall(.{ s.last, a });
    s.last = b;
    return y;
}

/// Slew the controls and crossfade the circuit selections without resetting state.
/// Snap the first setting so a freshly recalled patch starts at its saved values.
pub fn Slide(comptime n: usize) type {
    return struct {
        target: [n]f32 = @splat(0),
        value: [n]f32 = @splat(0),
        k: f32 = 0,

        pub fn set(s: *@This(), controls: [n]f32, rate: f32) void {
            if (s.k == 0) s.value = controls;
            s.target = controls;
            s.k = d.reach(1.6, rate);
        }

        pub fn next(s: *@This()) [n]f32 {
            for (&s.value, s.target) |*v, target| v.* += s.k * (target - v.*);
            return s.value;
        }
    };
}

test "pedals fourfold filter has unity DC gain and matches the dry impulse to one frame" {
    const pass = struct {
        fn f(_: void, x: Pair) Pair {
            return x;
        }
    }.f;
    var s = Four{};
    var peak: f32 = 0;
    var at: usize = 0;
    var sum: f32 = 0;
    for (0..96) |i| {
        const x: Pair = if (i == 0) .{ 1, 0 } else @splat(0);
        const y = s.run(x, {}, pass);
        if (y[0] > peak) {
            peak = y[0];
            at = i;
        }
        sum += y[0];
        try std.testing.expectEqual(@as(f32, if (i == delay) 1 else 0), s.aligned[0]);
        try std.testing.expectEqual(@as(f32, 0), y[1]);
    }
    try std.testing.expectEqual(@as(usize, 23), at);
    try std.testing.expectApproxEqAbs(@as(f32, 1), sum, 0.00001);
}

test "pedals fourfold filter rejects the folded third harmonic of a cubic" {
    const cube = struct {
        fn f(_: void, x: Pair) Pair {
            return x * x * x;
        }
    }.f;
    // At 48 kHz, a 15 kHz input gives 45 kHz. A host-rate cubic would put
    // a 0.25-amplitude spur at 3 kHz. Analyze 128 complete periods.
    var s = Four{};
    var real: f64 = 0;
    var imag: f64 = 0;
    var power: f64 = 0;
    for (0..2176) |i| {
        const phase = std.math.tau * @as(f64, @floatFromInt(i % 16)) / 16;
        const y: f64 = s.run(d.both(@floatCast(@sin(phase * 5))), {}, cube)[0];
        if (i < 128) continue;
        power += y * y;
        real += y * @cos(phase);
        imag += y * @sin(phase);
    }
    try std.testing.expect(power / 2048 > 0.24);
    try std.testing.expect(@sqrt(real * real + imag * imag) / 1024 < 0.0005);
}
