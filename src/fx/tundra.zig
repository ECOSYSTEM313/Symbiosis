//! Spectral Comp: a compressor for each of a thousand narrow bands. **Line** holds them
//! against a slope that you set, presses what stands over it and lifts what lies
//! under it. **Own balance** learns how loud each band usually is in this sound and
//! keeps it there, so that a mix stays even while it changes. **Side's sound**
//! learns the balance of another sound and gives it to this one. What it has
//! learnt stays when that sound ends.
const std = @import("std");
const d = @import("dsp.zig");
const spectrum = @import("spectrum.zig");
const Pair = d.Pair;
const both = d.both;
const Clock = d.Clock;
const Reader = d.Reader;
const Tundra = @This();
const bins = spectrum.bins;

pub const info = d.Info{ .name = "Spectral Comp", .what = "Spectral comp", .words = "spectral compressor tonal balance stabilizer match eq reference mastering upward ott soothe gullfoss", .side = "Side", .env = "Reduce", .mix = 100, .params = &.{
    d.choice("MODE", &.{ "Line", "Own balance", "Side's sound" }, 0), d.knob("AMOUNT", 100),
    d.tenths("LINE DB", -900, 0, -360),                               d.tenths("TILT", -120, 30, -45),
    d.fine("RATIO", 10, 200, 30),                                     d.knob("LIFT", 0),
    d.tenths("ROOM DB", 0, 240, 20),                                  d.tenths("MOST DB", 10, 360, 120),
    d.knob("SHARP", 40),                                              d.curved("ATTACK", 5, 500, 20),
    d.curved("RELEASE", 20, 4000, 200),                               d.tenths("LEARN S", 5, 600, 60),
    d.curved("FROM HZ", 20, 5000, 30),                                d.curved("TO HZ", 500, 20000, 18000),
    d.tenths("GAIN DB", -240, 240, 0),
} };

/// How loud each band of a sound is over a longer while.
const Habit = struct {
    mean: [bins]f32 = @splat(-120),
    count: f32 = 0,
    fn learn(h: *Habit, now: *const [bins]f32, slow: f32) void {
        var top: f32 = -200;
        for (now) |l| top = @max(top, l);
        // A pause says nothing.
        if (top < -65) return;
        h.count += 1;
        const share = @max(slow, 1 / h.count);
        for (&h.mean, now) |*m, l| m.* += (@max(-110, l) - m.*) * share;
    }
    fn middle(h: *const Habit, from: usize, to: usize) f32 {
        var sum: f32 = 0;
        var all: f32 = 0;
        // Every octave counts the same.
        for (from..@max(from, to) + 1) |k| {
            const w = 1 / @as(f32, @floatFromInt(@max(1, k)));
            sum += h.mean[k] * w;
            all += w;
        }
        return sum / all;
    }
};

stream: *spectrum.Stream,
mode: usize = 0,
sided: bool = false,
amount: f32 = 1,
line: [bins]f32 = @splat(0),
made: [3]f32 = @splat(0),
slope: f32 = 0,
lift: f32 = 0,
room: f32 = 0,
most: f32 = 0,
reach: f32 = 1.2,
attack: f32 = 1,
release: f32 = 1,
learn: f32 = 0,
from: usize = 0,
to: usize = 0,
gain: f32 = 1,
own: Habit = .{},
other: Habit = .{},
/// What each band is changed by, in dB.
moves: [bins]f32 = @splat(0),
env: f32 = 0,

pub fn init(alloc: std.mem.Allocator, _: f32) !Tundra {
    return .{ .stream = try .create(alloc) };
}
pub fn deinit(s: *Tundra, alloc: std.mem.Allocator) void {
    alloc.destroy(s.stream);
}
pub fn begin(s: *Tundra, p: Reader(info.params), c: *const Clock) void {
    s.mode = p.pick("MODE");
    s.sided = c.sided;
    s.amount = p.part("AMOUNT");
    const want = [3]f32{ p.get("LINE DB"), p.get("TILT"), c.rate };
    if (!std.mem.eql(f32, &want, &s.made)) {
        s.made = want;
        for (&s.line, 0..) |*l, k| l.* = want[0] + want[1] * std.math.log2(@max(20, spectrum.hertz(k, c.rate)) / 1000);
    }
    s.slope = 1 - 1 / p.get("RATIO");
    s.lift = p.part("LIFT");
    s.room = p.get("ROOM DB");
    s.most = p.get("MOST DB");
    // From half an octave to a tenth of one.
    s.reach = @exp2(0.5 - 0.4 * p.part("SHARP"));
    s.attack = d.reach(p.get("ATTACK"), c.rate / spectrum.hop);
    s.release = d.reach(p.get("RELEASE"), c.rate / spectrum.hop);
    s.learn = d.reach(p.get("LEARN S") * 1000, c.rate / spectrum.hop);
    s.from = spectrum.binOf(p.get("FROM HZ"), c.rate);
    s.to = @max(s.from, spectrum.binOf(p.get("TO HZ"), c.rate));
    s.gain = p.gain("GAIN DB");
}
fn levels(b: *const spectrum.Bins, reach: f32, out: *[bins]f32) void {
    var power: [bins]f32 = undefined;
    for (&power, 0..) |*y, k| y.* = @reduce(.Add, b.re[k] * b.re[k] + b.im[k] * b.im[k]) * (0.5 / (spectrum.full * spectrum.full));
    var even: [bins]f32 = undefined;
    // The mean of the power around, so that the gaps between tones are no holes.
    spectrum.around(&power, reach, &even);
    for (out, even) |*y, p| y.* = @log(p + 1e-12) * (10.0 / std.math.ln10);
}
fn change(s: *Tundra, main: *spectrum.Bins, side: *const spectrum.Bins) void {
    var now: [bins]f32 = undefined;
    levels(main, s.reach, &now);
    var wants: [bins]f32 = @splat(0);
    switch (s.mode) {
        0, 1 => {
            const against = if (s.mode == 0) &s.line else &s.own.mean;
            for (s.from..s.to + 1) |k| {
                const off = now[k] - against[k];
                const over = @max(0, off - s.room);
                // What is nearly silent is not lifted, or it would be noise.
                const under = @max(0, -off - s.room) * std.math.clamp((now[k] + 100) / 24, 0, 1);
                wants[k] = std.math.clamp(under * s.lift * 0.8 - over * s.slope, -s.most, s.most);
            }
            if (s.mode == 1) s.own.learn(&now, s.learn);
        },
        else => {
            s.own.learn(&now, s.learn);
            if (s.sided) {
                var there: [bins]f32 = undefined;
                levels(side, s.reach, &there);
                s.other.learn(&there, s.learn);
            }
            if (s.own.count > 0 and s.other.count > 0) {
                const here = s.own.middle(s.from, s.to);
                const goal = s.other.middle(s.from, s.to);
                for (s.from..s.to + 1) |k| wants[k] = std.math.clamp((s.other.mean[k] - goal) - (s.own.mean[k] - here), -s.most, s.most);
            }
        },
    }
    var deepest: f32 = 0;
    for (&s.moves, wants, 0..) |*m, w, k| {
        const want = w * s.amount;
        m.* += (want - m.*) * if (want < m.*) s.attack else s.release;
        if (@abs(m.*) < 0.001) m.* = 0;
        deepest = @max(deepest, -m.*);
        const g = both(d.linear(m.*) * s.gain);
        main.re[k] *= g;
        main.im[k] *= g;
    }
    s.env = @min(1, deepest / 24);
}
pub fn tick(s: *Tundra, x: Pair, side: Pair, _: f32) Pair {
    return s.stream.tick(x, side, s.mode == 2 and s.sided, s, change);
}
pub fn dry(s: *const Tundra, _: Pair) Pair {
    return s.stream.dry();
}
pub fn behind(_: Reader(info.params), _: f32) u32 {
    return spectrum.delay;
}
