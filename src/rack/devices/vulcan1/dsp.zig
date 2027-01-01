//! Vulcan1. All oscillators, filter integrators and modulation lanes are per voice.
const std = @import("std");
const Module = @import("../../module.zig");
const sig = @import("../../signal.zig");
const v = @import("../../vintage.zig");
const Self = @This();
const audio = v.audio;
const cv = v.cv;
const knob = v.knob;
const range = v.range;
const choice = v.choice;
const Pair = sig.Pair;
const both = sig.both;
const clamp = std.math.clamp;
const tau = std.math.tau;
pub const Kind = enum { vu_core, vu_phase, vu_wave, vu_motion, vu_vector, vu_fold, vu_twin, vu_gate, vu_cloud };
pub fn describe(k: Kind) *const Module.Descriptor {
    const d = comptime std.enums.EnumArray(Kind, Module.Descriptor).init(.{
        .vu_core = .{ .name = "Vulcan1 Core", .what = "Twin analog", .words = "vulcan1 analog oscillator pwm detune sub", .in = &.{ cv("Pitch"), cv("PWM"), cv("FM") }, .out = &.{ audio("Out"), audio("Sub"), audio("Pulse") }, .params = &.{ range("Tune", -24, 24, 0), range("Fine", -100, 100, -4), knob("Spread", 11), knob("Pulse", 40), knob("Width", 48), knob("Sub", 24), knob("Drift", 18), knob("Level", 69) } },
        .vu_phase = .{ .name = "Vulcan1 Phase", .what = "Four operators", .words = "vulcan1 phase fm feedback algorithm operator", .in = &.{ cv("Pitch"), cv("Index"), audio("Mod") }, .out = &.{ audio("Out"), audio("Branch") }, .params = &.{ range("Ratio", 1, 12, 2), range("Ratio B", 1, 12, 3), knob("Index", 26), knob("Index B", 17), knob("Feedback", 7), choice("Route", &.{ "Pair", "Stack", "Ring" }, 0), range("Fine", -100, 100, 6), knob("Level", 61) } },
        .vu_wave = .{ .name = "Vulcan1 Wave", .what = "Wave sequence", .words = "vulcan1 morph harmonic wavetable wave sequencer", .in = &.{ cv("Pitch"), cv("Step"), cv("Scan") }, .out = &.{ audio("Out"), cv("Position") }, .params = &.{ knob("Wave A", 12), knob("Wave B", 76), knob("Wave C", 39), knob("Wave D", 94), knob("Glide", 62), knob("Bright", 67), range("Tune", -24, 24, 12), knob("Level", 59) } },
        .vu_motion = .{ .name = "Vulcan1 Motion", .what = "Probability lanes", .words = "vulcan1 sequencer random probability slew sync clock lfo sample hold", .in = &.{ cv("Gate"), cv("Clock"), cv("Reset") }, .out = &.{ cv("Step"), cv("Orbit"), cv("Chance"), cv("Trig") }, .params = &.{ choice("Speed", &.{ "Half", "Beat", "8th", "16th", "32nd" }, 2), range("Length", 1, 8, 4), range("Cycle", 1, 16, 7), knob("Chance", 87), knob("Slew", 50), knob("Swing", 18), knob("Depth", 65), choice("Order", &.{ "Up", "Down", "Scatter" }, 0) } },
        .vu_vector = .{ .name = "Vulcan1 Vector", .what = "Four corners", .words = "vulcan1 vector xy mixer crossfade stereo", .in = &.{ audio("A"), audio("B"), audio("C"), audio("D"), cv("X"), cv("Y") }, .out = &.{ audio("Out"), audio("Ring") }, .params = &.{ knob("X", 35), knob("Y", 42), range("X CV", -100, 100, 51), range("Y CV", -100, 100, 35), knob("A", 78), knob("B", 72), knob("C", 82), knob("D", 57) } },
        .vu_fold = .{ .name = "Vulcan1 Fold", .what = "Fold and follow", .words = "vulcan1 external audio envelope follower west coast wavefolder ring", .in = &.{ audio("In"), audio("Ring"), cv("Drive") }, .out = &.{ audio("Out"), cv("Follow"), cv("Gate") }, .params = &.{ knob("Drive", 17), range("Bias", -100, 100, 0), knob("Ring", 12), knob("Mix", 27), knob("Tone", 79), knob("Release", 38), knob("Thresh", 20), knob("Level", 77) } },
        .vu_twin = .{ .name = "Vulcan1 Twin", .what = "Dual resonance", .words = "vulcan1 high low pass analog dual filter series parallel", .in = &.{ audio("In"), cv("Sweep"), cv("Edge"), cv("Pitch") }, .out = &.{ audio("Out"), audio("High"), audio("Low") }, .params = &.{ range("HP Hz", 20, 6000, 85), knob("HP Q", 21), range("LP Hz", 60, 18000, 2600), knob("LP Q", 39), range("Sweep", -100, 100, 41), knob("Drive", 22), knob("Track", 26), choice("Path", &.{ "Series", "Parallel", "Band" }, 0) } },
        .vu_gate = .{ .name = "Vulcan1 Bloom", .what = "Optical gate", .words = "vulcan1 lpg low pass gate envelope adsr velocity", .in = &.{ audio("In"), cv("Gate"), cv("Velo"), cv("Open") }, .out = &.{ audio("Out"), cv("Env") }, .params = &.{ range("Attack", 1, 5000, 180), range("Decay", 1, 5000, 760), knob("Sustain", 76), range("Release", 1, 8000, 1050), knob("Color", 76), knob("Memory", 36), knob("Velo", 65), knob("Level", 74) } },
        .vu_cloud = .{ .name = "Vulcan1 Halo", .what = "Stereo ensemble", .words = "vulcan1 stereo chorus ensemble feedback delay", .in = &.{ audio("In"), cv("Rate"), cv("Width") }, .out = &.{ audio("Out"), audio("Wet") }, .params = &.{ range("Time ms", 1, 26, 14), knob("Rate", 23), knob("Depth", 42), knob("Width", 80), knob("Return", 23), knob("Damp", 30), knob("Mix", 31), knob("Level", 85) } },
    });
    return d.getPtrConst(k);
}
const memory = 8192;
kind: Kind,
lanes: [sig.voices]Lane = @splat(.{}),
delay: []Pair = &.{},
pub fn create(a: std.mem.Allocator, k: Kind, id: u32) !*Self {
    const x = try a.create(Self);
    errdefer a.destroy(x);
    x.* = .{ .kind = k };
    if (k == .vu_cloud) {
        x.delay = try a.alloc(Pair, memory * sig.voices);
        @memset(x.delay, both(0));
    }
    for (&x.lanes, 1..) |*l, i| l.seed = (id *% 2654435761 +% @as(u32, @intCast(i)) *% 3119) | 1;
    return x;
}
pub fn destroy(x: *Self, a: std.mem.Allocator) void {
    a.free(x.delay);
    a.destroy(x);
}
fn unit(x: f32) f32 {
    return clamp(x, 0, 1);
}
fn sin(x: f32) f32 {
    return @sin(x * tau);
}
fn soft(x: Pair) Pair {
    return x / @sqrt(both(1) + x * x);
}
fn edge(t: f32, d: f32) f32 {
    if (t < d) {
        const x = t / d;
        return 2 * x - x * x - 1;
    }
    if (t > 1 - d) {
        const x = (t - 1) / d;
        return x * x + 2 * x + 1;
    }
    return 0;
}
fn cutoff(hz: f32, rate: f32) f32 {
    return 1 - @exp(-tau * clamp(hz, 4, rate * 0.45) / rate);
}
const Filter = struct {
    a: Pair = @splat(0),
    b: Pair = @splat(0),
    fn tick(f: *Filter, x: Pair, hz: f32, q: f32, rate: f32) [3]Pair {
        const g = @tan(std.math.pi * clamp(hz, 12, 0.44 * rate) / rate);
        const k = 1.85 - 0.0177 * q;
        const bp = (f.a + both(g) * (x - f.b)) * both(1 / (1 + g * (g + k)));
        const lp = f.b + both(g) * bp;
        f.a = bp + bp - f.a;
        f.b = lp + lp - f.b;
        return .{ lp, bp, x - both(k) * bp - lp };
    }
};
const Lane = struct {
    p: [5]f32 = @splat(0),
    seed: u32 = 1,
    held: bool = false,
    clock: bool = false,
    reset: bool = false,
    target: f32 = 0,
    smooth: f32 = 0,
    prev: f32 = 0,
    level: f32 = 0,
    pos: usize = 0,
    count: u32 = 0,
    color: Pair = @splat(0),
    high: Filter = .{},
    low: Filter = .{},
    attack: bool = false,
    fn phase(l: *Lane, i: usize, step: f32) f32 {
        const p = l.p[i];
        l.p[i] = @mod(p + step, 1);
        return p;
    }
    fn random(l: *Lane) f32 {
        l.seed = l.seed *% 1664525 +% 1013904223;
        return @as(f32, @floatFromInt(l.seed >> 8)) / 16777216;
    }
};
pub fn process(x: *Self, m: *Module, in: *const Module.Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
    if (from == 0) _ = m.follow(ctx.frames);
    const s = m.smooth;
    const sr = m.rate;
    for (x.lanes[0..in.voices], 0..) |*l, n| if (!m.restLane(in, n, from, to)) for (from..to) |i| {
        const io = IO{ .m = m, .in = in, .n = n, .i = i };
        switch (x.kind) {
            .vu_core => {
                const drift = sin(l.phase(3, 0.17 / sr)) * s[6] * 0.09;
                const d = io.pitch(sr, s[0] + (s[1] + drift) / 100 + io.read(2) * 12);
                const e = clamp(d * @exp2(s[2] / 1200), 0.000001, 0.44);
                const a = l.phase(0, d);
                const b = l.phase(1, e);
                const saw = a + b - 1 - (edge(a, d) + edge(b, e)) * 0.5;
                const width = clamp(s[4] * 0.01 + 0.35 * io.read(1), 0.04, 0.96);
                const pulse = @as(f32, if (a < width) 1 else -1) + edge(a, d) - edge(@mod(a - width, 1), d) + 1 - 2 * width;
                const sub = sin(l.phase(2, d * 0.5));
                io.send(0, both((saw + (pulse - saw) * s[3] * 0.01 + sub * s[5] * 0.01) * s[7] * 0.007));
                io.send(1, both(sub * 0.6));
                io.send(2, both(pulse * 0.5));
            },
            .vu_phase => {
                const d = io.pitch(sr, s[6] / 100);
                const a = l.phase(0, d);
                const b = l.phase(1, @min(0.45, d * s[0]));
                const c = l.phase(2, @min(0.45, d * 1.002));
                const f = l.phase(3, @min(0.45, d * s[1]));
                const branch = sin(c + sin(f + l.prev * s[4] * 0.003) * s[3] * 0.006);
                const route = m.nearest(5);
                const mod = sin(b + if (route == 1) branch * 0.5 else 0);
                l.prev = branch;
                const carrier = sin(a + mod * clamp(s[2] * 0.005 + io.read(1) * 0.23, 0, 1) + io.get(2)[0] * 0.3);
                const out = if (route == 0) (carrier + branch) * 0.5 else if (route == 1) carrier else carrier * branch;
                io.send(0, both(out * s[7] * 0.008));
                io.send(1, both(branch * 0.5));
            },
            .vu_wave => {
                const d = io.pitch(sr, s[6]);
                const p = l.phase(0, d);
                const step: usize = @intFromFloat(@mod(@round(io.read(1) * 7), 4));
                const dest = unit(s[step] * 0.01 + io.read(2) * 0.5);
                l.smooth += (dest - l.smooth) * cutoff(1800 / (1 + s[4] * s[4] * 0.08), sr);
                var value = sin(p);
                for (2..17) |h| {
                    const k: f32 = @floatFromInt(h);
                    const taper = unit((0.48 - k * d) * 24);
                    if (taper == 0) break;
                    value += sin(k * p) * taper * (0.5 + 0.5 * @cos((k - 1) * l.smooth * 5)) * s[5] * 0.01 / k;
                }
                io.send(0, both(value * s[7] * 0.006));
                io.control(1, l.smooth);
            },
            .vu_motion => {
                const gate = in.count[0] == 0 or io.read(0) > 0.5;
                const clk = io.read(1) > 0.5;
                const rst = io.read(2) > 0.5;
                const start = (gate and !l.held) or (rst and !l.reset);
                if (start) {
                    l.count = 0;
                    l.p[0] = 0;
                    l.pos = 0;
                    l.target = l.random() * 2 - 1;
                }
                const swing = s[5] * 0.004 * if (l.count % 2 == 0) @as(f32, 1) else -1;
                const speed = @as(f32, @floatCast(ctx.tempo)) / 60 * @exp2(s[0] - 1);
                if (gate and in.count[1] == 0) l.p[0] += speed / (sr * (1 + swing));
                const tick = gate and !start and (if (in.count[1] == 0) l.p[0] >= 1 else clk and !l.clock);
                const len: usize = @intCast(m.nearest(1));
                if (tick) {
                    l.p[0] = 0;
                    l.count +%= 1;
                    if (l.random() * 100 < s[3]) {
                        l.pos = switch (m.nearest(7)) {
                            0 => (l.pos + 1) % len,
                            1 => (l.pos + len - 1) % len,
                            else => @intFromFloat(l.random() * s[1]),
                        };
                        l.target = l.random() * 2 - 1;
                    }
                }
                l.held = gate;
                l.clock = clk;
                l.reset = rst;
                l.smooth += (l.target - l.smooth) * cutoff(500 / (1 + s[4] * s[4] * 0.05), sr);
                io.control(0, @as(f32, @floatFromInt(l.pos % len)) / 7);
                io.control(1, sin((@as(f32, @floatFromInt(l.count % @as(u32, @intCast(m.nearest(2))))) + l.p[0]) / s[2]) * s[6] * 0.01);
                io.control(2, l.smooth * s[6] * 0.01);
                io.control(3, if (start or tick) 1 else 0);
            },
            .vu_vector => {
                const u = unit((s[0] + io.read(4) * s[2]) * 0.01);
                const w = unit((s[1] + io.read(5) * s[3]) * 0.01);
                const a = io.get(0) * both(s[4] * 0.01);
                const b = io.get(1) * both(s[5] * 0.01);
                const c = io.get(2) * both(s[6] * 0.01);
                const d = io.get(3) * both(s[7] * 0.01);
                const top = a + (b - a) * both(u);
                const base = c + (d - c) * both(u);
                io.send(0, top + (base - top) * both(w));
                io.send(1, top * base);
            },
            .vu_fold => {
                const raw = io.get(0);
                const mod = if (in.count[1] > 0) io.get(1) else raw;
                const input = raw + (raw * mod - raw) * both(s[2] * 0.01);
                const gain = clamp(1 + s[0] * 0.08 + io.read(2) * 3, 0.25, 12);
                const bias = both(s[1] * 0.004);
                const folded = fold(input * both(gain) + bias) - bias;
                l.color += (folded - l.color) * both(cutoff(400 + 150 * s[4], sr));
                const power = @reduce(.Max, @abs(raw));
                l.level += (power - l.level) * cutoff(if (power > l.level) 150 else 120 / (1 + s[5]), sr);
                io.send(0, soft((input + (l.color - input) * both(s[3] * 0.01)) * both(s[7] * 0.013)));
                io.control(1, unit(l.level));
                io.control(2, if (l.level > s[6] * 0.01) 1 else 0);
            },
            .vu_twin => {
                const src = soft(io.get(0) * both(1 + s[5] * 0.037));
                const track = io.read(3) * s[6] * 0.01;
                const hp = l.high.tick(src, s[0] * @exp2(clamp(io.read(2) * 2 + track, -8, 8)), s[1], sr)[2];
                const path = m.nearest(7);
                const lp = l.low.tick(if (path == 1) src else soft(hp), s[2] * @exp2(clamp(track + io.read(1) * s[4] * 0.04, -8, 8)), s[3], sr);
                io.send(0, soft(switch (path) {
                    0 => lp[0],
                    1 => (lp[0] + hp) * both(0.5),
                    else => lp[1],
                }));
                io.send(1, soft(hp));
                io.send(2, soft(lp[0]));
            },
            .vu_gate => {
                const gate = io.read(1) > 0.5;
                if (gate and !l.held) {
                    l.attack = true;
                    l.target = if (in.count[2] == 0) 1 else 1 - s[6] * 0.01 * (1 - unit(io.read(2)));
                }
                l.held = gate;
                const dest = if (!gate) @as(f32, 0) else if (l.attack) @as(f32, 1) else s[2] * 0.01;
                const ms = if (!gate) s[3] else if (l.attack) s[0] else s[1];
                l.level += (dest - l.level) * (1 - @exp(-5000 / (sr * ms)));
                if (l.level > 0.992) l.attack = false;
                if (!gate and l.level < 0.000001) l.level = 0;
                l.smooth += (unit(l.level * l.target + io.read(3)) - l.smooth) * cutoff(300 / (1 + s[5] * 0.4), sr);
                const hz = 150 + 17000 * (1 - s[4] * 0.01 * (1 - l.smooth));
                l.color += (io.get(0) - l.color) * both(cutoff(hz, sr));
                io.send(0, l.color * both(l.smooth * s[7] * 0.01));
                io.control(1, l.level);
            },
            .vu_cloud => {
                const ring = x.delay[n * memory ..][0..memory];
                const src = io.get(0);
                const ph = l.phase(0, clamp(0.04 + 0.02 * s[1] + io.read(1), 0.02, 5) / sr);
                const width = unit(s[3] * 0.01 + io.read(2));
                var wet: Pair = undefined;
                inline for (0..2) |j| {
                    const offset = if (j == 0) @as(f32, 0) else width * 0.5;
                    const delay = clamp(s[0] * (1 + s[2] * 0.004 * sin(ph + offset)) * 0.001 * sr, 1, memory - 2);
                    const back: usize = @intFromFloat(delay);
                    const idx = (l.pos + memory - back) % memory;
                    wet[j] = ring[idx][j] + (ring[(idx + memory - 1) % memory][j] - ring[idx][j]) * (delay - @floor(delay));
                }
                l.color += (wet - l.color) * both(cutoff(15500 - 145 * s[5], sr));
                ring[l.pos] = soft(src + Pair{ l.color[1], l.color[0] } * both(s[4] * 0.008));
                l.pos = (l.pos + 1) % memory;
                io.send(0, (src + (wet - src) * both(s[6] * 0.01)) * both(s[7] * 0.01));
                io.send(1, wet);
            },
        }
    };
}
fn fold(x: Pair) Pair {
    return both(1) - @abs(@mod(x + both(1), both(4)) - both(2));
}
const IO = struct {
    m: *Module,
    in: *const Module.Inputs,
    n: usize,
    i: usize,
    fn pitch(o: IO, rate: f32, semitones: f32) f32 {
        return clamp(v.middle * @exp2(clamp(o.read(0) + semitones / 12, -16, 12)) / rate, 0.000001, 0.44);
    }
    fn read(o: IO, j: usize) f32 {
        return clamp(o.in.cvAt(j, o.n, o.i), -16, 16);
    }
    fn get(o: IO, j: usize) Pair {
        return @min(both(8), @max(both(-8), Module.finite(o.in.get(j, o.n, o.i))));
    }
    fn send(o: IO, j: usize, a: Pair) void {
        o.m.out[j].audio.data[o.n][o.i] = a;
    }
    fn control(o: IO, j: usize, a: f32) void {
        o.m.out[j].cv.data[o.n][o.i] = a;
    }
};
