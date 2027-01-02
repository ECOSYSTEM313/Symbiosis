//! Tests of the MIDI devices. Most of them need none: they are only names here,
//! and messages are handed over as CoreMIDI would.
const std = @import("std");
const midi = @import("midi");
const Midi = @import("midi.zig");
const Engine = @import("../rack/engine.zig");
const Follower = @import("../rack/sync.zig");
const Label = @import("../rack/label.zig");
const Remote = @import("remote.zig");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const same = std.testing.expectEqualStrings;
const alloc = std.testing.allocator;
fn each(want: anytype, got: anytype) !void {
    inline for (want, got) |a, b| try equal(a, b);
}

/// Two devices beside the port for other programs.
const Desk = struct {
    engine: *Engine,
    m: *Midi,
    const keys = 1;
    const knobs = 2;
    fn init() !Desk {
        const engine = try alloc.create(Engine);
        errdefer alloc.destroy(engine);
        engine.* = .{ .alloc = alloc, .rate = 48000 };
        const m = try alloc.create(Midi);
        m.init(engine);
        m.settle(.in, &.{ found(10, 1, "Keys"), found(11, 2, "Knobs") });
        m.settle(.out, &.{ found(20, 3, "Keys"), found(21, 4, "Knobs") });
        m.tell();
        return .{ .engine = engine, .m = m };
    }
    fn deinit(d: Desk) void {
        alloc.destroy(d.m);
        d.engine.deinit();
        alloc.destroy(d.engine);
    }
    fn say(d: Desk, port: u8, bytes: []const u8) void {
        d.m.parse(port, Midi.now(), bytes);
    }
    fn on(d: Desk, port: u8, channel: u4, pitch: u7, velocity: u7) !void {
        const p = d.engine.inbox.pop() orelse return error.Nothing;
        try equal(null, p.move);
        try expect(p.on);
        try each(.{ port, channel, pitch, velocity }, .{ p.port, p.channel, p.pitch, p.velocity });
    }
    fn off(d: Desk, port: u8, channel: u4, pitch: u7) !void {
        const p = d.engine.inbox.pop() orelse return error.Nothing;
        try expect(p.move == null and !p.on);
        try each(.{ port, channel, pitch }, .{ p.port, p.channel, p.pitch });
    }
    fn move(d: Desk, port: u8, channel: u4, number: u8, value: f32) !void {
        const p = d.engine.inbox.pop() orelse return error.Nothing;
        const x = p.move orelse return error.NoMove;
        try each(.{ port, channel, number }, .{ p.port, p.channel, x.number });
        try std.testing.expectApproxEqAbs(value, x.value, 1e-4);
    }
    fn nothing(d: Desk) !void {
        try equal(null, d.engine.inbox.pop());
    }
};
fn found(end: u32, unique: i32, name: []const u8) Midi.Found {
    return .{ .endpoint = end, .unique = unique, .name = .from(name) };
}

test "keys and wheels keep their device and their channel" {
    const d = try Desk.init();
    defer d.deinit();
    // Two at once, then with a key that is let go by a zero.
    d.say(1, &.{ 0x90, 60, 100, 0x93, 64, 1 });
    d.say(2, &.{ 0x90, 60, 0 });
    try d.on(1, 0, 60, 100);
    try d.on(1, 3, 64, 1);
    // The other device has no such key.
    try d.nothing();
    d.say(1, &.{ 0x90, 60, 0, 0x83, 64, 70, 0x83, 64, 70 });
    try d.off(1, 0, 60);
    try d.off(1, 3, 64);
    try d.nothing();
    d.say(2, &.{ 0xe1, 0, 64, 0xe1, 127, 127, 0xe1, 0, 0, 0xd1, 127, 0xb1, 1, 0, 0xa1, 60, 127 });
    for ([_]f32{ 0, 1, -1 }) |v| try d.move(2, 1, midi.bend, v);
    try d.move(2, 1, midi.pressure, 1);
    try d.move(2, 1, midi.modulation, 0);
    const one = d.engine.inbox.pop().?.move.?;
    try each(.{ midi.pressure, 60 }, .{ one.number, one.pitch.? });
    // Programs, half a message, nonsense and long data are passed over.
    d.say(1, &.{ 0xc0, 5, 0xf0, 1, 2, 3, 0xf7, 12, 0x90, 200, 1, 0xfe, 0x90, 60 });
    try d.nothing();
}
test "the pedal goes its own way, and a device can end all that it began" {
    const d = try Desk.init();
    defer d.deinit();
    // What it holds is for the track to decide, so that a clip can do the same.
    d.say(1, &.{ 0xb0, 64, 127, 0x90, 60, 100, 0x91, 60, 100, 0x80, 60, 0, 0x81, 60, 0, 0x80, 60, 0 });
    try d.move(1, 0, midi.pedal, 1);
    try d.on(1, 0, 60, 100);
    try d.on(1, 1, 60, 100);
    try d.off(1, 0, 60);
    try d.off(1, 1, 60);
    try d.nothing();
    // All off is about the pedal as well.
    d.say(1, &.{ 0x90, 62, 80, 0xb0, 120, 0 });
    try d.on(1, 0, 62, 80);
    try d.off(1, 0, 62);
    try d.move(1, 0, midi.pedal, 0);
    try d.nothing();
    // All at rest, and all off.
    d.say(1, &.{ 0x90, 60, 90, 0xb0, 64, 127, 0xb0, 1, 50, 0xb0, 121, 0, 0xb0, 123, 0 });
    try d.on(1, 0, 60, 90);
    try d.move(1, 0, midi.pedal, 1);
    try d.move(1, 0, midi.modulation, 50.0 / 127.0);
    var rested: usize = 0;
    var ended: usize = 0;
    while (d.engine.inbox.pop()) |p| if (p.move) |x| {
        try equal(0, x.value);
        rested += 1;
    } else {
        try expect(!p.on and p.pitch == 60);
        ended += 1;
    };
    try expect(rested > 3);
    try equal(1, ended);
}
test "whatever a device holds ends when it is switched off or unplugged" {
    const d = try Desk.init();
    defer d.deinit();
    for (0..2) |k| {
        d.say(1, &.{ 0xe0, 127, 127, 0xb0, 64, 127, 0x90, 60, 100, 0x90, 64, 100, 0x80, 64, 0 });
        for (0..5) |_| _ = d.engine.inbox.pop().?;
        try d.nothing();
        if (k == 0) d.m.flip(.in, 1, .notes) else d.m.settle(.in, &.{found(11, 2, "Knobs")});
        d.m.tell();
        var held = true;
        var bent = true;
        var down = true;
        while (d.engine.inbox.pop()) |p| {
            try equal(1, p.port);
            if (p.move) |x| {
                try equal(0, x.value);
                if (x.number == midi.bend) bent = false;
                if (x.number == midi.pedal) down = false;
            } else {
                try expect(p.pitch == 60 and !p.on and held);
                held = false;
            }
        }
        try expect(!bent and !down and !held);
        // From now on it says nothing, and its last release is not heard twice.
        d.say(1, &.{ 0x80, 60, 0 });
        try d.nothing();
        if (k == 1) break;
        d.say(1, &.{ 0x90, 60, 100 });
        try d.nothing();
        d.m.flip(.in, 1, .notes);
    }
}
test "devices keep their places and their switches while they are away" {
    const d = try Desk.init();
    defer d.deinit();
    const m = d.m;
    const in = m.slots.getPtr(.in);
    try equal(3, in.count);
    try same(Midi.own_name, in.items[0].name.text());
    m.flip(.in, 1, .sync);
    m.shift(.in, 1, 999);
    try equal(Midi.offsets[1], in.items[1].offset);
    m.settle(.in, &.{found(11, 2, "Knobs")});
    try equal(0, in.items[1].endpoint);
    // It comes back in another socket. A new one gets a place of its own, with
    // everything on, and says nothing to anybody by itself.
    m.settle(.in, &.{ found(31, 8, "Fresh"), found(30, 1, "Keys"), found(11, 2, "Knobs") });
    m.settle(.out, &.{ found(41, 9, "Fresh"), found(20, 3, "Keys") });
    try equal(30, in.items[1].endpoint);
    try expect(!in.items[1].use.sync and in.items[1].use.notes and in.items[1].offset == Midi.offsets[1]);
    try same("Fresh", in.items[3].name.text());
    try expect(in.items[3].use.notes and in.items[3].use.sync and in.items[3].use.remote);
    try equal(Midi.Use{}, m.slots.getPtr(.out).items[3].use);
    // The same without a number of its own, by its name.
    m.settle(.in, &.{found(50, 0, "Keys")});
    try equal(50, in.items[1].endpoint);
    // Tracks only see what is there and plays notes.
    m.tell();
    var names: [Midi.most]Label = undefined;
    m.names(&names);
    try same("Keys", names[1].text());
    try equal(0, names[2].len);
    try equal(0, names[0].len);
    m.flip(.in, 1, .notes);
    m.names(&names);
    try equal(0, names[1].len);
}
test "two devices of the same name are told apart, and there is room for new ones" {
    const d = try Desk.init();
    defer d.deinit();
    const in = d.m.slots.getPtr(.in);
    d.m.settle(.in, &.{ found(10, 1, "Keys"), found(12, 5, "Keys"), found(13, 6, "Keys") });
    try same("Keys 2", in.items[3].name.text());
    try same("Keys 3", in.items[4].name.text());
    // They are recognized in any order.
    d.m.settle(.in, &.{ found(22, 6, "Keys"), found(23, 5, "Keys") });
    try each(.{ 0, 23, 22 }, .{ in.items[1].endpoint, in.items[3].endpoint, in.items[4].endpoint });
    // Without a number, the first free place with this name.
    d.m.settle(.in, &.{ found(32, 0, "Keys"), found(33, 0, "Keys") });
    try each(.{ 32, 33, 0 }, .{ in.items[1].endpoint, in.items[3].endpoint, in.items[4].endpoint });
    // After many others, those that are away lose their places.
    var buf: [16]u8 = undefined;
    for (0..3 * Midi.most) |i| {
        d.m.settle(.in, &.{ found(32, 1, "Keys"), found(@intCast(100 + i), @intCast(100 + i), try std.fmt.bufPrint(&buf, "Box {d}", .{i})) });
        try equal(32, in.items[1].endpoint);
        var here: usize = 0;
        for (in.slice()[1..]) |*s| here += @intFromBool(s.endpoint != 0);
        try equal(2, here);
    }
    // More than there are places.
    var many: [2 * Midi.most]Midi.Found = undefined;
    for (&many, 0..) |*f, i| f.* = found(@intCast(500 + i), @intCast(500 + i), "Keys");
    d.m.settle(.in, &many);
    for (in.slice()[1..], 1..) |*a, i| {
        try expect(a.endpoint != 0);
        for (in.slice()[i + 1 ..]) |*b| try expect(!std.mem.eql(u8, a.name.text(), b.name.text()) and a.endpoint != b.endpoint);
    }
    // A name that fills all the room.
    var name: [Label.room]u8 = @splat('x');
    d.m.settle(.in, &.{ found(900, 0, &name), found(901, 0, &name) });
}
test "one device leads until it is silent or another one starts" {
    const d = try Desk.init();
    defer d.deinit();
    const lead = &d.m.lead;
    const second: u64 = @intFromFloat(Midi.second());
    const pulses = &d.engine.pulses;
    var time: u64 = 100 * second;
    try equal(Midi.nobody, lead.load(.monotonic));
    d.m.shift(.in, 2, 25);
    // Both tick. The first one counts.
    for (0..10) |_| {
        time += second / 48;
        d.m.parse(1, time, &.{0xf8});
        d.m.parse(2, time + 5, &.{0xf8});
    }
    try equal(1, lead.load(.monotonic));
    try equal(10, d.m.ticks.load(.monotonic));
    for (0..10) |_| try equal(.tick, pulses.pop().?.what);
    try equal(null, pulses.pop());
    try equal(0, d.engine.nudge.load(.monotonic));
    // The other one starts while this one stands still.
    d.m.parse(2, time + 10, &.{ 0xf2, 16, 1, 0xfb });
    try equal(2, lead.load(.monotonic));
    try equal(25, d.engine.nudge.load(.monotonic));
    try equal(.go_on, pulses.pop().?.what);
    // While it plays, nobody else can start.
    d.m.parse(1, time + 20, &.{ 0xfa, 0xf8, 0xfc });
    try equal(2, lead.load(.monotonic));
    try equal(null, pulses.pop());
    d.m.parse(2, time + 30, &.{0xfc});
    try equal(.halt, pulses.pop().?.what);
    // It goes away, and the first one leads again.
    d.m.parse(1, time + 2 * second, &.{0xf8});
    try equal(1, lead.load(.monotonic));
    _ = pulses.pop();
    // Whose clock does not count is not heard.
    d.m.flip(.in, 1, .sync);
    try equal(Midi.nobody, lead.load(.monotonic));
    d.m.parse(1, time + 4 * second, &.{ 0xfa, 0xf8 });
    try equal(null, pulses.pop());
    // A place in the song is fourteen bits.
    d.m.parse(2, time + 5 * second, &.{ 0xf2, 16, 1 });
    try equal(144, pulses.pop().?.place);
}
test "what is mapped goes to the window, and is not played" {
    const d = try Desk.init();
    defer d.deinit();
    const Rings = struct {
        var count: usize = 0;
        fn ring() void {
            count += 1;
        }
    };
    d.m.bell.store(&Rings.ring, .release);
    const mine = struct {
        fn f(m: *Midi, port: usize, c: Remote.Call) void {
            const k = c.key();
            _ = m.taken[port][c.channel][k / 64].fetchOr(@as(u64, 1) << @intCast(k % 64), .monotonic);
        }
    }.f;
    d.say(1, &.{ 0x90, 60, 100 });
    try d.on(1, 0, 60, 100);
    mine(d.m, 1, .{ .kind = .note, .number = 60, .value = 0 });
    mine(d.m, 1, .{ .kind = .control, .number = 74, .value = 0 });
    mine(d.m, 1, .{ .kind = .bend, .value = 0 });
    // The key was down before, so it has to come up on the track.
    d.say(1, &.{ 0x80, 60, 0 });
    try d.off(1, 0, 60);
    try equal(0, d.m.calls.pop().?.value);
    d.say(1, &.{ 0x90, 60, 80, 0x80, 60, 0, 0xb0, 74, 3, 0xe0, 1, 2, 0x90, 61, 9, 0xb0, 75, 127, 0x91, 60, 5 });
    d.say(2, &.{ 0xb0, 74, 127 });
    try d.on(1, 0, 61, 9);
    try d.move(1, 0, 75, 1);
    try d.on(1, 1, 60, 5);
    try d.move(2, 0, 74, 1);
    try d.nothing();
    for ([_]Remote.Kind{ .note, .note, .control, .bend }, [_]u14{ 80, 0, 3, 257 }) |kind, v| {
        const c = d.m.calls.pop().?;
        try each(.{ kind, v, 1 }, .{ c.kind, c.value, c.port });
    }
    try equal(null, d.m.calls.pop());
    try equal(5, Rings.count);
    // While something is learned, nothing is played, not even a program.
    d.m.learning.store(true, .monotonic);
    d.say(2, &.{ 0x90, 40, 100, 0xc5, 7, 0xb0, 20, 64, 0xb0, 123, 0 });
    try d.nothing();
    for ([_]Remote.Kind{ .note, .program, .control }) |kind| try equal(kind, d.m.calls.pop().?.kind);
    d.m.learning.store(false, .monotonic);
    // With MAP off, it all plays.
    d.m.flip(.in, 1, .remote);
    d.say(1, &.{ 0x90, 60, 80 });
    try d.on(1, 0, 60, 80);
    try equal(null, d.m.calls.pop());
}
test "the switches come back from their file" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const path = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}/Sym/midi.json", .{tmp.sub_path});
    defer alloc.free(path);
    {
        const d = try Desk.init();
        defer d.deinit();
        // There is no file yet, and no folder.
        d.m.remember(std.testing.io, alloc, path);
        d.m.flip(.in, 1, .notes);
        d.m.flip(.in, 2, .sync);
        d.m.flip(.out, 1, .sync);
        d.m.flip(.out, 2, .remote);
        d.m.flip(.out, 0, .notes);
        d.m.shift(.out, 1, -12);
        d.m.takeover = .scale;
        d.m.save();
    }
    const d = try Desk.init();
    defer d.deinit();
    d.m.settle(.in, &.{found(11, 2, "Knobs")});
    d.m.settle(.out, &.{});
    d.m.remember(std.testing.io, alloc, path);
    try equal(.scale, d.m.takeover);
    const in = d.m.slots.getPtr(.in);
    const out = d.m.slots.getPtr(.out);
    try equal(3, in.count);
    try equal(Midi.Use{ .sync = true, .remote = true }, in.items[1].use);
    try equal(Midi.Use{ .notes = true, .remote = true }, in.items[2].use);
    try equal(Midi.Use{}, out.items[0].use);
    try equal(Midi.Use{ .sync = true }, out.items[1].use);
    try equal(-12, out.items[1].offset);
    // Nothing is there that would want a clock.
    try expect(!d.engine.ticking.load(.monotonic));
    d.m.settle(.out, &.{found(20, 3, "Keys")});
    d.m.tell();
    try expect(d.engine.ticking.load(.monotonic) and d.engine.recall.load(.monotonic) and !d.engine.sending.load(.monotonic));
    // A damaged file changes nothing.
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "Sym/midi.json", .data = "{\"inputs\": [{\"name\": 7}]}" });
    d.m.remember(std.testing.io, alloc, path);
    try equal(Midi.Use{ .sync = true }, out.items[1].use);
}
test "a device only hears the end of what it has begun" {
    var x = Midi.Mouth{ .endpoint = 1, .use = .{ .notes = true, .sync = true } };
    try expect(!Midi.take(&x, .{ 0x82, 60, 0 }));
    try expect(Midi.take(&x, .{ 0x92, 60, 90 }));
    try expect(!Midi.take(&x, .{ 0x83, 60, 0 }));
    try expect(Midi.take(&x, .{ 0x82, 60, 0 }));
    try expect(!Midi.take(&x, .{ 0x82, 60, 0 }));
    try expect(Midi.take(&x, .{ 0xe4, 0, 64 }));
    try equal(1 << 4, x.moved);
    // The clock: a stop only after a start, and nobody is told twice where the
    // song is.
    try expect(Midi.goes(&x, &.{ .time = 1, .message = .{ 0xf8, 0, 0 } }));
    try expect(!Midi.goes(&x, &.{ .time = 1, .message = .{ 0xfc, 0, 0 } }));
    try expect(Midi.goes(&x, &.{ .time = 1, .message = .{ 0xfb, 0, 0 }, .late = true }));
    try expect(!Midi.goes(&x, &.{ .time = 1, .message = .{ 0xf2, 0, 0 }, .late = true }));
    try expect(Midi.goes(&x, &.{ .time = 1, .message = .{ 0xfc, 0, 0 } }));
    x.use = .{};
    try expect(!Midi.take(&x, .{ 0x90, 60, 90 }));
    try expect(!Midi.goes(&x, &.{ .time = 1, .message = .{ 0xf8, 0, 0 } }));
}
fn control(port: u8, end: u32, time: u64, bytes: []const u8) Engine.Control {
    var c = Engine.Control{ .port = port, .endpoint = end, .time = time, .bytes = undefined, .len = @intCast(bytes.len) };
    @memcpy(c.bytes[0..bytes.len], bytes);
    return c;
}
test "MIDI Control keeps each CC, pair, NRPN and SysEx whole and leaves notes alone" {
    const d = try Desk.init();
    defer d.deinit();
    const m = d.m;
    try expect(m.claim(1 << Desk.keys));
    var mouths: [Midi.most]Midi.Mouth = @splat(.{});
    const x = &mouths[Desk.keys];
    x.endpoint = m.endpoint(Desk.keys);
    x.held[5] = 1 << 64;
    x.moved = 1 << 3;
    x.due[5] = 60;
    x.busy = 50;
    // Neither output has NOTES or MAP on. One has a Hardware Synth route.
    const y = &mouths[Desk.knobs];
    y.endpoint = m.endpoint(Desk.knobs);
    y.busy = 30;
    const cc = [_]u8{ 0xb3, 74, 127 };
    const pair = [_]u8{ 0xb3, 9, 13, 0xb3, 41, 23 };
    const nrpn = [_]u8{ 0xb3, 99, 7, 0xb3, 98, 127, 0xb3, 6, 1, 0xb3, 38, 0 };
    var sysex: [96]u8 = @splat(17);
    sysex[0..2].* = .{ 0xf0, 0x7d };
    sysex[sysex.len - 1] = 0xf7;
    const packets = [_]Engine.Control{
        control(Desk.keys, 20, 0, &cc),
        control(Desk.knobs, 21, 15, &pair),
        control(Desk.keys, 20, 80, &nrpn),
        control(Desk.keys, 20, 70, &sysex),
        control(Desk.knobs, 21, 0, &cc),
    };
    for (&packets) |*c| try expect(d.engine.controls.push(c.*));
    const wire = struct {
        fn ticks(n: f64) u64 {
            return @intFromFloat(n / 3125 * Midi.second());
        }
    }.ticks;
    for (&packets, [_]u64{ 60, 30, 60 + wire(3), 60 + wire(3) + wire(12), 30 + wire(6) }, 0..) |*c, time, i| {
        const sent = m.nextControl(&mouths, if (i == 4) 40 else 10) orelse return error.Silent;
        try each(.{ c.port, c.endpoint, time }, .{ sent.port, sent.endpoint, sent.time });
        try std.testing.expectEqualSlices(u8, c.bytes[0..c.len], sent.bytes[0..sent.len]);
    }
    try expect(m.nextControl(&mouths, 0) == null);
    try equal(1 << Desk.keys, m.claimed);
    try equal(1 << 64, x.held[5]);
    try equal(1 << 3, x.moved);
    try equal(60, x.due[5]);
    try equal(0, y.moved);
}
test "MIDI Control discards stale destinations and invalid packets before scheduling" {
    const d = try Desk.init();
    defer d.deinit();
    const m = d.m;
    var mouths: [Midi.most]Midi.Mouth = @splat(.{});
    const x = &mouths[Desk.keys];
    x.endpoint = m.endpoint(Desk.keys);
    const cc = [_]u8{ 0xb1, 11, 9 };
    try expect(d.engine.controls.push(control(Desk.keys, 20, 200, &cc)));
    m.settle(.out, &.{});
    m.tell();
    try equal(0, m.endpoint(Desk.keys));
    try expect(m.nextControl(&mouths, 0) == null);
    try expect(d.engine.controls.empty());

    // A new endpoint was published while the worker was busy on the old one.
    m.settle(.out, &.{found(42, 3, "Keys")});
    m.tell();
    try equal(42, m.endpoint(Desk.keys));
    try equal(0, m.endpoint(Midi.nobody));
    try expect(d.engine.controls.push(control(Desk.keys, 20, 200, &cc)));
    try expect(d.engine.controls.push(control(Desk.keys, 42, 80, &cc)));
    try expect(m.nextControl(&mouths, 0) == null);
    x.* = .{ .endpoint = 42, .queued = 90 };
    const sent = m.nextControl(&mouths, 0) orelse return error.Silent;
    try each(.{ 42, 90 }, .{ sent.endpoint, sent.time });
    try expect(d.engine.controls.empty());

    try expect(d.engine.controls.push(control(Midi.nobody, 42, 200, &cc)));
    try expect(d.engine.controls.push(control(Desk.keys, 0, 200, &cc)));
    var too_long = control(Desk.keys, 42, 200, &cc);
    too_long.len = 255;
    try expect(d.engine.controls.push(too_long));
    for ([_][]const u8{
        &.{},                   &.{ 0x91, 65, 90 },            &.{ 0xb1, 123, 0 }, &.{ 0xb1, 3, 128 },
        &.{ 0xb1, 3, 1, 0xb1 }, &.{ 0xb1, 3, 1, 0x91, 65, 1 }, &.{ 0xf0, 1, 2 },   &.{ 0xf0, 0x7d, 0x90, 0xf7 },
    }) |bytes| try expect(d.engine.controls.push(control(Desk.keys, 42, 200, bytes)));
    try expect(m.nextControl(&mouths, 0) == null);
    try expect(d.engine.controls.empty());
    try equal(90, x.queued);
}
test "two programs play and lead each other through their ports" {
    var engines: [2]*Engine = undefined;
    for (&engines) |*e| {
        e.* = try alloc.create(Engine);
        e.*.* = .{ .alloc = alloc, .rate = 48000 };
    }
    defer for (engines) |e| {
        e.deinit();
        alloc.destroy(e);
    };
    // Without a MIDI server there is nothing to test.
    const a = Midi.open(alloc, engines[0]) catch return error.SkipZigTest;
    defer a.close(alloc);
    const b = Midi.open(alloc, engines[1]) catch return error.SkipZigTest;
    defer b.close(alloc);
    // Only between the two, whatever else is plugged in here.
    for (b.slots.getPtr(.in).slice(), 0..) |*s, i| if (s.endpoint != a.source) {
        for ([_]Midi.What{ .notes, .sync, .remote }) |what| b.flip(.in, i, what);
    };
    const port = for (b.slots.getPtr(.in).slice(), 0..) |*s, i| {
        if (s.endpoint == a.source) break i;
    } else return error.SkipZigTest;
    a.flip(.out, Midi.own, .sync);
    a.shift(.out, Midi.own, 20);
    const at = Midi.now() + @as(u64, @intFromFloat(0.05 * Midi.second()));
    const says = [_][3]u8{ .{ 0x93, 61, 77 }, .{ 0xfa, 0, 0 }, .{ 0xf8, 0, 0 }, .{ 0x83, 61, 0 }, .{ 0xf8, 0, 0 } };
    for (says, 0..) |x, i| try expect(engines[0].outbox.push(.{ .time = at + 1000 * i, .message = x }));
    a.wake();
    var heard: std.ArrayList(Engine.Played) = .empty;
    defer heard.deinit(alloc);
    var pulses: std.ArrayList(Follower.Pulse) = .empty;
    defer pulses.deinit(alloc);
    const tries = 400;
    for (0..tries) |_| {
        while (engines[1].inbox.pop()) |p| if (p.pitch == 61) try heard.append(alloc, p);
        while (engines[1].pulses.pop()) |p| try pulses.append(alloc, p);
        if (heard.items.len > 1 and pulses.items.len > 2) break;
        try std.testing.io.sleep(.fromMilliseconds(5), .awake);
    }
    try equal(2, heard.items.len);
    try expect(heard.items[0].on and heard.items[0].velocity == 77 and heard.items[0].channel == 3 and heard.items[0].port == port and !heard.items[1].on);
    for ([_]@FieldType(Follower.Pulse, "what"){ .start, .tick, .tick }, pulses.items) |want, p| try equal(want, p.what);
    // All of them come when they were meant to come, twenty milliseconds later.
    const later: f64 = 0.02 * Midi.second();
    for ([_]u64{ heard.items[0].time, pulses.items[0].time, pulses.items[1].time, heard.items[1].time, pulses.items[2].time }, 0..) |t, i| try std.testing.expectApproxEqAbs(@as(f64, @floatFromInt(at + 1000 * i)) + later, @as(f64, @floatFromInt(t)), 2);
    // A Hardware Synth has the device to itself, and gets there at its own time.
    try expect(a.claim(1 << Midi.own));
    const soon = Midi.now() + @as(u64, @intFromFloat(0.05 * Midi.second()));
    try expect(engines[0].outbox.push(.{ .time = soon + 5000, .message = .{ 0x90, 61, 50 } }));
    for ([_][3]u8{ .{ 0x95, 61, 88 }, .{ 0x85, 61, 0 }, .{ 0x96, 61, 99 } }, 0..) |x, i| try expect(engines[0].outbox.push(.{ .time = soon + 1000 * i, .message = x, .to = Midi.own }));
    a.wake();
    heard.clearRetainingCapacity();
    for (0..tries) |_| {
        while (engines[1].inbox.pop()) |p| if (p.pitch == 61) try heard.append(alloc, p);
        if (heard.items.len > 2) break;
        try std.testing.io.sleep(.fromMilliseconds(5), .awake);
    }
    try equal(3, heard.items.len);
    for (heard.items, [_]u4{ 5, 5, 6 }, [_]bool{ true, false, true }, 0..) |p, channel, on, i| {
        try each(.{ channel, on }, .{ p.channel, p.on });
        try std.testing.expectApproxEqAbs(@as(f64, @floatFromInt(soon + 1000 * i)), @as(f64, @floatFromInt(p.time)), 2);
    }
    // One attack has already arrived. The other is still in the queue
    // when the audio thread reports that its release was dropped.
    try expect(engines[0].outbox.push(.{ .time = 0, .message = .{ 0x97, 62, 99 }, .to = Midi.own }));
    engines[0].lost.store(true, .release);
    a.wake();
    heard.clearRetainingCapacity();
    for (0..tries) |_| {
        while (engines[1].inbox.pop()) |p| if (p.pitch == 61 or p.pitch == 62) try heard.append(alloc, p);
        if (heard.items.len == 3) break;
        try std.testing.io.sleep(.fromMilliseconds(5), .awake);
    }
    try equal(3, heard.items.len);
    for (heard.items, [_]u4{ 7, 6, 7 }, [_]bool{ true, false, false }) |p, channel, on| {
        try each(.{ channel, on }, .{ p.channel, p.on });
    }
    // A control can share the Hardware Synth output. All four parts of an
    // NRPN reach the other program in order with one timestamp.
    const nrpn = [_]u8{ 0xb3, 99, 7, 0xb3, 98, 127, 0xb3, 6, 1, 0xb3, 38, 0 };
    b.watched.store(@intCast(port), .monotonic);
    try expect(engines[0].controls.push(control(Midi.own, a.source, 0, &nrpn)));
    a.wake();
    var got: usize = 0;
    var when: u64 = 0;
    for (0..tries) |_| {
        while (b.heard.pop()) |h| {
            if (h.port != port) continue;
            if (got == 0) when = h.time;
            try equal(when, h.time);
            try expect(got < nrpn.len);
            try equal(nrpn[got..][0..3].*, h.message);
            got += 3;
        }
        if (got == nrpn.len) break;
        try std.testing.io.sleep(.fromMilliseconds(5), .awake);
    }
    try equal(nrpn.len, got);
}
test "long data arrives whole, over several packets and with a clock in it" {
    const d = try Desk.init();
    defer d.deinit();
    const m = d.m;
    var room: [Midi.longest]u8 = undefined;
    d.say(1, &.{ 0x90, 60, 100, 0xf0, 0x7e, 1 });
    // Another device goes its own way in the meantime.
    d.say(2, &.{ 0xf0, 9, 0xf7 });
    d.say(1, &.{ 2, 0xf8, 3 });
    d.say(1, &.{ 0xf7, 0x80, 60, 0 });
    for ([_]u8{ 2, 1 }, [_][]const u8{ &.{ 0xf0, 9, 0xf7 }, &.{ 0xf0, 0x7e, 1, 2, 3, 0xf7 } }) |port, want| {
        const h = m.heard.pop().?;
        try equal(port, h.port);
        try std.testing.expectEqualSlices(u8, want, m.fetch(&h, &room));
    }
    try d.on(1, 0, 60, 100);
    try d.off(1, 0, 60);
    try equal(1, m.ticks.load(.monotonic));
    // One that breaks off is forgotten, and what broke it off counts.
    d.say(1, &.{ 0xf0, 1, 2, 0x90, 61, 5, 7, 8, 0xf7 });
    try d.on(1, 0, 61, 5);
    try equal(null, m.heard.pop());
    // Too much is as good as nothing, and the next one is whole again.
    d.say(1, &.{0xf0});
    for (0..Midi.longest / 64) |_| d.say(1, &@as([64]u8, @splat(5)));
    d.say(1, &.{0xf7});
    d.say(1, &.{ 0xf0, 4, 5, 6, 0xf7 });
    const h = m.heard.pop().?;
    try std.testing.expectEqualSlices(u8, &.{ 0xf0, 4 }, m.fetch(&h, room[0..2]));
    try equal(null, m.heard.pop());
    try d.nothing();
    // Everything else is only told if somebody wants to see it.
    m.watched.store(2, .monotonic);
    d.say(1, &.{ 0x90, 60, 1 });
    d.say(2, &.{ 0xb0, 7, 1, 0xf8 });
    try equal([3]u8{ 0xb0, 7, 1 }, m.heard.pop().?.message);
    try equal(null, m.heard.pop());
}
test "packets of the system are read as they lie on ARM and on Intel" {
    const d = try Desk.init();
    defer d.deinit();
    // Three packets of an odd length: a key down, the wheel, and the key up.
    const parts = [_][]const u8{ &.{ 0x90, 60, 100 }, &.{ 0xb0, 1, 127 }, &.{ 0x80, 60, 0 } };
    for ([_]usize{ 4, 1 }) |step| {
        var list: [64]u8 align(4) = @splat(0xf7);
        std.mem.writeInt(u32, list[0..4], parts.len, .little);
        var at: usize = 4;
        for (parts) |bytes| {
            std.mem.writeInt(u64, list[at..][0..8], 1000, .little);
            std.mem.writeInt(u16, list[at + 8 ..][0..2], @intCast(bytes.len), .little);
            @memcpy(list[at + 10 ..][0..bytes.len], bytes);
            at = std.mem.alignForward(usize, at + 10 + bytes.len, step);
        }
        try equal(@as(usize, if (step == 4) 52 else 43), at);
        d.m.walk(&list, 1, step);
        try d.on(1, 0, 60, 100);
        try d.move(1, 0, midi.modulation, 1);
        try d.off(1, 0, 60);
        try d.nothing();
    }
    try equal(@as(usize, if (@import("builtin").cpu.arch == .aarch64) 4 else 1), Midi.packet_step);
}
test "messages to a device keep their order, whether they are short or long" {
    const d = try Desk.init();
    defer d.deinit();
    const m = d.m;
    const long: [1000]u8 = @splat(1);
    try expect(m.send(1, &.{ 0xf0, 1, 2, 0xf7 }, true) and m.light(1, .{ 0x90, 1, 2 }) and m.send(1, &.{ 0xc0, 5 }, false) and m.send(1, &.{}, false));
    var want = [_]Midi.Light{ .{ .port = 1, .long = 4, .firm = true }, .{ .port = 1, .message = .{ 0x90, 1, 2 } }, .{ .port = 1, .message = .{ 0xc0, 5, 0 } } };
    for (&want) |*x| try equal(x.*, m.lights.pop().?);
    try equal(null, m.lights.pop());
    var four: [4]u8 = undefined;
    m.letters.pop(&four);
    try equal([4]u8{ 0xf0, 1, 2, 0xf7 }, four);
    // What finds no room says so, and leaves nothing behind.
    var n: usize = 0;
    while (m.send(1, &long, false)) n += 1;
    try equal((1 << 17) / 1000, n);
    while (m.lights.pop()) |l| m.letters.skip(l.long);
    n = 0;
    while (m.send(1, &.{ 1, 2, 3, 4 }, false)) n += 1;
    try equal(1024, n);
}
test "pads can be keys, and two of them the same one" {
    const d = try Desk.init();
    defer d.deinit();
    const m = d.m;
    const pad = struct {
        fn f(x: *Midi, number: u7, to: ?u7, channel: u4) void {
            x.pads[2][5][number].store(if (to) |p| @bitCast(Midi.Pad{ .pitch = p, .channel = channel, .on = true }) else 0, .monotonic);
        }
    }.f;
    pad(m, 11, 60, 0);
    pad(m, 12, 60, 0);
    pad(m, 13, 40, 9);
    // This also works for a device whose keys play nothing by themselves.
    m.flip(.in, 2, .notes);
    d.say(2, &.{ 0x95, 11, 90, 0x95, 14, 1, 0x95, 13, 70, 0xa5, 11, 127 });
    try d.on(2, 0, 60, 90);
    try d.on(2, 9, 40, 70);
    const pressed = d.engine.inbox.pop().?;
    try each(.{ 60, midi.pressure }, .{ pressed.move.?.pitch.?, pressed.move.?.number });
    // The second pad strikes it anew, and it ends with the last one.
    d.say(2, &.{ 0x95, 12, 50 });
    try d.off(2, 0, 60);
    try d.on(2, 0, 60, 50);
    d.say(2, &.{ 0x85, 11, 0 });
    try d.nothing();
    // It is another key by now, but what it began has to end.
    pad(m, 12, 72, 0);
    pad(m, 13, null, 0);
    d.say(2, &.{ 0x95, 12, 0, 0x85, 13, 0 });
    try d.off(2, 0, 60);
    try d.off(2, 9, 40);
    try d.nothing();
    d.say(2, &.{ 0x95, 12, 5, 0x95, 13, 5 });
    try d.on(2, 0, 72, 5);
    try d.nothing();
    // The device is gone, and so is what it holds.
    // The pressure goes back first.
    m.settle(.in, &.{found(10, 1, "Keys")});
    var ends: usize = 0;
    while (d.engine.inbox.pop()) |p| if (p.move) |x| try equal(0, x.value) else {
        try expect(!p.on and p.pitch == 72 and p.channel == 0);
        ends += 1;
    };
    try equal(1, ends);
}

test "Push 1 Note Repeat routes only playable pads and releases on CC, page and disconnect" {
    const d = try Desk.init();
    defer d.deinit();
    const Patch = @import("../rack/patch.zig");
    const sig = @import("../rack/signal.zig");
    var patch = Patch{ .alloc = alloc, .rate = 48000 };
    defer patch.deinit();
    const track = try patch.add(.track);
    _ = try patch.add(.out);
    try d.engine.publish(&patch);
    d.engine.tempo.store(120, .release);
    var frames: [6000]sig.Pair = undefined;
    const notes = &track.out[0].notes;
    const m = d.m;
    const port = 2;
    m.slots.getPtr(.in).items[port].use.remote = true;
    m.tell();
    for (&m.taken[port][0]) |*bits| bits.store(~@as(u64, 0), .monotonic);
    m.pad_pages[port].store(@bitCast(Midi.PadPages{ .note = 51, .session = 52 }), .release);
    m.pad_modifiers[port].store(49, .monotonic);
    m.pads[port][0][36].store(@bitCast(Midi.Pad{ .on = true, .pitch = 40, .velocity = 110, .editable = true, .page_key = true }), .monotonic);
    for (0..3) |stop| {
        d.say(port, &.{ 0xb0, 50, 127, 0xb0, 50, 0, 0xb0, 56, 127 });
        m.padRepeat(port, 240);
        // Select+pad does not start a roll, even within one packet.
        d.say(port, &.{ 0xb0, 48, 127, 0x90, 36, 101, 0x80, 36, 0, 0xb0, 48, 0 });
        try d.nothing();
        d.say(port, &.{ 0x90, 36, 101 });
        d.engine.render(&frames);
        try equal(1, track.state.track.down);
        d.engine.render(frames[0..64]);
        try equal(2, notes.count);
        try expect(!notes.items[0].on and notes.items[1].on);
        try equal(0, notes.items[1].frame);
        try equal(40, notes.items[1].pitch);
        try equal(110, notes.items[1].velocity);
        switch (stop) {
            0 => d.say(port, &.{ 0xb0, 56, 0 }),
            1 => d.say(port, &.{ 0xb0, 51, 127, 0xb0, 51, 0 }),
            else => m.quiet(port),
        }
        d.engine.render(frames[0..64]);
        try equal(0, track.state.track.down);
        try equal(0, d.engine.pad_repeat.count);
        d.say(port, &.{ 0x80, 36, 0 });
        d.engine.render(&frames);
        try equal(0, track.state.track.down);
    }
}

test "MPE parser keeps the release velocity of an explicit note off" {
    const d = try Desk.init();
    defer d.deinit();
    d.say(1, &.{ 0x99, 63, 110, 0x89, 63, 45 });
    try d.on(1, 9, 63, 110);
    const release = d.engine.inbox.pop() orelse return error.Nothing;
    try expect(!release.on);
    try equal(45, release.velocity);
    try equal(9, release.channel);
}

test "time code from a device starts the song, and its silence stops it" {
    const desk = try Desk.init();
    defer desk.deinit();
    const m = desk.m;
    const engine = desk.engine;
    engine.tempo.store(120, .release);
    const second = Midi.second();
    var at: u64 = @intFromFloat(second);
    // Two sets of eight, which say that one second has passed since the hour.
    for (0..16) |k| {
        const piece: u8 = @intCast(k % 8);
        const value: u8 = switch (piece) {
            0 => @intCast(k / 8 * 2),
            2 => 1,
            7 => 3 << 1,
            else => 0,
        };
        m.parse(Desk.keys, at, &.{ 0xf1, piece << 4 | value });
        at += @intFromFloat(second / 120);
    }
    try std.testing.expectEqual(Desk.keys, m.lead.load(.monotonic));
    try std.testing.expectEqual(.place, engine.pulses.pop().?.what);
    try std.testing.expectEqual(.go_on, engine.pulses.pop().?.what);
    while (engine.pulses.pop()) |_| {}
    m.watch(at + @as(u64, @intFromFloat(second / 2)));
    try std.testing.expectEqual(.halt, engine.pulses.pop().?.what);
}

test "time code finds its place in a song whose tempo changes" {
    const desk = try Desk.init();
    defer desk.deinit();
    const m = desk.m;
    const engine = desk.engine;
    engine.tempo.store(120, .release);
    // One bar at 120 takes two seconds, and after it the song goes twice as fast.
    m.chart(&.{.{ .at = 3840, .bpm = 240 }});
    const second = Midi.second();
    const at: u64 = @intFromFloat(second);
    // Three seconds after the hour: a bar and a whole bar more, 32 sixteenths.
    m.parse(Desk.keys, at, &.{ 0xf0, 0x7f, 0x7f, 1, 1, 3 << 5 | 1, 0, 3, 0, 0xf7 });
    const p = engine.pulses.pop() orelse return error.Nothing;
    try std.testing.expectEqual(.place, p.what);
    try std.testing.expectEqual(32, p.place);
}
