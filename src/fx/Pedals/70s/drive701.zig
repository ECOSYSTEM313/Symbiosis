//! Slew-limited amplifier, antiparallel diode shunt and a reverse tone control.
const std = @import("std");
const d = @import("../../dsp.zig");
const Four = @import("four.zig");
const Pair = d.Pair;
const Self = @This();
pub const info = d.Info{
    .name = "Drive701",
    .what = "Slew distortion",
    .words = "70s pedal distortion hard clip silicon LED diode feedback op amp guitar reverse filter",
    .cv = "Drive",
    .mix = 100,
    .params = &.{
        d.choice("CORE", &.{ "Silicon", "LED", "Asym" }, 0),
        d.knob("DRIVE", 54),
        d.knob("FILTER", 35),
        .{ .name = "SLEW", .min = 5, .max = 300, .initial = 30, .digits = 2, .log = true },
        d.knob("BASS", 50),
        d.tenths("LEVEL DB", -300, 60, -55),
    },
};

/// Solve v + k (exp(v/p) - exp(-v/n)) = source after dividing KCL by the
/// parallel linear conductance. Also used for the feedback pair in Fuzz703.
/// Reflect negative targets to solve on a single monotone half-axis. The linear
/// and forward diode terms each give an upper bound. Use it on large reversals.
pub fn junction(source: f64, previous: f64, k: f64, p: f64, n: f64) f64 {
    if (source == 0) return 0;
    const magnitude = @abs(source);
    const plus = if (source > 0) p else n;
    const minus = if (source > 0) n else p;
    const sign: f64 = if (source > 0) 1 else -1;
    const ceiling = @min(magnitude, plus * @log(2 + magnitude / k));
    const warm = sign * previous;
    var v = if (warm >= 0 and @abs(warm - ceiling) < 0.15) @min(warm, ceiling) else ceiling;
    // Eight bounded passes cover the knee, with early exit on convergence.
    for (0..8) |_| {
        const ep = @exp(@min(35, v / plus));
        const en = @exp(@max(-35, -v / minus));
        const residual = v + k * (ep - en) - magnitude;
        const slope = 1 + k * (ep / plus + en / minus);
        const delta = residual / slope;
        if (@abs(delta) < 1e-11) break;
        v = std.math.clamp(v - std.math.clamp(delta, -0.2, 0.2), 0, ceiling);
    }
    return sign * v;
}

os: Four = .{},
panel: Four.Slide(8) = .{},
input: Pair = @splat(0),
bass: Pair = @splat(0),
mid: Pair = @splat(0),
amp: Pair = @splat(0),
diode: [2]f64 = @splat(0),
tone: Pair = @splat(0),
output: Pair = @splat(0),
coupling: f32,
low: f32,
high: f32,
dc: f32,
slope: f32 = 0,
filter: f32 = 0,
bottom: f32 = 0,
edge: f32 = 0,
k: f32 = 0,
positive: f32 = 0,
negative: f32 = 0,

pub fn init(_: std.mem.Allocator, rate: f32) !Self {
    return .{
        .coupling = d.corner(1.0 / (std.math.tau * 22e-9 * 1e6), rate * 4),
        .low = d.corner(1.0 / (std.math.tau * 560 * 4.7e-6), rate * 4),
        .high = d.corner(1.0 / (std.math.tau * 47 * 2.2e-6), rate * 4),
        .dc = d.corner(18, rate * 4),
    };
}

pub fn begin(s: *Self, p: d.Reader(info.params), c: *const d.Clock) void {
    const mode = p.pick("CORE");
    const r = 1500 + 100e3 * std.math.pow(f32, p.part("FILTER"), 1.6);
    const fc = 1 / (std.math.tau * r * 3.3e-9);
    const n: f32 = if (mode == 1) 3.60 else 1.752;
    s.panel.set(.{
        p.part("DRIVE"),                    p.gain("LEVEL DB"), d.corner(@min(fc, c.rate * 0.44), c.rate * 4),
        p.get("SLEW") * 1e6 / (4 * c.rate), p.part("BASS"),
        if (mode == 1) 1e-9 else 2.52e-6, // series 1k times saturation current
        0.025852 * n,
        0.025852 * if (mode == 2) @as(f32, 3.10) else n,
    }, c.rate);
}

fn step(s: *Self, x: Pair) Pair {
    s.input += d.both(s.coupling) * (x - s.input);
    const ac = x - s.input;
    // Both RC legs see the same input. Frequencies above each pole receive
    // that leg's extra gain in addition to the non-inverting unity path.
    s.bass += d.both(s.low) * (ac - s.bass);
    s.mid += d.both(s.high) * (ac - s.mid);
    const drive = ac + d.both(s.bottom) * (ac - s.bass) + d.both(s.edge) * (ac - s.mid);
    const target = d.both(4) * d.tanh(drive * d.both(0.25));
    s.amp += d.limit(target - s.amp, s.slope);
    var node: Pair = undefined;
    inline for (&s.diode, 0..) |*v, i| {
        v.* = junction(s.amp[i], v.*, s.k, s.positive, s.negative);
        node[i] = @floatCast(v.*);
    }
    s.tone += (node - s.tone) * d.both(s.filter);
    const out = d.tanh(s.tone * d.both(1.15));
    s.output += d.both(s.dc) * (out - s.output);
    return out - s.output;
}

pub fn tick(s: *Self, x: Pair, _: Pair, cv: f32) Pair {
    const amount, const gain, s.filter, s.slope, const bass, s.k, s.positive, s.negative = s.panel.next();
    const drive = std.math.clamp(amount + cv, 0, 1);
    s.bottom = (0.5 + std.math.pow(f32, drive, 2.2) * 35) * (0.15 + bass * 1.7);
    s.edge = 0.5 + std.math.pow(f32, drive, 2.4) * 145;
    return s.os.run(x, s, step) * d.both(gain);
}

pub fn dry(s: *const Self, _: Pair) Pair {
    return s.os.aligned;
}

pub fn behind(_: d.Reader(info.params), _: f32) u32 {
    return Four.delay;
}

test "Drive701 diode KCL converges across sign changes, high knees and asymmetry" {
    for ([_][3]f64{ .{ 2.52e-6, 1.752, 1.752 }, .{ 2.52e-6, 1.752, 3.10 }, .{ 1e-9, 3.6, 3.6 } }) |model| {
        const k = model[0];
        const p = model[1] * 0.025852;
        const n = model[2] * 0.025852;
        var v: f64 = 0;
        for (0..161) |i| {
            const x = @as(f64, @floatFromInt(i)) * (if (i % 2 == 0) @as(f64, 0.025) else -0.025);
            v = junction(x, v, k, p, n);
            try std.testing.expectApproxEqAbs(x, v + k * (@exp(v / p) - @exp(-v / n)), 1e-8);
        }
    }
}

test "Drive701 slew ceiling applies before clipping and the filter darkens clockwise" {
    var energy: [2]f32 = @splat(0);
    for (&energy, 0..) |*sum, i| {
        var s = try init(std.testing.allocator, 48000);
        s.begin(.{ .v = &.{ 0, 100, if (i == 0) 0 else 100, 5, 50, 0 } }, &.{ .rate = 48000 });
        _ = s.tick(@splat(0), @splat(0), 0);
        _ = s.step(.{ 1, 0 });
        try std.testing.expectApproxEqAbs(@as(f32, 50000.0 / 192000.0), s.amp[0], 1e-6);
        for (0..2048) |j| {
            const y = s.tick(.{ 0.2 * @sin(0.65 * @as(f32, @floatFromInt(j))), 0 }, @splat(0), 0);
            try std.testing.expect(y[1] == 0);
            if (j >= 512) sum.* += y[0] * y[0];
        }
    }
    try std.testing.expect(energy[0] > 20 * energy[1] and energy[1] > 0);
}
