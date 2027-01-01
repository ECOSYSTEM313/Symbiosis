//! One local state per patch lane. No block lookahead or audio-thread allocation.
const std = @import("std");
const lib = @import("../workbench/primitives.zig");
const Env = @import("../../../instruments/poly/circuits.zig").Env;
const Self = @This();
const sat = lib.sat;
const clamp = lib.clamp;
const tau = 6.283185307;
cells: @import("logic.zig").State = .{},
panel: [16]f32 = @splat(50),
spectrum: @import("spectral.zig") = .{},
osc: lib.Osc = .{},
slave: lib.Osc = .{},
env: Env = .{},
filter: lib.Filter = .{},
a: [16]f32 = @splat(0),
b: [16]f32 = @splat(0),
poles: [12]f32 = @splat(0),
phase: f32 = 0,
prior: f32 = 0,
last: f32 = 0,
level: f32 = 0,
rate: f32 = 0,
gate: bool = false,
trig: bool = false,
idx: usize = 0,
word: u32 = 1,
fn edge(held: *bool, x: f32) bool {
    const on = x > 0.45;
    const rising = on and !held.*;
    held.* = on;
    return rising;
}
fn advance(phase: *f32, step: f32) bool {
    phase.* += step;
    const wrap = phase.* >= 1 or phase.* < 0;
    phase.* -= @floor(phase.*);
    return wrap;
}
fn f(n: usize) f32 {
    return @floatFromInt(n);
}
fn allpass(z: *f32, x: f32, c: f32) f32 {
    const out = c * x + z.*;
    z.* = x - c * out;
    return out;
}
fn fold(x: f32) f32 {
    return 1 - @abs(@mod(x + 1, 4) - 2);
}
fn mix(a: f32, b: f32, p: f32) f32 {
    return a + (b - a) * p * 0.01;
}
fn hertz(v: f32) f32 {
    return 261.62557 * @exp2(clamp(v, -10, 7));
}
fn dome(s: *Self, x: f32, fs: f32) [2]f32 {
    // Interleaved first-order RC poles, bilinear mapping. Even path lags odd.
    if (s.rate != fs) {
        s.rate = fs;
        var hz: f32 = 7;
        for (&s.poles) |*c| {
            const g = std.math.pi * hz / fs;
            c.* = (g - 1) / (g + 1);
            hz *= 2.35;
        }
    }
    var ab = [2]f32{ x, x };
    for (s.poles, 0..) |c, i| ab[i % 2] = allpass(&s.a[i], ab[i % 2], c);
    return .{ ab[1], ab[0] };
}
pub fn tick(s: *Self, k: lib.Kind, p: lib.Params, x: lib.Frame, fs: f32, connected: [2]bool) lib.Frame {
    var y: lib.Frame = @splat(0);
    switch (k) {
        .b21_cells => return s.cells.cells(p, x, fs),
        .b21_matrix => return @import("logic.zig").matrix(p, x),
        .b21_bank => {
            s.spectrum.prepare(fs, p[0], 1, 1);
            const taps = s.spectrum.bank(x[0], s.panel, clamp(p[1] * 0.01 + x[1], -1, 1));
            var sum: f32 = 0;
            for (taps, 0..) |v, i| {
                y[i + 1] = sat(v * p[i + 2] * 0.02);
                sum += y[i + 1];
            }
            y[0] = mix(x[0], sat(sum), p[6]) * p[7] * 0.014;
        },
        .b21_voc => {
            s.spectrum.prepare(fs, p[0], p[1], p[2]);
            const result = s.spectrum.vocode(x[0], x[1], s.panel, @intFromFloat(@round(p[3] + 8 * x[2])), p[7] > 0 or x[3] > 0.45, 1 + 0.23 * p[4], p[5] * 0.001);
            y[1] = sat(result[0] * 2);
            y[2] = result[1];
            y[0] = mix(x[1], y[1], p[6]);
        },
        .b21_caps => {
            const hz = lib.hz(p[0] * @exp2(clamp(p[5] * 0.01 * x[2] + p[4] * 0.04 * x[3], -10, 10)), fs);
            if (edge(&s.gate, x[1])) {
                s.phase = 0;
                s.idx = 0;
            }
            // Sync realigns the commutator without erasing stored charge.
            const step = hz / fs;
            const square: f32 = if (s.idx < 4) 1 else -1;
            const u = sat(x[0] * (1 + p[7] * 0.03) + square * p[3] * 0.01 + p[2] * s.last * 0.01);
            const alpha = 1 - @exp(-(0.15 + p[1] * 0.065) * step);
            const i = s.idx;
            s.a[i] += alpha * (u - s.a[i]);
            s.b[i] += alpha * (s.a[i] - s.b[i]);
            s.last = s.b[i];
            y[1] = s.last;
            y[0] = mix(x[0], s.last, p[6]);
            y[3] = square;
            if (advance(&s.phase, step)) {
                s.idx = (i + 1) % 8;
                if (s.idx == 0) y[2] = 1;
            }
        },
        .b21_asr => {
            const reset = edge(&s.trig, x[2]);
            const sample = edge(&s.gate, x[1]);
            if (reset) @memset(s.a[0..4], 0) else if (sample) {
                for (0..3) |i| s.a[3 - i] = s.a[2 - i];
                s.a[0] = x[0];
            }
            for (0..4) |i| {
                y[i] = s.a[i];
                s.a[i] *= @exp(-1000 / (fs * p[i]));
            }
        },
        .b21_shift => {
            const ab = s.dome(x[0], fs);
            _ = advance(&s.phase, clamp(p[0] + 0.01 * p[1] + x[1] * p[2] * 10, -0.4 * fs, 0.4 * fs) / fs);
            const a = ab[0] * @cos(tau * s.phase);
            const b = ab[1] * @sin(tau * s.phase);
            y = .{ mix(x[0], a - b, p[3]), a - b, a + b, ab[0], ab[1] };
        },
        .b21_phase => {
            // Four staggered sweeps. Each branch fades to zero at its reset.
            const dir: f32 = if (p[1] == 0) 1 else -1;
            _ = advance(&s.phase, dir * p[0] * 0.01 * @exp2(clamp(x[1], -4, 4)) / fs);
            const u = sat(x[0] + s.last * p[2] * 0.01);
            for (0..4) |i| {
                const phase = @mod(s.phase + f(i) * 0.25, 1);
                const g = @tan(std.math.pi * lib.hz(55 * @exp2(phase * 7), fs) / fs);
                var v = u;
                for (s.a[4 * i ..][0..4]) |*z| v = allpass(z, v, (g - 1) / (g + 1));
                y[1] += 0.25 * (1 - @cos(phase * tau)) * v;
            }
            s.last = y[1];
            y[0] = mix(x[0], s.last, p[3]);
        },
        .b21_osc => {
            const step = lib.hz(hertz(x[0] + p[0] / 12 + p[1] / 1200) * (1 + p[5] * x[4] * 0.01), fs) / fs;
            const width = p[4] * 0.01 + x[2] * 0.32;
            if (edge(&s.gate, x[3])) s.osc.phase = 0;
            const t = s.osc.phase;
            const a = s.osc.tick(step, width, false);
            const b = s.slave.tick(step * @exp2(clamp(p[2] / 12 + p[3] / 1200 + x[1], -8, 8)), 1 - width, true);
            if (s.osc.phase < t) {
                y[4] = 1;
                if (p[6] == 2) s.slave.phase = 0;
                if (p[6] == 1) s.slave.phase = @mod(s.slave.phase - 0.46 * (s.slave.phase - @round(s.slave.phase)), 1);
            }
            y[0] = mix(a.saw, b.pulse, p[7]);
            y[1] = a.saw;
            y[2] = b.pulse;
            y[3] = a.tri;
        },
        .b21_shape => {
            const point = clamp(p[0] * 0.01 + x[1] * 0.45, 0.01, 0.99);
            const height = p[1] * 0.01;
            const t = @min(@abs(x[0]), 1);
            const u = if (t < point) t * height / point else height + (1 - height) * (t - point) / (1 - point);
            y[1] = fold(@as(f32, if (x[0] < 0) -u else u) * (1 + 0.05 * p[2]));
            y[0] = mix(x[0], y[1], p[3]);
        },
        .b21_clip => {
            const drive = clamp(1 + p[0] * 0.09 + 6 * x[1], 1, 14);
            const bias = p[1] * 0.005;
            // First-order antiderivative antialiasing of the soft diode transfer.
            const v = x[0] * drive + bias;
            const d = v - s.prior;
            const soft = if (@abs(d) < 0.001) sat((v + s.prior) * 0.5) else (@sqrt(1 + v * v) - @sqrt(1 + s.prior * s.prior)) / d;
            s.prior = v;
            y[1] = if (p[2] == 0) soft - sat(bias) else if (p[2] == 1) clamp(v, -1, 1) - bias else sat(v * (if (v < 0) @as(f32, 0.48) else 1)) - sat(bias * (if (bias < 0) @as(f32, 0.48) else 1));
            y[0] = mix(x[0], y[1], p[3]);
        },
        .b21_ladder, .b21_svf => {
            const freq = lib.hz(p[0] * @exp2(clamp(p[4] * 0.04 * x[1] + x[2] * p[5] * 0.01 + 2 * x[3], -9, 9)), fs);
            if (k == .b21_svf) {
                y = s.filter.tick(sat(x[0] * (1 + p[3] * 0.025)), freq, p[1] * 0.01, fs);
                y[0] = sat(y[1 + @as(usize, @intFromFloat(p[2]))]);
            } else {
                const g = @tan(std.math.pi * freq / fs);
                const c = g / (1 + g);
                var z: f32 = 0;
                for (s.a[0..4]) |v| z = c * z + (1 - c) * v;
                const fb = 0.039 * p[1];
                const r = if (p[6] == 0) z else if (p[6] == 1) fold(2 * z) else sat(3 * z);
                var u = (x[0] * (1 + p[2] * 0.03) - fb * r) / (1 + fb * c * c * c * c);
                var taps: [4]f32 = undefined;
                for (s.a[0..4], 0..) |*v, i| {
                    const delta = (sat(u) - v.*) * c;
                    u = v.* + delta;
                    v.* = clamp(u + delta, -2, 2);
                    taps[i] = u;
                }
                const modes = [4]f32{ u, taps[1], taps[1] - u, sat(x[0] - 4 * taps[0] + 6 * taps[1] - 4 * taps[2] + u) };
                const n: usize = @intFromFloat(p[3]);
                y = .{ mix(modes[n], modes[(n + 1) % 4], p[7]), u, modes[2], modes[3], 0 };
            }
        },
        .b21_gain => {
            const gain = clamp(x[1] + p[0] * 0.01, 0, 1.5) * (1 + 0.38 * clamp(x[2], 0, 1)) * (0.4 + 0.6 * clamp(x[3], 0, 1));
            y[1] = x[0] * x[4];
            y[0] = sat(mix(x[0], y[1], p[2]) * (1 + p[1] * 0.045)) * gain * p[3] * 0.0045;
        },
        .b21_env => {
            const start = edge(&s.gate, x[0]);
            const trig = edge(&s.trig, x[1]);
            if (start or trig) {
                s.phase = 0;
                s.level = 1;
            }
            const prior = s.env.value;
            const amp = s.env.tick(fs, s.gate, start or trig, p[0], p[1], p[2] * 0.01, p[3]);
            if (advance(&s.phase, p[4] / fs) and p[7] != 0 and s.gate) s.level = 1;
            s.level *= @exp(-(1 + 0.34 * p[5]) / fs);
            y[1] = s.level * @sin(s.phase * tau);
            y[0] = amp * (1 + y[1] * 0.008 * p[6]);
            y[2] = 1 - amp;
            y[3] = if (amp == 0 and prior > 0) 1 else 0;
        },
        else => s.control(k, p, x, fs, connected, &y),
    }
    return y;
}
fn control(s: *Self, k: lib.Kind, p: lib.Params, x: lib.Frame, fs: f32, connected: [2]bool, y: *lib.Frame) void {
    switch (k) {
        .b21_noise => {
            if (edge(&s.trig, x[1])) s.word = 1;
            const pulse = if (connected[0]) edge(&s.gate, x[0]) else advance(&s.phase, @min(0.95, p[0] / fs));
            const bits: u5 = if (p[1] == 0) 7 else if (p[1] == 1) 15 else 23;
            if (pulse) {
                const tap: u5 = if (bits == 23) 5 else 1;
                const bit = (s.word ^ (s.word >> tap)) & 1;
                s.word = ((s.word >> 1) | (bit << (bits - 1))) & ((@as(u32, 1) << bits) - 1);
                if (s.word == 0) s.word = 1;
            }
            const v: f32 = if (s.word & 1 == 1) 1 else -1;
            s.lowpass(v, 1 - @exp(-(200 + 500 * p[2]) / fs));
            y[0] = s.level * p[3] * 0.01;
            y[1] = v;
            y[2] = if (pulse) 1 else 0;
            y[3] = f(s.word & 127) / 63.5 - 1;
        },
        .b21_hold => {
            const hit = edge(&s.gate, x[1]);
            const c = lib.coeff(p[1], fs);
            s.lowpass(x[0], c);
            if (hit or x[2] > 0.45) s.last = if (p[2] == 0) s.level else x[0] else s.last *= @exp(-1000 / (p[0] * fs));
            s.prior += c * (s.last - s.prior);
            y[0] = (if (p[2] == 0) s.last else s.prior) * p[3] * 0.01;
            y[1] = s.last;
            y[2] = x[0] - s.last;
        },
        .b21_pll => {
            // Sample signed wrap error on rising reference edges and integrate frequency trim.
            if (edge(&s.gate, x[0])) {
                s.prior = @round(s.phase) - s.phase;
                const bound = p[1] * 0.01;
                s.last = clamp(s.last + s.prior * p[2] * 0.0008, -bound, bound);
            }
            s.lowpass(s.last + 0.01 * p[2] * s.prior, lib.coeff(p[3], fs));
            const pulse = advance(&s.phase, lib.hz(hertz(x[1] + p[0] / 12 + s.level), fs) / fs);
            y[0] = @sin(s.phase * tau);
            y[1] = s.phase;
            y[2] = if (pulse) 1 else 0;
            y[3] = s.prior;
        },
        .b21_walk => {
            // Slow modulation from a bounded continuous Lorenz system.
            if (edge(&s.gate, x[1]) or s.rate == 0) {
                s.a[0] = 0.7;
                s.a[1] = 1;
                s.a[2] = 19;
                s.rate = 1;
            }
            const dt = @min(0.001, p[0] * 0.01 * @exp2(clamp(x[0], -4, 4)) / fs);
            const u = s.a[0];
            const v = s.a[1];
            const z = s.a[2];
            s.a[0] = clamp(u + dt * 10 * (v - u), -40, 40);
            s.a[1] = clamp(v + dt * (u * (19 + 0.105 * p[2] - z) - v), -48, 48);
            s.a[2] = clamp(z + dt * (u * v - 2.666667 * z), 0, 72);
            y[0] = sat(u * 0.09 + p[3] * 0.01) * 0.01 * p[1];
            y[1] = sat(v * 0.08) * 0.01 * p[1];
            y[2] = sat((z - 24) * 0.06) * 0.01 * p[1];
            y[3] = @max(0, y[0] - y[1]);
            y[4] = @max(0, y[1] - y[0]);
        },
        .b21_rect => {
            const d = (x[0] * p[0] + x[1] * p[1] - x[2] * p[2] - x[3] * p[3]) * 0.01;
            y[0] = @max(0, d);
            y[1] = @max(0, -d);
            y[2] = d;
            y[3] = if (d > 0) 1 else 0;
        },
        .b21_clock => {
            if (edge(&s.gate, x[0])) {
                s.phase = 0;
                s.idx = 0;
            }
            if (p[3] == 0) return;
            const swing = p[2] * 0.007;
            if (advance(&s.phase, 0.1 * p[0] * @exp2(clamp(x[1], -4, 4)) / (fs * (if (s.idx % 2 == 0) 1 + swing else 1 - swing)))) s.idx = (s.idx + 1) % 12;
            for ([_]usize{ 1, 2, 3, 4 }, 0..) |div, i| y[i] = if (s.idx % div == 0 and s.phase < clamp(p[1] * 0.01, 0.01, 0.99)) 1 else 0;
        },
        .b21_seq => {
            const hit = edge(&s.gate, x[0]);
            if (edge(&s.trig, x[1])) s.idx = 0 else if (hit) {
                s.idx = (s.idx + 1) % 8;
                if (s.idx == 0) y[2] = 1;
            }
            y[0] = p[s.idx] / 12;
            y[1] = if (s.gate) 1 else 0;
        },
        .b21_quant => {
            const masks = [_]u16{ 0xfff, 0xab5, 0x5ad, 0x081 };
            const mask = masks[@intFromFloat(p[0])];
            const raw = x[0] * p[2] * 0.12 + 12 * x[1];
            var best: f32 = 1000;
            for (0..13) |i| {
                const n = @floor(raw) - 6 + f(i);
                const bit: u4 = @intFromFloat(@mod(n - p[1], 12));
                if (mask & (@as(u16, 1) << bit) != 0 and @abs(raw - n) < @abs(raw - best)) best = n;
            }
            y[1] = if (s.prior != best) 1 else 0;
            s.prior = best;
            s.lowpass(best / 12, if (p[3] == 0) 1 else lib.coeff(p[3], fs));
            y[0] = s.level;
        },
        else => unreachable,
    }
}
fn lowpass(s: *Self, input: f32, c: f32) void {
    s.level += (input - s.level) * c;
}
