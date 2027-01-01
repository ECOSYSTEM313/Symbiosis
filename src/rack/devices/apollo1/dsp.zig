//! Apollo1 native voice cards.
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
pub const Kind = enum { ap_core, ap_env, ap_window, ap_return, ap_motion, ap_space };
pub fn describe(k: Kind) *const Module.Descriptor {
    const d = comptime std.enums.EnumArray(Kind, Module.Descriptor).init(.{
        .ap_core = .{ .name = "Apollo1 Solar", .what = "Charge converter", .words = "cs PWM oscillator vco saw diode sine", .in = &.{ cv("Pitch"), cv("PWM"), cv("FM") }, .out = &.{ audio("Out"), audio("Sine"), audio("Saw"), audio("Pulse") }, .params = &.{ range("Tune", -36, 36, 0), range("Fine", -100, 100, 0), knob("Pulse", 34), range("Width", 10, 90, 46), knob("PWM", 36), knob("Noise", 3), knob("Drift", 25), knob("Level", 78) } },
        .ap_env = .{ .name = "Apollo1 Corona", .what = "Touch contour", .words = "pressure velocity bipolar envelope", .in = &.{ cv("Gate"), cv("Velo"), cv("Press") }, .out = &.{ cv("Amp"), cv("Sweep"), cv("Touch") }, .params = &.{ range("Initial", -100, 100, -45), range("Peak", -100, 100, 76), v.curved("Attack", 1, 7000, 84), v.curved("Decay", 3, 9000, 770), knob("Sustain", 76), v.curved("Release", 5, 12000, 820), knob("Impact", 35), knob("Pressure", 65) } },
        .ap_window = .{ .name = "Apollo1 Eclipse", .what = "Dual resonator", .words = "nonlinear high low filter vcf", .in = &.{ audio("In"), cv("Pitch"), cv("Sweep"), cv("Touch"), cv("Open") }, .out = &.{audio("Out")}, .params = &.{ v.curved("HP", 20, 9000, 112), v.curved("LP", 40, 16000, 1400), knob("HP Q", 22), knob("LP Q", 39), knob("Track", 58), range("Width", -100, 100, 54), knob("Parallel", 0), knob("Drive", 39) } },
        .ap_return = .{ .name = "Apollo1 Meridian", .what = "Sine return", .words = "layer balance amplifier vca", .in = &.{ audio("A"), audio("SineA"), audio("B"), audio("SineB"), cv("EnvA"), cv("EnvB") }, .out = &.{audio("Out")}, .params = &.{ knob("Blend", 45), knob("Sine A", 18), knob("Sine B", 37), range("Pan A", -100, 100, -41), range("Pan B", -100, 100, 41), knob("Drive", 33), range("Offset", -100, 100, 4), knob("Level", 74) } },
        .ap_motion = .{ .name = "Apollo1 Orbit", .what = "Voltage steps", .words = "sequence clock lfo", .in = &.{ cv("Gate"), cv("Clock"), cv("Rate") }, .out = &.{ cv("Step"), cv("LFO") }, .params = &.{ range("I", -100, 100, -41), range("II", -100, 100, 12), range("III", -100, 100, 36), range("IV", -100, 100, 67), range("V", -100, 100, 29), range("VI", -100, 100, -12), range("VII", -100, 100, 46), range("VIII", -100, 100, -55) } },
        .ap_space = .{ .name = "Apollo1 Halo", .what = "Ring and bucket", .words = "ensemble bbd delay ring modulation", .in = &.{ audio("In"), cv("Gate"), cv("Mix") }, .out = &.{audio("Out")}, .params = &.{ v.curved("Carrier", 2, 2400, 36), range("Sweep", -60, 60, 23), knob("Ring", 4), range("Rate x10", 1, 100, 6), knob("Depth", 65), knob("Spread", 52), knob("Wet", 27), knob("Level", 77) } },
    });
    return d.getPtrConst(k);
}
kind: Kind,
buckets: [][2]c.Bucket = &.{},
lanes: [sig.voices]Lane = @splat(.{}),
const Lane = struct {
    zener: f64 = 0,
    ramp: c.Ramp = .{},
    touch: c.Touch = .{},
    amp: c.Env = .{},
    env: c.Env = .{},
    stereo: bool = false,
    dual: [2]c.Dual = @splat(.{}),
    ring: c.Ring = .{},
    gate: bool = false,
    last: bool = false,
    step: u3 = 0,
    held: f64 = 0,
    seed: u32 = 1,
    phase: f64 = 0,
};
pub fn create(a: std.mem.Allocator, k: Kind, id: u32) !*Self {
    const x = try a.create(Self);
    x.* = .{ .kind = k };
    for (&x.lanes, 1..) |*l, n| l.seed = (id *% 2654435761 +% @as(u32, @intCast(n)) *% 1103515245) | 1;
    if (k == .ap_space) {
        errdefer a.destroy(x);
        x.buckets = try a.alloc([2]c.Bucket, sig.voices);
        for (x.buckets) |*b| b.* = @splat(.{});
    }
    return x;
}
pub fn destroy(x: *Self, a: std.mem.Allocator) void {
    a.free(x.buckets);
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
        if (x.kind == .ap_core and in.asleep >> @intCast(n) & 1 != 0) {
            for (m.out) |*port| @memset(port.audio.data[n][from..to], sig.both(0));
            continue;
        }
        for (from..to) |i| switch (x.kind) {
            .ap_core => {
                l.phase = @mod(l.phase + (0.14 + 0.013 * @as(f64, @floatFromInt(n))) / fs, 1);
                const hz = clamp(v.middle * @exp2(value(in, 0, n, i) + s[0] / 12 + s[1] / 1200 + value(in, 2, n, i) + @sin(std.math.tau * l.phase) * s[6] / 18000), 1, 0.42 * fs);
                const t: c.Timing = .{};
                const w = c.shapes(l.ramp.p, hz / fs, s[3] * 0.01 + value(in, 1, n, i) * s[4] * 0.005);
                _ = l.ramp.advance(t, t.charge() * hz, fs);
                var noise = c.Noise{ .state = l.seed };
                l.zener += (noise.tick() - l.zener) * (1 - @exp(-std.math.tau * 20000 / fs));
                const y = w.saw + (w.pulse - w.saw) * s[2] * 0.01 + std.math.tanh(l.zener / 0.3) * s[5] * 0.01;
                l.seed = noise.state;
                for ([_]f64{ y, w.sine, w.saw, w.pulse }, 0..) |a, j| m.out[j].audio.data[n][i] = sig.both(scalar(a * s[7] * 0.01));
            },
            .ap_env => {
                const gate = value(in, 0, n, i) > 0.5;
                l.touch.tick(fs, .{ .gate = gate, .velocity = value(in, 1, n, i), .pressure = value(in, 2, n, i) });
                const touch = l.touch.impact * s[6] * 0.01 + l.touch.pressure * s[7] * 0.01;
                var p = c.Contour{ .attack = s[2] * 0.001, .decay = s[3] * 0.001, .steady = s[4] * 0.01, .release = s[5] * 0.001 };
                const amp = l.amp.tick(fs, gate, p);
                p.initial = s[0] * 0.01;
                p.peak = s[1] * 0.01;
                p.steady = 0;
                p.final = p.initial;
                m.out[0].cv.data[n][i] = scalar(amp * (0.77 + touch * 0.45));
                m.out[1].cv.data[n][i] = scalar(l.env.tick(fs, gate, p));
                m.out[2].cv.data[n][i] = scalar(touch);
            },
            .ap_window => {
                const input = Module.finite(in.get(0, n, i));
                const center = value(in, 1, n, i) * s[4] * 0.01 + value(in, 2, n, i) * 2;
                const wide = value(in, 3, n, i) * s[5] * 0.03 + value(in, 4, n, i);
                const fc = [2]f64{ s[0] * @exp2(clamp(center - wide, -10, 10)), s[1] * @exp2(clamp(center + wide, -10, 10)) };
                const q = [2]f64{ 0.55 + s[2] * s[2] * 0.0008, 0.55 + s[3] * s[3] * 0.0008 };
                // Both channels share a solve until their input histories diverge.
                if (!l.stereo and input[0] != input[1]) {
                    l.dual[1] = l.dual[0];
                    l.stereo = true;
                }
                inline for (0..2) |ch| {
                    const d = &l.dual[ch];
                    if (ch == 1 and !l.stereo) {
                        m.out[0].audio.data[n][i][1] = m.out[0].audio.data[n][i][0];
                    } else if (input[ch] == 0 and @abs(d.pole) + @abs(d.high.z1) + @abs(d.high.z2) + @abs(d.low.z1) + @abs(d.low.z2) < 1e-9) {
                        d.* = .{};
                        m.out[0].audio.data[n][i][ch] = 0;
                    } else {
                        d.colored = true;
                        const y = d.tick(fs, input[ch] * (0.5 + s[7] * 0.018), fc, q, 1 + @as(f64, @floatFromInt(n)) * 0.002, s[6] * 0.01);
                        m.out[0].audio.data[n][i][ch] = scalar(y);
                    }
                }
            },
            .ap_return => {
                const a = Module.finite(in.get(0, n, i));
                const sa = Module.finite(in.get(1, n, i));
                const b = Module.finite(in.get(2, n, i));
                const sb = Module.finite(in.get(3, n, i));
                const ga = value(in, 4, n, i) * (1 - s[0] * 0.01);
                const gb = value(in, 5, n, i) * s[0] * 0.01;
                const drive = 0.8 + s[5] * 0.024;
                inline for (0..2) |ch| {
                    const sign: f32 = if (ch == 0) -0.01 else 0.01;
                    const u = c.ampCell((a[ch] + sa[ch] * s[1] * 0.01) * drive, ga, s[6] * 0.00015);
                    const v2 = c.ampCell((b[ch] + sb[ch] * s[2] * 0.01) * drive, gb, -s[6] * 0.00015);
                    m.out[0].audio.data[n][i][ch] = scalar((u * @sqrt(1 + s[3] * sign) + v2 * @sqrt(1 + s[4] * sign)) * s[7] * 0.01);
                }
            },
            .ap_motion => {
                const gate = value(in, 0, n, i) > 0.5;
                const start = gate and !l.gate;
                if (start) {
                    l.phase = 0;
                    l.step = 0;
                }
                const clock = if (in.count[1] > 0) value(in, 1, n, i) > 0.5 else @mod(l.phase * 8, 1) < 0.5;
                if (!start and clock and !l.last) l.step +%= 1;
                l.held += (s[l.step] * 0.01 - l.held) * (1 - @exp(-50 / fs));
                m.out[0].cv.data[n][i] = scalar(l.held);
                m.out[1].cv.data[n][i] = scalar(@sin(std.math.tau * l.phase));
                l.phase = @mod(l.phase + 0.24 * @exp2(clamp(value(in, 2, n, i), -5, 5)) / fs, 1);
                l.last = clock;
                l.gate = gate;
            },
            .ap_space => {
                const a = Module.finite(in.get(0, n, i));
                const p = c.Panel{ .ring_hz = s[0], .ring_oct = s[1] * 0.1, .ring_mix = clamp(s[2] * 0.01 + value(in, 2, n, i) * 0.55, 0, 1) };
                const z = l.ring.tick(fs, value(in, 1, n, i) > 0.5, .{ a[0], a[1] }, &p);
                inline for (0..2) |ch| {
                    const lfo = @sin(std.math.tau * (l.phase + if (ch == 0) 0 else s[5] * 0.005)) * s[4] * 0.015;
                    const wet = x.buckets[n][ch].tick(fs, z[ch], lfo);
                    m.out[0].audio.data[n][i][ch] = scalar((z[ch] + (wet - z[ch]) * s[6] * 0.01) * s[7] * 0.01);
                }
                l.phase = @mod(l.phase + s[3] * 0.1 / fs, 1);
            },
        };
    }
}
