//! Real panel gestures and the audio engine, with a pair of named virtual ports.
const std = @import("std");
const Ui = @import("../ui.zig");
const Test = @import("tests.zig").Test;
const Desk = @import("map_tests.zig").Desk;
const Bench = @import("surfaces_tests.zig").Bench;
const Pro = @import("../pro800.zig");
const Widget = @import("widget.zig");
const Session = @import("../session.zig");
const Module = @import("../../rack/module.zig");
const Curves = @import("../../rack/curves.zig");
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const same = std.testing.expectEqualStrings;

fn proPage(t: Test, fw: Pro.Firmware) !*Module {
    t.ui.screen.resize(1000, 640);
    const d = try Pro.panel(std.testing.allocator, t.ui.midi.?, 0, fw);
    try Widget.install(t.ui, t.s, &d, t.s.open.strip);
    var room: [Session.longest]u32 = undefined;
    const ids = t.s.devices(t.s.open.strip, &room);
    return t.s.patch.find(ids[0]).?;
}

test "MIDI Control PRO-800 ON MOVE respects pickup, preserves fine positions and never echoes factory CCs" {
    const b = try Bench.init(&.{ "Keys", "PRO 800" });
    defer b.deinit();
    const t = b.t;
    const m = try proPage(t, .factory);
    const q = &t.s.engine.controls;
    const c = m.state.courier;
    const src = Pro.Ports.find(b.m).?.input;
    const move = Ui.Action{ .board = .{ .widget = .{ .arm = .{ .id = m.id, .changes = true } } } };
    const arm = Ui.Action{ .board = .{ .widget = .{ .arm = .{ .id = m.id } } } };
    b.m.takeover = .pickup;
    m.set(0, 8193);
    try t.click(move);
    try expect(c.armed() and c.changesOnly());
    t.render(8);
    try expect(q.empty());
    b.say(src, &.{ 0xb0, 15, 12 });
    try equal(8193, m.get(0));
    var tip: [24]u8 = undefined;
    try same("UP 12 → 64", Widget.pickup(t.ui, t.s, m, 0, &tip).?);
    b.say(src, &.{ 0xb0, 15, 64 });
    try equal(8193, m.get(0));
    try expect(Widget.pickup(t.ui, t.s, m, 0, &tip) == null);
    b.say(src, &.{ 0xb0, 15, 73 });
    try equal(73, m.get(0) >> 7);
    b.say(src, &.{ 0xb0, 65, 64 });
    try equal(16383, m.get(7));
    t.render(6);
    b.say(src, &.{ 0xb0, 65, 0 });
    try equal(0, m.get(7));
    t.render(6);
    try expect(q.empty());
    // A local change after the panel turn must still send the fine bits.
    m.set(0, 73 * 128 + 1);
    t.render(6);
    const p = q.pop() orelse return error.MissingControl;
    try std.testing.expectEqualSlices(u8, &.{ 0xb0, 15, 73, 0xb0, 87, 1 }, p.bytes[0..p.len]);
    try expect(q.empty());
    try t.press(arm, 2);
    t.render(6);
    try expect(!c.armed() and q.empty());
    try t.click(arm);
    try expect(c.armed() and !c.changesOnly());
    t.render(16);
    for (0..8) |_| try expect(q.pop() != null);
    try expect(q.empty());
}

test "MIDI Control PRO-8000 ON MOVE sends one NRPN and stays disarmed across reconnect" {
    const b = try Bench.init(&.{"PRO 800"});
    defer b.deinit();
    const t = b.t;
    const m = try proPage(t, .klaine);
    const c = m.state.courier;
    const q = &t.s.engine.controls;
    const move = Ui.Action{ .board = .{ .widget = .{ .arm = .{ .id = m.id, .changes = true } } } };
    try t.click(move);
    const at = try t.spot(.{ .board = .{ .widget = .{ .knob = .{ .id = m.id, .index = 0 } } } });
    t.drag(at, .{ at[0], at[1] - 180 });
    t.render(8);
    const p = q.pop() orelse return error.MissingControl;
    try std.testing.expectEqualSlices(u8, &.{ 0xb0, 99, 1, 0xb0, 98, 24, 0xb0, 6, 127, 0xb0, 38, 127 }, p.bytes[0..p.len]);
    try expect(q.empty());
    b.plug(&.{});
    b.tick();
    b.plug(&.{"PRO 800"});
    b.tick();
    m.set(0, 4096);
    t.render(8);
    try expect(!c.armed() and !c.changesOnly() and q.empty());
    try t.click(move);
    t.render(8);
    try expect(c.changesOnly() and q.empty());
    // A new instrument can receive the old output slot and endpoint.
    b.m.settle(.out, &.{.{ .endpoint = 50, .name = .from("PRO 800"), .unique = 1234 }});
    b.m.tell();
    b.tick();
    m.set(0, 9000);
    t.render(8);
    try expect(!c.armed() and q.empty());
}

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

const Editor = @import("../synth_editor.zig");
const Device = @import("../widget.zig");

// Use small real MIDI Control pages on a non-default channel. Separate
// input and output labels exercise USB devices with directional MIDI ports.
fn synthPage(t: Test, model: Editor.Model, input: []const u8, output: []const u8) !*Module {
    t.ui.screen.resize(1000, 640);
    const m = t.ui.midi.?;
    const source = Device.inputPort(m, input) orelse return error.MissingSource;
    const wide = model == .deepmind_nrpn;
    const number: u14 = switch (model) {
        .deepmind => 29,
        .opsix => 102,
        .deepmind_nrpn => 39,
    };
    var d = Device.Device{ .name = .from(model.title()), .out = .from(output), .input = .from(input), .channel = 3, .count = 1 };
    const page = &d.pages[0];
    page.config = .{ .name = d.out, .channel = 3, .title = .from("TEST") };
    page.config.slots[0] = .{ .mode = if (wide) .dm_nrpn else .cc, .number = number, .name = .from("Value") };
    page.values[0] = 8192;
    page.inputs[0] = .{ .device = d.input, .input = m.slots.getPtrConst(.in).items[source].unique, .channel = 3, .kind = if (wide) .nrpn else .control, .number = number, .top = if (wide) 255 else 127 };
    if (model == .opsix) {
        page.config.slots[1] = .{ .mode = .cc, .number = 65, .name = .from("Glide"), .style = .button };
        page.inputs[1] = page.inputs[0];
        page.inputs[1].?.number = 65;
    }
    try Widget.install(t.ui, t.s, &d, t.s.open.strip);
    var room: [Session.longest]u32 = undefined;
    const ids = t.s.devices(t.s.open.strip, &room);
    const result = t.s.patch.find(ids[0]).?;
    t.ui.midi.?.takeover = .pickup;
    try t.click(.{ .board = .{ .widget = .{ .arm = .{ .id = result.id, .changes = true } } } });
    t.render(7);
    try expect(result.state.courier.changesOnly() and t.s.engine.controls.empty());
    return result;
}

test "MIDI Control DeepMind 12 ON MOVE ignores another controller's CC and channel and stops panel echoes" {
    const b = try Bench.init(&.{ "Keys", "DeepMind12D(4)" });
    defer b.deinit();
    const t = b.t;
    const m = try synthPage(t, .deepmind, "DeepMind12D(4)", "DeepMind12D(4)");
    const input = Device.inputPort(b.m, "DeepMind12D(4)").?;
    const keys = Device.inputPort(b.m, "Keys").?;
    const q = &t.s.engine.controls;
    b.say(keys, &.{ 0xb3, 29, 64, 0xb3, 29, 127 });
    b.say(input, &.{ 0xb2, 29, 64, 0xb2, 29, 127 });
    try equal(8192, m.get(0));
    b.say(input, &.{ 0xb3, 29, 94 });
    var tip: [24]u8 = undefined;
    try same("DOWN 94 → 64", Widget.pickup(t.ui, t.s, m, 0, &tip).?);
    b.say(input, &.{ 0xb3, 29, 64, 0xb3, 29, 91 });
    try equal(91, m.get(0) >> 7);
    t.render(8);
    try expect(q.empty());
    // A deliberate mapping from another controller must still reach the output.
    const link = t.s.remote.find(.{ .setting = .{ .id = m.id, .index = 0 } }).?;
    link.from.input = b.m.slots.getPtrConst(.in).items[keys].unique;
    link.from.device = .from("Keys");
    b.m.takeover = .jump;
    Ui.Map.tick(t.ui, t.s, b.m);
    b.say(keys, &.{ 0xb3, 29, 77 });
    t.render(7);
    const cc = q.pop() orelse return error.MissingControl;
    try std.testing.expectEqualSlices(u8, &.{ 0xb3, 29, 77 }, cc.bytes[0..cc.len]);
    try expect(q.empty());
    try t.click(.{ .board = .{ .widget = .synth } });
    try equal(.synth, t.ui.preferences.current.?);
    try equal(.deepmind, t.ui.preferences.synth.model);
}

test "MIDI Control opsix ON MOVE keeps CC 65 binary and recognizes split KBD and SOUND endpoints" {
    for ([_][2][]const u8{ .{ "opsix module", "opsix module" }, .{ "opsix KBD/KNOB", "opsix SOUND" } }) |names| {
        const b = try Bench.init(&.{names[0]});
        defer b.deinit();
        b.m.settle(.out, &.{.{ .endpoint = 50, .unique = 50, .name = .from(names[1]) }});
        b.m.tell();
        b.tick();
        const t = b.t;
        const m = try synthPage(t, .opsix, names[0], names[1]);
        const input = Device.inputPort(b.m, names[0]).?;
        const q = &t.s.engine.controls;
        b.say(input, &.{ 0xb3, 102, 12 });
        var tip: [24]u8 = undefined;
        try same("UP 12 → 64", Widget.pickup(t.ui, t.s, m, 0, &tip).?);
        b.say(input, &.{ 0xb3, 65, 64 });
        try equal(16383, m.get(1));
        b.say(input, &.{ 0xb3, 65, 0 });
        try equal(0, m.get(1));
        b.say(input, &.{ 0xb3, 65, 127, 0xb3, 102, 64, 0xb3, 102, 85 });
        try equal(16383, m.get(1));
        try equal(85, m.get(0) >> 7);
        t.render(8);
        try expect(q.empty());
        m.set(0, 0);
        t.render(8);
        const cc = q.pop() orelse return error.MissingControl;
        try std.testing.expectEqualSlices(u8, &.{ 0xb3, 102, 0 }, cc.bytes[0..cc.len]);
        try equal(50, cc.endpoint);
        try expect(q.empty());
    }
}

test "MIDI Control DeepMind 12 NRPN ON MOVE waits for the final byte and preserves the 255 limit" {
    const b = try Bench.init(&.{"DeepMind12"});
    defer b.deinit();
    const t = b.t;
    const m = try synthPage(t, .deepmind_nrpn, "DeepMind12", "DeepMind12");
    const input = Device.inputPort(b.m, "DeepMind12").?;
    // An incomplete MSB 1 would falsely catch a knob at its midpoint.
    b.say(input, &.{ 0xb3, 99, 0, 0xb3, 98, 39, 0xb3, 6, 1 });
    try equal(8192, m.get(0));
    b.say(input, &.{ 0xb3, 38, 100 });
    var tip: [24]u8 = undefined;
    try same("DOWN 228 → 128", Widget.pickup(t.ui, t.s, m, 0, &tip).?);
    b.say(input, &.{ 0xb3, 6, 1, 0xb3, 38, 0, 0xb3, 38, 72 });
    try equal(Module.Courier.dmValue(200), m.get(0));
    b.say(input, &.{ 0xb3, 6, 2, 0xb3, 38, 64 });
    try equal(Module.Courier.dmValue(200), m.get(0));
    try equal(255, t.s.remote.find(.{ .setting = .{ .id = m.id, .index = 0 } }).?.from.top);
    t.render(8);
    const q = &t.s.engine.controls;
    try expect(q.empty());
    m.set(0, 16383);
    t.render(8);
    const nr = q.pop() orelse return error.MissingControl;
    try std.testing.expectEqualSlices(u8, &.{ 0xb3, 99, 0, 0xb3, 98, 39, 0xb3, 6, 1, 0xb3, 38, 127 }, nr.bytes[0..nr.len]);
    try expect(q.empty());
}
