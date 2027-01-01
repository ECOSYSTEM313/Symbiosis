//! R2. Three independent record heads and playback clocks on complementary stereo bands.
const std = @import("std");
const d = @import("dsp.zig");
const probability = @import("cl1_repeat.zig").probability;
const Self = @This();
const Pair = d.Pair;
const both = d.both;
const Mode = enum { stop, listen, hold, auto, weave };
const grid = [_][]const u8{ "Live", "1/4", "1/8.", "1/8", "1/8T", "1/16", "1/32", "1/64" };
const beats = [_]f64{ 0, 1, 0.75, 0.5, 1.0 / 3.0, 0.25, 0.125, 0.0625 };
const play = [_][]const u8{ "Forward", "Reverse", "Bounce", "Half" };
pub const info = d.Info{ .name = "CL1 Memory", .what = "R2 spectral loops", .words = "CL1 R2 repeat spectral memory low mid high independent stutter freeze glitch", .cv = "Hold", .whole = true, .params = &.{
    d.choice("MODE", &.{ "Stop", "Listen", "Hold", "Auto", "Weave" }, 1),
    d.choice("LOW GRID", &grid, 1),
    d.choice("MID GRID", &grid, 4),
    d.choice("HIGH GRID", &grid, 5),
    d.choice("LOW PLAY", &play, 0),
    d.choice("MID PLAY", &play, 2),
    d.choice("HIGH PLAY", &play, 1),
    d.knob("LOW MIX", 65),
    d.knob("MID MIX", 80),
    d.knob("HIGH MIX", 90),
    d.range("REPEATS", 1, 8, 3),
    d.knob("SENSE", 50),
    d.knob("DECAY", 15),
    d.knob("SWAP", 30),
    d.knob("MIX", 85),
} };

const Lane = struct {
    division: usize = 0,
    style: usize = 0,
    depth: f32 = 0,
    head: usize = 0,
    valid: usize = 0,
    period: f64 = 1,
    remaining: f64 = 0,
    count: usize = 0,
    power: [8]f32 = @splat(0),
    length: usize = 0,
    pos: usize = 0,
    passes: usize = 0,
    latched: bool = false,
    gain: f32 = 1,

    fn configure(l: *Lane, g: usize, style: usize, depth: f32, period: f64, beat: ?f64) void {
        if (l.division != g) l.* = .{ .division = g };
        l.style = style;
        l.depth = depth;
        if (g == 0) return;
        if (l.remaining > 0) l.remaining *= period / l.period;
        l.period = period;
        if (beat) |b| {
            const cycles = b / beats[g];
            const distance = (1 - (cycles - @floor(cycles))) * period;
            if (l.remaining == 0 or @abs(l.remaining - distance) > 1.5) l.remaining = if (distance < 0.5) period + distance else distance;
        } else if (l.remaining == 0) l.remaining = period;
    }
    fn analyze(l: *Lane) f32 {
        var rms: [8]f32 = undefined;
        const n: f32 = @floatFromInt(@max(1, l.count));
        var sum: f32 = 0;
        for (&rms, l.power) |*x, p| {
            x.* = @sqrt(8 * p / n);
            sum += p;
        }
        return if (sum < 0.000001 * n) 0 else probability(rms);
    }
    fn freeze(l: *Lane, n: usize, manual: bool) void {
        l.length = n;
        l.pos = 0;
        l.passes = 0;
        l.gain = 1;
        l.latched = manual;
    }
    fn release(l: *Lane) void {
        l.length = 0;
        l.valid = 0;
        l.latched = false;
        l.count = 0;
        l.power = @splat(0);
    }
    fn read(l: *const Lane, buf: []const Pair, j: usize) Pair {
        return buf[(l.head + buf.len - l.length + j) % buf.len];
    }
    fn tick(l: *Lane, s: *const Controls, buf: []Pair, x: Pair, hold: bool) Pair {
        if (l.division == 0) return both(0);
        const span: usize = @intFromFloat(@round(l.period));
        if (!hold and l.latched) l.release();
        if (hold) {
            if (l.length != 0) l.latched = true else if (l.valid >= span) l.freeze(span, true);
        }
        var delta = both(0);
        if (l.length == 0) {
            buf[l.head] = x;
            l.head = (l.head + 1) % buf.len;
            l.valid = @min(l.valid + 1, buf.len);
            const bin = @min(7, l.count * 8 / span);
            l.power[bin] += 0.5 * @reduce(.Add, x * x);
            l.count += 1;
        } else {
            const n = l.length;
            const rev = l.style == 1 or (l.style == 2 and l.passes % 2 != 0);
            const slow = l.pos + (l.passes % 2) * n;
            const at = if (l.style == 3) slow / 2 else if (rev) n - 1 - l.pos else l.pos;
            var tap = l.read(buf, at);
            if (l.style == 3 and slow % 2 == 1) tap = (tap + l.read(buf, (at + 1) % n)) * both(0.5);
            if (l.passes % 2 != 0) tap += (Pair{ tap[1], tap[0] } - tap) * both(s.swap);
            const edge = @min(l.pos, n - 1 - l.pos);
            const fade = @max(1, @min(s.fade, n / 8));
            const u = @as(f32, @floatFromInt(@min(edge, fade))) / @as(f32, @floatFromInt(fade));
            delta = (tap - x) * both(l.depth * l.gain * u * u * (3 - 2 * u));
            l.pos += 1;
            if (l.pos == n) {
                l.pos = 0;
                l.passes +%= 1;
                if (!l.latched) {
                    l.gain *= 1 - s.decay;
                    if (l.passes >= s.repeats) l.release();
                }
            }
        }
        l.remaining -= 1;
        if (l.remaining < 0.5) {
            l.remaining += l.period;
            if (!hold and l.length == 0 and l.count + 1 >= span and l.valid >= @min(span, l.count) and
                (s.mode == .weave or (s.mode == .auto and s.playing and l.analyze() >= s.threshold)))
            {
                l.freeze(@min(span, l.count), false);
            }
            l.count = 0;
            l.power = @splat(0);
        }
        return delta;
    }
};
const Controls = struct {
    mode: Mode = .listen,
    playing: bool = false,
    threshold: f32 = 0.5,
    repeats: usize = 3,
    decay: f32 = 0,
    swap: f32 = 0,
    mix: f32 = 1,
    fade: usize,
};
ctrl: Controls,
memory: []Pair,
lanes: [3]Lane = @splat(.{}),
lo: f32,
hi: f32,
low: Pair = both(0),
upper: Pair = both(0),
expected: ?f64 = null,
paused: bool = false,

pub fn init(a: std.mem.Allocator, rate: f32) !Self {
    const capacity: usize = @intFromFloat(@ceil(2 * rate));
    return .{ .ctrl = .{ .fade = @max(1, @as(usize, @intFromFloat(rate * 0.002))) }, .memory = try a.alloc(Pair, 3 * capacity), .lo = 1 - @exp(-std.math.tau * 240 / rate), .hi = 1 - @exp(-std.math.tau * 3400 / rate) };
}
pub fn deinit(s: *Self, a: std.mem.Allocator) void {
    a.free(s.memory);
}
/// Reset only history. The host retains its parameter selections.
pub fn reset(s: *Self) void {
    s.lanes = @splat(.{});
    s.low = both(0);
    s.upper = both(0);
    s.expected = null;
}
pub fn begin(s: *Self, p: d.Reader(info.params), c: *const d.Clock) void {
    const mode: Mode = @fromBackingInt(@intCast(@min(4, p.pick("MODE"))));
    const running = c.playing and c.step > 0 and std.math.isFinite(c.step) and std.math.isFinite(c.position);
    const seek = running and s.expected != null and @abs(c.position - s.expected.?) > 0.002;
    const changed = s.ctrl.mode != mode;
    if (c.playing or changed) s.paused = false;
    if (!c.playing and s.ctrl.playing) s.paused = mode != .listen;
    if (mode == .stop or seek or c.playing != s.ctrl.playing) s.reset();
    s.expected = if (running) c.position + c.step * @as(f64, @floatFromInt(c.frames)) else null;
    s.ctrl = .{ .mode = mode, .playing = c.playing, .threshold = 0.95 - 0.90 * p.part("SENSE"), .repeats = std.math.clamp(p.pick("REPEATS"), 1, 8), .decay = p.part("DECAY"), .swap = p.part("SWAP"), .mix = p.part("MIX"), .fade = s.ctrl.fade };
    const tempo = if (std.math.isFinite(c.tempo)) std.math.clamp(c.tempo, 30, 300) else 120;
    inline for (.{ "LOW", "MID", "HIGH" }, 0..) |name, i| {
        const l = &s.lanes[i];
        if (changed and mode != .hold and l.length != 0) l.release();
        const g = @min(grid.len - 1, p.pick(name ++ " GRID"));
        const period = std.math.clamp(beats[g] * 60 * c.rate / tempo, 1, @as(f64, @floatFromInt(s.memory.len / 3)));
        l.configure(g, p.pick(name ++ " PLAY"), p.part(name ++ " MIX"), period, if (running) c.position else null);
    }
}
pub fn tick(s: *Self, x: Pair, _: Pair, cv: f32) Pair {
    if (s.paused or s.ctrl.mode == .stop) return x;
    s.low += (x - s.low) * both(s.lo);
    s.upper += (x - s.upper) * both(s.hi);
    const bands = [_]Pair{ s.low, s.upper - s.low, x - s.upper };
    var delta = both(0);
    const cap = s.memory.len / 3;
    for (&s.lanes, bands, 0..) |*l, b, i| delta += l.tick(&s.ctrl, s.memory[i * cap ..][0..cap], b, s.ctrl.mode == .hold or cv >= 0.5);
    return x + delta * both(s.ctrl.mix);
}

const T = std.testing;
const values = [_]f32{ 4, 1, 4, 5, 0, 2, 1, 100, 100, 100, 8, 50, 0, 0, 100 };
test "CL1 Memory three simultaneous loops have independent lengths and heads" {
    var s = try init(T.allocator, 48000);
    defer s.deinit(T.allocator);
    s.begin(.{ .v = &values }, &.{ .rate = 48000 });
    for (0..24000) |i| {
        const x = both(if (i % 7 == 0) @as(f32, 0.3) else -0.12);
        _ = s.tick(x, both(0), 0);
    }
    for (s.lanes, [_]usize{ 24000, 8000, 6000 }, [_]usize{ 0, 2, 3 }) |l, n, r| {
        try T.expectEqual(n, l.length);
        try T.expectEqual(n, l.head);
        try T.expectEqual(r, l.passes);
    }
    var peak: f32 = 0;
    for (0..7000) |_| peak = @max(peak, @abs(s.tick(both(0), both(0), 0)[0]));
    try T.expect(peak > 0.01);
    try T.expectEqual(7000, s.lanes[0].pos);
    try T.expectEqual(7000, s.lanes[1].pos);
    try T.expectEqual(1000, s.lanes[2].pos);
    var v = values;
    v[2] = 0;
    s.begin(.{ .v = &v }, &.{ .rate = 48000 });
    try T.expectEqual(0, s.lanes[1].valid);
    try T.expectEqual(24000, s.lanes[0].length);
    try T.expectEqual(6000, s.lanes[2].length);
}
test "CL1 Memory Auto detects a high accent without waiting for the low grid" {
    var s = try init(T.allocator, 48000);
    defer s.deinit(T.allocator);
    var v = values;
    v[0] = 3;
    var c = d.Clock{ .rate = 48000, .playing = true, .step = 1.0 / 24000.0 };
    s.begin(.{ .v = &v }, &c);
    for (0..6000) |i| {
        const x = if (i >= 1500 and i < 2250) (if (i % 2 == 0) @as(f32, 0.4) else -0.4) else 0;
        _ = s.tick(both(x), both(0), 0);
    }
    try T.expectEqual(6000, s.lanes[2].length);
    try T.expectEqual(0, s.lanes[0].length);
    try T.expectEqual(0, s.lanes[1].length);
    var peak: f32 = 0;
    for (0..6000) |_| peak = @max(peak, @abs(s.tick(both(0), both(0), 0)[1]));
    try T.expect(peak > 0.1);
    c.playing = false;
    s.begin(.{ .v = &v }, &c);
    for (0..12000) |_| try T.expectEqual(both(0), s.tick(both(0), both(0), 1));
    for (s.lanes) |l| try T.expect(l.valid == 0 and l.length == 0);
}
test "CL1 Memory listen, CV, stop and seek leave no audible stale audio" {
    var s = try init(T.allocator, 48000);
    defer s.deinit(T.allocator);
    var v = values;
    v[0] = 1;
    var c = d.Clock{ .rate = 48000, .playing = true, .step = 1.0 / 24000.0, .frames = 25000 };
    s.begin(.{ .v = &v }, &c);
    for (0..25000) |_| try T.expectEqual(both(0.4), s.tick(both(0.4), both(0), 0));
    for (0..1000) |_| _ = s.tick(both(0), both(0), 1);
    for (s.lanes) |l| try T.expect(l.latched);
    c.position = 12;
    s.begin(.{ .v = &v }, &c);
    for (s.lanes) |l| try T.expect(l.valid == 0 and l.length == 0);
    for (0..25000) |_| _ = s.tick(both(0.3), both(0), 0);
    v[0] = 0;
    c.position = s.expected.?;
    s.begin(.{ .v = &v }, &c);
    try T.expectEqual(both(-0.2), s.tick(both(-0.2), both(0), 1));
    v[0] = 2;
    c.position = s.expected.?;
    s.begin(.{ .v = &v }, &c);
    for (0..50000) |_| try T.expectEqual(both(0), s.tick(both(0), both(0), 1));
}
test "CL1 Memory noninteger beat lengths match with 37 and 128 frame host blocks" {
    const ref = try T.allocator.alloc(Pair, 65000);
    defer T.allocator.free(ref);
    for ([_]usize{ 37, 128 }, 0..) |block, run| {
        var s = try init(T.allocator, 44100);
        defer s.deinit(T.allocator);
        var v = values;
        v[4] = 3;
        v[8] = 40;
        v[10] = 2;
        var c = d.Clock{ .rate = 44100, .tempo = 137, .playing = true, .step = 137.0 / (60.0 * 44100.0) };
        var i: usize = 0;
        while (i < ref.len) {
            c.frames = @min(block, ref.len - i);
            c.position = @as(f64, @floatFromInt(i)) * c.step;
            s.begin(.{ .v = &v }, &c);
            for (i..i + c.frames) |j| {
                const y = s.tick(.{ if (j % 29 == 0) 0.4 else 0, -0.08 }, both(0), 0);
                if (run == 0) ref[j] = y else try T.expectEqual(ref[j], y);
            }
            i += c.frames;
        }
    }
}
