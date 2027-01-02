//! Four independently moving stereo delay pairs with cross-room reflections.
//! A second slow motion bends the rate, breaking up the common sweep period.
const std = @import("std");
const d = @import("../../dsp.zig");
const time = @import("../time.zig");
const Pair = d.Pair;
const Self = @This();
pub const info = d.Info{ .name = "Dusk Choir 80", .what = "Digital ensemble", .words = "80s multilayer ensemble strings chorus stereo early reflections modulation detune", .mix = 45, .cv = "Depth", .params = &.{
    d.choice("MODE", &.{ "Glass", "Strings", "Cloud", "Rotor" }, 1),
    .{ .name = "RATE HZ", .min = 3, .max = 600, .initial = 43, .digits = 2, .log = true },
    d.knob("DEPTH", 54),
    d.curved("DELAY MS", 4, 65, 17),
    d.knob("WANDER", 32),
    d.knob("ROOM", 36),
    d.curved("TONE", 1000, 20000, 12400),
    d.range("WIDTH", 0, 180, 115),
} };
rate: f32,
line: d.Line,
phase: [4]f32 = .{ 0.04, 0.24, 0.46, 0.74 },
drift: f32 = 0,
step: f32 = 0,
span: time.Glide = .{},
base: time.Glide = .{},
wander: f32 = 0,
room: f32 = 0,
coeff: f32 = 0,
width: f32 = 1,
mode: usize = 0,
low: time.Low = .{},
pub fn init(a: std.mem.Allocator, rate: f32) !Self {
    return .{ .line = try d.Line.init(a, rate * 0.13), .rate = rate };
}
pub fn deinit(s: *Self, a: std.mem.Allocator) void {
    s.line.deinit(a);
}
pub fn begin(s: *Self, p: d.Reader(info.params), _: *const d.Clock) void {
    s.mode = p.pick("MODE");
    s.step = p.get("RATE HZ") / s.rate;
    const ms = p.get("DELAY MS");
    const spread = [_]f32{ 0.46, 1, 1.66, 0.65 };
    s.span.tune(s.rate * 0.001 * @min(0.42 * ms, 2.8 * spread[s.mode]) * p.part("DEPTH"), s.rate);
    s.base.tune(s.rate * 0.001 * ms, s.rate);
    s.wander = p.part("WANDER");
    s.room = p.part("ROOM");
    s.coeff = time.pole(p.get("TONE"), s.rate);
    s.width = p.part("WIDTH");
}
pub fn tick(s: *Self, x: Pair, _: Pair, cv: f32) Pair {
    s.line.push(x);
    s.drift = time.wrap(s.drift + 0.061 / s.rate);
    const slow = 4 * @abs(s.drift - 0.5) - 1;
    const span = s.span.next() * std.math.clamp(1 + cv, 0, 1.7);
    const base = s.base.next();
    const ratios = [_]f32{ 0.77, 1, 1.31, 1.63 };
    const separation = [_]f32{ 0.125, 0.32, 0.50, 0.25 };
    var wet = d.both(0);
    for (&s.phase, ratios, 0..) |*p, ratio, i| {
        const flutter = if (i % 2 == 0) slow else -slow;
        const speed = if (s.mode == 3) @as(f32, 3.7) else ratio;
        p.* = time.wrap(p.* + s.step * speed * (1 + 0.3 * flutter * s.wander));
        const bias = base * (1 + 0.095 * @as(f32, @floatFromInt(i)));
        const left = bias + span * @sin(std.math.tau * p.*);
        const right = bias + span * @sin(std.math.tau * (p.* + separation[s.mode]));
        wet += time.stereoTap(&s.line, left, right);
    }
    const early = d.swap(time.stereoTap(&s.line, base + s.rate * 0.021, base + s.rate * 0.032)) -
        time.stereoTap(&s.line, base + s.rate * 0.047, base + s.rate * 0.058) * d.both(0.65);
    return d.widen(s.low.run(wet * d.both(0.31) + early * d.both(s.room * 0.33), s.coeff), s.width);
}
