//! Canal Loop 80. A stereo echo and a retrospective sampler. Capturing swaps
//! two recording banks. No part of a take is copied on the audio thread.
const std = @import("std");
const d = @import("../../dsp.zig");
const Self = @This();
const Pair = d.Pair;
const both = d.both;
const clamp = std.math.clamp;

pub const modes = [_][]const u8{ "Delay", "Loop", "One Shot", "Stretch" };
pub const info = d.Info{
    .name = "Canal Loop 80",
    .what = "Delay sampler",
    .words = "80s stereo digital delay sampling lock capture loop trigger overdub reverse granular time stretch pitch",
    .cv = "Pitch",
    .mix = 40,
    .params = &.{
        d.choice("MODE", &modes, 0),
        d.curved("TIME MS", 20, 2000, 375),
        d.range("OFFSET MS", -100, 100, 0),
        d.range("FEEDBACK", 0, 98, 42),
        d.knob("CROSS", 55),
        d.curved("TONE", 300, 20000, 9500),
        d.knob("DRIVE", 15),
        .{ .name = "RATE HZ", .min = 5, .max = 600, .initial = 35, .digits = 2, .log = true },
        d.knob("DEPTH", 12),
        d.range("PITCH", -12, 12, 0),
        d.range("DURATION", 50, 200, 100),
        d.toggle("REVERSE", false),
        d.range("START", 0, 95, 0),
        d.range("END", 5, 100, 100),
        d.range("FADE MS", 0, 60, 6),
        d.toggle("GRAB", false),
        d.toggle("RETRIG", false),
        d.range("TRIGGER DB", -60, 0, 0),
        d.knob("OVERDUB", 0),
    },
};
const Mode = enum { delay, loop, one_shot, stretch };

rate: f32,
echo: d.Line,
banks: [2]d.Line,
writing: usize = 0,
available: usize = 0,
wanted: usize = 0,
pending: usize = 0,
await_audio: bool = false,
captured: usize = 0,
mode: Mode = .delay,
grab: bool = false,
retrig: bool = false,
reverse: bool = false,
threshold: f32 = 0,
armed: bool = true,
quiet: usize = 0,
start: f64 = 0,
end: f64 = 1,
fade: f64 = 0,
first: usize = 0,
length: usize = 0,
cursor: f64 = 0,
grain: f64 = 0,
write_cursor: usize = 0,
playing: bool = false,
duration: f64 = 1,
dub: f32 = 0,
overdub: f32 = 0,
previous: Pair = @splat(0),
anchor: Pair = @splat(0),
ramp: f32 = 1,
ramp_step: f32,
slew: f32,
target_time: Pair = @splat(0),
delay: Pair = @splat(0),
phase: f32 = 0,
step: f32 = 0,
depth: f32 = 0,
feedback: f32 = 0,
cross: f32 = 0,
drive: f32 = 0,
pole: f32 = 1,
low: Pair = @splat(0),
pitch: f32 = 0,
ratio: f32 = 1,
shift_amount: f32 = 0,
read_phase: f32 = 0,
started: bool = false,

pub fn init(a: std.mem.Allocator, rate: f32) !Self {
    if (!std.math.isFinite(rate) or rate < 8000 or rate > 384000) return error.BadSampleRate;
    var echo = try d.Line.init(a, 2.15 * rate);
    errdefer echo.deinit(a);
    var first = try d.Line.init(a, 2 * rate);
    errdefer first.deinit(a);
    return .{
        .rate = rate,
        .echo = echo,
        .banks = .{ first, try d.Line.init(a, 2 * rate) },
        .slew = 1 - @exp(-1 / (0.006 * rate)),
        .ramp_step = 1 / (0.002 * rate),
    };
}

pub fn deinit(s: *Self, a: std.mem.Allocator) void {
    s.echo.deinit(a);
    for (&s.banks) |*line| line.deinit(a);
}

fn soften(s: *Self) void {
    s.anchor = s.previous;
    s.ramp = 0;
}

fn trim(s: *Self) void {
    const n: f64 = @floatFromInt(s.captured);
    const first = @min(s.captured - 8, @as(usize, @intFromFloat(@round(n * s.start))));
    const last = clamp(@as(usize, @intFromFloat(@round(n * s.end))), first + 8, s.captured);
    if (first != s.first or last - first != s.length) {
        s.soften();
        s.first = first;
        s.length = last - first;
        s.cursor = @mod(s.cursor, @as(f64, @floatFromInt(s.length)));
        s.write_cursor %= s.length;
    }
}

fn restart(s: *Self) void {
    if (s.captured == 0 or s.mode == .delay) return;
    s.soften();
    s.cursor = 0;
    s.write_cursor = 0;
    s.grain = 0;
    s.playing = true;
}

pub fn begin(s: *Self, panel: d.Reader(info.params), _: *const d.Clock) void {
    var values: [info.params.len]f32 = undefined;
    for (&values, panel.v, info.params) |*v, x, spec| {
        v.* = if (std.math.isFinite(x)) clamp(x, @as(f32, @floatFromInt(spec.min)), @as(f32, @floatFromInt(spec.max))) else @floatFromInt(spec.initial);
    }
    const p = d.Reader(info.params){ .v = &values };
    const mode: Mode = @fromBackingInt(@intCast(p.pick("MODE")));
    const grab = p.on("GRAB");
    const retrig = p.on("RETRIG");
    const rev = p.on("REVERSE");
    const ms = s.rate * 0.001;
    const time = p.get("TIME MS");
    s.wanted = @intFromFloat(@round(ms * time));
    s.target_time = Pair{ time, @max(5, time + p.get("OFFSET MS")) } * both(ms);
    s.feedback = p.part("FEEDBACK");
    s.cross = p.part("CROSS");
    s.pole = 1 - @exp(-std.math.tau * @min(p.get("TONE"), s.rate * 0.43) / s.rate);
    s.drive = p.part("DRIVE");
    s.step = p.get("RATE HZ") / s.rate;
    s.depth = ms * 3 * p.part("DEPTH");
    s.pitch = p.get("PITCH") / 12;
    s.duration = @as(f64, p.get("DURATION")) / 100;
    s.start = @as(f64, p.get("START")) / 100;
    s.end = @as(f64, p.get("END")) / 100;
    s.fade = ms * p.get("FADE MS");
    s.dub = p.part("OVERDUB");
    s.threshold = if (p.get("TRIGGER DB") < 0) p.gain("TRIGGER DB") else 0;
    if (!s.started) {
        // A freshly loaded sampler preset has no recorded take. The host can
        // tick long before the first note. Full overdub may start on blank tape.
        s.await_audio = mode != .delay and s.dub < 1;
        s.delay = s.target_time;
        s.ratio = @exp2(s.pitch);
        s.started = true;
    }
    const changed = mode != s.mode;
    if (changed or rev != s.reverse) s.soften();
    if (mode == .delay or (grab and !s.grab) or s.dub == 1) s.await_audio = false;
    if (mode == .delay) {
        s.pending = 0;
        s.captured = 0;
        s.playing = false;
    } else if (s.mode == .delay or (grab and !s.grab)) {
        // If recording just began, complete one full window first. A
        // second request cannot truncate the currently playing bank.
        s.pending = s.wanted;
    }
    s.mode = mode;
    s.reverse = rev;
    if (s.captured != 0) s.trim();
    if (changed or (retrig and !s.retrig)) s.restart();
    s.grab = grab;
    s.retrig = retrig;
}

fn weight(t: f32) f32 {
    const u = 1 - @abs(2 * t - 1);
    return u * u * (3 - 2 * u);
}

fn echoTap(s: *const Self, times: Pair) Pair {
    return .{ s.echo.read(times[0] - 1)[0], s.echo.read(times[1] - 1)[1] };
}

fn rolling(s: *Self, x: Pair) Pair {
    s.delay += (s.target_time - s.delay) * both(s.slew);
    s.phase += s.step;
    s.phase -= @floor(s.phase);
    const motion = s.depth * @sin(std.math.tau * s.phase);
    const times = s.delay + Pair{ motion, -motion };
    var wet = s.echoTap(times);
    const shifted = @min(1, 500 * @abs(s.ratio - 1));
    s.shift_amount += s.slew * (shifted - s.shift_amount);
    if (s.shift_amount > 0.00001) {
        const span = 0.036 * s.rate;
        const a = s.read_phase;
        const b = if (a < 0.5) a + 0.5 else a - 0.5;
        const left = s.echoTap(times + both(span * a));
        const right = s.echoTap(times + both(span * b));
        wet += (right + (left - right) * both(weight(a)) - wet) * both(s.shift_amount);
        s.read_phase += (1 - s.ratio) / span;
        s.read_phase -= @floor(s.read_phase);
    }
    const send = wet + (d.swap(wet) - wet) * both(s.cross);
    s.low += (send - s.low) * both(s.pole);
    const driven = s.low / @sqrt(both(1) + both(6 * s.drive) * s.low * s.low);
    s.echo.push(x + @min(both(4), @max(both(-4), driven)) * both(s.feedback));
    return wet;
}

fn address(s: *const Self, i: usize) usize {
    const line = &s.banks[1 - s.writing];
    const offset = s.first + if (s.reverse) s.length - 1 - i else i;
    return (line.head -% s.captured +% offset) & (line.data.len - 1);
}

fn sample(s: *const Self, i: usize) Pair {
    return s.banks[1 - s.writing].data[s.address(i)];
}

fn read(s: *const Self, position: f64) Pair {
    // A negative granular phase one ulp below zero may round up to the
    // full span after modulo. Treat that endpoint as the wrapped start.
    const u = if (position >= @as(f64, @floatFromInt(s.length))) 0 else position;
    const i: usize = @intFromFloat(u);
    const one = s.mode == .one_shot;
    const a = s.sample(i);
    const b = if (i + 1 < s.length) s.sample(i + 1) else if (one) a else s.sample(0);
    const y = a + (b - a) * both(@floatCast(u - @floor(u)));
    if (s.fade <= 0) return y;
    // Crossfade both edges toward the same seam value. No samples are
    // removed from the loop period. A one-shot fades to silence instead.
    const last: f64 = @floatFromInt(s.length - 1);
    const distance = @max(0, @min(u, last - u));
    const edge = @min(s.fade, last * 0.25);
    if (distance >= edge) return y;
    const t: f32 = @floatCast(distance / edge);
    const seam = if (one) both(0) else (s.sample(0) + s.sample(s.length - 1)) * both(0.5);
    return seam + (y - seam) * both(t * t * (3 - 2 * t));
}

fn playback(s: *Self, x: Pair) Pair {
    if (!s.playing) return both(0);
    const len: f64 = @floatFromInt(s.length);
    const speed = if (s.mode == .stretch) 1 / s.duration else @as(f64, s.ratio);
    var y: Pair = undefined;
    if (s.mode == .stretch) {
        // Two grains, one half-window apart. Their cursors move at the
        // pitch ratio. The grain anchors travel at the duration ratio.
        const span = @min(0.048 * s.rate, len * 0.5);
        const a = s.grain;
        const b = if (a < 0.5) a + 0.5 else a - 0.5;
        const delta = span * (s.ratio - speed);
        const u = s.read(@mod(s.cursor + a * delta, len));
        const v = s.read(@mod(s.cursor + b * delta, len));
        y = v + (u - v) * both(weight(@floatCast(a)));
        s.grain += 1 / span;
        s.grain -= @floor(s.grain);
    } else {
        y = s.read(s.cursor);
    }
    // A separate unity-rate write head visits one cell per real frame,
    // even when the resampling heads repeat or skip source frames.
    if (s.overdub > 0.00001) {
        const i = s.address(s.write_cursor);
        const old = &s.banks[1 - s.writing].data[i];
        const gain = @sqrt(@max(0, 1 - s.overdub * s.overdub));
        old.* = @min(both(2), @max(both(-2), old.* * both(gain) + x * both(s.overdub)));
    }
    s.write_cursor = (s.write_cursor + 1) % s.length;
    s.cursor += speed;
    if (s.cursor >= len) {
        s.cursor -= len;
        if (s.mode == .one_shot) s.playing = false;
    }
    return y;
}

pub fn tick(s: *Self, input: Pair, _: Pair, cv: f32) Pair {
    if (!s.started) return both(0);
    const finite = @select(f32, @abs(input) <= both(std.math.floatMax(f32)), input, both(0));
    const x = @min(both(8), @max(both(-8), finite));
    const modulation = if (std.math.isFinite(cv)) clamp(cv, -1, 1) else 0;
    s.ratio += s.slew * (@exp2(s.pitch + modulation) - s.ratio);
    s.overdub += s.slew * (s.dub - s.overdub);
    const peak = d.loudest(x);
    if (s.await_audio and peak > 0.00001) {
        // Keep one sample of pre-roll to preserve a leading zero crossing.
        // The recording bank keeps rolling while armed, so an explicit GRAB
        // can still take the normal retrospective window.
        s.available = @min(s.available, 1);
        s.await_audio = false;
    }
    if (!s.await_audio and s.pending > 0 and s.available >= s.pending) {
        s.captured = s.pending;
        s.pending = 0;
        s.writing = 1 - s.writing;
        s.available = 0;
        s.trim();
        s.restart();
    }
    s.banks[s.writing].push(x);
    s.available = @min(s.available + 1, s.banks[s.writing].data.len);
    if (s.threshold > 0 and peak >= s.threshold) {
        if (s.armed) s.restart();
        s.armed = false;
        s.quiet = 0;
    } else if (s.threshold == 0 or peak < 0.5 * s.threshold) {
        s.quiet = @min(s.quiet + 1, @as(usize, @intFromFloat(s.rate)));
        if (s.threshold == 0 or s.quiet >= @as(usize, @intFromFloat(0.012 * s.rate))) s.armed = true;
    } else s.quiet = 0;
    const delay = s.rolling(x);
    const wet = if (s.mode == .delay or s.captured == 0) delay else s.playback(x);
    s.ramp = @min(1, s.ramp + s.ramp_step);
    s.previous = if (s.ramp >= 1) wet else s.anchor + (wet - s.anchor) * both(s.ramp);
    return s.previous;
}

const Panel = struct {
    v: [info.params.len]f32,
    fn defaults() Panel {
        var p: Panel = undefined;
        for (&p.v, info.params) |*v, spec| v.* = @floatFromInt(spec.initial);
        p.set("DEPTH", 0);
        p.set("TIME MS", 20);
        p.set("FADE MS", 0);
        return p;
    }
    fn set(p: *Panel, comptime key: []const u8, value: f32) void {
        inline for (info.params, 0..) |spec, i| {
            if (comptime std.mem.eql(u8, spec.name, key)) {
                p.v[i] = value;
                return;
            }
        }
        @compileError("unknown Latch control");
    }
    fn apply(p: *const Panel, s: *Self) void {
        s.begin(.{ .v = &p.v }, &.{ .rate = s.rate });
    }
};
const expect = std.testing.expect;

test "Canal Loop 80 time, offset and swapped feedback scale at each host rate" {
    for ([_]f32{ 8000, 44100, 48000, 96000, 192000, 384000 }) |rate| {
        var s = try init(std.testing.allocator, rate);
        defer s.deinit(std.testing.allocator);
        var p = Panel.defaults();
        p.set("OFFSET MS", 10);
        p.set("CROSS", 100);
        p.set("FEEDBACK", 50);
        p.set("DRIVE", 0);
        p.apply(&s);
        const left: usize = @intFromFloat(@round(rate * 0.02));
        const right: usize = @intFromFloat(@round(rate * 0.05));
        for (0..right + 1) |i| {
            const y = s.tick(.{ if (i == 0) 1 else 0, 0 }, both(0), 0);
            if (i == left) try expect(y[0] > 0.995);
            if (i + 1 < left) try expect(y[0] == 0);
            if (i + 1 < right) try expect(y[1] < 0.001);
            if (i == right) try expect(y[1] > 0.05);
        }
    }
}

test "Canal Loop 80 locks exactly the recent window across ring wrap, trims and reverses" {
    var s = try init(std.testing.allocator, 8000);
    defer s.deinit(std.testing.allocator);
    var p = Panel.defaults();
    p.apply(&s);
    for (0..s.banks[0].data.len - 53) |_| _ = s.tick(both(-1), both(0), 0);
    for (0..160) |i| _ = s.tick(both(@as(f32, @floatFromInt(i)) / 160), both(0), 0);
    p.set("MODE", 1);
    p.set("START", 25);
    p.set("END", 75);
    p.set("REVERSE", 1);
    p.apply(&s);
    for (0..480) |i| {
        const y = s.tick(both(-0.25), both(0), 0);
        if (i > 16) try std.testing.expectApproxEqAbs(@as(f32, @floatFromInt(119 - i % 80)) / 160, y[0], 0.00001);
    }
    try expect(@abs(s.read(0)[0] - s.read(79)[0]) > 0.45);
    p.set("FADE MS", 6);
    p.apply(&s);
    try std.testing.expectEqual(s.read(0), s.read(79));
    try std.testing.expectApproxEqAbs(@as(f32, 79.0 / 160.0), s.read(40)[0], 0.00001);
    p.set("GRAB", 1);
    p.apply(&s);
    for (0..180) |_| {
        p.apply(&s);
        _ = s.tick(both(0.7), both(0), 0);
    }
    try expect(s.sample(0)[0] == -0.25 and s.pending == 0);
}

test "Canal Loop 80 cold capture, one shot, manual restart and threshold hysteresis" {
    var s = try init(std.testing.allocator, 8000);
    defer s.deinit(std.testing.allocator);
    var p = Panel.defaults();
    p.set("MODE", 2);
    p.set("TRIGGER DB", -12);
    p.apply(&s);
    for (0..160) |_| _ = s.tick(both(0.125), both(0), 0);
    try expect(s.pending == 160 and !s.playing);
    for (0..160) |_| _ = s.tick(both(0), both(0), 0);
    try expect(!s.playing and s.captured == 160);
    for (0..200) |_| _ = s.tick(both(0.8), both(0), 0);
    try expect(!s.playing and !s.armed);
    for (0..96) |_| _ = s.tick(both(0), both(0), 0);
    _ = s.tick(both(0.8), both(0), 0);
    try expect(s.playing and s.cursor == 1);
    p.set("RETRIG", 1);
    for (0..40) |_| {
        p.apply(&s);
        _ = s.tick(both(0), both(0), 0);
    }
    try expect(s.cursor == 40);
}

test "Canal Loop 80 stretch doubles duration independently of octave-up pitch" {
    var s = try init(std.testing.allocator, 48000);
    defer s.deinit(std.testing.allocator);
    var p = Panel.defaults();
    p.set("TIME MS", 120);
    p.set("PITCH", 12);
    p.set("DURATION", 200);
    p.set("MODE", 3);
    p.apply(&s);
    for (0..5760) |i| _ = s.tick(both(@sin(std.math.tau * @as(f32, @floatFromInt(i)) / 96)), both(0), 0);
    var projection: f64 = 0;
    for (0..11520) |i| {
        const y = s.tick(both(0), both(0), 0);
        projection += y[0] * @sin(std.math.tau * @as(f64, @floatFromInt(i)) / 48);
        if (i == 5759) try expect(s.cursor == 2880);
    }
    try expect(s.cursor == 0 and projection / 5760 > 0.98);
}

test "Canal Loop 80 overdub uses bounded unity-rate writes under extreme retargeting" {
    var s = try init(std.testing.allocator, 8000);
    defer s.deinit(std.testing.allocator);
    var p = Panel.defaults();
    p.set("MODE", 1);
    p.set("OVERDUB", 100);
    p.apply(&s);
    for (0..160) |_| _ = s.tick(both(0), both(0), 0);
    for (0..160) |_| _ = s.tick(both(0.5), both(0), 1);
    try expect(s.write_cursor == 0 and s.sample(50)[0] > 0.48);
    for (0..32) |i| {
        p.set("MODE", @floatFromInt(1 + i % 3));
        p.set("START", 95);
        p.set("END", 5);
        p.set("PITCH", if (i % 2 == 0) -12 else 12);
        p.set("REVERSE", @floatFromInt(i % 2));
        p.set("GRAB", @floatFromInt(i % 2));
        p.set("TIME MS", std.math.inf(f32));
        p.apply(&s);
        for (0..2048) |j| {
            const x = if (j % 2 == 0) std.math.inf(f32) else @as(f32, 1e30);
            const cv = if (j % 3 == 0) std.math.nan(f32) else @as(f32, -100);
            const y = s.tick(.{ x, -x }, both(0), cv);
            try expect(d.loudest(y) <= 12 and std.math.isFinite(y[0]) and std.math.isFinite(y[1]));
        }
    }
}

test "Canal Loop 80 cold sampler presets wait through idle blocks and keep the first sound" {
    for (1..4) |mode| {
        var s = try init(std.testing.allocator, 8000);
        defer s.deinit(std.testing.allocator);
        var p = Panel.defaults();
        p.set("MODE", @floatFromInt(mode));
        if (mode == 2) p.set("TRIGGER DB", -18);
        for (0..7) |_| {
            p.apply(&s);
            for (0..113) |_| _ = s.tick(.{ 0, 1e-7 }, both(0), 0);
        }
        try expect(s.await_audio and s.captured == 0);
        // Right-only input opens the window even below the retrigger threshold.
        for (0..159) |_| _ = s.tick(.{ 0, 0.1 }, both(0), 0);
        try expect(!s.await_audio and s.captured == 0);
        for (0..40) |_| _ = s.tick(both(0), both(0), 0);
        try expect(s.captured == 160 and s.previous[1] > 0.09);
    }
}
