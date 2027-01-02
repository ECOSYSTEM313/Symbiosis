//! Percussion cells share an exciter, pitch sweep, output filter and tail.
//! Only the hybrid cell includes all engines and a delay line. Single-purpose
//! cells specialise at compile time so a large kit pays for the parts in use.
const std = @import("std");
const x = @import("strike.zig");
const noise = @import("tones.zig").noise;
const Control = @import("control.zig");
const mix = std.math.lerp;

const Engine = enum { partials, stack, binary, morph, shell, wires, impact, hybrid };
pub const Partials = Voice(.partials, 97, 620, "SPREAD", "MORPH", "FOLD");
pub const Stack = Voice(.stack, 138, 470, "RATIO", "INDEX", "CROSS");
pub const Binary = Voice(.binary, 740, 135, "CLOCK", "BITS", "GRAIN");
pub const Morph = Voice(.morph, 170, 390, "SHAPE", "DRIFT", "FOLD");
pub const Shell = Voice(.shell, 124, 780, "SHELL", "PLACE", "LOSS");
pub const Wires = Voice(.wires, 177, 320, "TENSION", "WIRES", "SNAP");
pub const Impact = Voice(.impact, 48, 855, "BEATER", "BEND", "RAILS");
pub const Hybrid = Voice(.hybrid, 118, 420, "COLOR", "SHAPE", "EDGE");

const Algorithm = enum(i32) { folded, stack, morph, pulse, impact, wires, space, slap, string, plate, binary, loop, transient };
const Mode = enum(i32) { low, band, high };
const Spectrum = enum(i32) { skin, drop, metal };
const Clock = enum(i32) { fixed, rotate, choose };

const impulse = blk: {
    @setEvalBranchQuota(100000);
    var result: [512]i8 = undefined;
    var state: u32 = 71;
    for (&result, 0..) |*v, i| {
        state = state *% 1664525 +% 1013904223;
        const t = @as(f64, @floatFromInt(i)) / result.len;
        const raw = @as(f64, @floatFromInt(state >> 24)) / 128 - 1;
        v.* = @intFromFloat(122 * (1 - t) * (1 - t) * (0.6 * @sin(2 * std.math.pi * t * (20 - 11 * t)) + 0.4 * raw));
    }
    break :blk result;
};

fn shape(phase: f64, delta: f64, which: f64) f64 {
    const u = 3 * std.math.clamp(which, 0, 1);
    if (u < 1) return mix(x.sine(phase), x.triangle(phase), u);
    if (u < 2) return mix(x.triangle(phase), x.saw(phase, delta), u - 1);
    return mix(x.saw(phase, delta), x.square(phase, delta), u - 2);
}
fn fold(signal: f64, amount: f64) f64 {
    const v = signal * (1 + 6 * amount);
    return 1 - @abs(@mod(v + 1, 4.0) - 2);
}

fn Voice(comptime engine: Engine, comptime hz: i32, comptime decay_ms: i32, comptime a: []const u8, comptime b: []const u8, comptime c: []const u8) type {
    return struct {
        const Self = @This();
        pub const Parameters = struct {
            algorithm: Algorithm = .folded,
            clock: Clock = .fixed,
            spectrum: Spectrum = .skin,
            pitch: f64 = hz,
            decay: f64 = @as(f64, decay_ms) / 1000,
            sweep: f64 = if (engine == .impact) 0.85 else 0.15,
            fall: f64 = 0.062,
            color: f64 = 0.33,
            shape_amount: f64 = 0.47,
            edge: f64 = 0.21,
            attack: f64 = 0.5,
            filter: Mode = .low,
            cutoff: f64 = 11200,
            drive: f64 = 0.25,
            level: f64 = 0.8,
        };
        const select = switch (engine) {
            .hybrid => [_]Control{
                x.choice("algorithm", "ENGINE", &.{ "Fold", "Stack FM", "Morph", "Pulse", "Impact", "Wire", "Space", "Slap", "String", "Plate", "Binary", "Loop", "Click" }),
                x.choice("clock", "ADVANCE", &.{ "Fixed", "Rotate", "Random" }),
            },
            .partials => [_]Control{x.choice("spectrum", "MODE", &.{ "Skin", "Drop", "Metal" })},
            else => [_]Control{},
        };
        pub const controls = select ++ [_]Control{
            x.pitch(24, 2400, hz),                                          x.time("decay", "DECAY MS", 40, 3600, decay_ms),
            x.percent("sweep", "SWEEP", if (engine == .impact) 85 else 15), x.time("fall", "FALL MS", 4, 850, 62),
            x.percent("color", a, 33),                                      x.percent("shape_amount", b, 47),
            x.percent("edge", c, 21),                                       x.percent("attack", "ATTACK", 50),
            x.choice("filter", "FILTER", &.{ "Low", "Band", "High" }),      .{ .name = "CUTOFF", .field = "cutoff", .min = 80, .max = 20000, .per = 1, .initial = 11200, .log = true },
            x.percent("drive", "DRIVE", 25),                                x.level,
        };
        parameters: Parameters = .{},
        rate: f64 = 48000,
        ratio: f64 = 1,
        phase: [8]f64 = @splat(0),
        weight: [8]f64 = @splat(0),
        loss: [8]f64 = @splat(0),
        env: f64 = 0,
        bend: f64 = 0,
        velocity: f64 = 0,
        clock_phase: f64 = 0,
        held: f64 = 0,
        lfsr: u32 = 0x5fad,
        seed: u32 = 0x265f1471,
        age: usize = 0,
        hits: u32 = 0,
        algo: Algorithm = .folded,
        decay: f64 = 0,
        fall: f64 = 0,
        attack_step: f64 = 1,
        filter: x.Poles = .{},
        coefficients: x.Poles.Set = .{ .g = 0, .k = 1, .d = 1 },
        halve: x.Halve = .{},
        tail: x.Tail = .{},
        // Two oscillator ticks per sample. 24 Hz at the maximum host
        // rate of 384 kHz needs 32,000 ticks plus a neighbor for damping.
        string: [if (engine == .hybrid) 32768 else 0]f32 = @splat(0),
        write: usize = 0,
        filled: usize = 0,

        pub fn prepare(s: *Self, rate: f64) void {
            s.rate = x.safeRate(rate);
            s.reset();
        }
        pub fn reset(s: *Self) void {
            s.* = .{ .parameters = s.parameters, .rate = s.rate, .ratio = s.ratio };
            s.tail.prepare(s.rate);
            s.configure();
        }
        pub fn tune(s: *Self, octaves: f64) void {
            s.ratio = @exp2(std.math.clamp(octaves, -6, 6));
        }
        pub fn setParameters(s: *Self, p: Parameters) void {
            if (std.meta.eql(s.parameters, p)) return;
            if (p.algorithm != s.parameters.algorithm or p.clock != s.parameters.clock) s.hits = 0;
            s.parameters = p;
            s.configure();
        }
        fn configure(s: *Self) void {
            const p = s.parameters;
            s.decay = x.keep(p.decay, s.rate);
            s.fall = x.keep(p.fall, s.rate);
            s.attack_step = 1 / @max(1, s.rate * 0.06 * @max(0, p.attack - 0.5));
            s.coefficients = x.Poles.Set.at(p.cutoff, 1.414213562, s.rate);
            if (engine != .partials and engine != .shell and engine != .wires and engine != .hybrid) return;
            for (&s.loss, 0..) |*v, i| {
                const n: f64 = @floatFromInt(i);
                v.* = x.keep(p.decay / (0.05 + n * (0.18 + 0.51 * p.edge)), s.rate);
                // Automation must not restart a ringing mode. Reconstruct its
                // remaining weight at this age when a control moves mid-hit.
                const residual = if (s.age == 0) 1 else @exp(-6.907755279 * @as(f64, @floatFromInt(s.age)) / @max(1, p.decay * s.rate / (0.05 + n * (0.18 + 0.51 * p.edge))));
                s.weight[i] = residual * (if (engine == .shell or engine == .wires)
                    x.sine((n + 1) * (0.075 + 0.35 * p.shape_amount)) / (1 + 0.29 * n)
                else
                    std.math.clamp(1.0 + 5.0 * p.shape_amount - n, 0, 1) / (1 + 0.27 * n));
            }
        }
        pub fn trigger(s: *Self, force: f64) void {
            if (!(force > 0)) return;
            s.tail.hit();
            s.phase = @splat(0);
            s.env = 1;
            s.bend = 1;
            s.velocity = @min(1, force);
            s.age = 0;
            s.write = 0;
            s.filled = 0;
            s.held = noise(&s.seed);
            s.clock_phase = 0;
            s.filter = .{};
            s.halve = .{};
            s.configure();
            const first: u32 = @intCast(@backingInt(s.parameters.algorithm));
            const n = std.enums.values(Algorithm).len;
            s.algo = switch (s.parameters.clock) {
                .fixed => s.parameters.algorithm,
                .rotate => @fromBackingInt(@as(i32, @intCast((first + s.hits % n) % n))),
                .choose => @fromBackingInt(@as(i32, @intCast((s.seed >> 8) % n))),
            };
            s.hits +%= 1;
        }
        pub fn isActive(s: *const Self) bool {
            return s.env > 0.0002;
        }
        fn bank(s: *Self, step: f64, shell: bool) f64 {
            const skin = [_]f64{ 1, 1.594, 2.136, 2.296, 2.653, 2.918, 3.156, 3.501 };
            const plate = [_]f64{ 1, 2.01, 3.88, 5.36, 6.72, 8.17, 10.01, 12.5 };
            const primes = [_]f64{ 1, 3, 5, 7, 11, 13, 17, 19 };
            const p = s.parameters;
            var total: f64 = 0;
            for (0..8) |i| {
                const harmonic: f64 = @floatFromInt(i + 1);
                const ratio = if (shell) mix(skin[i], plate[i], p.color) else mix(harmonic, primes[i], p.color);
                const d = step * ratio;
                if (d < 0.48) {
                    const phase = x.turn(&s.phase[i], d);
                    const harmonic_sample = if (shell) x.sine(phase) else shape(phase, d, p.shape_amount);
                    total += s.weight[i] * harmonic_sample * std.math.clamp((0.48 - d) * 20, 0, 1);
                }
            }
            return 0.65 * total;
        }
        fn fm(s: *Self, step: f64) f64 {
            const p = s.parameters;
            const r = 0.5 + 7.5 * p.color;
            const idx = (0.02 + p.shape_amount * p.shape_amount) * s.env;
            const four = x.sine(x.turn(&s.phase[3], @min(0.4, step * (r + 2.01))));
            const three = x.sine(x.turn(&s.phase[2], @min(0.4, step * 1.506)) + idx * four);
            const two = x.sine(x.turn(&s.phase[1], @min(0.4, step * r)) + idx * p.edge * three);
            const one = x.sine(x.turn(&s.phase[0], step) + idx * two);
            return mix(one, 0.6 * one + 0.55 * three, p.edge);
        }
        fn digital(s: *Self, step: f64, repeat: bool) f64 {
            const p = s.parameters;
            const mask: u32 = if (repeat) 0x60 else 0xb400;
            s.clock_phase += @min(0.98, step * (3 + 100 * p.color));
            if (s.clock_phase >= 1) {
                s.clock_phase -= 1;
                s.lfsr = (s.lfsr >> 1) ^ ((0 -% (s.lfsr & 1)) & mask);
                if (s.lfsr == 0) s.lfsr = 1;
                const levels = @exp2(@round(1 + 6 * p.shape_amount));
                const bipolar = @as(f64, @floatFromInt(s.lfsr & 1)) * 2 - 1;
                s.held = @round(mix(bipolar, noise(&s.seed), p.edge) * levels) / levels;
            }
            return s.held;
        }
        fn guide(s: *Self, step: f64, white: f64) f64 {
            const len: usize = @intFromFloat(std.math.clamp(@round(1 / step), 3, @as(f64, @floatFromInt(s.string.len - 1))));
            const prev = (s.write + s.string.len - len) % s.string.len;
            const y = if (s.filled >= len) s.string[prev] else white;
            const neighbor = if (s.filled > len) s.string[(prev + s.string.len - 1) % s.string.len] else y;
            s.string[s.write] = @floatCast((0.99 - 0.12 * s.parameters.edge) * mix(@as(f64, y), @as(f64, neighbor), s.parameters.color));
            s.write = (s.write + 1) % s.string.len;
            s.filled = @min(s.filled + 1, s.string.len);
            return y;
        }
        fn oscillator(s: *Self, step: f64, white: f64) f64 {
            const p = s.parameters;
            if (engine == .partials) {
                if (p.spectrum == .metal) return fold(s.fm(step), p.edge);
                return fold(s.bank(step, false), p.edge);
            }
            if (engine == .stack) return s.fm(step);
            if (engine == .binary) return s.digital(step, false);
            if (engine == .shell) return s.bank(step, true);
            if (engine == .wires) {
                const membrane = s.bank(step, true);
                const wire = @max(0, @abs(membrane) - 0.19 * (1 - p.edge));
                return membrane + white * p.shape_amount * (wire * 2 + 0.48 * s.bend);
            }
            if (engine == .morph) return fold(shape(x.turn(&s.phase[0], step), step, p.color + p.shape_amount * s.bend), p.edge);
            if (engine == .impact) return x.triangle(x.turn(&s.phase[0], step)) * (1.1 + 3.5 * p.edge) + white * p.color * s.bend;
            const source: f64 = switch (s.algo) {
                .folded => fold(shape(x.turn(&s.phase[0], step), step, p.color * p.shape_amount), p.edge),
                .stack => s.fm(step),
                .morph => shape(x.turn(&s.phase[0], step), step, p.color + p.shape_amount * s.bend),
                .pulse => blk: {
                    const t = x.turn(&s.phase[0], step);
                    const width = 0.08 + p.color * 0.42;
                    break :blk x.saw(t, step) - x.saw(@mod(t + width, 1.0), step);
                },
                .impact => x.triangle(x.turn(&s.phase[0], step)) + white * p.color * s.bend,
                .wires => s.bank(step, true) + white * p.shape_amount,
                .space => x.sine(x.turn(&s.phase[0], step * (1 + p.edge * white))) + white * p.color,
                .slap => blk: {
                    const elapsed = @as(f64, @floatFromInt(s.age)) / s.rate;
                    const spacing = 0.006 + 0.017 * p.color;
                    const burst = if (elapsed < spacing * 4) @exp(-7 * @mod(elapsed, spacing) / spacing) else 0;
                    break :blk white * (0.3 + burst);
                },
                .string => s.guide(step, white),
                .plate => s.bank(step, true) * white + 0.25 * white,
                .binary, .loop => s.digital(step, s.algo == .loop),
                .transient => blk: {
                    const pos: usize = @intFromFloat(@min(512, @as(f64, @floatFromInt(s.age)) * step * 190));
                    const click = if (pos < impulse.len) @as(f64, @floatFromInt(impulse[pos])) / 128 else 0;
                    break :blk x.sine(x.turn(&s.phase[0], step)) * 0.65 + click;
                },
            };
            // The hybrid's three macros retain an audible role even in
            // algorithms where a source uses only one of them.
            const beater = 0.15 * white * p.color * s.bend;
            const hit = source * (1 + p.shape_amount * s.bend);
            return mix(hit, x.saturate(3 * hit), p.edge) + beater;
        }
        pub fn next(s: *Self) f64 {
            if (!s.isActive()) return 0;
            const p = s.parameters;
            const extra = if (engine == .partials and p.spectrum == .drop) @as(f64, 1.6) else if (engine == .impact) p.shape_amount else 0;
            const delta = std.math.clamp(p.pitch * s.ratio * (1 + s.bend * (p.sweep * 4 + extra)) * 0.5 / s.rate, 1e-7, 0.205);
            const white: f64 = noise(&s.seed);
            const transient = white * s.bend * @max(0, 1 - 2 * p.attack);
            const first = x.saturate((s.oscillator(delta, white) + transient) * (1.35 + 5 * p.drive));
            const second = x.saturate((s.oscillator(delta, white) + transient) * (1.35 + 5 * p.drive));
            const mono = s.halve.next(first, second);
            const filtered = s.filter.next(mono, &s.coefficients);
            const amp = s.env * @min(1, @as(f64, @floatFromInt(s.age + 1)) * s.attack_step);
            if (engine == .partials or engine == .wires or engine == .shell or engine == .hybrid) for (&s.weight, s.loss) |*w, loss| {
                w.* *= loss;
            };
            s.env = x.fall(s.env, s.decay);
            s.bend = x.fall(s.bend, s.fall);
            s.age += 1;
            return s.tail.next(filtered[@intCast(@backingInt(p.filter))] * amp * s.velocity * p.level);
        }
    };
}

test "array hybrid rotates through thirteen distinct responses without stale string history" {
    var v = Hybrid{};
    v.prepare(48000);
    v.parameters.clock = .rotate;
    var seen: [13]f64 = undefined;
    for (0..13) |i| {
        v.trigger(1);
        try std.testing.expectEqual(i, @as(usize, @intCast(@backingInt(v.algo))));
        var sum: f64 = 0;
        for (0..6000) |n| {
            const y = v.next();
            try std.testing.expect(std.math.isFinite(y) and @abs(y) <= 1);
            sum += y * y * @as(f64, @floatFromInt(n + 1));
        }
        try std.testing.expect(sum > 0.01);
        for (seen[0..i]) |old| try std.testing.expect(@abs(old - sum) > 0.001);
        seen[i] = sum;
    }
    v.reset();
    v.trigger(1);
    try std.testing.expectEqual(Algorithm.folded, v.algo);
}

test "array cells handle repeated strikes, pitch CV and extreme settings across host rates" {
    inline for (.{ Partials, Stack, Binary, Morph, Shell, Wires, Impact, Hybrid }) |T| {
        var v = T{};
        for ([_]f64{ 8000, 44100, 96000, 192000 }) |rate| {
            v.prepare(rate);
            for (0..13) |i| {
                var p = T.Parameters{};
                p.algorithm = @fromBackingInt(@intCast(i));
                p.spectrum = @fromBackingInt(@intCast(i % 3));
                p.filter = @fromBackingInt(@intCast(i % 3));
                p.pitch = if (i % 2 == 0) 24 else 2400;
                p.decay = 0.04;
                p.cutoff = if (i % 3 == 0) 80 else 20000;
                p.sweep = 1;
                p.drive = 1;
                p.shape_amount = 1;
                p.edge = 1;
                v.setParameters(p);
                v.tune(if (i % 2 == 0) -6 else 6);
                v.trigger(0.85);
                for (0..512) |n| {
                    if (n == 251) {
                        p.drive = 0;
                        v.setParameters(p);
                    }
                    const y = v.next();
                    try std.testing.expect(std.math.isFinite(y) and @abs(y) <= 1);
                }
            }
            for (0..@as(usize, @intFromFloat(rate * 0.1))) |_| _ = v.next();
            try std.testing.expect(!v.isActive());
        }
    }
}

test "Review probe Hybrid Drum String keeps its requested low pitch at 192 kHz" {
    // Compare adjacent periods of rendered audio, independently of delay-line
    // internals. With the pitch sweep and loop averaging off, the noise burst
    // should reappear at the dialed period, quieter on each pass.
    var audio: [3 * 16000 + 3]f64 = undefined;
    var failed = false;
    for ([_]usize{ 96000, 192000, 384000 }) |rate| {
        for ([_]usize{ 24, 32 }) |hz| {
            var voice = Hybrid{};
            voice.prepare(@floatFromInt(rate));
            voice.setParameters(.{
                .algorithm = .string,
                .clock = .fixed,
                .pitch = @floatFromInt(hz),
                .sweep = 0,
                .decay = 3.6,
                .color = 0,
                .shape_amount = 0,
                .edge = 0,
                .attack = 0.5,
                .drive = 0,
            });
            voice.trigger(1);
            const period = rate / hz;
            for (audio[0 .. 3 * period + 3]) |*sample| sample.* = voice.next();
            // Allow for rounding and a couple of samples of filter delay.
            var best: f64 = -1;
            for (period - 2..period + 3) |lag| {
                var xx: f64 = 0;
                var yy: f64 = 0;
                var xy: f64 = 0;
                for (period..2 * period) |i| {
                    const left = audio[i] - audio[i - 1];
                    const right = audio[i + lag] - audio[i + lag - 1];
                    xx += left * left;
                    yy += right * right;
                    xy += left * right;
                }
                try std.testing.expect(xx > 1e-8 and yy > 1e-8);
                best = @max(best, xy / @sqrt(xx * yy));
            }
            if (best < 0.90) {
                std.debug.print("String at {d} Hz sample rate, {d} Hz pitch: expected period {d} frames, best correlation {d:.4}\n", .{ rate, hz, period, best });
                failed = true;
            }
        }
    }
    try std.testing.expect(!failed);
}
