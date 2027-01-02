//! Treble booster. Input loading, bias and available collector swing follow the
//! same operating point. The two channels share controls and no signal history.
const std = @import("std");
const d = @import("../../dsp.zig");
const Four = @import("four.zig");
const Pair = d.Pair;
const Self = @This();

pub const info = d.Info{
    .name = "Boost701",
    .what = "Treble booster",
    .words = "70s pedal germanium transistor pickup treble mid boost guitar temperature bias",
    .cv = "Boost",
    .mix = 100,
    .params = &.{
        d.choice("CORE", &.{ "Treble", "Mid", "Full" }, 0),
        d.knob("BOOST", 78),
        d.tenths("PICKUP K", 10, 250, 100),
        d.range("HFE", 40, 140, 80),
        d.range("TEMP C", 5, 50, 24),
        d.tenths("LEVEL DB", -300, 60, -20),
    },
};

os: Four = .{},
panel: Four.Slide(6) = .{},
input: Pair = @splat(0),
miller: Pair = @splat(0),
output: Pair = @splat(0),
lp: f32,
dc: f32,
cap: f32 = 0,
gain: f32 = 0,
upper: f32 = 0,
lower: f32 = 0,

fn coupling(resistance: f32, farads: f32, rate: f32) f32 {
    const g = @tan(@min(1.3, 0.5 / (resistance * farads * rate)));
    return g / (1 + g);
}

fn highpass(x: Pair, z: *Pair, k: f32) Pair {
    const delta = x - z.*;
    const v = delta * d.both(k);
    z.* += d.both(2) * v;
    return delta - v;
}

pub fn init(_: std.mem.Allocator, rate: f32) !Self {
    return .{ .lp = d.corner(9500, rate * 4), .dc = coupling(1e6, 10e-9, rate * 4) };
}

pub fn begin(s: *Self, p: d.Reader(info.params), c: *const d.Clock) void {
    const cap = [_]f32{ 5e-9, 10e-9, 22e-9 };
    const th = (470e3 * 68e3) / (470e3 + 68e3);
    const base = 9 * 68e3 / (470e3 + 68e3);
    const beta = p.get("HFE");
    const heat = p.get("TEMP C") - 25;
    const leak = 3e-6 * @exp2(heat * 0.1);
    const ic = std.math.clamp((base - (0.20 - 0.002 * heat) + leak * th) / (3900 + th / beta), 0.05e-3, 0.75e-3);
    const ve = ic * 3900;
    const vc = std.math.clamp(9 - ic * 10e3, ve + 0.3, 8.7);
    const re = 0.025852 / ic;
    const zin = (th * beta * re) / (th + beta * re);
    const total = zin + p.get("PICKUP K") * 1000;
    const gain = @min(45, 10000 / re) * 0.22 * zin / total;
    s.panel.set(.{ p.part("BOOST"), p.gain("LEVEL DB"), coupling(total, cap[p.pick("CORE")], c.rate * 4), gain, 9 - vc, @max(0.25, vc - ve - 0.15) }, c.rate);
}

// Headroom on each side of the idle collector sets the even harmonics.
// Restore the inverting stage's polarity at the output for parallel use.
fn step(s: *Self, x: Pair) Pair {
    const ac = highpass(x, &s.input, s.cap);
    const v = -ac * d.both(s.gain);
    const limit = @select(f32, v >= d.both(0), d.both(s.upper), d.both(s.lower));
    const y = -limit * d.tanh(v / limit);
    s.miller += d.both(s.lp) * (y - s.miller);
    return highpass(s.miller, &s.output, s.dc);
}

pub fn tick(s: *Self, x: Pair, _: Pair, cv: f32) Pair {
    const boost, const level, s.cap, s.gain, s.upper, s.lower = s.panel.next();
    const pot = std.math.pow(f32, std.math.clamp(boost + cv, 0, 1), 1.8);
    return s.os.run(x, s, step) * d.both(0.42 * pot * level);
}

pub fn dry(s: *const Self, _: Pair) Pair {
    return s.os.aligned;
}

pub fn behind(_: d.Reader(info.params), _: f32) u32 {
    return Four.delay;
}

test "Boost701 input capacitors move the low corner, and leakage moves the collector" {
    var energy: [3]f32 = @splat(0);
    for (&energy, 0..) |*sum, core| {
        var s = try init(std.testing.allocator, 48000);
        s.begin(.{ .v = &.{ @floatFromInt(core), 80, 100, 80, 24, 0 } }, &.{ .rate = 48000 });
        for (0..2400) |i| {
            const y = s.tick(.{ 0.01 * @sin(0.02618 * @as(f32, @floatFromInt(i))), 0 }, @splat(0), 0);
            try std.testing.expect(y[1] == 0);
            if (i >= 1200) sum.* += y[0] * y[0];
        }
        const before = s.upper;
        s.begin(.{ .v = &.{ @floatFromInt(core), 80, 100, 80, 45, 0 } }, &.{ .rate = 48000 });
        for (0..400) |_| _ = s.tick(@splat(0), @splat(0), 0);
        try std.testing.expect(s.upper > before + 0.25);
    }
    try std.testing.expect(energy[1] > 2 * energy[0] and energy[2] > 2 * energy[1]);
}
