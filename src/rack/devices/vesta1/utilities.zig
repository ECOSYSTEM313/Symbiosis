//! Patchable building blocks for a bank of oscillators and two independent
//! contours. All native jacks run per sample.
const seq = @import("sequencer.zig");
const std = @import("std");
const sig = @import("../../signal.zig");
const Module = @import("../../module.zig");
const vintage = @import("../../vintage.zig");
const audio = vintage.audio;
const cv = vintage.cv;
const knob = vintage.knob;
const range = vintage.range;
const curved = vintage.curved;
const both = sig.both;
const clamp = std.math.clamp;

pub const Kind = enum { trident, geyser, spillway, headwaters, twin_lag, prism_cv, vesta1_steps, vesta1_relay };

pub fn describe(kind: Kind) *const Module.Descriptor {
    const table = comptime std.enums.EnumArray(Kind, Module.Descriptor).init(.{
        .vesta1_steps = seq.sequencer,
        .vesta1_relay = seq.router,
        .twin_lag = .{
            .name = "Vesta1 Lag",
            .what = "Dual gate delay",
            .words = "cabinet moog modular 911A trigger delay gate cascade parallel",
            .in = &.{ cv("Gate"), cv("Time"), cv("Reset") },
            .out = &.{ cv("A"), cv("B") },
            .params = &.{ range("A MS", 0, 4000, 95), range("B MS", 0, 4000, 480), vintage.choice("MODE", &.{ "Parallel", "Series" }, 0), range("TIME CV", -100, 100, 50) },
        },
        .prism_cv = .{
            .name = "Vesta1 Prism",
            .what = "Filter CV mixer",
            .words = "cabinet moog modular 992 routing attenuverter inversion offset",
            .in = &.{ cv("A"), cv("B"), cv("C"), cv("D") },
            .out = &.{ cv("Sum"), cv("Inverse") },
            .params = &.{ range("A", -100, 100, 100), range("B", -100, 100, 50), range("C", -100, 100, 25), range("D", -100, 100, 25), range("BIAS", -100, 100, 0) },
        },
        .trident = .{
            .name = "Vesta1 Triad",
            .what = "Three pitches + PWM",
            .words = "cabinet oscillator controller 921A detune interval spread pulse width",
            .in = &.{ cv("Pitch"), cv("Bend"), cv("Spread"), cv("PWM") },
            .out = &.{ cv("A"), cv("B"), cv("C"), cv("Width") },
            .params = &.{ range("B TUNE", -24, 24, 0), range("C TUNE", -24, 24, 0), range("DETUNE", 0, 50, 6), range("BEND", -24, 24, 2), range("PWM AMT", -100, 100, 100), range("WIDTH", -100, 100, 0) },
        },
        .geyser = .{
            .name = "Vesta1 Cycle",
            .what = "Cycling AR envelope",
            .words = "cabinet attack release one shot loop contour trigger function generator end of cycle",
            .in = &.{ cv("Gate"), cv("Trig"), cv("Velo"), cv("Time") },
            .out = &.{ cv("Env"), cv("Inverse"), cv("End") },
            .params = &.{ curved("ATTACK", 1, 10000, 12), curved("RELEASE", 1, 10000, 380), vintage.choice("MODE", &.{ "Gate", "One shot", "Cycle" }, 0), range("CURVE", -100, 100, 35), knob("VELO", 0) },
        },
        .spillway = .{
            .name = "Vesta1 Mix",
            .what = "Four into saturation",
            .words = "cabinet stereo mixer CP3 bias asymmetric drive inverter clean",
            .in = &.{ audio("A"), audio("B"), audio("C"), audio("D"), cv("Drive") },
            .out = &.{ audio("Out"), audio("Inverse"), audio("Clean") },
            .params = &.{ knob("A", 50), knob("B", 50), knob("C", 50), knob("D", 50), range("DRIVE DB", 0, 24, 3), range("BIAS", -100, 100, 0), knob("LEVEL", 70) },
        },
        .headwaters = .{
            .name = "Vesta1 VCA",
            .what = "Linear + exponential VCA",
            .words = "cabinet stereo dual voltage controlled amplifier velocity pan balance",
            .in = &.{ audio("A"), audio("B"), cv("Lin"), cv("Exp"), cv("Velo"), cv("Pan") },
            .out = &.{ audio("Out"), audio("Linear"), audio("Curve") },
            .params = &.{ knob("A", 65), knob("B", 0), knob("VELO", 0), range("PAN", -100, 100, 0), knob("PAN AMT", 100) },
        },
    });
    return table.getPtrConst(kind);
}

pub const State = union(Kind) {
    trident,
    geyser: [sig.voices]Contour,
    spillway,
    headwaters,
    twin_lag: [sig.voices]Lag,
    prism_cv,
    vesta1_steps: [sig.voices]seq.Lane,
    vesta1_relay: [sig.voices]seq.Switch,

    pub fn init(kind: Kind) State {
        return switch (kind) {
            .vesta1_steps => .{ .vesta1_steps = @splat(.{}) },
            .vesta1_relay => .{ .vesta1_relay = @splat(.{}) },
            .twin_lag => .{ .twin_lag = @splat(.{}) },
            .geyser => .{ .geyser = @splat(.{}) },
            inline else => |k| @unionInit(State, @tagName(k), {}),
        };
    }

    pub fn process(state: *State, m: *Module, in: *const Module.Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
        if (from == 0) _ = m.follow(ctx.frames);
        const s = m.smooth;
        switch (state.*) {
            .vesta1_steps => |*lanes| seq.run(lanes, m, in, ctx, from, to),
            .vesta1_relay => |*lanes| seq.route(lanes, m, in, ctx, from, to),
            .twin_lag => |*voices| {
                @memset(voices[in.voices..], .{});
                for (voices[0..in.voices], 0..) |*lag, v| {
                    for (from..to) |i| {
                        const gate = read(in, 0, v, i) >= 0.5;
                        if (!gate or read(in, 2, v, i) >= 0.5) {
                            lag.* = .{ .held = gate };
                        } else if (!lag.held) {
                            // Latch timing on note-on so automation cannot retrigger a held key.
                            const scale = m.rate * 0.001 * @exp2(clamp(read(in, 1, v, i) * s[3] * 0.02, -2, 2));
                            lag.held = true;
                            lag.a = @intFromFloat(@round(s[0] * scale));
                            lag.b = @as(u32, @intFromFloat(@round(s[1] * scale))) + if (m.nearest(2) == 1) lag.a else 0;
                        }
                        m.out[0].cv.data[v][i] = if (gate and lag.elapsed >= lag.a) 1 else 0;
                        m.out[1].cv.data[v][i] = if (gate and lag.elapsed >= lag.b) 1 else 0;
                        if (gate and lag.elapsed < @max(lag.a, lag.b) and lag.a != std.math.maxInt(u32)) lag.elapsed += 1;
                    }
                }
            },
            .prism_cv => {
                for (0..in.voices) |v| {
                    for (from..to) |i| {
                        var total = s[4];
                        inline for (0..4) |j| total += s[j] * read(in, j, v, i);
                        const sum = clamp(total * 0.01, -1, 1);
                        m.out[0].cv.data[v][i] = sum;
                        m.out[1].cv.data[v][i] = -sum;
                    }
                }
            },
            .trident => {
                const tune_b = s[0] / 12;
                const tune_c = s[1] / 12;
                const bend = s[3] / 12;
                for (0..in.voices) |v| {
                    for (from..to) |i| {
                        const root = read(in, 0, v, i) + read(in, 1, v, i) * bend;
                        const spread = clamp(s[2] + 50 * read(in, 2, v, i), 0, 100) / 1200;
                        const width = (s[5] + s[4] * read(in, 3, v, i)) * 0.01;
                        m.out[0].cv.data[v][i] = root;
                        m.out[1].cv.data[v][i] = root + tune_b - spread;
                        m.out[2].cv.data[v][i] = root + tune_c + spread;
                        m.out[3].cv.data[v][i] = clamp(width, -1, 1);
                    }
                }
            },
            .geyser => |*voices| {
                const attack = 1000 / (m.rate * @exp2(s[0]));
                const release = 1000 / (m.rate * @exp2(s[1]));
                const mode: Mode = @fromBackingInt(@intCast(m.nearest(2)));
                const curve = s[3] * 0.01;
                @memset(voices[in.voices..], .{});
                for (voices[0..in.voices], 0..) |*x, v| {
                    for (from..to) |i| {
                        const gate = read(in, 0, v, i) >= 0.5;
                        const trig = read(in, 1, v, i) >= 0.5;
                        if ((gate and !x.gate) or (trig and !x.trig)) {
                            x.begin(.attack);
                            x.peak = velocity(in, 2, v, i, s[4]);
                            x.shot = !gate;
                        } else if (!gate and !x.shot and mode != .shot and (x.phase == .attack or x.phase == .hold)) {
                            x.begin(.release);
                        }
                        x.gate = gate;
                        x.trig = trig;
                        const speed = if (in.count[3] == 0) 1 else @exp2(4 * clamp(read(in, 3, v, i), -1, 1));
                        const end = x.advance(mode, attack * speed, release * speed, curve);
                        m.out[0].cv.data[v][i] = x.level;
                        m.out[1].cv.data[v][i] = -x.level;
                        m.out[2].cv.data[v][i] = if (end) 1 else 0;
                    }
                }
            },
            .spillway => {
                const transfer = Wet.init(s[5], s[6]);
                const gain = @exp2(s[4] / 6.0206);
                for (0..in.voices) |v| {
                    if (in.asleep & (@as(u8, 1) << @intCast(v)) != 0) {
                        for (m.out) |*out| @memset(out.audio.data[v][from..to], both(0));
                        continue;
                    }
                    for (from..to) |i| {
                        var mix = both(0);
                        inline for (0..4) |j| mix += Module.finite(in.get(j, v, i)) * both(s[j] * 0.01);
                        const drive = if (in.count[4] == 0) gain else @exp2(clamp(s[4] + 12 * read(in, 4, v, i), 0, 36) / 6.0206);
                        const clean = Module.finite(mix);
                        const wet = transfer.apply(clean, drive);
                        m.out[0].audio.data[v][i] = wet;
                        m.out[1].audio.data[v][i] = -wet;
                        m.out[2].audio.data[v][i] = clean;
                    }
                }
            },
            .headwaters => {
                for (0..in.voices) |v| {
                    for (from..to) |i| {
                        const a = Module.finite(in.get(0, v, i));
                        const b = if (in.count[1] == 0) a else Module.finite(in.get(1, v, i));
                        const gain = velocity(in, 4, v, i, s[2]) * 0.01;
                        const linear = a * both(gain * s[0] * control(in, 2, v, i));
                        const exp = exponential(control(in, 3, v, i));
                        const curved_b = b * both(gain * s[1] * exp);
                        const pan = clamp((s[3] + s[4] * read(in, 5, v, i)) * 0.01, -1, 1);
                        const balance = sig.Pair{ @min(1, 1 - pan), @min(1, 1 + pan) };
                        m.out[0].audio.data[v][i] = Module.finite(linear + curved_b) * balance;
                        m.out[1].audio.data[v][i] = linear;
                        m.out[2].audio.data[v][i] = curved_b;
                    }
                }
            },
        }
    }
};

const Lag = struct {
    held: bool = false,
    elapsed: u32 = 0,
    a: u32 = std.math.maxInt(u32),
    b: u32 = std.math.maxInt(u32),
};

fn read(in: *const Module.Inputs, jack: usize, v: usize, i: usize) f32 {
    const x = in.cvAt(jack, v, i);
    return if (std.math.isFinite(x)) clamp(x, -16, 16) else 0;
}
fn control(in: *const Module.Inputs, jack: usize, v: usize, i: usize) f32 {
    return if (in.count[jack] == 0) 1 else clamp(read(in, jack, v, i), 0, 1);
}
fn velocity(in: *const Module.Inputs, jack: usize, v: usize, i: usize, depth: f32) f32 {
    return 1 - depth * 0.01 * (1 - control(in, jack, v, i));
}
/// These transfers are also used to draw the device panels.
pub fn exponential(x: f32) f32 {
    return (@exp2(4 * x) - 1) / 15;
}
pub fn shape(t: f32, curve: f32) f32 {
    return t + curve * t * (1 - t);
}

pub const Wet = struct {
    bias: sig.Pair,
    offset: sig.Pair,
    level: sig.Pair,

    pub fn init(bias: f32, level: f32) Wet {
        const b = both(bias * 0.0075);
        const offset = saturate(b);
        // Bound both polarities after subtracting the quiescent output.
        return .{ .bias = b, .offset = offset, .level = both(0.01 * level / (1 + @abs(offset[0]))) };
    }
    pub fn apply(transfer: Wet, x: sig.Pair, gain: f32) sig.Pair {
        return (saturate(x * both(gain) + transfer.bias) - transfer.offset) * transfer.level;
    }
};

pub fn saturate(x: sig.Pair) sig.Pair {
    const y = @min(@max(x, both(-1024)), both(1024));
    return y / @sqrt(both(1) + y * y);
}

const Mode = enum { gate, shot, cycle };
const Contour = struct {
    const Phase = enum { idle, attack, hold, release };
    phase: Phase = .idle,
    gate: bool = false,
    trig: bool = false,
    shot: bool = false,
    peak: f32 = 1,
    start: f32 = 0,
    level: f32 = 0,
    // Double precision keeps long, CV-stretched segments on time.
    progress: f64 = 0,

    fn begin(x: *Contour, phase: Phase) void {
        x.phase = phase;
        x.progress = 0;
        x.start = x.level;
    }

    fn advance(x: *Contour, mode: Mode, attack: f32, release: f32, curve: f32) bool {
        if (x.phase == .hold and mode != .gate) x.begin(.release);
        if (x.phase == .idle or x.phase == .hold) return false;
        const rising = x.phase == .attack;
        x.progress += if (rising) attack else release;
        const done = x.progress >= 1 - 1e-6;
        const t: f32 = if (done) 1 else @floatCast(x.progress);
        const shaped = shape(t, curve);
        const target: f32 = if (rising) x.peak else 0;
        x.level = x.start + (target - x.start) * shaped;
        if (!done) return false;
        x.level = target;
        if (rising) {
            x.begin(if (!x.shot and mode == .gate and x.gate) .hold else .release);
            return false;
        }
        x.begin(if (mode == .cycle and x.gate) .attack else .idle);
        return true;
    }
};

test {
    _ = @import("../cabinet_device_tests.zig");
}
