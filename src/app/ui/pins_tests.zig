//! Tests of pins with the mouse and the keys.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Test = @import("tests.zig").Test;
const hits = @import("../pins_tests.zig").hits;
const Timeline = Session.Timeline;
const Tape = @import("../../rack/module.zig").Tape;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const near = std.testing.expectApproxEqAbs;

/// A sound of two bars with hits a little beside the beats is open.
fn init() !Test {
    const t = try Test.init();
    errdefer t.deinit();
    const s = t.s;
    s.engine.tempo.store(120, .monotonic);
    const i = try s.addTrack(.audio);
    var at: [16]usize = undefined;
    for (&at, 0..) |*x, k| x.* = k * 12_000 + (k * 7 % 5) * 200;
    try s.addSound(.{ .strip = i, .scene = 0 }, try hits(&at, 200_000));
    s.stopAll();
    s.show(.{ .strip = i, .scene = 0 });
    const c = s.sound().?;
    c.comp.takes[0].tempo = 12000;
    c.warp = .beats;
    c.steps = 32;
    t.ui.tab = .clip;
    t.ui.focus = .clip;
    t.ui.draw(s);
    try s.history.mark(s);
    return t;
}
fn list(t: Test) []const Tape.Pins.Pin {
    return t.s.sound().?.comp.open().list();
}
fn px(t: Test, at: f64) i32 {
    return @divFloor(Ui.clip.scale(t.ui, t.s).x(at), 2);
}
fn tick(t: Test, n: usize) f64 {
    const take = t.s.sound().?.comp.open();
    return Session.Pins.tickOf(take, take.list()[n]);
}
fn twice(t: Test, p: [2]i32) void {
    for (1..3) |k| {
        t.ui.down(t.s, p[0], p[1], k);
        t.ui.up(t.s, p[0], p[1]);
    }
    t.ui.draw(t.s);
}

test "a double click pins a beat, and the mouse takes it where it belongs" {
    const t = try init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    const y = (try t.spot(.wave))[1];
    // Near enough to a hit, it is that. The third one is 400 frames late, at tick 496.
    twice(t, .{ px(t, 976) + 5, y });
    try equal(2, list(t).len);
    try expect(@abs(list(t)[1].frame - 24_800) < 40);
    const p = try t.spot(.{ .pin = 1 });
    t.drag(p, .{ p[0] + px(t, 1200) - px(t, 992), p[1] });
    try equal(1200, tick(t, 1));
    // With Shift it goes anywhere.
    ui.draw(s);
    ui.fine = true;
    const q = try t.spot(.{ .pin = 1 });
    t.drag(q, .{ q[0] + 11, q[1] });
    try expect(@mod(tick(t, 1), 240) != 0 and tick(t, 1) > 1200);
    // And so does a new one.
    twice(t, .{ px(t, 3000) + 2, y });
    ui.fine = false;
    try equal(3, list(t).len);
    for (s.sound().?.comp.open().sound.?.onsets) |o| try expect(o != list(t)[2].frame);
    // One step back for each.
    ui.command(s, .undo);
    try equal(2, list(t).len);
    ui.command(s, .undo);
    try equal(1200, tick(t, 1));
    ui.command(s, .undo);
    ui.command(s, .undo);
    try equal(0, list(t).len);
    try expect(s.sound() != null);
}
test "the keys are about the pin that was touched, and about the clip again after that" {
    const t = try init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    const y = (try t.spot(.wave))[1];
    twice(t, .{ px(t, 1960), y });
    try equal(2, list(t).len);
    const was = tick(t, 1);
    try expect(ui.key(s, 0xf703, .{}));
    try equal((@floor(was / 240) + 1) * 240, tick(t, 1));
    try expect(ui.key(s, 0xf702, .{}));
    try expect(ui.key(s, 0xf702, .{}));
    try near((@floor(was / 240) - 1) * 240, tick(t, 1), 0.01);
    try expect(ui.key(s, 0xf703, .{ .shift = true }));
    try near((@floor(was / 240) - 1) * 240 + 10, tick(t, 1), 0.01);
    try expect(ui.key(s, 0x7f, .{}));
    try expect(list(t).len == 0 and s.sound() != null);
    // All at once, with a button, a menu and its undo.
    ui.draw(s);
    try t.click(.{ .pins = .fit });
    try expect(list(t).len > 14 and ui.status.len > 0);
    for (1..15) |n| try near(@as(f64, @floatFromInt(n)) * 480, tick(t, n), 0.02);
    ui.command(s, .unpin);
    try equal(0, list(t).len);
    ui.command(s, .pin);
    try expect(list(t).len > 14);
    ui.draw(s);
    try t.click(.{ .pins = .clear });
    try equal(0, list(t).len);
    // Elsewhere, Delete means the clip.
    twice(t, .{ px(t, 1960), y });
    try expect(ui.key(s, 0x1b, .{}));
    try expect(ui.key(s, 0x7f, .{}));
    try expect(s.sound() == null);
    // Nothing is open, and nothing falls over that.
    ui.command(s, .pin);
    ui.command(s, .unpin);
    try expect(ui.status.len > 0);
}
test "backwards, among several takes and on the timeline a pin stays under the mouse" {
    const t = try init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    const c = s.sound().?;
    c.reverse = true;
    ui.draw(s);
    var p = [2]i32{ px(t, 2500), (try t.spot(.wave))[1] };
    twice(t, p);
    // Its end is held as well, because that is where it begins.
    try equal(3, list(t).len);
    for (1..2) |n| {
        ui.draw(s);
        const q = try t.spot(.{ .pin = n });
        if (n == 1) try expect(@abs(q[0] - p[0]) < 12);
        t.drag(q, .{ px(t, 2880), q[1] });
        ui.draw(s);
        errdefer std.debug.print("{d}: {d} {d}\n", .{ n, (t.spot(.{ .pin = n }) catch unreachable)[0], px(t, 2880) });
        try expect(@abs((try t.spot(.{ .pin = n }))[0] - px(t, 2880)) < 4);
    }
    c.reverse = false;
    // Its takes, one below the other.
    ui.focus = .takes;
    ui.draw(s);
    p = try t.spot(.{ .take_of = .{ .index = 0, .what = .lane } });
    const before = list(t).len;
    twice(t, .{ px(t, 960), p[1] });
    try equal(before + 1, list(t).len);
    try expect(ui.key(s, 0x7f, .{}));
    try equal(before, list(t).len);
    try equal(1, c.comp.count);
    // On the timeline, Delete is about the pin and not about the block.
    try Session.Pins.clear(s, c, 0);
    _ = try Timeline.add(s, s.open.strip, 0, s.opened().?, null);
    _ = try Timeline.addTempo(s, 700, 61);
    ui.visit(s, .timeline);
    try Timeline.show(s, s.strips.items[s.open.strip].line.items[0].id);
    ui.tab = .clip;
    ui.focus = .clip;
    ui.draw(s);
    twice(t, .{ px(t, 1960), (try t.spot(.wave))[1] });
    try equal(2, list(t).len);
    try expect(ui.key(s, 0x7f, .{}));
    try expect(list(t).len == 0 and s.time.open != null);
    // Without warping it is drawn in pieces, one for each tempo.
    s.sound().?.warp = .off;
    s.sound().?.reverse = true;
    ui.draw(s);
}
