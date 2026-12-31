const std = @import("std");
const wire = @import("wire.zig");
const Host = @import("host.zig");
const Device = @import("device.zig");
const Clock = @import("synq").Clock;
const lan = @import("lan.zig");
const ble = @import("midi.zig");
const t = std.testing;
const ms = std.time.ns_per_ms;

/// Both sides with a connection between them that carries frames of some size.
const Pair = struct {
    host: Host = .{},
    device: Device = .{},
    now: u64 = 1,
    size: usize = wire.least_frame,
    drops: usize = 0,
    got: [64]wire.Command = undefined,
    count: usize = 0,

    fn up(p: *Pair) void {
        var buf: [wire.most_frame]u8 = undefined;
        while (p.device.next(buf[0..p.size])) |frame| {
            var it = p.host.receive(frame, p.now);
            while (it.next()) |c| {
                p.got[p.count] = c;
                p.count += 1;
            }
        }
    }
    fn down(p: *Pair, s: *const wire.State) !usize {
        var buf: [wire.most_frame]u8 = undefined;
        var n: usize = 0;
        while (p.host.next(s, p.now, buf[0..p.size])) |frame| : (n += 1) {
            try t.expect(frame.len <= p.size and n < 400);
            if (p.drops > 0) p.drops -= 1 else p.device.receive(frame);
        }
        return n;
    }
    fn meet(p: *Pair, s: *const wire.State) !void {
        p.device.begin(.{});
        p.up();
        _ = try p.down(s);
        try t.expect(p.device.ready());
    }
};
fn song() wire.State {
    var s = wire.State{ .song = .{ .playing = true, .track = 3, .channel = 77, .master = 1 }, .levels = .{ .track = 40000, .main = 65535 }, .cursor = 5 };
    s.banks = .{ .knobs = 2, .mix = 0, .mixes = 2 };
    s.steps = .{ .place = 0xbeef, .enabled = true, .pages = 2, .valid = 0x0fff, .on = 0x0111 };
    for (&s.slots, 0..) |*x, i| x.* = .{ .kind = .knob, .value = @intCast(i * 9000) };
    for (&s.strips, 0..) |*x, i| x.* = .{ .id = @intCast(70 + i), .level = @intCast(i * 1000) };
    for (&s.texts, 0..) |*x, i| x.* = .from("A name that is longer than one small frame"[0 .. 3 + i]);
    return s;
}
fn same(a: *const wire.State, b: *const wire.State) !void {
    for (0..wire.State.cells) |i| try t.expectEqualDeep(a.cell(i), b.cell(i));
    for (&a.texts, &b.texts) |*x, *y| try t.expectEqualStrings(x.text(), y.text());
}

test "a controller shows the whole song over the smallest and the largest frames, and then only what changes" {
    for ([_]usize{ wire.least_frame, 64, wire.most_frame }) |size| {
        var p = Pair{ .size = size };
        var s = song();
        try p.meet(&s);
        try same(&s, &p.device.state);
        try t.expectEqual(0, try p.down(&s));
        while (p.device.changed()) |_| {}
        s.slots[4].value += 1;
        s.texts[wire.What.lane] = .from("");
        try t.expectEqual(1, try p.down(&s));
        try same(&s, &p.device.state);
        try t.expectEqual(wire.State.first_slot + 4, p.device.changed().?);
        try t.expectEqual(wire.State.cells + wire.What.lane, p.device.changed().?);
        try t.expectEqual(null, p.device.changed());
    }
}

test "any lost frame brings the whole picture back" {
    for (0..12) |lost| {
        var p = Pair{};
        var s = song();
        try p.meet(&s);
        for (&s.slots) |*x| x.value +%= 777;
        for (&s.texts) |*x| x.* = .from("Quite another name, and a long one");
        // Some get through before one is lost.
        var buf: [wire.least_frame]u8 = undefined;
        for (0..lost) |_| p.device.receive(p.host.next(&s, p.now, &buf).?);
        p.drops = 1;
        _ = try p.down(&s);
        p.up();
        _ = try p.down(&s);
        try same(&s, &p.device.state);
        try t.expect(!p.device.again);
    }
}

test "a fader under the finger hears nothing until it rests, and then where it really is" {
    var p = Pair{ .size = 100 };
    var s = song();
    try p.meet(&s);
    try t.expect(p.device.set(2, 1234));
    try t.expect(p.device.set(2, 2345));
    try t.expect(p.device.fade(7, 500));
    p.up();
    try t.expectEqual(2, p.count);
    try t.expectEqualDeep(wire.Command{ .set = .{ .bank = 2, .slot = 2, .value = 2345 } }, p.got[0]);
    try t.expectEqualDeep(wire.Command{ .level = .{ .id = 77, .value = 500 } }, p.got[1]);
    // The song rounds what it was given. Channel 77 is also the open one.
    s.slots[2].value = 2000;
    s.strips[7].level = 512;
    s.levels.track = 512;
    p.now += 100 * ms;
    try t.expectEqual(0, try p.down(&s));
    try t.expectEqual(2345, p.device.state.slots[2].value);
    p.now += 301 * ms;
    try t.expect(try p.down(&s) > 0);
    try same(&s, &p.device.state);
    // Its lamp does not wait, and the fader stays where the finger has it.
    try t.expect(p.device.fade(7, 700));
    p.up();
    s.strips[7].muted = true;
    try t.expect(try p.down(&s) > 0);
    try t.expectEqualDeep(wire.Strip{ .id = 77, .level = 700, .muted = true }, p.device.state.strips[7]);
    try t.expectEqual(0, try p.down(&s));
    p.now += 401 * ms;
    _ = try p.down(&s);
    try same(&s, &p.device.state);
    // Even if nothing came of it, the controller has to go back.
    try t.expect(p.device.set(2, 9));
    p.up();
    p.now += 401 * ms;
    _ = try p.down(&s);
    try t.expectEqual(2000, p.device.state.slots[2].value);
    // In another bank the same knob is another one, so it does not wait.
    try t.expect(p.device.set(2, 9));
    p.up();
    s.banks.knobs = 3;
    s.slots[2].value = 4000;
    _ = try p.down(&s);
    try t.expectEqual(4000, p.device.state.slots[2].value);
}

test "commands keep their order, join only what is next to each other, and say when there is no room" {
    var p = Pair{ .size = wire.most_frame };
    const s = song();
    try t.expect(!p.device.push(.{ .press = .play }));
    try p.meet(&s);
    try t.expect(p.device.turn(1, 5) and p.device.turn(1, -2) and p.device.push(.{ .press = .stop }) and p.device.turn(1, 1));
    try t.expect(p.device.step(4) and !p.device.step(13));
    try t.expect(p.device.push(.{ .midi = .{ .status = 0x90, .a = 60, .b = 99 } }));
    p.up();
    const want = [_]wire.Command{
        .{ .turn = .{ .bank = 2, .slot = 1, .steps = 3 } },
        .{ .press = .stop },
        .{ .turn = .{ .bank = 2, .slot = 1, .steps = 1 } },
        .{ .step = .{ .place = 0xbeef, .step = 4 } },
        .{ .midi = .{ .status = 0x90, .a = 60, .b = 99 } },
    };
    try t.expectEqual(want.len, p.count);
    for (want, p.got[0..p.count]) |a, b| try t.expectEqualDeep(a, b);
    for (0..Device.capacity) |_| try t.expect(p.device.push(.{ .press = .next }));
    try t.expect(!p.device.push(.{ .press = .next }));
}

test "a controller that is too new is told so, and one that knows more is understood" {
    var h = Host{};
    var buf: [64]u8 = undefined;
    var w = wire.Writer.init(&buf, 0);
    // Nobody may give orders before the greeting.
    try t.expect(w.add(wire.Command{ .press = .play }));
    var it = h.receive(w.written().?, 0);
    try t.expectEqual(null, it.next());
    const s = song();
    try t.expectEqual(null, h.next(&s, 0, &buf));

    w = .init(&buf, 0);
    try t.expect(w.add(wire.Command{ .hello = .{ .version = 9, .least = 9 } }));
    it = h.receive(w.written().?, 0);
    try t.expectEqual(null, it.next());
    var d = Device{ .phase = .waiting };
    var out: [64]u8 = undefined;
    d.receive(h.next(&s, 0, &out).?);
    try t.expect(d.phase == .refused and h.next(&s, 0, &out) == null);

    // Version 9 that can also speak 1, with a longer greeting and a kind from later.
    const frame = [_]u8{ 0, 1, 5, 9, 1, 0, 42, 42, 0x7e, 2, 1, 1, 0x10, 2, 2, 7, 0x11, 1, 16, 0x11, 1, 15, 0x12, 9 };
    it = h.receive(&frame, 0);
    try t.expectEqual(wire.Press.toggle, it.next().?.press);
    // Scene 16 does not exist, 15 does. The last message is cut off.
    try t.expectEqual(15, it.next().?.scene);
    try t.expectEqual(null, it.next());
    try t.expect(h.phase == .open and h.bad == 1);
    // It asked for nothing but the song: no knobs, no names, no meters.
    var n: usize = 0;
    var r = wire.Reader(wire.Report).init(h.next(&s, 0, &out).?);
    while (r.next()) |x| : (n += 1) try t.expect(x == .welcome or x == .song or x == .levels or x == .scenes or x == .banks);
    try t.expectEqual(5, n);
}

test "noise never gets further than the reader" {
    var rng = std.Random.DefaultPrng.init(17);
    const r = rng.random();
    var h = Host{ .phase = .open };
    var d = Device{ .phase = .open };
    var clock = ble.Reader{};
    const s = song();
    for (0..40_000) |_| {
        var buf: [300]u8 = undefined;
        const n = r.uintLessThan(usize, 40);
        r.bytes(buf[0..n]);
        // Often enough something that looks almost right.
        if (n > 3 and r.boolean()) {
            buf[1] = if (r.boolean()) 0x94 + r.uintLessThan(u8, 12) else 0x10 + r.uintLessThan(u8, 17);
            buf[2] = r.uintLessThan(u8, 12);
        }
        var it = h.receive(buf[0..n], 0);
        while (it.next()) |_| {}
        d.receive(buf[0..n]);
        for (&d.state.texts) |*x| try t.expect(x.text().len <= wire.Text.room);
        _ = lan.read(buf[0..n]);
        if (n > 0 and r.boolean()) buf[0] = 0x80 | buf[0] & 0x3f;
        var p = clock.read(buf[0..n]);
        while (p.next()) |e| if (e.long == null) for (e.short[1..e.len]) |b| try t.expect(b < 128);
        _ = h.next(&s, 0, &buf);
    }
}

test "a piece of a text that begins behind its own end is dropped" {
    var d = Device{ .phase = .open };
    d.state.texts[0] = .from("Bass");
    var buf: [wire.most_frame]u8 = undefined;
    // Forty letters of a longer name, and then a piece that says: ten in all, from 40 on.
    var w = wire.Writer.init(&buf, 0);
    try t.expect(w.add(wire.Report{ .text = .{ .what = 0, .total = wire.Text.room, .offset = 0, .bytes = &@as([40]u8, @splat('a')) } }));
    d.receive(w.written().?);
    try t.expect(d.part != null and d.part.?.at == 40);
    w = .init(&buf, 1);
    try t.expect(w.add(wire.Report{ .text = .{ .what = 0, .total = 10, .offset = 40, .bytes = "b" } }));
    d.receive(w.written().?);
    try t.expectEqual(null, d.part);
    try t.expectEqualStrings("Bass", d.state.texts[0].text());
    try t.expect(!d.again and d.changed() == null);
    // The same within one frame, and with nothing in the piece.
    w = .init(&buf, 2);
    try t.expect(w.add(wire.Report{ .text = .{ .what = 3, .total = wire.Text.room, .offset = 0, .bytes = &@as([40]u8, @splat('a')) } }));
    try t.expect(w.add(wire.Report{ .text = .{ .what = 3, .total = 10, .offset = 40, .bytes = "" } }));
    d.receive(w.written().?);
    try t.expectEqual(null, d.part);
    try t.expectEqual(0, d.state.texts[3].len);
}

test "pieces of texts in any order and of any size never write outside a text" {
    var rng = std.Random.DefaultPrng.init(23);
    const r = rng.random();
    var d = Device{ .phase = .open };
    var h = Host{ .phase = .open };
    var counter: u8 = 0;
    for (0..200_000) |_| {
        var buf: [wire.most_frame]u8 = undefined;
        var w = wire.Writer.init(&buf, counter);
        // Mostly the next frame, so that a text that has begun goes on.
        counter +%= if (r.uintLessThan(u8, 16) == 0) 2 else 1;
        for (0..1 + r.uintLessThan(usize, 3)) |_| {
            var bytes: [64]u8 = undefined;
            r.bytes(&bytes);
            const total = r.uintLessThan(u8, wire.Text.room + 4);
            // Often where the last piece ended, and else anywhere.
            const offset = if (r.boolean()) (if (d.part) |p| p.at else 0) else r.uintLessThan(u8, 70);
            _ = w.add(wire.Report{ .text = .{ .what = r.uintLessThan(u8, 3), .total = total, .offset = offset, .bytes = bytes[0..r.uintLessThan(usize, 60)] } });
        }
        const frame = w.written() orelse continue;
        d.receive(frame);
        if (d.part) |p| try t.expect(p.at <= wire.Text.room);
        for (&d.state.texts) |*x| try t.expect(x.len <= wire.Text.room);
        // The other side reads the same bytes as commands, and finds none that it knows.
        var it = h.receive(frame, 0);
        while (it.next()) |_| {}
    }
}

fn hears(reader: *ble.Reader, packet: []const u8, out: *std.ArrayList(u8), last: *u13) !void {
    var p = reader.read(packet);
    while (p.next()) |e| {
        last.* = e.ms;
        try out.appendSlice(t.allocator, e.long orelse e.short[0..e.len]);
    }
}
test "MIDI over Bluetooth comes back as it was, with its clock" {
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(t.allocator);
    var reader = ble.Reader{};
    var last: u13 = 0;
    var buf: [20]u8 = undefined;
    // The lower bits of the clock go around within the packet.
    var w = ble.Writer{ .buf = &buf };
    const at = 5 * 8192 + 127;
    try t.expect(w.add(at, &.{ 0x90, 60, 100 }) and w.add(at + 2, &.{0xf8}) and w.add(at + 100, &.{ 0xc3, 9 }));
    try t.expect(!w.add(at + 300, &.{0xf8}) and !w.add(at + 100, &.{ 0x90, 60 }) and !w.add(at + 100, &.{ 0x90, 60, 128 }));
    try hears(&reader, w.written().?, &out, &last);
    try t.expectEqualSlices(u8, &.{ 0x90, 60, 100, 0xf8, 0xc3, 9 }, out.items);
    try t.expectEqual(227, last);
    // Without the status, with and without a clock, and a tick in between.
    out.clearRetainingCapacity();
    try hears(&reader, &.{ 0x81, 0x85, 0x90, 60, 1, 61, 2, 0x86, 0xf8, 0x87, 62, 3 }, &out, &last);
    try t.expectEqualSlices(u8, &.{ 0x90, 60, 1, 0x90, 61, 2, 0xf8, 0x90, 62, 3 }, out.items);
    try t.expectEqual(128 + 7, last);
    // Long data of every length around the edges of a packet.
    for (0..60) |n| {
        out.clearRetainingCapacity();
        var data: [62]u8 = undefined;
        for (&data, 0..) |*b, i| b.* = @intCast(i);
        data[0] = 0xf0;
        data[n + 1] = 0xf7;
        var long = ble.Long.init(data[0 .. n + 2]).?;
        while (long.next(1000, &buf)) |packet| try hears(&reader, packet, &out, &last);
        try t.expectEqualSlices(u8, data[0 .. n + 2], out.items);
        try t.expect(!reader.long);
    }
    // A clock within long data, and long data that is broken off.
    out.clearRetainingCapacity();
    for ([_][]const u8{ &.{ 0x80, 0x80, 0xf0, 1, 2, 0x81, 0xf8, 3 }, &.{ 0x80, 4, 0x81, 0xf7 }, &.{ 0x80, 0x80, 0xf0, 5 }, &.{ 0x80, 0x82, 0x80, 60, 0 }, &.{ 0x80, 6 } }) |x| try hears(&reader, x, &out, &last);
    try t.expectEqualSlices(u8, &.{ 0xf0, 1, 2, 0xf8, 3, 4, 0xf7, 0xf0, 5, 0x80, 60, 0 }, out.items);
}

test "two clocks agree within a fraction of a millisecond, although the network is restless" {
    var rng = std.Random.DefaultPrng.init(5);
    const r = rng.random();
    var c = Clock{};
    // The other one began earlier and runs 40 millionths too fast.
    const theirs = struct {
        fn f(ours: u64) u64 {
            return ours + 987_654_321_000 + ours / 25_000;
        }
    }.f;
    var now: u64 = 3_600_000 * ms;
    var before: ?f64 = null;
    for (0..2000) |i| {
        now += 125 * ms;
        // Mostly 2 ms each way, and now and then one way takes up to 60 ms more.
        const there = ms + r.uintLessThan(u64, 2 * ms) + if (r.uintLessThan(u8, 4) == 0) r.uintLessThan(u64, 60 * ms) else 0;
        const back = ms + r.uintLessThan(u64, 2 * ms) + if (r.uintLessThan(u8, 4) == 0) r.uintLessThan(u64, 60 * ms) else 0;
        const t1 = theirs(now + there);
        const t2 = t1 + 50_000;
        const t3 = now + there + 50_000 + back;
        c.add(now, t1, t2, t3);
        if (i < 40) continue;
        const off = @as(f64, @floatFromInt(c.ours(theirs(t3)))) - @as(f64, @floatFromInt(t3));
        try t.expect(@abs(off) < 1.2 * @as(f64, ms));
        // And never in a jump.
        if (before) |b| try t.expect(@abs(off - b) < 0.15 * @as(f64, ms));
        before = off;
    }
    // It was asleep.
    for (0..40) |_| {
        now += 125 * ms;
        c.add(now, theirs(now) + 9_000 * ms, theirs(now) + 9_000 * ms, now + ms);
    }
    try t.expect(@abs(@as(f64, @floatFromInt(c.ours(theirs(now) + 9_000 * ms))) - @as(f64, @floatFromInt(now))) < 1.2 * @as(f64, ms));
    // Nonsense changes nothing.
    const was = c.offset;
    c.add(10, 5, 4, 20);
    c.add(20, 5, 6, 10);
    try t.expectEqual(was, c.offset);
}

test "packets of the network come back as they were" {
    var buf: [lan.most]u8 = undefined;
    const name = "Practice room";
    const a = lan.read(lan.write(&buf, .{ .announce = .{ .id = 1 << 60, .leads = true, .data = 9, .control = 65535, .name = name } })).?.announce;
    try t.expect(a.id == 1 << 60 and a.leads and a.control == 65535);
    try t.expectEqualStrings(name, a.name);
    var room: [lan.Pulse.size]u8 = undefined;
    const p = lan.Pulse{ .time = 123456789012345, .status = 0xf2, .late = true, .place = 16383 };
    p.write(&room);
    try t.expectEqualDeep(p, lan.Pulse.read(&room).?);
    room[8] = 0x90;
    try t.expectEqual(null, lan.Pulse.read(&room));
    try t.expectEqual(null, lan.read("SYM"));
    try t.expectEqual(null, lan.read("ELSE and more"));
}
