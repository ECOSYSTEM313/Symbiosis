//! AC-coupled fuzz with a common battery. Each side has its own signal path.
//! The Pair setting follows the original biased preamp and unequal collector rails.
const std = @import("std");
const d = @import("../../dsp.zig");
const Four = @import("four.zig");
const Self = @This();
const Pair = d.Pair;
pub const info = d.Info{
    .name = "Fuzz701",
    .what = "Battery fuzz",
    .words = "70s pedal guitar bass fuzz transistor diode asymmetric dirt bias battery sag clipping drive",
    .cv = "Fuzz",
    .mix = 100,
    .params = &.{
        d.choice("CORE", &.{ "Pair", "Triple", "Diodes" }, 0),
        d.knob("FUZZ", 38),
        d.range("BIAS", -100, 100, 35),
        d.knob("TONE", 50),
        d.knob("SAG", 38),
        d.tenths("LEVEL DB", -300, 60, -60),
    },
};

os: Four = .{},
panel: Four.Slide(7) = .{},
input: Pair = @splat(0),
coupling: Pair = @splat(0),
treble: Pair = @splat(0),
dc: Pair = @splat(0),
charge: f32 = 0,
highpass: f32,
interstage: f32,
discharge: f32,
recover: f32,
blocker: f32,
gain: f32 = 1,
push: f32 = 3,
offset: Pair = @splat(0),
rest: Pair = @splat(0),
lowpass: f32 = 0,
sag: f32 = 0,
triple: f32 = 0,
diodes: f32 = 0,

pub fn init(_: std.mem.Allocator, rate: f32) !Self {
    const hz = 4 * rate;
    return .{
        .highpass = d.corner(150, hz),
        .interstage = d.corner(310, hz),
        .discharge = d.reach(9, hz),
        .recover = d.reach(190, hz),
        // 0.995 per frame at 48 kHz in the original circuit sketch.
        .blocker = 1 - @exp(@log(@as(f32, 0.995)) * 48000 / hz),
    };
}

pub fn begin(s: *Self, p: d.Reader(info.params), c: *const d.Clock) void {
    const core = p.pick("CORE");
    const tone = 4500 * @exp2(4 * (p.part("TONE") - 0.5));
    s.panel.set(.{
        p.part("FUZZ"),          p.part("BIAS"),     d.corner(@min(tone, 0.45 * c.rate), 4 * c.rate),
        p.part("SAG"),           p.gain("LEVEL DB"), if (core == 1) 1 else 0,
        if (core == 2) 1 else 0,
    }, c.rate);
}

fn step(s: *Self, x: Pair) Pair {
    s.input += (x - s.input) * d.both(s.highpass);
    const supply = 1 - 0.66 * s.sag * s.charge;
    const stage = d.tanh((x - s.input) * d.both(s.gain * supply) + s.offset) - s.rest;
    const collector = stage * d.both(s.push);
    const rail = d.both(supply);
    const pair = @min(rail, @max(rail * d.both(-0.7), collector));

    // Triple adds a coupling capacitor and a third, oppositely biased stage.
    // Keep the capacitor charged even while another output is selected.
    s.coupling += (pair - s.coupling) * d.both(s.interstage);
    const hot = (pair - s.coupling) * d.both(2.3);
    const triple = @min(rail * d.both(0.78), @max(-rail, hot));
    // Anti-parallel feedback diodes produce a rounded, symmetric knee.
    const diode = rail * collector / (rail + @abs(collector));
    const wet = pair + d.both(s.triple) * (triple - pair) + d.both(s.diodes) * (diode - pair);

    // Shared supply load can pull both rails down. The battery never sums audio.
    const demand = @min(1, d.loudest(collector) * 0.82);
    s.charge += (demand - s.charge) * (if (demand > s.charge) s.discharge else s.recover);
    s.treble += (wet - s.treble) * d.both(s.lowpass);
    const y = s.treble - s.dc;
    s.dc += y * d.both(s.blocker);
    return y;
}

pub fn tick(s: *Self, x: Pair, _: Pair, cv: f32) Pair {
    const amount, const bias, s.lowpass, s.sag, const level, s.triple, s.diodes = s.panel.next();
    const fuzz = std.math.clamp(amount + cv, 0, 1);
    s.gain = 1 + 40 * fuzz;
    s.push = 3 + 6 * fuzz;
    s.offset = d.both(bias);
    s.rest = d.tanh(s.offset);
    return s.os.run(x, s, step) * d.both(level);
}

pub fn dry(s: *const Self, _: Pair) Pair {
    return s.os.aligned;
}

pub fn behind(_: d.Reader(info.params), _: f32) u32 {
    return Four.delay;
}

test "Fuzz701 reference pair reproduces the bias and rails with a fresh supply" {
    var s = try init(std.testing.allocator, 48000);
    const p = d.Reader(info.params){ .v = &.{ 0, 38, 35, 50, 0, 0 } };
    s.begin(p, &.{ .rate = 48000 });
    _ = s.tick(@splat(0), @splat(0), 0);
    try std.testing.expectApproxEqAbs(d.corner(4500, 192000), s.lowpass, 0.00001);
    const v = s.step(.{ 0.001, -0.8 });
    const a = std.math.tanh(@as(f32, 0.001) * (1 - s.highpass) * 16.2 + 0.35) - std.math.tanh(@as(f32, 0.35));
    try std.testing.expectApproxEqAbs(a * 5.28, v[0] / s.lowpass, 0.00001);
    try std.testing.expectApproxEqAbs(@as(f32, -0.7), v[1] / s.lowpass, 0.00001);
    try std.testing.expectEqual(@as(u32, 23), behind(p, 48000));
}

test "Fuzz701 sustained load pulls down the battery and silence restores it without stereo leakage" {
    var fresh = try init(std.testing.allocator, 48000);
    var old = fresh;
    const clock = d.Clock{ .rate = 48000 };
    fresh.begin(.{ .v = &.{ 0, 48, 35, 50, 0, 0 } }, &clock);
    old.begin(.{ .v = &.{ 0, 48, 35, 50, 100, 0 } }, &clock);
    var power: [2]f32 = @splat(0);
    for (0..7200) |i| {
        const input: Pair = .{ 0.1 * @sin(@as(f32, @floatFromInt(i)) * 0.04), 0 };
        const y = old.tick(input, @splat(0), 0);
        const z = fresh.tick(input, @splat(0), 0);
        try std.testing.expectEqual(@as(f32, 0), y[1]);
        if (i >= 4800) {
            power[0] += y[0] * y[0];
            power[1] += z[0] * z[0];
        }
    }
    try std.testing.expect(power[1] > 100 and power[0] < 0.4 * power[1]);
    try std.testing.expect(old.charge > 0.8);
    for (0..24000) |_| _ = old.tick(@splat(0), @splat(0), 0);
    try std.testing.expect(old.charge < 0.1);
}

test "Fuzz701 three distinct output paths, aligned dry tap, and CV drive" {
    var colors: [4]f32 = @splat(0);
    for (&colors, 0..) |*power, mode| {
        var s = try init(std.testing.allocator, 44100);
        s.begin(.{ .v = &.{ @floatFromInt(mode % 3), 30, 35, 50, 0, 0 } }, &.{ .rate = 44100 });
        for (0..2048) |i| {
            const x: Pair = @splat(if (i == 0) 1 else 0.015 * @sin(@as(f32, @floatFromInt(i)) * 0.019));
            const y = s.tick(x, @splat(0), if (mode == 3) 0.7 else 0);
            if (i == Four.delay) try std.testing.expectEqual(d.both(1), s.dry(x));
            if (i > 300) power.* += y[0] * y[0];
        }
        try std.testing.expect(power.* > 1);
    }
    try std.testing.expect(@abs(colors[0] - colors[1]) > 1 and @abs(colors[1] - colors[2]) > 1);
    try std.testing.expect(colors[3] > colors[0]);
}
