//! C4 Forge, with host FIR oversampling and a time-aligned parallel path.
const std = @import("std");
const d = @import("dsp.zig");
const core = @import("forge.zig");
const Self = @This();
const Pair = d.Pair;
pub const info = d.Info{ .name = "C4 Forge", .what = "3-band drive", .words = "CL1 saturator tape valve diode fold warmth distortion mid side transient", .mix = 100, .params = &.{
    d.choice("CIRCUIT", &.{ "Tape", "Valve", "Diode", "Fold" }, 0),
    d.tenths("DRIVE DB", -120, 300, 80),
    d.tenths("LOW DB", -180, 180, 0),
    d.tenths("MID DB", -180, 180, 0),
    d.tenths("HIGH DB", -180, 180, 0),
    .{ .name = "LOW HZ", .min = 50, .max = 700, .initial = 180, .log = true },
    .{ .name = "HIGH HZ", .min = 1000, .max = 12000, .initial = 3800, .log = true },
    d.range("BIAS", -100, 100, 0),
    d.knob("MEMORY", 30),
    d.knob("PROTECT", 50),
    d.knob("CLEAN BASS", 25),
    d.choice("STEREO", &.{ "L/R", "M/S" }, 0),
    d.tenths("SIDE DB", -120, 120, 0),
    d.toggle("MATCH", false),
    d.tenths("OUT DB", -360, 120, -30),
} };
state: core.State = .{},
os: d.Twice = .{},
past: [d.Twice.delay]Pair = @splat(@splat(0)),
pos: usize = 0,
aligned: Pair = @splat(0),
gain: f32 = 1,
level: f32 = 1,
match: bool = false,
energy: [2]f32 = @splat(0),
k: f32 = 0,
pub fn begin(s: *Self, p: d.Reader(info.params), c: *const d.Clock) void {
    s.state.prepare(.{ .mode = @fromBackingInt(@intCast(p.pick("CIRCUIT"))), .drive_db = p.get("DRIVE DB"), .low_db = p.get("LOW DB"), .mid_db = p.get("MID DB"), .high_db = p.get("HIGH DB"), .low_hz = p.get("LOW HZ"), .high_hz = p.get("HIGH HZ"), .bias = p.part("BIAS"), .memory = p.part("MEMORY"), .protect = p.part("PROTECT"), .bass_clean = p.part("CLEAN BASS"), .ms = p.on("STEREO"), .side_db = p.get("SIDE DB") }, 2 * c.rate);
    s.level = p.gain("OUT DB");
    s.match = p.on("MATCH");
    s.k = 1 - @exp(-3 / c.rate);
}
pub fn tick(s: *Self, in: Pair, _: Pair, _: f32) Pair {
    s.aligned = s.past[s.pos];
    s.past[s.pos] = in;
    s.pos = (s.pos + 1) % s.past.len;
    const y = s.os.run(in, &s.state, core.State.tick);
    for (&s.energy, [_]Pair{ s.aligned, y }) |*e, v| e.* += s.k * (@reduce(.Add, v * v) - e.*);
    const target = if (s.match and s.energy[1] > 1e-8) std.math.clamp(@sqrt(s.energy[0] / s.energy[1]), 0.25, 4) else 1;
    s.gain += s.k * (target - s.gain);
    return y * d.both(s.gain * s.level);
}
pub fn dry(s: *const Self, _: Pair) Pair {
    return s.aligned;
}
pub fn behind(_: d.Reader(info.params), _: f32) u32 {
    return d.Twice.delay;
}
