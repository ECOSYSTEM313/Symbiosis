//! Primo1 native voice cards.
const std = @import("std");
const Module = @import("../../module.zig");
const sig = @import("../../signal.zig");
const v = @import("../../vintage.zig");
const c = @import("circuits.zig");
const audio = v.audio;
const cv = v.cv;
const knob = v.knob;
const range = v.range;
const clamp = std.math.clamp;
const Self = @This();
pub const Kind = enum { pr_core, pr_mix, pr_filter, pr_env, pr_amp };
pub fn describe(k: Kind) *const Module.Descriptor {
    const d = comptime std.enums.EnumArray(Kind, Module.Descriptor).init(.{
        .pr_core = .{ .name = "Primo1 Flint", .what = "UJT oscillator", .words = "primo1 capacitor ramp saw pulse vco", .in = &.{ cv("Pitch"), cv("PWM"), cv("FM") }, .out = &.{ audio("Out"), audio("Saw"), audio("Pulse"), audio("Tri") }, .params = &.{ range("Tune", -36, 36, 0), range("Fine", -100, 100, 0), range("Shape", -100, 100, 0), range("Width", 10, 90, 47), range("Temp C", -10, 65, 25), range("Reset", 10, 200, 68), v.choice("Scale", &.{ "Trim", "Raw" }, 0), knob("Level", 78) } },
        .pr_mix = .{ .name = "Primo1 Forge", .what = "Stereo mixer", .words = "noise ring modulator", .in = &.{ audio("A"), audio("B"), cv("Ring") }, .out = &.{ audio("Out"), audio("Product") }, .params = &.{ knob("A", 80), knob("B", 68), knob("Spread", 34), knob("Ring", 6), knob("Noise", 3), knob("Color", 56), knob("Drive", 25), knob("Level", 72) } },
        .pr_filter = .{ .name = "Primo1 Flux", .what = "State variable", .words = "multimode vcf low high band", .in = &.{ audio("In"), cv("Sweep"), cv("Pitch"), cv("Touch") }, .out = &.{ audio("Out"), audio("Low"), audio("Band"), audio("High") }, .params = &.{ v.curved("Hz", 24, 18000, 740), knob("Reso", 32), range("Mode", -100, 100, -100), knob("Drive", 35), range("Sweep", -100, 100, 58), knob("Track", 60), knob("Wear", 28), knob("Level", 75) } },
        .pr_env = .{ .name = "Primo1 Charge", .what = "RC contour", .words = "adsr envelope capacitor", .in = &.{ cv("Gate"), cv("Velo"), cv("Touch") }, .out = &.{ cv("Env"), cv("Inv"), cv("Gate") }, .params = &.{ v.curved("Attack", 1, 6000, 9), v.curved("Decay", 2, 8000, 390), knob("Sustain", 60), v.curved("Release", 4, 9000, 290), knob("Velocity", 35), knob("Pressure", 26), knob("Curve", 40), knob("Depth", 100) } },
        .pr_amp = .{ .name = "Primo1 Lift", .what = "Five volt VCA", .words = "amplifier linear boost", .in = &.{ audio("In"), cv("CV"), cv("Trim") }, .out = &.{audio("Out")}, .params = &.{ v.choice("Law", &.{ "Unity", "+3dB" }, 0), knob("CV", 100), knob("Bias", 0), knob("Slew", 4), knob("Drive", 17), range("Pan", -100, 100, 0), range("Width", 0, 160, 107), knob("Level", 59) } },
    });
    return d.getPtrConst(k);
}
kind: Kind,
lanes: [sig.voices]Lane = @splat(.{}),
const Lane = struct {
    osc: c.Osc = .{},
    filter: [2]c.Filter = @splat(.{}),
    env: c.Envelope = .{},
    prior: sig.Pair = @splat(0),
    noise: f64 = 0,
    gain: f64 = 0,
    seed: u32 = 1,
    phase: f64 = 0,
};
pub fn create(a: std.mem.Allocator, k: Kind, id: u32) !*Self {
    const x = try a.create(Self);
    x.* = .{ .kind = k };
    for (&x.lanes, 1..) |*l, n| l.seed = (id *% 2654435761 +% @as(u32, @intCast(n)) *% 1103515245) | 1;
    return x;
}
pub fn destroy(x: *Self, a: std.mem.Allocator) void {
    a.destroy(x);
}
fn value(in: *const Module.Inputs, j: usize, n: usize, i: usize) f64 {
    return clamp(in.cvAt(j, n, i), -12, 12);
}
fn scalar(x: f64) f32 {
    return @floatCast(clamp(x, -8, 8));
}
pub fn process(x: *Self, m: *Module, in: *const Module.Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
    if (from == 0) _ = m.follow(ctx.frames);
    const s = v.panelValues(m);
    const fs: f64 = m.rate;
    for (x.lanes[0..in.voices], 0..) |*l, n| {
        if (x.kind == .pr_core and in.asleep >> @intCast(n) & 1 != 0) {
            for (m.out) |*port| @memset(port.audio.data[n][from..to], sig.both(0));
            continue;
        }
        for (from..to) |i| switch (x.kind) {
            .pr_core => {
                const base = v.middle * @exp2(value(in, 0, n, i) + s[0] / 12 + s[1] / 1200);
                const hz = clamp(base * (1 + value(in, 2, n, i)), 1, @min(fs * 0.4, 24000));
                const w = l.osc.tick(fs, hz, s[4], s[5], clamp(s[3] * 0.01 + value(in, 1, n, i) * 0.32, 0.06, 0.94), m.nearest(6) == 0);
                const shape = s[2] * 0.01;
                const y = w[0] * (1 - @abs(shape)) + @abs(shape) * if (shape < 0) w[2] else w[1];
                for ([_]f64{ y, w[0], w[1], w[2] }, 0..) |a, j| m.out[j].audio.data[n][i] = sig.both(scalar(a * s[7] * 0.01));
            },
            .pr_mix => {
                const a = Module.finite(in.get(0, n, i));
                const b = Module.finite(in.get(1, n, i));
                const ring = clamp(s[3] * 0.01 + value(in, 2, n, i) * 0.7, 0, 1);
                l.seed = l.seed *% 1664525 +% 1013904223;
                l.noise += (@as(f64, @floatFromInt(l.seed)) / 2147483648 - 1 - l.noise) * (0.01 + s[5] * 0.0099);
                inline for (0..2) |ch| {
                    const side = s[2] * @as(f32, if (ch == 0) 0.01 else -0.01);
                    const sum = (a[ch] * s[0] * (1 + side) + b[ch] * s[1] * (1 - side)) * 0.005;
                    const product = a[ch] * b[ch];
                    m.out[1].audio.data[n][i][ch] = product;
                    m.out[0].audio.data[n][i][ch] = scalar(std.math.tanh((sum * (1 - ring) + product * ring + l.noise * s[4] * 0.01) * (1 + s[6] * 0.025)) * s[7] * 0.01);
                }
            },
            .pr_filter => {
                const input = Module.finite(in.get(0, n, i));
                const fc = clamp(s[0] * @exp2(value(in, 1, n, i) * s[4] * 0.05 + value(in, 2, n, i) * s[5] * 0.01 + value(in, 3, n, i) * 2), 16, 0.41 * fs);
                const mode = s[2] * 0.01;
                inline for (0..2) |ch| {
                    var taps: [3]f64 = @splat(0);
                    for ([_]f64{ (input[ch] + l.prior[ch]) * 0.5, input[ch] }) |sample| {
                        const t = l.filter[ch].tick(fs * 2, sample * (1 + s[3] * 0.03), fc, 0.55 + s[1] * s[1] * 0.001, s[6] * 0.01);
                        for (&taps, t) |*sum, a| sum.* += 0.5 * a;
                    }
                    const y = taps[1] * (1 - @abs(mode)) + @abs(mode) * if (mode < 0) taps[0] else taps[2];
                    for ([_]f64{ y, taps[0], taps[1], taps[2] }, 0..) |a, j| m.out[j].audio.data[n][i][ch] = scalar(std.math.tanh(a) * s[7] * 0.01);
                }
                l.prior = input;
            },
            .pr_env => {
                const gate = value(in, 0, n, i) > 0.5;
                const e = l.env.tick(fs, gate, s[0], s[1], s[2] * 0.01, s[3]);
                const vel = if (in.count[1] == 0) 1 else clamp(value(in, 1, n, i), 0, 1);
                const y = scalar(e * (1 + (e - 1) * s[6] * 0.01) * (1 + (vel - 1) * s[4] * 0.01 + value(in, 2, n, i) * s[5] * 0.01) * s[7] * 0.01);
                m.out[0].cv.data[n][i] = y;
                m.out[1].cv.data[n][i] = -y;
                m.out[2].cv.data[n][i] = if (gate) 1 else 0;
            },
            .pr_amp => {
                const a = Module.finite(in.get(0, n, i));
                const volts = 5 * (value(in, 1, n, i) * s[1] * 0.01 + s[2] * 0.01 + value(in, 2, n, i));
                l.gain += (clamp(volts / 5, 0, 1) - l.gain) * (1 - @exp(-1 / (fs * (0.00004 + s[3] * 0.0002))));
                const gain = l.gain * @as(f64, if (m.nearest(0) == 0) 1 else 1.412537545);
                const mid = (a[0] + a[1]) * 0.5;
                inline for (0..2) |ch| {
                    const pan = clamp(1 + s[5] * @as(f32, if (ch == 0) -0.01 else 0.01), 0, 1);
                    const y = mid + (a[ch] - mid) * s[6] * 0.01;
                    m.out[0].audio.data[n][i][ch] = scalar(c.drive(y * gain, s[4] * 0.01) * pan * s[7] * 0.01);
                }
            },
        };
    }
}
