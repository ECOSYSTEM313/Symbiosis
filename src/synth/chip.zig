//! The chip oscillator of Z1: nine sound chips with their waveforms, noise
//! registers and converters, and the board that they stand on. One voice.
const std = @import("std");
const Chip = @This();
const tau = std.math.tau;

pub const models = [_][]const u8{ "SN76489", "AY-3-8910", "NES 2A03", "SID 6581", "POKEY", "OPL2", "Game Boy", "SCC", "VRC6" };
pub const waves = [_][]const u8{ "Native", "Pulse", "Triangle", "Saw", "Noise", "Saw+Tri", "Saw+Pulse", "Tri+Pulse" };
pub const Model = enum(u8) { sn, ay, nes, sid, pokey, opl, gameboy, scc, vrc6 };
pub const Wave = enum(u8) { native, pulse, triangle, saw, noise, saw_tri, saw_pulse, tri_pulse };

/// `heat` and `sculpt` run from -1 to 1, the others from 0 to 1.
pub const Setup = struct {
    model: Model = .sn,
    wave: Wave = .native,
    duty: u2 = 2,
    color: f32 = 0.35,
    fold: f32 = 0,
    heat: f32 = 0,
    age: f32 = 0,
    morph: f32 = 0,
    sculpt: f32 = 0,
    bits: u5 = 12,
    /// How often the chip works out a new value per second.
    clock: f32 = 22000,
    chords: usize = 0,
    volumes: usize = 0,
    duties: usize = 0,
    bends: usize = 0,
    /// Steps of the sequences per second.
    speed: f32 = 15,
};

/// Short sequences, as trackers have them. Some go around, others stay at their end.
fn Steps(comptime T: type) type {
    return struct {
        v: []const T,
        loop: bool = true,
        fn at(s: @This(), step: usize) T {
            return s.v[if (s.loop) step % s.v.len else @min(step, s.v.len - 1)];
        }
    };
}
pub const chord_names = [_][]const u8{ "Off", "Major", "Minor", "Octave", "Fifth", "Major 7", "Minor 7", "Sus 4", "Dim", "Oct + 5th", "Major oct", "Wide" };
const chords = [_]Steps(f32){ .{ .v = &.{0} }, .{ .v = &.{ 0, 4, 7 } }, .{ .v = &.{ 0, 3, 7 } }, .{ .v = &.{ 0, 12 } }, .{ .v = &.{ 0, 7 } }, .{ .v = &.{ 0, 4, 7, 11 } }, .{ .v = &.{ 0, 3, 7, 10 } }, .{ .v = &.{ 0, 5, 7 } }, .{ .v = &.{ 0, 3, 6 } }, .{ .v = &.{ 0, 7, 12 } }, .{ .v = &.{ 0, 4, 7, 12 } }, .{ .v = &.{ 0, 12, 24 } } };
pub const volume_names = [_][]const u8{ "Off", "Pluck", "Fade", "Swell", "Tremolo", "Stab", "Echo", "Ramp" };
const volumes = [_]Steps(f32){
    .{ .v = &.{1} },
    .{ .v = &.{ 1, 0.85, 0.65, 0.5, 0.4, 0.32, 0.26 }, .loop = false },
    .{ .v = &.{ 1, 0.8, 0.6, 0.45, 0.3, 0.18, 0.08, 0 }, .loop = false },
    .{ .v = &.{ 0, 0.2, 0.45, 0.7, 0.9, 1 }, .loop = false },
    .{ .v = &.{ 1, 0.7, 0.4, 0.7 } },
    .{ .v = &.{ 1, 1, 0.5, 0 }, .loop = false },
    .{ .v = &.{ 1, 0.3, 0.7, 0.2, 0.5, 0.15, 0.3, 0.1 }, .loop = false },
    .{ .v = &.{ 0.3, 0.5, 0.7, 0.9, 1 } },
};
pub const duty_names = [_][]const u8{ "Off", "PWM", "Wide", "Buzz", "Click", "Sweep" };
const duties = [_]Steps(u2){ .{ .v = &.{0} }, .{ .v = &.{ 0, 1, 2, 3, 2, 1 } }, .{ .v = &.{ 2, 3 } }, .{ .v = &.{ 0, 3 } }, .{ .v = &.{ 0, 1, 2, 2 }, .loop = false }, .{ .v = &.{ 0, 0, 1, 1, 2, 2, 3 }, .loop = false } };
pub const bend_names = [_][]const u8{ "Off", "Drop", "Rise", "Dive", "Bloop", "Vibrato", "Fall" };
const bends = [_]Steps(f32){ .{ .v = &.{0} }, .{ .v = &.{ 12, 7, 4, 2, 1, 0 }, .loop = false }, .{ .v = &.{ -12, -7, -4, -2, -1, 0 }, .loop = false }, .{ .v = &.{ 0, -2, -5, -9, -14, -20 }, .loop = false }, .{ .v = &.{ 0, 5, 9, 5, 0 }, .loop = false }, .{ .v = &.{ 0, 1, 0, -1 } }, .{ .v = &.{ 0, -1, -2, -3, -4, -5 }, .loop = false } };

phase: f64 = 0,
other: f64 = 0,
clocked: f64 = 0,
lfsr: u32 = 0x1ffff,
poly4: u32 = 0x0f,
poly5: u32 = 0x1f,
poly9: u32 = 0x1ff,
poly17: u32 = 0x1ffff,
flip: bool = false,
slew: f32 = 0,
board: f32 = 0,
last: f32 = 0,
glitch: f32 = 0,
thermal: f32 = 0,
echo: [2]f32 = @splat(0),
sculpted: f32 = 0,
/// Chip steps that are due, and what the last one gave.
due: f64 = 1,
held: f32 = 0,
frame: f32 = 0,
step: usize = 0,

pub fn restart(c: *Chip) void {
    c.* = .{};
}
/// One frame at the rate of the rack. The chip keeps its own time.
pub fn tick(c: *Chip, s: *const Setup, hz: f32, color: f32, rate: f32) f32 {
    c.frame += s.speed / rate;
    if (c.frame >= 1) {
        c.frame -= @floor(c.frame);
        c.step += 1;
    }
    c.due += s.clock / rate;
    if (c.due < 1) return c.held;
    var x = s.*;
    x.color = std.math.clamp(color, 0, 1);
    if (s.duties > 0) x.duty = duties[s.duties].at(c.step);
    const bend = chords[s.chords].at(c.step) + bends[s.bends].at(c.step);
    const pitch = if (bend == 0) hz else hz * @exp2(bend / 12);
    const level = volumes[s.volumes].at(c.step);
    const steps: usize = @intFromFloat(@min(8, @floor(c.due)));
    // At high clocks only as many steps as a frame can use are made up for.
    c.due -= @floor(c.due);
    for (0..steps) |_| {
        const y = c.sculpt(&x, c.sound(&x, pitch, level));
        const out = std.math.tanh(std.math.clamp(y, -1, 1) * 1.15) / std.math.tanh(@as(f32, 1.15));
        c.held = if (level <= 0.0001) 0 else code(out, s.bits);
    }
    return c.held;
}
fn sculpt(c: *Chip, s: *const Setup, x: f32) f32 {
    const depth = @abs(s.sculpt);
    if (depth < 0.015) return x;
    const hz = if (s.sculpt < 0) map(depth, 18000, 220) else map(depth, 35, 5200);
    c.sculpted += std.math.clamp(1 - @exp(-tau * hz / @max(1000, s.clock)), 0.001, 0.98) * (x - c.sculpted);
    return if (s.sculpt < 0) c.sculpted else x - c.sculpted;
}

/// One step of the chip.
pub fn sound(c: *Chip, s: *const Setup, frequency: f32, level: f32) f32 {
    const wave: Wave = if (s.wave != .native) s.wave else switch (s.model) {
        .sn, .ay => .pulse,
        .nes => .triangle,
        .sid, .vrc6 => .saw,
        .pokey => .noise,
        .opl, .gameboy, .scc => .native,
    };
    const hz = std.math.clamp(frequency, 1, 20000);
    if (s.model != .opl or wave != .native) c.echo = @splat(0);
    c.thermal += (0.07 + s.age * 0.42 + @abs(s.heat) * 0.30 + s.morph * 0.18) / s.clock;
    c.thermal -= @floor(c.thermal);
    const warm = s.heat * (0.010 + s.age * 0.008);
    const wander = @sin(c.thermal * tau) * (0.0015 + s.age * 0.0055 + @abs(s.heat) * 0.0015);
    const flutter = if (s.morph * s.age == 0) 0 else c.turn(3 + s.morph * 11) * s.morph * s.age * 0.0025;
    c.phase += hz * std.math.clamp(1 + warm + wander + flutter, 0.94, 1.07) / s.clock;
    c.phase -= @floor(c.phase);
    var x = switch (wave) {
        .noise => c.noise(s, hz),
        .native => c.native(s, hz),
        else => c.shape(s.model, wave, s.duty, s.color),
    };
    if (s.morph > 0.0001) {
        // Part of the way to the next chip.
        const next: Model = @fromBackingInt(@intCast((@as(usize, @backingInt(s.model)) + 1) % models.len));
        const to: Wave = switch (wave) {
            .pulse, .native => .saw,
            .triangle, .noise => .pulse,
            .saw => .triangle,
            .saw_tri => .tri_pulse,
            .saw_pulse => .saw_tri,
            .tri_pulse => .saw_pulse,
        };
        const cross = c.turn(2 + s.morph * 6) * s.morph * 0.075;
        x = std.math.clamp(x + (c.shape(next, to, s.duty, s.color) + cross - x) * (s.morph * (0.58 + s.color * 0.20)), -1.6, 1.6);
    }
    const hot = @max(0, s.heat);
    const cold = @max(0, -s.heat);
    if (s.fold > 0.0001) {
        const biased = x * (1 + s.fold * (2.2 + hot * 2.1 + s.age * 1.4)) + c.turn(2 + s.age * 5) * s.fold * (0.10 + hot * 0.08);
        const folded = std.math.asin(@sin(biased * (std.math.pi / 2.0))) / (std.math.pi / 2.0);
        x = std.math.clamp(x + (folded * (1 - cold * s.fold * 0.22) - x) * (0.55 + s.fold * 0.45), -1.4, 1.4);
    }
    const leak = if (s.age == 0) 0 else @sin((c.at() * (7 + s.morph * 19) + c.thermal * (2 + s.age * 9)) * tau) * s.age * (0.010 + hot * 0.014);
    return c.convert(s, (x + leak) * loudness(s.model, level), hot, cold);
}
fn at(c: *const Chip) f32 {
    return @floatCast(c.phase);
}
/// A sine that runs this many times as fast as the note.
fn turn(c: *const Chip, times: f32) f32 {
    return @sin(c.at() * tau * times);
}
fn map(x: f32, a: f32, b: f32) f32 {
    return a + (b - a) * x;
}
/// Rounds to the levels of a converter.
fn code(x: f32, bits: u5) f32 {
    const top: f32 = @floatFromInt((@as(u32, 1) << (bits - 1)) - 1);
    return @round(std.math.clamp(x, -1, 1) * top) / top;
}
/// Halves go to the even number, as in the original.
fn even(x: f32) f32 {
    return if (@abs(x - @trunc(x)) == 0.5) 2 * @round(x / 2) else @round(x);
}
fn shift(state: u32, comptime width: u5, taps: u32) u32 {
    return ((state >> 1) | (@as(u32, @popCount(state & taps) & 1) << (width - 1))) & ((1 << width) - 1);
}
/// The waveforms that follow from the phase alone.
fn shape(c: *const Chip, model: Model, wave: Wave, duty: u2, color: f32) f32 {
    return switch (wave) {
        .pulse => c.pulse(model, duty, color),
        .triangle => c.triangle(model, color),
        .saw => c.saw(model, color),
        .noise => if (@sin((c.at() * 43 + c.thermal * 17) * tau) >= 0) 1 else -1,
        .native => @sin(@floor(c.at() * 512) * tau / 512),
        .saw_tri, .saw_pulse, .tri_pulse => {
            const a = bitsOf(if (wave == .tri_pulse) c.triangle(model, color) else c.saw(model, color));
            const b = bitsOf(if (wave == .saw_tri) c.triangle(model, color) else c.pulse(model, duty, color));
            const both = unsigned(@floatFromInt(a & b));
            const bleed = if (wave == .saw_pulse) 0.24 + color * 0.30 else 0.16 + color * 0.22;
            return std.math.clamp(both * (1 - bleed) + unsigned(@as(f32, @floatFromInt(a + b)) * 0.5) * bleed, -1, 1);
        },
    };
}
fn bitsOf(x: f32) u32 {
    return @intFromFloat(@round((std.math.clamp(x, -1, 1) * 0.5 + 0.5) * 4095));
}
fn unsigned(x: f32) f32 {
    return x / 4095 * 2 - 1;
}
fn pulse(c: *const Chip, model: Model, duty: u2, color: f32) f32 {
    const high = switch (model) {
        .sid => c.phase < std.math.clamp(([4]f32{ 0.125, 0.25, 0.5, 0.75 })[duty] + (color - 0.5) * 0.38, 0.04, 0.96),
        // Colour goes on past the four presets.
        .vrc6 => c.phase < std.math.clamp((@as(f32, @floatFromInt(duty)) + 1) * 0.125 + (color - 0.5) * 0.30, 0.0625, 0.9375),
        .ay => c.phase + c.turn(3) * 0.025 + (color - 0.5) * 0.025 < 0.5,
        else => ([4]u8{ 0b00000010, 0b00000110, 0b00011110, 0b11111001 })[duty] >> @as(u3, @intFromFloat(@floor(c.phase * 8))) & 1 != 0,
    };
    return if (high) 1 else -1;
}
fn triangle(c: *const Chip, model: Model, color: f32) f32 {
    if (model == .nes) {
        const step = @floor(c.phase * 32);
        return @as(f32, @floatCast(if (step < 16) 15 - step else step - 16)) / 15 * 2 - 1;
    }
    const p = c.at();
    const x = if (p < 0.5) p * 4 - 1 else 3 - p * 4;
    return if (model == .sid) @sin(x * (std.math.pi / 2.0)) * (0.88 + color * 0.16) else x;
}
fn saw(c: *const Chip, model: Model, color: f32) f32 {
    const x = c.at() * 2 - 1;
    return switch (model) {
        .sid => code(x + c.turn(1) * color * 0.08, 12),
        .opl => code(x, 9),
        // It adds up a few uneven steps.
        .vrc6 => blk: {
            const steps = 6 + @floor(color * 8);
            break :blk @floor(c.at() * steps) / steps * 2 - 1;
        },
        .pokey => code(x, 4),
        else => code(x, 6),
    };
}
fn noise(c: *Chip, s: *const Setup, hz: f32) f32 {
    c.clocked += hz * map(s.color, 2, 48) / s.clock;
    while (c.clocked >= 1) : (c.clocked -= 1) switch (s.model) {
        // A dark colour repeats after a few steps and buzzes.
        .sn => c.lfsr = shift(first(c.lfsr, 0x4000), 15, if (s.color < 0.22) 1 else 5),
        .ay => c.lfsr = shift(first(c.lfsr, 0x1ffff), 17, 9),
        .nes => c.lfsr = shift(first(c.lfsr, 0x4000), 15, if (s.color > 0.58) 0x41 else 3),
        .sid => c.lfsr = shift(first(c.lfsr, 0x7fffff), 23, 0x400101),
        .pokey => {
            c.poly4 = shift(first(c.poly4, 0x0f), 4, 3);
            c.poly5 = shift(first(c.poly5, 0x1f), 5, 5);
            c.poly9 = shift(first(c.poly9, 0x1ff), 9, 0x110);
            c.poly17 = shift(first(c.poly17, 0x1ffff), 17, 9);
            c.lfsr = if (s.color < 0.25) c.poly4 else if (s.color < 0.5) c.poly5 else if (s.color < 0.75) c.poly9 else c.poly17;
        },
        .opl => c.lfsr = shift(first(c.lfsr, 0x1ffff), 17, 0x21),
        .gameboy => c.lfsr = if (s.color > 0.6) shift(if (c.lfsr == 0) 0x40 else c.lfsr & 0x7f, 7, 3) else shift(first(c.lfsr, 0x4000), 15, 3),
        .scc, .vrc6 => c.lfsr = shift(first(c.lfsr, 0x4000), 15, 5),
    };
    return if (c.lfsr & 1 != 0) 1 else -1;
}
/// A register that ran empty has to start again.
fn first(state: u32, again: u32) u32 {
    return if (state == 0) again else state;
}
fn native(c: *Chip, s: *const Setup, hz: f32) f32 {
    switch (s.model) {
        .opl => {
            // Two operators. The first also hears itself, as the mean of its
            // last two values, or it would whistle at half the clock.
            c.other += hz * (1 + @floor(s.color * 5)) / s.clock;
            c.other -= @floor(c.other);
            const back = std.math.clamp((c.echo[0] + c.echo[1]) * 0.5 * (s.color * 0.48) * 0.10, -0.045, 0.045);
            const mod = std.math.clamp(operator(@as(f32, @floatCast(c.other)) + back, s.duty), -1, 1);
            c.echo[1] = c.echo[0];
            c.echo[0] = mod;
            return operator(c.at() + mod * (s.color * 8) * 0.018, s.duty);
        },
        .gameboy, .scc => {
            const step: usize = @intFromFloat(@floor(c.phase * 32));
            const a, const b = if (s.model == .gameboy) .{ nibble(gameboy[s.duty][step]), nibble(gameboy[s.duty +% 1][step]) } else .{ @as(f32, @floatFromInt(scc[s.duty][step])) / 128, @as(f32, @floatFromInt(scc[s.duty +% 1][step])) / 128 };
            return a + (b - a) * s.color;
        },
        else => unreachable,
    }
}
fn nibble(x: u8) f32 {
    return @as(f32, @floatFromInt(x)) / 15 * 2 - 1;
}
/// One of the four waves of an OPL2, without its constant part.
fn operator(turns: f32, wave: u2) f32 {
    const p = turns - @floor(turns);
    const x = @sin(@as(f32, @floatFromInt(@as(u32, @intFromFloat(p * 512)) & 511)) * tau / 512);
    return switch (wave) {
        0 => x,
        1 => (if (p < 0.5) x else 0) - 1.0 / std.math.pi,
        2 => @abs(x) - 2.0 / std.math.pi,
        3 => (if (p - @floor(p * 2) * 0.5 < 0.25) @abs(x) else 0) - 1.0 / std.math.pi,
    };
}
fn loudness(model: Model, level: f32) f32 {
    const steps = even(level * 15);
    return switch (model) {
        // Two decibels a step.
        .sn => if (steps <= 0) 0 else std.math.pow(f32, 10, -2 * (15 - steps) / 20),
        .pokey, .ay => steps / 15,
        else => level,
    };
}
fn worn(bits: f32, age: f32) u5 {
    return @intFromFloat(bits - even(age));
}
/// The converter of each chip, and the path from its pin.
fn convert(c: *Chip, s: *const Setup, target: f32, hot: f32, cold: f32) f32 {
    const clamp = std.math.clamp;
    const color = s.color;
    const age = s.age;
    const morph = s.morph;
    const x, const near, const gain = switch (s.model) {
        .sn => blk: {
            const x = code(target, worn(8, age * 2));
            c.slew += (if (x < c.slew) clamp(0.92 + cold * 0.04 - hot * 0.03, 0.82, 0.97) else clamp(map(color, 0.12, 0.36) + hot * 0.08 - cold * 0.06 + morph * 0.04, 0.06, 0.48)) * (x - c.slew);
            break :blk .{ c.slew, clamp(0.42 + hot * 0.08 - cold * 0.11, 0.18, 0.56), 1.45 + hot * 0.42 + age * 0.16 };
        },
        .ay => blk: {
            c.slew += clamp(map(color, 0.12, 0.34) + hot * 0.08 - cold * 0.05, 0.07, 0.44) * (code(target, 4) - c.slew);
            break :blk .{ c.slew, clamp(0.28 - cold * 0.06 + morph * 0.04, 0.14, 0.42), 1.35 + hot * 0.35 + age * 0.12 };
        },
        .nes => .{ code(target, worn(5, age)), clamp(map(color, 0.18, 0.62) + hot * 0.10 - cold * 0.10, 0.10, 0.74), 1.75 + hot * 0.28 + morph * 0.18 },
        .sid => .{ std.math.tanh(code(target, worn(12, age * 3)) * (map(color, 1.2, 3.8) + hot * 1.2 + morph * 0.55 - cold * 0.38)), clamp(0.18 + hot * 0.04 - cold * 0.05, 0.08, 0.28), 1.8 + hot * 0.35 + age * 0.18 },
        .pokey => .{ code(target, 4), clamp(0.68 + hot * 0.06 - cold * 0.10, 0.46, 0.82), 1.7 + hot * 0.30 + age * 0.15 },
        .opl => blk: {
            const x = code(target, worn(10, age * 2));
            const jump = x - c.last;
            if (@abs(jump) > 0.45 - hot * 0.06 - morph * 0.04) c.glitch += jump * (map(color, 0.015, 0.08) + hot * 0.035 + age * 0.020);
            c.last = x;
            c.glitch *= clamp(0.35 + age * 0.08 + cold * 0.04, 0.24, 0.50);
            break :blk .{ x + c.glitch, clamp(0.20 + hot * 0.04 - cold * 0.05, 0.12, 0.29), 1.42 + hot * 0.26 + morph * 0.16 };
        },
        .gameboy => .{ code(target, 4), clamp(0.62 + hot * 0.06 - cold * 0.08, 0.35, 0.88), 1.40 + hot * 0.25 + age * 0.12 },
        .scc => .{ code(target, worn(8, age * 2)), clamp(0.72 + hot * 0.05 - cold * 0.08, 0.40, 0.92), 1.30 + hot * 0.20 + morph * 0.12 },
        .vrc6 => .{ code(target, worn(6, age)), clamp(map(color, 0.30, 0.70) + hot * 0.08 - cold * 0.08, 0.20, 0.82), 1.60 + hot * 0.28 + morph * 0.15 },
    };
    c.board += near * (x - c.board);
    // The mixer of the NES gives way to loud signals.
    return std.math.tanh((if (s.model == .nes) c.board / (1 + 0.45 * @abs(c.board)) else c.board) * gain);
}

const gameboy = [4][32]u8{
    .{ 8, 9, 10, 12, 13, 14, 14, 15, 15, 15, 14, 14, 13, 12, 10, 9, 8, 6, 5, 3, 2, 1, 1, 0, 0, 0, 1, 1, 2, 3, 5, 6 },
    .{ 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13, 14, 14, 15, 15 },
    @as([8]u8, @splat(15)) ++ @as([24]u8, @splat(0)),
    .{ 8, 10, 13, 14, 15, 14, 13, 10, 8, 5, 2, 1, 0, 1, 2, 5, 8, 10, 13, 14, 15, 14, 13, 10, 8, 5, 2, 1, 0, 1, 2, 5 },
};
const scc = [4][32]i16{
    .{ 0, 25, 49, 70, 90, 106, 117, 125, 127, 125, 117, 106, 90, 70, 49, 25, 0, -25, -49, -70, -90, -106, -117, -125, -127, -125, -117, -106, -90, -70, -49, -25 },
    .{ -128, -120, -111, -103, -95, -87, -79, -70, -62, -54, -46, -38, -29, -21, -13, -5, 3, 11, 20, 28, 36, 44, 53, 61, 69, 77, 85, 94, 102, 110, 118, 127 },
    @as([16]i16, @splat(100)) ++ @as([16]i16, @splat(-100)),
    .{ 0, 49, 90, 117, 127, 117, 90, 49, 0, -49, -90, -117, -127, -117, -90, -49, 0, 49, 90, 117, 127, 117, 90, 49, 0, -49, -90, -117, -127, -117, -90, -49 },
};
