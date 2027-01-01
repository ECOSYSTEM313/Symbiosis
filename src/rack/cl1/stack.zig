//! Fixed-capacity note priority and a pair of programmable oscillators.
const std = @import("std");
const Spec = @import("studio.zig").Spec;
const types = [_][]const u8{ "Analog", "Table", "FM pair", "Phase mod", "Triple", "White", "Pink", "Grains" };
const modes = [_][]const u8{ "Off", "Low pass", "Band pass", "High pass", "Notch", "Ladder", "Comb", "Vowel" };
pub const specs = [_]Spec{
    .{ .name = "PLAY MODE", .labels = &.{ "Poly", "Mono", "Legato" }, .max = 2 },
    .{ .name = "STACK", .min = 1, .max = 6, .initial = 3 },
    .{ .name = "STACK CENTS", .max = 50, .initial = 12 },
    .{ .name = "STACK PAN", .initial = 68 },
    .{ .name = "DUAL MIX" },
    .{ .name = "OSC 1 TYPE", .labels = &types, .max = 7, .initial = 1 },
    .{ .name = "WAVE 1", .min = 1, .max = 32, .initial = 5 },
    .{ .name = "PHASE OFFSET", .min = -100 },
    .{ .name = "OSC 2 TYPE", .labels = &types, .max = 7, .initial = 7 },
    .{ .name = "WAVE 2", .min = 1, .max = 32, .initial = 11 },
    .{ .name = "OSC 2 TUNE", .min = -24, .max = 24 },
    .{ .name = "CROSS MOD", .initial = 12 },
    .{ .name = "GRAIN RATE", .min = -100, .initial = 28 },
    .{ .name = "OSC BALANCE", .initial = 45 },
    .{ .name = "DUAL FILTER", .max = 7, .labels = &modes, .initial = 1 },
    .{ .name = "DUAL CUTOFF", .initial = 73 },
};
pub const Values = [specs.len]f32;
pub const Key = struct { lane: u8, member: u32, note: u8, velocity: f32, bend: f32 = 0, pressure: f32 = 0, slide: f32 = 0 };
pub const Priority = struct {
    keys: [128]Key = undefined,
    len: usize = 0,
    pub fn change(s: *Priority, k: Key) bool {
        var top = false;
        for (s.keys[0..s.len], 0..) |other, i| {
            if (k.lane == other.lane and k.member == other.member and k.note == other.note) {
                top = i + 1 == s.len;
                std.mem.copyForwards(Key, s.keys[i .. s.len - 1], s.keys[i + 1 .. s.len]);
                s.len -= 1;
                break;
            }
        }
        if (k.velocity == 0) return top;
        if (s.len == s.keys.len) {
            std.mem.copyForwards(Key, s.keys[0..127], s.keys[1..]);
            s.len -= 1;
        }
        s.keys[s.len] = k;
        s.len += 1;
        return true;
    }
};
fn wrap(x: f32) f32 {
    return x - @floor(x);
}
fn sine(x: f32) f32 {
    return @sin(std.math.tau * x);
}
fn soft(x: f32) f32 {
    return x / @sqrt(1 + x * x);
}
fn fl(i: usize) f32 {
    return @floatFromInt(i);
}
fn blep(x: f32, d: f32) f32 {
    if (x < d) {
        const a = x / d - 1;
        return -a * a;
    }
    if (x > 1 - d) {
        const a = (x - 1) / d + 1;
        return a * a;
    }
    return 0;
}
fn table(x: f32, d: f32, index: usize) f32 {
    const p = wrap(x);
    switch (index) {
        1 => return sine(p),
        2 => return 2 * p - 1 - blep(p, d),
        3 => return (if (p < 0.5) @as(f32, 1) else -1) + blep(p, d) - blep(wrap(p + 0.5), d),
        4 => return 1 - 4 * @abs(p - 0.5),
        else => {},
    }
    // 28 signed Fourier colors. 5 is a soft tine, 11 a vowel cluster.
    const a = fl(2 + (index - 5) % 7);
    const b = fl(3 + (index - 5) / 7 * 3);
    const ga = std.math.clamp((0.49 - d * a) * 14, 0, 1);
    const gb = std.math.clamp((0.49 - d * b) * 14, 0, 1);
    if (index == 11) return 0.48 * sine(p) + 0.32 * ga * sine(8 * p) + 0.2 * gb * sine(3 * p);
    return 0.57 * sine(p) + (if (index % 2 == 0) @as(f32, -0.25) else 0.25) * ga * sine(a * p) + 0.18 * gb * sine(b * p);
}
const Osc = struct {
    phase: f32 = 0,
    slow: f32 = 0,
    fast: f32 = 0,
    grain: f32 = 0,
    pink: f32 = 0,
    fn tick(o: *Osc, d: f32, kind: usize, index: usize, offset: f32, mod: f32, speed: f32, noise: f32) f32 {
        o.phase = wrap(o.phase + d);
        o.slow = wrap(o.slow + 0.993 * d);
        o.fast = wrap(o.fast + 1.007 * d);
        const x = o.phase + offset;
        return switch (kind) {
            0 => table(x, d, 1 + (index - 1) % 4),
            1 => table(x, d, index),
            2 => sine(x + (0.07 + 0.32 * mod) * sine(o.fast * fl(1 + (index - 1) % 6))),
            3 => sine(x + mod * 0.42 * table(x, d, index)),
            4 => (table(x, d, index) + table(o.slow + offset, d, index) + table(o.fast + offset, d, index)) / 3,
            5 => noise,
            6 => blk: {
                o.pink += 0.095 * (noise - o.pink);
                break :blk 2 * o.pink;
            },
            else => blk: {
                // Two overlapping Hann windows, one every 16 carrier cycles.
                o.grain = wrap(o.grain + d / 32);
                const w = 0.5 - 0.5 * @cos(std.math.tau * o.grain);
                const speed_scale = speed * 2;
                const pos = wrap(o.grain + 0.5);
                const h = d * @abs(speed_scale);
                const one = table(32 * o.grain * speed_scale + offset, h, index);
                const two = table(32 * pos * speed_scale + offset, h, 1 + index % 32);
                break :blk (one * w + two * (1 - w)) * std.math.clamp((0.49 - h) * 16, 0, 1);
            },
        };
    }
};
pub const Dual = struct {
    osc: [2]Osc = @splat(.{}),
    low: f32 = 0,
    band: f32 = 0,
    poles: [4]f32 = @splat(0),
    comb: [2048]f32 = undefined,
    age: usize = 0,
    dc: f32 = 0,
    pub fn tick(s: *Dual, p: *const Values, hz: f32, rate: f32, seed: u32, tune: [2]f32) f32 {
        const d = std.math.clamp(tune[0] * hz / rate, 0.000001, 0.48);
        const depth = p[11] * 0.01;
        const noise = fl(seed >> 8) / 8388608 - 1;
        const step = tune[1] * hz / rate * @exp2(p[10] / 12);
        const y = s.osc[1].tick(@min(0.48, step), @intFromFloat(p[8]), @intFromFloat(@round(p[9])), 0, depth, p[12] * 0.01, noise) * std.math.clamp((0.49 - step) * 16, 0, 1);
        const x = s.osc[0].tick(d, @intFromFloat(p[5]), @intFromFloat(@round(p[6])), p[7] * 0.005 + depth * 0.28 * y, depth, p[12] * 0.01, fl((seed *% 22695477 +% 1) >> 8) / 8388608 - 1);
        const mix = x + (y - x) * p[13] * 0.01;
        s.dc += 0.002 * (mix - s.dc);
        const z = mix - s.dc;
        const fc = @min(0.39, 70 * @exp2(p[15] * 0.075) / rate);
        const mode: usize = @intFromFloat(p[14]);
        if (mode == 0) return z;
        if (mode == 5 or mode == 7) {
            const coeff = 1 - @exp(-std.math.tau * fc);
            var v = soft(1.6 * z - 1.8 * s.poles[3]);
            for (&s.poles) |*pole| {
                pole.* += coeff * (v - pole.*);
                v = pole.*;
            }
            if (mode == 5) return v;
            return (s.poles[0] - s.poles[2]) + 0.45 * (s.poles[1] - s.poles[3]);
        }
        if (mode == 6) {
            const delay: usize = @intFromFloat(std.math.clamp(1 / fc, 2, 2047));
            const tap = if (s.age < delay) 0 else s.comb[(s.age - delay) % 2048];
            s.comb[s.age % 2048] = soft(z + 0.74 * tap);
            s.age +%= 1;
            return 0.65 * z + 0.45 * tap;
        }
        const g = @tan(std.math.pi * fc);
        const b = (s.band + g * (z - s.low)) / (1 + g * (g + 0.87));
        const l = s.low + g * b;
        s.band = 2 * b - s.band;
        s.low = 2 * l - s.low;
        const h = z - l - 0.87 * b;
        return switch (mode) {
            1 => l,
            2 => b,
            3 => h,
            else => h + l,
        };
    }
};

pub const tuning = [_]Spec{
    .{ .name = "FINE A", .min = -50, .max = 50 },     .{ .name = "FINE B", .min = -50, .max = 50 },
    .{ .name = "FINE DIV", .min = -50, .max = 50 },   .{ .name = "FINE TABLE", .min = -50, .max = 50 },
    .{ .name = "FINE LAND", .min = -50, .max = 50 },  .{ .name = "FINE CHOIR", .min = -50, .max = 50 },
    .{ .name = "FINE BODY", .min = -50, .max = 50 },  .{ .name = "FINE PIPE", .min = -50, .max = 50 },
    .{ .name = "FINE OSC 1", .min = -50, .max = 50 }, .{ .name = "FINE OSC 2", .min = -50, .max = 50 },
    .{ .name = "FAN CENTS", .max = 25 },              .{ .name = "SLOW DRIFT" },
    .{ .name = "WARMTH" },                            .{ .name = "ASYMMETRY", .min = -100 },
    .{ .name = "HF SOFTEN" },                         .{ .name = "TRIM DB", .min = -18, .max = 6 },
};
pub const Vintage = struct {
    phase: f64 = 0,
    ratios: [10]f32 = @splat(1),
    drive: f32 = 1,
    bias: f32 = 0,
    blend: f32 = 0,
    coeff: f32 = 1,
    gain: f32 = 1,
    lp: [2]f32 = @splat(0),
    dc: [2]f32 = @splat(0),
    pub fn control(v: *Vintage, p: *const [16]f32, frames: usize, rate: f32) void {
        v.phase += fl(frames) / (rate * 40);
        v.phase -= @floor(v.phase);
        for (&v.ratios, [_]f32{ -0.32, 0.32, 0, -0.72, 0.72, -1, 0.54, 1, -0.48, 0.48 }, 0..) |*r, fan, i| {
            const cents = p[i] + fan * p[10] + 0.04 * p[11] * sine(@as(f32, @floatCast(v.phase)) * fl(i + 2) + 0.41 * fl(i));
            r.* = if (cents == 0) 1 else @exp2(cents / 1200);
        }
        v.blend = p[12] * 0.01;
        v.drive = 1 + 5 * v.blend;
        v.bias = p[13] * 0.005;
        v.coeff = if (p[14] == 0) 1 else 1 - @exp(-std.math.tau * 20000 * @exp2(-p[14] * 0.033) / rate);
        v.gain = @exp2(p[15] / 6.0206);
    }
    pub fn tick(v: *Vintage, x: f32, i: usize) f32 {
        var y = x;
        if (v.blend > 0) {
            const wet = (soft(x * v.drive + v.bias) - soft(v.bias)) / @sqrt(v.drive);
            v.dc[i] += 0.001 * (wet - v.dc[i]);
            y += v.blend * (wet - v.dc[i] - x);
        } else v.dc[i] = 0;
        if (v.coeff == 1) v.lp[i] = y else v.lp[i] += v.coeff * (y - v.lp[i]);
        return v.lp[i] * v.gain;
    }
};

test "S5.5 independent tunings, symmetrical fan and bypass" {
    var v = Vintage{};
    var p: [16]f32 = @splat(0);
    v.control(&p, 64, 48000);
    try std.testing.expectEqual(@as(f32, 0.33), v.tick(0.33, 0));
    for (0..10) |i| {
        p[i] = 11;
        v.control(&p, 64, 48000);
        for (v.ratios, 0..) |r, k| try std.testing.expect((r > 1) == (i == k));
        p[i] = 0;
    }
    p[10] = 14;
    v.control(&p, 64, 48000);
    try std.testing.expect(v.ratios[2] == 1 and v.ratios[0] < 1 and v.ratios[1] > 1);
}
test "S5.5 oscillator pairs, reverse grain playback and filter modes are bounded" {
    var p: Values = undefined;
    for (specs, &p) |spec, *x| x.* = @floatFromInt(spec.initial);
    var s = Dual{};
    for (0..8) |i| {
        p[5] = fl(i);
        p[8] = fl(7 - i);
        p[12] = -72;
        p[14] = fl(i);
        var energy: f32 = 0;
        for (0..4096) |j| {
            const x = s.tick(&p, 330, 48000, @intCast(j * 1024), .{ 1, 1 });
            try std.testing.expect(std.math.isFinite(x) and @abs(x) < 4);
            energy += @abs(x);
        }
        try std.testing.expect(energy > 0.1);
    }
}
