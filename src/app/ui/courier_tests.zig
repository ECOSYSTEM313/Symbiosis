//! Real panel gestures and the audio engine, with a pair of named virtual ports.
const std = @import("std");
const Ui = @import("../ui.zig");
const Test = @import("tests.zig").Test;
const Desk = @import("map_tests.zig").Desk;
const Curves = @import("../../rack/curves.zig");
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const same = std.testing.expectEqualStrings;

test "MIDI Control edits a slot in the rack, sends only when armed and stops on disconnect" {
    const t = try Test.init();
    defer t.deinit();
    const d = try Desk.init(t);
    defer d.deinit();
    const s = t.s;
    const m = try s.load(0, .{ .kind = .courier }, null);
    const c = m.state.courier;
    const q = &s.engine.controls;
    t.ui.tab = .devices;
    Ui.devices.reveal(t.ui, s, m.id);
    const knob = Ui.Action{ .knob = .{ .id = m.id, .index = 5 } };
    const arm = Ui.Action{ .courier = .{ .id = m.id, .what = .arm } };
    try t.click(knob);
    try equal(5, m.chosen);
    try equal(5, Ui.Map.targetOf(s, knob).?.setting.index);
    try t.click(.{ .courier = .{ .id = m.id, .what = .output } });
    try same("Keys", c.config.name.text());
    try t.click(arm);
    try expect(!c.armed());
    try t.click(.{ .courier = .{ .id = m.id, .what = .channel, .by = -1 } });
    try t.click(.{ .courier = .{ .id = m.id, .what = .mode } });
    const number = Ui.Action{ .courier = .{ .id = m.id, .what = .number } };
    try t.click(number);
    t.type_("74\r");
    try t.click(.{ .courier = .{ .id = m.id, .what = .name } });
    t.type_("Cutoff\r");
    try same("Cutoff", Ui.panel.nameOf(m, 5).?);
    const at = try t.spot(knob);
    t.drag(at, .{ at[0], at[1] - 220 });
    t.render(3);
    try expect(q.empty());
    try t.click(arm);
    try expect(c.armed());
    t.render(2);
    const packet = q.pop() orelse return error.MissingControl;
    try equal(20, packet.endpoint);
    try equal(Desk.keys, packet.port);
    try std.testing.expectEqualSlices(u8, &.{ 0xbf, 74, 127 }, packet.bytes[0..packet.len]);
    try expect(q.empty());
    try t.click(.{ .courier = .{ .id = m.id, .what = .resend } });
    t.render(1);
    try expect(q.pop() != null and q.empty());
    try t.click(number);
    t.type_("127\r");
    try equal(74, c.config.slots[5].number);
    try expect(c.armed());
    d.m.settle(.out, &.{});
    d.m.tell();
    d.tick();
    try expect(!c.armed());
    d.m.settle(.out, &.{.{ .endpoint = 22, .name = .from("Keys"), .unique = 3 }});
    d.m.tell();
    d.tick();
    try expect(!c.armed());
    try t.click(arm);
    try expect(c.armed());
    try t.click(.{ .courier = .{ .id = m.id, .what = .mode } });
    try equal(.pair, c.config.slots[5].mode);
    try expect(!c.armed());
    t.render(1);
    try expect(q.empty());
}

test "MIDI Control checks SysEx edits and plays a clip lane to the selected port" {
    const t = try Test.init();
    defer t.deinit();
    const d = try Desk.init(t);
    defer d.deinit();
    const s = t.s;
    const m = try s.load(0, .{ .kind = .courier }, null);
    const c = m.state.courier;
    t.ui.tab = .devices;
    Ui.devices.reveal(t.ui, s, m.id);
    try t.click(.{ .courier = .{ .id = m.id, .what = .output, .by = -1 } });
    try t.click(.{ .courier = .{ .id = m.id, .what = .mode, .by = -1 } });
    try equal(.sysex, c.config.slots[0].mode);
    const template = "F0 7D 04 {msb} {lsb} F7";
    const pattern = Ui.Action{ .courier = .{ .id = m.id, .what = .pattern } };
    const Clipboard = struct {
        var contents: []const u8 = "F0 7D 04\n{msb} {lsb} F7\n";
        fn get(alloc: std.mem.Allocator) ?[]u8 {
            return alloc.dupe(u8, contents) catch null;
        }
        fn put(_: []const u8) void {}
    };
    t.ui.board = .{ .get = Clipboard.get, .put = Clipboard.put };
    try t.click(pattern);
    t.ui.command(s, .paste);
    try same(template, t.ui.text.text());
    const long: [120]u8 = @splat('0');
    Clipboard.contents = &long;
    t.ui.command(s, .paste);
    try same(template, t.ui.text.text());
    t.type_("\r");
    try t.click(pattern);
    t.type_("F0 7D {v}\r");
    try same(template, c.config.slots[0].pattern.text());
    try t.click(pattern);
    t.type_("cancel\x1b");
    try same(template, c.config.slots[0].pattern.text());

    s.setLength(16);
    s.setMode(0, .read);
    const curves = s.opened().?.curves();
    const w = curves.place(.{ .id = m.id, .index = 0 }, false).?;
    _ = curves.set(w, 0, 0, 0).?;
    _ = curves.set(w, 0, 100, Curves.full).?;
    s.commit();
    try t.click(.{ .courier = .{ .id = m.id, .what = .arm } });
    s.launch(s.open);
    t.render(9);
    var end: u16 = 0;
    var packets: usize = 0;
    while (s.engine.controls.pop()) |p| {
        try equal(Desk.knobs, p.port);
        try equal(21, p.endpoint);
        try equal(6, p.len);
        try std.testing.expectEqualSlices(u8, &.{ 0xf0, 0x7d, 4 }, p.bytes[0..3]);
        try equal(0xf7, p.bytes[5]);
        const value = @as(u16, p.bytes[3]) * 128 + p.bytes[4];
        try expect(value >= end);
        end = value;
        packets += 1;
    }
    try expect(packets > 2);
    try equal(16383, end);
}
