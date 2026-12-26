//! Caterpillar: up to sixteen steps that you draw, and that move the level, a
//! filter, the place or the drive of a sound in time with the song. So it pumps
//! without a kick, cuts a pad into pieces, or plays a filter. **Steps** sends the
//! same curve as CV, which makes it a sequencer for anything else.
const std = @import("std");
const d = @import("dsp.zig");
const Pair = d.Pair;
const both = d.both;
const Clock = d.Clock;
const Reader = d.Reader;
const Caterpillar = @This();

pub const most = 16;
/// Where the drawn steps begin among the settings, and which one says how many
/// of them there are.
pub const first = 7;
pub const count = 2;
const usual = [most]i32{ 0, 45, 85, 100, 0, 45, 85, 100, 0, 45, 85, 100, 0, 45, 85, 100 };

pub const info = d.Info{ .name = "Caterpillar", .what = "Drawn steps", .words = "trance gate step sequencer lfo shaper volume pump sidechain tremolo curve draw rhythm cv", .cv = "Amount", .env = "Steps", .mix = 100, .params = &([_]d.Param{
    d.choice("MOVES", &.{ "Level", "Low pass", "High pass", "Pan", "Drive", "Only CV" }, 0), d.choice("STEP", &d.length_names, 2),
    d.range("STEPS", 1, most, most),                                                         d.knob("AMOUNT", 100),
    d.knob("GLIDE", 40),                                                                     d.range("SWING", 0, 75, 0),
    d.knob("RESO", 20),
} ++ blk: {
    var a: [most]d.Param = undefined;
    for (&a, usual, 1..) |*x, v, n| x.* = .{ .name = std.fmt.comptimePrint("S {d}", .{n}), .initial = v, .hidden = true };
    break :blk a;
}) };

moves: usize = 0,
span: f64 = 0.25,
steps: usize = most,
amount: f32 = 1,
glide: f32 = 0,
swing: f64 = 0,
values: [most]f32 = @splat(0),
beats: f64 = 0,
step: f64 = 0,
value: f32 = -1,
near: f32 = 1,
low_damp: f32 = 1,
filters: [2]d.Svf = @splat(.{}),
rate: f32 = 48000,
env: f32 = 0,
/// Which step is on, for the panel.
shown: std.atomic.Value(u32) = .init(0),

pub fn begin(s: *Caterpillar, p: Reader(info.params), c: *const Clock) void {
    s.moves = p.pick("MOVES");
    s.span = d.lengths[p.pick("STEP")];
    s.steps = p.pick("STEPS");
    s.amount = p.part("AMOUNT");
    s.glide = p.part("GLIDE");
    s.swing = p.part("SWING") * 0.5;
    for (&s.values, p.v[first..][0..most]) |*v, x| v.* = x * 0.01;
    s.step = c.tempo / 60 / c.rate;
    if (c.playing) s.beats = c.position;
    s.shown.store(@intCast(@mod(@as(i64, @intFromFloat(@floor(s.beats / s.span))), @as(i64, @intCast(s.steps)))), .monotonic);
    s.near = d.reach(0.7, c.rate);
    s.low_damp = 0.6 + 7 * p.part("RESO") * p.part("RESO");
    s.rate = c.rate;
}
/// How high the curve stands at a place, counted in steps.
pub fn curve(values: *const [most]f32, steps: usize, glide: f32, swing: f64, place: f64) f32 {
    const whole = @floor(place);
    var at: i64 = @intFromFloat(whole);
    var into = place - whole;
    // Every second step comes late, and the one before it lasts longer.
    if (@mod(at, 2) == 1) {
        if (into < swing) {
            at -= 1;
            into = 1;
        } else into = (into - swing) / (1 - swing);
    }
    const n: i64 = @intCast(steps);
    const now = values[@intCast(@mod(at, n))];
    const was = values[@intCast(@mod(at - 1, n))];
    if (glide <= 0 or into >= glide) return now;
    const x: f32 = @floatCast(into / glide);
    return was + (now - was) * x;
}
pub fn tick(s: *Caterpillar, x: Pair, _: Pair, cv: f32) Pair {
    const want = curve(&s.values, s.steps, s.glide, s.swing, s.beats / s.span);
    s.beats += s.step;
    if (s.value < 0) s.value = want;
    s.value += (want - s.value) * s.near;
    s.env = s.value;
    const amount = std.math.clamp(s.amount + cv, 0, 1);
    const off = (1 - s.value) * amount;
    switch (s.moves) {
        0 => return x * both((1 - off) * (1 - off)),
        1, 2 => {
            // A closed low pass leaves 60 Hz, and a closed high pass leaves 8 kHz.
            const setup = if (s.moves == 1) d.Svf.Setup.init(.low, 20000 * @exp2(-8.4 * off), s.low_damp, 0, s.rate) else d.Svf.Setup.init(.high, 20 * @exp2(8.6 * off), s.low_damp, 0, s.rate);
            const y = s.filters[0].tick(&setup, x);
            return if (off < 0.0005) x else y;
        },
        3 => {
            const pan = (2 * s.value - 1) * amount;
            return x * Pair{ @min(1, 1 - pan), @min(1, 1 + pan) };
        },
        4 => {
            const drive = both(@exp(3.5 * s.value * amount));
            return d.tanh(x * drive) / @sqrt(drive);
        },
        else => return x,
    }
}
