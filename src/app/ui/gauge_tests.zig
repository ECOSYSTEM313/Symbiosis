//! Tests of what a loudness meter and a console show beside their knobs.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Module = @import("../../rack/module.zig");
const Test = @import("tests.zig").Test;
const devices = @import("devices.zig");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;

test "a loudness meter measures while the song plays, and a click begins again" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const last = s.strips.items.len;
    _ = try s.load(last, .{ .kind = .loudness }, null);
    var room: [Session.longest]u32 = undefined;
    const m = s.patch.find(s.chain(last, &room)[0]).?;
    t.ui.tab = .devices;
    t.ui.low = true;
    t.ui.master = true;
    t.ui.draw(s);
    devices.reveal(t.ui, s, m.id);
    const meter = &m.state.fx.fx.loudness.state;
    t.render(200);
    try equal(-100, meter.get(.integrated));
    s.toggle();
    t.render(600);
    const loud = meter.get(.integrated);
    try expect(loud > -40 and loud < 0 and meter.get(.peak) > -30 and meter.get(.short) > -40);
    // It keeps what it has found when the song stops.
    s.toggle();
    t.render(200);
    try expect(@abs(meter.get(.integrated) - loud) < 1);
    try s.history.mark(s);
    const steps = s.history.now;
    try t.click(.{ .gauge = m.id });
    t.render(1);
    try equal(-100, meter.get(.integrated));
    // That is nothing to take back.
    try equal(steps, s.history.now);
    // In the rack it is lower, and still there.
    t.ui.low = false;
    t.ui.view = .rack;
    Ui.rack.reveal(t.ui, s, m.id);
    _ = try t.spot(.{ .gauge = m.id });
}
test "a console and a meter can be drawn with any number of channels" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    _ = try s.load(s.strips.items.len, .{ .kind = .console }, null);
    t.ui.tab = .devices;
    t.ui.low = true;
    t.ui.master = true;
    s.toggle();
    for ([_]usize{ 1, 8, 30, 60 }) |n| {
        while (s.strips.items.len < @min(n, Session.max_strips)) _ = try s.addTrack(.midi);
        t.render(20);
        t.ui.draw(s);
    }
}

test "North Tuner is searchable, locks a string and remembers the target in both panels and the song" {
    const Project = @import("../project.zig");
    const alloc = std.testing.allocator;
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    ui.screen.resize(1000, 640);
    try t.click(.search);
    t.type_("tuner");
    const add = Ui.Action{ .pick = .{ .item = .{ .kind = .tuner } } };
    try t.press(add, 2);
    var room: [Session.longest]u32 = undefined;
    const chain = s.chain(0, &room);
    const m = s.patch.find(chain[chain.len - 1]).?;
    try equal(Module.Kind.tuner, m.kind);
    ui.tab = .devices;
    ui.low = true;
    ui.draw(s);
    devices.reveal(ui, s, m.id);
    try t.click(.{ .choice = .{ .setting = .{ .id = m.id, .index = 0 }, .by = 1 } });
    const target = Ui.Setting{ .id = m.id, .index = Module.Tuner.target };
    const pin = 40 - Module.Tuner.offset;
    try t.click(.{ .choice = .{ .setting = target, .by = pin } });
    try equal(pin, m.nearest(target.index));
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    const other = try Project.read(alloc, 48000, text);
    defer other.destroy();
    const list = other.chain(0, &room);
    const again = other.patch.find(list[list.len - 1]).?;
    try equal(40, Module.Tuner.Settings.of(again).note(0).?);
    ui.low = false;
    ui.view = .rack;
    Ui.rack.reveal(ui, s, m.id);
    try t.click(.{ .choice = .{ .setting = target, .by = -pin } });
    try equal(0, m.nearest(target.index));
    try expect(try s.history.undo(s));
    try equal(pin, m.nearest(target.index));
}
