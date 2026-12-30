//! Tests of the rows of bars: the steps of Drawn Steps in a chain, the curve of
//! Drawn Ducker, and the notes
//! and chances of Orb Weaver in the rack.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Module = @import("../../rack/module.zig");
const Works = Module.Works;
const fx = @import("fx");
const Test = @import("tests.zig").Test;
const devices = @import("devices.zig");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;

fn row(t: Test, id: u32, first: u8) !@FieldType(Ui.Action, "bars") {
    t.ui.draw(t.s);
    for (t.ui.hits[0..t.ui.count]) |h| if (h.action == .bars and h.action.bars.id == id and h.action.bars.first == first) return h.action.bars;
    return error.NotOnScreen;
}

test "a stroke across the steps of Drawn Steps sets each on its way, and one step brings all back" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    const id = (try s.load(0, .{ .kind = .drawn_steps }, null)).id;
    ui.tab = .devices;
    ui.low = true;
    ui.draw(s);
    devices.reveal(ui, s, id);
    try s.history.mark(s);
    const m = s.patch.find(id).?;
    const first = fx.Caterpillar.first;
    var before: [16]i32 = undefined;
    for (&before, 0..) |*b, i| b.* = m.get(first + i);
    const p = try row(t, id, first);
    // From the bottom of the first to the top of the last, in one leap.
    ui.down(s, p.x + 2, p.y + p.h - 1, 1);
    ui.move(s, p.x + 15 * 11 + 2, p.y);
    ui.up(s, p.x + 15 * 11 + 2, p.y);
    try equal(0, m.get(first));
    try equal(100, m.get(first + 15));
    for (1..16) |i| try expect(m.get(first + i) >= m.get(first + i - 1));
    try expect(@abs(m.get(first + 8) - 53) <= 5);
    ui.command(s, .undo);
    for (before, 0..) |b, i| try equal(b, s.patch.find(id).?.get(first + i));
    ui.command(s, .redo);
    try equal(100, s.patch.find(id).?.get(first + 15));
    // Two clicks bring one of them back.
    const again = try row(t, id, first);
    for (1..3) |n| {
        ui.down(s, again.x + 2, again.y + 3, n);
        ui.up(s, again.x + 2, again.y + 3);
    }
    try equal(before[0], s.patch.find(id).?.get(first));
}
test "the notes of Orb Weaver go up and down from the middle, and its chances stand below them" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    const m = try s.addModule(.orb_weaver, 1);
    ui.view = .rack;
    ui.draw(s);
    Ui.rack.reveal(ui, s, m.id);
    const notes = try row(t, m.id, Works.first_note);
    const chances = try row(t, m.id, Works.first_chance);
    try expect(chances.y > notes.y + notes.h);
    ui.down(s, notes.x + 3 * 11 + 1, notes.y, 1);
    ui.up(s, notes.x + 3 * 11 + 1, notes.y);
    try equal(24, m.get(Works.first_note + 3));
    ui.down(s, chances.x + 4 * 11 + 1, chances.y + chances.h - 1, 1);
    ui.up(s, chances.x + 4 * 11 + 1, chances.y + chances.h - 1);
    try equal(0, m.get(Works.first_chance + 4));
}
test "a curve that is drawn into Drawn Ducker is what it ducks by" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const id = (try s.load(0, .{ .kind = .drawn_ducker }, null)).id;
    t.ui.tab = .devices;
    t.ui.low = true;
    t.ui.draw(s);
    devices.reveal(t.ui, s, id);
    const first = fx.Undertow.first;
    const p = try row(t, id, first);
    // Flat along the top: nothing is pulled down any more.
    t.ui.down(s, p.x + 2, p.y, 1);
    t.ui.move(s, p.x + 15 * 11 + 2, p.y);
    t.ui.up(s, p.x + 15 * 11 + 2, p.y);
    for (0..16) |i| try equal(100, s.patch.find(id).?.get(first + i));
}
