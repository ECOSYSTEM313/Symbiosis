const std = @import("std");
/// SPSC triple-buffer ownership exchange. Worker writes only a claimed free
/// slot and publishes; audio reads only an acquired slot, releases it after
/// finishing, and can keep its old slot across callbacks. At most one ready
/// snapshot; publishing a newer snapshot supersedes an unclaimed old one.
/// No payload copies. Slots must outlive both threads. Only producer can call
/// begin/publish/cancel, only consumer acquire/release.
pub fn Exchange(comptime T: type) type {
    return struct {
        const Self = @This();
        const none: u8 = 255;
        const free: u8 = 0;
        const writing: u8 = 1;
        const ready: u8 = 2;
        const reading: u8 = 3;
        slots: [3]T = undefined,
        states: [3]std.atomic.Value(u8) = .{ std.atomic.Value(u8).init(free), std.atomic.Value(u8).init(free), std.atomic.Value(u8).init(free) },
        pending: std.atomic.Value(u8) = std.atomic.Value(u8).init(none),
        pub fn begin(self: *Self) ?u8 {
            for (&self.states, 0..) |*state, i| {
                if (state.cmpxchgStrong(free, writing, .acquire, .monotonic) == null) return @intCast(i);
            }
            return null;
        }
        pub fn write(self: *Self, i: u8) *T {
            return &self.slots[i];
        }
        pub fn cancel(self: *Self, i: u8) void {
            self.states[i].store(free, .release);
        }
        pub fn publish(self: *Self, i: u8) void {
            self.states[i].store(ready, .monotonic);
            const old = self.pending.swap(i, .acq_rel);
            if (old != none) self.states[old].store(free, .release);
        }
        pub fn acquire(self: *Self) ?u8 {
            const i = self.pending.swap(none, .acq_rel);
            if (i == none) return null;
            self.states[i].store(reading, .monotonic);
            return i;
        }
        pub fn read(self: *const Self, i: u8) *const T {
            return &self.slots[i];
        }
        pub fn release(self: *Self, i: u8) void {
            self.states[i].store(free, .release);
        }
    };
}
