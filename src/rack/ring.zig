//! A queue from exactly one thread to exactly one other. Neither side waits.
const std = @import("std");
pub fn Ring(comptime T: type, comptime size: usize) type {
    comptime std.debug.assert(std.math.isPowerOfTwo(size));
    return struct {
        const Self = @This();
        items: [size]T = undefined,
        written: std.atomic.Value(usize) = .init(0),
        read: std.atomic.Value(usize) = .init(0),
        /// False when the queue is full.
        pub fn push(r: *Self, item: T) bool {
            const w = r.written.load(.monotonic);
            if (w -% r.read.load(.acquire) == size) return false;
            r.items[w % size] = item;
            r.written.store(w +% 1, .release);
            return true;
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
test "a full queue refuses, and order survives going around" {
    var r = Ring(u32, 4){};
    for (0..3) |round| {
        for (0..4) |i| try std.testing.expect(r.push(@intCast(round * 10 + i)));
        try std.testing.expect(!r.push(99));
        for (0..4) |i| {
            try std.testing.expectEqual(round * 10 + i, r.first().?.*);
            try std.testing.expectEqual(round * 10 + i, r.pop().?);
        }
        try std.testing.expect(r.first() == null and r.pop() == null);
    }
}
