//! Cistern: the tank of two halves that feed each other, as Jon Dattorro wrote
//! it down in 1997 ("Effect design, part 1", J. Audio Eng. Soc. 45). The early
//! digital reverbs sounded as they did partly through their converters, so it can
//! also run at their sample rates and word lengths.
const std = @import("std");
const d = @import("dsp.zig");
const Pair = d.Pair;
const Info = d.Info;
const Clock = d.Clock;
const Reader = d.Reader;
const both = d.both;
const Cistern = @This();

/// The sample rate at which the lengths in the paper are counted.
const paper = 29761.0;
/// The most SIZE can stretch them, and the fastest host.
const widest = 1.6;
const fastest = 192000.0;

/// One channel of the past.
const Tape = struct {
    data: []f32,
    head: usize = 0,
    fn init(alloc: std.mem.Allocator, frames: f32) !Tape {
        const data = try alloc.alloc(f32, try std.math.ceilPowerOfTwo(usize, @as(usize, @intFromFloat(frames)) + 4));
        @memset(data, 0);
        return .{ .data = data };
    }
    fn push(t: *Tape, x: f32) void {
        t.data[t.head] = x;
        t.head = (t.head + 1) & (t.data.len - 1);
    }
    /// What was pushed `frames` ago, the last one being 1.
    fn tap(t: *const Tape, frames: f32) f32 {
        const at = std.math.clamp(frames, 1, @as(f32, @floatFromInt(t.data.len - 3)));
        const whole: usize = @intFromFloat(at);
        const a = t.data[(t.head -% whole) & (t.data.len - 1)];
        const b = t.data[(t.head -% whole -% 1) & (t.data.len - 1)];
        return a + (b - a) * (at - @floor(at));
    }
    /// An all-pass with this delay and this much feedback.
    fn pass(t: *Tape, x: f32, frames: f32, g: f32) f32 {
        const old = t.tap(frames);
        const new = x - g * old;
        t.push(new);
        return old + g * new;
    }
};

/// The delays of the figure in the paper, in frames at its rate.
const Name = enum { in1, in2, in3, in4, mod_left, one_left, pass_left, two_left, mod_right, one_right, pass_right, two_right };
const lengths = std.EnumArray(Name, f32).init(.{
    .in1 = 142,
    .in2 = 107,
    .in3 = 379,
    .in4 = 277,
    .mod_left = 672,
    .one_left = 4453,
    .pass_left = 1800,
    .two_left = 3720,
    .mod_right = 908,
    .one_right = 4217,
    .pass_right = 2656,
    .two_right = 3163,
});
/// The seven places that each side is heard at, and how.
const Tap = struct { Name, f32, f32 };
const heard = [2][7]Tap{
    .{ .{ .one_right, 266, 1 }, .{ .one_right, 2974, 1 }, .{ .pass_right, 1913, -1 }, .{ .two_right, 1996, 1 }, .{ .one_left, 1990, -1 }, .{ .pass_left, 187, -1 }, .{ .two_left, 1066, -1 } },
    .{ .{ .one_left, 353, 1 }, .{ .one_left, 3627, 1 }, .{ .pass_left, 1228, -1 }, .{ .two_left, 2673, 1 }, .{ .one_right, 2111, -1 }, .{ .pass_right, 335, -1 }, .{ .two_right, 121, -1 } },
};

pub const eras = [_][]const u8{ "Modern", "1980s", "1970s" };
pub const info = Info{ .name = "Cistern", .what = "Vintage tank", .words = "reverb diffusion plate hall digital vintage tank", .cv = "Decay", .mix = 30, .params = &.{
    d.fine("DECAY S", 2, 300, 22),
    d.range("SIZE", 40, 160, 100),
    d.range("PRE MS", 0, 200, 10),
    d.curved("BANDW HZ", 1000, 20000, 10000),
    d.curved("DAMP HZ", 500, 20000, 6000),
    d.knob("DIFF IN", 75),
    d.knob("DIFFUSE", 70),
    d.knob("MOD", 30),
    d.Param{ .name = "RATE HZ", .min = 5, .max = 500, .initial = 100, .log = true, .digits = 2 },
    d.choice("ERA", &eras, 1),
    d.curved("LOW CUT", 20, 1000, 30),
    d.range("WIDTH", 0, 200, 100),
    d.toggle("FREEZE", false),
} };

tapes: std.EnumArray(Name, Tape),
before: d.Line,
/// The sample rate inside, and how far it gets per frame outside.
inside: f32 = paper,
ratio: f32 = 1,
phase: f32 = 0,
era: usize = 0,
last_in: f32 = 0,
/// The last two frames that came out, between which the output lies.
out: [2]Pair = @splat(both(0)),
/// What each half hands to the other.
cross: [2]f32 = @splat(0),
damped: [2]f32 = @splat(0),
dull: f32 = 0,
/// How far the delays are stretched, on its way to what SIZE says.
size: f32 = 0,
goal: f32 = 1,
glide: f32 = 1,
late: f32 = 0,
band: f32 = 1,
damp: f32 = 1,
diffuse: [2]f32 = @splat(0),
tail: f32 = 0,
second: f32 = 0,
seconds: f32 = 2,
decay: f32 = 0.5,
bend: f32 = 0,
excursion: f32 = 0,
wave: [2]f32 = .{ 0, 1 },
turn: [2]f32 = .{ 0, 1 },
frozen: bool = false,
width: f32 = 1,
/// Against aliasing, before the lower rate and after it.
guard: [2]d.Svf = @splat(.{}),
smooth: [2]d.Svf = @splat(.{}),
guard_setup: d.Svf.Setup = .{},
low: d.Svf = .{},
low_setup: d.Svf.Setup = .{},

pub fn init(alloc: std.mem.Allocator, rate: f32) !Cistern {
    const top = @min(rate, fastest);
    var tapes: std.EnumArray(Name, Tape) = undefined;
    var got: usize = 0;
    errdefer for (tapes.values[0..got]) |t| alloc.free(t.data);
    for (&tapes.values, lengths.values) |*t, len| {
        t.* = try .init(alloc, len * widest * top / paper + 40);
        got += 1;
    }
    return .{ .tapes = tapes, .before = try .init(alloc, top * 0.21) };
}
pub fn deinit(s: *Cistern, alloc: std.mem.Allocator) void {
    for (s.tapes.values) |t| alloc.free(t.data);
    s.before.deinit(alloc);
}
/// The gain that each half of the tank has twice, so that the tail is 60 dB down
/// after so many seconds.
fn gainFor(seconds: f32, size: f32) f32 {
    var half: f32 = 0;
    for ([_]Name{ .mod_left, .one_left, .pass_left, .two_left, .mod_right, .one_right, .pass_right, .two_right }) |x| half += lengths.get(x);
    return @min(0.9999, std.math.pow(f32, 10, -1.5 * half / 2 * size / paper / seconds));
}
pub fn begin(s: *Cistern, p: Reader(info.params), c: *const Clock) void {
    s.era = p.pick("ERA");
    const top = @min(c.rate, fastest);
    s.inside = switch (s.era) {
        0 => top,
        1 => @min(top, paper),
        else => @min(top, 20000),
    };
    s.ratio = s.inside / c.rate;
    s.goal = p.part("SIZE");
    if (s.size == 0) s.size = s.goal;
    s.glide = d.reach(150, s.inside);
    s.seconds = p.get("DECAY S");
    s.frozen = p.on("FREEZE");
    s.work();
    s.late = p.get("PRE MS") * c.rate / 1000;
    s.band = d.corner(p.get("BANDW HZ"), s.inside);
    s.damp = if (d.open(p.get("DAMP HZ"))) 1 else d.corner(p.get("DAMP HZ"), s.inside);
    s.diffuse = .{ 0.75 * p.part("DIFF IN"), 0.625 * p.part("DIFF IN") };
    s.tail = 0.75 * p.part("DIFFUSE");
    s.excursion = p.part("MOD") * 24 * s.inside / paper;
    const angle = std.math.tau * p.get("RATE HZ") / s.inside;
    s.turn = .{ @sin(angle), @cos(angle) };
    const length = @sqrt(s.wave[0] * s.wave[0] + s.wave[1] * s.wave[1]);
    s.wave = .{ s.wave[0] / length, s.wave[1] / length };
    s.width = p.part("WIDTH");
    s.guard_setup = if (s.ratio < 0.999) .init(.low, s.inside * 0.45, std.math.sqrt1_2, 0, c.rate) else .{};
    s.low_setup = .init(.high, p.get("LOW CUT"), std.math.sqrt1_2, 0, c.rate);
}
fn work(s: *Cistern) void {
    s.decay = gainFor(s.seconds * @exp2(s.bend * 2), s.goal);
    // The paper's rule for the second all-pass of each half.
    s.second = std.math.clamp(s.decay + 0.15, 0.25, 0.5);
}
/// The word length of the converter that writes into the tank.
fn converted(s: *const Cistern, x: f32) f32 {
    switch (s.era) {
        0 => return x,
        1 => return @round(std.math.clamp(x, -1, 1) * 32767) / 32767,
        else => {
            // Twelve bits behind a gain of 1, 2, 4 or 8, whichever still fits.
            var gain: f32 = 1;
            while (gain < 8 and @abs(x) * gain * 2 < 1) gain *= 2;
            return @round(std.math.clamp(x * gain, -1, 1) * 2047) / 2047 / gain;
        },
    }
}
/// One frame at the rate inside.
fn step(s: *Cistern, in: f32) Pair {
    s.size += (s.goal - s.size) * s.glide;
    const scale = s.size * s.inside / paper;
    const Frames = struct {
        scale: f32,
        fn of(f: @This(), name: Name) f32 {
            return @max(1, lengths.get(name) * f.scale);
        }
    };
    const f = Frames{ .scale = scale };
    s.dull += (in - s.dull) * s.band;
    var x = if (s.frozen) 0 else s.converted(s.dull);
    x = s.tapes.getPtr(.in1).pass(x, f.of(.in1), s.diffuse[0]);
    x = s.tapes.getPtr(.in2).pass(x, f.of(.in2), s.diffuse[0]);
    x = s.tapes.getPtr(.in3).pass(x, f.of(.in3), s.diffuse[1]);
    x = s.tapes.getPtr(.in4).pass(x, f.of(.in4), s.diffuse[1]);

    const sine = s.wave[0];
    s.wave = .{ sine * s.turn[1] + s.wave[1] * s.turn[0], s.wave[1] * s.turn[1] - sine * s.turn[0] };
    const decay: f32 = if (s.frozen) 1 else s.decay;
    const damp: f32 = if (s.frozen) 1 else s.damp;
    const names = [2][4]Name{ .{ .mod_left, .one_left, .pass_left, .two_left }, .{ .mod_right, .one_right, .pass_right, .two_right } };
    var next: [2]f32 = undefined;
    for (names, 0..) |half, side| {
        const sway = (if (side == 0) s.wave[0] else s.wave[1]) * if (s.frozen) 0 else s.excursion;
        var y = x + s.cross[1 - side] * decay;
        y = s.tapes.getPtr(half[0]).pass(y, f.of(half[0]) + sway, -s.tail);
        const far = s.tapes.getPtr(half[1]).tap(f.of(half[1]));
        s.tapes.getPtr(half[1]).push(y);
        s.damped[side] += (far - s.damped[side]) * damp;
        y = s.tapes.getPtr(half[2]).pass(s.damped[side] * decay, f.of(half[2]), s.second);
        next[side] = s.tapes.getPtr(half[3]).tap(f.of(half[3]));
        s.tapes.getPtr(half[3]).push(y);
    }
    s.cross = next;
    var out: [2]f32 = @splat(0);
    for (0..2) |side| {
        for (heard[side]) |t| out[side] += s.tapes.getPtrConst(t[0]).tap(t[1] * scale) * t[2];
    }
    return @as(Pair, out) * both(0.6);
}
pub fn tick(s: *Cistern, in: Pair, _: Pair, cv: f32) Pair {
    if (cv != s.bend) {
        s.bend = cv;
        s.work();
    }
    s.before.push(s.low.tick(&s.low_setup, in));
    var x = s.before.read(s.late);
    x = s.guard[1].tick(&s.guard_setup, s.guard[0].tick(&s.guard_setup, x));
    const mono = (x[0] + x[1]) * 0.5;
    s.phase += s.ratio;
    if (s.phase >= 1) {
        s.phase -= 1;
        // The moment of the frame inside lies between the last two outside.
        const share = 1 - s.phase / s.ratio;
        const at = s.last_in + (mono - s.last_in) * std.math.clamp(share, 0, 1);
        s.out = .{ s.out[1], s.step(at) };
    }
    s.last_in = mono;
    var y = if (s.ratio < 0.999) s.out[0] + (s.out[1] - s.out[0]) * both(s.phase) else s.out[1];
    y = s.smooth[1].tick(&s.guard_setup, s.smooth[0].tick(&s.guard_setup, y));
    return d.widen(y, s.width);
}
