//! The keys the player actually played, even with the transport stopped.
//! One audio writer per track. Only the editor pairs notes and builds curves.
//! Publish the performance clock and the song position before advancing head.
const std = @import("std");
const sig = @import("signal.zig");
const Curves = @import("curves.zig");
const Performance = @This();
const Atomic = std.atomic.Value;
pub const capacity = 8192;
pub const free = std.math.maxInt(u32);
const Kind = enum(u2) { down, up, wheel };
pub const Event = packed struct(u64) {
    tick: u32,
    lane: u2,
    kind: Kind,
    number: u9,
    data: u19,
    pub fn value(e: Event) i16 {
        return @bitCast(@as(u16, @truncate(e.data)));
    }
};
events: [capacity]Atomic(u64) = @splat(.init(0)),
positions: [capacity]Atomic(u32) = @splat(.init(free)),
head: Atomic(u64) = .init(0),
/// The editor can forget a passage without moving the write pointer.
floor: Atomic(u64) = .init(0),
last: u64 = 0,

pub fn forget(p: *Performance) void {
    p.floor.store(p.head.load(.acquire), .release);
}
fn push(p: *Performance, ctx: *const sig.Context, l: *const sig.Live, e: Event) void {
    if (l.trial or l.port == sig.cable) return;
    const dt = (@as(f64, @floatFromInt(l.frame)) - l.late) * ctx.increment;
    // A device can report a timestamp slightly earlier than its predecessor.
    p.last = @max(p.last, @as(u64, @intFromFloat(@round(@max(0, ctx.performance + dt)))));
    var item = e;
    item.tick = @truncate(p.last);
    const i = p.head.load(.monotonic);
    const position: u32 = if (ctx.playing) @intFromFloat(std.math.clamp(@round(ctx.place() + dt), 0, free - 1)) else free;
    p.positions[i % capacity].store(position, .release);
    p.events[i % capacity].store(@bitCast(item), .release);
    p.head.store(i + 1, .release);
}
pub fn note(p: *Performance, ctx: *const sig.Context, l: *const sig.Live, lane: u2) void {
    p.push(ctx, l, .{ .tick = 0, .lane = lane, .kind = if (l.on) .down else .up, .number = l.pitch, .data = l.velocity });
}
pub fn wheel(p: *Performance, ctx: *const sig.Context, l: *const sig.Live, w: Curves.Wheel, value: f32) void {
    if (!std.math.isFinite(value)) return;
    p.push(ctx, l, .{ .tick = 0, .lane = w.lane, .kind = .wheel, .number = w.code, .data = @as(u16, @bitCast(Curves.valueOf(value))) });
}
pub const Snapshot = struct {
    items: [capacity]Event = undefined,
    positions: [capacity]u32 = undefined,
    count: usize = 0,
    wrapped: bool = false,
    now: u32 = 0,
    pub fn read(t: *Snapshot, p: *const Performance, clock: u64) !void {
        // Leave a block of headroom when full so the reader rarely has to retry.
        for (0..3) |_| {
            const stop = p.head.load(.acquire);
            const first = p.floor.load(.acquire);
            if (stop <= first) return error.NoPerformance;
            const start = @max(first, stop -| (capacity - 128));
            for (t.items[0 .. stop - start], start..) |*item, i| {
                item.* = @bitCast(p.events[i % capacity].load(.acquire));
                t.positions[i - start] = p.positions[i % capacity].load(.acquire);
            }
            if (p.head.load(.acquire) >= start + capacity or p.floor.load(.acquire) != first) continue;
            t.count = stop - start;
            t.wrapped = start != first;
            t.now = @truncate(clock);
            return;
        }
        return error.MotionBusy;
    }
};
