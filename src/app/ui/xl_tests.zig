//! Launch Control XL Mk1/Mk2. Replay hardware reports through the MIDI parser.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Module = @import("../../rack/module.zig");
const Project = @import("../project.zig");
const Bench = @import("surfaces_tests.zig").Bench;
const XL = @import("../surface/xl.zig");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const alloc = std.testing.allocator;
const name = "Launch Control XL";
const mix = [_]u8{ 0xf0, 0, 0x20, 0x29, 2, 0x11, 0x77, 8, 0xf7 };
const dev = [_]u8{ 0xf0, 0, 0x20, 0x29, 2, 0x11, 0x77, 0, 0xf7 };

fn tell(b: Bench, bytes: []const u8) bool {
    return std.mem.find(u8, b.long.items, bytes) != null;
}
fn layer(b: Bench) ?u4 {
    return Ui.Surfaces.xlTemplate(b.t.ui, 1);
}

test "Launch Control XL measured Factory and User gestures in the same packet as their reports" {
    const b = try Bench.init(&.{ name, "Launch Control XL HUI" });
    defer b.deinit();
    const s = b.t.s;
    try equal(null, b.t.ui.surfaces.live[2]);
    _ = try s.addTrack(.back);
    b.t.ui.select(s, 0);
    var room: [Session.longest]u32 = undefined;
    const inst = s.patch.find(s.instrument(0, &room)[0]).?;
    const channel = s.strips.items[0].channel;
    const initial = inst.heard(0);
    // Attach never sends a template change.
    try expect(!tell(b, &mix) and !tell(b, &dev));
    b.say(1, &(mix ++ [_]u8{ 0xb8, 13, 110 }));
    try equal(8, layer(b));
    const a = channel.nearest(Module.first_send);
    try expect(a > 0);
    try equal(initial, inst.heard(0));
    b.say(1, dev[0..5]);
    b.say(1, &(dev[5..].* ++ [_]u8{ 0xbf, 13, 0 }));
    try equal(0, layer(b));
    const v = inst.heard(0);
    b.say(1, &.{ 0xbf, 13, 127 });
    try expect(inst.heard(0) != v);
    try equal(a, channel.nearest(Module.first_send));
    try expect(!tell(b, &mix) and !tell(b, &dev));
    try expect(tell(b, &.{ 0xf0, 0, 0x20, 0x29, 2, 0x11, 0x78, 0, 0, 63 }));
    // Explicit User 1 wins even if its first knob was reassigned to channel 9.
    b.say(1, &.{ 0xb8, 13, 0 });
    try equal(v, inst.heard(0));
    try equal(a, channel.nearest(Module.first_send));
    b.say(1, &(mix ++ [_]u8{ 0xb8, 13, 0 }));
    try equal(0, channel.nearest(Module.first_send));
    try expect(tell(b, &.{ 0xf0, 0, 0x20, 0x29, 2, 0x11, 0x78, 8, 0, 60 }));
}

test "Launch Control XL same channel and CC map independently per layer and physical unit" {
    const b = try Bench.init(&.{ name, name });
    defer b.deinit();
    const ui = b.t.ui;
    const s = b.t.s;
    const channel = s.strips.items[0].channel;
    const volume = Session.Remote.Target{ .setting = .{ .id = channel.id, .index = 0 } };
    const pan = Session.Remote.Target{ .setting = .{ .id = channel.id, .index = 1 } };
    Ui.Map.flip(ui);
    Ui.Map.choose(ui, volume);
    b.tick();
    b.say(1, &(mix ++ [_]u8{ 0xb8, 13, 52 }));
    Ui.Map.choose(ui, pan);
    b.say(1, &(dev ++ [_]u8{ 0xb8, 13, 43 }));
    Ui.Map.flip(ui);
    b.settle();
    try equal(8, s.remote.find(volume).?.from.xl_template);
    try equal(0, s.remote.find(pan).?.from.xl_template);
    try equal(10, s.remote.find(pan).?.from.input);
    const pos = channel.nearest(0);
    b.say(1, &.{ 0xb8, 13, 0 });
    try equal(-100, channel.nearest(1));
    try equal(pos, channel.nearest(0));
    b.say(2, &(dev ++ [_]u8{ 0xb8, 13, 127 }));
    try equal(-100, channel.nearest(1));
    b.say(1, &(mix ++ [_]u8{ 0xb8, 13, 0 }));
    try equal(0, channel.nearest(0));
    try equal(-100, channel.nearest(1));
    try equal(0, Ui.Surfaces.xlTemplate(ui, 2));
    const data = try Project.write(alloc, s);
    defer alloc.free(data);
    const copy = try Project.read(alloc, 48000, data);
    defer copy.destroy();
    try equal(0, copy.remote.find(pan).?.from.xl_template);
    try equal(8, copy.remote.find(volume).?.from.xl_template);
    try equal(10, copy.remote.find(volume).?.from.input);
    try equal(null, b.lamps[1][0xb8][13]);
}

test "Launch Control XL layer controls in MIDI and the workshop switch the unit, respect LIGHTS and avoid echoes" {
    const b = try Bench.init(&.{name});
    defer b.deinit();
    try b.t.click(.midi);
    const clickA = Ui.Action{ .maker = .{ .xl = .{ .port = 1, .template = 8 } } };
    const clickB = Ui.Action{ .maker = .{ .xl = .{ .port = 1, .template = 0 } } };
    b.long.clearRetainingCapacity();
    try b.t.click(clickB);
    b.settle();
    try equal(0, layer(b));
    try expect(tell(b, &dev));
    try equal(1, std.mem.count(u8, b.long.items, &dev));
    try b.t.click(.{ .maker = .{ .open = 1 } });
    try b.t.click(clickA);
    b.settle();
    try equal(8, layer(b));
    try expect(tell(b, &mix));
    b.m.flip(.out, 1, .remote);
    b.tick();
    b.long.clearRetainingCapacity();
    try b.t.click(clickB);
    b.settle();
    try equal(8, layer(b));
    try equal(0, b.long.items.len);
    b.say(1, &dev);
    try equal(0, layer(b));
}

test "Launch Control XL attaches in User, keeps channel faders and track actions separate and releases held buttons" {
    const b = try Bench.init(&.{name});
    defer b.deinit();
    const s = b.t.s;
    _ = try s.addTrack(.midi);
    b.t.ui.select(s, 0);
    const first = s.strips.items[0].channel;
    const second = s.strips.items[1].channel;
    const was = second.nearest(0);
    b.say(1, &.{ 0xbf, 78, 127 });
    try equal(0, layer(b));
    try equal(100, first.nearest(1));
    try equal(was, second.nearest(0));
    b.say(1, &.{ 0x9f, 73, 127 });
    try equal(1, first.nearest(3));
    b.say(1, &(mix ++ [_]u8{ 0x98, 73, 127 }));
    try equal(1, first.nearest(2));
    b.say(1, &.{ 0xb8, 78, 0 });
    try equal(0, second.nearest(0));
    b.say(1, &(dev ++ [_]u8{ 0xb0, 78, 0 }));
    try equal(-100, first.nearest(1));
    b.say(1, &XL.select(4));
    b.say(1, &.{ 0xb8, 78, 127 });
    try equal(0, second.nearest(0));
    // Malformed frames and XL3 reports do not select a layer.
    b.say(1, &.{ 0xf0, 0, 0x20, 0x29, 2, 0x11, 0x77, 16, 0xf7 });
    b.say(1, &.{ 0xf0, 0, 0x20, 0x29, 2, 0x19, 0x77, 0, 0xf7 });
    try equal(4, layer(b));
}
test "Launch Control XL Device follows Track Focus even when another track's device was open" {
    const b = try Bench.init(&.{name});
    defer b.deinit();
    const s = b.t.s;
    try s.addStrip(.drums);
    var room: [Session.longest]u32 = undefined;
    const previous = s.patch.find(s.instrument(0, &room)[0]).?;
    const current = s.patch.find(s.instrument(1, &room)[0]).?;
    b.t.ui.select(s, 0);
    b.t.ui.show(s, previous.id);
    const before = previous.heard(0);
    b.say(1, &dev);
    b.hit(1, 0x9f, 42);
    try equal(1, s.open.strip);
    b.say(1, &.{ 0xbf, 13, 0 });
    const start = current.heard(0);
    b.say(1, &.{ 0xbf, 13, 127 });
    try equal(before, previous.heard(0));
    try expect(current.heard(0) != start);
}
