//! Romulus1 modular analog voice and optional paired string resonators.
//! Only the delay-bearing module allocates a circular buffer at creation time.
const circuit = @import("circuits.zig");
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
pub const Kind = enum { rm_strike, rm_string, rm_bridge, rm_body, rm_saw, rm_contour, rm_bus, rm_sum, rm_poles, rm_modes, rm_gain };
pub fn describe(k: Kind) *const Module.Descriptor {
    const d = comptime std.enums.EnumArray(Kind, Module.Descriptor).init(.{
        .rm_saw = .{ .name = "Romulus1 Ramp", .what = "Gated VCO", .words = "romulus1 saw core oscillator pwm", .in = &.{ cv("Pitch"), cv("Gate"), cv("FM"), cv("PWM") }, .out = &.{ audio("Out"), audio("Saw"), audio("Pulse"), audio("Sine"), cv("Tri") }, .params = &.{ range("Tune", -36, 36, 0), range("Fine", -100, 100, 0), knob("Saw", 82), knob("Pulse", 22), knob("Triangle", 0), knob("Sine", 0), range("Width", 2, 98, 50), v.choice("Gate", &.{ "Free", "Cycle" }, 0) } },
        .rm_contour = .{ .name = "Romulus1 Contour", .what = "Delayed ADSR", .words = "transient generator envelope rc delay", .in = &.{ cv("Gate"), cv("Velo"), cv("Time") }, .out = &.{ cv("Env"), cv("Inverse") }, .params = &.{ range("Delay", 0, 5000, 0), v.curved("Attack", 1, 12000, 10), v.curved("Decay", 1, 12000, 570), knob("Sustain", 69), v.curved("Release", 1, 15000, 520), knob("Velocity", 10), range("Time CV", -100, 100, 0), knob("Level", 100) } },
        .rm_bus = .{ .name = "Romulus1 Cross", .what = "4 x 2 CV matrix", .words = "modulation matrix attenuverter", .in = &.{ cv("A"), cv("B"), cv("C"), cv("D") }, .out = &.{ cv("X"), cv("Y") }, .params = &.{ range("AX", -100, 100, 50), range("BX", -100, 100, 0), range("CX", -100, 100, 0), range("DX", -100, 100, 0), range("AY", -100, 100, 0), range("BY", -100, 100, 50), range("CY", -100, 100, 0), range("DY", -100, 100, 0) } },
        .rm_sum = .{ .name = "Romulus1 Sum", .what = "Voice mixer", .words = "audio mix ring noise drive", .in = &.{ audio("A"), audio("B"), audio("C"), cv("Ring") }, .out = &.{ audio("Out"), audio("Product") }, .params = &.{ knob("A", 60), knob("B", 48), knob("C", 0), knob("Noise", 1), knob("Ring", 3), knob("Drive", 17), knob("Spread", 32), knob("Level", 74) } },
        .rm_poles = .{ .name = "Romulus1 Pole", .what = "4-pole lowpass", .words = "nonlinear resonant transistor filter zdf", .in = &.{ audio("In"), cv("Pitch"), cv("Sweep"), cv("Reso") }, .out = &.{audio("Out")}, .params = &.{ v.curved("Hz", 18, 20000, 610), range("Reso", 0, 105, 37), knob("Drive", 36), knob("Track", 60), range("Sweep", -100, 100, 65), knob("Reso CV", 21), knob("Dry", 0), knob("Level", 84) } },
        .rm_modes = .{ .name = "Romulus1 Mode", .what = "State variable", .words = "multimode low high band notch filter", .in = &.{ audio("In"), cv("Pitch"), cv("Sweep"), cv("Reso") }, .out = &.{audio("Out")}, .params = &.{ v.curved("Hz", 18, 20000, 1250), knob("Reso", 15), knob("Low", 65), knob("Band", 36), knob("High", 0), knob("Track", 51), range("Sweep", -100, 100, 30), knob("Level", 70) } },
        .rm_gain = .{ .name = "Romulus1 Cell", .what = "OTA amplifier", .words = "linear exponential vca amplitude", .in = &.{ audio("A"), audio("B"), cv("Env"), cv("Blend"), cv("Gain") }, .out = &.{audio("Out")}, .params = &.{ knob("Blend", 30), knob("Mix CV", 65), v.choice("Curve", &.{ "Linear", "Exp" }, 0), knob("Drive", 37), knob("Bias", 0), knob("Gain CV", 22), knob("Width", 85), knob("Level", 62) } },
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
    vco: circuit.Vco2200 = .{},
    env: circuit.TransientGen = .{},
    pole: [2]circuit.Vcf2100Os2x = @splat(.{}),
    svf: [2]circuit.Vcf2140 = @splat(.{}),
    cell: [2]circuit.Vca2000 = @splat(.{}),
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
    const s = v.panelValues(m);
    const sr = m.rate;
    for (x.lanes[0..in.voices], 0..) |*l, n| {
        if (x.kind == .rm_saw and in.asleep >> @intCast(n) & 1 != 0) {
            for (m.out[0..4]) |*port| @memset(port.audio.data[n][from..to], sig.both(0));
            @memset(m.out[4].cv.data[n][from..to], 0);
            l.vco = .{};
            continue;
        }
        if (x.kind == .rm_string and in.asleep >> @intCast(n) & 1 != 0) {
            for (m.out) |*port| @memset(port.audio.data[n][from..to], sig.both(0));
            l.held = false;
            continue;
        }
        for (from..to) |i| switch (x.kind) {
            .rm_saw => {
                const gate = m.nearest(7) == 0 or in.count[1] == 0 or in.cvAt(1, n, i) > 0.5;
                const hz = v.middle * @exp2(clamp(in.cvAt(0, n, i) + in.cvAt(2, n, i) + s[0] / 12 + s[1] / 1200, -13, 8));
                const pw = clamp(s[6] * 0.01 + in.cvAt(3, n, i) * 0.48, 0.02, 0.98);
                const w = l.vco.tick(hz, pw, gate, 1.0 / sr);
                const pulse = w.pulse - (if (l.vco.running) 2 * pw - 1 else 0);
                const norm = @max(100, s[2] + s[3] + s[4] + s[5]);
                const mix = (w.saw * s[2] + pulse * s[3] + w.tri * s[4] + w.sine * s[5]) / norm;
                for ([_]f32{ mix, w.saw, pulse, w.sine }, 0..) |a, j| m.out[j].audio.data[n][i] = sig.both(a);
                m.out[4].cv.data[n][i] = w.tri;
            },
            .rm_contour => {
                const factor = 0.001 * @exp2(clamp(in.cvAt(2, n, i) * s[6] * 0.03, -4, 4));
                const amp = if (in.count[1] == 0) 1 else 1 - s[5] * 0.01 * (1 - unit(in.cvAt(1, n, i)));
                const y = l.env.tick(in.cvAt(0, n, i) > 0.5, .{ .delay_sec = s[0] * factor, .attack_sec = s[1] * factor, .decay_sec = s[2] * factor, .sustain = s[3] * 0.01, .release_sec = s[4] * factor }, 1.0 / sr);
                const e = @as(f32, @floatCast(y)) * amp * s[7] * 0.01;
                m.out[0].cv.data[n][i] = e;
                m.out[1].cv.data[n][i] = -e;
            },
            .rm_bus => {
                for (0..2) |out| {
                    var a: f32 = 0;
                    for (0..4) |j| a += s[out * 4 + j] * 0.01 * in.cvAt(j, n, i);
                    m.out[out].cv.data[n][i] = clamp(a, -8, 8);
                }
            },
            .rm_sum => {
                const a = input(in, 0, n, i);
                const b = input(in, 1, n, i);
                const c = input(in, 2, n, i);
                const noise = l.random() * s[3] * 0.005;
                const ring = unit(s[4] * 0.01 + in.cvAt(3, n, i));
                inline for (0..2) |j| {
                    const pan = if (j == 0) s[6] * 0.007 else -s[6] * 0.007;
                    const sum = (a[j] * s[0] * (1 + pan) + b[j] * s[1] * (1 - pan) + c[j] * s[2]) * 0.01;
                    const product = a[j] * b[j];
                    m.out[0].audio.data[n][i][j] = std.math.tanh((sum + ring * (product - sum) + noise) * (1 + s[5] * 0.03)) * s[7] * 0.01;
                    m.out[1].audio.data[n][i][j] = product;
                }
            },
            .rm_poles, .rm_modes => {
                const mono = x.kind == .rm_poles;
                const a = input(in, 0, n, i);
                const oct = in.cvAt(1, n, i) * s[if (mono) 3 else 5] * 0.01 + in.cvAt(2, n, i) * s[if (mono) 4 else 6] * 0.05;
                const hz = @min(sr * 0.42, s[0] * @exp2(clamp(oct, -9, 9)));
                const r = clamp(s[1] * 0.01 + in.cvAt(3, n, i) * (if (mono) s[5] * 0.01 else 0.3), 0, 1.05);
                inline for (0..2) |j| {
                    var y: f32 = undefined;
                    if (mono) {
                        l.pole[j].core.drive = 0.5 + s[2] * 0.035;
                        const wet = l.pole[j].tick(a[j], hz, r, 1.0 / sr);
                        y = wet + (a[j] - wet) * s[6] * 0.01;
                    } else {
                        y = l.svf[j].tick(a[j], hz, 0.55 + 15 * r * r, .{ .lp = s[2] * 0.01, .bp = s[3] * 0.01, .hp = s[4] * 0.01 }, 1.0 / sr);
                    }
                    m.out[0].audio.data[n][i][j] = clamp(y, -6, 6) * s[7] * 0.01;
                }
            },
            .rm_gain => {
                const a = input(in, 0, n, i);
                const b = input(in, 1, n, i);
                const t = unit((s[0] + in.cvAt(3, n, i) * s[1]) * 0.01);
                const raw = a + sig.both(t) * (b - a);
                const mid = (raw[0] + raw[1]) * 0.5;
                const e = in.cvAt(2, n, i) + (s[4] + in.cvAt(4, n, i) * s[5]) * 0.01;
                inline for (0..2) |j| {
                    l.cell[j].drive = 0.5 + s[3] * 0.035;
                    const y = l.cell[j].tick(mid + (raw[j] - mid) * s[6] * 0.01, e, if (m.nearest(2) == 0) .linear else .exponential, 1.0 / sr);
                    m.out[0].audio.data[n][i][j] = y * s[7] * 0.01;
                }
            },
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
