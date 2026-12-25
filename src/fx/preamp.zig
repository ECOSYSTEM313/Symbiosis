//! Glowworm: a preamp. The sound goes through a transformer, an amplifier stage and
//! another transformer, as it does in front of a tape machine. There are six stages,
//! and each of them is its own circuit and not another setting of the same curve.
const std = @import("std");
const d = @import("dsp.zig");
const studio = @import("studio.zig");
const Pair = d.Pair;
const both = d.both;
const Reader = d.Reader;
const Clock = d.Clock;
const Preamp = @This();

twice: d.Twice = .{},
past: d.Line,
stage: studio.Stage,
irons: [2]studio.Iron = @splat(.{}),
iron_setups: [2]?studio.Iron.Setup = @splat(null),
kinds: [2]usize = @splat(0),
circuit: usize = std.math.maxInt(usize),
bias: f32 = 0,
drive: f32 = 1,
drive_to: f32 = 1,
out: f32 = 1,
out_to: f32 = 1,
near: f32 = 1,
hiss: f32 = 0,
noise: d.Noise = .{ .state = 0x51f15e },
steady: Pair = both(0),
creep: f32 = 0,
/// How loud a tone at this level comes out is the same, however far it is driven.
const usual = 0.25;

pub const info = d.Info{ .name = "Glowworm", .what = "Preamp", .words = "preamplifier tube valve transistor transformer console channel saturation warm neve api", .cv = "Drive", .mix = 100, .params = &.{
    d.choice("CIRCUIT", &studio.Circuit.names, 2), d.tenths("DRIVE DB", -120, 480, 60),
    d.range("BIAS", -100, 100, 0),                 d.choice("IRON IN", &studio.Iron.names, 1),
    d.choice("IRON OUT", &studio.Iron.names, 2),   d.tenths("HISS DB", -1000, -300, -1000),
    d.tenths("OUT DB", -360, 120, 0),
} };
pub fn init(alloc: std.mem.Allocator, _: f32) !Preamp {
    return .{ .past = try .init(alloc, d.Twice.delay + 1), .stage = .{ .curve = &studio.curves()[2] } };
}
pub fn deinit(s: *Preamp, alloc: std.mem.Allocator) void {
    s.past.deinit(alloc);
}
pub fn begin(s: *Preamp, p: Reader(info.params), c: *const Clock) void {
    const rate = 2 * c.rate;
    const kind = p.pick("CIRCUIT");
    const bias = p.part("BIAS") * 0.9;
    const anew = kind != s.circuit;
    if (anew or bias != s.bias) {
        s.stage.curve = &studio.curves()[kind];
        s.stage.set(@fromBackingInt(@intCast(kind)), bias, rate);
    }
    s.drive_to = p.gain("DRIVE DB");
    s.out_to = p.gain("OUT DB") * s.level(s.drive_to);
    if (s.circuit == std.math.maxInt(usize)) {
        s.drive = s.drive_to;
        s.out = s.out_to;
    }
    s.circuit = kind;
    s.bias = bias;
    for (&s.iron_setups, &s.kinds, [2]usize{ p.pick("IRON IN"), p.pick("IRON OUT") }) |*setup, *was, now| {
        if (now != was.*) setup.* = if (now == 0) null else .init(now, rate);
        was.* = now;
    }
    s.hiss = if (p.get("HISS DB") <= -100) 0 else p.gain("HISS DB");
    s.near = d.reach(8, c.rate);
    s.creep = d.corner(3, c.rate);
}
/// What makes a tone as loud as it was.
fn level(s: *const Preamp, drive: f32) f32 {
    var sum: f32 = 0;
    var stage = s.stage;
    stage.held = both(0);
    stage.charge = both(0);
    stage.hold = 0;
    stage.let = 0;
    var middle: f32 = 0;
    for (0..16) |i| {
        const y = stage.tick(both(drive * usual * @sin(std.math.tau * (@as(f32, @floatFromInt(i)) + 0.5) / 16)));
        sum += y[0] * y[0];
        middle += y[0];
    }
    const power = sum / 16 - (middle / 16) * (middle / 16);
    return usual * std.math.sqrt1_2 / @max(0.001, @sqrt(@max(0, power)));
}
fn circuitOf(s: *Preamp, x: Pair) Pair {
    var y = x;
    if (s.iron_setups[0]) |*i| y = s.irons[0].tick(i, y);
    y = s.stage.tick(y);
    // The second one sees what the stage can give, and not what the first one gets.
    if (s.iron_setups[1]) |*i| y = s.irons[1].tick(i, y);
    return y;
}
pub fn tick(s: *Preamp, x: Pair, _: Pair, cv: f32) Pair {
    s.past.push(x);
    s.drive += (s.drive_to - s.drive) * s.near;
    s.out += (s.out_to - s.out) * s.near;
    const drive = if (cv == 0) s.drive else s.drive * d.linear(cv * 24);
    var in = x * both(drive);
    if (s.hiss > 0) in += s.noise.pair() * both(s.hiss * drive);
    const y = s.twice.run(in, s, circuitOf);
    s.steady += (y - s.steady) * both(s.creep);
    return (y - s.steady) * both(s.out);
}
pub fn dry(s: *const Preamp, _: Pair) Pair {
    return s.past.tap(d.Twice.delay);
}
pub fn behind(_: Reader(info.params), _: f32) u32 {
    return d.Twice.delay;
}
