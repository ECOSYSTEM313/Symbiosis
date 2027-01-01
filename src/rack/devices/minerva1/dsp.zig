//! Minerva1. Per-card comparator cores, relay mixer, clocked memory and nonlinear filter.
const std = @import("std");
const Module = @import("../../module.zig");
const sig = @import("../../signal.zig");
const v = @import("../../vintage.zig");
const eml = @import("eml.zig");
const audio = v.audio;
const cv = v.cv;
const knob = v.knob;
const range = v.range;
const clamp = std.math.clamp;
const Self = @This();
pub const Kind = enum { mn_core, mn_relay, mn_memory, mn_filter };
pub fn describe(k: Kind) *const Module.Descriptor {
    const d = comptime std.enums.EnumArray(Kind, Module.Descriptor).init(.{
        .mn_core = .{ .name = "Minerva1 Arc", .what = "Triangle core", .words = "minerva eml electrocomp oscillator vco comparator", .in = &.{ cv("Pitch"), cv("Color"), cv("FM") }, .out = &.{ audio("Out"), audio("Tri"), audio("Saw"), audio("Pulse") }, .params = &.{ range("Tune", -36, 36, 0), range("Fine", -100, 100, 0), range("Color", -100, 100, -70), range("Skew", -40, 40, 0), knob("Color CV", 50), knob("FM depth", 5), knob("Age", 15), knob("Level", 78) } },
        .mn_relay = .{ .name = "Minerva1 Relay", .what = "Switch and ring", .words = "electronic switch ring modulation", .in = &.{ audio("A"), audio("B"), cv("Balance"), cv("Ring") }, .out = &.{ audio("Out"), audio("Product"), audio("Switch") }, .params = &.{ knob("Balance", 45), knob("Ring", 10), knob("Switch", 12), range("A ms", 1, 4000, 380), range("B ms", 1, 4000, 620), knob("Bleed", 4), range("Slew ms", 1, 100, 8), knob("Level", 78) } },
        .mn_memory = .{ .name = "Minerva1 Memory", .what = "Stepped voltage", .words = "sample track hold noise sequencer quantizer microtonal", .in = &.{ cv("Gate"), cv("Clock"), cv("Source") }, .out = &.{ cv("Held"), cv("Step"), cv("LFO") }, .params = &.{ range("Rate x10", 1, 300, 24), v.choice("Mode", &.{ "Sample", "Track" }, 0), knob("Leak", 9), range("Division", 12, 60, 12), range("I", -12, 12, 0), range("II", -12, 12, 4), range("III", -12, 12, 7), range("IV", -12, 12, 2) } },
        .mn_filter = .{ .name = "Minerva1 Prism", .what = "Multimode VCF", .words = "electrocomp resonant low band high pass", .in = &.{ audio("In"), cv("Cutoff"), cv("Pitch"), cv("Mode") }, .out = &.{ audio("Out"), audio("Low"), audio("Band"), audio("High") }, .params = &.{ v.curved("Hz", 24, 18000, 880), knob("Reso", 27), range("Mode", -100, 100, -92), knob("Drive", 32), range("Sweep", -100, 100, 43), knob("Track", 55), knob("Morph", 15), knob("Level", 72) } },
    });
    return d.getPtrConst(k);
}
kind: Kind,
lanes: [sig.voices]Lane = @splat(.{}),
const Lane = struct {
    osc: eml.Osc = .{},
    expo: eml.Expo = .{},
    filter: [2]eml.Filter = @splat(.{}),
    sw: eml.Switch = .{},
    sample: eml.Sampler = .{},
    phase: f64 = 0,
    seed: u32 = 1,
    last: bool = false,
    gate: bool = false,
    step: u2 = 0,
    glide: f64 = 0,
    prior: sig.Pair = @splat(0),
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
        if (x.kind == .mn_core and in.asleep >> @intCast(n) & 1 != 0) {
            for (m.out) |*port| @memset(port.audio.data[n][from..to], sig.both(0));
            continue;
        }
        for (from..to) |i| switch (x.kind) {
            .mn_core => {
                l.phase = @mod(l.phase + (0.12 + 0.007 * @as(f64, @floatFromInt(n))) / fs, 1);
                const oct = value(in, 0, n, i) + s[0] / 12 + s[1] / 1200 + value(in, 2, n, i) * s[5] * 0.01 + @sin(std.math.tau * l.phase) * s[6] / 24000;
                const hz = l.expo.tick(fs, v.middle, oct, false);
                const skew = s[3] * 0.01;
                const w = l.osc.tick(fs, hz, skew);
                // Subtract the duty-dependent DC of the two switched outputs.
                const ac = eml.Waves{ .tri = w.tri, .saw = w.saw - 0.5 * skew, .square = w.square - skew };
                const level = s[7] * 0.01;
                for ([_]f64{ ac.color(s[2] * 0.01 + value(in, 1, n, i) * s[4] * 0.01), ac.tri, ac.saw, ac.square }, 0..) |a, j| m.out[j].audio.data[n][i] = sig.both(scalar(a * level));
            },
            .mn_relay => {
                const a = Module.finite(in.get(0, n, i));
                const b = Module.finite(in.get(1, n, i));
                const sel = l.sw.tick(fs, 0, 1, s[3] * 0.001, s[4] * 0.001);
                l.glide += (sel - l.glide) * (1 - @exp(-1000 / (fs * s[6])));
                const balance = clamp(s[0] * 0.01 + value(in, 2, n, i), 0, 1);
                const ring = clamp(s[1] * 0.01 + value(in, 3, n, i), 0, 1);
                inline for (0..2) |c| {
                    const z = eml.ring(a[c], b[c], s[5] * 0.01);
                    const ab = a[c] + (b[c] - a[c]) * balance;
                    const switched = a[c] + (b[c] - a[c]) * l.glide;
                    const mix = ab + (switched - ab) * s[2] * 0.01;
                    m.out[0].audio.data[n][i][c] = scalar((mix + (z - mix) * ring) * s[7] * 0.01);
                    m.out[1].audio.data[n][i][c] = scalar(z);
                    m.out[2].audio.data[n][i][c] = scalar(switched);
                }
            },
            .mn_memory => {
                const gate = value(in, 0, n, i) > 0.5;
                const start = gate and !l.gate;
                if (start) {
                    l.phase = 0;
                    l.step = 0;
                    l.sample.last = false;
                }
                const clk = if (in.count[1] > 0) value(in, 1, n, i) > 0.5 else l.phase < 0.5;
                if (!start and clk and !l.last) l.step +%= 1;
                l.seed = l.seed *% 1664525 +% 1013904223;
                const source = if (in.count[2] > 0) value(in, 2, n, i) else @as(f64, @floatFromInt(l.seed >> 8)) / 8388608 - 1;
                m.out[0].cv.data[n][i] = scalar(l.sample.tick(fs, source, clk, m.nearest(1) != 0, s[2] * 0.02));
                m.out[1].cv.data[n][i] = scalar(eml.quantize(m.nearest(4 + @as(usize, l.step)), s[3], 0));
                m.out[2].cv.data[n][i] = scalar(1 - 4 * @abs(l.phase - 0.5));
                l.phase = @mod(l.phase + s[0] * 0.1 / fs, 1);
                l.last = clk;
                l.gate = gate;
            },
            .mn_filter => {
                const input = Module.finite(in.get(0, n, i));
                const fc = l.expo.tick(fs, s[0], value(in, 1, n, i) * s[4] * 0.04 + value(in, 2, n, i) * s[5] * 0.01, true);
                const mode = s[2] * 0.01 + value(in, 3, n, i) * s[6] * 0.01;
                const q = 0.55 + s[1] * s[1] * 0.001;
                inline for (0..2) |c| {
                    var sum: [4]f64 = @splat(0);
                    for ([_]f64{ 0.5 * (l.prior[c] + input[c]), input[c] }) |u| {
                        const t = l.filter[c].tick(2 * fs, u, @min(fc, fs * 0.42), q, 0.45 + s[3] * 0.03);
                        for ([_]f64{ t.mode(mode), t.lp, t.bp, t.hp }, 0..) |a, j| sum[j] += a;
                    }
                    for (sum, 0..) |a, j| m.out[j].audio.data[n][i][c] = scalar(std.math.tanh(a * 0.5) * s[7] * 0.01);
                }
                l.prior = input;
            },
        };
    }
}
