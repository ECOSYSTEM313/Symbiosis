//! Hands copies of a document from the main thread to the audio thread.
//! Neither side waits. Each owns one slot and they trade the third.
const std = @import("std");
pub fn Exchange(comptime T: type) type {
    return struct {
        const Self = @This();
        const fresh = 4;
        slots: [3]T,
        back: u8 = 0,
        front: u8 = 2,
        middle: std.atomic.Value(u8) = .init(1),
        /// Main thread. The newest copy replaces one that was never read.
        pub fn publish(x: *Self, value: *const T) void {
            _ = x.replace(value);
        }
        /// Tells whether the copy before was never read. It is in the back now.
        pub fn replace(x: *Self, value: *const T) bool {
            x.slots[x.back] = value.*;
            const old = x.middle.swap(x.back | fresh, .acq_rel);
            x.back = old & 3;
            return old & fresh != 0;
        }
        /// Audio thread: whether a newer copy waits.
        pub fn waiting(x: *const Self) bool {
            return x.middle.load(.acquire) & fresh != 0;
        }
        /// Audio thread. Null when nothing has changed.
        pub fn take(x: *Self) ?*const T {
            if (!x.waiting()) return null;
            x.front = x.middle.swap(x.front, .acq_rel) & 3;
            return x.current();
        }
        /// Audio thread.
        pub fn current(x: *const Self) *const T {
            return &x.slots[x.front];
        }
    };
}
test "the reader keeps its copy until it asks for a newer one" {
    var x = Exchange(u32){ .slots = @splat(0) };
    try std.testing.expect(x.take() == null);
    for (1..6) |i| try std.testing.expectEqual(i > 1, x.replace(&@intCast(i)));
    try std.testing.expectEqual(5, x.take().?.*);
    for (6..9) |i| x.publish(&@intCast(i));
    try std.testing.expectEqual(5, x.current().*);
    try std.testing.expectEqual(8, x.take().?.*);
    try std.testing.expect(x.take() == null);
}
