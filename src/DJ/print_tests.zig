const std = @import("std");
const Print = @import("print.zig");
const sig = @import("../rack/signal.zig");
const alloc = std.testing.allocator;
const equal = std.testing.expectEqual;
const expectError = std.testing.expectError;

const Stream = struct {
    tick: f64 = 0,
    frame: usize = 0,

    fn send(s: *Stream, p: *Print, bpm: f64, count: usize) void {
        var left = count;
        while (left > 0) {
            var data: [61]sig.Pair = undefined;
            const n = @min(data.len, left);
            for (data[0..n], 0..) |*v, i| {
                const x: f32 = @floatFromInt(s.frame + i);
                v.* = .{ x, -x };
            }
            const step = bpm * 16 / p.rate;
            p.push(&.{ .rate = p.rate, .tempo = bpm, .playing = false, .jump = false, .position = 0, .increment = step, .frames = n, .performance = s.tick }, data[0..n]);
            s.tick += step * @as(f64, @floatFromInt(n));
            s.frame += n;
            left -= n;
        }
    }
};

fn check(frames: []const sig.Pair, first: usize, end: usize) !void {
    try equal(end - first, frames.len);
    for (frames, first..) |v, i| {
        const x: f32 = @floatFromInt(i);
        try equal(x, v[0]);
        try equal(-x, v[1]);
    }
}

test "DJ print ignores partial beats and keeps actual tempo changes" {
    const p = try Print.init(alloc, 8000);
    defer p.deinit();
    var stream = Stream{ .tick = 480 };
    // A half-beat lead-in, four beats at 120 and four at 80 BPM.
    stream.send(p, 120, 2000 + 16000);
    stream.send(p, 80, 24000 - 1);
    try expectError(error.IncompleteHistory, p.last(alloc));
    stream.send(p, 80, 1);
    const take = try p.last(alloc);
    defer alloc.free(take);
    try check(take, 2000, 42000);
    stream.send(p, 120, 3999);
    const same = try p.last(alloc);
    defer alloc.free(same);
    try check(same, 2000, 42000);
    stream.send(p, 120, 1);
    const next = try p.last(alloc);
    defer alloc.free(next);
    try check(next, 6000, 46000);
    stream.send(p, 120, 128000);
    try check(take, 2000, 42000);
}

test "DJ print rounds fractional beat edges once through a ring wrap" {
    const rate = 44100.0;
    const bpm = 127.5;
    const frames = rate * 60.0 / bpm;
    const p = try Print.init(alloc, rate);
    defer p.deinit();
    var stream = Stream{};
    stream.send(p, bpm, @intFromFloat(34.8 * frames));
    const take = try p.last(alloc);
    defer alloc.free(take);
    try check(take, @intFromFloat(@ceil(26 * frames)), @intFromFloat(@ceil(34 * frames)));
}

test "DJ print drops history across project changes and missing callbacks" {
    const p = try Print.init(alloc, 8000);
    defer p.deinit();
    var stream = Stream{};
    stream.send(p, 120, 32000);
    p.reset();
    try expectError(error.IncompleteHistory, p.last(alloc));
    stream.send(p, 120, 32000);
    stream.tick += 960;
    stream.send(p, 120, 31999);
    try expectError(error.IncompleteHistory, p.last(alloc));
    stream.send(p, 120, 1);
    const take = try p.last(alloc);
    defer alloc.free(take);
    try check(take, 64000, 96000);
}

test "DJ print rejects an overrun then recovers once eight beats fit" {
    const p = try Print.init(alloc, 8000);
    defer p.deinit();
    var stream = Stream{};
    stream.send(p, 30, 128000);
    try expectError(error.HistoryOverrun, p.last(alloc));
    stream.send(p, 120, 32000);
    const take = try p.last(alloc);
    defer alloc.free(take);
    try check(take, 128000, 160000);
    try expectError(error.UnsupportedRate, Print.init(alloc, std.math.nan(f64)));
}

test "DJ print concurrent snapshots never combine separate turns of the ring" {
    const Writer = struct {
        fn run(s: Stream, p: *Print, done: *std.atomic.Value(bool)) void {
            var stream = s;
            // The frame index must stay exactly representable in f32.
            while (!done.load(.acquire) and stream.frame < 8_000_000) stream.send(p, 240, 2048);
        }
    };
    const p = try Print.init(alloc, 4000);
    defer p.deinit();
    var stream = Stream{};
    stream.send(p, 240, 8000);
    var done = std.atomic.Value(bool).init(false);
    const thread = try std.Thread.spawn(.{}, Writer.run, .{ stream, p, &done });
    defer {
        done.store(true, .release);
        thread.join();
    }
    for (0..64) |_| {
        const take = p.last(alloc) catch |err| switch (err) {
            error.HistoryOverrun => continue,
            else => return err,
        };
        defer alloc.free(take);
        const start: usize = @intFromFloat(take[0][0]);
        try equal(0, start % 1000);
        try check(take, start, start + 8000);
    }
}
