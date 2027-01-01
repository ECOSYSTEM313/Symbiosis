//! Polyfusion-inspired Series 2000. Per-voice state survives block boundaries.
const std = @import("std");
const Module = @import("../../module.zig");
const sig = @import("../../signal.zig");
const v = @import("../../vintage.zig");
const Vco = @import("analog").Vco;
const cv = v.cv;
const audio = v.audio;
const Pair = sig.Pair;
const both = sig.both;
const clamp = std.math.clamp;
const Self = @This();
pub const Kind = enum { consus7_random, consus7_vco, consus7_vca, consus7_ring, consus7_lpf, consus7_formant, consus7_stage, consus7_contour, consus7_hold, consus7_mixer };
pub fn describe(k: Kind) *const Module.Descriptor {
    const table = comptime std.enums.EnumArray(Kind, Module.Descriptor).init(.{
        .consus7_random = .{ .name = "Consus7 Random", .what = "Random signal generator", .words = "polyfusion system 2000 modular random signal generator", .in = &.{}, .out = &.{ audio("White"), audio("Pink"), cv("Infra") }, .params = &.{ v.knob("White", 60), v.knob("Pink", 64), v.knob("Infra", 35) } },
        .consus7_vco = .{ .name = "Consus7 VCO", .what = "Voltage controlled oscillator", .words = "polyfusion system 2000 modular voltage controlled oscillator", .in = &.{ cv("Pitch"), cv("Volt"), cv("PWM"), audio("Lock") }, .out = &.{ audio("Sine"), audio("Tri"), audio("Saw"), audio("Pulse") }, .params = &.{ v.choice("Range", &.{ "Low", "125", "250", "500", "1K", "2K" }, 2), v.range("Freq", -100, 100, 0), v.choice("Span", &.{ "2oct", "10oct" }, 0), v.range("Width", 3, 97, 45), v.choice("Core", &.{ "A-B", "D" }, 0), v.range("Fine", -100, 100, 79) } },
        .consus7_vca = .{ .name = "Consus7 VCA", .what = "Dual amplifier", .words = "polyfusion system 2000 modular dual amplifier", .in = &.{ audio("A"), cv("CV1"), audio("B"), cv("CV2") }, .out = &.{ audio("Out"), audio("A"), audio("B") }, .params = &.{ v.knob("Level A", 76), v.knob("Level B", 62) } },
        .consus7_ring = .{ .name = "Consus7 Ring", .what = "Dual ring modulator", .words = "polyfusion system 2000 modular dual ring modulator", .in = &.{ audio("X1"), audio("Y1"), audio("X2"), audio("Y2") }, .out = &.{ audio("A"), audio("B") }, .params = &.{ v.knob("Level A", 75), v.knob("Level B", 75), v.knob("Leak", 4) } },
        .consus7_lpf = .{ .name = "Consus7 LPF", .what = "Voltage controlled low pass", .words = "polyfusion system 2000 modular voltage controlled low pass", .in = &.{ audio("In"), cv("Volt"), cv("Res") }, .out = &.{audio("Out")}, .params = &.{ v.curved("Freq", 40, 20000, 610), v.knob("Reso", 45) } },
        .consus7_formant = .{ .name = "Consus7 Formant", .what = "Variable formant filter", .words = "polyfusion system 2000 modular variable formant filter", .in = &.{ audio("In"), cv("Sweep") }, .out = &.{ audio("Out"), audio("I"), audio("II"), audio("III") }, .params = &.{ v.curved("Freq 1", 50, 16000, 640), v.knob("Q 1", 47), v.knob("Gain 1", 66), v.curved("Freq 2", 50, 16000, 1260), v.knob("Q 2", 47), v.knob("Gain 2", 66), v.curved("Freq 3", 50, 16000, 2920), v.knob("Q 3", 47), v.knob("Gain 3", 66) } },
        .consus7_stage = .{ .name = "Consus7 Stage", .what = "Analog sequencer", .words = "polyfusion system 2000 modular analog sequencer", .in = &.{ cv("Run"), cv("Clock"), cv("Reset"), cv("Rate") }, .out = &.{ cv("Value"), cv("Gate"), cv("Step") }, .params = &.{ v.curved("Rate", 50, 30000, 2400), v.range("Depth", -100, 100, 42), v.range("V1", -100, 100, 0), v.choice("S1", &.{ "Skip", "Run", "Stop" }, 1), v.range("V2", -100, 100, 0), v.choice("S2", &.{ "Skip", "Run", "Stop" }, 1), v.range("V3", -100, 100, 0), v.choice("S3", &.{ "Skip", "Run", "Stop" }, 1), v.range("V4", -100, 100, 0), v.choice("S4", &.{ "Skip", "Run", "Stop" }, 1), v.range("V5", -100, 100, 0), v.choice("S5", &.{ "Skip", "Run", "Stop" }, 1), v.range("V6", -100, 100, 0), v.choice("S6", &.{ "Skip", "Run", "Stop" }, 1), v.range("V7", -100, 100, 0), v.choice("S7", &.{ "Skip", "Run", "Stop" }, 1), v.range("V8", -100, 100, 0), v.choice("S8", &.{ "Skip", "Run", "Stop" }, 1), v.range("V9", -100, 100, 0), v.choice("S9", &.{ "Skip", "Run", "Stop" }, 1), v.range("V10", -100, 100, 0), v.choice("S10", &.{ "Skip", "Run", "Stop" }, 1), v.range("V11", -100, 100, 0), v.choice("S11", &.{ "Skip", "Run", "Stop" }, 1), v.range("V12", -100, 100, 0), v.choice("S12", &.{ "Skip", "Run", "Stop" }, 1), v.range("V13", -100, 100, 0), v.choice("S13", &.{ "Skip", "Run", "Stop" }, 1), v.range("V14", -100, 100, 0), v.choice("S14", &.{ "Skip", "Run", "Stop" }, 1), v.range("V15", -100, 100, 0), v.choice("S15", &.{ "Skip", "Run", "Stop" }, 1), v.range("V16", -100, 100, 0), v.choice("S16", &.{ "Skip", "Run", "Stop" }, 1) } },
        .consus7_contour = .{ .name = "Consus7 Contour", .what = "Dual delayed envelope", .words = "polyfusion system 2000 modular dual delayed envelope", .in = &.{ cv("Gate1"), cv("Gate2") }, .out = &.{ cv("A"), cv("B") }, .params = &.{ v.range("Delay A", 0, 4000, 0), v.curved("Atk A", 1, 16000, 9), v.curved("Dcy A", 1, 16000, 510), v.knob("Sus A", 78), v.curved("Rel A", 1, 16000, 385), v.choice("Gate A", &.{ "Auto", "Hold" }, 0), v.range("Delay B", 0, 4000, 0), v.curved("Atk B", 1, 16000, 38), v.curved("Dcy B", 1, 16000, 510), v.knob("Sus B", 24), v.curved("Rel B", 1, 16000, 560), v.choice("Gate B", &.{ "Auto", "Hold" }, 0) } },
        .consus7_hold = .{ .name = "Consus7 Hold", .what = "Dual sample and hold", .words = "polyfusion system 2000 modular dual sample and hold", .in = &.{ cv("In1"), cv("Trig1"), cv("In2"), cv("Trig2") }, .out = &.{ cv("A"), cv("B") }, .params = &.{ v.range("Scale A", -100, 100, 36), v.range("Scale B", -100, 100, 36) } },
        .consus7_mixer = .{ .name = "Consus7 Mixer", .what = "Four input mixer", .words = "polyfusion system 2000 modular four input mixer", .in = &.{ audio("A"), audio("B"), audio("C"), audio("D") }, .out = &.{audio("Out")}, .params = &.{ v.knob("A", 60), v.knob("B", 42), v.knob("C", 13), v.knob("D", 4) } },
    });
    return table.getPtrConst(k);
}

const Env = struct {
    phase: enum { idle, delay, rise, fall, sustain, release } = .idle,
    held: bool = false,
    remaining: f32 = 0,
    value: f32 = 0,
    fn tick(e: *Env, gate: bool, s: []const f32, rate: f32) f32 {
        if (gate and !e.held) {
            e.phase = .delay;
            e.remaining = @round(rate * s[0] * 0.001);
        }
        if (!gate and e.held) e.phase = .release;
        e.held = gate;
        if (e.phase == .delay and e.remaining <= 0) e.phase = .rise;
        switch (e.phase) {
            .idle => {},
            .delay => e.remaining -= 1,
            .rise => {
                e.value = @min(1, e.value + 1000 / (rate * @exp2(s[1])));
                if (e.value == 1) e.phase = .fall;
            },
            .fall => {
                e.value = @max(s[3] * 0.01, e.value - 1000 / (rate * @exp2(s[2])));
                if (e.value <= s[3] * 0.01) e.phase = .sustain;
            },
            .sustain => e.value = s[3] * 0.01,
            .release => {
                e.value = @max(0, e.value - 1000 / (rate * @exp2(s[4])));
                if (e.value == 0) e.phase = .idle;
            },
        }
        return e.value;
    }
};
const Seq = struct {
    stage: usize = 0,
    phase: f64 = 0,
    playing: bool = false,
    stopped: bool = false,
    clock: bool = false,
    reset: bool = false,
    valid: bool = false,
    fn seek(a: *Seq, m: *Module, start: usize) void {
        a.valid = false;
        for (0..16) |offset| {
            const j = (start + offset) % 16;
            const mode = m.nearest(3 + j * 2);
            if (mode == 0) continue;
            a.stage = j;
            a.valid = true;
            a.stopped = mode == 2;
            return;
        }
    }
    fn tick(a: *Seq, m: *Module, run: bool, reset: bool, external: ?bool, hz: f32, rate: f32) [3]f32 {
        const clock = external orelse false;
        const restart = run and (!a.playing or (reset and !a.reset));
        const rising = clock and !a.clock;
        a.reset = reset;
        a.clock = clock;
        a.playing = run;
        if (!run) return @splat(0);
        if (restart) {
            a.phase = 0;
            a.seek(m, 0);
        } else if (!a.stopped) {
            a.phase += @as(f64, hz) / rate;
            if (if (external != null) rising else a.phase >= 1) {
                a.phase = if (external != null) 0 else a.phase - 1;
                a.seek(m, a.stage + 1);
            }
        }
        if (!a.valid) return @splat(0);
        return .{ m.smooth[2 + 2 * a.stage] * m.smooth[1] * 0.0001, if (!a.stopped and (external orelse (a.phase < 0.5))) 1 else 0, @as(f32, @floatFromInt(a.stage)) / 15 };
    }
};
// Four trapezoidal integrators. Solve y = h*tanh(x-k*y) + history
// with bounded Newton iterations before committing any capacitor state.
const Ladder = struct {
    z: [4]Pair = @splat(@splat(0)),
    prev: Pair = @splat(0),
    fn tick(l: *Ladder, input: Pair, hz: f32, res: f32, rate: f32) Pair {
        const g = @tan(std.math.pi * hz / (2 * rate));
        const a = both(g / (1 + g));
        const h = a * a * a * a;
        const k = both(4.35 * res);
        var out = both(0);
        for ([2]Pair{ (input + l.prev) * both(0.5), input }) |x| {
            var history = both(0);
            for (l.z) |z| history = history * a + (both(1) - a) * z;
            var y = history;
            for (0..4) |_| {
                const t = saturate(x - k * y);
                y -= (y - history - h * t) / (both(1) + h * k * (both(1) - t * t));
            }
            var u = saturate(x - k * y);
            for (&l.z) |*z| {
                const d = (u - z.*) * a;
                u = z.* + d;
                z.* += d + d;
            }
            out += u;
        }
        l.prev = input;
        return out * both(0.5 + res * 0.5);
    }
};
fn saturate(x: Pair) Pair {
    return .{ std.math.tanh(x[0]), std.math.tanh(x[1]) };
}
const Band = struct {
    z: Pair = @splat(0),
    low: Pair = @splat(0),
    fn tick(b: *Band, input: Pair, hz: f32, q: f32, rate: f32) Pair {
        const g = both(@tan(std.math.pi * hz / rate));
        const k = both(1 / (0.6 + q * 0.14));
        const u = (b.z + g * (input - b.low)) / (both(1) + g * (k + g));
        const v2 = b.low + g * u;
        b.z = u + u - b.z;
        b.low = v2 + v2 - b.low;
        return u * k;
    }
};
const Lane = struct {
    osc: Vco = undefined,
    last: f32 = 0,
    seq: Seq = .{},
    env: [2]Env = @splat(.{}),
    ladder: Ladder = .{},
    bands: [3]Band = @splat(.{}),
    trigger: [2]bool = @splat(false),
    held: [2]f64 = @splat(0),
    random: u32 = 1,
    pink: [3]f32 = @splat(0),
    infra: f32 = 0,
    fn noise(l: *Lane) f32 {
        var a = l.random;
        a ^= a << 13;
        a ^= a >> 17;
        a ^= a << 5;
        l.random = a;
        return @as(f32, @floatFromInt(@as(i32, @bitCast(a)))) / 2147483648;
    }
};
kind: Kind,
lanes: [sig.voices]Lane = @splat(.{}),
lights: std.atomic.Value(u32) = .init(0),
pub fn create(alloc: std.mem.Allocator, k: Kind, id: u32) !*Self {
    const x = try alloc.create(Self);
    x.* = .{ .kind = k };
    if (k == .consus7_vco) Vco.prepare();
    for (&x.lanes, 0..) |*l, n| {
        l.random = (id *% 0x85ebca6b +% @as(u32, @intCast(n)) *% 0x9e3779b9) | 1;
        if (k == .consus7_vco) l.osc = .init(l.random);
    }
    return x;
}
pub fn process(x: *Self, m: *Module, in: *const Module.Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
    if (from == 0) _ = m.follow(ctx.frames);
    const s = m.smooth;
    const rate = m.rate;
    var lights: u32 = 0;
    for (x.lanes[0..in.voices], 0..) |*l, n| {
        if (m.restLane(in, n, from, to)) {
            // Infra can keep feeding a clocked hold while both audio paths
            // are closed. Keep the random stream and its slow pole moving.
            if (x.kind == .consus7_random) for (from..to) |i| {
                l.infra += 1.2 / rate * (l.noise() - l.infra);
                m.out[2].cv.data[n][i] = clamp(l.infra * @sqrt(rate), -1, 1) * s[2] * 0.01;
            };
            continue;
        }
        for (from..to) |i| {
            const io = IO{ .m = m, .in = in, .n = n, .i = i };
            switch (x.kind) {
                .consus7_random => {
                    const white = l.noise();
                    var pink: f32 = 0;
                    inline for ([3]f32{ 32, 380, 4100 }, 0..) |freq, j| {
                        const a = 1 - @exp(-std.math.tau * freq / rate);
                        l.pink[j] += a * (white - l.pink[j]);
                        pink += l.pink[j] / @sqrt(a);
                    }
                    l.infra += 1.2 / rate * (white - l.infra);
                    io.send(0, both(white * s[0] * 0.01));
                    io.send(1, both(pink * s[1] * 0.003));
                    io.control(2, clamp(l.infra * @sqrt(rate), -1, 1) * s[2] * 0.01);
                },
                .consus7_vco => {
                    const late = m.nearest(4) == 1;
                    const setup = Vco.Setup{ .model = if (late) .curtis else .ramp, .bend = if (late) 0 else 0.074, .age = if (late) 0.09 else 0.29, .fall = if (late) 0 else 1.6e-6 };
                    const base = ([6]f64{ 0.3, 125, 250, 500, 1000, 2000 })[@intCast(m.nearest(0))];
                    const span: f32 = if (m.nearest(2) == 0) 1 else 5;
                    const oct = io.read(0) + 10 * io.read(1) + s[1] * 0.01 * span + s[5] / 1200;
                    const hz = clamp(base * @exp2(@as(f64, clamp(oct, -24, 24)) + l.osc.wander(&setup, rate)), 0.01, @min(25000, rate * 0.44));
                    const lock = io.get(3)[0];
                    const reset = lock > 0 and l.last <= 0;
                    const w = l.osc.tick(&setup, hz / rate, clamp(s[3] * 0.01 + io.read(2) * 0.45, 0.03, 0.97), if (reset) lock / (lock - l.last) else null, rate);
                    l.last = lock;
                    io.send(0, both(w[2] * (1.5 - 0.5 * w[2] * w[2])));
                    io.send(1, both(w[2]));
                    io.send(2, both(w[0]));
                    io.send(3, both(w[1]));
                },
                .consus7_vca => {
                    var sum = both(0);
                    inline for (0..2) |j| {
                        const gain = if (in.count[j * 2 + 1] == 0) 1 else clamp(io.read(j * 2 + 1), 0, 2);
                        const a = saturate(io.get(2 * j) * both(gain * s[j] * 0.01));
                        io.send(j + 1, a);
                        sum += a;
                    }
                    io.send(0, sum * both(0.67));
                },
                .consus7_ring => inline for (0..2) |j| {
                    const a = io.get(j * 2);
                    const b = io.get(j * 2 + 1);
                    io.send(j, (a * b + (a - b) * both(s[2] * 0.0001)) * both(s[j] * 0.01));
                },
                .consus7_lpf => {
                    const hz = clamp(@exp2(clamp(s[0] + 10 * io.read(1), 3, 16)), 10, rate * 0.42);
                    io.send(0, l.ladder.tick(io.get(0), hz, clamp(s[1] * 0.01 + io.read(2), 0, 1), rate));
                },
                .consus7_formant => {
                    var sum = both(0);
                    inline for (0..3) |j| {
                        const hz = clamp(@exp2(clamp(s[3 * j] + io.read(1) * 2, 4, 16)), 20, rate * 0.42);
                        const b = l.bands[j].tick(io.get(0), hz, s[3 * j + 1], rate) * both(s[3 * j + 2] * 0.01);
                        io.send(j + 1, b);
                        sum += b;
                    }
                    io.send(0, sum);
                },
                .consus7_stage => {
                    const hz = clamp(@exp2(s[0] + clamp(io.read(3), -5, 5)) * 0.001, 0.01, 100);
                    const vals = l.seq.tick(m, in.count[0] == 0 or io.read(0) > 0.5, io.read(2) > 0.5, if (in.count[1] == 0) null else io.read(1) > 0.5, hz, rate);
                    for (vals, 0..) |a, j| io.control(j, a);
                    if (n == 0 and i + 1 == to and l.seq.playing and l.seq.valid) lights = @as(u32, 1) << @intCast(l.seq.stage);
                },
                .consus7_contour => inline for (0..2) |j| {
                    const gate = io.read(if (j == 1 and in.count[1] == 0) 0 else j) > 0.5 or m.nearest(j * 6 + 5) == 1;
                    io.control(j, l.env[j].tick(gate, s[j * 6 ..][0..5], rate));
                    if (gate and i + 1 == to) lights |= 1 << j;
                },
                .consus7_hold => inline for (0..2) |j| {
                    const high = io.read(j * 2 + 1) > 0.5;
                    if (high and !l.trigger[j]) l.held[j] = io.read(j * 2) else l.held[j] -= clamp(l.held[j], -0.001 / (80 * rate), 0.001 / (80 * rate));
                    l.trigger[j] = high;
                    io.control(j, @as(f32, @floatCast(l.held[j])) * s[j] * 0.01);
                },
                .consus7_mixer => {
                    var sum = both(0);
                    inline for (0..4) |j| sum += io.get(j) * both(s[j] * 0.01);
                    io.send(0, saturate(sum));
                },
            }
        }
    }
    if (x.kind == .consus7_stage or x.kind == .consus7_contour) x.lights.store(lights, .monotonic);
}
const IO = struct {
    m: *Module,
    in: *const Module.Inputs,
    n: usize,
    i: usize,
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
