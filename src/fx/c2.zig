//! C2 Saturation. Calibration is stored entirely in the preset.
const std = @import("std");
const d = @import("dsp.zig");
const model = @import("c2_curve.zig");
const Pair = d.Pair;
const C2 = @This();

pub const info = d.Info{ .name = "C2 Saturation", .what = "Junction drive", .words = "CL1 transistor diode saturation asymmetric soft clip", .mix = 100, .params = &.{
    d.choice("CIRCUIT", &.{ "Transistor", "Diode" }, 0),
    d.range("DRIVE DB", -12, 24, 6),
    d.knob("CHARACTER", 100),
    d.range("POS START", -1000, 1000, 0),
    d.range("POS KNEE", -1000, 1000, 0),
    d.range("NEG START", -1000, 1000, 0),
    d.range("NEG KNEE", -1000, 1000, 0),
    d.range("OUT DB", -24, 6, -6),
} };
twice: d.Twice = .{},
past: [d.Twice.delay]Pair = @splat(d.both(0)),
at: usize = 0,
aligned: Pair = d.both(0),
dc: Pair = d.both(0),
pole: f32 = 0,
drive: f32 = 1,
level: f32 = 1,
curve: model.Curve = undefined,

pub fn begin(s: *C2, p: d.Reader(info.params), c: *const d.Clock) void {
    const profile = model.Profile{
        .kind = if (p.pick("CIRCUIT") == 0) .transistor else .diode,
        .positive = .{ @intFromFloat(@round(p.get("POS START"))), @intFromFloat(@round(p.get("POS KNEE"))) },
        .negative = .{ @intFromFloat(@round(p.get("NEG START"))), @intFromFloat(@round(p.get("NEG KNEE"))) },
    };
    s.curve = profile.prepare(p.part("CHARACTER"));
    s.drive = p.gain("DRIVE DB");
    s.level = p.gain("OUT DB");
    s.pole = d.corner(7, c.rate);
}
fn shape(s: *C2, x: Pair) Pair {
    return .{ s.curve.sample(x[0]), s.curve.sample(x[1]) };
}
pub fn tick(s: *C2, in: Pair, _: Pair, _: f32) Pair {
    return s.render(in, s, shape);
}
// Both stages use this same oversampled path, including dry alignment.
pub fn render(s: *C2, in: Pair, context: anytype, comptime transfer: fn (@TypeOf(context), Pair) Pair) Pair {
    s.aligned = s.past[s.at];
    s.past[s.at] = in;
    s.at = (s.at + 1) % s.past.len;
    const y = s.twice.run(in * d.both(s.drive), context, transfer);
    s.dc += (y - s.dc) * d.both(s.pole);
    return (y - s.dc) * d.both(s.level);
}
pub fn dry(s: *const C2, _: Pair) Pair {
    return s.aligned;
}
pub fn behind(_: d.Reader(info.params), _: f32) u32 {
    return d.Twice.delay;
}
