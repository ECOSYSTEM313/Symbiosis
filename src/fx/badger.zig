//! Vintage Comp: a compressor whose gain is turned down by one of five parts: a
//! field-effect transistor, a lamp on a light cell, a pair of tubes, a
//! voltage-controlled amplifier or a bridge of diodes. Each has its own times,
//! its own way of letting go, and bends the wave in its own way, more so the
//! further it turns down. The first two, and the diodes, listen to what they have
//! already turned down, as the old ones do. They are built after how such parts
//! behave and not after one machine, and nothing was measured from hardware.
const std = @import("std");
const d = @import("dsp.zig");
const studio = @import("studio.zig");
const Pair = d.Pair;
const both = d.both;
const Clock = d.Clock;
const Reader = d.Reader;
const Badger = @This();

pub const Core = @import("cell.zig");
pub const Cell = Core.Cell;

pub const info = d.Info{ .name = "Vintage Comp", .what = "Vintage comp", .words = "compressor fet 1176 optical la-2a opto variable mu fairchild vca ssl bus glue diode bridge neve vintage dynamics leveler", .side = "Side", .cv = "Thresh", .env = "Reduce", .mix = 100, .params = &.{
    d.choice("CELL", &Cell.names, 0), d.tenths("THRESH", -600, 0, -200), d.fine("RATIO", 15, 200, 40),
    d.knob("ATTACK", 40),             d.knob("RELEASE", 40),             d.toggle("AUTO", false),
    d.toggle("ALL IN", false),        d.knob("COLOR", 30),               d.curved("KEY CUT", 20, 500, 20),
    d.knob("KEY TILT", 0),            d.knob("LINK", 100),               d.choice("SIDES", &.{ "L and R", "M and S" }, 0),
    d.toggle("MAKEUP", true),         d.tenths("GAIN DB", -240, 360, 0),
} };

twice: d.Twice = .{},
past: d.Line,
core: Core = .{},
color: f32 = 0,
gain: f32 = 1,
link: f32 = 1,
middle: bool = false,
sided: bool = false,
tilted: bool = false,
key: d.Svf = .{},
tilts: [2]d.Svf = @splat(.{}),
setups: [3]d.Svf.Setup = @splat(.{}),
/// The gain a frame ago, and what stood still at the output.
last: Pair = both(1),
steady: Pair = both(0),
creep: f32 = 0,
env: f32 = 0,

pub fn init(alloc: std.mem.Allocator, _: f32) !Badger {
    _ = studio.curves();
    return .{ .past = try .init(alloc, d.Twice.delay + 1) };
}
pub fn deinit(s: *Badger, alloc: std.mem.Allocator) void {
    s.past.deinit(alloc);
}
pub fn begin(s: *Badger, p: Reader(info.params), c: *const Clock) void {
    const k = &s.core;
    k.cell = @fromBackingInt(@intCast(p.pick("CELL")));
    k.threshold = p.get("THRESH");
    k.ratio = p.get("RATIO");
    k.all_in = p.on("ALL IN") and k.cell == .transistor;
    k.automatic = p.on("AUTO") or k.cell == .optical;
    k.pace(p.part("ATTACK"), p.part("RELEASE"), c.rate);
    s.color = p.part("COLOR");
    s.link = p.part("LINK");
    s.middle = p.pick("SIDES") == 1;
    s.sided = c.sided;
    s.setups[0] = .init(.high, p.get("KEY CUT"), std.math.sqrt1_2, 0, c.rate);
    const tilt = p.part("KEY TILT");
    s.tilted = tilt > 0;
    s.setups[1] = .init(.low_shelf, 200, 0.5, -12 * tilt, c.rate);
    s.setups[2] = .init(.high_shelf, 3000, 0.5, 9 * tilt, c.rate);
    // Half of what a signal at full level loses.
    s.gain = d.linear(p.get("GAIN DB") + if (p.on("MAKEUP")) 0.5 * k.most() else 0);
    s.creep = d.corner(4, c.rate);
}

pub fn tick(s: *Badger, in: Pair, side: Pair, cv: f32) Pair {
    s.past.push(in);
    var x = in;
    var key = if (s.sided) side else in;
    // With its type, a pair is whole before it is put back. Without, its second half
    // would already read the new first one.
    if (s.middle) {
        x = Pair{ (x[0] + x[1]) * 0.5, (x[0] - x[1]) * 0.5 };
        key = Pair{ (key[0] + key[1]) * 0.5, (key[0] - key[1]) * 0.5 };
    }
    key = s.key.tick(&s.setups[0], key);
    if (s.tilted) key = s.tilts[1].tick(&s.setups[2], s.tilts[0].tick(&s.setups[1], key));
    const levels = [2]f32{ d.decibels(@abs(key[0])) - cv * 24, d.decibels(@abs(key[1])) - cv * 24 };
    const most = @max(levels[0], levels[1]);
    for (0..2) |i| s.core.follow(i, levels[i] + (most - levels[i]) * s.link);
    s.env = @min(1, @max(s.core.cut[0], s.core.cut[1]) / 24);
    const now = Pair{ d.linear(-s.core.cut[0]), d.linear(-s.core.cut[1]) };
    const halves = s.twice.rise(x);
    var bend = Core.Bend{ .cell = s.core.cell, .gain = (s.last + now) * both(0.5), .color = s.color, .all_in = s.core.all_in };
    const early = Core.part(bend, halves[0]);
    bend.gain = now;
    var y = s.twice.fall(.{ early, Core.part(bend, halves[1]) });
    s.last = now;
    s.steady += (y - s.steady) * both(s.creep);
    y -= s.steady;
    if (s.middle) y = Pair{ y[0] + y[1], y[0] - y[1] };
    return y * both(s.gain);
}
pub fn dry(s: *const Badger, _: Pair) Pair {
    return s.past.tap(d.Twice.delay);
}
pub fn behind(_: Reader(info.params), _: f32) u32 {
    return d.Twice.delay;
}
