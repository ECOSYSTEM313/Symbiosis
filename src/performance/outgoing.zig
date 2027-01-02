//! MIDI messages on their way out of the Linux player. The engine queues them in the
//! order of its calls, each with the time at which it is to go. Those times are not
//! in one order: an instrument outside can be told earlier or later than the rest
//! (DELAY MS on Hardware Synth). Waiting for the first one in the queue would hold back
//! all that follow it, and so take that shift away again. Everything is taken over at
//! once instead, and each message goes when its own time has come.
const std = @import("std");
const Engine = @import("../rack/engine.zig");
const Outgoing = @This();

pub const room = 512;
const Item = struct { time: u64, message: [3]u8 };

items: [room]Item = undefined,
count: usize = 0,
/// Nothing overtakes anything else on its channel: this is the latest time so far of
/// what a track sends to the port by itself, and `last` that of what all ports get.
latest: [16]u64 = @splat(0),
last: u64 = 0,

pub fn clear(o: *Outgoing) void {
    o.count = 0;
    o.latest = @splat(0);
    o.last = 0;
}

/// Takes over what the engine has, as far as there is room. Only what is for the
/// first port is kept. `shared` says whether that port also plays what all ports
/// get: it does not while a track has the port for itself. A message without a time
/// goes now.
pub fn take(o: *Outgoing, e: *Engine, shared: bool, now: u64) void {
    while (o.count < room) {
        const s = e.outbox.pop() orelse return;
        const time = if (s.time == 0) now else s.time;
        const at = if (s.to == 0) own: {
            const slot = &o.latest[s.message[0] & 15];
            slot.* = @max(slot.*, time);
            break :own slot.*;
        } else if (s.to == Engine.everybody and shared) all: {
            // A clock and the other messages of the system go at their own time.
            if (s.message[0] >= 0xf0) break :all time;
            o.last = @max(o.last, time);
            break :all o.last;
        } else continue;
        o.items[o.count] = .{ .time = at, .message = s.message };
        o.count += 1;
    }
}

/// Sends what is due, at most so many, in the order in which it came. When `send`
/// fails, its message and all later ones stay for the next turn, and the error is
/// passed on.
pub fn pass(o: *Outgoing, now: u64, most: usize, context: anytype, comptime send: fn (@TypeOf(context), [3]u8) anyerror!void) anyerror!void {
    var kept: usize = 0;
    var left = most;
    var failed: ?anyerror = null;
    for (o.items[0..o.count]) |item| {
        if (failed == null and left > 0 and item.time <= now) {
            if (send(context, item.message)) |_| {
                left -= 1;
                continue;
            } else |err| failed = err;
        }
        o.items[kept] = item;
        kept += 1;
    }
    o.count = kept;
    if (failed) |err| return err;
}

const testing = std.testing;
const equal = testing.expectEqual;
const Heard = struct {
    all: [room + 8][3]u8 = undefined,
    count: usize = 0,
    /// Fails at the message with this number, once.
    fail: ?usize = null,
    with: anyerror = error.WouldBlock,

    fn send(h: *Heard, m: [3]u8) anyerror!void {
        if (h.fail == h.count) {
            h.fail = null;
            return h.with;
        }
        h.all[h.count] = m;
        h.count += 1;
    }
    fn expect(h: *Heard, want: []const [3]u8) !void {
        defer h.count = 0;
        try testing.expectEqualSlices([3]u8, want, h.all[0..h.count]);
    }
};
fn put(e: *Engine, time: u64, to: u8, message: [3]u8) !void {
    try testing.expect(e.outbox.push(.{ .time = time, .message = message, .to = to }));
}

test "a message that is told later holds nothing back, and one that is told earlier does not wait" {
    var e = Engine{ .alloc = testing.allocator, .rate = 48000 };
    defer e.deinit();
    var o = Outgoing{};
    var h = Heard{};
    const all = Engine.everybody;
    // In the order of the calls. The track's own notes are told 200 later than the rest.
    try put(&e, 300, 0, .{ 0x90, 60, 100 });
    try put(&e, 100, all, .{ 0x91, 40, 90 });
    try put(&e, 350, 0, .{ 0x80, 60, 0 });
    try put(&e, 120, all, .{ 0xf8, 0, 0 });
    // Another port: nothing for this one.
    try put(&e, 50, 3, .{ 0x93, 1, 1 });
    // And one that is told earlier, behind the others in the queue.
    try put(&e, 90, 0, .{ 0x92, 72, 80 });
    o.take(&e, true, 10);
    try testing.expect(e.outbox.empty());
    try equal(5, o.count);
    try o.pass(89, 256, &h, Heard.send);
    try h.expect(&.{});
    try o.pass(100, 256, &h, Heard.send);
    try h.expect(&.{ .{ 0x91, 40, 90 }, .{ 0x92, 72, 80 } });
    try o.pass(299, 256, &h, Heard.send);
    try h.expect(&.{.{ 0xf8, 0, 0 }});
    try o.pass(300, 256, &h, Heard.send);
    try h.expect(&.{.{ 0x90, 60, 100 }});
    try o.pass(1000, 256, &h, Heard.send);
    try h.expect(&.{.{ 0x80, 60, 0 }});
    try equal(0, o.count);
}

test "nothing overtakes anything else on its channel, and a port that a track has for itself plays only that" {
    var e = Engine{ .alloc = testing.allocator, .rate = 48000 };
    defer e.deinit();
    var o = Outgoing{};
    var h = Heard{};
    const all = Engine.everybody;
    // The release comes with an earlier time than its note, as from a second track.
    try put(&e, 500, 0, .{ 0x90, 60, 100 });
    try put(&e, 400, 0, .{ 0x80, 60, 0 });
    // Another channel is free to go.
    try put(&e, 400, 0, .{ 0x91, 62, 100 });
    // The same for what all ports get, but a clock goes at its own time.
    try put(&e, 700, all, .{ 0x94, 50, 100 });
    try put(&e, 600, all, .{ 0x84, 50, 0 });
    try put(&e, 600, all, .{ 0xf8, 0, 0 });
    // Without a time: now.
    try put(&e, 0, 0, .{ 0xb5, 7, 99 });
    o.take(&e, true, 450);
    try o.pass(450, 256, &h, Heard.send);
    try h.expect(&.{ .{ 0x91, 62, 100 }, .{ 0xb5, 7, 99 } });
    try o.pass(600, 256, &h, Heard.send);
    try h.expect(&.{ .{ 0x90, 60, 100 }, .{ 0x80, 60, 0 }, .{ 0xf8, 0, 0 } });
    try o.pass(700, 256, &h, Heard.send);
    try h.expect(&.{ .{ 0x94, 50, 100 }, .{ 0x84, 50, 0 } });
    // The track has the port for itself.
    try put(&e, 800, all, .{ 0x94, 50, 100 });
    try put(&e, 800, 0, .{ 0x90, 61, 100 });
    o.take(&e, false, 800);
    try o.pass(800, 256, &h, Heard.send);
    try h.expect(&.{.{ 0x90, 61, 100 }});
    try equal(0, o.count);
    o.clear();
    try equal(0, o.latest[0]);
}

test "a message that cannot go stays first, a full list leaves the rest with the engine, and a turn has an end" {
    var e = Engine{ .alloc = testing.allocator, .rate = 48000 };
    defer e.deinit();
    var o = Outgoing{};
    var h = Heard{ .fail = 1 };
    for (0..4) |i| try put(&e, 10, 0, .{ 0x90, @intCast(i), 100 });
    // One for later, on a channel of its own: on that of the others it would hold
    // back all that come after it.
    try put(&e, 900, 0, .{ 0x91, 99, 100 });
    o.take(&e, true, 10);
    try testing.expectError(error.WouldBlock, o.pass(10, 256, &h, Heard.send));
    try h.expect(&.{.{ 0x90, 0, 100 }});
    try equal(4, o.count);
    h.with = error.MidiDeviceLost;
    h.fail = 0;
    try testing.expectError(error.MidiDeviceLost, o.pass(10, 256, &h, Heard.send));
    try equal(4, o.count);
    // No more than so many in one turn, and still in order.
    try o.pass(10, 2, &h, Heard.send);
    try h.expect(&.{ .{ 0x90, 1, 100 }, .{ 0x90, 2, 100 } });
    try o.pass(10, 2, &h, Heard.send);
    try h.expect(&.{.{ 0x90, 3, 100 }});
    try equal(1, o.count);
    for (0..room + 5) |i| try put(&e, 20, 0, .{ 0xb0, @intCast(i & 127), @intCast(i >> 7) });
    o.take(&e, true, 20);
    try equal(room, o.count);
    try testing.expect(!e.outbox.empty());
    try o.pass(20, room, &h, Heard.send);
    try equal(room - 1, h.count);
    try equal([3]u8{ 0xb0, 0, 0 }, h.all[0]);
    h.count = 0;
    o.take(&e, true, 20);
    try testing.expect(e.outbox.empty());
    try o.pass(20, room, &h, Heard.send);
    try equal(6, h.count);
    try equal([3]u8{ 0xb0, @intCast((room + 4) & 127), @intCast((room + 4) >> 7) }, h.all[5]);
    // The one for later is still there.
    try equal(1, o.count);
}
