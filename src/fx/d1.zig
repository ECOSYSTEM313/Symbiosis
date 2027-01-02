//! D1 Pressure, a native wrapper around CL1's gain computer.
const std = @import("std");
const d = @import("dsp.zig");
const core = @import("distressor.zig");
const Self = @This();
const Pair = d.Pair;
pub const info = d.Info{ .name = "D1 Pressure", .what = "Curve compressor", .words = "CL1 curve compressor dynamics feedback opto harmonic limiting punch", .side = "Key", .env = "GR", .mix = 100, .params = &.{
    d.tenths("INPUT DB", -240, 360, 0),
    d.choice("RATIO", &.{ "1:1", "2:1", "3:1", "4:1", "6:1", "10:1 Slow", "20:1", "100:1" }, 3),
    .{ .name = "ATTACK MS", .min = 5, .max = 3000, .initial = 1000, .digits = 2, .log = true },
    .{ .name = "RELEASE MS", .min = 50, .max = 3500, .initial = 200, .log = true },
    d.choice("DETECTOR", &.{ "Forward", "Feedback" }, 1),
    d.toggle("KEY HP", false),
    d.toggle("KEY BAND", false),
    d.toggle("LINK", true),
    d.choice("HARMONICS", &.{ "Clean", "Second", "Third" }, 0),
    d.knob("COLOR", 50),
    d.toggle("AUDIO HP", false),
    d.toggle("MATCH", false),
    d.tenths("OUT DB", -360, 180, 0),
} };
state: core.State = .{},
block: core.State.Block = undefined,
rate: f32 = 0,
external: bool = false,
env: f32 = 0,
pub fn begin(s: *Self, p: d.Reader(info.params), c: *const d.Clock) void {
    if (s.rate != c.rate) {
        s.rate = c.rate;
        s.state.prepare(c.rate);
    }
    s.external = c.sided;
    s.block = s.state.begin(.{ .input_db = p.get("INPUT DB"), .output_db = p.get("OUT DB"), .attack_ms = p.get("ATTACK MS"), .release_ms = p.get("RELEASE MS"), .ratio = @fromBackingInt(@intCast(p.pick("RATIO"))), .dist = @fromBackingInt(@intCast(p.pick("HARMONICS"))), .dist_amount = p.part("COLOR"), .feedback = p.on("DETECTOR"), .det_hp = p.on("KEY HP"), .det_band = p.on("KEY BAND"), .audio_hp = p.on("AUDIO HP"), .link = p.on("LINK"), .level_match = p.on("MATCH") });
}
pub fn tick(s: *Self, in: Pair, key: Pair, _: f32) Pair {
    var l = [_]f32{in[0]};
    var r = [_]f32{in[1]};
    s.state.render(s.block, &l, &r, if (s.external) &.{key} else null);
    s.env = std.math.clamp(@max(s.state.gr_db[0], s.state.gr_db[1]) / 24, 0, 1);
    return .{ l[0], r[0] };
}
