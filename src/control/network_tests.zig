//! Over the loopback of this computer, without a single broadcast.
const std = @import("std");
const wire = @import("wire.zig");
const lan = @import("lan.zig");
const Host = @import("host.zig");
const Device = @import("device.zig");
const Network = @import("network.zig");
const Seal = @import("seal.zig");
const c = std.c;
const t = std.testing;
const ms = std.time.ns_per_ms;
const home = [4]u8{ 127, 0, 0, 1 };
const code: Seal.Code = "PADTESTC0DE1".*;
/// Somebody else, whose address still never leaves this computer.
const stranger = [4]u8{ 127, 0, 0, 2 };

const Ear = struct {
    pulses: [256]lan.Pulse = undefined,
    at: [256]u64 = undefined,
    count: std.atomic.Value(usize) = .init(0),
    recalls: std.atomic.Value(u32) = .init(0),
    rings: std.atomic.Value(u32) = .init(0),
    fn hooks(e: *Ear) Network.Hooks {
        return .{ .context = e, .pulse = pulse, .recall = recall, .ring = ring };
    }
    fn of(p: ?*anyopaque) *Ear {
        return @ptrCast(@alignCast(p.?));
    }
    fn pulse(x: ?*anyopaque, p: *const lan.Pulse) void {
        const e = of(x);
        const i = e.count.load(.monotonic);
        if (i == e.pulses.len) return;
        e.pulses[i] = p.*;
        e.at[i] = Network.now();
        e.count.store(i + 1, .release);
    }
    fn recall(x: ?*anyopaque) void {
        _ = of(x).recalls.fetchAdd(1, .monotonic);
    }
    fn ring(x: ?*anyopaque) void {
        _ = of(x).rings.fetchAdd(1, .monotonic);
    }
};
fn nap(n: u32) void {
    const x = c.timespec{ .sec = 0, .nsec = @intCast(@as(u64, n) * ms) };
    _ = c.nanosleep(&x, null);
}
/// Waits for something that takes a moment. Nothing here should take long.
fn until(context: anytype, comptime yes: fn (@TypeOf(context)) bool) !void {
    for (0..1500) |_| {
        if (yes(context)) return;
        nap(2);
    }
    return error.TookTooLong;
}
fn start(e: *Ear, name: []const u8) !*Network {
    return Network.open(t.allocator, .{ .name = name, .port = 0, .broadcast = false, .hooks = e.hooks() });
}
fn seen(n: *Network) usize {
    var room: [Network.most_peers]Network.Peer = undefined;
    return n.list(&room).len;
}
/// They tell each other where they are.
fn meet(a: *Network, b: *Network) !void {
    a.also(.{ .ip = home, .port = try Network.portOf(b.beacon) });
    b.also(.{ .ip = home, .port = try Network.portOf(a.beacon) });
    try until([2]*Network{ a, b }, struct {
        fn f(x: [2]*Network) bool {
            return seen(x[0]) == 1 and seen(x[1]) == 1;
        }
    }.f);
}

test "a computer follows the song of another one over the network" {
    var ears: [2]Ear = .{ .{}, .{} };
    const a = try start(&ears[0], "Leader");
    defer a.close(t.allocator);
    const b = try start(&ears[1], "Follower");
    defer b.close(t.allocator);
    a.lead(code);
    try meet(a, b);
    var room: [Network.most_peers]Network.Peer = undefined;
    const peer = b.list(&room)[0];
    try t.expect(peer.leads and peer.id == a.id);
    try t.expectEqualStrings("Leader", peer.text());

    b.follow(.{ .id = a.id, .code = code });
    try until(b, struct {
        fn f(x: *Network) bool {
            return x.status().leader == .locked;
        }
    }.f);
    try t.expectEqual(1, a.status().followers);
    try t.expect(ears[0].recalls.load(.monotonic) >= 1);
    // The start and eight ticks, told ahead of time as the engine does.
    const from = Network.now() + 30 * ms;
    a.tell(.{ .time = from, .status = 0xf2, .place = 32 });
    a.tell(.{ .time = from, .status = 0xfa });
    for (0..8) |i| a.tell(.{ .time = from + i * 5 * ms });
    try until(&ears[1], struct {
        fn f(e: *Ear) bool {
            return e.count.load(.acquire) == 10;
        }
    }.f);
    nap(20);
    // Each once, in order, although every packet repeats those before it.
    const e = &ears[1];
    try t.expectEqual(10, e.count.load(.acquire));
    try t.expect(e.pulses[0].status == 0xf2 and e.pulses[0].place == 32 and e.pulses[1].status == 0xfa);
    for (e.pulses[2..10], e.at[2..10], 0..) |*p, at, i| {
        const want = from + i * 5 * ms;
        try t.expectEqual(0xf8, p.status);
        // Both clocks are the same one here, so this is the error of the whole way.
        try t.expect(@abs(@as(f64, @floatFromInt(p.time)) - @as(f64, @floatFromInt(want))) < 1.0 * @as(f64, ms));
        try t.expect(at >= p.time);
    }
    // It rolls, so it does not hear again where the song is. Who comes later does.
    a.tell(.{ .time = Network.now(), .status = 0xf2, .late = true, .place = 40 });
    a.tell(.{ .time = Network.now(), .status = 0xfb, .late = true });
    a.tell(.{ .time = Network.now(), .status = 0xfc });
    a.tell(.{ .time = Network.now(), .status = 0xfc });
    a.tell(.{ .time = Network.now(), .status = 0xfb, .late = true });
    try until(e, struct {
        fn f(x: *Ear) bool {
            return x.count.load(.acquire) == 12;
        }
    }.f);
    try t.expect(e.pulses[10].status == 0xfc and e.pulses[11].status == 0xfb);
    // Who has stopped leading is no leader any more.
    a.lead(null);
    a.tell(.{ .time = Network.now() });
    try t.expectEqual(0, a.status().followers);
    nap(20);
    try t.expectEqual(12, e.count.load(.acquire));
}

test "without the code of the leader its clock is not followed, and nobody follows us" {
    var ears: [2]Ear = .{ .{}, .{} };
    const a = try start(&ears[0], "Leader");
    defer a.close(t.allocator);
    const b = try start(&ears[1], "Follower");
    defer b.close(t.allocator);
    a.lead(code);
    try meet(a, b);
    b.follow(.{ .id = a.id, .code = "PADTESTC0DE2".* });
    try until(b, struct {
        fn f(x: *Network) bool {
            return x.status().leader == .wrong;
        }
    }.f);
    nap(100);
    try t.expectEqual(0, a.status().followers);
    a.tell(.{ .time = Network.now() });
    nap(30);
    try t.expectEqual(0, ears[1].count.load(.acquire));
    try t.expect(b.status().leader == .wrong);
    // The right one, typed anew.
    b.follow(.{ .id = a.id, .code = code });
    try until(b, struct {
        fn f(x: *Network) bool {
            return x.status().leader == .locked;
        }
    }.f);
    try t.expectEqual(1, a.status().followers);
}

test "pulses that are lost for good are noticed, and those that come twice are not played twice" {
    var e = Ear{};
    const n = try start(&e, "Alone");
    defer n.close(t.allocator);
    _ = c.pthread_mutex_lock(&n.mutex);
    defer _ = c.pthread_mutex_unlock(&n.mutex);
    const at = Network.now();
    n.handle(&.{ .announce = .{ .id = 7, .leads = true, .data = 1, .control = 0, .name = "Leader" } }, .{ .ip = home, .port = 1 }, at);
    n.leader = 7;
    for (0..4) |i| n.clock.add(100 + i, 100 + i, 100 + i, 100 + i);
    var bytes: [4 * lan.Pulse.size]u8 = undefined;
    for (0..4) |i| (lan.Pulse{ .time = at }).write(bytes[i * lan.Pulse.size ..][0..lan.Pulse.size]);
    const play = struct {
        fn f(x: *Network, first: u32, b: []const u8, now: u64) usize {
            x.handle(&.{ .pulses = .{ .id = 7, .first = first, .bytes = b } }, .{ .ip = home, .port = 1 }, now);
            defer x.due_count = 0;
            return x.due_count;
        }
    }.f;
    // Only the newest at first, and the count goes around.
    const near: u32 = std.math.maxInt(u32) - 5;
    try t.expectEqual(1, play(n, near, &bytes, at));
    try t.expectEqual(0, play(n, near, &bytes, at));
    try t.expectEqual(2, play(n, near + 2, &bytes, at));
    try t.expect(!n.lost);
    try t.expectEqual(4, play(n, near +% 6, &bytes, at));
    try t.expect(!n.lost);
    try t.expectEqual(4, play(n, near +% 11, &bytes, at));
    try t.expect(n.lost);
    // From somebody else, or from another day.
    n.handle(&.{ .pulses = .{ .id = 8, .first = near +% 15, .bytes = &bytes } }, .{ .ip = home, .port = 1 }, at);
    try t.expectEqual(0, n.due_count);
    try t.expectEqual(0, play(n, near +% 15, &bytes, at + 5 * std.time.ns_per_s));
}

test "a controller on the network is called, shows the song and gives orders, and its end is noticed" {
    var e = Ear{};
    const n = try start(&e, "DAW");
    defer n.close(t.allocator);
    // The controller, as a board would do it.
    const door = c.socket(c.AF.INET, c.SOCK.STREAM, 0);
    defer _ = c.close(door);
    var a = c.sockaddr.in{ .port = 0, .addr = @bitCast(home) };
    try t.expect(c.bind(door, @ptrCast(&a), @sizeOf(c.sockaddr.in)) == 0 and c.listen(door, 1) == 0);
    try t.expectError(error.NotThere, n.call(99, code));
    _ = c.pthread_mutex_lock(&n.mutex);
    n.handle(&.{ .announce = .{ .id = 99, .leads = false, .data = 5, .control = try Network.portOf(door), .name = "Box" } }, .{ .ip = home, .port = 5 }, Network.now());
    _ = c.pthread_mutex_unlock(&n.mutex);
    try n.call(99, code);
    const fd = c.accept(door, null, null);
    try t.expect(fd >= 0);
    var open = true;
    defer if (open) {
        _ = c.close(fd);
    };
    var seal = try shake(fd);
    try until(n, struct {
        fn f(x: *Network) bool {
            return x.ready(99);
        }
    }.f);
    try t.expect(n.take().?.what == .opened);

    var host = Host{};
    var device = Device{};
    device.begin(.{});
    var buf: [1 + Seal.most_body]u8 = undefined;
    var plain: [wire.most_frame]u8 = undefined;
    const hello = seal.put(device.next(&plain).?, buf[1..]);
    buf[0] = @intCast(hello.len);
    // In two pieces, as a network likes to do it.
    try t.expect(c.send(fd, &buf, 3, 0) == 3);
    nap(5);
    try t.expect(c.send(fd, buf[3..].ptr, hello.len - 2, 0) == hello.len - 2);
    try until(&e, struct {
        fn f(x: *Ear) bool {
            return x.rings.load(.monotonic) >= 2;
        }
    }.f);
    const got = n.take().?;
    var it = host.receive(got.frame(), 0);
    try t.expectEqual(null, it.next());
    var s = wire.State{ .song = .{ .track = 9 } };
    s.texts[0] = .from("Bass");
    var out: [wire.most_frame]u8 = undefined;
    while (host.next(&s, 0, &out)) |frame| {
        try until(n, struct {
            fn f(x: *Network) bool {
                return x.ready(99);
            }
        }.f);
        try t.expect(n.send(99, frame));
        var len: u8 = 0;
        try t.expect(c.recv(fd, &len, 1, 0) == 1);
        try t.expect(c.recv(fd, &buf, len, c.MSG.WAITALL) == len);
        var junk: [Seal.most_body]u8 = undefined;
        device.receive(seal.hear(buf[0..len], &junk).frame);
    }
    try t.expect(device.ready() and device.state.song.track == 9);
    try t.expectEqualStrings("Bass", device.state.texts[0].text());

    _ = c.close(fd);
    open = false;
    try until(&e, struct {
        fn f(x: *Ear) bool {
            return x.rings.load(.monotonic) >= 3;
        }
    }.f);
    try t.expect(n.take().?.what == .closed);
    try t.expect(!n.send(99, "x") and !n.ready(99));
}

/// The controller's part of getting to know each other. The network answers by itself.
fn shake(fd: c.fd_t) !Seal {
    var s = Seal.init(.controller, code, @splat(7));
    var out: [Seal.most_body]u8 = undefined;
    var in: [Seal.most_body]u8 = undefined;
    try hand(fd, s.greet(&out));
    var len: u8 = 0;
    try t.expect(c.recv(fd, &len, 1, c.MSG.WAITALL) == 1);
    try t.expect(c.recv(fd, &in, len, c.MSG.WAITALL) == len);
    try hand(fd, s.hear(in[0..len], &out).answer);
    return s;
}
fn hand(fd: c.fd_t, body: []const u8) !void {
    var buf: [1 + Seal.most_body]u8 = undefined;
    buf[0] = @intCast(body.len);
    @memcpy(buf[1..][0..body.len], body);
    try t.expect(c.send(fd, &buf, 1 + body.len, 0) == 1 + body.len);
}
/// What the thread of the network does with a packet from this address.
fn say(n: *Network, p: lan.Packet, from: [4]u8) void {
    _ = c.pthread_mutex_lock(&n.mutex);
    defer _ = c.pthread_mutex_unlock(&n.mutex);
    n.handle(&p, .{ .ip = from, .port = 5 }, Network.now());
}
test "a stranger who takes the number of a controller neither moves it nor ends its link" {
    var e = Ear{};
    const n = try start(&e, "DAW");
    defer n.close(t.allocator);
    const door = c.socket(c.AF.INET, c.SOCK.STREAM, 0);
    defer _ = c.close(door);
    var a = c.sockaddr.in{ .port = 0, .addr = @bitCast(home) };
    try t.expect(c.bind(door, @ptrCast(&a), @sizeOf(c.sockaddr.in)) == 0 and c.listen(door, 1) == 0);
    const port = try Network.portOf(door);
    say(n, .{ .announce = .{ .id = 99, .leads = false, .data = 5, .control = port, .name = "Box" } }, home);
    try n.call(99, code);
    const fd = c.accept(door, null, null);
    try t.expect(fd >= 0);
    defer _ = c.close(fd);
    _ = try shake(fd);
    const there = struct {
        fn f(x: *Network) bool {
            return x.ready(99);
        }
    }.f;
    try until(n, there);
    try t.expect(n.take().?.what == .opened);
    // It says that the box is at its own place now, then that the box has gone, and
    // then it comes as a crowd.
    say(n, .{ .announce = .{ .id = 99, .leads = false, .data = 6, .control = 1, .name = "Mine" } }, stranger);
    say(n, .{ .bye = 99 }, stranger);
    for (0..2 * Network.most_peers) |i| say(n, .{ .announce = .{ .id = 1000 + i, .leads = false, .data = 6, .control = 1, .name = "Crowd" } }, stranger);
    var room: [Network.most_peers]Network.Peer = undefined;
    const box = for (n.list(&room)) |*p| {
        if (p.id == 99) break p;
    } else return error.Gone;
    try t.expect(box.control == port and box.data.port == 5 and std.mem.eql(u8, &box.data.ip, &home));
    try t.expectEqualStrings("Box", box.text());
    try t.expectEqual(1 + Network.most_from_one, seen(n));
    // The thread looks around, and the link is as it was.
    n.lead(null);
    nap(30);
    try t.expect(n.take() == null and n.ready(99));
    // The box itself may say both.
    say(n, .{ .announce = .{ .id = 99, .leads = false, .data = 5, .control = port, .name = "Box 2" } }, home);
    for (n.list(&room)) |*p| if (p.id == 99) try t.expectEqualStrings("Box 2", p.text());
    say(n, .{ .bye = 99 }, home);
    n.lead(null);
    try until(n, struct {
        fn f(x: *Network) bool {
            return !x.ready(99);
        }
    }.f);
    try t.expect(n.take().?.what == .closed);
}

test "the clock and the pulses of a leader only count from where the leader is" {
    var e = Ear{};
    const n = try start(&e, "Alone");
    defer n.close(t.allocator);
    _ = c.pthread_mutex_lock(&n.mutex);
    defer _ = c.pthread_mutex_unlock(&n.mutex);
    const at = Network.now();
    n.handle(&.{ .announce = .{ .id = 7, .leads = true, .data = 1, .control = 0, .name = "Leader" } }, .{ .ip = home, .port = 1 }, at);
    n.leader = 7;
    // Anybody can write the number of the leader into an answer.
    for ([_][4]u8{ stranger, home }, [_]usize{ 0, 4 }) |from, want| {
        for (0..4) |i| n.handle(&.{ .pong = .{ .id = 7, .leads = true, .t0 = at + i, .t1 = at + i, .t2 = at + i } }, .{ .ip = from, .port = 1 }, at + i);
        try t.expectEqual(want, n.clock.count);
        try t.expectEqual(want != 0, n.heard != 0);
    }
    var bytes: [lan.Pulse.size]u8 = undefined;
    (lan.Pulse{ .time = at }).write(&bytes);
    for ([_][4]u8{ stranger, home }, [_]usize{ 0, 1 }) |from, want| {
        n.handle(&.{ .pulses = .{ .id = 7, .first = 0, .bytes = &bytes } }, .{ .ip = from, .port = 1 }, at);
        try t.expectEqual(want, n.due_count);
    }
    n.due_count = 0;
}

test "one address cannot take every place, in the list or among those who follow" {
    var e = Ear{};
    const n = try start(&e, "Leader");
    defer n.close(t.allocator);
    n.lead(code);
    _ = c.pthread_mutex_lock(&n.mutex);
    defer _ = c.pthread_mutex_unlock(&n.mutex);
    const at = Network.now();
    for (0..2 * Network.most_peers) |i| n.handle(&.{ .announce = .{ .id = 1000 + i, .leads = false, .data = 9, .control = 9, .name = "Crowd" } }, .{ .ip = stranger, .port = 9 }, at);
    try t.expectEqual(Network.most_from_one, n.peer_count);
    n.handle(&.{ .announce = .{ .id = 5, .leads = false, .data = 7, .control = 0, .name = "Friend" } }, .{ .ip = home, .port = 7 }, at);
    try t.expectEqual(Network.most_from_one + 1, n.peer_count);

    for (0..2 * Network.most_followers) |i| n.handle(&.{ .ping = .{ .id = 1000 + i, .follow = true, .lost = false, .t0 = at } }, .{ .ip = stranger, .port = 9 }, at);
    try t.expectEqual(Network.most_from_one, n.follower_count);
    n.handle(&.{ .ping = .{ .id = 5, .follow = true, .lost = false, .t0 = at } }, .{ .ip = home, .port = 7 }, at);
    try t.expectEqual(Network.most_from_one + 1, n.follower_count);
    // Its number from somewhere else is another follower, and takes no pulses away.
    const recalls = e.recalls.load(.monotonic);
    n.handle(&.{ .ping = .{ .id = 5, .follow = true, .lost = true, .t0 = at } }, .{ .ip = .{ 127, 0, 0, 3 }, .port = 8 }, at);
    try t.expectEqual(Network.most_from_one + 2, n.follower_count);
    const friend = n.followers[Network.most_from_one];
    try t.expect(friend.id == 5 and friend.to.port == 7 and std.mem.eql(u8, &friend.to.ip, &home));
    try t.expectEqual(recalls + 1, e.recalls.load(.monotonic));
    // The friend itself may come from another port, as after a new start.
    n.handle(&.{ .ping = .{ .id = 5, .follow = true, .lost = false, .t0 = at } }, .{ .ip = home, .port = 70 }, at);
    try t.expectEqual(Network.most_from_one + 2, n.follower_count);
    try t.expectEqual(70, n.followers[Network.most_from_one].to.port);
}
