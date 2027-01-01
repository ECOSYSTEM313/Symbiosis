//! Tests of the steps of Millipede on its panel.
const std = @import("std");
const Ui = @import("../ui.zig");
const Module = @import("../../rack/module.zig");
const Test = @import("tests.zig").Test;
const mill = Module.Works.mill;
const equal = std.testing.expectEqual;

fn place(t: Test) !@FieldType(Ui.Action, "treads") {
    t.ui.draw(t.s);
    for (t.ui.hits[0..t.ui.count]) |h| if (h.action == .treads) return h.action.treads;
    return error.NotOnScreen;
}
test "a drum machine has its steps on its panel, and they can be clicked there" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const m = try s.loose(0, .{ .premade = .barnyard }, 1);
    t.ui.view = .rack;
    t.ui.draw(s);
    Ui.rack.reveal(t.ui, s, m.id);
    const p = try place(t);
    const now = s.patch.find(p.id).?.get(mill.steps_at(0, 5));
    t.ui.down(s, p.x + 53, p.y + 5 * p.row + 3, 1);
    t.ui.up(s, p.x + 53, p.y + 5 * p.row + 3);
    try equal(now ^ 1, s.patch.find(p.id).?.get(mill.steps_at(0, 5)));
}
test "a click puts a hit into Millipede, another one makes it loud, a stroke draws, and all of it comes back" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    const id = (try s.addModule(.millipede, 1)).id;
    ui.view = .rack;
    ui.draw(s);
    Ui.rack.reveal(ui, s, id);
    try s.history.mark(s);
    const m = s.patch.find(id).?;
    const p = try place(t);
    const steps = mill.steps_at(0, 5);
    const loud = mill.loud_at(0, 5);
    try equal(0, m.get(steps));
    const y = p.y + 5 * p.row + 3;
    const Click = struct {
        fn at(u: *Ui, session: anytype, x: i32, row: i32) void {
            u.down(session, x, row, 1);
            u.up(session, x, row);
        }
    };
    // The seventh step is in the second group, which stands a little further on.
    const seventh = p.x + 50 + 6 * 18 + 4 + 3;
    Click.at(ui, s, seventh, y);
    try equal(1 << 6, m.get(steps));
    try equal(0, m.get(loud));
    Click.at(ui, s, seventh, y);
    try equal(1 << 6, m.get(loud));
    Click.at(ui, s, seventh, y);
    try equal(0, m.get(steps) | m.get(loud));
    // One leap of the mouse draws every step between.
    ui.down(s, p.x + 53, y, 1);
    ui.move(s, p.x + 50 + 15 * 18 + 12 + 3, y);
    ui.up(s, p.x + 50 + 15 * 18 + 12 + 3, y);
    try equal(0xffff, m.get(steps));
    ui.command(s, .undo);
    try equal(0, s.patch.find(id).?.get(steps));
    // Another pattern has steps of its own.
    s.patch.find(id).?.set(mill.pattern, 2);
    const again = try place(t);
    Click.at(ui, s, again.x + 53, again.y + 3);
    try equal(1, s.patch.find(id).?.get(mill.steps_at(2, 0)));
    // The name of a row silences it.
    Click.at(ui, s, again.x + 10, again.y + 3 * again.row + 2);
    try equal(1 << 3, s.patch.find(id).?.get(mill.mutes));
    Click.at(ui, s, again.x + 10, again.y + 3 * again.row + 2);
    try equal(0, s.patch.find(id).?.get(mill.mutes));
}

test "a zoomed drum panel keeps a painted stroke on the chosen steps" {
    const t = try Test.init();
    defer t.deinit();
    const ui = t.ui;
    const m = try t.s.addModule(.millipede, 1);
    ui.view = .rack;
    ui.low = false;
    try t.click(.{ .rack_zoom = -25 });
    Ui.rack.reveal(ui, t.s, m.id);
    const p = try place(t);
    const at = Ui.rack.project(ui, .{ .x = p.x + 53, .y = p.y + 5 * p.row + 3, .w = 2 * 18, .h = 1 });
    t.drag(.{ at.x, at.y }, .{ at.x + at.w, at.y });
    try equal(7, m.get(mill.steps_at(0, 5)));
}
