//! R1. The ring holds live input only. Frozen reads never feed the recorder.
const std = @import("std");
const d = @import("dsp.zig");
const Pair = d.Pair;
const both = d.both;
const Self = @This();
const Frame = [3]Pair;
const Mode = enum { stop, listen, hold, auto };
const grids = [_]f64{ 1, 0.5, 1.0 / 3.0, 0.25, 0.125, 0.0625 };
pub const info = d.Info{ .name = "CL1 Repeat", .what = "Spectral repeat", .words = "CL1 R1 repeater glitch stutter listen reverse model freeze slice bass mids highs", .cv = "Hold", .whole = true, .params = &.{
    d.choice("MODE", &.{ "Stop", "Listen", "Hold", "Auto" }, 1),
    d.choice("GRID", &.{ "1/4", "1/8", "1/8T", "1/16", "1/32", "1/64" }, 3),
    d.choice("BAND", &.{ "Smart", "All", "Low", "Mid", "High", "Cycle" }, 0),
    d.choice("PLAY", &.{ "Forward", "Reverse", "Bounce", "Half", "Double" }, 2),
    d.range("REPEATS", 1, 8, 3),
    d.knob("SENSE", 50),
    d.knob("DECAY", 18),
    d.knob("SWAP", 0),
    d.knob("MIX", 80),
} };

/// Logistic accent detector fitted in CL1/Repeater/fit.py. Eight RMS cells.
pub fn probability(cells: [8]f32) f32 {
    var peak: f32 = 0;
    var least: f32 = std.math.inf(f32);
    var sum: f32 = 0;
    var up: f32 = -std.math.inf(f32);
    var down: f32 = up;
    for (cells, 0..) |x, i| {
        peak = @max(x, peak);
        least = @min(x, least);
        sum += x;
        if (i != 0) {
            up = @max(up, x - cells[i - 1]);
            down = @max(down, cells[i - 1] - x);
        }
    }
    if (peak < 0.0001) return 0;
    const z = -6.60812114 + 7.64840871 * (1 - sum / (8 * peak)) + 5.19737749 * up / peak + 2.19371966 * down / peak + 3.75298593 * (1 - least / peak);
    return 1 / (1 + @exp(-z));
}

line: []Frame,
write: usize = 0,
valid: usize = 0,
low: Pair = both(0),
upper: Pair = both(0),
lo: f32,
hi: f32,
mode: Mode = .listen,
playing: bool = false,
expected: ?f64 = null,
grid: usize = 3,
span: usize = 0,
until: usize = 0,
energy: [3][8]f32 = @splat(@splat(0)),
count: usize = 0,
active: bool = false,
manual: bool = false,
length: usize = 0,
phase: usize = 0,
round: usize = 0,
band: usize = 0,
chosen: usize = 0,
play: usize = 0,
repeats: usize = 3,
threshold: f32 = 0.5,
decay: f32 = 0,
swap: f32 = 0,
mix: f32 = 0,
fade: usize,
gain: f32 = 1,
paused: bool = false,
lastBand: usize = 0,

pub fn init(a: std.mem.Allocator, rate: f32) !Self {
    return .{ .line = try a.alloc(Frame, @intFromFloat(@ceil(2 * rate))), .lo = 1 - @exp(-std.math.tau * 240 / rate), .hi = 1 - @exp(-std.math.tau * 3400 / rate), .fade = @max(1, @as(usize, @intFromFloat(rate * 0.002))) };
}
pub fn deinit(s: *Self, a: std.mem.Allocator) void {
    a.free(s.line);
}
/// Invalidate the slice in constant time. Retain the selected controls.
pub fn reset(s: *Self) void {
    s.lastBand = 0;
    s.write = 0;
    s.valid = 0;
    s.active = false;
    s.manual = false;
    s.expected = null;
    s.low = both(0);
    s.upper = both(0);
    s.until = 0;
    s.clearAnalysis();
}
fn clearAnalysis(s: *Self) void {
    s.count = 0;
    s.energy = @splat(@splat(0));
}
pub fn begin(s: *Self, p: d.Reader(info.params), c: *const d.Clock) void {
    const mode: Mode = @fromBackingInt(@intCast(@min(3, p.pick("MODE"))));
    const grid = @min(grids.len - 1, p.pick("GRID"));
    const bpm = if (std.math.isFinite(c.tempo)) std.math.clamp(c.tempo, 30, 300) else 120;
    const span = grids[grid] * 60 * c.rate / bpm;
    s.span = std.math.clamp(@as(usize, @intFromFloat(@round(span))), 1, s.line.len);
    const running = c.playing and std.math.isFinite(c.position) and c.step > 0 and std.math.isFinite(c.step);
    const seek = running and s.expected != null and @abs(c.position - s.expected.?) > 0.002;
    if (c.playing or mode != s.mode) s.paused = false;
    // A transport stop drops the old take. Listen can immediately record
    // another one from live input. An existing Hold or Auto stays disarmed.
    if (!c.playing and s.playing) s.paused = mode != .listen;
    if (mode == .stop or c.playing != s.playing or seek) s.reset();
    if (mode != s.mode or grid != s.grid) {
        s.until = 0;
        if (mode != .hold) s.clearAnalysis();
        if (mode != .hold and !s.manual) s.active = false;
    }
    s.expected = if (running) c.position + c.step * @as(f64, @floatFromInt(c.frames)) else null;
    s.playing = c.playing;
    s.mode = mode;
    s.grid = grid;
    if (running) {
        const u = c.position / grids[grid];
        const distance = (1 - (u - @floor(u))) * span;
        const next: usize = @intFromFloat(@round(distance));
        if (s.until == 0 or @abs(@as(f64, @floatFromInt(s.until)) - distance) > 2) {
            s.until = if (next == 0) s.span else next;
            if (s.count > 0 and s.until > s.span / 2) s.clearAnalysis();
        }
    } else if (s.until == 0) s.until = s.span;
    s.band = @min(5, p.pick("BAND"));
    s.play = @min(4, p.pick("PLAY"));
    s.repeats = std.math.clamp(p.pick("REPEATS"), 1, 8);
    s.threshold = 0.95 - 0.9 * p.part("SENSE");
    s.decay = p.part("DECAY");
    s.swap = p.part("SWAP");
    s.mix = p.part("MIX");
}
fn split(s: *Self, x: Pair) Frame {
    s.low += (x - s.low) * both(s.lo);
    s.upper += (x - s.upper) * both(s.hi);
    return .{ s.low, s.upper - s.low, x - s.upper };
}
fn start(s: *Self, manual: bool) void {
    if (s.valid < s.span) return;
    var winner: usize = 0;
    var best: f32 = -1;
    var total: f32 = 0;
    var score: [3]f32 = undefined;
    var power: [3]f32 = undefined;
    for (s.energy, 0..) |row, i| {
        var rms: [8]f32 = undefined;
        power[i] = 0;
        for (row, &rms) |v, *y| {
            power[i] += v;
            y.* = @sqrt(v * 8 / @as(f32, @floatFromInt(@max(1, s.count))));
        }
        total += power[i];
        score[i] = probability(rms);
    }
    for (score, 0..) |v, i| {
        if (s.band >= 2 and s.band <= 4 and i != s.band - 2) continue;
        const rank = v * @sqrt(power[i] / @max(total, 1e-15));
        if (rank > best) {
            best = rank;
            winner = i;
        }
    }
    if (manual and s.count < s.span / 2) winner = s.lastBand;
    if (!manual) s.lastBand = winner;
    if (!manual and (s.mode != .auto or !s.playing or score[winner] < s.threshold or power[winner] < 0.000001 * @as(f32, @floatFromInt(s.count)))) return;
    s.chosen = winner;
    s.length = s.span;
    s.phase = 0;
    s.round = 0;
    s.gain = 1;
    s.active = true;
    s.manual = manual;
}
fn read(s: *const Self, i: usize, band: usize) Pair {
    const f = s.line[(s.write + s.line.len - s.length + i) % s.line.len];
    return if (band == 3) f[0] + f[1] + f[2] else f[band];
}
pub fn tick(s: *Self, x: Pair, _: Pair, cv: f32) Pair {
    if (s.mode == .stop or s.paused) return x;
    const live = s.split(x);
    const hold = s.mode == .hold or cv >= 0.5;
    if (s.active and s.manual and !hold) {
        s.active = false;
        s.valid = 0;
        s.clearAnalysis();
    }
    if (hold and !s.active) s.start(true);
    if (hold and s.active) s.manual = true;
    var y = x;
    if (!s.active) {
        s.line[s.write] = live;
        s.write = (s.write + 1) % s.line.len;
        s.valid = @min(s.valid + 1, s.line.len);
        const j = @min(7, s.count * 8 / s.span);
        for (live, 0..) |b, i| s.energy[i][j] += 0.5 * @reduce(.Add, b * b);
        s.count += 1;
    } else {
        const band = switch (s.band) {
            0 => s.chosen,
            1 => @as(usize, 3),
            5 => (s.chosen + s.round) % 3,
            else => s.band - 2,
        };
        const reverse = s.play == 1 or (s.play == 2 and s.round % 2 == 1);
        const n = s.length;
        const pos = switch (s.play) {
            3 => (s.phase + (s.round % 2) * n) / 2,
            4 => (s.phase * 2) % n,
            else => if (reverse) n - 1 - s.phase else s.phase,
        };
        var tap = s.read(pos, band);
        if (s.play == 3 and (s.phase + (s.round % 2) * n) % 2 == 1) tap = (tap + s.read((pos + 1) % n, band)) * both(0.5);
        if (s.round % 2 == 1) tap = tap * both(1 - s.swap) + Pair{ tap[1], tap[0] } * both(s.swap);
        const edge = if (s.play == 4) @min(pos, n - 1 - pos) else @min(s.phase, n - 1 - s.phase);
        const fade = @min(s.fade, @max(1, n / 8));
        const env = @as(f32, @floatFromInt(@min(fade, edge))) / @as(f32, @floatFromInt(fade));
        const original = if (band == 3) x else live[band];
        y = x + (tap - original) * both(s.mix * s.gain * env);
        s.phase += 1;
        if (s.phase == n) {
            s.phase = 0;
            s.round +%= 1;
            if (!s.manual) {
                s.gain *= 1 - s.decay;
                if (s.round >= s.repeats) {
                    s.active = false;
                    s.valid = 0;
                }
            }
        }
    }
    s.until -|= 1;
    if (s.until == 0) {
        if (!s.active and !hold and s.count >= s.span * 7 / 8) s.start(false);
        s.clearAnalysis();
        s.until = s.span;
    }
    return y;
}

const T = std.testing;
const defaults = [_]f32{ 1, 3, 1, 0, 3, 50, 18, 0, 100 };
test "CL1 Repeat manual hold captures the preceding slice and stop invalidates history" {
    var s = try init(T.allocator, 48000);
    defer s.deinit(T.allocator);
    var v = defaults;
    const c = d.Clock{ .rate = 48000 };
    s.begin(.{ .v = &v }, &c);
    try T.expectEqual(6000, s.span);
    for (0..9000) |i| {
        const x = Pair{ @as(f32, @floatFromInt(i)) / 10000, -0.25 };
        try T.expectEqual(x, s.tick(x, both(0), 0));
    }
    v[0] = 2;
    s.begin(.{ .v = &v }, &c);
    for (0..12000) |i| {
        const y = s.tick(both(0), both(0), 0);
        if (i % 6000 == 1000) {
            try T.expectApproxEqAbs(@as(f32, 0.4), y[0], 0.0001);
            try T.expectApproxEqAbs(@as(f32, -0.25), y[1], 0.0001);
        }
    }
    v[0] = 0;
    s.begin(.{ .v = &v }, &c);
    try T.expect(!s.active and s.valid == 0);
    try T.expectEqual(both(0.14), s.tick(both(0.14), both(0), 1));
    v[0] = 2;
    s.begin(.{ .v = &v }, &c);
    for (0..12000) |_| try T.expectEqual(both(0), s.tick(both(0), both(0), 0));
}
test "CL1 Repeat high capture preserves the live low component and releases on CV low" {
    var s = try init(T.allocator, 48000);
    defer s.deinit(T.allocator);
    var v = defaults;
    v[2] = 4;
    s.begin(.{ .v = &v }, &.{ .rate = 48000 });
    for (0..6000) |_| _ = s.tick(both(0), both(0), 0);
    for (0..1000) |i| {
        const x = both(0.2 + if (i % 2 == 0) @as(f32, 0.1) else -0.1);
        const y = s.tick(x, both(0), 1);
        if (i > 200) try T.expect(@abs(y[0] - 0.2) < 0.03);
    }
    try T.expect(s.active);
    try T.expectEqual(both(0.5), s.tick(both(0.5), both(0), 0));
    try T.expect(!s.active);
}
test "CL1 Repeat Listen starts fresh at transport stop and records for a manual grab" {
    var s = try init(T.allocator, 48000);
    defer s.deinit(T.allocator);
    var v = defaults;
    var c = d.Clock{ .rate = 48000, .playing = true, .step = 1.0 / 24000.0, .frames = 6000 };
    s.begin(.{ .v = &v }, &c);
    for (0..6000) |_| _ = s.tick(both(0.5), both(0), 0);
    c.playing = false;
    s.begin(.{ .v = &v }, &c);
    try T.expectEqual(0, s.valid);
    for (0..6000) |_| try T.expectEqual(both(-0.25), s.tick(both(-0.25), both(0), 0));
    v[0] = 2;
    s.begin(.{ .v = &v }, &c);
    for (0..1000) |_| _ = s.tick(both(0), both(0), 0);
    try T.expectApproxEqAbs(@as(f32, -0.25), s.tick(both(0), both(0), 0)[0], 0.0001);
}
test "CL1 Repeat detects one high burst, exhausts rounds and clears on transport stop" {
    try T.expect(probability(@splat(0.4)) < 0.01);
    try T.expect(probability(.{ 0, 0, 1, 0.5, 0.1, 0, 0, 0 }) > 0.95);
    var s = try init(T.allocator, 48000);
    defer s.deinit(T.allocator);
    var v = defaults;
    v[0] = 3;
    v[2] = 0;
    v[4] = 2;
    var c = d.Clock{ .rate = 48000, .playing = true, .step = 1.0 / 24000.0 };
    for (0..3) |cycle| {
        var at: usize = 0;
        while (at < 6000) {
            c.position = @as(f64, @floatFromInt(6000 * cycle + at)) * c.step;
            c.frames = @min(37, 6000 - at);
            s.begin(.{ .v = &v }, &c);
            for (at..at + c.frames) |i| {
                const x = if (cycle == 0 and i >= 1500 and i < 2250) (if (i % 2 == 0) @as(f32, 0.4) else -0.4) else 0;
                const y = s.tick(both(x), both(0), 0);
                if (cycle == 1 and i == 1800) try T.expect(@abs(y[0]) > 0.2);
            }
            at += c.frames;
        }
        try T.expectEqual(cycle < 2, s.active);
        try T.expectEqual(2, s.chosen);
    }
    c.playing = false;
    s.begin(.{ .v = &v }, &c);
    for (0..9000) |_| try T.expectEqual(both(0), s.tick(both(0), both(0), 1));
    try T.expectEqual(0, s.valid);
}
test "CL1 Repeat all play modes and band routes stay finite through wrap and seek" {
    var s = try init(T.allocator, 32000);
    defer s.deinit(T.allocator);
    var v = defaults;
    v[1] = 5;
    v[7] = 100;
    var c = d.Clock{ .rate = 32000, .playing = true, .step = 1.0 / 16000.0 };
    s.begin(.{ .v = &v }, &c);
    for (0..64555) |_| _ = s.tick(.{ 0.1, 0.2 }, both(0), 0);
    v[0] = 2;
    for (0..6) |band| for (0..5) |play| {
        v[2] = @floatFromInt(band);
        v[3] = @floatFromInt(play);
        c.position = s.expected.?;
        s.begin(.{ .v = &v }, &c);
        for (0..2000) |_| {
            const y = s.tick(.{ 0.1, 0.2 }, both(0), 0);
            try T.expect(@reduce(.Max, @abs(y)) < 1);
        }
    };
    try T.expect(s.active);
    c.position = 99;
    s.begin(.{ .v = &v }, &c);
    try T.expect(!s.active and s.valid == 0);
}
