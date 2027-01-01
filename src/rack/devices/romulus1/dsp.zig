//! Romulus1 experimental string cabinet. One waveguide per voice and per String.
//! Only the delay-bearing module allocates a circular buffer at creation time.
const std = @import("std");
const Module = @import("../../module.zig");
const sig = @import("../../signal.zig");
const v = @import("../../vintage.zig");
const audio = v.audio;
const cv = v.cv;
const knob = v.knob;
const range = v.range;
const clamp = std.math.clamp;
const Self = @This();
pub const Kind = enum { rm_strike, rm_string, rm_bridge, rm_body };
pub fn describe(k: Kind) *const Module.Descriptor {
    const d = comptime std.enums.EnumArray(Kind, Module.Descriptor).init(.{
        .rm_strike = .{ .name = "Romulus1 Hammer", .what = "Contact exciter", .words = "strike bow mallet friction felt", .in = &.{ cv("Gate"), cv("Velo"), cv("Press") }, .out = &.{ audio("Out"), audio("Bow"), cv("Impact") }, .params = &.{ range("Time ms", 1, 80, 12), knob("Hardness", 50), knob("Strike", 75), knob("Bow", 6), knob("Pressure", 36), knob("Grain", 58), knob("Velocity", 72), knob("Level", 72) } },
        .rm_string = .{ .name = "Romulus1 String", .what = "Waveguide", .words = "delay line pluck resonator string pickup", .in = &.{ cv("Pitch"), cv("Gate"), cv("Bend"), audio("Force") }, .out = &.{ audio("Out"), audio("Bridge") }, .params = &.{ range("Tune", -24, 24, 0), range("Fine", -100, 100, 0), range("T60 ms", 100, 15000, 3400), knob("Loss", 31), knob("Pickup", 32), knob("Driver", 15), knob("Damp", 65), knob("Level", 76) } },
        .rm_bridge = .{ .name = "Romulus1 Bridge", .what = "Stereo coupling", .words = "paired string bridge pickup summing difference", .in = &.{ audio("A"), audio("B"), cv("Mix") }, .out = &.{ audio("Out"), audio("Side") }, .params = &.{ knob("Blend", 38), knob("Width", 74), knob("Saturate", 27), knob("Contact", 16), knob("Focus", 77), knob("Balance", 50), knob("Mix CV", 25), knob("Level", 75) } },
        .rm_body = .{ .name = "Romulus1 Body", .what = "Six modes", .words = "resonant body plate wood metal ceramic", .in = &.{ audio("In"), cv("Size"), cv("Mix") }, .out = &.{ audio("Out"), audio("Wet") }, .params = &.{ v.choice("Material", &.{ "Wood", "Brass", "Clay" }, 0), range("Base Hz", 55, 900, 196), knob("Ring", 48), knob("Air", 46), knob("Spread", 33), knob("Size CV", 18), knob("Mix", 34), knob("Level", 77) } },
    });
    return d.getPtrConst(k);
}
const size = 16384;
kind: Kind,
lanes: [sig.voices]Lane = @splat(.{}),
memory: []f32 = &.{},
pub fn create(a: std.mem.Allocator, k: Kind, id: u32) !*Self {
    const x = try a.create(Self);
    errdefer a.destroy(x);
    x.* = .{ .kind = k };
    if (k == .rm_string) {
        x.memory = try a.alloc(f32, size * sig.voices);
        @memset(x.memory, 0);
    }
    for (&x.lanes, 1..) |*l, n| l.seed = (id *% 2654435761 +% @as(u32, @intCast(n)) *% 1103515245) | 1;
    return x;
}
pub fn destroy(x: *Self, a: std.mem.Allocator) void {
    a.free(x.memory);
    a.destroy(x);
}
const Mode = struct {
    a: f32 = 0,
    b: f32 = 0,
    // Trapezoidal state variable bandpass with unity peak and bounded cutoff.
    fn tick(self: *Mode, drive: f32, ratio: f32, k: f32) f32 {
        const g = @tan(std.math.pi * @min(0.44, ratio));
        const bp = (self.a + g * (drive - self.b)) / (1 + g * (g + k));
        const lp = self.b + g * bp;
        self.a = 2 * bp - self.a;
        self.b = 2 * lp - self.b;
        return k * bp;
    }
};
const Lane = struct {
    seed: u32 = 1,
    held: bool = false,
    hit: f32 = 0,
    noise: f32 = 0,
    prev: f32 = 0,
    pos: usize = 0,
    phase: f32 = 0,
    tone: sig.Pair = @splat(0),
    modes: [2][6]Mode = @splat(@splat(.{})),
    fn random(l: *Lane) f32 {
        l.seed = l.seed *% 1664525 +% 1013904223;
        return @as(f32, @floatFromInt(l.seed >> 8)) / 8388608 - 1;
    }
    fn read(l: *Lane, buf: []const f32, d: f32) f32 {
        const whole: usize = @intFromFloat(d);
        const j = (l.pos -% whole) & (size - 1);
        return buf[j] + (d - @floor(d)) * (buf[(j -% 1) & (size - 1)] - buf[j]);
    }
};
fn unit(x: f32) f32 {
    return clamp(x, 0, 1);
}
fn input(in: *const Module.Inputs, j: usize, n: usize, i: usize) sig.Pair {
    return @min(sig.both(6), @max(sig.both(-6), Module.finite(in.get(j, n, i))));
}
const ratios = [3][6]f32{ .{ 1, 1.51, 2.09, 2.64, 3.91, 5.12 }, .{ 1, 2.71, 4.13, 5.43, 8.21, 10.4 }, .{ 1, 1.73, 2.32, 3.47, 4.8, 6.6 } };
pub fn process(x: *Self, m: *Module, in: *const Module.Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
    if (from == 0) _ = m.follow(ctx.frames);
    const s = m.smooth;
    const sr = m.rate;
    for (x.lanes[0..in.voices], 0..) |*l, n| {
        if (x.kind == .rm_string and in.asleep >> @intCast(n) & 1 != 0) {
            for (m.out) |*port| @memset(port.audio.data[n][from..to], sig.both(0));
            l.held = false;
            continue;
        }
        for (from..to) |i| switch (x.kind) {
            .rm_strike => {
                const gate = in.cvAt(0, n, i) > 0.5;
                if (gate and !l.held) l.hit = if (in.count[1] == 0) 1 else 1 - s[6] * 0.01 * (1 - unit(in.cvAt(1, n, i)));
                l.held = gate;
                const white = l.random();
                l.noise += (0.03 + s[1] * 0.0096) * (white - l.noise);
                const bow = if (gate) (s[3] + s[4] * unit(in.cvAt(2, n, i))) * 0.001 * (white - l.noise * s[5] * 0.01) else 0;
                const strike = l.hit * l.noise * s[2] * 0.01;
                m.out[0].audio.data[n][i] = sig.both((bow + strike) * s[7] * 0.01);
                m.out[1].audio.data[n][i] = sig.both(bow);
                m.out[2].cv.data[n][i] = l.hit;
                l.hit *= @exp(-1000 / (s[0] * sr));
            },
            .rm_string => {
                const buf = x.memory[n * size ..][0..size];
                const gate = in.count[1] == 0 or in.cvAt(1, n, i) > 0.5;
                const hz = clamp(v.middle * @exp2(clamp(in.cvAt(0, n, i) + s[0] / 12 + s[1] / 1200 + in.cvAt(2, n, i) / 6, -12, 9)), sr / (size - 2), sr * 0.33);
                const period = sr / hz;
                const loss = s[3] * 0.0049;
                // The loop damper delays low frequencies by approximately loss samples.
                const y = l.read(buf, period - loss);
                const pickup = l.read(buf, @max(1, period * (0.05 + 0.0045 * s[4])));
                const force = input(in, 3, n, i);
                if (gate and !l.held) {
                    l.phase = 0;
                    l.hit = if (in.count[3] == 0) 1 else 0;
                }
                l.held = gate;
                const impulse = l.hit * l.random() * 0.28;
                l.hit *= @exp(-1 / period);
                l.phase = @mod(l.phase + 1 / period, 1);
                const sustain = if (gate) @sin(std.math.tau * l.phase) * s[5] * 0.00025 else 0;
                const t60 = s[2] * 0.001 / (if (gate) @as(f32, 1) else 1 + s[6] * 0.24);
                const gain = @exp(-6.907755 / (t60 * hz));
                const feedback = (y * (1 - loss) + loss * l.prev) * gain;
                l.prev = y;
                buf[l.pos] = std.math.tanh(feedback + impulse + sustain + 0.5 * (force[0] + force[1]));
                l.pos = (l.pos + 1) & (size - 1);
                m.out[0].audio.data[n][i] = sig.both((y - 0.65 * pickup) * s[7] * 0.01);
                m.out[1].audio.data[n][i] = sig.both(y);
            },
            .rm_bridge => {
                const a = input(in, 0, n, i);
                const b = input(in, 1, n, i);
                const t = unit((s[0] + in.cvAt(2, n, i) * s[6]) * 0.01);
                const mid = (a[0] + a[1]) * (1 - t) * 0.5 + (b[0] + b[1]) * t;
                const side = (a[0] - b[0]) * s[1] * 0.005;
                const cross = a[0] * b[0] * s[3] * 0.01;
                inline for (0..2) |c| {
                    const raw = mid + cross + (if (c == 0) side else -side);
                    l.tone[c] += (0.02 + 0.0098 * s[4]) * (raw - l.tone[c]);
                    const pan = if (c == 0) 1.5 - s[5] * 0.01 else 0.5 + s[5] * 0.01;
                    m.out[0].audio.data[n][i][c] = std.math.tanh(l.tone[c] * (1 + s[2] * 0.025)) * pan * s[7] * 0.01;
                }
                m.out[1].audio.data[n][i] = sig.both(side);
            },
            .rm_body => {
                const a = input(in, 0, n, i);
                const base = s[1] * @exp2(clamp(-in.cvAt(1, n, i) * s[5] * 0.01, -3, 3));
                const wet = unit(s[6] * 0.01 + in.cvAt(2, n, i) * 0.5);
                const k = 0.32 * @exp2(-s[2] * 0.05);
                inline for (0..2) |c| {
                    var r: f32 = 0;
                    for (&l.modes[c], ratios[@intCast(m.nearest(0))], 0..) |*mode, ratio, j| {
                        const ix: f32 = @floatFromInt(j);
                        const freq = base * ratio * (1 + (if (c == 0) @as(f32, -1) else 1) * s[4] * 0.00009 * ix) / sr;
                        const bp = mode.tick(a[c], freq, k);
                        r += bp * unit((0.45 - freq) * 25) / (1 + ix * (1 - s[3] * 0.01));
                    }
                    const body = std.math.tanh(r * 2);
                    m.out[1].audio.data[n][i][c] = body;
                    m.out[0].audio.data[n][i][c] = (a[c] + wet * (body - a[c])) * s[7] * 0.01;
                }
            },
        };
    }
}
