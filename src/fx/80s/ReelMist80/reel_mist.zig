//! A rolling stereo sampler. Each tap loops inside the same moving (or held)
//! window. Two opposite triangular windows avoid a splice at the wrap point.
const std = @import("std");
const d = @import("../../dsp.zig");
const time = @import("../time.zig");
const Pair = d.Pair;
const Self = @This();
pub const info = d.Info{ .name = "Reel Mist 80", .what = "Time sampler", .words = "80s rolling loop reverse stutter granular sampler tape freeze taps capture", .mix = 52, .cv = "Speed", .params = &.{
    d.choice("STATE", &.{ "Roll", "Hold" }, 0), d.choice("PLAY", &.{ "Reverse", "Half", "Double", "Tape" }, 0),
    d.curved("LENGTH MS", 60, 2000, 360),       d.range("PITCH", -12, 12, 0),
    d.knob("OFFSET", 0),                        d.knob("TAPS", 45),
    d.knob("FEEDBACK", 22),                     d.curved("TONE", 400, 18000, 9600),
    d.range("WIDTH", 0, 160, 110),
} };
rate: f32,
line: d.Line,
phase: f32 = 0,
span: time.Glide = .{},
offset: time.Glide = .{},
speed: time.Glide = .{},
taps: f32 = 0,
feedback: f32 = 0,
back: Pair = @splat(0),
low: time.Low = .{},
input: time.Low = .{},
coeff: f32 = 0,
width: f32 = 1,
hold: bool = false,
pub fn init(a: std.mem.Allocator, rate: f32) !Self {
    return .{ .line = try d.Line.init(a, rate * 3.02), .rate = rate };
}
pub fn deinit(s: *Self, a: std.mem.Allocator) void {
    s.line.deinit(a);
}
pub fn begin(s: *Self, p: d.Reader(info.params), _: *const d.Clock) void {
    s.hold = p.on("STATE");
    s.span.tune(s.rate * 0.001 * p.get("LENGTH MS"), s.rate);
    s.offset.tune(2 + s.rate * p.part("OFFSET"), s.rate);
    const speeds = [_]f32{ -1, 0.5, 2, 1 };
    s.speed.tune(speeds[p.pick("PLAY")] * @exp2(p.get("PITCH") / 12), s.rate);
    s.taps = p.part("TAPS");
    s.feedback = 0.72 * p.part("FEEDBACK");
    s.coeff = time.pole(p.get("TONE"), s.rate);
    s.width = p.part("WIDTH");
}
fn loop(s: *const Self, off: f32, length: f32, u: f32) Pair {
    const a = s.line.smooth(off + length * u);
    const b = s.line.smooth(off + length * time.wrap(u + 0.5));
    return a + (b - a) * d.both(@abs(2 * u - 1));
}
pub fn tick(s: *Self, x: Pair, _: Pair, cv: f32) Pair {
    const length = s.span.next();
    const off = s.offset.next();
    const speed = s.speed.next() * @exp2(std.math.clamp(cv, -1, 1));
    // While held there is no write pointer advance and no input or feedback.
    if (!s.hold) {
        const input = s.input.run(x + d.swap(s.back) * d.both(s.feedback), time.pole(16000 / @max(1, @abs(speed)), s.rate));
        s.line.push(d.tanh(input * d.both(0.8)) * d.both(1.25));
    }
    const movement: f32 = if (s.hold) 0 else 1;
    s.phase = time.wrap(s.phase + (movement - speed) / length);
    const first = s.loop(off, length, s.phase);
    const other = s.loop(off, length, time.wrap(s.phase + 0.1875));
    const sum = first + (d.swap(other) - first) * d.both(0.5 * s.taps);
    s.back = s.low.run(sum, s.coeff);
    return d.widen(s.back, s.width);
}
