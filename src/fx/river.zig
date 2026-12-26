//! River Stone: takes off what sticks out. The sound is taken apart into a
//! thousand narrow bands, and each is turned down by itself and only while it has
//! to be. **Resonances** finds the peaks that stand over their surroundings, such
//! as a whistle, a ringing drum or a harsh voice. **Side ducks** makes room for
//! another sound, and only at the frequencies where that sound is.
const std = @import("std");
const d = @import("dsp.zig");
const spectrum = @import("spectrum.zig");
const Pair = d.Pair;
const both = d.both;
const Clock = d.Clock;
const Reader = d.Reader;
const River = @This();
const bins = spectrum.bins;

pub const info = d.Info{ .name = "River Stone", .what = "Peak smoother", .words = "resonance suppressor spectral dynamic eq soothe harsh deess de-esser ducking unmask sidechain", .side = "Side", .env = "Reduce", .mix = 100, .params = &.{
    d.choice("MODE", &.{ "Resonances", "Side ducks" }, 0), d.knob("DEPTH", 60),                d.tenths("SPARE DB", 0, 240, 40),
    d.tenths("MOST DB", 10, 360, 120),                     d.knob("SHARP", 50),                d.curved("ATTACK", 5, 200, 15),
    d.curved("RELEASE", 20, 2000, 120),                    d.curved("FROM HZ", 20, 5000, 150), d.curved("TO HZ", 500, 20000, 16000),
    d.choice("HEAR", &.{ "Result", "What goes" }, 0),
} };

stream: *spectrum.Stream,
ducks: bool = false,
sided: bool = false,
depth: f32 = 0,
spare: f32 = 0,
most: f32 = 0,
reach: f32 = 1.4,
attack: f32 = 1,
release: f32 = 1,
from: usize = 0,
to: usize = 0,
listen: bool = false,
/// How many dB each bin is turned down.
cuts: [bins]f32 = @splat(0),
env: f32 = 0,

pub fn init(alloc: std.mem.Allocator, _: f32) !River {
    return .{ .stream = try .create(alloc) };
}
pub fn deinit(s: *River, alloc: std.mem.Allocator) void {
    alloc.destroy(s.stream);
}
pub fn begin(s: *River, p: Reader(info.params), c: *const Clock) void {
    s.ducks = p.pick("MODE") == 1;
    s.sided = c.sided;
    s.depth = p.part("DEPTH");
    s.spare = p.get("SPARE DB");
    s.most = p.get("MOST DB");
    // From two thirds of an octave to a tenth of it.
    s.reach = @exp2(0.7 - 0.55 * p.part("SHARP"));
    // It only looks once in a hop.
    s.attack = d.reach(p.get("ATTACK"), c.rate / spectrum.hop);
    s.release = d.reach(p.get("RELEASE"), c.rate / spectrum.hop);
    s.from = spectrum.binOf(p.get("FROM HZ"), c.rate);
    s.to = spectrum.binOf(p.get("TO HZ"), c.rate);
    s.listen = p.pick("HEAR") == 1;
}
fn levels(b: *const spectrum.Bins, out: *[bins]f32) void {
    for (out, 0..) |*y, k| {
        const m = b.re[k] * b.re[k] + b.im[k] * b.im[k];
        y.* = @log(@reduce(.Add, m) * (0.5 / (spectrum.full * spectrum.full)) + 1e-12) * (10.0 / std.math.ln10);
    }
}
fn change(s: *River, main: *spectrum.Bins, side: *const spectrum.Bins) void {
    var wants: [bins]f32 = @splat(0);
    var own: [bins]f32 = undefined;
    if (!s.ducks) {
        levels(main, &own);
        var base: [bins]f32 = undefined;
        spectrum.around(&own, s.reach, &base);
        for (&wants, own, base, 0..) |*w, l, b, k| {
            if (k < s.from or k > s.to or l < -90) continue;
            w.* = @min(s.most, s.depth * 1.5 * @max(0, l - b - s.spare));
        }
    } else if (s.sided) {
        levels(side, &own);
        // Only the side's own loudest places count, and only while it plays.
        var top: f32 = -200;
        for (own[s.from .. @max(s.from, s.to) + 1]) |l| top = @max(top, l);
        const over = 24 - s.spare;
        if (top > -60) for (&wants, own, 0..) |*w, l, k| {
            if (k < s.from or k > s.to) continue;
            w.* = @min(s.most, s.depth * 1.5 * @max(0, l - top + over));
        };
    }
    var before: f32 = 0;
    var sum: f32 = 0;
    for (&s.cuts, 0..) |*c, k| {
        // Shared a little with the neighbours, or the gaps would ring.
        const next = if (k + 1 < bins) wants[k + 1] else 0;
        const want = @max(wants[k], 0.5 * @max(before, next));
        before = wants[k];
        c.* += (want - c.*) * if (want > c.*) s.attack else s.release;
        if (c.* < 0.001) c.* = 0;
        sum = @max(sum, c.*);
        var g = d.linear(-c.*);
        if (s.listen) g = 1 - g;
        main.re[k] *= both(g);
        main.im[k] *= both(g);
    }
    s.env = @min(1, sum / 24);
}
pub fn tick(s: *River, x: Pair, side: Pair, _: f32) Pair {
    return s.stream.tick(x, side, s.ducks and s.sided, s, change);
}
pub fn dry(s: *const River, _: Pair) Pair {
    return s.stream.dry();
}
pub fn behind(_: Reader(info.params), _: f32) u32 {
    return spectrum.delay;
}
