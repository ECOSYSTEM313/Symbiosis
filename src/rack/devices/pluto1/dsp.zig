//! R-series circuit studies. Topologies are reference-inspired. Component ratios,
//! retrace times and gains are design values pending hardware measurements.
const std = @import("std");
const analog = @import("analog");
const vcf = analog.vcf;
const w = analog.wide;
const all = w.all;
const V = w.V;
const Vco = analog.Vco;
const Module = @import("../../module.zig");
const sig = @import("../../signal.zig");
const v = @import("../../vintage.zig");
const cv = v.cv;
const audio = v.audio;
const knob = v.knob;
const range = v.range;
const choice = v.choice;
const clamp = std.math.clamp;
pub const Model = enum { system1, system100, sh1, sh2, sh5, sh101 };
const models = choice("MODEL", &.{ "Glass", "Wire", "Reed", "Weight", "Ember", "Flick" }, 1);
const words = "roland system-1 system 100 sh-1 sh-2 sh-5 sh-101 sh1 sh2 sh5 sh101 modular ";
pub const oscillator = Module.Descriptor{
    .name = "Pluto1 VCO",
    .what = "Six oscillator cores",
    .words = words ++ "oscillator supersaw divider pulse width sync",
    .in = &.{ cv("Pitch"), audio("Sync"), cv("FM"), cv("PWM"), audio("Cross") },
    .out = &.{ audio("Out"), audio("Saw"), audio("Pulse"), audio("Triangle"), audio("Sub") },
    .params = &([_]Module.Param{models} ++ v.pitch ++ v.width ++ [_]Module.Param{
        knob("SAW", 65),                                              knob("PULSE", 35), knob("TRIANGLE", 0), knob("SUB", 25),
        choice("SUB TYPE", &.{ "-1 oct", "-2 oct", "-2 narrow" }, 0), knob("COLOR", 45), knob("AGE", 20),     knob("CROSS", 0),
        choice("SYNC", &.{ "Off", "Hard", "Soft" }, 0),               knob("LEVEL", 72),
    }),
};
pub const filter = Module.Descriptor{
    .name = "Pluto1 VCF",
    .what = "Diode and OTA",
    .words = words ++ "filter ir3109 ba662 ca3080 ladder bandpass",
    .in = &.{ audio("In"), cv("Cutoff"), cv("Pitch"), cv("Reso"), cv("Band") },
    .out = &.{ audio("Out"), audio("Low"), audio("High"), audio("Band") },
    .params = &.{ models, v.curved("CUTOFF", 20, 20000, 780), knob("RESO", 32), range("CV AMT", -100, 100, 42), knob("KEY", 45), range("DRIVE DB", -18, 24, 3), v.curved("HP HZ", 10, 9000, 28), v.curved("BAND HZ", 60, 12000, 1200), knob("BAND Q", 54), knob("BAND MIX", 0), choice("MODE", &.{ "Low", "High", "Band", "Series" }, 0), choice("SLOPE", &.{ "24 dB", "12 dB" }, 0), knob("TOLERANCE", 25), range("OUT DB", -24, 12, 0) },
};
const Profile = struct { bend: f32, fall_us: f64, age: f32, cap: f32, divider: f32, feedback: f32, drive: f32 };
const profiles = [_]Profile{
    .{ .bend = 0, .fall_us = 0, .age = 0, .cap = 1, .divider = 1, .feedback = 3.75, .drive = 0.15 },
    .{ .bend = 0.17, .fall_us = 2.0, .age = 1, .cap = 1.08, .divider = 1, .feedback = 15.6, .drive = 0.32 },
    .{ .bend = 0.11, .fall_us = 1.1, .age = 0.78, .cap = 1.04, .divider = 0.83, .feedback = 4.1, .drive = 0.23 },
    .{ .bend = 0.07, .fall_us = 1.4, .age = 0.88, .cap = 0.96, .divider = 1.28, .feedback = 4.0, .drive = 0.28 },
    .{ .bend = 0.24, .fall_us = 2.6, .age = 1.25, .cap = 0.91, .divider = 1, .feedback = 17.1, .drive = 0.41 },
    .{ .bend = 0, .fall_us = 0.42, .age = 0.56, .cap = 1, .divider = 1, .feedback = 4.35, .drive = 0.2 },
};
const OscLane = struct { cores: [5]Vco, last: f32 = 0 };
pub const Osc = struct {
    lanes: [sig.voices]OscLane,
    pub fn create(alloc: std.mem.Allocator, id: u32) !*Osc {
        Vco.prepare();
        const o = try alloc.create(Osc);
        for (&o.lanes, 0..) |*lane, i| {
            lane.* = .{ .cores = undefined };
            for (&lane.cores, 0..) |*core, j| core.* = .init(id *% 131 +% @as(u32, @intCast(i * 5 + j)));
        }
        return o;
    }
    pub fn process(o: *Osc, m: *Module, in: *const Module.Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
        if (from == 0) _ = m.follow(ctx.frames);
        const s = m.smooth;
        const model: Model = @fromBackingInt(@intCast(m.nearest(0)));
        const p = profiles[@backingInt(model)];
        const color = s[12] * 0.01;
        const stack = model == .system1 and color > 0;
        const sync = m.nearest(15);
        const setup = Vco.Setup{ .model = if (model == .sh101) .curtis else .ramp, .sub = @fromBackingInt(@intCast(m.nearest(11))), .bend = p.bend * (0.2 + color), .fall = p.fall_us * 1e-6, .age = s[13] * 0.01 * p.age, .sync = if (sync == 2) .soft else .hard };
        const tune = s[1] + s[2] / 12 + s[3] / 1200;
        const detune = [_]f64{ 1, @exp2(-color * 0.021), @exp2(color * 0.02), @exp2(-color * 0.009), @exp2(color * 0.008) };
        for (o.lanes[0..in.voices], 0..) |*lane, j| {
            if (in.asleep >> @intCast(j) & 1 != 0) {
                for (m.out) |*port| @memset(port.audio.data[j][from..to], sig.both(0));
                continue;
            }
            for (from..to) |i| {
                const pitch = clamp(tune + in.cvAt(0, j, i) + in.cvAt(2, j, i) * s[4] * 0.02, -10, 7);
                const cycles = v.middle * @exp2(@as(f64, pitch) + lane.cores[0].wander(&setup, m.rate)) / m.rate;
                const fm = clamp(1 + in.cvAt(4, j, i) * s[14] * 0.025, -3, 3);
                const now = in.cvAt(1, j, i);
                const reset: ?f64 = if (sync != 0 and lane.last <= 0 and now > 0) now / (now - lane.last) else null;
                lane.last = now;
                const width = clamp(s[5] * 0.01 + s[6] * 0.005 * in.cvAt(3, j, i), 0.02, 0.98);
                var waves = lane.cores[0].tick(&setup, cycles * fm, width, reset, m.rate);
                if (stack) {
                    for (1..5) |k| {
                        const extra = lane.cores[k].tick(&setup, cycles * fm * detune[k], width, reset, m.rate);
                        inline for (0..3) |b| waves[b] += color * extra[b];
                    }
                    inline for (0..3) |b| waves[b] /= @sqrt(1 + 4 * color * color);
                }
                var mix: f32 = 0;
                inline for (0..4) |b| {
                    m.out[b + 1].audio.data[j][i] = sig.both(waves[b]);
                    mix += waves[b] * s[7 + b] * 0.01;
                }
                const bias = if (model == .sh101) color * 0.7 else color * 0.16;
                m.out[0].audio.data[j][i] = sig.both(mix * s[16] * 0.01 / @sqrt(1 + bias * mix * mix));
            }
        }
    }
};

// Independent stereo histories. The existing nonlinear solvers integrate the
// four capacitor nodes with oversampling at normal project rates.
const Side = struct {
    ota: vcf.Bank(vcf.Stages) = .{},
    diode: vcf.Bank(vcf.Diodes) = .{},
    hp: V = @splat(0),
    bp: V = @splat(0),
    lp: V = @splat(0),
};
pub const Filter = struct {
    sides: [2]Side = @splat(.{}),
    stereo: bool = false,
    previous: ?Model = null,
    pub fn process(f: *Filter, m: *Module, in: *const Module.Inputs, ctx: *const sig.Context, from: usize, to: usize) void {
        if (from == 0) _ = m.follow(ctx.frames);
        const model: Model = @fromBackingInt(@intCast(m.nearest(0)));
        const s = m.smooth;
        const p = profiles[@backingInt(model)];
        const diode = model == .system100 or model == .sh5;
        if (f.previous != model) {
            f.* = .{ .previous = model };
        }
        const times = vcf.Bank(vcf.Stages).over(m.rate);
        const inner = m.rate * @as(f32, @floatFromInt(times));
        const drive = p.drive * @exp2(s[5] / 6.0206);
        const trim = @exp2(s[13] / 6.0206);
        const high_k = all(1 - @exp(-std.math.tau * @exp2(s[6]) / m.rate));
        const damping = all(1.9 - 1.78 * s[8] * 0.01);
        const band_mix = all(s[9] * 0.01);
        const mode = m.nearest(10);
        const mismatch = V{ -0.04, 0.026, -0.013, 0.033, 0.017, -0.025, 0.01, -0.032 };
        const cap = all(p.cap) * (all(1) + mismatch * all(s[12] * 0.01));
        for (&f.sides) |*side| {
            const core = &side.ota.core;
            core.inverse_cap = all(1) / cap;
            core.divider = all(p.divider);
            core.inverse_product = core.inverse_cap / core.divider;
        }
        for (from..to) |i| {
            const pair = v.lanes(in, 0, i);
            if (!f.stereo and w.largest(pair[0] - pair[1]) > 0) {
                f.stereo = true;
                f.sides[1] = f.sides[0];
            }
            const hz = v.hertz(all(s[1]) + v.first(in, 1, i) * all(s[3] * 0.08) + v.first(in, 2, i) * all(s[4] * 0.01));
            const res = v.unit(all(s[2] * 0.01) + v.first(in, 3, i));
            const c = vcf.Control{ .rate = inner, .k = res * all(p.feedback), .mode = if (model == .system1 and m.nearest(11) == 1) 1 else 0 };
            // Trapezoidal state variable resonator. The separate band is
            // independent of the ladder and can be mixed in or patched out.
            const band_hz = v.hertz(all(s[7]) + v.first(in, 4, i) * all(3));
            const g = w.tan(@min(all(1.32), band_hz * all(std.math.pi / m.rate)));
            const a = all(1) / (all(1) + g * (g + damping));
            var taps: [2][4]V = undefined;
            const n: usize = if (f.stereo) 2 else 1;
            for (0..n) |side| {
                const b = &f.sides[side];
                const x = v.finite(pair[side]);
                b.hp += high_k * (x - b.hp);
                const high = x - b.hp;
                const bp = a * (b.bp + g * (x - b.lp));
                const lp = b.lp + g * bp;
                b.bp = bp + bp - b.bp;
                b.lp = lp + lp - b.lp;
                const band = damping * bp;
                const feed = if (mode == 3 or model == .system1) high else x;
                const low = if (diode) b.diode.tick(feed * all(drive), hz / cap, &c, times) else b.ota.tick(feed * all(drive), hz, &c, times);
                const filtered = v.finite(low * (all(1) + res * all(if (diode) 1.5 else 0.9)) / all(@sqrt(p.drive * drive)));
                const main = switch (mode) {
                    1 => high,
                    2 => band,
                    else => filtered + (band - filtered) * band_mix,
                };
                taps[side] = .{ v.finite(main * all(trim)), filtered, high, band };
            }
            inline for (0..4) |k| v.give(m, k, in.voices, i, taps[0][k], taps[n - 1][k]);
        }
    }
};
