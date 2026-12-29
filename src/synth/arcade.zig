//! The FM block of Z1: nine arcade and studio chips with two, four or six
//! operators, each with an envelope of its own. One voice.
const std = @import("std");
const Arcade = @This();
const tau = std.math.tau;
pub const operators = 6;
pub const algorithms = 8;
pub const names = [_][]const u8{ "Arc 01", "Arc 02", "Arc 03", "Arc 04", "Arc 05", "Arc 06", "Ion 07", "Ion 08", "Ion 09" };
const Traits = struct { ops: usize, index: f32, feedback: f32, gain: f32, drive: f32, bits: u5, ladder: bool = false, opl: bool = false };
const traits = [names.len]Traits{
    .{ .ops = 4, .index = 1.05, .feedback = 1.10, .gain = 0.80, .drive = 0.18, .bits = 14 },
    .{ .ops = 4, .index = 1.25, .feedback = 1.35, .gain = 0.88, .drive = 0.42, .bits = 9, .ladder = true },
    .{ .ops = 4, .index = 1.15, .feedback = 1.20, .gain = 0.84, .drive = 0.24, .bits = 12 },
    .{ .ops = 4, .index = 1.18, .feedback = 1.25, .gain = 0.84, .drive = 0.28, .bits = 12 },
    .{ .ops = 2, .index = 0.95, .feedback = 0.90, .gain = 0.76, .drive = 0.18, .bits = 13, .opl = true },
    .{ .ops = 4, .index = 1.00, .feedback = 1.00, .gain = 0.78, .drive = 0.16, .bits = 14 },
    .{ .ops = 6, .index = 0.90, .feedback = 0.85, .gain = 0.70, .drive = 0.10, .bits = 16 },
    .{ .ops = 6, .index = 0.95, .feedback = 0.95, .gain = 0.72, .drive = 0.14, .bits = 15 },
    .{ .ops = 6, .index = 1.05, .feedback = 1.05, .gain = 0.76, .drive = 0.22, .bits = 14 },
};
pub const Operator = struct {
    /// 0.5, or a whole number up to 31.
    ratio: f32 = 1,
    level: f32 = 1,
    /// How fast it goes to each level, up to 99. The last pair is the release.
    rates: [4]f32 = .{ 80, 70, 60, 45 },
    levels: [4]f32 = .{ 1, 0.82, 0.72, 0 },
};
/// `index` goes up to 14, `spread` from -1 to 1, the others from 0 to 1.
pub const Params = struct { model: usize = 0, algorithm: usize = 0, index: f32 = 0.5, feedback: f32 = 0, color: f32 = 0.35, spread: f32 = 0, ops: [operators]Operator = @splat(.{}) };
pub const Setup = struct {
    p: Params,
    t: Traits,
    /// Phase per frame at 1 Hz.
    ratio: [operators]f32,
    level: [operators]f32,
    step: [operators][4]f32,
    block: f32,
    dac: f32,
    top: f32,
    pub fn init(p: Params, rate: f32) Setup {
        var s = Setup{ .p = p, .t = traits[p.model], .ratio = undefined, .level = undefined, .step = undefined, .block = @exp(-tau * 17.5 / rate), .dac = 1 - @exp(-tau * 2305 / rate), .top = 0.45 * rate };
        for (&p.ops, 0..) |*o, i| {
            const side = (if (i % 2 == 0) @as(f32, -1) else 1) * p.spread * (0.003 + 0.0015 * @as(f32, @floatFromInt(i)));
            s.ratio[i] = o.ratio * (1 + side);
            s.level[i] = curve(o.level);
            for (&s.step[i], o.rates) |*x, r| x.* = 1 / @max(1, (10 + (0.004 - 10.0) * std.math.clamp(r, 0, 99) / 99) * rate);
        }
        return s;
    }
};
/// Loudness in decibels, down to a true zero.
fn curve(x: f32) f32 {
    return if (x < 0.1) x * 10 * @exp2(@as(f32, -5.4)) else @exp2(6 * (x - 1));
}

phase: [operators]f64 = @splat(0),
env: [operators]f32 = @splat(0),
stage: [operators]u2 = @splat(3),
open: bool = false,
echo: [2]f32 = @splat(0),
dac: f32 = 0,
dc: [2]f32 = @splat(0),

pub fn on(a: *Arcade) void {
    const dc = a.dc;
    a.* = .{ .open = true, .stage = @splat(0), .dc = dc };
}
pub fn off(a: *Arcade) void {
    a.open = false;
    a.stage = @splat(3);
}
/// `note` is the key that has this pitch. High ones get less modulation.
pub fn tick(a: *Arcade, s: *const Setup, frequency: f32, note: f32, index: f32, rate: f32) f32 {
    const ops = s.t.ops;
    const base = std.math.clamp(frequency, 1, 20000);
    var level: [operators]f32 = undefined;
    var half: [operators]f64 = undefined;
    var sum: f32 = 0;
    for (0..ops) |i| {
        level[i] = s.level[i] * a.envelope(s, i);
        sum += level[i];
        half[i] = @min(s.top, base * s.ratio[i]) / (2 * rate);
    }
    if (sum <= 0.00001) {
        a.echo = @splat(0);
        a.dac = 0;
        a.dc = @splat(0);
        return 0;
    }
    const depth = std.math.clamp(index, 0, 14) * s.t.index * 0.42 * std.math.clamp(@exp2(-@max(0, note - 60) / 30), 0.35, 1);
    // Twice per frame, so that what lies beyond half the rate mostly cancels out.
    var x: f32 = 0;
    for (0..2) |_| {
        for (a.phase[0..ops], half[0..ops]) |*p, h| {
            p.* += h;
            p.* -= @floor(p.*);
        }
        const g = Graph{ .phase = &a.phase, .level = &level, .depth = depth, .opl = s.t.opl, .back = 0.42 * std.math.tanh((a.echo[0] + a.echo[1]) * 0.5 * s.p.feedback * s.t.feedback * 0.667) };
        x += g.run(ops, s.p.algorithm);
        a.echo[1] = a.echo[0];
        a.echo[0] = std.math.clamp(g.op(0, 0) * 0.42, -1, 1);
    }
    x = code(std.math.tanh(x * 0.5 * s.t.gain * (1 + s.p.color * s.t.drive)), s.t.bits);
    if (s.t.ladder) {
        // Its converter hardly moves around zero.
        const t = std.math.clamp((@abs(x) - 0.030) / 0.050, 0, 1);
        a.dac += s.dac * (x * (0.42 + 0.58 * (t * t * (3 - 2 * t))) - a.dac);
        x = code(a.dac + std.math.tanh(a.dac * 60) * 0.012 * s.p.color, 9);
    }
    a.dc[1] = x - a.dc[0] + s.block * a.dc[1];
    a.dc[0] = x;
    return std.math.clamp(a.dc[1], -1, 1);
}
fn envelope(a: *Arcade, s: *const Setup, i: usize) f32 {
    if (a.open and a.stage[i] == 3) a.stage[i] = 2;
    const to = s.p.ops[i].levels[a.stage[i]];
    const step = s.step[i][a.stage[i]];
    const v = &a.env[i];
    if (@abs(v.* - to) <= step) {
        v.* = to;
        if (a.open and a.stage[i] < 2) a.stage[i] += 1;
    } else v.* += if (v.* < to) step else -step;
    return std.math.clamp(v.*, 0, 1);
}
fn code(x: f32, bits: u5) f32 {
    const top: f32 = @floatFromInt((@as(u32, 1) << (bits - 1)) - 1);
    return @round(std.math.clamp(x, -1, 1) * top) / top;
}
const Graph = struct {
    phase: *const [operators]f64,
    level: *const [operators]f32,
    depth: f32,
    back: f32,
    opl: bool,
    fn op(g: *const Graph, i: usize, mod: f32) f32 {
        const push = if (mod == 0) 0 else 2 * std.math.tanh(mod * 0.5) * g.depth;
        const x = @sin(@as(f32, @floatCast(g.phase[i])) * tau + push + if (i == 0) g.back else 0);
        // Half of the wave is folded up, and what that adds is taken off again.
        return g.level[i] * if (g.opl and i == 0) (if (x >= 0) x else -x * 0.42) - 0.1846 else x;
    }
    /// Operators in a row, each modulating the next.
    fn chain(g: *const Graph, first: usize, last: usize) f32 {
        var x: f32 = 0;
        for (first..last + 1) |i| x = g.op(i, x);
        return x;
    }
    /// Operators side by side.
    fn all(g: *const Graph, first: usize, last: usize, mod: f32) f32 {
        var x: f32 = 0;
        for (first..last + 1) |i| x += g.op(i, mod);
        return x;
    }
    fn run(g: *const Graph, ops: usize, algorithm: usize) f32 {
        return switch (ops) {
            2 => switch (algorithm) {
                0 => g.chain(0, 1),
                1 => (g.chain(0, 1) + g.op(1, 0) * 0.35) * 0.72,
                2 => g.all(0, 1, 0) * 0.52,
                3 => g.op(1, g.op(0, g.op(0, 0) * 0.22)),
                4 => (g.op(1, g.op(0, 0) * 0.65) + g.op(0, 0) * 0.30) * 0.70,
                5 => g.chain(0, 1) * 0.78,
                6 => (g.chain(0, 1) + g.op(0, 0) * 0.18) * 0.76,
                else => g.all(0, 1, 0) * 0.46,
            },
            4 => switch (algorithm) {
                0 => g.chain(0, 3),
                1 => (g.chain(0, 1) + g.chain(2, 3)) * 0.55,
                2 => g.op(3, g.op(2, g.all(0, 1, 0) * 0.6)),
                3 => (g.chain(0, 1) + g.all(2, 3, 0)) * 0.42,
                4 => (g.chain(0, 2) + g.op(3, 0)) * 0.55,
                5 => g.all(1, 3, g.op(0, 0)) * 0.42,
                6 => (g.chain(0, 1) + g.op(2, 0) + g.op(3, g.op(2, 0) * 0.4)) * 0.38,
                else => g.all(0, 3, 0) * 0.30,
            },
            else => switch (algorithm) {
                0 => g.chain(0, 5),
                1 => (g.chain(0, 2) + g.chain(3, 5)) * 0.55,
                2 => (g.chain(0, 1) + g.chain(2, 3) + g.chain(4, 5)) * 0.42,
                3 => g.op(5, g.op(4, g.op(3, g.all(0, 2, 0) * 0.45))),
                4 => (g.chain(0, 1) + g.all(2, 5, 0)) * 0.30,
                5 => (g.chain(0, 2) + g.all(3, 5, 0)) * 0.34,
                6 => (g.chain(0, 1) + g.chain(2, 3) + g.all(4, 5, 0)) * 0.34,
                else => g.all(0, 5, 0) * 0.23,
            },
        };
    }
};
