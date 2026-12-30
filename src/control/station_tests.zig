//! A tablet that is called by a computer: directly, through stand-ins for the services
//! that lead through a USB cable, and by Bonjour. All of it stays on this computer.
const std = @import("std");
const builtin = @import("builtin");
const wire = @import("wire.zig");
const lan = @import("lan.zig");
const Host = @import("host.zig");
const Device = @import("device.zig");
const Network = @import("network.zig");
const Station = @import("station.zig");
const Finder = @import("finder.zig");
const Bonjour = @import("bonjour.zig");
const Seal = @import("seal.zig");
const c = std.c;
const t = std.testing;
const home = [4]u8{ 127, 0, 0, 1 };
const code: Seal.Code = "PADTESTC0DE1".*;

fn nap() void {
    _ = c.nanosleep(&.{ .sec = 0, .nsec = 2 * std.time.ns_per_ms }, null);
}
fn tablet(port: u16) !Station {
    return Station.open(.{ .name = "Käfer Pad", .code = code, .id = 0xcafe, .port = port, .broadcast = false, .bonjour = false });
}
/// Both sides in turn, as two programs would do it.
const Pair = struct {
    s: *Station,
    n: *Network,
    host: Host = .{ .name = .from("Studio Mac") },
    state: wire.State = .{ .song = .{ .playing = true, .track = 2, .channel = 7, .master = 1 }, .levels = .{ .main = 9 } },
    got: ?wire.Command = null,
    closed: bool = false,

    fn turn(p: *Pair, id: u64) !void {
        p.s.poll(Network.now());
        while (p.n.take()) |x| switch (x.what) {
            .opened => p.closed = false,
            .closed, .refused => p.closed = true,
            .frame => {
                var it = p.host.receive(x.frame(), Network.now());
                while (it.next()) |k| p.got = k;
            },
        };
        var buf: [wire.most_frame]u8 = undefined;
        while (p.n.ready(id)) {
            const frame = p.host.next(&p.state, Network.now(), &buf) orelse break;
            try t.expect(p.n.send(id, frame));
        }
    }
    /// Until the tablet shows the song, and then one order back.
    fn play(p: *Pair, id: u64) !void {
        for (0..2000) |_| {
            try p.turn(id);
            if (p.s.device(0)) |d| if (d.state.levels.main == 9 and d.host.len > 0) break;
            nap();
        } else return error.TookTooLong;
        const d = p.s.device(0).?;
        try t.expectEqualStrings("Studio Mac", d.host.text());
        try t.expectEqualStrings("Käfer Pad", p.host.device.text());
        try t.expect(d.state.song.playing);
        try t.expect(d.level(1, 777) and d.state.levels.main == 777);
        p.s.flush();
        for (0..1000) |_| {
            try p.turn(id);
            if (p.got) |k| return t.expectEqualDeep(wire.Command{ .level = .{ .id = 1, .value = 777 } }, k);
            nap();
        }
        return error.TookTooLong;
    }
};
fn network() !*Network {
    return Network.open(t.allocator, .{ .port = 0, .broadcast = false });
}

test "a station takes the call of a computer, tells its name, and hears when it hangs up" {
    var s = try tablet(0);
    defer s.close();
    const n = try network();
    defer n.close(t.allocator);
    n.sight(.{ .id = 5, .data = .{ .ip = home, .port = 0 }, .control = s.port });
    try n.call(5, code);
    var p = Pair{ .s = &s, .n = n };
    try p.play(5);
    n.hangUp(5);
    for (0..1000) |_| {
        s.poll(Network.now());
        if (s.links[0] == null) break;
        nap();
    } else return error.TookTooLong;
    try t.expect(s.device(0) == null);
    // Whoever speaks another language is put out.
    const fd = c.socket(c.AF.INET, c.SOCK.STREAM, 0);
    defer _ = c.close(fd);
    const a = c.sockaddr.in{ .port = std.mem.nativeToBig(u16, s.port), .addr = @bitCast(home) };
    try t.expectEqual(0, c.connect(fd, @ptrCast(&a), @sizeOf(c.sockaddr.in)));
    for (0..1000) |_| {
        s.poll(Network.now());
        if (s.links[0] != null) break;
        nap();
    } else return error.TookTooLong;
    s.poll(Network.now() + 6 * std.time.ns_per_s);
    try t.expect(s.links[0] == null);
    // And the door opens again if the system has shut it.
    _ = c.close(s.door);
    s.door = -1;
    s.poll(Network.now() + 9 * std.time.ns_per_s);
    try t.expect(s.door >= 0);
}

test "those who only knock do not keep a computer out, and do not put one out either" {
    var s = try tablet(0);
    defer s.close();
    const a = c.sockaddr.in{ .port = std.mem.nativeToBig(u16, s.port), .addr = @bitCast(home) };
    var fds: [Station.most + 1]c.fd_t = @splat(-1);
    defer for (fds) |fd| if (fd >= 0) {
        _ = c.close(fd);
    };
    const full = struct {
        fn f(x: *Station) !void {
            for (0..1000) |_| {
                x.poll(Network.now());
                for (x.links) |l| {
                    if (l == null) break;
                } else return;
                nap();
            }
            return error.TookTooLong;
        }
    }.f;
    // Every place is taken by somebody who says nothing.
    for (fds[0..Station.most]) |*fd| {
        fd.* = c.socket(c.AF.INET, c.SOCK.STREAM, 0);
        try t.expectEqual(0, c.connect(fd.*, @ptrCast(&a), @sizeOf(c.sockaddr.in)));
    }
    try full(&s);
    for (0..Station.most) |i| try t.expect(s.device(i) == null);
    const n = try network();
    defer n.close(t.allocator);
    n.sight(.{ .id = 5, .data = .{ .ip = home, .port = 0 }, .control = s.port });
    try n.call(5, code);
    var p = Pair{ .s = &s, .n = n };
    // The one that has waited longest has made room, and that was the first.
    try p.play(5);
    try full(&s);
    // One more of them takes the place of another one, and not that of the computer.
    fds[Station.most] = c.socket(c.AF.INET, c.SOCK.STREAM, 0);
    try t.expectEqual(0, c.connect(fds[Station.most], @ptrCast(&a), @sizeOf(c.sockaddr.in)));
    var gone: u8 = 0;
    for (0..1000) |_| {
        try p.turn(5);
        // The one that had to go hears that the line is closed.
        if (c.recv(fds[1], &gone, 1, c.MSG.DONTWAIT) == 0) break;
        nap();
    } else return error.TookTooLong;
    try full(&s);
    try t.expect(s.device(0) != null and !p.closed);
    try t.expect(s.device(0).?.level(1, 555));
}

test "a computer with another code is not listened to, and hears that" {
    var s = try tablet(0);
    defer s.close();
    const n = try network();
    defer n.close(t.allocator);
    n.sight(.{ .id = 5, .data = .{ .ip = home, .port = 0 }, .control = s.port });
    try n.call(5, "PADTESTC0DE2".*);
    for (0..2000) |_| {
        s.poll(Network.now());
        try t.expect(s.device(0) == null and !n.ready(5));
        if (n.take()) |x| {
            try t.expectEqual(.refused, x.what);
            break;
        }
        nap();
    } else return error.TookTooLong;
    try t.expect(s.links[0] == null);
}

/// Answers as the service of a cable does, and then carries bytes both ways.
const Service = struct {
    door: c.fd_t,
    /// Where the tablet listens.
    port: u16,
    android: bool,
    quit: std.atomic.Value(bool) = .init(false),
    pulled: std.atomic.Value(bool) = .init(false),
    refuses: std.atomic.Value(bool) = .init(false),
    /// The first thing that was wrong with a request.
    wrong: std.atomic.Value(bool) = .init(false),

    fn run(s: *Service) void {
        while (!s.quit.load(.acquire)) {
            var p = [1]c.pollfd{.{ .fd = s.door, .events = c.POLL.IN, .revents = 0 }};
            if (c.poll(&p, 1, 20) <= 0) continue;
            const fd = c.accept(s.door, null, null);
            if (fd < 0) continue;
            defer _ = c.close(fd);
            (if (s.android) s.adb(fd) else s.mux(fd)) catch |e| if (e != error.Closed) s.wrong.store(true, .release);
        }
    }
    fn get(fd: c.fd_t, to: []u8) !void {
        if (to.len > 0 and c.recv(fd, to.ptr, to.len, c.MSG.WAITALL) != to.len) return error.Closed;
    }
    fn put(fd: c.fd_t, x: []const u8) !void {
        if (c.send(fd, x.ptr, x.len, if (builtin.os.tag.isDarwin()) 0 else c.MSG.NOSIGNAL) != x.len) return error.Closed;
    }
    fn mux(s: *Service, fd: c.fd_t) !void {
        var head: [16]u8 = undefined;
        try get(fd, &head);
        var buf: [2048]u8 = undefined;
        const said = buf[0 .. std.mem.readInt(u32, head[0..4], .little) - 16];
        try get(fd, said);
        var word: [128]u8 = undefined;
        const lists = std.mem.find(u8, said, "ListDevices") != null;
        const gone = s.pulled.load(.acquire);
        const answer: []const u8 = if (lists) (if (gone) "<plist><dict><key>DeviceList</key><array/></dict></plist>" else
            \\<plist version="1.0"><dict><key>DeviceList</key><array>
            \\ <dict><key>DeviceID</key><integer>4</integer><key>MessageType</key><string>Attached</string><key>Properties</key><dict>
            \\  <key>ConnectionType</key><string>Network</string><key>DeviceID</key><integer>4</integer><key>EscapedFullServiceName</key><string>x</string><key>NetworkAddress</key><data>AA==</data><key>SerialNumber</key><string>AIR</string></dict></dict>
            \\ <dict><key>DeviceID</key><integer>31</integer><key>MessageType</key><string>Attached</string><key>Properties</key><dict>
            \\  <key>ConnectionSpeed</key><integer>480000000</integer><key>ConnectionType</key><string>USB</string><key>DeviceID</key><integer>31</integer><key>SerialNumber</key><string>00008103-1</string></dict></dict>
            \\</array></dict></plist>
        ) else blk: {
            // The port goes there with its bytes in the order of the network.
            const want = try std.fmt.bufPrint(&word, "<key>DeviceID</key><integer>31</integer><key>PortNumber</key><integer>{d}</integer>", .{std.mem.nativeToBig(u16, s.port)});
            if (std.mem.find(u8, said, want) == null) return error.Wrong;
            break :blk if (s.refuses.load(.acquire)) "<plist><dict><key>MessageType</key><string>Result</string><key>Number</key><integer>3</integer></dict></plist>" else "<plist><dict><key>MessageType</key><string>Result</string><key>Number</key><integer>0</integer></dict></plist>";
        };
        std.mem.writeInt(u32, head[0..4], @intCast(16 + answer.len), .little);
        try put(fd, &head);
        try put(fd, answer);
        if (!lists and !s.refuses.load(.acquire)) try s.carry(fd);
    }
    fn hears(fd: c.fd_t, to: *[128]u8) ![]const u8 {
        try get(fd, to[0..4]);
        const n = try std.fmt.parseInt(usize, to[0..4], 16);
        try get(fd, to[0..n]);
        return to[0..n];
    }
    fn adb(s: *Service, fd: c.fd_t) !void {
        var buf: [128]u8 = undefined;
        const first = try hears(fd, &buf);
        if (std.mem.eql(u8, first, "host:devices")) {
            const list = "emulator-5554\toffline\nR58N12\tdevice\nX\tunauthorized\n";
            var word: [128]u8 = undefined;
            return put(fd, if (s.pulled.load(.acquire)) "OKAY0000" else try std.fmt.bufPrint(&word, "OKAY{x:0>4}{s}", .{ list.len, list }));
        }
        if (!std.mem.eql(u8, first, "host:transport:R58N12")) return error.Wrong;
        try put(fd, "OKAY");
        var word: [16]u8 = undefined;
        if (!std.mem.eql(u8, try hears(fd, &buf), try std.fmt.bufPrint(&word, "tcp:{d}", .{s.port}))) return error.Wrong;
        if (s.refuses.load(.acquire)) return put(fd, "FAIL0006closed");
        try put(fd, "OKAY");
        try s.carry(fd);
    }
    fn carry(s: *Service, fd: c.fd_t) !void {
        const to = c.socket(c.AF.INET, c.SOCK.STREAM, 0);
        defer _ = c.close(to);
        const a = c.sockaddr.in{ .port = std.mem.nativeToBig(u16, s.port), .addr = @bitCast(home) };
        if (c.connect(to, @ptrCast(&a), @sizeOf(c.sockaddr.in)) != 0) return error.Closed;
        while (!s.quit.load(.acquire) and !s.pulled.load(.acquire)) {
            var p = [2]c.pollfd{ .{ .fd = fd, .events = c.POLL.IN, .revents = 0 }, .{ .fd = to, .events = c.POLL.IN, .revents = 0 } };
            if (c.poll(&p, 2, 20) <= 0) continue;
            for (&p, [_]c.fd_t{ to, fd }) |*x, other| if (x.revents != 0) {
                var buf: [512]u8 = undefined;
                const k = c.recv(x.fd, &buf, buf.len, 0);
                if (k <= 0) return error.Closed;
                try put(other, buf[0..@intCast(k)]);
            };
        }
    }
};
fn seek(context: ?*anyopaque) void {
    const f: *?*Finder = @ptrCast(@alignCast(context.?));
    if (f.*) |x| x.wake();
}
/// Looks up the only one that is there.
fn only(n: *Network) !Network.Peer {
    for (0..1500) |_| {
        var room: [Network.most_peers]Network.Peer = undefined;
        const all = n.list(&room);
        if (all.len > 1) return error.TooMany;
        if (all.len == 1) return all[0];
        nap();
    }
    return error.TookTooLong;
}
fn throughCable(android: bool) !void {
    var s = try tablet(0);
    defer s.close();
    var path_buf: [64]u8 = undefined;
    const path = try std.fmt.bufPrintSentinel(&path_buf, "/tmp/symbiosis-mux-{d}", .{c.getpid()}, 0);
    const door = c.socket(if (android) c.AF.INET else c.AF.UNIX, c.SOCK.STREAM, 0);
    defer _ = c.close(door);
    if (android) {
        const a = c.sockaddr.in{ .port = 0, .addr = @bitCast(home) };
        try t.expectEqual(0, c.bind(door, @ptrCast(&a), @sizeOf(c.sockaddr.in)));
    } else {
        var a = std.mem.zeroes(c.sockaddr.un);
        a.family = c.AF.UNIX;
        @memcpy(a.path[0..path.len], path);
        try t.expectEqual(0, c.bind(door, @ptrCast(&a), @sizeOf(c.sockaddr.un)));
    }
    defer if (!android) {
        _ = c.unlink(path);
    };
    try t.expectEqual(0, c.listen(door, 4));
    var service = Service{ .door = door, .port = s.port, .android = android, .refuses = .init(true) };
    const thread = try std.Thread.spawn(.{}, Service.run, .{&service});
    defer {
        service.quit.store(true, .release);
        thread.join();
    }
    var finder: ?*Finder = null;
    const n = try Network.open(t.allocator, .{ .port = 0, .broadcast = false, .hooks = .{ .context = @ptrCast(&finder), .seek = seek } });
    defer n.close(t.allocator);
    finder = try Finder.open(t.allocator, n, .{ .mux = if (android) null else path, .adb = if (android) try Network.portOf(door) else null, .port = s.port, .bonjour = false });
    defer finder.?.close(t.allocator);

    const x = try only(n);
    try t.expect(x.cable and x.control == s.port);
    try t.expectEqualStrings(if (android) "Android" else "iPad or iPhone", x.text());
    // The app is not running there yet.
    try n.call(x.id, code);
    for (0..1500) |_| {
        if (n.take()) |k| {
            try t.expectEqual(.closed, k.what);
            break;
        }
        nap();
    } else return error.TookTooLong;
    service.refuses.store(false, .release);
    try n.call(x.id, code);
    var p = Pair{ .s = &s, .n = n };
    try p.play(x.id);
    // Somebody pulls the cable.
    service.pulled.store(true, .release);
    for (0..2000) |_| {
        try p.turn(x.id);
        var room: [Network.most_peers]Network.Peer = undefined;
        if (p.closed and n.list(&room).len == 0 and s.links[0] == null) break;
        nap();
    } else return error.TookTooLong;
    try t.expect(!service.wrong.load(.acquire));
}

test "an iPad on a cable is found, called through usbmuxd, and gone when the cable is" {
    try throughCable(false);
}
test "an Android tablet on a cable goes through a server of adb that runs already" {
    try throughCable(true);
}
test "nobody there to ask, or nonsense for an answer, is no tablet" {
    const n = try network();
    defer n.close(t.allocator);
    const f = try Finder.open(t.allocator, n, .{ .mux = "/tmp/symbiosis-nobody", .adb = 1, .bonjour = false });
    nap();
    f.close(t.allocator);
    for ([_][]const u8{ "", "<key>", "<key>Properties</key><dict><key>DeviceID</key><integer>99999999999</integer><key>SerialNumber</key><string>a", "<key>Properties</key><key>SerialNumber</key><string>a</string><key>ConnectionType</key><string>USB</string>" }) |x| {
        var room: [Finder.most]Finder.Apple = undefined;
        try t.expectEqual(0, Finder.readApples(x, &room).len);
    }
    try t.expectEqual(null, Bonjour.idIn(""));
    try t.expectEqual(null, Bonjour.idIn("\x09id=1"));
    try t.expectEqual(null, Bonjour.idIn("\x04id=z"));
    try t.expectEqual(0x1f, Bonjour.idIn("\x01a\x05id=1f"));
}

test "Bonjour finds a tablet that may not shout" {
    if (!builtin.os.tag.isDarwin()) return error.SkipZigTest;
    var s = try Station.open(.{ .name = "Symbiosis Test Pad", .code = code, .id = 0xbeefcafe12345678, .port = 0, .broadcast = false, .local = true });
    defer s.close();
    if (s.sign.ref == null) return error.NoBonjour;
    const n = try network();
    defer n.close(t.allocator);
    const f = try Finder.open(t.allocator, n, .{ .mux = null, .adb = null, .local = true });
    defer f.close(t.allocator);
    const x = try only(n);
    try t.expectEqual(0xbeefcafe12345678, x.id);
    try t.expectEqual(s.port, x.control);
    try t.expectEqualStrings("Symbiosis Test Pad", x.text());
    try n.call(x.id, code);
    var p = Pair{ .s = &s, .n = n };
    for (0..2000) |_| {
        try p.turn(x.id);
        if (s.device(0) != null) return;
        nap();
    }
    return error.TookTooLong;
}
