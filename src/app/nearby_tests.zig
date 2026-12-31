//! A controller of its own on the loopback of this computer, that plays a real song.
const std = @import("std");
const control = @import("control");
const wire = control.wire;
const lan = control.lan;
const Network = control.Network;
const Device = control.Device;
const Seal = control.Seal;
const Nearby = @import("nearby.zig");
const Session = @import("session.zig");
const Midi = @import("midi.zig");
const c = std.c;
const alloc = std.testing.allocator;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const same = std.testing.expectEqualStrings;
const home = [4]u8{ 127, 0, 0, 1 };

pub const Box = struct {
    door: c.fd_t,
    fd: c.fd_t = -1,
    device: Device = .{},
    seal: Seal = undefined,
    pub const id = 0xb0c5;
    pub const code: Seal.Code = "P1NEB0XC0DE1".*;
    pub const typed = "p1ne-boxc-ode1";

    pub fn init() !Box {
        const door = c.socket(c.AF.INET, c.SOCK.STREAM, 0);
        errdefer _ = c.close(door);
        const a = c.sockaddr.in{ .port = 0, .addr = @bitCast(home) };
        if (c.bind(door, @ptrCast(&a), @sizeOf(c.sockaddr.in)) != 0 or c.listen(door, 1) != 0) return error.Network;
        return .{ .door = door };
    }
    pub fn deinit(b: *Box) void {
        b.pull();
        _ = c.close(b.door);
    }
    pub fn pull(b: *Box) void {
        if (b.fd >= 0) _ = c.close(b.fd);
        b.fd = -1;
    }
    /// As its broadcast would do it.
    pub fn announce(b: *Box, n: *Network) !void {
        _ = c.pthread_mutex_lock(&n.mutex);
        defer _ = c.pthread_mutex_unlock(&n.mutex);
        n.handle(&.{ .announce = .{ .id = id, .leads = false, .data = 9, .control = try Network.portOf(b.door), .name = "Pine Box" } }, .{ .ip = home, .port = 9 }, Network.now());
    }
    pub fn accept(b: *Box) !void {
        b.fd = c.accept(b.door, null, null);
        if (b.fd < 0) return error.Network;
        // Nothing here waits for long.
        const wait = c.timeval{ .sec = 0, .usec = 2000 };
        _ = c.setsockopt(b.fd, c.SOL.SOCKET, c.SO.RCVTIMEO, &wait, @sizeOf(c.timeval));
        b.device.begin(.{});
        // The two show each other that they have the same code.
        b.seal = .init(.controller, code, @splat(7));
        var out: [Seal.most_body]u8 = undefined;
        var in: [Seal.most_body]u8 = undefined;
        try b.say(b.seal.greet(&out));
        for (0..1000) |_| {
            const got = b.hear(&in) orelse continue;
            // With the wrong code it hangs up, as a real one does.
            switch (b.seal.hear(got, &out)) {
                .answer => |x| try b.say(x),
                else => b.pull(),
            }
            return;
        }
        return error.TookTooLong;
    }
    fn say(b: *Box, body: []const u8) !void {
        var buf: [1 + Seal.most_body]u8 = undefined;
        buf[0] = @intCast(body.len);
        @memcpy(buf[1..][0..body.len], body);
        try equal(@as(isize, @intCast(1 + body.len)), c.send(b.fd, &buf, 1 + body.len, 0));
    }
    fn hear(b: *Box, to: *[Seal.most_body]u8) ?[]const u8 {
        var len: u8 = 0;
        if (c.recv(b.fd, &len, 1, 0) != 1) return null;
        if (c.recv(b.fd, to, len, c.MSG.WAITALL) != len) return null;
        return to[0..len];
    }
    /// One frame of the controller, sealed.
    pub fn send(b: *Box, frame: []const u8) !void {
        var out: [Seal.most_body]u8 = undefined;
        try b.say(b.seal.put(frame, &out));
    }
    /// Sends what waits and takes what comes, while the song looks after its side.
    pub fn talk(b: *Box, n: *Nearby, s: *Session, locked: bool) !void {
        var quiet: usize = 0;
        while (quiet < 12) {
            var buf: [wire.most_frame]u8 = undefined;
            while (b.device.next(&buf)) |x| {
                try b.send(x);
                quiet = 0;
            }
            _ = n.hear(s, locked);
            var in: [Seal.most_body]u8 = undefined;
            const got = b.hear(&in) orelse {
                quiet += 1;
                continue;
            };
            var answer: [Seal.most_body]u8 = undefined;
            b.device.receive(b.seal.hear(got, &answer).frame);
            quiet = 0;
        }
    }
};
pub fn open(n: *Nearby) !void {
    n.options = .{ .port = 0, .broadcast = false };
    try n.setNetwork(true);
}

test "a controller on the network shows the song and plays it" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    var n = Nearby{ .alloc = alloc };
    defer n.close(s);
    try open(&n);
    var b = try Box.init();
    defer b.deinit();
    try b.announce(n.network.?);
    const key = Nearby.Key{ .network = Box.id };
    try n.connect(&key, &.from("Pine Box"));
    var room: [Nearby.most_rows]Nearby.Row = undefined;
    // Without its code nothing is called.
    try expect(n.rows(&room)[0].state == .locked and !room[0].wrong);
    try std.testing.expectError(error.NotACode, n.pair(Box.id, "1234"));
    // With another one, the controller hangs up on us, and the list says so.
    try n.pair(Box.id, "0000-0000-0000");
    try b.accept();
    try expect(b.fd < 0);
    for (0..1000) |_| {
        _ = n.hear(s, false);
        if (n.rows(&room)[0].wrong) break;
        _ = c.nanosleep(&.{ .sec = 0, .nsec = 1_000_000 }, null);
    }
    try expect(room[0].state == .locked and room[0].wrong);
    try n.pair(Box.id, Box.typed);
    try b.accept();
    try b.talk(&n, s, false);
    const d = &b.device;
    try expect(d.ready());
    try expect(n.rows(&room).len == 1 and room[0].state == .connected and room[0].control);

    // It sees the open track, the mixer and a knob of the surface.
    const strip = s.strip();
    try equal(strip.channel.id, d.state.song.channel);
    try equal(s.out.id, d.state.song.master);
    try equal(strip.channel.id, d.state.strips[s.open.strip].id);
    try expect(s.surface.banks[1].slots[2].bind(s, strip.channel.id, 0));
    try expect(d.push(.{ .bank = 1 }));
    try b.talk(&n, s, false);
    try expect(d.state.banks.knobs == 1 and d.state.slots[2].kind == .knob and d.state.slots[1].kind == .empty);
    try expect(d.state.texts[wire.What.slot + 2].len > 0 and d.state.texts[wire.What.value + 2].len > 0);

    // A knob, one step of an endless one, and a fader. The level goes from 0 to 125.
    try expect(d.set(2, 32768));
    try b.talk(&n, s, false);
    const half = strip.channel.get(0);
    try expect(half > 0 and half < 125);
    try expect(d.turn(2, 1));
    try b.talk(&n, s, false);
    try expect(strip.channel.get(0) > half and strip.channel.get(0) <= half + 3);
    try expect(d.turn(2, -1));
    try b.talk(&n, s, false);
    try equal(half, strip.channel.get(0));
    try expect(d.fade(@intCast(s.open.strip), 65535));
    try expect(d.push(.{ .level = .{ .id = s.out.id, .value = 65535 } }));
    try b.talk(&n, s, false);
    try equal(125, strip.channel.get(0));
    try equal(100, s.out.get(0));
    try expect(d.mute(@intCast(s.open.strip)));
    try b.talk(&n, s, false);
    try expect(strip.channel.get(2) != 0 and d.state.strips[s.open.strip].muted and d.state.song.muted);
    // A channel that does not exist any more, or something that is no channel.
    try expect(d.push(.{ .level = .{ .id = 987654, .value = 1 } }) and d.push(.{ .mute = 987654 }));

    // It hears what the song sends out.
    try equal(0, d.state.meters.peak);
    s.out.level.store(@bitCast(@as(f32, 0.5)), .monotonic);
    try b.talk(&n, s, false);
    try equal(50, d.state.meters.peak);

    // Transport, and notes with their end when the cable is pulled.
    try expect(d.push(.{ .press = .play }));
    try expect(d.push(.{ .midi = .{ .status = 0x93, .a = 64, .b = 90 } }));
    try expect(d.push(.{ .midi = .{ .status = 0x93, .a = 67, .b = 90 } }));
    try expect(d.push(.{ .midi = .{ .status = 0x83, .a = 67 } }));
    try b.talk(&n, s, false);
    try expect(s.engine.playing.load(.monotonic) and d.state.song.playing);
    const want = [_]struct { u7, bool }{ .{ 64, true }, .{ 67, true }, .{ 67, false }, .{ 64, false } };
    for (want[0..3]) |w| {
        const p = s.engine.inbox.pop().?;
        try expect(p.pitch == w[0] and p.on == w[1] and p.channel == 3);
    }
    try expect(s.engine.inbox.empty());
    b.pull();
    for (0..1000) |_| {
        _ = n.hear(s, false);
        if (!s.engine.inbox.empty()) break;
        _ = c.nanosleep(&.{ .sec = 0, .nsec = 1_000_000 }, null);
    }
    const last = s.engine.inbox.pop().?;
    try expect(last.pitch == 64 and !last.on);
    try expect(n.rows(&room)[0].state == .connecting);
    // Nobody has let go of it, so it comes back.
    n.ticks = 0;
    _ = n.tick();
    try b.accept();
    try b.talk(&n, s, false);
    try expect(d.ready() and n.rows(&room)[0].state == .connected);
    n.disconnect(&key);
    _ = n.hear(s, false);
    try expect(n.rows(&room)[0].state == .found and n.saved_count == 0);
}

test "a tablet on a cable says its name once it is chosen, and keeps it" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    var n = Nearby{ .alloc = alloc, .name = "Desk Mac" };
    defer n.close(s);
    try open(&n);
    var b = try Box.init();
    defer b.deinit();
    b.device.name = .from("Kitchen iPad");
    const key = Nearby.Key{ .network = Box.id };
    const net = n.network.?;
    // The service of the cable knows no more than that something is there.
    var seen = Network.Peer{ .id = Box.id, .data = .{ .ip = home, .port = 0 }, .control = 1, .cable = true };
    seen.call("iPad or iPhone");
    net.sight(seen);
    var room: [Nearby.most_rows]Nearby.Row = undefined;
    const found = n.rows(&room);
    try expect(found.len == 1 and found[0].cable and found[0].control and found[0].state == .found);
    try expect(!net.wanted(Box.id));
    try n.connect(&key, &found[0].name);
    try n.pair(Box.id, Box.typed);
    try expect(net.wanted(Box.id));
    // What the finder does as soon as it is woken.
    const way = c.socket(c.AF.INET, c.SOCK.STREAM, 0);
    const a = c.sockaddr.in{ .port = std.mem.nativeToBig(u16, try Network.portOf(b.door)), .addr = @bitCast(home) };
    try equal(@as(c_int, 0), c.connect(way, @ptrCast(&a), @sizeOf(c.sockaddr.in)));
    net.adopt(Box.id, way);
    try b.accept();
    try b.talk(&n, s, false);
    try expect(b.device.ready() and !net.wanted(Box.id));
    try same("Desk Mac", b.device.host.text());
    // The next look at the cable does not take the name away again.
    net.sight(seen);
    try same("Kitchen iPad", n.rows(&room)[0].name.text());
    try expect(n.rows(&room)[0].state == .connected);
}

test "a late step is not written into another page, and none at all while the view is locked" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    var n = Nearby{ .alloc = alloc };
    defer n.close(s);
    try open(&n);
    var b = try Box.init();
    defer b.deinit();
    try b.announce(n.network.?);
    try n.connect(&.{ .network = Box.id }, &.from("Pine Box"));
    try n.pair(Box.id, Box.typed);
    try b.accept();
    s.setLength(32);
    try b.talk(&n, s, false);
    const d = &b.device;
    const notes = &s.slot().?.clip;
    const before = notes.count;
    try equal(2, d.state.steps.pages);
    const free: u4 = @intCast(@ctz(~d.state.steps.on));
    try expect(d.step(free));
    try b.talk(&n, s, true);
    try equal(before, notes.count);
    try expect(d.step(free));
    try b.talk(&n, s, false);
    try equal(before + 1, notes.count);
    try expect(d.state.steps.on >> free & 1 != 0);
    // It asks for the next page and presses a step before it has seen that page.
    const page = d.state.steps.page;
    try expect(d.push(.{ .step_page = if (page == 0) 1 else -1 }) and d.step(free));
    try b.talk(&n, s, false);
    try expect(d.state.steps.page != page);
    try equal(before + 1, notes.count);
}

test "the clock of another computer reaches the engine by our own time, and no device leads meanwhile" {
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    const m: *Midi = try alloc.create(Midi);
    defer alloc.destroy(m);
    m.init(&s.engine);
    m.slots.getPtr(.in).items[Midi.own].endpoint = 5;
    m.tell();
    var n = Nearby{ .alloc = alloc, .midi = m };
    defer n.close(s);
    try std.testing.expectError(error.NoNetwork, n.lead(true));
    try open(&n);
    try std.testing.expectError(error.NeedsCode, n.follow(77));
    try std.testing.expectError(error.NotACode, n.followWith(77, "77"));
    try n.followWith(77, Box.typed);
    // A device ticks as well, but it does not count now.
    m.parse(Midi.own, Midi.now(), &.{0xf8});
    try expect(s.engine.pulses.empty());
    const at = Network.now();
    const ticks = Midi.now();
    n.network.?.hooks.pulse(n.network.?.hooks.context, &.{ .time = at, .status = 0xf2, .place = 300 });
    n.network.?.hooks.pulse(n.network.?.hooks.context, &.{ .time = at });
    const first = s.engine.pulses.pop().?;
    try expect(first.what == .place and first.place == 300);
    // Both clocks are the same one, in other units.
    const apart = @as(f64, @floatFromInt(first.time)) - @as(f64, @floatFromInt(ticks));
    try expect(@abs(apart) < 0.001 * Midi.second());
    try equal(.tick, s.engine.pulses.pop().?.what);

    // Leading ends following, and asks the engine for its clock.
    try expect(!s.engine.ticking.load(.monotonic));
    try n.lead(true);
    try expect(n.follows == null and s.engine.ticking.load(.monotonic) and s.engine.recall.load(.monotonic));
    m.outside.?.send(m.outside.?.context, &.{ .time = ticks, .message = .{ 0xf2, 44, 2 } });
    const net = n.network.?;
    try expect(net.past_count == 1 and net.past[0].place == 300);
    try expect(@abs(@as(f64, @floatFromInt(net.past[0].time)) - @as(f64, @floatFromInt(at))) < 1e6);
    m.parse(Midi.own, Midi.now(), &.{0xf8});
    try equal(.tick, s.engine.pulses.pop().?.what);
    try n.setNetwork(false);
    try expect(m.outside == null and !s.engine.ticking.load(.monotonic) and !n.leads);
}

test "devices that were used before are remembered, and a broken file does no harm" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const path = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}/nearby.json", .{tmp.sub_path});
    defer alloc.free(path);
    const s = try Session.create(alloc, 48000);
    defer s.destroy();
    var room: [Nearby.most_rows]Nearby.Row = undefined;
    {
        var n = Nearby{ .alloc = alloc };
        defer n.close(s);
        n.remember(std.testing.io, path);
        try open(&n);
        try n.connect(&.{ .network = 0xfedcba9876543210 }, &.from("Käse \"Box\""));
        try n.connect(&.{ .network = 3 }, &.from("Other"));
        n.disconnect(&.{ .network = 3 });
        try std.testing.expectError(error.NotThere, n.pair(3, Box.typed));
        // Somebody who is not there yet gets the code all the same.
        try n.pair(0xfedcba9876543210, Box.typed);
        for (0..20) |i| n.learn(100 + i, Box.code);
        n.learn(77, Box.code);
        _ = n.ownCode();
        try n.setNetwork(false);
    }
    {
        var n = Nearby{ .alloc = alloc };
        defer n.close(s);
        n.remember(std.testing.io, path);
        const rows = n.rows(&room);
        try expect(rows.len == 1 and rows[0].state == .away and rows[0].key.network == 0xfedcba9876543210);
        try same("Käse \"Box\"", rows[0].name.text());
        try expect(std.mem.eql(u8, &n.saved[0].code.?, &Box.code));
        // Its own code stays, and of the leaders the newest ones.
        try expect(n.code != null and n.leader_count == Nearby.most_leaders);
        try expect(n.leaderCode(77) != null and n.leaderCode(119) != null and n.leaderCode(100) == null);
        try expect(n.network == null);
    }
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "nearby.json", .data = "{\"devices\":[{\"network\":\"zz\"},{\"bluetooth\":\"short\"}]}" });
    var n = Nearby{ .alloc = alloc };
    defer n.close(s);
    n.remember(std.testing.io, path);
    try equal(0, n.rows(&room).len);
}
