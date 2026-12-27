//! A queue from exactly one thread to exactly one other. Neither side waits.
const std = @import("std");
pub fn Ring(comptime T: type, comptime size: usize) type {
    comptime std.debug.assert(std.math.isPowerOfTwo(size));
    return struct {
        const Self = @This();
        items: [size]T = undefined,
        written: std.atomic.Value(usize) = .init(0),
        read: std.atomic.Value(usize) = .init(0),
        /// Failed pushes are counted even if this producer has no place to retry.
        rejected: std.atomic.Value(u32) = .init(0),
        /// False when the queue is full.
        pub fn push(r: *Self, item: T) bool {
            const w = r.written.load(.monotonic);
            if (w -% r.read.load(.acquire) == size) {
                _ = r.rejected.fetchAdd(1, .monotonic);
                return false;
            }
            r.items[w % size] = item;
            r.written.store(w +% 1, .release);
            return true;
        }
        /// How many more there is room for, as the side that pushes sees it.
        pub fn free(r: *const Self) usize {
            return size - (r.written.load(.monotonic) -% r.read.load(.acquire));
        }
        pub fn empty(r: *const Self) bool {
            return r.read.load(.monotonic) == r.written.load(.monotonic);
        }
        /// The one that `pop` would bring, for whoever wants to look at it first.
        pub fn first(r: *const Self) ?*const T {
            const i = r.read.load(.monotonic);
            return if (i == r.written.load(.acquire)) null else &r.items[i % size];
        }
        pub fn pop(r: *Self) ?T {
            const i = r.read.load(.monotonic);
            if (i == r.written.load(.acquire)) return null;
            const item = r.items[i % size];
            r.read.store(i +% 1, .release);
            return item;
        }
    };
}
/// The same for texts and other rows of bytes. Whoever reads has to know how long each
/// of them is.
pub fn Stream(comptime size: usize) type {
    comptime std.debug.assert(std.math.isPowerOfTwo(size));
    return struct {
        const Self = @This();
        bytes: [size]u8 = undefined,
        written: std.atomic.Value(usize) = .init(0),
        read: std.atomic.Value(usize) = .init(0),
        /// All of it, or nothing and false.
        pub fn push(r: *Self, all: []const u8) bool {
            const w = r.written.load(.monotonic);
            if (all.len > size - (w -% r.read.load(.acquire))) return false;
            const at = w % size;
            const first = @min(all.len, size - at);
            @memcpy(r.bytes[at..][0..first], all[0..first]);
            @memcpy(r.bytes[0 .. all.len - first], all[first..]);
            r.written.store(w +% all.len, .release);
            return true;
        }
        /// The next ones. The other side has said that so many are there.
        pub fn pop(r: *Self, out: []u8) void {
            const i = r.read.load(.monotonic);
            std.debug.assert(r.written.load(.acquire) -% i >= out.len);
            const at = i % size;
            const first = @min(out.len, size - at);
            @memcpy(out[0..first], r.bytes[at..][0..first]);
            @memcpy(out[first..], r.bytes[0 .. out.len - first]);
            r.read.store(i +% out.len, .release);
        }
        /// Passes over some.
        pub fn skip(r: *Self, n: usize) void {
            r.read.store(r.read.load(.monotonic) +% n, .release);
        }
    };
}
test "rows of bytes stay whole when they go around the end" {
    var r = Stream(8){};
    var out: [8]u8 = undefined;
    for (0..20) |i| {
        const x: u8 = @intCast(i);
        try std.testing.expect(r.push(&.{ x, x + 1, x + 2 }));
        try std.testing.expect(r.push(&.{ x + 3, x + 4 }));
        try std.testing.expect(!r.push(&.{ 1, 2, 3, 4 }));
        r.pop(out[0..3]);
        try std.testing.expectEqualSlices(u8, &.{ x, x + 1, x + 2 }, out[0..3]);
        r.pop(out[0..1]);
        try std.testing.expectEqual(x + 3, out[0]);
        r.skip(1);
    }
    try std.testing.expect(r.push(&.{ 1, 2, 3, 4, 5, 6, 7, 8 }) and !r.push(&.{9}) and r.push(&.{}));
}
test "a full queue refuses, and order survives going around" {
    var r = Ring(u32, 4){};
    for (0..3) |round| {
        for (0..4) |i| try std.testing.expect(r.push(@intCast(round * 10 + i)));
        try std.testing.expect(!r.push(99) and r.free() == 0);
        for (0..4) |i| {
            try std.testing.expectEqual(round * 10 + i, r.first().?.*);
            try std.testing.expectEqual(round * 10 + i, r.pop().?);
        }
        try std.testing.expect(r.first() == null and r.pop() == null);
    }
    try std.testing.expectEqual(3, r.rejected.load(.monotonic));
}
test "a queue preserves full capacity through counter rollover" {
    inline for (.{ 1, 8 }) |capacity| {
        var q = Ring(usize, capacity){};
        const start = std.math.maxInt(usize) - capacity / 2;
        q.written.store(start, .monotonic);
        q.read.store(start, .monotonic);
        for (0..capacity) |i| try std.testing.expect(q.push(i));
        for (0..capacity * 3) |i| {
            try std.testing.expect(!q.push(999));
            try std.testing.expectEqual(i, q.first().?.*);
            try std.testing.expectEqual(i, q.pop().?);
            try std.testing.expectEqual(1, q.free());
            try std.testing.expect(q.push(i + capacity));
        }
        for (0..capacity) |i| try std.testing.expectEqual(capacity * 3 + i, q.pop().?);
        try std.testing.expect(q.empty() and q.first() == null and q.pop() == null);
        try std.testing.expectEqual(capacity, q.free());
    }
}
test "a concurrent reader sees complete entries in order" {
    const Queue = Ring([2]usize, 64);
    const count = 65_537;
    const worker = struct {
        fn write(q: *Queue) void {
            for (0..count) |i| while (!q.push(.{ i, ~i })) std.atomic.spinLoopHint();
        }
    };
    var q = Queue{};
    const producer = try std.Thread.spawn(.{}, worker.write, .{&q});
    var valid = true;
    for (0..count) |i| {
        while (q.first() == null) std.atomic.spinLoopHint();
        const item = q.pop().?;
        if (item[0] != i or item[1] != ~i) valid = false;
    }
    producer.join();
    try std.testing.expect(valid and q.empty());
}
