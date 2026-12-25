//! Oscillators of five kinds of synthesizers, one voice each. All of them make
//! a ramp and shape the other waves from it, so that steps and corners always
//! fall on the same moments of the cycle. Their waves run from -1 to 1, and
//! backwards if the pitch is below nothing.
const std = @import("std");
const m = @import("math.zig");
const Joint = @import("joint.zig");
const Vco = @This();

pub const Model = enum {
    /// Curtis' CEM3340: a triangle between two thresholds, folded to a ramp.
    curtis,
    /// The Junos: a crystal is counted down to the pitch, and each count sets
    /// an integrator back. Nothing drifts, but only whole counts exist.
    juno,
    /// The TB-303: a ramp that falls, with a rounded top. One transistor makes
    /// the square from it, sharp where the ramp jumps and slower in between.
    acid,
    /// Single transistors as in Korg's MS series: the ramp may bend, and the
    /// triangle is the ramp folded in the middle.
    ramp,
    /// Moog's, as in the 921 and the Minimoog. A transistor follows the ramp
    /// upside down until it has no room left, and then goes up with it. So the
    /// triangle is at its highest where the ramp jumps.
    moog,
};
/// What the divider hands on: half the pitch, a quarter of it, or a quarter
/// with narrow pulses.
pub const Sub = enum { octave, two, narrow };
/// What happens when another oscillator comes around.
pub const Sync = enum {
    /// The cycle begins again, wherever it was.
    hard,
    /// Only if it was about to begin again anyway, as in the SSM2030 and its
    /// successors. It locks on to pitches that are nearly there.
    soft,
    /// The triangle turns around, as at the CEM3340's own jack for this. Nothing
    /// jumps in it, so that it stays softer.
    turn,
};
/// The last part of the cycle, where a soft push is enough. The sheet of the
/// SSM2033 gives it with the resistor that it draws.
const soon = 0.098;
/// The waves in the order of `Out`. Moog's have no divider, and give a sine in
/// place of what it would make.
pub const Wave = enum { saw, pulse, triangle, sub };
pub const Out = [std.enums.values(Wave).len]f32;
pub const Setup = struct {
    model: Model = .curtis,
    sub: Sub = .octave,
    /// How far the ramp bends, from 0 to 0.9.
    bend: f32 = 0,
    /// How much of the saw is round at both ends, as measured at a Voyager, from
    /// 0 to 1.
    round: f32 = 0,
    /// How far the parts are from what is printed on them, from 0 to 1.
    age: f32 = 0,
    /// The clock that a Juno counts, in counts per second. Its counter has 16
    /// bits, so lower ranges need a slower one.
    clock: f64 = 2e6,
    sync: Sync = .hard,
    /// Where in the cycle a hard one puts it.
    start: f64 = 0,
    /// Seconds that a ramp takes to fall back. High notes get flat from it.
    fall: f64 = 0,
};
/// Share of the 303's ramp whose top is rounded, and how much of it goes.
const round_from = 0.6;
const round_by = 1.5;
const round_mean = round_by * (1 - round_from) * (1 - round_from) * (1 - round_from) / 6.0;
/// Where its transistor lets go, and over which part of the cycle.
const square_at = 0.46;
const square_way = 0.03;

phase: f64 = 0,
/// Cycles per sample of the cycle that runs. A counter cannot be changed on its way.
running: f64 = 0,
/// The output of the comparator, and where in the cycle it last went low.
high: bool = true,
edge: f64 = 0.5,
first: bool = false,
second: bool = false,
joints: [std.enums.values(Wave).len]Joint = @splat(.{}),
random: m.Random = .{ .state = 1 },
/// This one's own error, in octaves, and what the temperature adds.
own: f64 = 0,
drift: f64 = 0,
clock: u32 = 0,
fresh: bool = true,

pub const prepare = Joint.prepare;
pub fn init(seed: u32) Vco {
    var o = Vco{ .random = .init(seed) };
    o.own = o.random.bipolar();
    o.phase = 0.5 + 0.5 * o.random.bipolar();
    return o;
}
/// How far the pitch is off, in octaves. Some cents at the most, which wander
/// by two or so over some seconds.
pub fn wander(o: *Vco, s: *const Setup, rate: f64) f64 {
    if (s.model == .juno or s.age == 0) return 0;
    if (o.clock % 64 == 0) {
        const way = 64 / rate / 4;
        o.drift += o.random.bipolar() * 0.0017 * @sqrt(6 * way) - o.drift * way;
    }
    o.clock +%= 1;
    return (o.own * 0.004 + o.drift) * s.age;
}

/// The ramp at some point of the cycle, and its way per cycle there.
fn ramp(s: *const Setup, p: f64) f64 {
    return p + s.bend * p * (1 - p);
}
fn pace(s: *const Setup, p: f64) f64 {
    return 1 + s.bend * (1 - 2 * p);
}
/// Where in the cycle the ramp gets to this height.
fn reached(s: *const Setup, height: f64) f64 {
    const c: f64 = s.bend;
    if (c < 1e-6) return height;
    const b = 1 + c;
    return (b - @sqrt(@max(0, b * b - 4 * c * height))) / (2 * c);
}
const Point = struct { value: f64, slope: f64 };
/// The waves without joints: their value, and their way per cycle.
fn at(o: *const Vco, s: *const Setup, comptime wave: Wave, p: f64) Point {
    switch (wave) {
        .saw => {
            if (s.model == .acid) {
                const r = 1 - 2 * p;
                const over = @max(0, r - round_from);
                return .{ .value = r - round_by * over * over + round_mean, .slope = -2 + 4 * round_by * over };
            }
            if (s.round > 0) {
                const u = std.math.pi * p;
                const r: f64 = s.round;
                return .{ .value = (1 - r) * (2 * p - 1) - r * @cos(u), .slope = (1 - r) * 2 + r * std.math.pi * @sin(u) };
            }
            return .{ .value = 2 * ramp(s, p) - 1 - s.bend / 3.0, .slope = 2 * pace(s, p) };
        },
        .triangle => {
            const r = 2 * ramp(s, p) - 1;
            const way = 4 * pace(s, p);
            const point = Point{ .value = 1 - 2 * @abs(r), .slope = if (r < 0) way else -way };
            return if (s.model == .moog) .{ .value = -point.value, .slope = -point.slope } else point;
        },
        .pulse => {
            if (s.model == .acid) {
                const x = (square_at - p) * 2 / square_way;
                return .{ .value = std.math.clamp(x, -1, 1) - (2 * square_at - 1), .slope = if (@abs(x) < 1) -2.0 / square_way else 0 };
            }
            // Without the voltage that stays, which a capacitor would keep back.
            return .{ .value = (if (o.high) @as(f64, 1) else -1) - (2 * o.edge - 1), .slope = 0 };
        },
        .sub => return if (s.model == .moog) sine(o.at(s, .triangle, p)) else .{ .value = o.low(s), .slope = 0 },
    }
}
/// The 921 puts its triangle into a pair of transistors that cannot follow it up
/// to its points. Trimmed as well as it goes, a hundredth is left of the
/// overtones.
fn sine(triangle: Point) Point {
    const y = m.tanh(sine_drive * triangle.value);
    return .{ .value = y / sine_first, .slope = (1 - y * y) * sine_drive / sine_first * triangle.slope };
}
const sine_drive = 1.4;
/// The first partial of what comes out.
const sine_first = 0.8574;
/// How much is left of the triangle's corners.
const sine_corner = 0.3530;
fn low(o: *const Vco, s: *const Setup) f64 {
    return switch (s.sub) {
        .octave => if (o.first) 1 else -1,
        .two => if (o.second) 1 else -1,
        .narrow => if (o.first and o.second) 1.5 else -0.5,
    };
}
/// Puts a joint where a wave went from one point to another.
fn join(o: *Vco, comptime wave: Wave, from: Point, to: Point, since: f64) void {
    const j = &o.joints[@backingInt(wave)];
    if (from.value != to.value) j.step(@floatCast(to.value - from.value), @floatCast(since));
    if (from.slope != to.slope) j.corner(@floatCast((to.slope - from.slope) * o.running), @floatCast(since));
}
/// The ramp jumps from one point of its cycle to another. If that ends the
/// cycle, the divider counts it.
fn jump(o: *Vco, s: *const Setup, from: f64, to: f64, ends: bool, since: f64) void {
    const waves = comptime std.enums.values(Wave);
    var old: [waves.len]Point = undefined;
    inline for (waves, &old) |w, *x| x.* = o.at(s, w, from);
    o.high = to < o.edge;
    if (ends) {
        o.first = !o.first;
        if (o.first) o.second = !o.second;
    }
    inline for (waves, old) |w, x| o.join(w, x, o.at(s, w, to), since);
    o.phase = to;
}
/// Follows the wave over a part of a sample that ends `after` before its end,
/// up to the end of the cycle at the most, or to its start if it runs backwards.
/// Tells what is left of the part.
fn follow(o: *Vco, s: *const Setup, part: f64, after: f64, edge: f64) f64 {
    if (part <= 0) return 0;
    const from = o.phase;
    const way = o.running * part;
    const end: f64 = if (way < 0) 0 else 1;
    const wraps = if (way < 0) from + way <= 0 else from + way >= 1;
    const to = if (wraps) end else from + way;
    // Rounding must not leave a crumb behind, which would never get used up.
    const share = if (wraps) std.math.clamp((end - from) / way, 0, 1) else 1;
    const left = part * (1 - share);
    // How long ago something happened that lies so far along the way.
    const ago = struct {
        fn f(x: f64, p: f64, w: f64, a: f64) f64 {
            return p * (1 - x / w) + a;
        }
    }.f;
    if (s.model == .acid) {
        inline for (.{ square_at - square_way / 2.0, square_at + square_way / 2.0 }, .{ -2.0 / square_way, 2.0 / square_way }) |where, turn| {
            if (from < where and to >= where) o.joints[@backingInt(Wave.pulse)].corner(@floatCast(turn * o.running), @floatCast(ago(where - from, part, way, after)));
        }
    } else {
        // The reference of the comparator moves too, evenly over the part.
        const old = o.edge;
        const new = old + (edge - old) * share;
        const a = from - old;
        const b = to - new;
        o.edge = new;
        if (o.high != (b < 0)) {
            const x = if ((a < 0) != (b < 0)) a / (a - b) else 0;
            o.high = !o.high;
            o.joints[@backingInt(Wave.pulse)].step(if (o.high) 2 else -2, @floatCast(ago(x * (to - from), part, way, after)));
        }
    }
    const middle = reached(s, 0.5);
    if ((from < middle) != (to < middle)) {
        const turn = 8 * pace(s, middle) * @abs(o.running);
        const since: f32 = @floatCast(ago(middle - from, part, way, after));
        o.joints[@backingInt(Wave.triangle)].corner(@floatCast(if (s.model == .moog) turn else -turn), since);
        if (s.model == .moog) o.joints[@backingInt(Wave.sub)].corner(@floatCast(turn * sine_corner), since);
    }
    o.phase = to;
    if (wraps) o.jump(s, end, 1 - end, true, left + after);
    return left;
}
/// One sample. `cycles` is the pitch in cycles per sample, `width` where the
/// ramp is as the pulse ends, and `reset` how long ago another oscillator came
/// around, as a share of a sample.
pub fn tick(o: *Vco, s: *const Setup, cycles: f64, width: f32, reset: ?f64, rate: f64) Out {
    var wanted = std.math.clamp(@abs(cycles), 1e-7, 0.45);
    wanted /= 1 + wanted * rate * s.fall;
    if (cycles < 0) wanted = -wanted;
    if (s.model == .juno) wanted = @min(0.45, s.clock / rate / @round(std.math.clamp(s.clock / rate / @abs(wanted), 1, 65535)));
    // Parts of a pulse that are shorter than this would only click.
    const edge = std.math.clamp(reached(s, width), 0.01, 0.99);
    if (o.fresh) {
        o.fresh = false;
        o.running = wanted;
        o.edge = edge;
        o.high = o.phase < edge;
    }
    if (s.model != .juno) o.running = wanted;
    var part: f64 = 1;
    if (reset) |since| {
        const before = std.math.clamp(1 - since, 0, 1);
        part = before;
        while (part > 0) {
            part = o.follow(s, part, 1 - before, o.edge);
            if (part > 0) o.running = wanted;
        }
        switch (s.sync) {
            .hard => o.jump(s, o.phase, s.start, true, 1 - before),
            .soft => if (o.phase > 1 - soon) o.jump(s, o.phase, 0, true, 1 - before),
            .turn => o.jump(s, o.phase, 1 - o.phase, false, 1 - before),
        }
        o.running = wanted;
        part = 1 - before;
    }
    while (part > 0) {
        part = o.follow(s, part, 0, edge);
        if (part > 0) o.running = wanted;
    }
    var out: Out = undefined;
    inline for (comptime std.enums.values(Wave), &out) |w, *y| y.* = o.joints[@backingInt(w)].next(@floatCast(o.at(s, w, o.phase).value));
    return out;
}

/// The wave between triangle and saw that the Minimoog adds up from both, over
/// 10k and 47k. Two volts are one, as in all of its waves.
pub fn shark(saw: f32, triangle: f32) f32 {
    return 0.1685 * saw + 0.7065 * triangle;
}
