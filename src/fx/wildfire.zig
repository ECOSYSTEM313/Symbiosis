//! Wildfire: a drive in three bands, so that the bass can stay clean while the
//! top burns, or the other way round. Each band has a drive of its own, and
//! **FOLLOW** lets the level of the sound move all three: loud parts burn more, or
//! with the knob to the left, soft ones do. Among its curves are two that only
//! make the second or the third harmonic of a tone.
const std = @import("std");
const d = @import("dsp.zig");
const Pair = d.Pair;
const both = d.both;
const Clock = d.Clock;
const Reader = d.Reader;
const Wildfire = @This();

pub const Shape = enum {
    warm,
    hard,
    tube,
    fold,
    second,
    third,
    fuzz,
    pub const names = [_][]const u8{ "Warm", "Hard", "Lopsided", "Fold", "2nd", "3rd", "Fuzz" };
};

pub const info = d.Info{ .name = "Wildfire", .what = "3-band drive", .words = "multiband distortion saturation dynamic chebyshev harmonic exciter mid side", .cv = "Drive", .mix = 100, .params = &.{
    d.choice("SHAPE", &Shape.names, 0),                d.tenths("LOW DB", 0, 360, 0),     d.tenths("MID DB", 0, 360, 120),
    d.tenths("HIGH DB", 0, 360, 80),                   d.curved("LOW HZ", 60, 1000, 180), d.curved("HIGH HZ", 1000, 10000, 3000),
    d.range("FOLLOW", -100, 100, 0),                   d.fine("ATTACK", 1, 1000, 50),     d.curved("RELEASE", 5, 2000, 120),
    d.choice("SIDES", &.{ "Both", "Mid", "Side" }, 0), d.tenths("OUT DB", -240, 240, 0),
} };

past: d.Line,
split: d.Split = .{},
setup: d.Split.Setup = .{},
twices: [3]d.Twice = @splat(.{}),
drives: [3]f32 = @splat(1),
goals: [3]f32 = @splat(1),
/// Whether a band is bent at all.
burns: [3]bool = @splat(false),
shape: Shape = .warm,
sides: usize = 0,
follow: f32 = 0,
level: f32 = 0,
attack: f32 = 1,
release: f32 = 1,
out: f32 = 1,
steady: Pair = both(0),
creep: f32 = 0,
fresh: bool = true,
/// The same bands without a drive, for the half that is left alone.
other: struct {
    split: d.Split = .{},
    line: [d.Twice.delay + 1]Pair = @splat(both(0)),
    at: usize = 0,
    fn tick(o: *@This(), s: *const Wildfire, x: Pair) Pair {
        const parts = o.split.tick(&s.setup, x);
        o.line[o.at] = parts[0] + parts[1] + parts[2];
        o.at = (o.at + 1) % o.line.len;
        return o.line[o.at];
    }
} = .{},

pub fn init(alloc: std.mem.Allocator, _: f32) !Wildfire {
    return .{ .past = try .init(alloc, d.Twice.delay + 1) };
}
pub fn deinit(s: *Wildfire, alloc: std.mem.Allocator) void {
    s.past.deinit(alloc);
}
pub fn begin(s: *Wildfire, p: Reader(info.params), c: *const Clock) void {
    s.shape = @fromBackingInt(@intCast(p.pick("SHAPE")));
    s.goals = .{ p.gain("LOW DB"), p.gain("MID DB"), p.gain("HIGH DB") };
    for (&s.burns, s.goals) |*b, g| b.* = g > 1.001;
    if (s.fresh) s.drives = s.goals;
    s.fresh = false;
    s.setup = .init(p.get("LOW HZ"), p.get("HIGH HZ"), c.rate);
    s.follow = p.part("FOLLOW");
    s.attack = d.reach(p.get("ATTACK"), c.rate);
    s.release = d.reach(p.get("RELEASE"), c.rate);
    s.sides = p.pick("SIDES");
    s.out = p.gain("OUT DB");
    s.creep = d.corner(5, c.rate);
}
const Bend = struct { shape: Shape, drive: f32 };
fn bent(b: Bend, x: Pair) Pair {
    const u = x * both(b.drive);
    // What a drive lifts is mostly taken back.
    const back = both(std.math.pow(f32, b.drive, -0.62));
    const y = switch (b.shape) {
        .warm => d.tanh(u),
        .hard => d.limit(u, 1),
        .tube => d.tanh(u + both(0.4)) - both(0.379949),
        .fold => @sin(u * both(1.3)) * both(0.8),
        // The harmonics of a cosine after Chebyshev, beside the tone itself.
        .second => blk: {
            const t = d.tanh(u);
            break :blk t * both(0.6) + (t * t * both(2) - both(1)) * both(0.4);
        },
        .third => blk: {
            const t = d.tanh(u);
            break :blk t * both(0.6) - (t * t * both(4) - both(3)) * t * both(0.4);
        },
        .fuzz => blk: {
            const t = d.tanh(u * both(3));
            break :blk t * both(0.7) + @abs(t) * both(0.3);
        },
    };
    return y * back;
}
fn plain(_: void, x: Pair) Pair {
    return x;
}
pub fn tick(s: *Wildfire, in: Pair, _: Pair, cv: f32) Pair {
    s.past.push(in);
    const x = if (s.sides == 0) in else Pair{ (in[0] + in[1]) * 0.5, (in[0] - in[1]) * 0.5 };
    const loud = d.loudest(in);
    s.level += (loud - s.level) * if (loud > s.level) s.attack else s.release;
    // Around a middling level the knob does nothing.
    const moved = d.linear(cv * 24 + s.follow * std.math.clamp(d.decibels(s.level) + 18, -24, 18));
    const parts = s.split.tick(&s.setup, x);
    var y = both(0);
    for (&s.twices, parts, &s.drives, s.goals, s.burns) |*t, part, *drive, goal, burns| {
        drive.* += (goal - drive.*) * 0.002;
        y += if (burns or cv > 0) t.run(part, Bend{ .shape = s.shape, .drive = std.math.clamp(drive.* * moved, 1, 400) }, bent) else t.run(part, {}, plain);
    }
    if (s.sides != 0) {
        // The other half goes through its bands unbent, and stays in step.
        const kept = s.other.tick(s, x);
        const both_ways: [2]f32 = if (s.sides == 1) .{ y[0], kept[1] } else .{ kept[0], y[1] };
        y = .{ both_ways[0] + both_ways[1], both_ways[0] - both_ways[1] };
    }
    s.steady += (y - s.steady) * both(s.creep);
    return (y - s.steady) * both(s.out);
}
pub fn dry(s: *const Wildfire, _: Pair) Pair {
    return s.past.tap(d.Twice.delay);
}
pub fn behind(_: Reader(info.params), _: f32) u32 {
    return d.Twice.delay;
}
