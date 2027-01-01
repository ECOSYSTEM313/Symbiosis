//! Replay APC64 wire messages against the real MIDI parser and UI without USB.
const std = @import("std");
const Apc = @import("apc64.zig");
const Bench = @import("surfaces_tests.zig").Bench;
const Module = @import("../../rack/module.zig");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const same = std.testing.expectEqualSlices;
const ports = [_][]const u8{ "APC64 DAW (APC64)", "APC64 Notes (APC64)", "APC64 Custom (APC64)", "APC64 MIDI (APC64)" };
const inquiry = @import("../midi_observe.zig").inquiry;
pub const identity = [_]u8{ 0xf0, 0x7e, 0, 6, 2, 0x47, 0x53, 0, 0x19, 1, 2, 1, 6, 0, 0, 0, 0, 0 } ++ "000000000000000".* ++ [_]u8{ 0, 0xf7 };
fn view(mode: u8) [9]u8 {
    var msg = Apc.session;
    msg[7] = mode;
    return msg;
}
fn enable(b: Bench) !void {
    b.m.flip(.out, 1, .remote);
    b.tick();
    try equal(.waiting, b.live(1).apc.phase);
    b.say(1, &identity);
    b.settle();
    try equal(.active, b.live(1).apc.phase);
}
test "APC64 waits for LIGHTS and the right product on the same DAW pair" {
    const b = try Bench.init(&ports);
    defer b.deinit();
    const s = b.t.s;
    s.stopAll();
    const live = b.live(1);
    try expect(live.apc64() and live.out == null and b.long.items.len == 0);
    for (2..5) |port| try expect(b.t.ui.surfaces.live[port] == null);
    b.m.slots.getPtr(.in).items[2].surface = .from("APC64");
    b.m.flip(.out, 1, .remote);
    b.tick();
    try equal(null, b.t.ui.surfaces.live[2]);
    try same(u8, &inquiry, b.long.items);
    var other = identity;
    other[6] = 0x29;
    b.say(1, &other);
    b.say(2, &identity);
    b.hit(1, 0x96, 56);
    try equal(.waiting, live.apc.phase);
    try equal(null, s.strips.items[0].launched);
    try equal(null, b.lamps[1][0x96][56]);
    // The reply may be fragmented across callbacks, with a clock in it.
    b.say(1, identity[0..10]);
    b.say(1, &.{0xf8});
    b.say(1, identity[10..]);
    b.settle();
    try equal(.active, live.apc.phase);
    try expect(std.mem.startsWith(u8, b.long.items, &(inquiry ++ Apc.on ++ Apc.session)));
    try expect(std.mem.find(u8, b.long.items, &.{ 0xf0, 0x47, 0, 0x53, 0x10, 0, 16, 0 }) != null);
    try expect((b.lamps[1][0x96][56] orelse 0) != 0);
    b.long.clearRetainingCapacity();
    b.say(1, &identity);
    try equal(0, b.count.*);
    b.m.flip(.out, 1, .remote);
    b.tick();
    try same(u8, &Apc.off, b.long.items);
    b.long.clearRetainingCapacity();
    b.m.flip(.out, 1, .remote);
    b.tick();
    b.m.flip(.in, 1, .remote);
    b.tick();
    try same(u8, &inquiry, b.long.items);
}
test "APC64 native views own their grids and the first returning pad works in one packet" {
    const b = try Bench.init(&ports);
    defer b.deinit();
    const s = b.t.s;
    s.stopAll();
    try enable(b);
    b.lamps[1][0x96][56] = null;
    b.long.clearRetainingCapacity();
    b.say(1, &(view(2) ++ [_]u8{ 0x96, 56, 127, 0x86, 56, 0 }));
    try equal(2, b.live(1).apc.view);
    try equal(null, s.strips.items[0].launched);
    try equal(null, b.lamps[1][0x96][56]);
    try equal(0, b.long.items.len);
    b.say(2, &.{ 0x90, 56, 73 });
    const note = s.engine.inbox.pop().?;
    try expect(note.on and note.pitch == 56 and note.velocity == 73);
    b.say(2, &.{ 0x80, 56, 0 });
    b.say(1, &view(9));
    const first = s.strip().channel;
    const old = first.nearest(0);
    b.say(1, &.{ 0xe0, 0, 0 });
    try equal(old, first.nearest(0));
    b.say(1, &(Apc.session ++ [_]u8{ 0x96, 56, 127, 0x86, 56, 0 }));
    try equal(0, s.strips.items[0].launched);
    s.stopAll();
    b.settle();
    b.lamps[1][0x96][56] = null;
    b.say(1, &Apc.session);
    b.settle();
    try expect((b.lamps[1][0x96][56] orelse 0) != 0);
}
test "APC64 clip and scene launches, navigation, track control and steps" {
    const b = try Bench.init(&ports);
    defer b.deinit();
    const s = b.t.s;
    while (s.strips.items.len < 16) _ = try s.addTrack(.midi);
    s.stopAll();
    try enable(b);
    b.hit(1, 0x90, 56);
    try equal(null, s.strips.items[0].launched);
    b.hit(1, 0x96, 56);
    try equal(0, s.strips.items[0].launched);
    b.hit(1, 0x90, 111);
    b.hit(1, 0x90, 64);
    try equal(null, s.strips.items[0].launched);
    b.hit(1, 0x90, 112);
    try equal(0, s.strips.items[0].launched);
    b.hit(1, 0x90, 109);
    b.hit(1, 0x90, 64);
    try equal(1, s.strips.items[0].channel.nearest(2));
    b.hit(1, 0x90, 110);
    b.hit(1, 0x90, 65);
    try equal(1, s.strips.items[1].channel.nearest(3));
    b.hit(1, 0x90, 101);
    try equal(1, s.open.strip);
    b.hit(1, 0x90, 100);
    b.hit(1, 0x90, 76);
    try equal(.steps, b.live(1).page);
    const count = s.slot().?.clip.notes().len;
    b.hit(1, 0x96, 56);
    try expect(count != s.slot().?.clip.notes().len);
    b.hit(1, 0x90, 76);
    try equal(.session, b.live(1).page);
    b.say(1, &.{ 0x90, 120, 127 });
    b.hit(1, 0x90, 94);
    try equal(8, b.live(1).y);
    b.hit(1, 0x90, 95);
    try equal(0, b.live(1).y);
    b.say(1, &.{ 0xb0, 90, 1 });
    try equal(8, b.live(1).x);
    b.say(1, &.{ 0x80, 120, 0, 0xb0, 90, 127 });
    try equal(7, b.live(1).x);
}
test "APC64 strips use separate pitch bend channels, mode feedback and the selected track" {
    const b = try Bench.init(&ports);
    defer b.deinit();
    const s = b.t.s;
    _ = try s.addTrack(.midi);
    _ = try s.addTrack(.back);
    try enable(b);
    const first = s.strips.items[0].channel;
    const second = s.strips.items[1].channel;
    try equal(1, b.lamps[1][0xb0][104]);
    const prev = first.nearest(0);
    b.say(1, &.{ 0x90, 83, 127, 0xe1, 0, 0, 0x80, 83, 0 });
    try equal(prev, first.nearest(0));
    try expect(second.nearest(0) < prev);
    b.hit(1, 0x90, 123);
    try equal(3, b.lamps[1][0xb0][104]);
    b.say(1, &.{ 0xe0, 127, 127 });
    try expect(first.nearest(1) > 0);
    b.hit(1, 0x90, 124);
    b.say(1, &.{ 0xe0, 127, 127 });
    try expect(first.nearest(Module.first_send) > 0);
    b.say(1, &.{ 0xb0, 90, 127 });
    try equal(15, b.live(1).apc.send_index);
    try equal(0, b.lamps[1][0xb0][104]);
    b.hit(1, 0x90, 101);
    b.hit(1, 0x90, 125);
    b.say(1, &.{ 0xe1, 0, 0 });
    try expect(second.nearest(1) < 0 and first.nearest(1) > 0);
    b.hit(1, 0x90, 126);
    b.say(1, &.{ 0xe1, 127, 127 });
    try expect(second.nearest(1) < 0);
    try equal(0, b.lamps[1][0xb0][105]);
}
test "APC64 release is endpoint-bound even on overflow and unplug" {
    const b = try Bench.init(&ports);
    defer b.deinit();
    try enable(b);
    b.long.clearRetainingCapacity();
    b.m.slots.getPtr(.out).items[1].endpoint = 200;
    b.m.tell();
    b.tick();
    try equal(.waiting, b.live(1).apc.phase);
    try same(u8, &inquiry, b.long.items);
    b.say(1, &identity);
    b.settle();
    try equal(.active, b.live(1).apc.phase);
    for (0..b.m.lights.free()) |_| try expect(b.m.light(1, .{ 0x90, 56, 0 }));
    b.m.flip(.in, 1, .remote);
    b.tick();
    try equal(200, b.m.apc_end[1].load(.acquire));
    try expect(!b.m.surfaceMessage(1, 200, &Apc.on));
    try expect(!b.m.surfaceMessage(1, 50, &Apc.on));
}
test "APC64 display rows are printable padded ASCII and stale identities are refused" {
    const row = Apc.label("Mélody\n1");
    try same(u8, "M?lody?1      ", &row);
    var apc = Apc{ .phase = .waiting, .last_request = 12 };
    try equal(.ignore, apc.receive(.{ .identity = true }, 11));
    try equal(.unfamiliar, apc.receive(.{ .identity = false }, 13));
}
test "APC64 pairs driver In and Out labels without falling back to a different controller" {
    const b = try Bench.init(&.{"APC64 DAW In"});
    defer b.deinit();
    const out = &b.m.slots.getPtr(.out).items[1];
    out.name = .from("APC64 DAW 2 Out");
    b.m.flip(.out, 1, .remote);
    b.tick();
    try equal(null, b.live(1).out);
    try equal(0, b.long.items.len);
    out.name = .from("APC64 DAW Out");
    b.m.tell();
    b.tick();
    try same(u8, &inquiry, b.long.items);
    var later = identity;
    later[12] = 7;
    b.say(1, &later);
    try expect(std.mem.find(u8, b.t.ui.status, "firmware") != null);
    b.settle();
    try equal(.active, b.live(1).apc.phase);
    b.long.clearRetainingCapacity();
    @import("surfaces.zig").leave(b.t.ui, std.testing.allocator);
    b.collect();
    try same(u8, &Apc.off, b.long.items);
}
test "APC64 duplicate, select silently, clear, arm and transport" {
    const b = try Bench.init(&ports);
    defer b.deinit();
    const s = b.t.s;
    s.stopAll();
    _ = try s.addTrack(.audio);
    try enable(b);
    b.say(1, &.{ 0x90, 74, 127, 0x96, 56, 127, 0x86, 56, 0, 0x80, 74, 0 });
    const copy = @import("../session.zig").Spot{ .strip = 0, .scene = 1 };
    try expect(s.at(copy) != null);
    b.say(1, &.{ 0x90, 90, 127, 0x96, 48, 127, 0x86, 48, 0, 0x80, 90, 0 });
    try equal(1, s.open.scene);
    try equal(null, s.strips.items[0].launched);
    b.say(1, &.{ 0x90, 73, 127, 0x96, 48, 127, 0x86, 48, 0, 0x80, 73, 0 });
    try equal(null, s.at(copy));
    b.hit(1, 0x90, 108);
    b.hit(1, 0x90, 65);
    try expect(s.strips.items[1].armed);
    b.hit(1, 0x90, 93);
    try expect(!s.engine.playing.load(.monotonic));
    b.hit(1, 0x90, 91);
    try expect(s.engine.playing.load(.monotonic));
    b.hit(1, 0x90, 93);
    try expect(!s.engine.playing.load(.monotonic));
}
test "APC64 no reply has bounded retries, with no DAW command before an identity" {
    const b = try Bench.init(&ports);
    defer b.deinit();
    b.m.flip(.out, 1, .remote);
    b.tick();
    const apc = &b.live(1).apc;
    for (0..5) |_| {
        apc.last_request = 0;
        b.tick();
    }
    try equal(3, apc.attempts);
    try expect(apc.warned);
    try same(u8, &(inquiry ++ inquiry ++ inquiry), b.long.items);
    b.plug(&.{});
    b.tick();
    try same(u8, &(inquiry ++ inquiry ++ inquiry), b.long.items);
}
