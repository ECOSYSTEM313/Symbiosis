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
