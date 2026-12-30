//! The latest sound at one place in the mixer, for a window that looks at it. The audio
//! thread writes it down only while somebody watches, and the window reads it whenever it
//! likes. Nobody waits: what was written over while it was read counts as not read.
const std = @import("std");
const Pair = @import("signal.zig").Pair;
const Tap = @This();

/// Frames. The window may come late by what this has more than it wants to see at once.
pub const size = 1 << 14;
/// As many as may be written while somebody reads.
const margin = 2048;

on: std.atomic.Value(bool) = .init(false),
/// So many frames went by here while somebody watched. It begins anew after 2^32.
count: std.atomic.Value(u32) = .init(0),
ring: [size][2]f32 = undefined,
/// Of whoever watches: the count when it began, until the ring has gone around once.
start: ?u32 = 0,

/// Audio thread.
pub fn put(t: *Tap, x: []const Pair) void {
    if (!t.on.load(.monotonic)) return;
    var n = t.count.load(.monotonic);
    for (x) |y| {
        for (&t.ring[n % size], [2]f32{ y[0], y[1] }) |*to, v| @atomicStore(f32, to, v, .monotonic);
        n +%= 1;
    }
    t.count.store(n, .release);
}
/// Whoever watches. What was there before somebody did is of no use.
pub fn watch(t: *Tap, on: bool) void {
    if (on == t.on.load(.monotonic)) return;
    if (on) t.start = t.count.load(.acquire);
    t.on.store(on, .release);
}
/// The frames before `end`, which is a count. False if some of them are gone already.
pub fn last(t: *Tap, end: u32, out: []Pair) bool {
    std.debug.assert(out.len <= size - margin);
    const begin = end -% @as(u32, @intCast(out.len));
    if (t.start) |s| if (t.count.load(.acquire) -% s >= size) {
        t.start = null;
    };
    for (out, 0..) |*y, i| {
        const n = begin +% @as(u32, @intCast(i));
        // Below zero, it was before the start.
        const early = if (t.start) |s| @as(i32, @bitCast(n -% s)) < 0 else false;
        const l = @atomicLoad(f32, &t.ring[n % size][0], .monotonic);
        const r = @atomicLoad(f32, &t.ring[n % size][1], .monotonic);
        y.* = if (early or !std.math.isFinite(l + r)) @splat(0) else .{ l, r };
    }
    const now = t.count.load(.acquire);
    // The block that is written just now has not been counted yet.
    return now -% begin <= size - margin and @as(i32, @bitCast(now -% end)) >= 0;
}

test "a tap keeps what went by last, and says so if that is gone" {
    const t = try std.testing.allocator.create(Tap);
    defer std.testing.allocator.destroy(t);
    // It also goes on where the count begins anew.
    t.* = .{ .count = .init(0xffff_f000) };
    var block: [100]Pair = @splat(.{ 9, 9 });
    t.put(&block);
    try std.testing.expectEqual(0xffff_f000, t.count.raw);
    t.watch(true);
    var n: f32 = 0;
    var out: [300]Pair = undefined;
    for (0..400) |round| {
        for (&block) |*y| {
            n += 1;
            y.* = .{ n, -n };
        }
        t.put(&block);
        const end = t.count.load(.acquire);
        try std.testing.expect(t.last(end, &out));
        for (out, 0..) |y, i| {
            const want = @max(0, n - 299 + @as(f32, @floatFromInt(i)));
            try std.testing.expect(y[0] == want and y[1] == -want);
        }
        if (round == 200) try std.testing.expect(!t.last(end -% size, &out) and !t.last(end +% 1, &out));
    }
    block[3] = .{ std.math.nan(f32), 1 };
    t.put(&block);
    try std.testing.expect(t.last(t.count.raw, out[0..100]));
    try std.testing.expectEqual(Pair{ 0, 0 }, out[3]);
    t.watch(false);
    t.put(&block);
    try std.testing.expectEqual(@as(u32, 0xffff_f000) +% 40100, t.count.raw);
}
