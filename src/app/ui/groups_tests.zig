//! Tests of groups in the window: in the grid and on the timeline, with the mouse, the
//! keys, the menus and a MIDI device.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Remote = @import("../remote.zig");
const Screen = @import("../screen.zig");
const Module = @import("../../rack/module.zig");
const Pair = @import("../../rack/signal.zig").Pair;
const Test = @import("tests.zig").Test;
const Desk = @import("map_tests.zig").Desk;
const model = @import("../timeline_tests.zig");
const Groups = Session.Groups;
const Timeline = Session.Timeline;
const Range = Timeline.Range;
const View = Ui.Timeline;
const grid = Ui.grid;
const bit = Session.bit;
const bar = Timeline.bar;
const lies = model.lies;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const same = std.testing.expectEqualStrings;
const alloc = std.testing.allocator;

fn tone(seconds: f32) !*Module.Tape.Sound {
    const x = try alloc.alloc(Pair, @intFromFloat(48000 * seconds));
    for (x, 0..) |*y, i| y.* = @splat(0.4 * @sin(@as(f32, @floatFromInt(i % 48000)) * 0.03));
    return .init(alloc, "/nowhere/Tone.wav", 48000, x);
}
/// A and B play notes, C and D have a sound each in the first row, D has one in the
/// second row as well, and R is a return.
fn init() !Test {
    const t = try Test.init();
    errdefer t.deinit();
    const s = t.s;
    s.engine.tempo.store(120, .monotonic);
    _ = try s.addTrack(.midi);
    for (0..2) |k| {
        const i = try s.addTrack(.audio);
        for (0..k + 1) |scene| try s.addSound(.{ .strip = i, .scene = scene }, try tone(2));
    }
    _ = try s.addTrack(.back);
    for (s.strips.items, "ABCDR") |*x, name| x.name = .from(&.{name});
    s.show(.{ .strip = 0, .scene = 0 });
    s.stopAll();
    s.backAll();
    try s.history.mark(s);
    try order(t, "A B C D R");
    return t;
}
/// The same with C and D in the group G.
fn grouped() !Test {
    const t = try init();
    errdefer t.deinit();
    const s = t.s;
    try equal(2, try Groups.gather(s, bit(2) | bit(3)));
    s.strips.items[2].name = .from("G");
    s.show(.{ .strip = 0, .scene = 0 });
    t.ui.mark(s);
    try order(t, "A B G(C D) R");
    return t;
}
/// The names of the tracks, those of a group in brackets behind the one that leads them,
/// with a star if that is folded.
fn order(t: Test, want: []const u8) !void {
    var buf: [256]u8 = undefined;
    var w = std.Io.Writer.fixed(&buf);
    const all = t.s.strips.items;
    for (all, 0..) |*x, i| {
        const in = i > 0 and all[i - 1].leader != 0;
        if (in and x.leader == 0) try w.writeAll(")");
        try w.writeAll(if (i == 0) "" else if (x.leader != 0 and !in) "(" else " ");
        try w.writeAll(if (x.name.len > 0) x.name.text() else "?");
        if (Groups.folded(t.s, i)) try w.writeAll("*");
    }
    if (all[all.len - 1].leader != 0) try w.writeAll(")");
    try same(want, w.buffered());
}
fn shifted(t: Test, action: Ui.Action) !void {
    t.ui.fine = true;
    defer t.ui.fine = false;
    try t.click(action);
}
fn undo(t: Test, want: []const u8) !void {
    t.ui.command(t.s, .undo);
    try order(t, want);
}

test "the open track goes into a group, or all that somebody has chosen with Shift" {
    const t = try init();
    defer t.deinit();
    const s = t.s;
    try t.click(.{ .header = 1 });
    t.ui.command(s, .group);
    try order(t, "A ?(B) C D R");
    try expect(s.open.strip == 1 and t.ui.picked(s) == bit(1) and t.ui.focus == .track and t.ui.status.len > 0);
    t.ui.command(s, .group);
    try same("There are no groups inside of groups.", t.ui.status);
    try undo(t, "A B C D R");
    // From the second one to the fourth, back to the third, and to the other side.
    try t.click(.{ .header = 1 });
    try shifted(t, .{ .header = 3 });
    try equal(bit(1) | bit(2) | bit(3), t.ui.picked(s));
    try shifted(t, .{ .header = 2 });
    try equal(bit(1) | bit(2), t.ui.picked(s));
    try shifted(t, .{ .header = 0 });
    try equal(bit(0) | bit(1), t.ui.picked(s));
    try equal(1, s.open.strip);
    // Returns and the master are in no group, so Shift is a click like any other there.
    try shifted(t, .{ .header = 4 });
    try expect(s.open.strip == 4 and t.ui.picked(s) == bit(4));
    t.ui.command(s, .group);
    try same("Only tracks go into a group. Returns and the master stay where they are.", t.ui.status);
    try shifted(t, .{ .header = 5 });
    try expect(t.ui.master and t.ui.picked(s) == 0);
    for ([_]Ui.Command{ .group, .ungroup }) |what| {
        t.ui.command(s, what);
        try same("Only tracks go into a group. Returns and the master stay where they are.", t.ui.status);
    }
    try order(t, "A B C D R");
    try t.click(.{ .header = 3 });
    try shifted(t, .{ .header = 2 });
    t.ui.command(s, .group);
    try order(t, "A B ?(C D) R");
    try undo(t, "A B C D R");
    t.ui.command(s, .redo);
    try order(t, "A B ?(C D) R");
    // An empty one of its own.
    try t.click(.{ .add_track = .group });
    try order(t, "A B ?(C D) ? R");
    try expect(s.open.strip == 5 and s.strip().sort() == .group);
}
test "tracks leave their group, and a group goes away without them" {
    const t = try grouped();
    defer t.deinit();
    const s = t.s;
    try t.click(.{ .header = 3 });
    t.ui.command(s, .ungroup);
    try order(t, "A B G(D) C R");
    try expect(s.open.strip == 4 and s.leads(4) == bit(s.strips.items.len) and std.mem.find(u8, t.ui.status, "in no group any more") != null);
    try undo(t, "A B G(C D) R");
    // Both of them, and an empty group stays.
    try t.click(.{ .header = 3 });
    try shifted(t, .{ .header = 4 });
    t.ui.command(s, .ungroup);
    try order(t, "A B G C D R");
    try expect(s.strips.items[2].group and t.ui.picked(s) == bit(3) | bit(4));
    // They are still chosen, so they go into another one.
    t.ui.command(s, .group);
    try order(t, "A B G ?(C D) R");
    try undo(t, "A B G C D R");
    try undo(t, "A B G(C D) R");
    // The group itself, whatever else is chosen.
    try t.click(.{ .header = 2 });
    t.ui.command(s, .ungroup);
    try order(t, "A B C D R");
    try expect(std.mem.startsWith(u8, t.ui.status, "This is no group any more."));
    try undo(t, "A B G(C D) R");
    try t.click(.{ .header = 1 });
    try shifted(t, .{ .header = 4 });
    try equal(bit(1) | bit(2) | bit(3) | bit(4), t.ui.picked(s));
    t.ui.command(s, .ungroup);
    try order(t, "A B C D R");
    try undo(t, "A B G(C D) R");
    try t.click(.{ .header = 0 });
    t.ui.command(s, .ungroup);
    try same("This track is in no group.", t.ui.status);
    // A track that leads others stays as well.
    try t.click(.{ .header = 2 });
    t.ui.command(s, .ungroup);
    _ = try Groups.move(s, 2, .{ .before = 2, .into = s.strips.items[1].module.id });
    try order(t, "A B(C) D R");
    try t.click(.{ .header = 1 });
    t.ui.command(s, .ungroup);
    try order(t, "A B C D R");
}
test "a group folds with its triangle, a double click and G, and with Option all do" {
    const t = try grouped();
    defer t.deinit();
    const s = t.s;
    const crusher = (try s.load(4, .{ .kind = .crusher }, null)).id;
    t.ui.mark(s);
    const steps = s.history.states.items.len;
    try t.click(.{ .header = 4 });
    const x = grid.column(t.ui, s, 5).x;
    try t.click(.{ .fold_track = 2 });
    try order(t, "A B G*(C D) R");
    try equal(2, s.open.strip);
    for (3..5) |i| {
        try t.gone(.{ .header = i });
        try t.gone(.{ .cell = .{ .strip = i, .scene = 0 } });
    }
    try equal(grid.column(t.ui, s, 2).x, grid.column(t.ui, s, 4).x);
    try expect(grid.column(t.ui, s, 5).x < x or grid.free(t.ui, s).w > 200);
    // G works for the group and for a track in it.
    try expect(t.ui.key(s, 'g', .{}));
    try order(t, "A B G(C D) R");
    try t.click(.{ .header = 3 });
    try expect(t.ui.key(s, 'g', .{}));
    try order(t, "A B G*(C D) R");
    try equal(2, s.open.strip);
    try t.press(.{ .cell = .{ .strip = 2, .scene = 5 } }, 2);
    try order(t, "A B G(C D) R");
    // The arrows go over what hides.
    t.ui.command(s, .fold);
    try expect(t.ui.key(s, 0xf703, .{}));
    try equal(5, s.open.strip);
    try expect(t.ui.key(s, 0xf702, .{}) and t.ui.key(s, 0xf702, .{}));
    try equal(1, s.open.strip);
    // What somebody opens comes out of it.
    t.ui.show(s, crusher);
    try order(t, "A B G(C D) R");
    try equal(4, s.open.strip);
    // None of this is a step to take back.
    try equal(steps, s.history.states.items.len);
    try t.click(.{ .header = 0 });
    try expect(t.ui.key(s, 'g', .{}));
    try expect(std.mem.startsWith(u8, t.ui.status, "This track is in no group."));
    // Another one. All of them do what this one does.
    t.ui.command(s, .group);
    try order(t, "?(A) B G(C D) R");
    try t.click(.{ .fold_track = 0 });
    try order(t, "?*(A) B G(C D) R");
    t.ui.twin = true;
    try t.click(.{ .fold_track = 3 });
    try order(t, "?*(A) B G*(C D) R");
    try t.click(.{ .fold_track = 3 });
    t.ui.twin = false;
    try order(t, "?(A) B G(C D) R");
    // The same on the timeline.
    try t.click(.{ .view = .timeline });
    try t.click(.{ .fold_track = 3 });
    for (4..6) |i| try t.gone(.{ .header = i });
    try order(t, "?(A) B G*(C D) R");
}
test "a place of a group launches what its tracks have there, and its square stops them" {
    const t = try grouped();
    defer t.deinit();
    const s = t.s;
    // A bar is a second.
    s.engine.tempo.store(240, .monotonic);
    const launched = struct {
        fn f(x: Test, want: [2]?usize) !void {
            for (want, x.s.strips.items[3..5]) |w, *y| try equal(w, y.launched);
        }
    }.f;
    for ([_]grid.Look{ .idle, .idle, .empty }, 0..) |look, scene| try equal(look, grid.look(s, .{ .strip = 2, .scene = scene }));
    // It does the same with its tracks in sight and without them.
    for (0..2) |_| {
        try t.click(.{ .launch = .{ .strip = 2, .scene = 0 } });
        try launched(t, .{ 0, 0 });
        t.render(48000 / 512 + 2);
        try equal(.plays, grid.look(s, .{ .strip = 2, .scene = 0 }));
        // One of them waits for the next bar, and the other one falls silent.
        try t.click(.{ .launch = .{ .strip = 2, .scene = 1 } });
        try launched(t, .{ null, 1 });
        try equal(.waits, grid.look(s, .{ .strip = 2, .scene = 1 }));
        t.ui.draw(s);
        try t.click(.{ .stop = 2 });
        try launched(t, .{ null, null });
        t.render(48000 / 512 + 2);
        try t.click(.{ .fold_track = 2 });
        t.ui.draw(s);
    }
    // There are no clips on it.
    try t.click(.{ .cell = .{ .strip = 2, .scene = 3 } });
    t.ui.command(s, .new_clip);
    try same("A group has no clips of its own. Put them on one of its tracks.", t.ui.status);
    try t.pull(.{ .cell = .{ .strip = 0, .scene = 0 } }, .{ .cell = .{ .strip = 2, .scene = 3 } });
    try expect(s.at(.{ .strip = 0, .scene = 0 }) != null and t.ui.status.len > 0);

    // A track that leads others plays along with them.
    const c = s.strips.items[3].module.id;
    t.ui.command(s, .undo);
    if (Groups.folded(s, 2)) t.ui.foldTrack(s, 2);
    try t.click(.{ .header = 2 });
    t.ui.command(s, .ungroup);
    try order(t, "A B C D R");
    _ = try Groups.move(s, 3, .{ .before = 3, .into = c });
    try order(t, "A B C(D) R");
    try t.click(.{ .fold_track = 2 });
    try equal(.idle, grid.look(s, .{ .strip = 2, .scene = 1 }));
    try t.click(.{ .launch = .{ .strip = 2, .scene = 0 } });
    try expect(s.strips.items[2].launched == 0 and s.strips.items[3].launched == 0);
    try t.click(.{ .launch = .{ .strip = 2, .scene = 1 } });
    try expect(s.strips.items[2].launched == null and s.strips.items[3].launched == 1);
    try t.click(.{ .stop = 2 });
    try expect(s.strips.items[3].launched == null);
}
test "a key of a device launches, stops and brings back a whole group" {
    const t = try grouped();
    defer t.deinit();
    const s = t.s;
    const d = try Desk.init(t);
    defer d.deinit();
    const g = s.strips.items[2].module.id;
    for ([_]Remote.Target{ .{ .clip = .{ .id = g, .scene = 0 } }, .{ .stop = g }, .{ .home = g } }, 1..) |to, k| _ = try d.link(to, .{ 0x90, @intCast(k) }, null);
    const strike = struct {
        fn f(x: Desk, key: u8) void {
            x.say(Desk.knobs, &.{ 0x90, key, 100, 0x80, key, 0 });
        }
    }.f;
    strike(d, 1);
    try expect(s.strips.items[3].launched == 0 and s.strips.items[4].launched == 0);
    t.render(4);
    d.tick();
    strike(d, 2);
    try expect(s.strips.items[3].launched == null and s.strips.items[4].launched == null);
    // What the timeline has comes back for all of them.
    const c = s.at(.{ .strip = 3, .scene = 0 }).?;
    for (3..5) |i| _ = try Timeline.add(s, i, 0, c, bar);
    strike(d, 1);
    strike(d, 2);
    try expect(s.astray(3) and s.astray(4) and Groups.astray(s, 2));
    strike(d, 3);
    try expect(!Groups.astray(s, 2));
    // In map mode, its places are chosen like all others.
    t.ui.command(s, .map);
    try t.click(.{ .launch = .{ .strip = 2, .scene = 1 } });
    try equal(Remote.Target{ .clip = .{ .id = g, .scene = 1 } }, t.ui.map.chosen.?);
}
/// So far through a track of the grid, or down a line of the timeline.
fn across(t: Test, i: usize, share: f32) [2]i32 {
    t.ui.draw(t.s);
    if (t.ui.view == .timeline) {
        const r = View.rowOf(t.ui, t.s, i);
        return .{ r.x - 30, r.y + @as(i32, @intFromFloat(@as(f32, @floatFromInt(r.h)) * share)) };
    }
    const c = grid.column(t.ui, t.s, i);
    return .{ c.x + @as(i32, @intFromFloat(@as(f32, @floatFromInt(c.w)) * share)), c.y + 60 };
}
/// Below all tracks, or to the right of them.
fn behind(t: Test) [2]i32 {
    t.ui.draw(t.s);
    const f = if (t.ui.view == .timeline) View.free(t.ui, t.s) else grid.free(t.ui, t.s);
    return .{ f.x + 20, f.y + f.h - 4 };
}
test "tracks are dragged into a group, out of it and past it, on both pages" {
    const t = try grouped();
    defer t.deinit();
    const s = t.s;
    const Drag = struct {
        fn to(x: Test, i: usize, p: [2]i32, want: []const u8) !void {
            const a = try x.spot(.{ .header = i });
            const was = x.s.history.now;
            x.drag(a, p);
            _ = x.ui.tick(x.s);
            try order(x, want);
            // Each of them is a step of its own.
            if (x.s.history.now != was) {
                x.ui.command(x.s, .undo);
                try equal(was, x.s.history.now);
            }
        }
    };
    for ([_]Ui.View{ .grid, .timeline }) |page| {
        try t.click(.{ .view = page });
        t.ui.draw(s);
        const all = "A B G(C D) R";
        try order(t, all);
        // Between others, and behind all of them.
        for ([_]f32{ 0.1, 0.9 }) |share| {
            try Drag.to(t, 0, across(t, 1, share), "B A G(C D) R");
            try Drag.to(t, 1, across(t, 0, share), "B A G(C D) R");
        }
        try Drag.to(t, 0, behind(t), "B G(C D) A R");
        // Into the group, at its beginning, in the middle and at its end.
        try Drag.to(t, 0, across(t, 2, 0.9), "B G(A C D) R");
        try Drag.to(t, 0, across(t, 3, 0.9), "B G(C A D) R");
        try Drag.to(t, 0, across(t, 4, 0.9), "B G(C D A) R");
        try Drag.to(t, 0, across(t, 2, 0.1), "B A G(C D) R");
        // Within it, and out of it on both sides.
        try Drag.to(t, 3, across(t, 4, 0.9), "A B G(D C) R");
        try Drag.to(t, 4, across(t, 1, 0.9), "A B D G(C) R");
        try Drag.to(t, 3, behind(t), "A B G(D) C R");
        // The group takes its tracks along.
        try Drag.to(t, 2, across(t, 0, 0.1), "G(C D) A B R");
        try Drag.to(t, 2, across(t, 4, 0.9), all);
        // Returns stay behind the tracks.
        try Drag.to(t, 5, across(t, 0, 0.1), all);
        try Drag.to(t, 0, across(t, 5, 0.9), all);
        // Folded: over its middle is into it.
        try t.click(.{ .fold_track = 2 });
        try Drag.to(t, 0, across(t, 2, 0.5), "B G*(C D A) R");
        try Drag.to(t, 0, across(t, 2, 0.05), "B A G*(C D) R");
        try Drag.to(t, 0, across(t, 2, 0.95), "B G*(C D) A R");
        try Drag.to(t, 2, across(t, 0, 0.1), "G*(C D) A B R");
        try t.click(.{ .fold_track = 2 });
    }
    // The way of its sound goes with it, and the window says so.
    const page = t.ui.view;
    try equal(.timeline, page);
    const from = try t.spot(.{ .header = 0 });
    const to = across(t, 3, 0.9);
    t.ui.down(s, from[0], from[1], 1);
    t.ui.move(s, to[0], to[1]);
    const goal = t.ui.aim(s, .{ .track = 0 }, to[0], to[1]).?;
    try expect(goal.fits and goal.ink == grid.colorAt(s, 2) and goal.to.gap.into == s.strips.items[2].module.id);
    t.ui.draw(s);
    t.ui.up(s, to[0], to[1]);
    try order(t, "B G(C A D) R");
    try same("A is in G now, and goes through it.", t.ui.status);
    try equal(bit(1), s.leads(3));
    t.drag(try t.spot(.{ .header = 3 }), across(t, 0, 0.1));
    try same("A is in no group any more.", t.ui.status);
    try equal(bit(s.strips.items.len), s.leads(0));
}
test "Delete and Duplicate are about all tracks that are chosen" {
    const t = try grouped();
    defer t.deinit();
    const s = t.s;
    try t.click(.{ .header = 0 });
    try shifted(t, .{ .header = 1 });
    t.ui.command(s, .duplicate);
    try order(t, "A B G(C D) A B R");
    // The copies are chosen now.
    try equal(bit(5) | bit(6), t.ui.picked(s));
    t.ui.command(s, .group);
    try order(t, "A B G(C D) ?(A B) R");
    try undo(t, "A B G(C D) A B R");
    try undo(t, "A B G(C D) R");
    // A group brings its tracks along once, and a track in it stays there.
    try t.click(.{ .header = 2 });
    try shifted(t, .{ .header = 4 });
    t.ui.command(s, .duplicate);
    try order(t, "A B G(C D) G(C D) R");
    try undo(t, "A B G(C D) R");
    try t.click(.{ .header = 3 });
    try shifted(t, .{ .header = 4 });
    t.ui.command(s, .duplicate);
    try order(t, "A B G(C C D D) R");
    try undo(t, "A B G(C D) R");
    // The cross in one of the titles is about all of them.
    try t.click(.{ .header = 1 });
    try shifted(t, .{ .header = 0 });
    try t.click(.{ .remove_track = 1 });
    try order(t, "G(C D) R");
    try undo(t, "A B G(C D) R");
    try t.click(.{ .header = 2 });
    try expect(t.ui.key(s, 0x7f, .{}));
    try order(t, "A B R");
    try undo(t, "A B G(C D) R");
    // Folded, too.
    try t.click(.{ .fold_track = 2 });
    try t.click(.{ .header = 1 });
    try shifted(t, .{ .header = 2 });
    t.ui.command(s, .delete);
    try order(t, "A R");
    // It comes back with all that it has in sight.
    try undo(t, "A B G(C D) R");
    try t.click(.{ .fold_track = 2 });
    // The last track with clips stays, and then all of them do.
    try t.click(.{ .header = 0 });
    try shifted(t, .{ .header = 2 });
    t.ui.command(s, .delete);
    try same("The last track stays.", t.ui.status);
    try order(t, "A B G*(C D) R");
    // A return goes alone, and the master not at all.
    try t.click(.{ .header = 5 });
    t.ui.command(s, .delete);
    try order(t, "A B G*(C D)");
    try undo(t, "A B G*(C D) R");
    try t.click(.{ .header = 6 });
    for ([_]Ui.Command{ .delete, .duplicate }) |what| t.ui.command(s, what);
    try order(t, "A B G*(C D) R");
    // Not some of them, if there is no room for all.
    while (s.strips.items.len < Session.max_strips - 1) _ = try s.addTrack(.midi);
    try t.click(.{ .header = 0 });
    try shifted(t, .{ .header = 1 });
    t.ui.command(s, .duplicate);
    try equal(Session.max_strips - 1, s.strips.items.len);
    try expect(t.ui.status.len > 0);
}

/// A has clips in bars 1 to 2 and 4 to 5, C one in bars 3 to 4, and D in bars 4 to 5 and
/// in bar 7. The timeline is in front.
fn laid() !Test {
    const t = try grouped();
    errdefer t.deinit();
    const s = t.s;
    s.show(.{ .strip = 0, .scene = 0 });
    s.setLength(32);
    const c = s.at(.{ .strip = 0, .scene = 0 }).?;
    for ([_]i64{ 0, 3 }) |n| _ = try Timeline.add(s, 0, n * bar, c, null);
    const x = s.at(.{ .strip = 3, .scene = 0 }).?;
    for ([_][3]i64{ .{ 3, 2, 2 }, .{ 4, 3, 2 }, .{ 4, 6, 1 } }) |b| _ = try Timeline.add(s, @intCast(b[0]), b[1] * bar, x, b[2] * bar);
    s.stopAll();
    s.backAll();
    try t.click(.{ .view = .timeline });
    t.ui.draw(s);
    try s.history.mark(s);
    try still(t);
    return t;
}
fn still(t: Test) !void {
    try lies(t.s, 0, &.{ .{ 0, 2 * bar, 0 }, .{ 3 * bar, 2 * bar, 0 } });
    try lies(t.s, 1, &.{});
    try lies(t.s, 3, &.{.{ 2 * bar, 2 * bar, 0 }});
    try lies(t.s, 4, &.{ .{ 3 * bar, 2 * bar, 0 }, .{ 6 * bar, bar, 0 } });
}
const Where = enum { title, body };
fn point(t: Test, strip: usize, tick: i64, where: Where) [2]i32 {
    t.ui.draw(t.s);
    const r = View.rowOf(t.ui, t.s, strip);
    return .{ @divFloor(View.scale(t.ui).x(@floatFromInt(tick)), 2) + 1, if (where == .title) r.y + @min(View.title / 2, @divTrunc(r.h, 4)) else r.y + r.h - 5 };
}
fn clicks(t: Test, p: [2]i32, n: usize) void {
    for (1..n + 1) |k| {
        t.ui.down(t.s, p[0], p[1], k);
        t.ui.up(t.s, p[0], p[1]);
    }
}
fn range(t: Test, from: i64, to: i64, first: usize, last: usize) !void {
    try equal(Range{ .from = from, .to = to, .first = first, .last = last }, t.ui.timeline.range);
}

test "the bars at the top of a group's line move the clips of all its tracks" {
    const t = try laid();
    defer t.deinit();
    const s = t.s;
    // It does the same with its tracks in sight and without them.
    for (0..2) |k| {
        clicks(t, point(t, 2, 4 * bar, .title), 1);
        try range(t, 2 * bar, 5 * bar, 2, 4);
        try expect(s.open.strip == 2 and s.time.open == null and s.time.start == 2 * bar and t.ui.focus == .timeline);
        t.drag(point(t, 2, 4 * bar, .title), point(t, 2, 5 * bar, .title));
        try lies(s, 3, &.{.{ 3 * bar, 2 * bar, 0 }});
        try lies(s, 4, &.{ .{ 4 * bar, 2 * bar, 0 }, .{ 6 * bar, bar, 0 } });
        try range(t, 3 * bar, 6 * bar, 2, 4);
        t.ui.command(s, .undo);
        try still(t);
        // A copy, and wherever the mouse goes, they stay on their tracks.
        t.ui.twin = true;
        t.drag(point(t, 2, 6 * bar + 1920, .title), .{ point(t, 2, 9 * bar + 1920, .title)[0], point(t, 0, 0, .title)[1] });
        t.ui.twin = false;
        try lies(s, 0, &.{ .{ 0, 2 * bar, 0 }, .{ 3 * bar, 2 * bar, 0 } });
        try lies(s, 3, &.{.{ 2 * bar, 2 * bar, 0 }});
        try lies(s, 4, &.{ .{ 3 * bar, 2 * bar, 0 }, .{ 6 * bar, bar, 0 }, .{ 9 * bar, bar, 0 } });
        t.ui.command(s, .undo);
        try still(t);
        // What Shift takes along goes with it.
        clicks(t, point(t, 2, 4 * bar, .title), 1);
        t.ui.fine = true;
        clicks(t, point(t, 2, 6 * bar + 1920, .title), 1);
        t.ui.fine = false;
        try range(t, 2 * bar, 7 * bar, 2, 4);
        t.drag(point(t, 2, 6 * bar + 1920, .title), point(t, 2, 5 * bar + 1920, .title));
        try lies(s, 3, &.{.{ bar, 2 * bar, 0 }});
        try lies(s, 4, &.{ .{ 2 * bar, 2 * bar, 0 }, .{ 5 * bar, bar, 0 } });
        t.ui.command(s, .undo);
        try still(t);
        clicks(t, point(t, 2, 6 * bar + 1920, .title), 2);
        try equal(k == 0, Groups.folded(s, 2));
    }
    try model.whole(s);
}
test "a mark on the line of a group is about all of its tracks" {
    const t = try laid();
    defer t.deinit();
    const s = t.s;
    for (0..2) |_| {
        clicks(t, point(t, 2, 8 * bar, .body), 1);
        try range(t, 8 * bar, 8 * bar, 2, 4);
        t.drag(point(t, 2, 5 * bar + 1920, .body), point(t, 2, 8 * bar, .body));
        try expect(t.ui.timeline.range.first == 2 and t.ui.timeline.range.last == 4 and t.ui.timeline.range.to == 8 * bar);
        try expect(t.ui.key(s, 0x7f, .{}));
        try lies(s, 3, &.{.{ 2 * bar, 2 * bar, 0 }});
        try lies(s, 4, &.{.{ 3 * bar, 2 * bar, 0 }});
        t.ui.command(s, .undo);
        try still(t);
        // Copied, moved with the arrows, and never to other tracks.
        clicks(t, point(t, 2, 4 * bar, .title), 1);
        t.ui.command(s, .duplicate);
        try lies(s, 3, &.{ .{ 2 * bar, 2 * bar, 0 }, .{ 5 * bar, 2 * bar, 0 } });
        try lies(s, 4, &.{ .{ 3 * bar, 2 * bar, 0 }, .{ 6 * bar, 2 * bar, 0 } });
        try range(t, 5 * bar, 8 * bar, 2, 4);
        t.ui.command(s, .undo);
        try still(t);
        clicks(t, point(t, 2, 4 * bar, .title), 1);
        try expect(t.ui.key(s, 0xf703, .{ .shift = true }) and t.ui.key(s, 0xf701, .{}) and t.ui.key(s, 0xf700, .{}));
        try lies(s, 0, &.{ .{ 0, 2 * bar, 0 }, .{ 3 * bar, 2 * bar, 0 } });
        try lies(s, 3, &.{.{ 3 * bar, 2 * bar, 0 }});
        t.ui.command(s, .undo);
        try still(t);
        try t.click(.{ .fold_track = 2 });
    }
    // From a track above the group to it, all of it is marked.
    t.drag(point(t, 1, 0, .body), point(t, 2, bar, .body));
    try range(t, 0, bar, 1, 4);
    // Tracks that are marked go into a group.
    t.drag(point(t, 0, 0, .body), point(t, 1, bar, .body));
    try range(t, 0, bar, 0, 1);
    try equal(bit(0) | bit(1), t.ui.picked(s));
    t.ui.command(s, .group);
    try order(t, "?(A B) G(C D) R");
    try undo(t, "A B G(C D) R");
    try still(t);
    try model.whole(s);
}
test "clips go to the tracks of a group and past it, but not onto the group itself" {
    const t = try laid();
    defer t.deinit();
    const s = t.s;
    const no = "A group has no clips of its own. Put them on one of its tracks.";
    // With its tracks in sight, and then over the folded one.
    for (0..2) |_| {
        t.drag(point(t, 0, bar, .title), point(t, 2, bar, .body));
        try same(no, t.ui.status);
        try still(t);
        clicks(t, point(t, 2, 8 * bar, .body), 1);
        t.ui.command(s, .new_clip);
        try same(no, t.ui.status);
        try t.click(.{ .fold_track = 2 });
    }
    // Another track for sounds in front of it. The arrows step over the group.
    _ = try s.addTrack(.audio);
    try equal(2, try Groups.move(s, 5, .{ .before = 2 }));
    s.strips.items[2].name = .from("E");
    try order(t, "A B E G(C D) R");
    clicks(t, point(t, 4, 2 * bar + 1920, .title), 1);
    try expect(t.ui.key(s, 0xf700, .{}));
    try lies(s, 4, &.{});
    try lies(s, 2, &.{.{ 2 * bar, 2 * bar, 0 }});
    try expect(t.ui.key(s, 0xf701, .{}));
    try lies(s, 4, &.{.{ 2 * bar, 2 * bar, 0 }});
    // Not into one that is folded, for nobody would see it.
    try expect(t.ui.key(s, 0xf700, .{}));
    try t.click(.{ .fold_track = 3 });
    clicks(t, point(t, 2, 2 * bar + 1920, .title), 1);
    try expect(t.ui.key(s, 0xf701, .{}));
    try lies(s, 2, &.{.{ 2 * bar, 2 * bar, 0 }});
    // Without anything marked, the arrows go from line to line.
    clicks(t, point(t, 0, 8 * bar, .body), 1);
    for ([_][2]usize{ .{ 1, 1 }, .{ 2, 2 }, .{ 3, 5 }, .{ 3, 5 } }) |x| {
        try expect(t.ui.key(s, 0xf701, .{}));
        try range(t, 8 * bar, 8 * bar, x[0], x[1]);
        try equal(x[0], s.open.strip);
    }
    try model.whole(s);
}
test "a group needs little room while its tracks show, and the edge of a head makes all taller" {
    const t = try laid();
    defer t.deinit();
    const s = t.s;
    const v = &t.ui.timeline;
    const tall = v.tall;
    for ([_]i32{ tall, tall, 24, tall, tall, 24, 24 }, 0..) |h, i| try equal(h, View.rowOf(t.ui, s, i).h);
    const top = View.rowOf(t.ui, s, 2).y;
    try equal(top + 24 + View.gap, View.rowOf(t.ui, s, 3).y);
    // The lower edge of a head stays below the mouse, whatever is above it.
    for ([_]usize{ 0, 1, 4 }) |i| {
        t.ui.draw(s);
        const was = View.rowOf(t.ui, s, i);
        const p = [2]i32{ was.x - 40, was.y + was.h - 1 };
        try equal(Ui.Action{ .timeline = .tall }, t.ui.over(p[0], p[1]).?.action);
        const rows: i32 = switch (i) {
            0, 1 => @as(i32, @intCast(i)) + 1,
            else => 4,
        };
        t.drag(p, .{ p[0], p[1] + 8 * rows });
        try equal(tall + 8, v.tall);
        t.ui.draw(s);
        const now = View.rowOf(t.ui, s, i);
        try equal(was.y + was.h + 8 * rows, now.y + now.h);
        t.drag(.{ p[0], p[1] + 8 * rows }, p);
        try equal(tall, v.tall);
    }
    // One that is as low as a return has no such edge.
    t.ui.draw(s);
    for ([_]usize{ 2, 5, 6 }) |i| {
        const r = View.rowOf(t.ui, s, i);
        try expect(!std.meta.eql(Ui.Action{ .timeline = .tall }, t.ui.over(r.x - 40, r.y + r.h - 1).?.action));
    }
    // Folded, it is as tall as a track, and there are clips in it.
    try t.click(.{ .fold_track = 2 });
    t.ui.draw(s);
    try equal(tall, View.rowOf(t.ui, s, 2).h);
    try equal(View.rowOf(t.ui, s, 2), View.rowOf(t.ui, s, 4));
    const r = View.rowOf(t.ui, s, 2);
    try equal(Ui.Action{ .timeline = .tall }, t.ui.over(r.x - 40, r.y + r.h - 1).?.action);
    t.drag(.{ r.x - 40, r.y + r.h - 1 }, .{ r.x - 40, r.y + r.h - 1 + 300 });
    try expect(v.tall > tall);
    t.ui.draw(s);
}
test "a group that was folded in the grid stays like that on the timeline" {
    const t = try laid();
    defer t.deinit();
    const s = t.s;
    clicks(t, point(t, 4, 6 * bar + 1920, .title), 1);
    const id = s.time.open.?;
    // The clip that was open is open again after a look at the grid.
    try t.click(.{ .view = .grid });
    try expect(s.time.open == null);
    try t.click(.{ .view = .timeline });
    try equal(id, s.time.open.?);
    try t.click(.{ .view = .grid });
    try t.click(.{ .fold_track = 2 });
    try t.click(.{ .view = .timeline });
    try order(t, "A B G*(C D) R");
    try expect(s.open.strip == 2 and s.time.open == null);
    // It is not lost, though.
    try t.click(.{ .fold_track = 2 });
    clicks(t, point(t, 4, 6 * bar + 1920, .title), 1);
    try equal(id, s.time.open.?);
}
test "what a track is in the song can be said by hand" {
    const t = try grouped();
    defer t.deinit();
    const s = t.s;
    const roles = [_]?Session.Stem{ .voice, .drums, .bass, .rest, null };
    for ([_]usize{ 1, 2, 3 }) |i| {
        try t.click(.{ .header = i });
        for (roles) |want| {
            try t.click(.role);
            try equal(want, s.strips.items[i].stem);
        }
    }
    try t.click(.role);
    try equal(.voice, s.strips.items[3].stem.?);
    t.ui.command(s, .undo);
    try equal(null, s.strips.items[3].stem);
    // Below a clip as well, but not for a return, for the master, or on other pages.
    try t.click(.{ .cell = .{ .strip = 0, .scene = 0 } });
    try equal(.clip, t.ui.tab);
    try t.click(.role);
    try equal(.voice, s.strips.items[0].stem.?);
    try t.click(.{ .tab = .midi });
    try t.gone(.role);
    for ([_]usize{ 5, 6 }) |i| {
        try t.click(.{ .header = i });
        try t.gone(.role);
    }
}
test "groups stay inside of a window of any size, folded or not, whatever plays" {
    const t = try laid();
    defer t.deinit();
    const s = t.s;
    // A second group, a track that leads others, and as many tracks as there can be.
    _ = try Groups.gather(s, bit(0) | bit(1));
    while (s.strips.items.len < Session.max_strips) {
        const i = try s.addTrack(.audio);
        try s.addSound(.{ .strip = i, .scene = 3 }, try tone(1));
        _ = try Timeline.add(s, i, @as(i64, @intCast(i)) * 1000, s.at(.{ .strip = i, .scene = 3 }).?, null);
    }
    const n = Groups.tracks(s);
    for (n - 3..n) |i| _ = try Groups.move(s, i, .{ .before = i, .into = s.strips.items[n - 4].module.id });
    s.launch(.{ .strip = n - 1, .scene = 3 });
    s.launch(.{ .strip = n - 4, .scene = 3 });
    s.engine.playing.store(true, .release);
    t.render(100);
    for ([_][2]i32{ .{ Screen.least.w, Screen.least.h }, .{ 1360, 820 }, .{ Screen.most.w, Screen.most.h }, .{ 1000, 2000 }, .{ 3000, 640 } }) |size| {
        t.ui.screen.resize(size[0], size[1]);
        for (0..32) |k| {
            for (0..s.strips.items.len) |i| Groups.fold(s, i, (k >> @intCast(i % 3)) & 1 == 0);
            t.ui.low = k & 8 == 0;
            t.ui.visit(s, if (k & 16 == 0) .grid else .timeline);
            t.ui.timeline.tall = ([_]i32{ 24, 40, 90, 220 })[k % 4];
            t.ui.timeline.under = if (k % 5 == 0) 9000 else 0;
            t.ui.grid_x = if (k % 5 == 1) 9000 else 0;
            t.ui.timeline.per = ([_]f64{ 0.00004, 0.02, 0.6 })[k % 3];
            grid.scroll(t.ui, s, 0, 0);
            t.ui.draw(s);
            try expect(t.ui.count < t.ui.hits.len);
            for (t.ui.hits[0..t.ui.count]) |*h| try expect(h.at.x >= 0 and h.at.y >= 0 and h.at.w > 0 and h.at.h > 0 and h.at.x + h.at.w <= size[0] and h.at.y + h.at.h <= size[1]);
        }
    }
}
