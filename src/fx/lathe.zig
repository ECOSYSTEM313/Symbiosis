//! Groove wear with stereo lateral displacement, vertical loss and short dust bursts.
const std = @import("std");
const d = @import("dsp.zig");
const Pair = d.Pair;
const Self = @This();
pub const info = d.Info{
    .name = "Groove Dust",
    .what = "Record wear",
    .words = "vinyl distortion record crackle surface noise wow pop dust turntable worn groove",
    .mix = 100,
    .params = &.{
        d.choice("SPEED", &.{ "33 1/3", "45", "78" }, 0), d.knob("WEAR", 32), d.knob("DRIVE", 18), d.knob("WOW", 16),
        d.knob("DUST", 0),                                d.knob("HISS", 0),  d.knob("WIDTH", 85), d.knob("INNER", 20),
    },
};
line: [2048]Pair = @splat(@splat(0)),
at: usize = 0,
rate: f32,
phase: f32 = 0,
noise: d.Noise = .{},
low: Pair = @splat(0),
pop: Pair = @splat(0),
step: f32 = 0,
tone: f32 = 0,
drive: f32 = 0,
wear: f32 = 0,
wow: f32 = 0,
dust: f32 = 0,
hiss: f32 = 0,
width: f32 = 1,

pub fn init(_: std.mem.Allocator, rate: f32) !Self {
    return .{ .rate = rate };
}
pub fn begin(self: *Self, p: d.Reader(info.params), _: *const d.Clock) void {
    const rpm = [_]f32{ 100.0 / 3.0, 45, 78 };
    self.step = rpm[p.pick("SPEED")] / (60 * self.rate);
    const wear = p.part("WEAR");
    self.wear = wear;
    self.drive = p.part("DRIVE") * 4;
    self.wow = p.part("WOW") * 0.0018 * self.rate;
    self.tone = 1 - @exp(-std.math.tau * (17000 - 12000 * wear - 3300 * p.part("INNER")) / self.rate);
    self.dust = p.part("DUST");
    self.hiss = p.part("HISS");
    self.width = p.part("WIDTH");
}
pub fn tick(self: *Self, x: Pair, _: Pair, _: f32) Pair {
    self.line[self.at] = x;
    const angle = self.phase * std.math.tau;
    const age = self.wow * (1 + 0.90 * @sin(angle) + 0.10 * @sin(angle * 13));
    const k: usize = @intFromFloat(@max(0, @floor(age)));
    const j = (self.at -% k) & 2047;
    const input = self.line[j] + (self.line[(j -% 1) & 2047] - self.line[j]) * d.both(age - @floor(age));
    self.at = (self.at + 1) & 2047;
    self.phase += self.step;
    self.phase -= @floor(self.phase);
    const rough = Pair{ self.noise.next(), self.noise.next() };
    if (self.noise.next() > 1 - 100 * self.dust * self.dust / self.rate) self.pop += rough * d.both(0.23 * self.dust);
    self.pop *= d.both(@exp(-6100 / self.rate));
    self.low += (input - self.low) * d.both(self.tone);
    const high = input - self.low;
    const slope = @min(1, 4 * d.loudest(high));
    const bent = input - high * d.both(self.wear * (0.45 + 0.55 * slope));
    const body = bent * d.both(1 + self.drive) / (d.both(1) + @abs(bent) * d.both(self.drive));
    const mid = (body[0] + body[1]) * 0.5;
    return d.both(mid) + (body - d.both(mid)) * d.both(self.width) + self.pop + rough * d.both(0.007 * self.hiss);
}

test "Groove Dust clean path, quiet surface and finite worn groove" {
    var s = try init(std.testing.allocator, 48000);
    s.begin(.{ .v = &.{ 0, 0, 0, 0, 0, 0, 100, 0 } }, &.{ .rate = 48000 });
    try std.testing.expectEqual(Pair{ 0.5, -0.25 }, s.tick(.{ 0.5, -0.25 }, @splat(0), 0));
    s.begin(.{ .v = &.{ 2, 100, 100, 100, 100, 100, 0, 100 } }, &.{ .rate = 48000 });
    var peak: f32 = 0;
    for (0..48000) |_| {
        const v = s.tick(@splat(0), @splat(0), 0);
        try std.testing.expect(std.math.isFinite(v[0] + v[1]));
        peak = @max(peak, d.loudest(v));
    }
    try std.testing.expect(peak > 0.04);
}
