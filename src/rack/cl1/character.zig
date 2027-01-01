//! Optional S4.4–6 voice path. All normalized except route depths.
const std = @import("std");
const m = @import("morph.zig");
const stack = @import("stack.zig");
const bloom = @import("bloom.zig");
const tau = std.math.tau;
pub const Source = enum { sine, triangle, pluck, swell, velocity, pressure, macro1, macro2, macro3, macro4 };
pub const Target = enum { cutoff, resonance, drive, drift, unison, detune, body, string, damping, grain };
pub const Route = struct { source: Source = .sine, target: Target = .cutoff, depth: f32 = 0 };
pub const Patch = struct {
    values: [10]f32 = .{ 0.7, 0.2, 0.2, 0.3, 0.4, 0.4, 0.1, 0, 0.35, 0.2 },
    // two rates, decay and rise times, four performance macros
    controls: [8]f32 = .{ 0.1, 0.3, 0.3, 0.4, 0, 0, 0, 0 },
    treble: f32 = 0,
    sub: f32 = 0,
    noise: f32 = 0,
    noise_tone: f32 = 0.5,
    keytrack: f32 = 0,
    pressure: f32 = 0,
    osc_tune: [2]f32 = .{ 1, 1 },
    dual: stack.Values = @splat(0),
    color: bloom.Params = @splat(0),
    extra: [4]Route = @splat(.{}),
    routes: [8]Route = @splat(.{}),
};
fn clamp(x: f32) f32 {
    return if (std.math.isFinite(x)) std.math.clamp(x, 0, 1) else 0;
}
fn soft(x: f32) f32 {
    return x / @sqrt(1 + x * x);
}
const Mode = struct {
    a: f32 = 0,
    b: f32 = 0,
    c: f32 = 0,
    s: f32 = 0,
    fn tick(r: *Mode, x: f32) f32 {
        const a = r.c * r.a - r.s * r.b + x;
        r.b = r.s * r.a + r.c * r.b;
        r.a = a;
        return r.b;
    }
};
const State = struct {
    dual: stack.Dual = .{},
    color: bloom.State = .{},
    order: u64 = 0,
    age: u64 = 0,
    seed: u32 = 1,
    phase: [2]f32 = @splat(0),
    lfo: [2]f32 = @splat(0),
    step: [2]f32 = @splat(0),
    val: [10]f32 = @splat(0),
    sub_phase: f64 = 0,
    air: f32 = 0,
    air_coeff: f32 = 0,
    low: f32 = 0,
    band: f32 = 0,
    g: f32 = 0,
    k: f32 = 0,
    modes: [3]Mode = @splat(.{}),
    delay: f32 = 0,
    last: f32 = 0,
    fn control(s: *State, v: *m.Voice, p: *const Patch) void {
        const sec = @as(f32, @floatFromInt(s.age)) / v.rate;
        const u = p.controls;
        const src = [_]f32{ @sin(tau * s.lfo[0]), 1 - 4 * @abs(s.lfo[1] - 0.5), @exp(-sec / (0.01 + 2 * clamp(u[2]))), 1 - @exp(-sec / (0.01 + 3 * clamp(u[3]))), v.velocity, v.pressure, clamp(u[4]), clamp(u[5]), clamp(u[6]), clamp(u[7]) };
        for (&s.lfo, 0..) |*ph, i| {
            ph.* += (0.05 + 15 * clamp(u[i]) * clamp(u[i])) * 64 / v.rate;
            ph.* -= @floor(ph.*);
        }
        var y = p.values;
        y[0] += p.keytrack * (v.pitch - 60) / 100.8 + p.pressure * v.pressure;
        s.air_coeff = 1 - @exp(-tau * 120 * @exp2(7 * clamp(p.noise_tone)) / v.rate);
        for (p.routes) |r| y[@backingInt(r.target)] += src[@backingInt(r.source)] * std.math.clamp(r.depth, -1, 1);
        for (p.extra) |r| if (r.depth != 0) {
            y[@backingInt(r.target)] += src[@backingInt(r.source)] * std.math.clamp(r.depth, -1, 1);
        };
        for (&s.val, y) |*a, b| a.* += (if (s.age == 0) @as(f32, 1) else 0.24) * (clamp(b) - a.*);
        const x = s.val;
        const drift = 6 * x[3] * @sin(sec * 2.17 + v.pitch * 1.79 + @as(f32, @floatFromInt(s.order % 17)));
        v.drift = @exp2(drift / 1200);
        for (&s.step, 0..) |*d, i| d.* = v.hz * v.drift / v.rate * @exp2((if (i == 0) @as(f32, -1) else 1) * x[5] * 0.025);
        if (p.color[0] > 0 or p.color[11] > 0 or s.color.active) s.color.control(p.color, v.hz * v.drift, v.rate, sec, v.velocity, v.pressure, x[0], x[1]) else s.color = .{};
        s.g = @tan(std.math.pi * @min(0.42, 55 * @exp2(8.4 * x[0]) / v.rate));
        s.k = 2 - 1.84 * x[1];
        s.delay = std.math.clamp(v.rate / v.hz - 0.5, 2, 8190);
        for (&s.modes, [_]f32{ 1, 2.01, 3.94 }, 0..) |*r, ratio, i| {
            const f = v.hz * ratio * (1 + x[9] * 0.12 * @as(f32, @floatFromInt(i)));
            const rad = if (f < 0.46 * v.rate) @exp(-(4 + 60 * x[8]) * ratio / v.rate) else 0;
            r.c = rad * @cos(tau * f / v.rate);
            r.s = rad * @sin(tau * f / v.rate);
        }
    }
    fn tick(s: *State, v: *m.Voice, p: *const Patch, line: *[8192]f32, dry: f32) [2]f32 {
        if (s.age % 64 == 0) s.control(v, p);
        const x = s.val;
        const gain = 1 + 5 * x[2];
        var input = dry;
        if (p.dual[4] > 0) {
            const tone = s.dual.tick(&p.dual, v.base_hz * v.drift, v.rate, s.seed, p.osc_tune);
            input += (0.45 * tone * v.env * v.velocity - dry) * p.dual[4] * 0.01;
        }
        if (s.color.active) input += v.env * s.color.oscillator();
        if (p.treble > 0) input += 0.23 * v.env * v.velocity * clamp(p.treble) * @import("treble.zig").read(v.phase, v.hz * v.drift, v.rate);
        s.sub_phase += @as(f64, v.hz) * v.drift / (2 * v.rate);
        s.sub_phase -= @floor(s.sub_phase);
        if (p.sub > 0) input += v.env * v.velocity * clamp(p.sub) * 0.42 * @as(f32, @floatCast(@sin(tau * s.sub_phase)));
        if (p.noise > 0) {
            const white = @as(f32, @floatFromInt(s.seed >> 8)) / 8388608 - 1;
            s.air += s.air_coeff * (white - s.air);
            input += v.env * v.velocity * clamp(p.noise) * 0.23 * s.air;
        }
        // Saturating input and bounded integrator states in a TPT lowpass.
        const band = (s.band + s.g * (soft(input * gain) - s.low)) / (1 + s.g * (s.g + s.k));
        const low = s.low + s.g * band;
        s.band = std.math.clamp(2 * band - s.band, -2, 2);
        s.low = std.math.clamp(2 * low - s.low, -2, 2);
        var mid = soft(low) / @sqrt(gain);
        if (p.color[11] > 0) {
            const alt = s.color.filter(input, p.color);
            mid += p.color[11] * (alt - mid);
        }
        var side: f32 = 0;
        if (x[4] > 0) {
            var pair: [2]f32 = undefined;
            for (&pair, &s.phase, s.step) |*o, *ph, d| {
                ph.* += d;
                ph.* -= @floor(ph.*);
                const a = tau * ph.*;
                const c = 2 * @cos(a);
                var prev: f32 = 0;
                var cur = @sin(a);
                var z: f32 = 0;
                for (v.current[0..12], 1..) |amp, j| {
                    if (d * @as(f32, @floatFromInt(j)) >= 0.49) break;
                    z += amp * cur;
                    const next = c * cur - prev;
                    prev = cur;
                    cur = next;
                }
                o.* = z * v.env * x[4] * 0.22;
            }
            mid += pair[0] + pair[1];
            side = pair[0] - pair[1];
        }
        s.seed = s.seed *% 1664525 +% 1013904223;
        const pick = if (s.age < @as(u64, @intFromFloat(v.rate * 0.006))) (@as(f32, @floatFromInt(s.seed >> 8)) / 8388608 - 1) * v.velocity * (0.12 + 0.55 * x[9]) else 0;
        const pos: usize = @intCast(s.age % 8192);
        const d: usize = @intFromFloat(s.delay);
        const j = (pos + 8192 - d) % 8192;
        const frac = s.delay - @as(f32, @floatFromInt(d));
        const a = if (s.age >= d) line[j] else 0;
        const b = if (s.age > d) line[(j + 8191) % 8192] else 0;
        const tap = a + frac * (b - a);
        line[pos] = soft(pick + 0.025 * mid + (0.998 - 0.18 * x[8]) * 0.5 * (tap + s.last));
        s.last = tap;
        var body: f32 = 0;
        for (&s.modes) |*r| body += r.tick((mid + pick) * 48000 / v.rate * 0.003);
        s.age +%= 1;
        mid += v.env * (x[7] * tap + 0.48 * x[6] * soft(body));
        return .{ mid, side };
    }
};
pub const Bank = struct {
    patch: Patch = .{},
    states: [6]State = @splat(.{}),
    lines: [6][8192]f32 = undefined,
    pub fn process(b: *Bank, i: usize, order: u64, v: *m.Voice, dry: f32) [2]f32 {
        const s = &b.states[i];
        if (s.order != order) s.* = .{ .order = order, .seed = @truncate(order) };
        return s.tick(v, &b.patch, &b.lines[i], dry);
    }
};
