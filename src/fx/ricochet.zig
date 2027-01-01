//! Ricochet. Each bounce spends a fraction of the previous one's time in
//! the air. The last one lands on the beat. Rising reverses both the gaps
//! and the levels, without playing the sound itself backwards.
const std = @import("std");
const d = @import("dsp.zig");
const Pair = d.Pair;
const both = d.both;
const Ricochet = @This();

const most = 12;
pub const info = d.Info{ .name = "Ricochet", .what = "Bouncing echo", .words = "glitch bouncing ball delay ping pong gravity accelerating swell", .mix = 40, .params = &.{
    d.choice("SYNC", d.sync_names[0..14], 9),
    d.curved("TIME MS", 20, 4000, 500),
    d.range("BOUNCES", 1, most, 7),
    d.range("REBOUND", 30, 100, 68),
    d.choice("ORDER", &.{ "Falling", "Rising" }, 0),
    d.knob("DECAY", 74),
    d.knob("WIDTH", 80),
} };

const Settings = struct {
    frames: usize,
    count: usize,
    rebound: f32,
    rising: bool,
    decay: f32,
    width: f32,
};

const Train = struct {
    count: usize,
    width: f32,
    at: [most]usize = undefined,
    gain: [most]f32 = undefined,

    fn make(p: Settings) Train {
        var t = Train{ .count = p.count, .width = p.width };
        var gaps: [most]f64 = undefined;
        var gap: f64 = 1;
        var level: f32 = 1;
        var total: f64 = 0;
        var power: f32 = 0;
        for (0..p.count) |i| {
            const j = if (p.rising) p.count - 1 - i else i;
            gaps[j] = gap;
            t.gain[j] = level;
            total += gap;
            power += level * level;
            gap *= p.rebound;
            level *= p.decay;
        }
        // Round the accumulated time, leaving at least one frame for each
        // remaining bounce even when the last few gaps are very short.
        const scale = @as(f64, @floatFromInt(p.frames)) / total;
        const share = 1 / @sqrt(power);
        var elapsed: f64 = 0;
        var last: usize = 0;
        for (0..p.count) |i| {
            elapsed += gaps[i];
            const at: usize = @intFromFloat(@round(elapsed * scale));
            last = std.math.clamp(at, last + 1, p.frames - (p.count - 1 - i));
            t.at[i] = last;
            t.gain[i] *= share;
        }
        return t;
    }

    fn play(t: *const Train, line: *const d.Line) Pair {
        var sides = [2]Pair{ both(0), both(0) };
        for (0..t.count) |i| sides[i % 2] += line.tap(t.at[i]) * both(t.gain[i]);
        // At zero width keep both channels intact. At full width even a
        // hard-panned input bounces from one speaker to the other.
        const stereo = sides[0] + sides[1];
        const across = Pair{ @reduce(.Add, sides[0]), @reduce(.Add, sides[1]) } * both(0.5);
        return stereo + (across - stereo) * both(t.width);
    }
};

line: d.Line,
last: ?Settings = null,
current: Train = undefined,
old: Train = undefined,
queued: ?Train = null,
fade: f32 = 1,
step: f32,

pub fn init(alloc: std.mem.Allocator, rate: f32) !Ricochet {
    // Up to one bar at 20 BPM.
    return .{ .line = try .init(alloc, rate * 12), .step = 1 / (0.008 * rate) };
}
pub fn deinit(s: *Ricochet, alloc: std.mem.Allocator) void {
    s.line.deinit(alloc);
}
pub fn begin(s: *Ricochet, p: d.Reader(info.params), c: *const d.Clock) void {
    const sync = p.pick("SYNC");
    const seconds = if (sync == 0) p.get("TIME MS") / 1000 else d.lengths[sync - 1] * 60 / @max(20, c.tempo);
    const count = std.math.clamp(p.pick("BOUNCES"), 1, most);
    const settings = Settings{
        .frames = @max(count, @as(usize, @intFromFloat(@round(seconds * c.rate)))),
        .count = count,
        .rebound = p.part("REBOUND"),
        .rising = p.on("ORDER"),
        .decay = p.part("DECAY"),
        .width = p.part("WIDTH"),
    };
    if (s.last) |last| {
        if (std.meta.eql(settings, last)) return;
        s.queued = Train.make(settings);
    } else s.current = Train.make(settings);
    s.last = settings;
}
pub fn tick(s: *Ricochet, x: Pair, _: Pair, _: f32) Pair {
    // Only the input goes into the line. Let one crossfade finish before
    // taking the latest edit, even when that happens halfway down a block.
    s.line.push(x);
    if (s.fade >= 1) {
        const next = s.queued orelse return s.current.play(&s.line);
        s.old = s.current;
        s.current = next;
        s.queued = null;
        s.fade = 0;
    }
    s.fade = @min(1, s.fade + s.step);
    return s.old.play(&s.line) * both(1 - s.fade) + s.current.play(&s.line) * both(s.fade);
}

test "Ricochet lands on the beat and reverses the gaps and levels together" {
    const unit = 1 / @sqrt(@as(f32, 21));
    // At 120 BPM a quarter note contains seven of these units of time.
    for ([_]usize{ 44100, 88200 }) |rate| for (0..2) |order| {
        const clock = d.Clock{ .rate = @floatFromInt(rate) };
        var s = try init(std.testing.allocator, clock.rate);
        defer s.deinit(std.testing.allocator);
        const p = d.Reader(info.params){ .v = &.{ 9, 20, 3, 50, @floatFromInt(order), 50, 100 } };
        const first = if (order == 0) rate / 14 * 4 else rate / 14;
        const second = if (order == 0) rate / 14 * 6 else rate / 14 * 3;
        for (0..rate) |i| {
            if (i % 127 == 0) s.begin(p, &clock);
            const y = s.tick(if (i == 0) both(1) else both(0), both(0), 0);
            var want = both(0);
            if (i == first) want[0] = if (order == 0) 4 * unit else unit;
            if (i == second) want[1] = 2 * unit;
            if (i == rate / 2) want[0] = if (order == 0) unit else 4 * unit;
            try std.testing.expect(d.loudest(y - want) < 0.00001);
        }
    };
}

test "Ricochet keeps all twelve hits distinct in a short burst and preserves stereo at zero width" {
    const clock = d.Clock{ .rate = 48000 };
    var s = try init(std.testing.allocator, clock.rate);
    defer s.deinit(std.testing.allocator);
    s.begin(.{ .v = &.{ 0, 20, 12, 30, 0, 100, 0 } }, &clock);
    var hits: usize = 0;
    for (0..1920) |i| {
        const y = s.tick(if (i == 0) Pair{ 1, -1 } else both(0), both(0), 0);
        if (i == 960) try std.testing.expect(y[0] > 0);
        if (d.loudest(y) == 0) continue;
        try std.testing.expect(i > 0 and i <= 960 and y[1] == -y[0]);
        hits += 1;
    }
    try std.testing.expectEqual(12, hits);
}

test "Ricochet finishes a crossfade and applies the newest edit without waiting for another block" {
    const clock = d.Clock{ .rate = 48000 };
    var s = try init(std.testing.allocator, clock.rate);
    defer s.deinit(std.testing.allocator);
    s.begin(.{ .v = &.{ 0, 20, 1, 68, 0, 74, 0 } }, &clock);
    for (0..1000) |_| _ = s.tick(both(1), both(0), 0);
    var before = both(1);
    for (0..800) |i| {
        if (i == 0) s.begin(.{ .v = &.{ 0, 20, 1, 68, 0, 74, 100 } }, &clock);
        if (i == 64) s.begin(.{ .v = &.{ 0, 20, 1, 68, 0, 74, 50 } }, &clock);
        if (i == 96) s.begin(.{ .v = &.{ 0, 20, 1, 68, 0, 74, 0 } }, &clock);
        const y = s.tick(both(1), both(0), 0);
        try std.testing.expect(d.loudest(y - before) < 0.003);
        if (i == 383) try std.testing.expect(y[1] < 0.003);
        before = y;
    }
    try std.testing.expectEqual(both(1), before);
}
