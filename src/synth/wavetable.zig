//! The wavetable oscillator of GLIESE_710: fifteen tables to scan through,
//! each limited to the harmonics that fit, and fourteen ways to bend the phase.
const std = @import("std");
const m = @import("math.zig");
const Pair = m.Pair;
const Wavetable = @This();
const Table = @import("table.zig");
pub const copies = 8;
pub const names = [_][]const u8{ "Sine", "Triangle", "Saw", "Square", "Pulse", "Half sine", "Abs sine", "Sine cube", "Hollow odd", "Even glass", "Vocal A", "Metallic", "Sync saw", "Reso fold", "Noisy" };
/// The table that is made from a sound of your own comes after them.
pub const own = names.len;
pub const labels = names ++ [_][]const u8{"Own"};
pub const Warp = enum { off, bend_up, bend_down, bend_both, mirror, sync, window_sync, quantize, fold, formant, pd_saw, pd_square, pd_pulse, pd_resonant, pd_formant };
pub const Params = struct {
    table: usize = 0,
    position: f32 = 0,
    warp: Warp = .off,
    amount: f32 = 0,
    copies: usize = 1,
    detune: f32 = 0,
    spread: f32 = 0,
    /// How far the copies stand apart in the tables.
    scatter: f32 = 0,
    phase: f32 = 0,
    random: f32 = 0,
    breakpoint: f32 = 0.75,
    /// What `own` plays. Without it, `own` plays the saw.
    mine: ?*const Table = null,
};

pub const size = 2048;
pub const levels = 10;
/// Each octave upwards has half the harmonics of the one below.
var bank: [names.len][levels][size]f32 = undefined;
var ready = false;
pub const Complex = [2]f32;
/// Main thread, before the first use.
pub fn prepare() void {
    if (ready) return;
    // JUCE's generator, whose seed decides how the noisy table sounds.
    var dice: u64 = 0x710710;
    for (&bank, 0..) |*table, which| {
        var x: [size]Complex = undefined;
        for (&x, 0..) |*s, i| {
            const p = m.fl(i) / size;
            const sine = @sin(m.tau * p);
            s.* = .{ switch (which) {
                0 => sine,
                1 => 1 - 4 * @abs(p - 0.5),
                2 => 2 * p - 1,
                3 => if (i < size / 2) 1 else -1,
                4 => if (i < size / 4) 1 else -1,
                5 => @max(0, sine),
                6 => @abs(sine),
                7 => sine * sine * sine,
                8 => partials(p, &.{ .{ 1, 1 }, .{ 2, 0.15 }, .{ 3, 0.9 }, .{ 5, 0.6 }, .{ 7, 0.35 }, .{ 9, 0.2 } }),
                9 => partials(p, &.{ .{ 1, 0.65 }, .{ 2, 1 }, .{ 4, 0.55 }, .{ 8, 0.32 }, .{ 12, 0.18 } }),
                10 => partials(p, &.{ .{ 1, 0.45 }, .{ 2, 1 }, .{ 3, 0.35 }, .{ 5, 0.8 }, .{ 8, 0.25 }, .{ 13, 0.45 } }),
                11 => partials(p, &.{ .{ 1, 0.35 }, .{ 3, 0.28 }, .{ 7, 1 }, .{ 11, 0.55 }, .{ 17, 0.32 }, .{ 23, 0.2 } }),
                12 => 2 * m.wrap(p * 3) - 1,
                13 => m.tanh(2.4 * sine + 0.9 * @sin(m.tau * (p * 6 + 0.18 * sine))),
                else => blk: {
                    dice = (dice *% 0x5deece66d +% 11) & 0xffffffffffff;
                    const n = m.fl(@as(u32, @truncate(dice >> 16))) / 4294967296.0;
                    break :blk 0.55 * (n * 2 - 1) + 0.45 * @sin(m.tau * 17 * p);
                },
            }, 0 };
        }
        if (which >= 8) {
            var peak: f32 = 0;
            for (x) |s| peak = @max(peak, @abs(s[0]));
            for (&x) |*s| s[0] /= peak;
        }
        transform(&x, -1);
        for (table, 0..) |*level, k| {
            const limit = @max(1, @as(usize, size / 2) >> @intCast(k));
            var y = x;
            if (limit + 1 < size - limit) @memset(y[limit + 1 .. size - limit], .{ 0, 0 });
            transform(&y, 1);
            for (level, y) |*to, from| to.* = from[0] / size;
        }
    }
    ready = true;
}
fn partials(p: f32, list: []const [2]f32) f32 {
    var sum: f32 = 0;
    for (list) |h| sum += h[1] * @sin(m.tau * h[0] * p);
    return sum;
}
/// A Fourier transform in place, backwards with a `sign` of one, not divided.
pub fn transform(x: *[size]Complex, sign: f64) void {
    for (0..size) |i| {
        const k = @as(usize, @bitReverse(@as(u11, @intCast(i))));
        if (k > i) std.mem.swap(Complex, &x[i], &x[k]);
    }
    var half: usize = 1;
    while (half < size) : (half *= 2) for (0..half) |k| {
        const angle = sign * std.math.pi * @as(f64, @floatFromInt(k)) / @as(f64, @floatFromInt(half));
        const c: f32 = @floatCast(@cos(angle));
        const s: f32 = @floatCast(@sin(angle));
        var i = k;
        while (i < size) : (i += 2 * half) {
            const b = x[i + half];
            const t = Complex{ b[0] * c - b[1] * s, b[0] * s + b[1] * c };
            x[i + half] = .{ x[i][0] - t[0], x[i][1] - t[1] };
            x[i] = .{ x[i][0] + t[0], x[i][1] + t[1] };
        }
    };
}

pub const Setup = struct {
    p: Params,
    ratio: [copies]f32 = undefined,
    offset: [copies]f32 = undefined,
    gain: [copies]Pair = undefined,
    pub fn init(raw: Params) Setup {
        var s = Setup{ .p = raw };
        const p = &s.p;
        p.copies = std.math.clamp(p.copies, 1, copies);
        p.table = @min(p.table, own);
        for (0..p.copies) |i| {
            const place = if (p.copies == 1) 0 else m.fl(i) / m.fl(p.copies - 1) * 2 - 1;
            s.ratio[i] = m.semitones(place * p.detune);
            s.offset[i] = place * p.scatter;
            s.gain[i] = m.pan(place * p.spread) * m.both(@sqrt(2.0) / @sqrt(m.fl(p.copies)));
        }
        return s;
    }
};

phase: [copies]f32 = @splat(0),
seed: u32 = 0x6d2b79f5,

pub fn restart(v: *Wavetable, s: *const Setup) void {
    for (&v.phase) |*p| p.* = m.wrap(s.p.phase + m.unit(&v.seed) * s.p.random);
}
/// `scan` moves through the tables for this frame only.
pub fn tick(v: *Wavetable, s: *const Setup, hz: f32, scan: f32, rate: f32) Pair {
    const p = &s.p;
    const f = m.clamp(hz, 1, rate * 0.49);
    var level: usize = 0;
    while (level < levels - 1 and f * m.fl(@as(usize, size / 2) >> @intCast(level)) > rate * 0.5) level += 1;
    const mine: ?*const Table = if (p.table == own) p.mine else null;
    const table = if (p.table == own) 2 else p.table;
    // A table of your own is scanned from end to end by the knob or by the
    // jack. Among the built-in ones the knob only reaches the next.
    const top: f32 = if (mine) |w| m.fl(w.data.len - 1) else names.len - 1;
    const home = if (mine != null) m.clamp(p.position + scan * 0.25, 0, 1) * top else m.clamp(m.fl(table) + p.position + scan, 0, top);
    const apart: f32 = if (mine != null) top * 0.25 else 1;
    var out = m.both(0);
    for (0..p.copies) |i| {
        const at = m.clamp(home + s.offset[i] * apart, 0, top);
        const a: usize = @intFromFloat(at);
        const t = at - m.fl(a);
        const bent = bend(p, v.phase[i]);
        var x = read(if (mine) |w| &w.data[a][level] else &bank[a][level], bent);
        if (t > 0) x = m.lerp(x, read(if (mine) |w| &w.data[a + 1][level] else &bank[a + 1][level], bent), t);
        x = m.clamp(shape(p, x * window(p, v.phase[i], bent)), -1.2, 1.2);
        out += m.both(x) * s.gain[i];
        v.phase[i] = m.wrap(v.phase[i] + f / rate * s.ratio[i]);
    }
    return @max(m.both(-1.5), @min(m.both(1.5), out));
}
/// One cycle of what is being played, for a picture of it, with the warp on it.
pub fn picture(s: *const Setup, out: []f32) void {
    var voice = Wavetable{};
    var one = s.*;
    one.p.copies = 1;
    one.p.spread = 0;
    one.ratio[0] = 1;
    one.offset[0] = 0;
    one.gain[0] = m.both(1);
    // A rate that fits one cycle into the picture.
    const rate: f32 = @floatFromInt(out.len * 100);
    for (out) |*v| v.* = voice.tick(&one, 100, 0, rate)[0];
}
fn read(table: *const [size]f32, phase: f32) f32 {
    const at = phase * size;
    const n: usize = @intFromFloat(at);
    const t = at - m.fl(n);
    const mask = size - 1;
    const x0 = table[(n + mask) & mask];
    const x1 = table[n & mask];
    const x2 = table[(n + 1) & mask];
    const x3 = table[(n + 2) & mask];
    const a = -0.5 * x0 + 1.5 * x1 - 1.5 * x2 + 0.5 * x3;
    const b = x0 - 2.5 * x1 + 2 * x2 - 0.5 * x3;
    return ((a * t + b) * t + 0.5 * (x2 - x0)) * t + x1;
}
fn broken(p: f32, raw: f32) f32 {
    const at = m.clamp(raw, 0.001, 0.999);
    return if (p < at) 0.5 * p / at else 0.5 + 0.5 * (p - at) / (1 - at);
}
fn power(x: f32, e: f32) f32 {
    return std.math.pow(f32, x, e);
}
fn bend(p: *const Params, at: f32) f32 {
    const a = p.amount;
    if (a <= 1e-5) return at;
    const knee = 0.5 + (p.breakpoint - 0.5) * a;
    return switch (p.warp) {
        .off, .quantize, .fold => at,
        .bend_up => power(at, 1 + a * 8),
        .bend_down => 1 - power(1 - at, 1 + a * 8),
        .bend_both => if (at < 0.5) 0.5 * power(at * 2, 1 + a * 7) else 1 - 0.5 * power((1 - at) * 2, 1 + a * 7),
        .mirror => m.lerp(at, if (at < 0.5) at * 2 else 2 - at * 2, a),
        .sync, .window_sync => m.wrap(at * (1 + a * 8)),
        .formant => m.wrap(at * (1 + a * 12)),
        .pd_saw => broken(at, knee),
        .pd_square => if (at < 0.5) 0.5 * broken(at * 2, knee) else 0.5 + 0.5 * broken((at - 0.5) * 2, knee),
        .pd_pulse => blk: {
            const duty = m.clamp(knee, 0.05, 0.95);
            const b = m.clamp(0.5 + a * 0.45, 0.05, 0.95);
            break :blk if (at < duty) 0.5 * broken(at / duty, b) else 0.5 + 0.5 * broken((at - duty) / (1 - duty), 1 - b);
        },
        .pd_resonant => m.wrap(broken(at, knee) * (1 + a * 15)),
        .pd_formant => m.wrap(broken(at, knee) * (1 + a * 7)),
    };
}
fn window(p: *const Params, at: f32, bent: f32) f32 {
    const a = p.amount;
    if (a <= 1e-5) return 1;
    const w = switch (p.warp) {
        .window_sync => @sin(m.pi * at),
        .formant => @sin(m.pi * bent) * @sin(m.pi * bent),
        .pd_resonant => @sin(m.pi * at) * @sin(m.pi * at),
        .pd_formant => 0.5 + 0.5 * @sin(m.tau * at),
        else => return 1,
    };
    return m.lerp(1, w, a);
}
fn shape(p: *const Params, x: f32) f32 {
    const a = p.amount;
    if (a <= 1e-5) return x;
    return switch (p.warp) {
        .quantize => blk: {
            const steps = 64 - 62 * a;
            break :blk @round(x * steps) / steps;
        },
        .fold => m.fold(x * (1 + a * 6)),
        else => x,
    };
}
