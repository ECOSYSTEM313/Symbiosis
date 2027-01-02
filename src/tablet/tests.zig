//! A tablet with a song, a computer with another one, and the loopback between them.
const std = @import("std");
const control = @import("control");
const Tablet = @import("tablet.zig");
const Nearby = @import("../app/nearby.zig");
const Session = @import("../app/session.zig");
const Panel = @import("../performance/panel.zig");
const Control = @import("../performance/control.zig");
const Network = control.Network;
const alloc = std.testing.allocator;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const w = 1024;
const h = 768;
const id = 0x7ab1e7;
const code: control.Seal.Code = "TAB1ETC0DE12".*;

const Desk = struct {
    t: *Tablet,
    pixels: []u32,
    /// The song of the computer.
    s: *Session,
    n: Nearby,

    fn init(d: *Desk) !void {
        d.t = try .create(alloc, 48000, .{ .name = "Pad", .id = id, .code = code, .port = 0, .broadcast = false, .bonjour = false });
        errdefer d.t.destroy();
        d.pixels = try alloc.alloc(u32, w * h);
        errdefer alloc.free(d.pixels);
        d.s = try Session.create(alloc, 48000);
        d.n = .{ .alloc = alloc, .name = "Studio Mac", .options = .{ .port = 0, .broadcast = false } };
        d.t.paint(w, h, d.pixels);
    }
    fn deinit(d: *Desk) void {
        d.n.close(d.s);
        d.s.destroy();
        alloc.free(d.pixels);
        d.t.destroy();
    }
    /// The computer chooses the tablet in its list.
    fn connect(d: *Desk) !void {
        return d.connectAt(0);
    }
    fn connectAt(d: *Desk, comptime index: usize) !void {
        try d.n.setNetwork(true);
        d.n.network.?.sight(.{ .id = id, .data = .{ .ip = .{ 127, 0, 0, 1 }, .port = 0 }, .control = d.t.station.?.port });
        try d.n.connect(&.{ .network = id }, &.from("Pad"));
        try d.n.pair(id, &control.Seal.show(code));
        try d.until(struct {
            fn f(x: *Desk) bool {
                const device = x.t.device(index) orelse return false;
                return device.state.song.channel != 0 and device.host.len > 0;
            }
        }.f);
    }
    fn round(d: *Desk) void {
        // It stays in the list for as long as this test wants.
        if (d.n.network) |x| x.sight(.{ .id = id, .data = .{ .ip = .{ 127, 0, 0, 1 }, .port = 0 }, .control = d.t.station.?.port });
        _ = d.t.tick(Network.now());
        _ = d.n.hear(d.s, false);
        _ = std.c.nanosleep(&.{ .sec = 0, .nsec = std.time.ns_per_ms }, null);
    }
    fn until(d: *Desk, comptime yes: fn (*Desk) bool) !void {
        for (0..3000) |_| {
            if (yes(d)) return;
            d.round();
        }
        return error.TookTooLong;
    }
    fn settle(d: *Desk) void {
        for (0..30) |_| d.round();
    }
    fn down(d: *Desk, finger: usize, at: [2]u32) void {
        d.t.touch(finger, at[0], at[1], .down, Network.now());
    }
    fn up(d: *Desk, finger: usize) void {
        d.t.touch(finger, 0, 0, .up, Network.now());
    }
    fn tap(d: *Desk, at: [2]u32) void {
        d.down(99, at);
        d.up(99);
    }
};
/// Places on the glass, as somebody sees them.
const bar = 30;
const keys = [2]u32{ w - 20, bar };
fn tab(i: u32) [2]u32 {
    return .{ 60 + i * 400, bar };
}
const transport = struct {
    const play = [2]u32{ 440, 100 };
    const stop = [2]u32{ 660, 100 };
};
fn whiteKey(i: u32) [2]u32 {
    return .{ 10 + (w - 20) * i / 14 + 35, h - 40 };
}
fn notes(s: *Session, to: []u8) []const u8 {
    var n: usize = 0;
    while (s.engine.inbox.pop()) |p| if (p.move == null and n < to.len) {
        to[n] = @as(u8, p.pitch) | (if (p.on) @as(u8, 0) else 128);
        n += 1;
    };
    return to[0..n];
}

test "chords on the large keyboard, sliding fingers, and two of them on one key" {
    const t = try Tablet.create(alloc, 48000, null);
    defer t.destroy();
    const pixels = try alloc.alloc(u32, w * h);
    defer alloc.free(pixels);
    // Without a picture there is nothing to touch.
    t.touch(1, 5, 5, .down, 1);
    try equal(0, t.fingers[0].id);
    t.paint(w, h, pixels);
    t.touch(1, keys[0], keys[1], .down, 1);
    t.touch(1, 0, 0, .up, 2);
    try expect(t.keys);
    t.paint(w, h, pixels);
    for ([_]u32{ 0, 2, 4 }, 1..) |k, finger| t.touch(finger, whiteKey(k)[0], whiteKey(k)[1], .down, 3);
    var buf: [32]u8 = undefined;
    try std.testing.expectEqualSlices(u8, &.{ 48, 52, 55 }, notes(t.session, &buf));
    t.touch(9, whiteKey(0)[0], h / 2, .down, 4);
    t.touch(1, 0, 0, .up, 5);
    try equal(0, notes(t.session, &buf).len);
    t.touch(3, whiteKey(5)[0], whiteKey(5)[1], .move, 6);
    try std.testing.expectEqualSlices(u8, &.{ 55 | 128, 57 }, notes(t.session, &buf));
    t.release(7);
    const all = notes(t.session, &buf);
    try equal(3, all.len);
    for (all) |x| try expect(x & 128 != 0);
    for (t.fingers) |f| try equal(0, f.id);
}

test "tablet pointer cancellation survives a collapsed window and reused touch IDs" {
    const t = try Tablet.create(alloc, 48000, null);
    defer t.destroy();
    const pixels = try alloc.alloc(u32, w * h);
    defer alloc.free(pixels);
    t.paint(w, h, pixels);
    // A system gesture just above the surface cannot toggle the keyboard.
    t.pointer(1, w - 20, -0.1, .down, 1);
    t.pointer(2, w, bar, .down, 1);
    t.pointer(3, std.math.nan(f64), bar, .down, 1);
    try expect(!t.keys);
    for (t.fingers) |f| try equal(0, f.id);
    t.keys = true;
    t.paint(w, h, pixels);
    var buf: [16]u8 = undefined;
    const x: f64 = @floatFromInt(whiteKey(0)[0]);
    t.pointer(1, x + 0.25, h - 40, .down, 2);
    t.pointer(2, x, h - 40, .down, 2);
    t.pointer(1, std.math.nan(f64), 0, .cancel, 3);
    try std.testing.expectEqualSlices(u8, &.{48}, notes(t.session, &buf));
    t.paint(0, 0, &.{});
    t.pointer(2, -300, -300, .up, 4);
    try std.testing.expectEqualSlices(u8, &.{48 | 128}, notes(t.session, &buf));
    t.paint(w, h, pixels);
    t.pointer(1, x, h - 40, .down, 5);
    t.pointer(1, @floatFromInt(whiteKey(2)[0]), h - 40, .down, 6);
    t.paint(w, h, pixels);
    try expect(!t.dirty);
    t.release(7);
    t.release(8);
    try expect(t.dirty);
    try std.testing.expectEqualSlices(u8, &.{ 48, 48 | 128, 52, 52 | 128 }, notes(t.session, &buf));
    for (t.fingers) |f| try equal(0, f.id);
}

test "tablet holds the same key independently on two paired computers" {
    var first: Desk = undefined;
    try first.init();
    defer first.deinit();
    try first.connect();
    const t = first.t;
    t.keys = true;
    t.keys_here = false;
    t.show(.{ .there = 0 });
    first.down(1, whiteKey(0));
    first.settle();
    var buf: [16]u8 = undefined;
    try std.testing.expectEqualSlices(u8, &.{48}, notes(first.s, &buf));

    // Connecting another computer must leave the first one's held note intact.
    var second = Desk{
        .t = t,
        .pixels = first.pixels,
        .s = try Session.create(alloc, 48000),
        .n = .{ .alloc = alloc, .name = "Studio B", .options = .{ .port = 0, .broadcast = false } },
    };
    defer second.s.destroy();
    defer second.n.close(second.s);
    try second.connectAt(1);
    t.show(.{ .there = 1 });
    second.down(2, whiteKey(0));
    second.settle();
    try std.testing.expectEqualSlices(u8, &.{48}, notes(second.s, &buf));
    first.up(1);
    first.settle();
    try std.testing.expectEqualSlices(u8, &.{48 | 128}, notes(first.s, &buf));
    second.settle();
    try equal(0, notes(second.s, &buf).len);
    t.release(Network.now());
    second.settle();
    try std.testing.expectEqualSlices(u8, &.{48 | 128}, notes(second.s, &buf));
}

test "what is played on the tablet is heard there" {
    const t = try Tablet.create(alloc, 48000, null);
    defer t.destroy();
    const pixels = try alloc.alloc(u32, w * h);
    defer alloc.free(pixels);
    t.paint(w, h, pixels);
    t.touch(1, transport.play[0], transport.play[1], .down, 1);
    t.touch(1, 0, 0, .up, 1);
    var out: [2 * 441]f32 = undefined;
    var peak: f32 = 0;
    for (0..100) |i| {
        t.render(&out, 1_000_000 * i, 256);
        for (out) |x| {
            try expect(std.math.isFinite(x) and @abs(x) <= 1);
            peak = @max(peak, @abs(x));
        }
    }
    try expect(peak > 0.02);
    try expect(t.tick(200_000_000) and t.last.playing and t.last.peak > 0);
}

test "the tablet takes over the song of a computer, and its own plays on" {
    var d: Desk = undefined;
    try d.init();
    defer d.deinit();
    try d.connect();
    const t = d.t;
    try std.testing.expectEqualStrings("Studio Mac", t.title(0));
    // Its own song first.
    d.tap(transport.play);
    d.settle();
    try expect(t.session.engine.playing.load(.monotonic) and !d.s.engine.playing.load(.monotonic));
    // Now that of the computer.
    d.tap(tab(1));
    try expect(t.where == .there);
    d.tap(transport.play);
    try d.until(struct {
        fn f(x: *Desk) bool {
            return x.s.engine.playing.load(.monotonic) and x.t.view(x.t.where).playing;
        }
    }.f);
    d.tap(transport.stop);
    try d.until(struct {
        fn f(x: *Desk) bool {
            return !x.s.engine.playing.load(.monotonic);
        }
    }.f);
    try expect(t.session.engine.playing.load(.monotonic));
    // A fader of the panel moves the one of the computer.
    const mine = t.session.strip().channel.get(0);
    d.down(1, .{ 300, bar + 20 + (h - 59) * 40 / 100 });
    d.settle();
    d.up(1);
    try expect(d.s.strip().channel.get(0) < 60);
    try equal(mine, t.session.strip().channel.get(0));

    // The keyboard stays with the tablet until somebody sends it over as well.
    var buf: [32]u8 = undefined;
    _ = notes(t.session, &buf);
    _ = notes(d.s, &buf);
    d.tap(keys);
    d.down(1, whiteKey(0));
    d.settle();
    d.up(1);
    try equal(2, notes(t.session, &buf).len);
    try equal(0, notes(d.s, &buf).len);
    d.tap(.{ w - 60, 100 });
    try expect(!t.keys_here);
    d.down(1, whiteKey(0));
    d.down(2, whiteKey(2));
    d.settle();
    try std.testing.expectEqualSlices(u8, &.{ 48, 52 }, notes(d.s, &buf));
    try equal(0, notes(t.session, &buf).len);
    // The finger is still down while somebody looks at the tablet again.
    d.tap(tab(0));
    try expect(t.where == .here);
    d.up(1);
    d.settle();
    try std.testing.expectEqualSlices(u8, &.{48 | 128}, notes(d.s, &buf));
    try equal(0, notes(t.session, &buf).len);

    // The computer lets go: its note ends there, and the view comes home.
    d.tap(tab(1));
    d.n.disconnect(&.{ .network = id });
    try d.until(struct {
        fn f(x: *Desk) bool {
            return x.t.device(0) == null;
        }
    }.f);
    try expect(t.where == .here);
    try std.testing.expectEqualSlices(u8, &.{52 | 128}, notes(d.s, &buf));
    // Such a finger plays nobody any more.
    d.t.touch(2, whiteKey(3)[0], whiteKey(3)[1], .move, 1);
    d.up(2);
    try equal(0, notes(t.session, &buf).len);
}

test "every size of glass has room for the bar, the panel and the keyboard" {
    var d: Desk = undefined;
    try d.init();
    defer d.deinit();
    try d.connect();
    for ([_][2]u32{ .{ 2048, 1536 }, .{ 1170, 2532 }, .{ 2360, 1640 }, .{ 844, 390 }, .{ 320, 480 }, .{ 240, 280 }, .{ 100, 100 }, .{ 2400, 1080 } }) |size| {
        const pixels = try alloc.alloc(u32, size[0] * size[1]);
        defer alloc.free(pixels);
        for ([_]bool{ false, true }) |keyboard| for ([_]Tablet.Where{ .here, .{ .there = 0 } }) |where| {
            d.t.keys = keyboard;
            d.t.show(where);
            d.t.paint(size[0], size[1], pixels);
            // Every place can be touched.
            for (0..12) |y| for (0..12) |x| d.tap(.{ @intCast(size[0] * x / 12), @intCast(size[1] * y / 12) });
            d.round();
        };
    }
}

test "the last character of the pairing code stays visible on a narrow screen" {
    var d: Desk = undefined;
    try d.init();
    defer d.deinit();
    for ([_][2]u32{ .{ 240, 280 }, .{ 360, 420 }, .{ 600, 900 }, .{ w, h } }) |size| {
        const area = size[0] * size[1];
        const before = d.pixels[0..area];
        const after = try alloc.alloc(u32, area);
        defer alloc.free(after);
        const last = &d.t.station.?.how.code[code.len - 1];
        last.* = 'A';
        d.t.paint(size[0], size[1], before);
        last.* = 'B';
        d.t.paint(size[0], size[1], after);
        try expect(!std.mem.eql(u32, before, after));
    }
}
