//! Glowworm: a preamp. The sound goes through a transformer, an amplifier stage and
//! another transformer, as it does in front of a tape machine. There are nine kinds of
//! stage, and each of them is its own circuit and not another setting of the same curve.
//! Up to three of them stand in a row, and what comes out may be led back to hold them.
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
stages: [most]studio.Stage,
/// What keeps the standing voltage of one stage away from the next.
between: [most - 1]Pair = @splat(both(0)),
many: usize = 1,
/// The circuit with its output led back, if it is.
held: studio.Curve = undefined,
back: f32 = 0,
irons: [2]studio.Iron = @splat(.{}),
iron_setups: [2]?studio.Iron.Setup = @splat(null),
kinds: [2]usize = @splat(0),
load: f32 = 0.5,
cut: usize = 0,
cut_setup: d.Svf.Setup = .{},
cutter: d.Svf = .{},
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
seep: f32 = 0,
/// How loud a tone at this level comes out is the same, however far it is driven.
const usual = 0.25;
const most = 3;
/// How much louder a stage hands on to the next.
const lift = 1.5;
/// With FEEDBACK all the way up, this many times the output is taken from the input.
const strongest = 12;
const cuts = [_]f32{ 0, 45, 80, 160, 300 };

pub const info = d.Info{ .name = "Glowworm", .what = "Preamp", .words = "preamplifier tube valve transistor transformer console channel saturation warm neve api 1073 312 v72 v76 redd 610 microphone push-pull harmonics", .cv = "Drive", .mix = 100, .params = &.{
    d.choice("CIRCUIT", &studio.Circuit.names, 2),                 d.tenths("DRIVE DB", -120, 480, 60),
    d.range("BIAS", -100, 100, 0),                                 d.choice("IRON IN", &studio.Iron.names, 1),
    d.choice("IRON OUT", &studio.Iron.names, 2),                   d.tenths("HISS DB", -1000, -300, -1000),
    d.tenths("OUT DB", -360, 120, 0),                              d.range("STAGES", 1, most, 1),
    d.knob("FEEDBACK", 0),                                         d.knob("LOAD", 50),
    d.choice("LOW CUT", &.{ "Off", "45", "80", "160", "300" }, 0), d.choice("LEVEL", &.{ "Kept", "Driven" }, 0),
    d.choice("PHASE", &.{ "Normal", "Turned" }, 0),
} };
pub fn init(alloc: std.mem.Allocator, _: f32) !Preamp {
    return .{ .past = try .init(alloc, d.Twice.delay + 1), .stages = @splat(.{ .curve = &studio.curves()[2] }) };
}
pub fn deinit(s: *Preamp, alloc: std.mem.Allocator) void {
    s.past.deinit(alloc);
}
pub fn begin(s: *Preamp, p: Reader(info.params), c: *const Clock) void {
    const rate = 2 * c.rate;
    const kind = p.pick("CIRCUIT");
    const bias = p.part("BIAS") * 0.9;
    const back = p.part("FEEDBACK") * p.part("FEEDBACK") * strongest;
    const anew = kind != s.circuit or back != s.back;
    if (anew or bias != s.bias) {
        const plain = &studio.curves()[kind];
        if (anew and back > 0) s.held = plain.held(back);
        for (&s.stages) |*stage| {
            stage.curve = if (back > 0) &s.held else plain;
            stage.set(@fromBackingInt(@intCast(kind)), bias, rate);
            // What is led back also holds the working point.
            stage.give /= 1 + back;
        }
    }
    s.back = back;
    s.many = std.math.clamp(p.pick("STAGES"), 1, most);
    s.drive_to = p.gain("DRIVE DB");
    s.out_to = p.gain("OUT DB");
    if (p.pick("LEVEL") == 0) s.out_to *= s.level(s.drive_to);
    if (p.on("PHASE")) s.out_to = -s.out_to;
    if (s.circuit == std.math.maxInt(usize)) {
        s.drive = s.drive_to;
        s.out = s.out_to;
    }
    s.circuit = kind;
    s.bias = bias;
    const load = p.part("LOAD");
    for (&s.iron_setups, &s.kinds, [2]usize{ p.pick("IRON IN"), p.pick("IRON OUT") }) |*setup, *was, now| {
        if (now != was.* or load != s.load) setup.* = if (now == 0) null else .loaded(now, load, rate);
        was.* = now;
    }
    s.load = load;
    s.cut = p.pick("LOW CUT");
    if (s.cut > 0) s.cut_setup = .init(.high, cuts[s.cut], 0.7071, 0, c.rate);
    s.hiss = if (p.get("HISS DB") <= -100) 0 else p.gain("HISS DB");
    s.near = d.reach(8, c.rate);
    s.creep = d.corner(3, c.rate);
    s.seep = d.corner(8, rate);
}
/// One time around a tone, after all stages, as they are once the capacitors between
/// them have settled.
fn round(stages: []const studio.Stage, drive: f32, points: []f32) void {
    const n: f32 = @floatFromInt(points.len);
    for (points, 0..) |*x, i| x.* = drive * usual * @sin(std.math.tau * (@as(f32, @floatFromInt(i)) + 0.5) / n);
    for (stages, 0..) |whole, k| {
        var stage = whole;
        stage.held = both(0);
        stage.charge = both(0);
        stage.hold = 0;
        stage.let = 0;
        var middle: f32 = 0;
        for (points) |*x| {
            x.* = stage.tick(both(x.*))[0];
            middle += x.*;
        }
        if (k + 1 == stages.len) break;
        for (points) |*x| x.* = -lift * (x.* - middle / n);
    }
}
/// What makes a tone as loud as it was.
fn level(s: *const Preamp, drive: f32) f32 {
    var points: [16]f32 = undefined;
    round(s.stages[0..s.many], drive, &points);
    var sum: f32 = 0;
    var middle: f32 = 0;
    for (points) |y| {
        sum += y * y;
        middle += y;
    }
    const power = sum / 16 - (middle / 16) * (middle / 16);
    return usual * std.math.sqrt1_2 / @max(0.001, @sqrt(@max(0, power)));
}
/// The strengths of the overtones from the second on, beside the tone itself, for the
/// panel.
pub const Picture = struct {
    /// The wave of a tone at the usual level, as loud as it can get.
    wave: [128]f32 = @splat(0),
    overtones: [8]f32 = @splat(0),
    pub fn of(kind: usize, drive: f32, bias: f32, many: usize, feedback: f32) Picture {
        var p = Picture{};
        const back = feedback * feedback * strongest;
        const plain = &studio.curves()[kind];
        const curve = if (back > 0) plain.held(back) else plain.*;
        var stages: [most]studio.Stage = @splat(.{ .curve = &curve });
        for (&stages) |*s| s.set(@fromBackingInt(@intCast(kind)), bias * 0.9, 96000);
        round(stages[0..std.math.clamp(many, 1, most)], drive, &p.wave);
        var first: f32 = 1;
        for (0..p.overtones.len + 1) |k| {
            var re: f32 = 0;
            var im: f32 = 0;
            for (p.wave, 0..) |y, i| {
                const a = std.math.tau * @as(f32, @floatFromInt((k + 1) * (2 * i + 1))) / (2 * p.wave.len);
                re += y * @cos(a);
                im += y * @sin(a);
            }
            const size = @sqrt(re * re + im * im);
            if (k == 0) first = @max(1e-9, size) else p.overtones[k - 1] = size / first;
        }
        var middle: f32 = 0;
        for (p.wave) |y| middle += y / p.wave.len;
        var top: f32 = 0;
        for (&p.wave) |*y| {
            y.* -= middle;
            top = @max(top, @abs(y.*));
        }
        for (&p.wave) |*y| y.* /= @max(1e-6, top);
        return p;
    }
};
fn circuitOf(s: *Preamp, x: Pair) Pair {
    var y = x;
    if (s.iron_setups[0]) |*i| y = s.irons[0].tick(i, y);
    y = s.stages[0].tick(y);
    for (s.stages[1..s.many], s.between[0 .. s.many - 1]) |*stage, *rest| {
        rest.* += (y - rest.*) * both(s.seep);
        y = stage.tick((y - rest.*) * both(-lift));
    }
    // The second one sees what the stage can give, and not what the first one gets.
    if (s.iron_setups[1]) |*i| y = s.irons[1].tick(i, y);
    return y;
}
pub fn tick(s: *Preamp, x: Pair, _: Pair, cv: f32) Pair {
    s.past.push(x);
    s.drive += (s.drive_to - s.drive) * s.near;
    s.out += (s.out_to - s.out) * s.near;
    const drive = if (cv == 0) s.drive else s.drive * d.linear(cv * 24);
    var in = (if (s.cut == 0) x else s.cutter.tick(&s.cut_setup, x)) * both(drive);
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
