//! Mantis and Locust: drums as sound chips counted them, in whole numbers.
//!
//! Such a chip cannot multiply. It keeps the logarithm of a quarter of a sine in one
//! table and the way back in another, so that a sound gets quieter by adding. Its phase
//! has ten bits, its waves are the sine with parts cut out, and it has a clock of its
//! own. Here the tables are computed and not copied, and the clock is 53 kHz whatever the
//! studio runs at.
//!
//! Mantis has four of these operators, which move each other's phase. Locust uses what
//! the rhythm part of the smaller chips did for its cymbals: it takes three bits each out
//! of the phases of two tones that are not in tune, puts them through a few gates, and
//! makes a third phase of that. No table and no filter, and yet it is metal.
const std = @import("std");
const Control = @import("control.zig");
const math = @import("math.zig");
const x = @import("strike.zig");
const Mantis = @This();

/// Of an octave of loudness, which is 6 dB.
const fine = 256;
const quarter = blk: {
    @setEvalBranchQuota(200000);
    var t: [256]u16 = undefined;
    for (&t, 0..) |*y, i| y.* = @intFromFloat(@round(-@log2(@sin((@as(f64, @floatFromInt(i)) + 0.5) * std.math.pi / 512.0)) * fine));
    break :blk t;
};
const powers = blk: {
    @setEvalBranchQuota(200000);
    var t: [256]u16 = undefined;
    for (&t, 0..) |*y, i| y.* = @intFromFloat(@round(@exp2(1 - @as(f64, @floatFromInt(i + 1)) / fine) * 1024));
    break :blk t;
};
pub const waves = [_][]const u8{ "Sine", "Half", "Humps", "Quarters", "Double", "Two humps", "Square", "Drop" };
/// One operator: from a phase of ten bits and how much quieter it is to a number of
/// thirteen bits with its sign.
fn operate(wave: u3, phase: u32, quieter: u32) i32 {
    const p = phase & 1023;
    const low = p & 511;
    const back = p >= 512;
    const nothing: u32 = 4096;
    const lookup = struct {
        fn at(q: u32) u32 {
            return quarter[if (q & 256 == 0) q & 255 else 255 - (q & 255)];
        }
    }.at;
    const level: u32, const minus: bool = switch (wave) {
        0 => .{ lookup(low), back },
        1 => .{ if (back) nothing else lookup(low), false },
        2 => .{ lookup(low), false },
        3 => .{ if (p & 256 != 0) nothing else lookup(p & 255), false },
        4 => .{ if (back) nothing else lookup(2 * low & 511), low >= 256 },
        5 => .{ if (back) nothing else lookup(2 * low & 511), false },
        6 => .{ 0, back },
        // Falls by six decibels with every 32nd of a turn, down to nothing, and the
        // same upside down.
        7 => .{ (if (back) 511 - low else low) * 8, back },
    };
    const all = level + quieter;
    if (all >= 14 * fine) return 0;
    const y: i32 = @intCast((@as(u32, powers[all & 255]) << 2) >> @intCast(all >> 8));
    return if (minus) -y else y;
}

/// What makes a voltage of the number.
pub const Dac = enum(i32) { ladder, twelve, fine };
const dacs = [_][]const u8{ "9 bit", "12 bit", "Clean" };
fn voltage(d: Dac, y: f64) f64 {
    switch (d) {
        // Its steps around zero are too far apart, which the quiet end of a sound has to
        // climb over.
        .ladder => {
            const q = @round(y * 256);
            return (q + std.math.copysign(@min(1.5, @abs(q)), q)) / 258;
        },
        .twelve => return @round(y * 2048) / 2048,
        .fine => return y,
    }
}
/// The clock of the chip, seen from the rate of the studio: a straight line between the
/// last two numbers.
const Clock = struct {
    const hz = 53267.0;
    at: f64 = 1,
    past: [2]f64 = @splat(0),
    fn next(c: *Clock, rate: f64, chip: anytype) f64 {
        c.at += hz / rate;
        while (c.at >= 1) : (c.at -= 1) c.past = .{ c.past[1], chip.count() };
        return c.past[0] + (c.past[1] - c.past[0]) * c.at;
    }
};
/// So much louder or quieter in a second, as the tables count.
fn paceOf(seconds: f64) f64 {
    return 60.0 / 6.0206 * fine / @max(0.001, seconds) / Clock.hz;
}

pub const Sound = enum(i32) { kick, snare, tom, hat, bell, block, zap, clang };
/// `times` is of the pitch, or in hertz where `own` says that it does not follow.
const Op = struct { times: f64 = 1, own: bool = false, down: f64 = 0, long: f64 = 1, bend: f64 = 1 };
const Kit = struct {
    pitch: f64,
    long: f64,
    sweep: f64,
    fall: f64,
    /// Who moves whose phase: a bit for each of the ones before it.
    from: [4]u4,
    heard: u4,
    /// The first one moves itself so much.
    self: f64 = 0,
    ops: [4]Op,
};
const kits = [_]Kit{
    // Kick: one deep sine, a short push at twice its pitch, and a tick.
    .{ .pitch = 48, .long = 0.55, .sweep = 2, .fall = 0.045, .from = .{ 0, 1, 0, 4 }, .heard = 0b1010, .ops = .{ .{ .times = 2, .down = 3, .long = 0.12 }, .{ .long = 1 }, .{ .times = 7.1, .down = 1, .long = 0.02 }, .{ .times = 1750, .own = true, .down = 1.4, .long = 0.035 } } },
    // Snare: an operator that moves itself so far that it is noise, and two tones.
    .{ .pitch = 182, .long = 0.24, .sweep = 0.7, .fall = 0.03, .from = .{ 0, 1, 0, 4 }, .heard = 0b1010, .self = 1, .ops = .{ .{ .times = 4100, .own = true, .down = 0.1, .long = 1.4 }, .{ .times = 2900, .own = true, .down = 0.6, .long = 1 }, .{ .times = 1.79, .down = 2.2, .long = 0.5 }, .{ .down = 0.3, .long = 0.65 } } },
    .{ .pitch = 108, .long = 0.45, .sweep = 0.9, .fall = 0.09, .from = .{ 0, 1, 0, 4 }, .heard = 0b1010, .ops = .{ .{ .times = 1.5, .down = 2.3, .long = 0.25 }, .{ .long = 1 }, .{ .times = 1.41, .down = 1.5, .long = 0.1 }, .{ .times = 2.13, .down = 2, .long = 0.3 } } },
    .{ .pitch = 1130, .long = 0.11, .sweep = 0, .fall = 0.05, .from = .{ 0, 1, 2, 5 }, .heard = 0b1000, .self = 0.8, .ops = .{ .{ .times = 3.71, .down = 0.3, .long = 3 }, .{ .times = 5.93, .down = 0.8, .long = 3 }, .{ .times = 1.43, .down = 0.5, .long = 3 }, .{ .times = 6.13, .long = 1 } } },
    .{ .pitch = 562, .long = 0.42, .sweep = 0, .fall = 0.05, .from = .{ 0, 1, 0, 4 }, .heard = 0b1010, .ops = .{ .{ .times = 2.76, .down = 2.4, .long = 0.7 }, .{ .down = 0.4, .long = 1 }, .{ .times = 1.32, .down = 2, .long = 0.6 }, .{ .times = 1.48, .down = 0.5, .long = 0.9 } } },
    .{ .pitch = 830, .long = 0.075, .sweep = 0.3, .fall = 0.01, .from = .{ 0, 1, 0, 4 }, .heard = 0b1010, .ops = .{ .{ .times = 2.41, .down = 1.6, .long = 0.3 }, .{ .long = 1 }, .{ .times = 0.7, .down = 2, .long = 0.4 }, .{ .times = 2.2, .down = 1.3, .long = 0.5 } } },
    .{ .pitch = 150, .long = 0.35, .sweep = 4, .fall = 0.12, .from = .{ 0, 1, 2, 0 }, .heard = 0b1100, .self = 0.3, .ops = .{ .{ .times = 0.5, .down = 1.5, .long = 1 }, .{ .times = 1, .down = 1.2, .long = 0.8 }, .{ .long = 1 }, .{ .times = 2.01, .down = 1.6, .long = 0.6 } } },
    .{ .pitch = 243, .long = 1.1, .sweep = 0, .fall = 0.05, .from = .{ 0, 1, 1, 6 }, .heard = 0b1000, .self = 0.35, .ops = .{ .{ .times = 1.414, .down = 1.5, .long = 0.8 }, .{ .times = 3.53, .down = 1.7, .long = 0.6 }, .{ .times = 5.12, .down = 1.9, .long = 0.35 }, .{ .long = 1 } } },
};

pub const Parameters = struct {
    sound: Sound = .kick,
    pitch: f64 = 0,
    sweep: f64 = 1,
    decay: f64 = 1,
    wave: i32 = 0,
    bright: f64 = 0.5,
    feedback: f64 = 0,
    dac: Dac = .ladder,
    level: f64 = 0.8,
};
pub const controls = [_]Control{
    x.choice("sound", "SOUND", &.{ "Kick", "Snare", "Tom", "Hat", "Bell", "Block", "Zap", "Clang" }),
    .{ .field = "pitch", .name = "PITCH", .min = -240, .max = 240, .initial = 0, .per = 10, .digits = 1 },
    .{ .field = "sweep", .name = "SWEEP", .max = 200, .initial = 100 },
    .{ .field = "decay", .name = "DECAY", .min = 10, .max = 400, .initial = 100, .log = true },
    x.choice("wave", "WAVE", &waves),
    x.percent("bright", "BRIGHT", 50),
    x.percent("feedback", "FEEDBACK", 0),
    x.choice("dac", "OUTPUT", &dacs),
    x.level,
};
parameters: Parameters = .{},
rate: f64 = 48000,
tuned: f64 = 1,
tail: x.Tail = .{},
clock: Clock = .{},
steady: x.Pole = .{},
/// With twenty bits, of which the chip looks at the upper ten.
phases: [4]u32 = @splat(0),
quieter: [4]f64 = @splat(14 * fine),
paces: [4]f64 = @splat(0),
past: [2]i32 = @splat(0),
drop: f64 = 0,
drop_keep: f64 = 0,
velocity: f64 = 0,
soft: f64 = 0,

pub fn prepare(s: *Mantis, rate: f64) void {
    s.rate = x.safeRate(rate);
    s.reset();
}
pub fn reset(s: *Mantis) void {
    s.* = .{ .rate = s.rate, .parameters = s.parameters, .tuned = s.tuned };
    s.tail.prepare(s.rate);
    s.shape();
}
pub fn setParameters(s: *Mantis, p: Parameters) void {
    if (std.meta.eql(p, s.parameters)) return;
    s.parameters = p;
    s.shape();
}
fn kit(s: *const Mantis) *const Kit {
    return &kits[@intCast(@backingInt(s.parameters.sound))];
}
fn shape(s: *Mantis) void {
    const k = s.kit();
    for (&s.paces, k.ops) |*pace, op| pace.* = paceOf(k.long * op.long * s.parameters.decay);
    s.drop_keep = x.keep(k.fall, Clock.hz);
}
/// Octaves away from the knob.
pub fn tune(s: *Mantis, by: f64) void {
    s.tuned = @exp2(std.math.clamp(by, -6, 6));
}
pub fn trigger(s: *Mantis, velocity: f64) void {
    const v = math.clamp01(velocity);
    if (v == 0) return;
    s.tail.hit();
    s.velocity = v;
    // A soft hit is duller too.
    s.soft = 1.5 * (1 - v);
    s.phases = @splat(0);
    s.past = @splat(0);
    s.quieter = @splat(0);
    s.drop = 1;
    s.clock = .{};
    s.steady = .{};
}
pub fn isActive(s: *const Mantis) bool {
    const k = s.kit();
    for (s.quieter, k.ops, 0..) |q, op, i| {
        if (k.heard >> @intCast(i) & 1 != 0 and q + op.down * fine < 13 * fine) return true;
    }
    return false;
}
/// One tick of the chip.
fn count(s: *Mantis) f64 {
    const p = &s.parameters;
    const k = s.kit();
    const hz = k.pitch * s.tuned * @exp2(p.pitch / 12 + k.sweep * p.sweep * s.drop);
    s.drop = x.fall(s.drop, s.drop_keep);
    var out: [4]i32 = undefined;
    var sum: i32 = 0;
    for (0..4) |i| {
        const op = &k.ops[i];
        const carries = k.heard >> @intCast(i) & 1 != 0;
        const own = if (op.own) op.times * s.tuned * @exp2(p.pitch / 12) else hz * op.times;
        s.phases[i] +%= @intFromFloat(@min(own, 0.49 * Clock.hz) / Clock.hz * (1 << 20));
        var moved: i32 = 0;
        for (0..i) |j| if (k.from[i] >> @intCast(j) & 1 != 0) {
            moved += out[j] >> 1;
        };
        if (i == 0) moved += @intFromFloat(@as(f64, @floatFromInt((s.past[0] + s.past[1]) >> 1)) * 0.25 * (k.self + (1 - k.self) * p.feedback));
        // BRIGHT makes the ones that move the others louder, up to three octaves of
        // loudness around its middle.
        const down = op.down + if (carries) 0 else s.soft + 6 * (0.5 - p.bright);
        const quiet: u32 = @intFromFloat(std.math.clamp(s.quieter[i] + down * fine, 0, 14 * fine));
        const wave: u3 = if (carries) 0 else @intCast(p.wave);
        out[i] = operate(wave, (s.phases[i] >> 10) +% @as(u32, @bitCast(moved)), quiet);
        s.quieter[i] = @min(14 * fine, s.quieter[i] + s.paces[i]);
        if (carries) sum += out[i];
    }
    s.past = .{ out[0], s.past[0] };
    return voltage(p.dac, std.math.clamp(@as(f64, @floatFromInt(sum)) / 10240, -1, 1));
}
pub fn next(s: *Mantis) f64 {
    if (!s.isActive()) return 0;
    const y = s.steady.high(s.clock.next(s.rate, s), x.Pole.amount(8, s.rate));
    return s.tail.next(s.parameters.level * s.velocity * std.math.clamp(1.15 * y, -1, 1));
}

pub const Locust = struct {
    pub const Thing = enum(i32) { hat, open, cymbal, snare };
    pub const Settings = struct {
        thing: Thing = .hat,
        pitch: f64 = 262,
        spread: f64 = 1.5,
        decay: f64 = 1,
        noise: f64 = 1,
        wave: i32 = 0,
        high: f64 = 3000,
        dac: Dac = .ladder,
        level: f64 = 0.8,
    };
    pub const Parameters = Settings;
    pub const controls = [_]Control{
        x.choice("thing", "SOUND", &.{ "Hat", "Open hat", "Cymbal", "Snare" }),
        x.pitch(40, 6000, 262),
        .{ .field = "spread", .name = "SPREAD", .min = 25, .max = 1600, .initial = 150, .digits = 2, .log = true },
        .{ .field = "decay", .name = "DECAY", .min = 10, .max = 400, .initial = 100, .log = true },
        x.percent("noise", "NOISE", 100),
        x.choice("wave", "WAVE", &waves),
        .{ .field = "high", .name = "LOW CUT", .min = 20, .max = 12000, .initial = 3000, .per = 1, .log = true },
        x.choice("dac", "OUTPUT", &dacs),
        x.level,
    };
    parameters: Settings = .{},
    rate: f64 = 48000,
    tuned: f64 = 1,
    tail: x.Tail = .{},
    clock: Clock = .{},
    filter: x.Poles = .{},
    set: x.Poles.Set = .{ .g = 0, .k = 1, .d = 1 },
    phases: [2]u32 = @splat(0),
    /// 23 bits that push each other along.
    bits: u32 = 1,
    luck: u32 = 0,
    quieter: f64 = 14 * fine,
    pace: f64 = 0,
    velocity: f64 = 0,

    pub fn prepare(s: *Locust, rate: f64) void {
        s.rate = x.safeRate(rate);
        s.reset();
    }
    pub fn reset(s: *Locust) void {
        s.* = .{ .rate = s.rate, .parameters = s.parameters, .tuned = s.tuned };
        s.tail.prepare(s.rate);
        s.shape();
    }
    pub fn setParameters(s: *Locust, p: Settings) void {
        if (std.meta.eql(p, s.parameters)) return;
        s.parameters = p;
        s.shape();
    }
    fn shape(s: *Locust) void {
        const long: f64 = switch (s.parameters.thing) {
            .hat => 0.09,
            .open => 0.5,
            .cymbal => 1.3,
            .snare => 0.22,
        };
        s.pace = paceOf(long * s.parameters.decay);
        const low = if (s.parameters.thing == .snare) s.parameters.high * 0.15 else s.parameters.high;
        s.set = .at(@min(low, 0.4 * s.rate), 1.414, s.rate);
    }
    /// Octaves away from the knob.
    pub fn tune(s: *Locust, by: f64) void {
        s.tuned = @exp2(std.math.clamp(by, -6, 6));
    }
    pub fn trigger(s: *Locust, velocity: f64) void {
        const v = math.clamp01(velocity);
        if (v == 0) return;
        s.tail.hit();
        s.velocity = v;
        s.quieter = 0;
        s.clock = .{};
        s.filter = .{};
    }
    pub fn isActive(s: *const Locust) bool {
        return s.quieter < 13 * fine;
    }
    fn count(s: *Locust) f64 {
        const p = &s.parameters;
        const hz = p.pitch * s.tuned;
        for (&s.phases, [2]f64{ hz, hz * p.spread }) |*phase, f| phase.* +%= @intFromFloat(@min(f, 0.49 * Clock.hz) / Clock.hz * (1 << 20));
        const a = s.phases[0] >> 10;
        const b = s.phases[1] >> 10;
        const new = (s.bits ^ (s.bits >> 14)) & 1;
        s.bits = (s.bits >> 1) | (new << 22);
        // With less noise, its bit counts more seldom.
        s.luck +%= 0x9e3779b9;
        const hiss: u1 = if (@as(f64, @floatFromInt((s.luck ^ s.bits *% 0x45d9f3b) >> 16)) < p.noise * 65536) @truncate(s.bits) else 0;
        const bit = struct {
            fn of(v: u32, i: u5) u1 {
                return @truncate(v >> i);
            }
        }.of;
        const metal = (bit(a, 2) ^ bit(a, 7)) | (bit(a, 3) ^ bit(b, 5)) | (bit(b, 3) ^ bit(b, 5));
        const phase: u32 = switch (p.thing) {
            .hat, .open => (@as(u32, metal) << 9) | @as(u32, if (metal ^ hiss != 0) 0xd0 else 0x34),
            .cymbal => (@as(u32, metal) << 9) | @as(u32, if (hiss != 0) 0x100 else 0x80),
            .snare => (@as(u32, bit(a, 8)) << 9) | (@as(u32, bit(a, 8) ^ hiss) << 8),
        };
        const y = operate(@intCast(p.wave), phase, @intFromFloat(s.quieter));
        s.quieter = @min(14 * fine, s.quieter + s.pace);
        return voltage(p.dac, @as(f64, @floatFromInt(y)) / 8192);
    }
    pub fn next(s: *Locust) f64 {
        if (!s.isActive()) return 0;
        const y = s.filter.next(s.clock.next(s.rate, s), &s.set)[2];
        return s.tail.next(s.parameters.level * s.velocity * x.saturate(1.6 * y));
    }
};

test "the tables of the chip give a sine, and its other waves are parts of it" {
    for (0..1024) |i| {
        const y = @as(f64, @floatFromInt(operate(0, @intCast(i), 0))) / 8192;
        const to = @sin((@as(f64, @floatFromInt(i)) + 0.5) * std.math.pi / 512.0);
        try std.testing.expectApproxEqAbs(to, y, 0.007);
        // Six decibels are half of it.
        try std.testing.expectApproxEqAbs(to / 2, @as(f64, @floatFromInt(operate(0, @intCast(i), fine))) / 8192, 0.007);
        try std.testing.expectApproxEqAbs(@max(0, to), @as(f64, @floatFromInt(operate(1, @intCast(i), 0))) / 8192, 0.007);
        try std.testing.expectApproxEqAbs(@abs(to), @as(f64, @floatFromInt(operate(2, @intCast(i), 0))) / 8192, 0.007);
    }
    try std.testing.expectEqual(0, operate(0, 200, 14 * fine));
}
