//! Push 1 Session and mixer paging through the actual MIDI and lamp queues.
const std = @import("std");
const Session = @import("../session.zig");
const Bench = @import("surfaces_tests.zig").Bench;
const grid = @import("grid.zig");
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const user = "Ableton Push User Port";

fn shift(b: Bench, cc: u8) void {
    b.say(1, &.{ 0xb0, 49, 127, 0xb0, cc, 127, 0xb0, cc, 0, 0xb0, 49, 0 });
    b.settle();
}

test "Push 1 paging reveals the moving edge across folded tracks without selecting or firing" {
    const b = try Bench.init(&.{user});
    defer b.deinit();
    const ui = b.t.ui;
    const s = b.t.s;
    ui.view = .grid;
    ui.low = false;
    ui.side = true;
    ui.screen.resize(1000, 640);
    for (1..20) |_| _ = try s.addTrack(.midi);
    const group = try Session.Groups.gather(s, Session.bit(0) | Session.bit(1));
    Session.Groups.fold(s, group, true);
    s.show(.{ .strip = group, .scene = 0 });
    s.stopAll();
    const live = b.live(1);
    shift(b, 45); // First visible column 8 is strip 10, as two are folded.
    try equal(8, live.x);
    const p = grid.shape(ui);
    try expect(ui.grid_x > 0);
    try expect(grid.left(ui, s, 17) + grid.step <= p.area.x + p.area.w);
    shift(b, 47);
    try equal(8, live.y);
    try expect(ui.scene > 0 and ui.scene + p.rows >= 16);
    try equal(group, s.open.strip);
    try equal(0, s.open.scene);
    for (s.strips.items) |x| try equal(null, x.launched);
    b.hit(1, 0xb0, 20);
    try equal(10, s.open.strip);
    b.hit(1, 0xb0, 112); // Mixer uses the same bank.
    shift(b, 44);
    try equal(0, live.x);
    try equal(0, ui.grid_x);
    try equal(10, s.open.strip);
    b.hit(1, 0xb0, 51);
    shift(b, 46);
    try equal(0, live.y);
    try equal(0, ui.scene);
    // An arrow in another view changes the hardware bank only.
    ui.view = .rack;
    shift(b, 45);
    try equal(8, live.x);
    try equal(0, ui.grid_x);
}

test "Push 1 scene and clip lamps distinguish idle, selected, queued, playing and stopping" {
    const b = try Bench.init(&.{user});
    defer b.deinit();
    const s = b.t.s;
    const cc = &b.lamps[1][0xb0];
    const pad = &b.lamps[1][0x90];
    s.engine.tempo.store(120, .monotonic); // 200 render blocks cross one bar at 48 kHz.
    s.stopAll();
    try s.newClip(.{ .strip = 0, .scene = 1 });
    b.settle();
    try equal(7, cc[43].?); // Dim amber.
    try equal(16, cc[42].?); // Selected yellow.
    try equal(0, cc[41].?);
    b.hit(1, 0xb0, 43);
    b.t.render(200);
    b.settle();
    try equal(22, cc[43].?);
    const playing = pad[92].?;
    try expect(playing != 0);
    b.hit(1, 0xb0, 42);
    try expect(s.waits(0));
    b.t.ui.beats = 0.30; // Queued lamps go dark while the playing pulse stays lit.
    b.tick();
    try equal(22, cc[43].?);
    try equal(0, cc[42].?);
    try equal(playing, pad[92].?);
    try equal(0, pad[84].?);
    b.t.render(200);
    b.settle();
    try equal(7, cc[43].?);
    try equal(22, cc[42].?);
    b.say(1, &.{ 0xb0, 29, 127 });
    try equal(4, cc[20].?);
    b.hit(1, 0xb0, 20);
    try equal(null, s.strips.items[0].launched);
    try equal(22, cc[42].?);
    try equal(4, cc[20].?);
    b.t.render(200);
    b.settle();
    try equal(16, cc[42].?);
    try equal(0, cc[20].?);
    b.say(1, &.{ 0xb0, 29, 0 });
}

test "Push 1 track modifiers show the action on both button rows" {
    const b = try Bench.init(&.{user});
    defer b.deinit();
    const cc = &b.lamps[1][0xb0];
    b.say(1, &.{ 0xb0, 60, 127 });
    const unmuted = cc[102].?;
    b.hit(1, 0xb0, 20);
    try equal(10, cc[20].?);
    try expect(cc[102].? != unmuted);
    b.say(1, &.{ 0xb0, 60, 0, 0xb0, 61, 127 });
    const unsoloed = cc[102].?;
    b.hit(1, 0xb0, 102);
    try equal(16, cc[20].?);
    try expect(cc[102].? != unsoloed);
    b.say(1, &.{ 0xb0, 61, 0 });
}
