//! Two oppositely clocked bucket lines, followed by a bass-preserving
//! difference matrix. The four speeds and excursions are original tunings.
const std = @import("std");
const d = @import("../../dsp.zig");
const bbd = @import("../../bucket.zig");
const time = @import("../time.zig");
const Pair = d.Pair;
const Self = @This();
pub const info = d.Info{ .name = "Copper Air 80", .what = "Stereo BBD", .words = "80s vintage analog bucket brigade chorus spatial width bass stereo ensemble", .mix = 40, .cv = "Clock", .params = &.{
    d.choice("MODE", &.{ "Silk", "Float", "Wide", "Rush" }, 1),
    d.range("SPEED", 25, 300, 100),
    d.knob("DEPTH", 55),
    d.range("WIDTH", 0, 180, 110),
    d.knob("CROSS", 40),
    d.curved("BASS HZ", 30, 900, 140),
    d.range("DRIVE DB", -12, 18, 0),
    d.knob("COMPAND", 45),
    d.knob("NOISE", 0),
} };
const programs = [_][3]f32{ .{ 0.21, 6.5, 0.48 }, .{ 0.37, 8.5, 0.87 }, .{ 0.54, 10.1, 1.36 }, .{ 0.91, 7.8, 1.12 } };
const pairs = 256;
lines: [2]bbd.Chip(pairs) = @splat(.{}),
filter: bbd.Filter,
noise: d.Noise = .{},
rate: f32,
phase: f32 = 0,
step: f32 = 0,
base: time.Glide = .{},
span: time.Glide = .{},
width: f32 = 1,
cross: f32 = 0,
bass: time.Low = .{},
cut: f32 = 0,
drive: f32 = 1,
make: f32 = 1,
hiss: f32 = 0,
comp: f32 = 0,
level: f32 = 0,
attack: f32,
release: f32,
pub fn init(_: std.mem.Allocator, rate: f32) !Self {
    return .{ .rate = rate, .filter = .init(@min(9500, rate * 0.3), rate), .attack = time.pole(40, rate), .release = time.pole(2, rate) };
}
pub fn begin(s: *Self, p: d.Reader(info.params), _: *const d.Clock) void {
    const spec = programs[p.pick("MODE")];
    s.step = spec[0] * p.part("SPEED") / s.rate;
    s.base.tune(spec[1], s.rate);
    s.span.tune(spec[2] * p.part("DEPTH") * 1.8, s.rate);
    s.width = p.part("WIDTH");
    s.cross = p.part("CROSS") * 0.75;
    s.cut = time.pole(p.get("BASS HZ"), s.rate);
    s.drive = 0.26 * p.gain("DRIVE DB");
    s.make = 0.35 / d.tanh(0.35 * s.drive);
    s.hiss = 0.008 * p.part("NOISE");
    s.comp = p.part("COMPAND");
}
pub fn tick(s: *Self, x: Pair, _: Pair, cv: f32) Pair {
    const loud = d.loudest(x);
    s.level += (loud - s.level) * if (loud > s.level) s.attack else s.release;
    // One detector for both channels avoids pulling the image toward one ear.
    const gain = 1 + s.comp * (1 / @sqrt(0.0625 + s.level) - 1);
    const base = s.base.next();
    const excursion = s.span.next() * (4 * @abs(s.phase - 0.5) - 1);
    s.phase = time.wrap(s.phase + s.step);
    var out: Pair = undefined;
    inline for (&s.lines, 0..) |*l, i| {
        const ms = std.math.clamp((base + if (i == 0) excursion else -excursion) * @exp2(-std.math.clamp(cv, -1, 1)), 3, 24);
        out[i] = l.tick(&s.filter, x[i] * gain, pairs / (ms * 0.001 * s.rate), s.drive, s.make, s.hiss, &s.noise) / gain;
    }
    const body = s.bass.run(out, s.cut);
    const high = out - body;
    const diff = (high - d.swap(high) * d.both(s.cross)) * d.both(1 / (1 + s.cross));
    return (d.widen(body, 0.15) + d.widen(diff, s.width)) * d.both(0.86);
}
