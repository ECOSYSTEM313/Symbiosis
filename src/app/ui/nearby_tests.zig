const std = @import("std");
const Ui = @import("../ui.zig");
const Near = @import("../nearby.zig");
const near_tests = @import("../nearby_tests.zig");
const Midi = @import("../midi.zig");
const Test = @import("tests.zig").Test;
const Desk = @import("map_tests.zig").Desk;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;

fn click(t: Test, p: Ui.Nearby.Press) !void {
    try t.click(.{ .nearby = p });
}

test "NEARBY connects a controller, and what it turns is one step that can be undone" {
    const t = try Test.init();
    defer t.deinit();
    const d = try Desk.init(t);
    defer d.deinit();
    var n = Near{ .alloc = std.testing.allocator, .midi = d.m, .options = .{ .port = 0, .broadcast = false } };
    defer {
        n.close(t.s);
        t.ui.near = null;
    }
    t.ui.near = &n;
    var box = try near_tests.Box.init();
    defer box.deinit();
    try t.click(.midi);
    try click(t, .open);
    try expect(Ui.Nearby.visible(t.ui));
    try t.gone(.{ .nearby = .lead });
    // The test runs without a bundle, so the radio stays untouched.
    try click(t, .scan);
    try expect(n.bluetooth.power == .bare and !n.bluetooth.scanning);
    try click(t, .network);
    try expect(n.network != null);
    try box.announce(n.network.?);
    const key = Near.Key{ .network = near_tests.Box.id };
    t.ui.draw(t.s);
    try click(t, .{ .connect = key });
    // The code that the box shows is typed into the list.
    try expect(t.ui.typing == .pair);
    for (near_tests.Box.typed) |letter| _ = t.ui.key(t.s, letter, .{ .text = &.{letter} });
    _ = t.ui.key(t.s, '\r', .{});
    try box.accept();
    try box.talk(&n, t.s, false);
    try expect(box.device.ready());

    const channel = t.s.strip().channel;
    const was = channel.get(0);
    try expect(box.device.fade(@intCast(t.s.open.strip), 10_000) and box.device.fade(@intCast(t.s.open.strip), 20_000));
    var buf: [256]u8 = undefined;
    const frame = box.device.next(&buf).?;
    try box.send(frame);
    for (0..500) |_| {
        d.tick();
        if (channel.get(0) != was) break;
        _ = std.c.nanosleep(&.{ .sec = 0, .nsec = 1_000_000 }, null);
    }
    try equal(38, channel.get(0));
    t.ui.map.moved.? -= @intFromFloat(Midi.second());
    d.tick();
    try equal(null, t.ui.map.moved);
    t.ui.command(t.s, .undo);
    try equal(was, t.s.strip().channel.get(0));

    // A locked view keeps the connections, and the controller goes on.
    t.ui.view_locked = true;
    t.ui.draw(t.s);
    try click(t, .network);
    try expect(n.network != null);
    t.ui.view_locked = false;
    t.ui.draw(t.s);
    try click(t, .{ .connect = key });
    try equal(0, n.saved_count);
    _ = t.ui.key(t.s, 27, .{});
    try expect(!t.ui.nearby.open);
    try t.click(.{ .nearby = .open });
}

test "FOLLOW and LEAD take the song along and let it go again" {
    const t = try Test.init();
    defer t.deinit();
    const d = try Desk.init(t);
    defer d.deinit();
    var n = Near{ .alloc = std.testing.allocator, .midi = d.m, .options = .{ .port = 0, .broadcast = false } };
    defer {
        n.close(t.s);
        t.ui.near = null;
    }
    t.ui.near = &n;
    try t.click(.midi);
    try click(t, .open);
    try click(t, .network);
    const net = n.network.?;
    _ = std.c.pthread_mutex_lock(&net.mutex);
    net.handle(&.{ .announce = .{ .id = 5, .leads = true, .data = 9, .control = 0, .name = "Other Mac" } }, .{ .ip = .{ 127, 0, 0, 1 }, .port = 9 }, control.Network.now());
    _ = std.c.pthread_mutex_unlock(&net.mutex);
    t.ui.draw(t.s);
    // Another computer is nothing to connect.
    try t.gone(.{ .nearby = .{ .connect = .{ .network = 5 } } });
    const follow = &t.s.engine.follow;
    // The first time, its code is asked for.
    try click(t, .{ .follow = 5 });
    try expect(t.ui.typing == .pair and n.follows == null and !follow.load(.monotonic));
    for (near_tests.Box.typed) |letter| _ = t.ui.key(t.s, letter, .{ .text = &.{letter} });
    _ = t.ui.key(t.s, '\r', .{});
    try expect(follow.load(.monotonic) and n.follows == 5 and d.m.outside_leads.load(.monotonic));
    try click(t, .lead);
    try expect(!follow.load(.monotonic) and n.follows == null and n.leads and !d.m.outside_leads.load(.monotonic));
    try click(t, .{ .follow = 5 });
    try expect(follow.load(.monotonic) and !n.leads and d.m.outside == null);
    try click(t, .{ .follow = 5 });
    try expect(!follow.load(.monotonic) and n.follows == null);
    // The smallest window still has room for all of it.
    t.ui.screen.resize(780, 500);
    t.ui.draw(t.s);
    _ = try t.spot(.{ .nearby = .{ .follow = 5 } });
    _ = try t.spot(.{ .nearby = .close });
}
const control = @import("control");
