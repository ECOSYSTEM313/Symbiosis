//! S4.1. A shared path is read on the audio clock, independently of redraws.
const std = @import("std");
pub const Point = [3]f32;
pub const Mode = enum { loop, bounce, once };
pub const Path = struct {
    pub const capacity = 256;
    points: [capacity]Point = undefined,
    distance: [capacity]f64 = undefined,
    count: usize = 0,
    closing: f64 = 0,

    fn length(a: Point, b: Point) f64 {
        var q: f64 = 0;
        for (a, b) |x, y| q += @as(f64, x - y) * (x - y);
        return @sqrt(q);
    }
    pub fn append(p: *Path, raw: Point) !void {
        var x = raw;
        var sum: f64 = 0;
        for (x) |v| {
            if (!std.math.isFinite(v) or v < 0) return error.Coordinates;
            sum += v;
        }
        if (sum < 1e-8) return error.Coordinates;
        for (&x) |*v| v.* = @floatCast(v.* / sum);
        const n = p.count;
        const d = if (n == 0) 0 else length(p.points[n - 1], x);
        if (n > 0 and d < 1e-6) return;
        if (n == capacity) return error.PathFull;
        p.points[n] = x;
        p.distance[n] = if (n == 0) 0 else p.distance[n - 1] + d;
        p.closing = length(p.points[0], x);
        p.count += 1;
    }
    /// Position in cycles. Loop traverses the closing edge, bounce returns
    /// over the original segments. Reverse a one-shot to start at its end.
    pub fn at(p: *const Path, cycles: f64, mode: Mode, reverse: bool) Point {
        if (p.count == 0) return .{ 1, 0, 0 };
        if (p.count == 1 or !std.math.isFinite(cycles)) return p.points[0];
        const u = cycles - @floor(cycles);
        const f = switch (mode) {
            .loop => u,
            .bounce => 1 - @abs(2 * u - 1),
            .once => std.math.clamp(cycles, 0, 1),
        };
        const last = p.count - 1;
        const end = p.distance[last];
        const d = (if (reverse) 1 - f else f) * (end + if (mode == .loop) p.closing else 0);
        if (d <= 0) return p.points[0];
        if (d == end) return p.points[last];
        var lo: usize = 0;
        var hi: usize = last;
        if (d > end) {
            lo = last;
            hi = 0;
        } else {
            while (hi - lo > 1) {
                const mid = (hi + lo) / 2;
                if (p.distance[mid] < d) lo = mid else hi = mid;
            }
        }
        const span = if (hi == 0) p.closing else p.distance[hi] - p.distance[lo];
        const t: f32 = @floatCast(std.math.clamp((d - p.distance[lo]) / span, 0, 1));
        var out: Point = undefined;
        for (&out, p.points[lo], p.points[hi]) |*v, a, b| v.* = a + (b - a) * t;
        return out;
    }
};

pub const Transport = struct {
    mode: Mode = .loop,
    reverse: bool = false,
    cycles: f64 = 0,
    beats: f64 = 4,
    bpm: f64 = 120,
    remaining: usize = 0,
    anchor: f64 = 0,
    elapsed: u64 = 0,
    rate: u32 = 0,
    fn rebase(t: *Transport) void {
        t.anchor = t.cycles;
        t.elapsed = 0;
    }
    pub fn setReverse(t: *Transport, reverse: bool) void {
        if (reverse == t.reverse) return;
        const u = t.cycles - @floor(t.cycles);
        t.cycles = switch (t.mode) {
            .loop => 1 - u,
            .bounce => u + 0.5,
            .once => 1 - std.math.clamp(t.cycles, 0, 1),
        };
        t.reverse = reverse;
        t.rebase();
    }

    pub fn tempo(t: *Transport, bpm: f64, beats: f64) !void {
        if (!(bpm >= 1 and bpm <= 999 and beats >= 0.0625 and beats <= 1024)) return error.Tempo;
        if (t.bpm != bpm or t.beats != beats) t.rebase();
        t.bpm = bpm;
        t.beats = beats;
    }
    pub fn seek(t: *Transport, quarter_notes: f64) void {
        t.cycles = if (std.math.isFinite(quarter_notes)) quarter_notes / t.beats else 0;
        t.rebase();
        t.remaining = 0;
    }
    /// Advance the shared clock once per rendered slice, not once per voice.
    /// Returns true at a control boundary. Preserve remaining across blocks.
    pub fn tick(t: *Transport, n: usize, rate: u32) bool {
        std.debug.assert(rate != 0 and n > 0 and n <= t.available());
        const update = t.remaining == 0;
        t.remaining = t.available() - n;
        if (rate != t.rate) {
            t.rebase();
            t.rate = rate;
        }
        t.elapsed += n;
        t.cycles = t.anchor + @as(f64, @floatFromInt(t.elapsed)) * t.bpm / (60 * t.beats * @as(f64, @floatFromInt(rate)));
        return update;
    }
    pub fn available(t: Transport) usize {
        return if (t.remaining == 0) 64 else t.remaining;
    }
};

test "arc length, closed loop, ping pong, reverse, and endpoints" {
    const t = std.testing;
    var p = Path{};
    try t.expectError(error.Coordinates, p.append(.{ 0, 0, 0 }));
    try p.append(.{ 1, 0, 0 });
    try p.append(.{ 1, 0, 0 });
    try p.append(.{ 0.75, 0.25, 0 });
    try p.append(.{ 0, 1, 0 });
    try t.expectEqual(3, p.count);
    try t.expectApproxEqAbs(@as(f32, 0.5), p.at(0.5, .once, false)[0], 1e-6);
    try t.expectEqual(p.points[2], p.at(0.5, .bounce, false));
    try t.expectEqual(p.points[0], p.at(1, .loop, false));
    try t.expectEqual(p.points[0], p.at(2, .once, true));
    try t.expectApproxEqAbs(@as(f32, 0.5), p.at(0.75, .loop, true)[1], 1e-6);
    try t.expectEqual(p.at(0.2, .bounce, false), p.at(0.8, .bounce, false));
}
test "transport preserves grid under odd blocks, tempo changes and seeks" {
    const t = std.testing;
    var tr = Transport{};
    var samples: usize = 0;
    while (samples < 48000) {
        const n = @min(37, 48000 - samples, tr.available());
        try t.expectEqual(samples % 64 == 0, tr.tick(n, 48000));
        samples += n;
    }
    try t.expectApproxEqAbs(@as(f64, 0.5), tr.cycles, 1e-12);
    try tr.tempo(60, 4);
    for (0..750) |_| _ = tr.tick(64, 48000);
    try t.expectApproxEqAbs(@as(f64, 0.75), tr.cycles, 1e-12);
    tr.seek(9);
    try t.expectEqual(@as(f64, 2.25), tr.cycles);
    try t.expectError(error.Tempo, tr.tempo(0, 0));
}

test "cycle position is block independent and reversal preserves the cursor" {
    const t = std.testing;
    var p = Path{};
    try p.append(.{ 1, 0, 0 });
    try p.append(.{ 0, 1, 0 });
    for ([_]Mode{ .loop, .bounce, .once }) |mode| {
        var whole = Transport{ .mode = mode };
        try whole.tempo(123.4, 4);
        var split = whole;
        for (0..801) |_| {
            _ = whole.tick(64, 44100);
            _ = split.tick(7, 44100);
            _ = split.tick(57, 44100);
            try t.expectEqual(whole.cycles, split.cycles);
        }
        const before = p.at(split.cycles, mode, false);
        split.setReverse(true);
        try t.expectEqual(before, p.at(split.cycles, mode, true));
    }
}
