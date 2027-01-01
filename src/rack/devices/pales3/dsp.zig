//! Pales3. Independent per-note state and fixed-size native audio paths.
const std = @import("std");
const synth = @import("synth");
const analog = @import("analog");
const Module = @import("../../module.zig");
const sig = @import("../../signal.zig");
const v = @import("../../vintage.zig");
const cv = v.cv;
const audio = v.audio;
const range = v.range;
const choice = v.choice;
const curved = v.curved;
const Pair = sig.Pair;
const both = sig.both;
const clamp = std.math.clamp;
const tau = std.math.tau;
const Self = @This();
pub const Kind = enum { pales3_tide, pales3_rise, pales3_glow, pales3_kite, pales3_dune, pales3_orbit, pales3_trace, pales3_mirage, pales3_prism };
pub fn describe(kind: Kind) *const Module.Descriptor {
    const table = comptime std.enums.EnumArray(Kind, Module.Descriptor).init(.{
        .pales3_tide = .{ .name = "Pales3 Tide", .what = "Dual oscillator", .words = "buchla modular west coast pacific 200 sine saw square pulse fm", .in = &.{ cv("Pitch"), cv("A FM"), cv("B FM"), cv("A Shape"), cv("B Shape") }, .out = &.{ audio("Out"), audio("A"), audio("B") }, .params = &.{ range("A Tune", -36, 36, 0), range("A Fine", -100, 100, 0), range("A Shape", 0, 100, 45), range("A FM", -100, 100, 20), range("A Level", 0, 100, 55), range("B Tune", -36, 36, 0), range("B Fine", -100, 100, 0), range("B Shape", 0, 100, 45), range("B FM", -100, 100, 20), range("B Level", 0, 100, 55) } },
        .pales3_rise = .{ .name = "Pales3 Rise", .what = "Quad functions", .words = "buchla modular west coast pacific 200 envelope slope attack decay quadrature cycle", .in = &.{ cv("A"), cv("B"), cv("C"), cv("D"), cv("Time") }, .out = &.{ cv("A"), cv("B"), cv("C"), cv("D"), cv("End A"), cv("End B"), cv("End C"), cv("End D"), cv("Max AB"), cv("Max CD") }, .params = &.{ curved("A Rise", 1, 12000, 5), curved("A Fall", 2, 20000, 500), choice("A Mode", &.{ "Pulse", "Cycle", "Hold" }, 0), curved("B Rise", 1, 12000, 5), curved("B Fall", 2, 20000, 500), choice("B Mode", &.{ "Pulse", "Cycle", "Hold" }, 0), curved("C Rise", 1, 12000, 5), curved("C Fall", 2, 20000, 500), choice("C Mode", &.{ "Pulse", "Cycle", "Hold" }, 0), curved("D Rise", 1, 12000, 5), curved("D Fall", 2, 20000, 500), choice("D Mode", &.{ "Pulse", "Cycle", "Hold" }, 0), choice("Pairs", &.{ "Free", "AB", "CD", "Both" }, 0), range("Curve", -100, 100, 36) } },
        .pales3_glow = .{ .name = "Pales3 Glow", .what = "Quad low-pass gate", .words = "buchla modular west coast pacific 200 lpg vactrol optical pluck", .in = &.{ audio("A"), audio("B"), audio("C"), audio("D"), cv("CV A"), cv("CV B"), cv("CV C"), cv("CV D") }, .out = &.{ audio("Out"), audio("A"), audio("B"), audio("C"), audio("D") }, .params = &.{ range("A Open", 0, 100, 0), range("A Depth", 0, 100, 90), choice("A Mode", &.{ "Both", "Filter", "Amp" }, 0), range("B Open", 0, 100, 0), range("B Depth", 0, 100, 90), choice("B Mode", &.{ "Both", "Filter", "Amp" }, 0), range("C Open", 0, 100, 0), range("C Depth", 0, 100, 90), choice("C Mode", &.{ "Both", "Filter", "Amp" }, 0), range("D Open", 0, 100, 0), range("D Depth", 0, 100, 90), choice("D Mode", &.{ "Both", "Filter", "Amp" }, 0), curved("Decay", 20, 4000, 290), range("Reso", 0, 100, 12), choice("Cell", &.{ "Light", "Diode" }, 0) } },
        .pales3_kite = .{ .name = "Pales3 Kite", .what = "Dual CV processor", .words = "buchla modular west coast pacific 200 voltage math attenuverter crossfade", .in = &.{ cv("A X"), cv("A Y"), cv("A Z"), cv("A Fade"), cv("B X"), cv("B Y"), cv("B Z"), cv("B Fade") }, .out = &.{ cv("A"), cv("B"), cv("Sum") }, .params = &.{ range("A Gain", -100, 100, 50), range("A Fade", 0, 100, 50), range("A Bias", -100, 100, 0), range("B Gain", -100, 100, 50), range("B Fade", 0, 100, 50), range("B Bias", -100, 100, 0) } },
        .pales3_dune = .{ .name = "Pales3 Dune", .what = "Five-stage sequencer", .words = "buchla modular west coast pacific 200 sequential voltage source pulse clock", .in = &.{ cv("Run"), cv("Clock"), cv("Reset") }, .out = &.{ cv("A"), cv("B"), cv("C"), cv("Gate"), cv("End"), cv("1"), cv("2"), cv("3"), cv("4"), cv("5") }, .params = &.{ range("A1", -100, 100, 0), range("A2", -100, 100, 0), range("A3", -100, 100, 0), range("A4", -100, 100, 0), range("A5", -100, 100, 0), range("B1", -100, 100, 0), range("B2", -100, 100, 0), range("B3", -100, 100, 0), range("B4", -100, 100, 0), range("B5", -100, 100, 0), range("C1", -100, 100, 0), range("C2", -100, 100, 0), range("C3", -100, 100, 0), range("C4", -100, 100, 0), range("C5", -100, 100, 0), choice("Rate", &.{ "1/2", "1/4", "1/8", "1/16", "1/32" }, 2), range("Steps", 1, 5, 5), range("Width", 0, 100, 45), choice("Mode", &.{ "Loop", "Once" }, 0) } },
        .pales3_orbit = .{ .name = "Pales3 Orbit", .what = "Spatial mixer", .words = "buchla modular west coast pacific 200 quad panner mixer send", .in = &.{ audio("A"), audio("B"), audio("C"), audio("D"), cv("Pan"), cv("Depth") }, .out = &.{ audio("Out"), audio("Front"), audio("Rear"), audio("Send") }, .params = &.{ range("A Level", 0, 100, 48), range("A Pan", -100, 100, 0), range("A Rear", 0, 100, 0), range("A Send", 0, 100, 0), range("B Level", 0, 100, 48), range("B Pan", -100, 100, 0), range("B Rear", 0, 100, 0), range("B Send", 0, 100, 0), range("C Level", 0, 100, 48), range("C Pan", -100, 100, 0), range("C Rear", 0, 100, 0), range("C Send", 0, 100, 0), range("D Level", 0, 100, 48), range("D Pan", -100, 100, 0), range("D Rear", 0, 100, 0), range("D Send", 0, 100, 0), range("Spin", -100, 100, 50), range("Master", 0, 100, 75) } },
        .pales3_trace = .{ .name = "Pales3 Trace", .what = "Triple follower", .words = "buchla modular west coast pacific 200 envelope transient detector", .in = &.{ audio("A"), audio("B"), audio("C") }, .out = &.{ cv("A"), cv("B"), cv("C"), cv("Gate A"), cv("Gate B"), cv("Gate C") }, .params = &.{ curved("A Rise", 1, 500, 3), curved("A Fall", 5, 4000, 180), range("A Gain", -24, 36, 6), range("A Trip", 0, 100, 28), curved("B Rise", 1, 500, 3), curved("B Fall", 5, 4000, 180), range("B Gain", -24, 36, 6), range("B Trip", 0, 100, 28), curved("C Rise", 1, 500, 3), curved("C Fall", 5, 4000, 180), range("C Gain", -24, 36, 6), range("C Trip", 0, 100, 28) } },
        .pales3_mirage = .{ .name = "Pales3 Mirage", .what = "Balanced modulator", .words = "buchla modular west coast pacific 200 ring modulation frequency shifter sidebands", .in = &.{ audio("In"), audio("Carrier"), cv("Shift"), cv("Balance") }, .out = &.{ audio("Out"), audio("Ring"), audio("Upper"), audio("Lower") }, .params = &.{ range("Shift Hz", -2000, 2000, 83), range("CV Amt", -100, 100, 25), choice("Mode", &.{ "Ring", "Upper", "Lower" }, 0), range("Mix", 0, 100, 70), range("Level", 0, 100, 80) } },
        .pales3_prism = .{ .name = "Pales3 Prism", .what = "Spectral processor", .words = "buchla modular west coast pacific 200 16 band vocoder odd even transfer", .in = &.{ audio("In"), audio("Key"), cv("Scan"), cv("Width") }, .out = &.{ audio("Out"), audio("Odd"), audio("Even"), cv("Low"), cv("High") }, .params = &.{ range("50", 0, 100, 65), range("80", 0, 100, 65), range("125", 0, 100, 65), range("185", 0, 100, 65), range("275", 0, 100, 65), range("400", 0, 100, 65), range("575", 0, 100, 65), range("800", 0, 100, 65), range("1.1K", 0, 100, 65), range("1.5K", 0, 100, 65), range("2.1K", 0, 100, 65), range("3K", 0, 100, 65), range("4.3K", 0, 100, 65), range("6.3K", 0, 100, 65), range("9K", 0, 100, 65), range("13K", 0, 100, 65), range("Scan", 0, 100, 45), range("Width", 0, 100, 65), range("Focus", 0, 100, 0), range("Transfer", 0, 100, 0), curved("Decay", 5, 2000, 130), range("Mix", 0, 100, 65) } },
    });
    return table.getPtrConst(kind);
}

const Allpass = struct {
    prior: [4]Pair = @splat(@splat(0)),
    older: [4]Pair = @splat(@splat(0)),
    fn run(a: *Allpass, input: Pair, comptime coefficients: [4]f32) Pair {
        var x = input;
        inline for (coefficients, 0..) |k, j| {
            const g = both(k * k);
            const y = a.older[j] - g * x;
            a.older[j] = a.prior[j];
            a.prior[j] = x + g * y;
            x = y;
        }
        return x;
    }
};
const Resonator = struct {
    band: Pair = @splat(0),
    low: Pair = @splat(0),
    fn tick(b: *Resonator, x: Pair, g: f32) Pair {
        const bp = (b.band + both(g) * (x - b.low)) * both(1 / (1 + g * (g + 0.38)));
        const lp = b.low + both(g) * bp;
        b.band = bp + bp - b.band;
        b.low = lp + lp - b.low;
        return both(0.38) * bp;
    }
};
const Band = struct { signal: Resonator = .{}, key: Resonator = .{}, energy: f32 = 0 };
const Lane = struct {
    osc: [2]analog.Vco = undefined,
    slope: [4]synth.Slope = @splat(.{}),
    gate: [4]synth.Lpg = @splat(.{}),
    trigger: [4]bool = @splat(false),
    env: [3]f32 = @splat(0),
    running: bool = false,
    clock: bool = false,
    reset: bool = false,
    done: bool = false,
    step: usize = 0,
    phase: f64 = 0,
    ap: [2]Allpass = @splat(.{}),
    delay: Pair = @splat(0),
    bands: [16]Band = @splat(.{}),
};
kind: Kind,
// Publish a single panel snapshot per block. Never read live DSP state in the editor.
lamps: std.atomic.Value(u8) = .init(0),
voices: [sig.voices]Lane = @splat(.{}),
pub fn create(alloc: std.mem.Allocator, kind: Kind, id: u32) !*Self {
    const x = try alloc.create(Self);
    x.* = .{ .kind = kind };
    if (kind == .pales3_tide) {
        analog.Vco.prepare();
        for (&x.voices, 0..) |*lane, j| for (&lane.osc, 0..) |*osc, k| {
            osc.* = .init(id *% 31 +% @as(u32, @intCast(2 * j + k)));
        };
    }
    return x;
}
fn voltage(in: *const Module.Inputs, j: usize, n: usize, i: usize) f32 {
    return clamp(in.cvAt(j, n, i), -16, 16);
}
fn sound(in: *const Module.Inputs, j: usize, n: usize, i: usize) Pair {
    return Module.finite(in.get(j, n, i));
}
fn bit(on: bool) f32 {
    return if (on) 1 else 0;
}
const frequencies = [_]f32{ 50, 80, 125, 185, 275, 400, 575, 800, 1100, 1500, 2100, 3000, 4300, 6300, 9000, 13000 };
pub fn process(x: *Self, m: *Module, in: *const Module.Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
    if (from == 0) _ = m.follow(ctx.frames);
    const s = m.smooth;
    const rate = m.rate;
    var tuning: [16]f32 = undefined;
    if (x.kind == .pales3_prism) for (frequencies, 0..) |hz, j| {
        tuning[j] = @tan(std.math.pi * @min(0.42, hz / rate));
    };
    for (x.voices[0..in.voices], 0..) |*lane, n| {
        if (m.restLane(in, n, from, to)) continue;
        switch (x.kind) {
            .pales3_tide => {
                const setup = analog.Vco.Setup{ .model = .ramp, .bend = 0.035, .age = 0.15 };
                for (from..to) |i| {
                    var mix: f32 = 0;
                    inline for (0..2) |k| {
                        const p = s[k * 5 ..];
                        const oct = clamp(voltage(in, 0, n, i) + p[0] / 12 + p[1] / 1200, -10, 7);
                        const hz = v.middle * @exp2(@as(f64, oct) + lane.osc[k].wander(&setup, rate));
                        const fm = clamp(1 + voltage(in, k + 1, n, i) * p[3] * 0.04, -4, 4);
                        const waves = lane.osc[k].tick(&setup, hz * fm / rate, 0.5, null, rate);
                        const t = waves[2];
                        const sine = t * (1.5 - 0.5 * t * t);
                        const shape = clamp(p[2] * 0.01 + voltage(in, k + 3, n, i), 0, 1);
                        const y = (sine + (waves[k] - sine) * shape) * p[4] * 0.01;
                        m.out[k + 1].audio.data[n][i] = both(y);
                        mix += y;
                    }
                    m.out[0].audio.data[n][i] = both(mix * 0.65);
                }
            },
            .pales3_rise => {
                const pairs = m.nearest(12);
                for (from..to) |i| {
                    const factor = @exp2(clamp(-voltage(in, 4, n, i) * 3, -6, 6)) * 0.001;
                    var peak: f32 = 0;
                    inline for (0..4) |k| {
                        const paired = k % 2 == 1 and (pairs == 3 or pairs == k / 2 + 1);
                        const gate = if (paired) lane.trigger[k -| 1] else voltage(in, k, n, i) >= 0.5;
                        const params = synth.Slope.Params{ .mode = @fromBackingInt(@intCast(m.nearest(k * 3 + 2))), .rise = @exp2(s[k * 3]) * factor, .fall = @exp2(s[k * 3 + 1]) * factor, .curve = s[13] * 0.01 };
                        const out = lane.slope[k].tick(&params, gate, 0, rate);
                        lane.trigger[k] = out.falling;
                        m.out[k].cv.data[n][i] = out.value;
                        m.out[4 + k].cv.data[n][i] = bit(out.done);
                        if (k % 2 == 0) peak = out.value else m.out[8 + k / 2].cv.data[n][i] = @max(peak, out.value);
                    }
                }
            },
            .pales3_glow => {
                for (from..to) |i| {
                    var sum: Pair = @splat(0);
                    inline for (0..4) |k| {
                        const p = synth.Lpg.Params{ .mode = @fromBackingInt(@intCast(m.nearest(k * 3 + 2))), .cell = @fromBackingInt(@intCast(m.nearest(14))), .decay = @exp2(s[12]) * 0.001, .reso = s[13] * 0.01 };
                        const open = clamp((s[k * 3] + s[k * 3 + 1] * voltage(in, 4 + k, n, i)) * 0.01, 0, 1);
                        const y = lane.gate[k].tick(&p, sound(in, k, n, i), open, rate);
                        m.out[k + 1].audio.data[n][i] = y;
                        sum += y;
                    }
                    m.out[0].audio.data[n][i] = sum * both(0.5);
                }
            },
            .pales3_kite => for (from..to) |i| {
                var sum: f32 = 0;
                inline for (0..2) |k| {
                    const fade = clamp(s[k * 3 + 1] * 0.01 + voltage(in, k * 4 + 3, n, i), 0, 1);
                    const y = voltage(in, k * 4 + 1, n, i);
                    const result = clamp((s[k * 3] * voltage(in, k * 4, n, i) + s[k * 3 + 2]) * 0.01 + y + (voltage(in, k * 4 + 2, n, i) - y) * fade, -4, 4);
                    m.out[k].cv.data[n][i] = result;
                    sum += result;
                }
                m.out[2].cv.data[n][i] = sum;
            },
            .pales3_dune => {
                const length: usize = @intCast(m.nearest(16));
                const speed = @as(f64, @floatFromInt(@as(u32, 1) << @intCast(m.nearest(15)))) * 0.5;
                const inc = speed * (if (ctx.playing and ctx.increment > 0) ctx.increment / 960 else ctx.tempo / (60 * ctx.rate));
                const external = in.count[1] != 0;
                for (from..to) |i| {
                    const run = in.count[0] == 0 or voltage(in, 0, n, i) >= 0.5;
                    const clock = voltage(in, 1, n, i) >= 0.5;
                    const reset = voltage(in, 2, n, i) >= 0.5;
                    var wrap = false;
                    if ((run and !lane.running) or (reset and !lane.reset) or (ctx.jump and i == 0) or lane.step >= length) {
                        lane.phase = 0;
                        lane.step = 0;
                        lane.done = false;
                    } else if (run and !lane.done and (if (external) clock and !lane.clock else lane.phase >= 1 - 1e-10)) {
                        lane.phase = if (external) 0 else @max(0, lane.phase - 1);
                        if (lane.step + 1 == length) {
                            wrap = true;
                            lane.done = m.nearest(18) == 1;
                            if (!lane.done) lane.step = 0;
                        } else lane.step += 1;
                    }
                    lane.running = run;
                    lane.clock = clock;
                    lane.reset = reset;
                    const open = run and !lane.done and (if (external) clock else lane.phase < s[17] * 0.01);
                    inline for (0..3) |k| m.out[k].cv.data[n][i] = s[k * 5 + lane.step] * 0.01;
                    m.out[3].cv.data[n][i] = bit(open);
                    m.out[4].cv.data[n][i] = bit(wrap);
                    inline for (0..5) |k| m.out[k + 5].cv.data[n][i] = bit(open and lane.step == k);
                    if (run and !external and !lane.done) lane.phase += inc;
                }
            },
            .pales3_orbit => for (from..to) |i| {
                const spin = voltage(in, 4, n, i) * s[16] * 0.01;
                const depth = voltage(in, 5, n, i);
                var front: Pair = @splat(0);
                var rear: Pair = @splat(0);
                var send: Pair = @splat(0);
                inline for (0..4) |k| {
                    const src = sound(in, k, n, i) * both(s[k * 4] * 0.01);
                    const pan = clamp(s[k * 4 + 1] * 0.01 + spin, -1, 1);
                    const z = clamp(s[k * 4 + 2] * 0.01 + depth, 0, 1);
                    const panned = src * @sqrt(Pair{ 1 - pan, 1 + pan });
                    front += panned * both(@sqrt(1 - z));
                    rear += panned * both(@sqrt(z));
                    send += panned * both(s[k * 4 + 3] * 0.01);
                }
                const gain = both(s[17] * 0.01);
                m.out[0].audio.data[n][i] = (front + rear * both(0.7)) * gain;
                m.out[1].audio.data[n][i] = front * gain;
                m.out[2].audio.data[n][i] = rear * gain;
                m.out[3].audio.data[n][i] = send;
            },
            .pales3_trace => {
                inline for (0..3) |k| {
                    const rise = 1 - @exp(-1000 / (rate * @exp2(s[k * 4])));
                    const fall = 1 - @exp(-1000 / (rate * @exp2(s[k * 4 + 1])));
                    const gain = @exp2(s[k * 4 + 2] / 6.0206);
                    for (from..to) |i| {
                        const target = @min(1, @reduce(.Max, @abs(sound(in, k, n, i))) * gain);
                        lane.env[k] += (target - lane.env[k]) * (if (target > lane.env[k]) rise else fall);
                        m.out[k].cv.data[n][i] = lane.env[k];
                        m.out[3 + k].cv.data[n][i] = bit(lane.env[k] > s[k * 4 + 3] * 0.01);
                    }
                }
            },
            .pales3_mirage => for (from..to) |i| {
                const src = sound(in, 0, n, i);
                const angle: f32 = @floatCast(tau * lane.phase);
                const sin = both(@sin(angle));
                const cos = both(@cos(angle));
                const carrier = if (in.count[1] == 0) sin else sound(in, 1, n, i);
                // Two all-pass chains form an approximate quadrature pair.
                const real = lane.delay;
                lane.delay = lane.ap[0].run(src, .{ 0.6923878, 0.9360654, 0.9882295, 0.9987488 });
                const imag = lane.ap[1].run(src, .{ 0.4021921, 0.8561711, 0.9722910, 0.9952885 });
                const ring = src * carrier;
                const upper = real * cos + imag * sin;
                const lower = real * cos - imag * sin;
                const wet = switch (m.nearest(2)) {
                    1 => upper,
                    2 => lower,
                    else => ring,
                };
                const mix = clamp(s[3] * 0.01 + voltage(in, 3, n, i), 0, 1);
                m.out[0].audio.data[n][i] = (src + both(mix) * (wet - src)) * both(s[4] * 0.01);
                m.out[1].audio.data[n][i] = ring;
                m.out[2].audio.data[n][i] = upper;
                m.out[3].audio.data[n][i] = lower;
                lane.phase += clamp(s[0] + s[1] * 10 * voltage(in, 2, n, i), -0.42 * rate, 0.42 * rate) / rate;
                lane.phase -= @floor(lane.phase);
            },
            .pales3_prism => {
                const rise = 1 - @exp(-500 / rate);
                const fall = 1 - @exp(-1000 / (rate * @exp2(s[20])));
                for (from..to) |i| {
                    const src = sound(in, 0, n, i);
                    const key = if (in.count[1] > 0) sound(in, 1, n, i) else src;
                    const center = 15 * clamp(s[16] * 0.01 + voltage(in, 2, n, i), 0, 1);
                    const width = 0.6 + 15 * clamp(s[17] * 0.01 + voltage(in, 3, n, i), 0, 1);
                    var sums: [2]Pair = @splat(@splat(0));
                    var levels: [2]f32 = @splat(0);
                    for (&lane.bands, 0..) |*b, k| {
                        const band = b.signal.tick(src, tuning[k]);
                        const e = @min(1, @reduce(.Max, @abs(b.key.tick(key, tuning[k]))) * 6);
                        b.energy += (e - b.energy) * (if (e > b.energy) rise else fall);
                        const mask = 1 - s[18] * 0.01 * @min(1, @abs(@as(f32, @floatFromInt(k)) - center) / width);
                        const gain = s[k] * 0.01 * mask * (1 + s[19] * 0.01 * (b.energy - 1));
                        sums[k % 2] += band * both(gain);
                        levels[k / 8] = @max(levels[k / 8], b.energy);
                    }
                    const wet = sums[0] + sums[1];
                    m.out[0].audio.data[n][i] = src + both(s[21] * 0.01) * (wet - src);
                    m.out[1].audio.data[n][i] = sums[0];
                    m.out[2].audio.data[n][i] = sums[1];
                    m.out[3].cv.data[n][i] = levels[0];
                    m.out[4].cv.data[n][i] = levels[1];
                }
            },
        }
    }

    if (to <= from or in.voices == 0) return;
    const last = to - 1;
    var lights: u8 = 0;
    switch (x.kind) {
        .pales3_dune => if (x.voices[0].running and !x.voices[0].done) {
            lights = @as(u8, 1) << @intCast(x.voices[0].step);
        },
        .pales3_rise, .pales3_trace, .pales3_glow => {
            const count: usize = if (x.kind == .pales3_trace) 3 else 4;
            for (0..count) |k| {
                const vout = if (x.kind == .pales3_glow) @reduce(.Max, @abs(m.out[k + 1].audio.data[0][last])) else m.out[k].cv.data[0][last];
                if (vout > 0.015) lights |= @as(u8, 1) << @intCast(k);
            }
        },
        else => return,
    }
    x.lamps.store(lights, .monotonic);
}
