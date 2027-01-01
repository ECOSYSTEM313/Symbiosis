//! Ion P8 stereo bus. A pair of modulated taps feeds a cross-feedback echo,
//! a damped eight-line room and two shelving bands. prepare() accepts knob
//! values per control block. No allocation or buffer clearing during playback.
const std = @import("std");
const Mod = @import("ion_mod.zig");
const Self = @This();
const Pair = @Vector(2, f32);
const Vec = @Vector(8, f32);
const Allocator = std.mem.Allocator;

pub const time_labels = [_][]const u8{"1/8D"} ++ Mod.sync_labels[1..].*;
pub const max_seconds = 16;
pub const Config = struct {
    chorus: f32 = 0,
    delay: f32 = 0,
    time: usize = 0,
    feedback: f32 = 0.4,
    reverb: f32 = 0,
    size: f32 = 0.5,
    bass: f32 = 0,
    treble: f32 = 0,
};

fn pair(x: f32) Pair {
    return @splat(x);
}
fn vec(x: f32) Vec {
    return @splat(x);
}
fn unit(x: f32) f32 {
    return std.math.clamp(x, 0, 1);
}
fn frames(delay_ms: f32, rate: f32) usize {
    return @max(2, @as(usize, @intFromFloat(@round(rate * 0.001 * delay_ms))));
}
fn shelf(freq: f32, rate: f32) f32 {
    const g = @tan(std.math.pi * @min(0.45, freq / rate));
    return g / (1 + g);
}
fn pole(state: *Pair, x: Pair, c: f32) Pair {
    const change = pair(c) * (x - state.*);
    const out = state.* + change;
    state.* = out + change;
    return out;
}

const Ring = struct {
    data: []Pair,
    cursor: usize = 0,
    valid: usize = 0,

    fn clear(s: *Ring) void {
        s.cursor = 0;
        s.valid = 0;
    }
    fn push(s: *Ring, v: Pair) void {
        s.data[s.cursor] = v;
        s.cursor += 1;
        if (s.cursor == s.data.len) s.cursor = 0;
        s.valid = @min(s.valid + 1, s.data.len);
    }
    fn tap(s: *const Ring, age: f32) Pair {
        const n: usize = @intFromFloat(age);
        if (n > s.valid) return pair(0);
        const i = (if (s.cursor < n) s.data.len else @as(usize, 0)) + s.cursor - n;
        const a = s.data[i];
        const b = if (n == s.valid) pair(0) else s.data[(if (i == 0) s.data.len else i) - 1];
        return a + pair(age - @as(f32, @floatFromInt(n))) * (b - a);
    }
};

// The diffuser and the tank use fixed, mutually offset delays. Rewinding a
// line invalidates its previous contents until all its samples have rotated.
const Line = struct {
    data: []f32,
    cursor: usize = 0,
    ready: bool = false,

    fn read(s: *const Line) f32 {
        return if (s.ready) s.data[s.cursor] else 0;
    }
    fn write(s: *Line, x: f32) void {
        s.data[s.cursor] = x;
        s.cursor += 1;
        if (s.cursor == s.data.len) {
            s.cursor = 0;
            s.ready = true;
        }
    }
    fn diffuse(s: *Line, x: f32) f32 {
        const y = s.read() - 0.61 * x;
        s.write(x + 0.61 * y);
        return y;
    }
};

const Room = struct {
    const taps = [_]f32{ 3.19, 5.03, 17.89, 22.13, 26.51, 29.93, 33.83, 37.37, 41.87, 46.27 };
    storage: []f32,
    lines: [taps.len]Line = undefined,
    damped: Vec = @splat(0),
    damping: f32,

    fn create(a: Allocator, rate: f32) !Room {
        var total: usize = 0;
        for (taps) |ms| total += frames(ms, rate);
        var s = Room{
            .storage = try a.alloc(f32, total),
            .damping = 1 - @exp(-std.math.tau * 5700 / rate),
        };
        @memset(s.storage, 0);
        var from: usize = 0;
        for (&s.lines, taps) |*line, ms| {
            const end = from + frames(ms, rate);
            line.* = .{ .data = s.storage[from..end] };
            from = end;
        }
        return s;
    }
    fn clear(s: *Room) void {
        s.damped = vec(0);
        for (&s.lines) |*line| {
            line.cursor = 0;
            line.ready = false;
        }
    }
    fn tick(s: *Room, x: Pair, gain: f32) Pair {
        const l = s.lines[0].diffuse(x[0] * 0.32);
        const r = s.lines[1].diffuse(x[1] * 0.32);
        const input = Vec{ l, r, -r, -l, -l, r, l, -r };
        var taps_out: Vec = undefined;
        inline for (0..8) |i| taps_out[i] = s.lines[2 + i].read();
        s.damped += (taps_out - s.damped) * vec(s.damping);
        // Orthogonal reflection about the all-ones direction. Only gain and
        // the in-loop low pass absorb energy, even with full stereo input.
        const reflected = vec(0.25 * @reduce(.Add, s.damped)) - s.damped;
        const back = input + reflected * vec(gain);
        inline for (0..8) |i| s.lines[i + 2].write(back[i]);
        return pair(0.6) * Pair{
            taps_out[0] + taps_out[1] - taps_out[4] + taps_out[6],
            taps_out[2] + taps_out[3] + taps_out[5] - taps_out[7],
        };
    }
};

rate: f32,
storage: []Pair,
chorus: Ring,
echo: Ring,
room: Room,
phase: f64 = 0,
fade_step: f32,
tap: f32 = 1,
next: f32 = 1,
requested: f32 = 1,
fade: f32 = 1,
bass_coeff: f32,
treble_coeff: f32,
damp_coeff: f32,
bass_mem: Pair = @splat(0),
treble_mem: Pair = @splat(0),
damp_mem: Pair = @splat(0),
target: Vec = @splat(0),
current: Vec = @splat(0),
step: Vec = @splat(0),
ramp: usize = 0,
prepared: bool = false,

pub fn create(a: Allocator, rate: f32) !*Self {
    const s = try a.create(Self);
    errdefer a.destroy(s);
    const short = frames(24, rate) + 2;
    const long = frames(max_seconds * 1000, rate) + 2;
    const lines = try a.alloc(Pair, short + long);
    errdefer a.free(lines);
    @memset(lines, pair(0));
    s.* = .{
        .rate = rate,
        .storage = lines,
        .chorus = .{ .data = lines[0..short] },
        .echo = .{ .data = lines[short..] },
        .room = try Room.create(a, rate),
        .fade_step = 1 / (0.02 * rate),
        .bass_coeff = shelf(200, rate),
        .treble_coeff = shelf(4200, rate),
        .damp_coeff = 1 - @exp(-std.math.tau * 6400 / rate),
    };
    return s;
}
pub fn destroy(s: *Self, a: Allocator) void {
    a.free(s.room.storage);
    a.free(s.storage);
    a.destroy(s);
}
pub fn reset(s: *Self) void {
    s.chorus.clear();
    s.echo.clear();
    s.room.clear();
    s.phase = 0;
    s.bass_mem = pair(0);
    s.treble_mem = pair(0);
    s.damp_mem = pair(0);
    s.fade = 1;
    s.tap = s.requested;
    s.current = s.target;
    s.ramp = 0;
    s.prepared = false;
}
pub fn prepare(s: *Self, cfg: Config, tempo: f32) void {
    const beats: f64 = if (cfg.time == 0) 0.75 else Mod.sync_beats[@min(cfg.time, Mod.sync_beats.len - 1)];
    s.requested = @floatCast(std.math.clamp(beats * 60 * s.rate / @max(1, tempo), 1, s.rate * max_seconds));
    const gain = Vec{
        unit(cfg.chorus),              unit(cfg.delay),                                       0.93 * unit(cfg.feedback),                               unit(cfg.reverb),
        0.57 + 0.388 * unit(cfg.size), @exp2(std.math.clamp(cfg.bass, -12, 12) / 6.0206) - 1, @exp2(std.math.clamp(cfg.treble, -12, 12) / 6.0206) - 1, 0,
    };
    if (!s.prepared) {
        s.current = gain;
        s.tap = s.requested;
        s.prepared = true;
    } else if (@reduce(.Or, gain != s.target)) {
        s.ramp = frames(6, s.rate);
        s.step = (gain - s.current) / vec(@floatFromInt(s.ramp));
    }
    s.target = gain;
}
fn modulate(s: *Self, x: Pair, wet: f32) Pair {
    // Offset the two delay taps and take the LFO in quadrature.
    const t: f32 = @floatCast(s.phase);
    const l = s.chorus.tap(s.rate * (0.012 + 0.0035 * @sin(std.math.tau * t)));
    const r = s.chorus.tap(s.rate * (0.016 + 0.0035 * @cos(std.math.tau * t)));
    s.phase += 0.41 / @as(f64, s.rate);
    if (s.phase >= 1) s.phase -= 1;
    s.chorus.push(x);
    return x + pair(wet * 0.48) * (Pair{ l[0], r[1] } - x);
}
fn delay(s: *Self, x: Pair, wet: f32, feedback: f32) Pair {
    // Queuing a new time until the current crossfade has finished keeps
    // repeated tempo changes continuous without slewing pitch.
    if (s.fade == 1 and s.tap != s.requested) {
        if (s.echo.valid == 0) {
            s.tap = s.requested;
        } else {
            s.next = s.requested;
            s.fade = 0;
        }
    }
    var ret = s.echo.tap(s.tap);
    if (s.fade < 1) {
        ret += pair(s.fade) * (s.echo.tap(s.next) - ret);
        s.fade = @min(1, s.fade + s.fade_step);
        if (s.fade == 1) s.tap = s.next;
    }
    s.damp_mem += pair(s.damp_coeff) * (ret - s.damp_mem);
    const send = Pair{ x[0] + 0.28 * x[1], 0.47 * x[1] };
    const crossed = Pair{ s.damp_mem[1], s.damp_mem[0] };
    s.echo.push(send + crossed * pair(feedback));
    return x + ret * pair(0.68 * wet);
}

pub fn tick(s: *Self, x: Pair) Pair {
    if (s.ramp != 0) {
        s.ramp -= 1;
        s.current = if (s.ramp == 0) s.target else s.current + s.step;
        if (s.ramp == 0) {
            if (s.current[0] == 0) s.chorus.clear();
            if (s.current[1] == 0) {
                s.echo.clear();
                s.fade = 1;
                s.damp_mem = pair(0);
            }
            if (s.current[3] == 0) s.room.clear();
        }
    }
    const v = s.current;
    var y = x;
    if (v[0] > 0) y = s.modulate(y, v[0]);
    if (v[1] > 0) y = s.delay(y, v[1], v[2]);
    if (v[3] > 0) y += pair(v[3]) * s.room.tick(y, v[4]);
    const low = pole(&s.bass_mem, y, s.bass_coeff);
    const high = y - pole(&s.treble_mem, y, s.treble_coeff);
    return y + low * pair(v[5]) + high * pair(v[6]);
}

test "Ion P8 dry bypass is exact and the shelf pair reaches calibrated LF and HF gain" {
    const t = std.testing;
    const fx = try Self.create(t.allocator, 44100);
    defer fx.destroy(t.allocator);
    fx.prepare(.{}, 120);
    const x = Pair{ 0.35, -0.65 };
    try t.expectEqual(x, fx.tick(x));
    try t.expectEqual(pair(0), fx.tick(pair(0)));
    fx.reset();
    fx.prepare(.{ .bass = 6.0206, .treble = -6.0206 }, 120);
    for (0..2400) |i| {
        const y = fx.tick(.{ 0.1, if (i % 2 == 0) 0.1 else -0.1 });
        if (i >= 2000) {
            try t.expectApproxEqAbs(0.2, y[0], 0.00001);
            try t.expectApproxEqAbs(0.05, @abs(y[1]), 0.00001);
        }
    }
}
test "Ion P8 stereo echo crosses on the second repeat at the selected tempo across sample rates" {
    const t = std.testing;
    for ([_]usize{ 32000, 48000, 96000 }) |rate| {
        const fx = try Self.create(t.allocator, @floatFromInt(rate));
        defer fx.destroy(t.allocator);
        fx.prepare(.{ .delay = 1, .time = 3, .feedback = 0.6 }, 120);
        const n = rate / 8;
        _ = fx.tick(.{ 1, 0 });
        for (1..n) |_| try t.expectEqual(pair(0), fx.tick(pair(0)));
        const first = fx.tick(pair(0));
        try t.expect(first[0] > 0.5 and first[1] == 0);
        for (1..n) |_| _ = fx.tick(pair(0));
        const second = fx.tick(pair(0));
        try t.expect(second[0] == 0 and second[1] > 0.05);
    }
}
test "Ion P8 chorus, diffuse room and tempo changes preserve a stereo tail and seek reset clears it" {
    const t = std.testing;
    const fx = try Self.create(t.allocator, 48000);
    defer fx.destroy(t.allocator);
    var p = Config{ .chorus = 0.9, .delay = 0.4, .time = 3, .feedback = 0.9, .reverb = 0.8, .size = 1 };
    fx.prepare(p, 108);
    _ = fx.tick(pair(0.4));
    var early: f32 = 0;
    var late: f32 = 0;
    for (1..48000) |i| {
        if (i % 251 == 0) {
            p.time = (i / 251) % time_labels.len;
            fx.prepare(p, 138);
        }
        const y = fx.tick(pair(0));
        try t.expect(@reduce(.Max, @abs(y)) < 1);
        if (i < 790) early += @abs(y[0] - y[1]);
        if (i > 36000) late += @abs(y[0] - y[1]);
    }
    try t.expect(early > 0.05 and late > 0.05);
    fx.reset();
    fx.prepare(p, 108);
    for (0..8000) |_| try t.expectEqual(pair(0), fx.tick(pair(0)));
}
test "Ion P8 switching a send off and back on cannot restore stale samples" {
    const t = std.testing;
    const fx = try Self.create(t.allocator, 48000);
    defer fx.destroy(t.allocator);
    const wet = Config{ .delay = 1, .time = 3, .feedback = 0.9, .reverb = 1, .size = 1 };
    fx.prepare(wet, 120);
    _ = fx.tick(pair(0.5));
    fx.prepare(.{}, 120);
    for (0..480) |_| _ = fx.tick(pair(0));
    fx.prepare(wet, 120);
    for (0..8000) |_| try t.expectEqual(pair(0), fx.tick(pair(0)));
}
