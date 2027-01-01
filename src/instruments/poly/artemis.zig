//! PD, spectral hybrid and interactive phase voices. Each oscillator owns
//! a fractional counter. Only the ROM address is quantized to 12 bits.
const std = @import("std");
const c = @import("circuits.zig");
const clamp = std.math.clamp;
const rom = blk: {
    @setEvalBranchQuota(18000);
    var table: [4096]f32 = undefined;
    for (&table, 0..) |*v, n| v.* = @cos(std.math.tau * @as(f32, @floatFromInt(n)) / 4096);
    break :blk table;
};
fn cosine(phase: f32) f32 {
    const at: usize = @intFromFloat((phase - @floor(phase)) * 4096);
    return rom[at & 4095];
}
fn shape(w: usize, x: f32, d: f32) f32 {
    const t = 0.5 - 0.47 * d;
    const warp = if (x < t) 0.5 * x / t else 0.5 + 0.5 * (x - t) / (1 - t);
    return switch (w) {
        0 => cosine(warp),
        1 => cosine(x + 0.075 * d * cosine(2 * x - 0.25)),
        2 => cosine(@min(x / (1 - d * 0.78), 1)),
        3 => cosine(x) * (1 - d) + cosine(2 * x) * d,
        4 => cosine(x) * (1 - d) + d * @max(0, cosine(x - 0.25)),
        else => blk: {
            const window = switch (w) {
                5 => 1 - x,
                6 => 1 - @abs(x * 2 - 1),
                else => @min(1, @min(x, 1 - x) * 5),
            };
            break :blk (1 - cosine(x * (1 + 12 * d))) * window - 0.5;
        },
    };
}
const Osc = struct {
    phase: u32 = 0,
    odd: bool = false,
    fn step(o: *Osc, ratio: f32) f32 {
        const old = o.phase;
        o.phase +%= @as(u32, @intFromFloat(@round(clamp(ratio, 0, 0.47) * 4294967296.0)));
        if (o.phase < old) o.odd = !o.odd;
        return @as(f32, @floatFromInt(o.phase >> 8)) / 16777216;
    }
};
fn dac(sample: f32) f32 {
    // Five gain ranges preserve quiet detail. Undo the range gain once.
    const tap: f32 = if (@abs(sample) < 0.0625) 16 else if (@abs(sample) < 0.125) 8 else if (@abs(sample) < 0.25) 4 else if (@abs(sample) < 0.5) 2 else 1;
    return @round(clamp(sample * tap, -1, 1) * 2047) / (2047 * tap);
}
pub const Voice = struct {
    osc: [8]Osc = @splat(.{}),
    filter: c.Filter = .{},
    clock: f64 = 0,
    held: f32 = 0,
    dc: f32 = 0,
    seed: u32 = 1,
    step_at: f32 = 0,
    fn frame(v: *Voice, p: []const f32, rate: f32, hz: f32, d: f32, engine: i32) f32 {
        v.seed = v.seed *% 1664525 +% 1013904223;
        const jump = if (v.seed >> 24 < @as(u32, @intFromFloat(p[17]))) @as(f32, 2) else 1;
        const waveA: usize = @intFromFloat(p[12]);
        const waveB: usize = @intFromFloat(p[13]);
        const base = hz / rate;
        const detune = @exp2(p[19] / 1200);
        var sum: f32 = 0;
        var last: f32 = 0;
        var total: f32 = 0;
        for (0..4) |j| {
            const slot = 48 + j * 3;
            const mode: usize = @intFromFloat(p[slot]);
            const weight = p[slot + 2] * 0.01;
            const ratio = p[slot + 1] * 0.01;
            const a = &v.osc[2 * j];
            const b = &v.osc[2 * j + 1];
            const ax = a.step(base * ratio * jump);
            const bx = b.step(base * detune);
            if (weight == 0) continue;
            const amount = clamp(d + 0.08 * @as(f32, @floatFromInt(j)), 0, 1);
            const swap = p[16] > 0.5 and a.odd;
            const ext = last * p[21] * 0.004;
            const mod = if (engine == 2) cosine(ax + ext + 0.11 * amount * shape(if (swap) waveB else waveA, ax, amount)) else shape(if (swap) waveB else waveA, @mod(ax + ext, 1), amount);
            const shift = if (mode == 1) mod * amount * 0.64 else 0;
            const carrier = if (engine == 1) cosine(bx + shift + amount * 0.19 * cosine(2 * bx)) else shape(if (swap) waveA else waveB, @mod(bx + shift, 1), amount);
            last = switch (mode) {
                0 => (carrier + mod) * 0.5,
                1 => carrier,
                else => carrier * mod,
            };
            sum += last * weight;
            total += weight;
        }
        const y = sum / @max(1, total);
        return if (p[22] > 0.5) dac(y) else y;
    }
    pub fn tick(v: *Voice, p: []const f32, sr: f32, hz: f32, fc: f32, lf: f32, env: f32, pressure: f32, start: bool, engine: i32) f32 {
        if (start) {
            v.clock = 1;
            v.step_at = 0;
        }
        const steps = [_]f32{ 0, 0.85, 0.42, 1, 0.27, 0.66, 0.35, 0.18 };
        const j: usize = @intFromFloat(v.step_at);
        const step = steps[j] + (steps[(j + 1) % 8] - steps[j]) * (v.step_at - @floor(v.step_at));
        v.step_at += p[40] * 0.1 / sr;
        if (v.step_at >= 8) v.step_at -= 8;
        const d = clamp(p[14] * 0.01 + p[15] * env * 0.01 + step * p[20] * 0.01 + lf * p[35] * 0.005 + pressure * 0.25, 0, 1);
        const rate = if (p[18] > 0.5) @as(f32, 40000) else sr;
        if (!start) v.clock += @as(f64, rate) / sr;
        while (v.clock >= 1) {
            v.clock -= 1;
            v.held = v.frame(p, rate, hz, d, engine);
        }
        v.dc += (v.held - v.dc) * (1 - @exp(-52 / sr));
        const dry = v.held - v.dc;
        const filtered = v.filter.tick(.ota, sr, dry, fc, p[25] * 0.01, 1 + p[26] * 0.024);
        const mix = p[23] * 0.01;
        return 0.62 * c.sat(dry + (filtered - dry) * mix);
    }
};
test "Artemis low frequency tuning, DAC ranges and phase windows" {
    var o: Osc = .{};
    for (0..40000) |_| _ = o.step(27.5 / 40000.0);
    try std.testing.expectApproxEqAbs(@as(f64, 0.5), @as(f64, @floatFromInt(o.phase)) / 4294967296, 0.00001);
    for ([_]f32{ 0.0008, -0.03, 0.08, -0.18, 0.33, -0.89 }) |a| try std.testing.expectApproxEqAbs(a, dac(a), 0.00025);
    for (0..8) |w| for (0..4096) |i| {
        const x = @as(f32, @floatFromInt(i)) / 4096;
        try std.testing.expect(@abs(shape(w, x, 1)) <= 1.51);
    };
}

test "Artemis all four pairs contribute separately at host and chip rates" {
    var p: [60]f32 = @splat(0);
    p[12] = 5;
    p[13] = 1;
    p[14] = 53;
    p[19] = 8;
    p[22] = 1;
    p[23] = 55;
    p[25] = 87;
    p[40] = 30;
    for (0..4) |j| p[49 + j * 3] = @floatFromInt(100 * (j + 1));
    for ([_]f32{ 32000, 44100, 96000 }) |sr| for (0..3) |engine| for (0..4) |j| {
        p[18] = @floatFromInt(j % 2);
        p[48 + j * 3] = @floatFromInt(j % 3);
        p[50 + j * 3] = 75;
        var v: Voice = .{};
        var energy: f32 = 0;
        for (0..2048) |i| {
            const y = v.tick(&p, sr, 220, 1230, 0, 0.5, 0.1, i == 0, @intCast(engine));
            try std.testing.expect(@abs(y) <= 0.63);
            energy += y * y;
        }
        try std.testing.expect(energy > 0.01);
        p[50 + j * 3] = 0;
    };
}
