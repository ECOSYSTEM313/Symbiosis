const std = @import("std");
const Ui = @import("../ui.zig");
const Roll = @import("tests.zig").Roll;
const Track = @import("../../rack/track.zig");
const expect = std.testing.expect;
const equal = std.testing.expectEqual;

test "piano tools and grid remain reachable with PADS open in the smallest layout" {
    const r = try Roll.init();
    const t = r.t;
    defer t.deinit();
    t.ui.screen.resize(1000, 640);
    try t.click(.{ .pane = .minimum });
    try t.click(.{ .favorites = .toggle });
    try expect(Ui.Favorites.visible(t.ui, t.s));
    _ = try t.spot(.{ .favorites = .{ .pad = 7 } });
    const before = t.ui.roll.step;
    try t.click(.next_step);
    try expect(before != t.ui.roll.step);
    // One word after the other, and nothing reaches past the edge.
    for ([_][]const Ui.notes.Tool{ &.{ .quarters, .offbeats, .tresillo, .clave }, &.{ .legato, .reverse, .humanize }, &.{ .third, .fifth, .octave } }) |page| {
        for (page) |tool| try expect((try t.spot(.{ .note_tool = tool }))[0] < 990);
        _ = try t.spot(.{ .note_tool = .longer });
        try expect((try t.spot(.{ .favorites = .toggle }))[0] < 990);
        try t.click(.next_tools);
    }
    try equal(.stabs, t.ui.roll.page);
    // A wide window shows all of them at once.
    t.ui.screen.resize(1920, 1080);
    for (std.enums.values(Ui.notes.Tool)) |tool| _ = try t.spot(.{ .note_tool = tool });
    try t.gone(.next_tools);
    t.ui.screen.resize(1000, 640);
    _ = try t.spot(.{ .segment = .all });
    try t.click(.{ .favorites = .toggle });
    try expect(!Ui.Favorites.visible(t.ui, t.s));
}

test "piano tools resize the marked lane by grid or fine steps without eating the next note" {
    const r = try Roll.init();
    const t = r.t;
    defer t.deinit();
    const c = r.clip();
    try expect(c.add(.{ .lane = 1, .start = 7, .pitch = 60, .length = 257, .velocity = 81, .marked = true }));
    try expect(c.add(.{ .lane = 0, .start = 9, .pitch = 60, .length = 300, .velocity = 82, .marked = true }));
    try expect(c.add(.{ .lane = 1, .start = 20, .pitch = 68, .length = 127, .velocity = 89, .marked = true }));
    try expect(c.add(.{ .lane = 1, .start = 400, .pitch = 60, .length = 91, .velocity = 71 }));
    try t.s.history.mark(t.s);
    try expect(t.ui.key(t.s, '=', .{}));
    try equal(393, c.played[0].length);
    try equal(300, c.played[1].length);
    try equal(367, c.played[2].length);
    try equal(91, c.played[3].length);
    try expect(t.ui.key(t.s, '-', .{ .shift = true }));
    try equal(378, c.played[0].length);
    try t.click(.{ .note_tool = .shorter });
    try equal(138, c.played[0].length);
    try t.click(.{ .note_tool = .longer });
    try equal(378, c.played[0].length);
    try equal(7, c.played[0].start);
    try equal(81, c.played[0].velocity);
    try expect(try t.s.history.undo(t.s));
    try equal(138, r.clip().played[0].length);
    t.ui.roll.step = 11;
    try expect(t.ui.key(t.s, '-', .{}));
    try equal(15, r.clip().played[0].length);
    try expect(t.ui.key(t.s, '+', .{}));
    try equal(393, r.clip().played[0].length);
    try equal(4, r.clip().count);
}

test "piano tools stamp each rhythm with strum, accents and independent expression in one undo" {
    const r = try Roll.init();
    const t = r.t;
    defer t.deinit();
    t.ui.screen.resize(1000, 640);
    var bend = Track.Mpe.Gesture{ .member = .{ .id = 19, .channel = 4 }, .release = 67 };
    bend.put(.{ .axis = .pitch, .at = 1300, .value = 9333 });
    try expect(r.clip().addGesture(.{ .lane = 1, .start = 67, .pitch = 63, .length = 176, .velocity = 81, .touch = .accent, .marked = true }, &bend));
    try expect(r.clip().add(.{ .lane = 1, .start = 82, .pitch = 70, .length = 189, .velocity = 75, .chance = 84, .marked = true }));
    try expect(Ui.notes.copy(t.ui, t.s));
    try t.s.history.mark(t.s);
    const rhythms = [_][]const u32{ &.{ 0, 4, 8, 12 }, &.{ 0, 2, 6, 10, 14 }, &.{ 0, 6, 12 }, &.{ 0, 3, 6, 10, 12 } };
    for ([_]Ui.notes.Tool{ .quarters, .offbeats, .tresillo, .clave }, rhythms, "1234") |tool, steps, key| {
        try t.click(.{ .note_tool = tool });
        const c = r.clip();
        try equal(steps.len * 2, c.count);
        try equal(1, c.gestures.used);
        try equal(2, t.ui.roll.shelf_count);
        for (steps, 0..) |step, i| {
            const a = c.played[i * 2];
            const b = c.played[i * 2 + 1];
            try equal(67 + step * Track.ticks_per_step, a.start);
            try equal(15, b.start - a.start);
            try equal(7, b.pitch - a.pitch);
            try expect(a.marked and b.marked and a.touch == .accent and b.chance == 84);
            try equal(176, a.length);
            try equal(189, b.length);
            try equal(81, a.velocity);
            try equal(75, b.velocity);
            try equal(67, a.expression.release);
            try equal(9333, a.expression.points(&c.gestures)[0].value);
        }
        try expect(try t.s.history.undo(t.s));
        try equal(2, r.clip().count);
        try expect(t.ui.key(t.s, key, .{}));
        try equal(steps.len * 2, r.clip().count);
        for (steps, 0..) |step, i| try equal(67 + step * Track.ticks_per_step, r.clip().played[i * 2].start);
        try expect(try t.s.history.undo(t.s));
    }
}

test "piano tools reject partial rhythms, occupied repeated keys and note overflow atomically" {
    const r = try Roll.init();
    const t = r.t;
    defer t.deinit();
    const c = r.clip();
    try expect(c.add(.{ .lane = 1, .start = 0, .pitch = 46, .length = 1400, .velocity = 80, .marked = true }));
    t.s.setLength(8);
    try t.click(.{ .note_tool = .quarters });
    try equal(1, c.count);
    try equal(1400, c.played[0].length);
    t.s.setLength(16);
    try expect(c.add(.{ .lane = 1, .start = 2880, .pitch = 46, .length = 100, .velocity = 80 }));
    try t.click(.{ .note_tool = .quarters });
    try equal(2, c.count);
    try equal(1400, c.played[0].length);
    c.played[1].pitch = 48;
    try t.click(.{ .note_tool = .quarters });
    try equal(5, c.count);
    try equal(960, c.played[0].length);
    c.count = 1;
    while (c.count < Track.Clip.max_played - 1) try expect(c.add(.{ .lane = 0, .start = 120, .pitch = 48, .length = 100, .velocity = 50 }));
    Ui.notes.pressTool(t.ui, t.s, .offbeats);
    try equal(Track.Clip.max_played - 1, c.count);
    try expect(c.played[0].marked);
    try equal(960, c.played[0].length);
}

const Hit = struct { u32, u32, u7 };
fn lay(r: Roll, lane: u2, hits: []const Hit) !void {
    r.clip().count = 0;
    for (hits) |h| try expect(r.clip().add(.{ .lane = lane, .start = h[0], .length = h[1], .pitch = h[2], .velocity = 80, .marked = true }));
    try r.t.s.history.mark(r.t.s);
}
fn holds(r: Roll, want: []const Hit) !void {
    errdefer for (r.clip().notes()) |n| std.debug.print("{d} {d} {d}\n", .{ n.start, n.length, n.pitch });
    try equal(want.len, r.clip().count);
    for (want, r.clip().notes()) |h, n| {
        try equal(h[0], n.start);
        try equal(h[1], n.length);
        try equal(h[2], n.pitch);
    }
}

test "piano tools legato: notes last until the next chord, and undo takes it back at once" {
    const r = try Roll.init();
    const t = r.t;
    defer t.deinit();
    t.ui.screen.resize(1920, 1080);
    const long: u32 = @intCast(r.clip().length());
    // A strummed chord, a note that is too long, and the last one.
    const was = [_]Hit{ .{ 0, 100, 48 }, .{ 20, 100, 52 }, .{ 960, 2000, 50 }, .{ 1920, 60, 47 } };
    try lay(r, 1, &was);
    // One of another lane is left alone and does not count.
    try expect(r.clip().add(.{ .lane = 0, .start = 480, .length = 30, .pitch = 72, .velocity = 80, .marked = true }));
    try t.s.history.mark(t.s);
    try t.click(.{ .note_tool = .legato });
    try holds(r, &.{ .{ 0, 960, 48 }, .{ 20, 940, 52 }, .{ 480, 30, 72 }, .{ 960, 960, 50 }, .{ 1920, long - 1920, 47 } });
    try expect(try t.s.history.undo(t.s));
    try equal(100, r.clip().played[0].length);
    try equal(2000, r.clip().played[3].length);
    // A single one lasts until whatever comes next.
    try lay(r, 1, &was);
    for (r.clip().played[1..4]) |*n| n.marked = false;
    try expect(t.ui.key(t.s, '5', .{}));
    try equal(960, r.clip().played[0].length);
    try equal(100, r.clip().played[1].length);
}

test "piano tools reverse: ends become starts, drums keep to their steps, and twice is as before" {
    const r = try Roll.init();
    const t = r.t;
    defer t.deinit();
    t.ui.screen.resize(1920, 1080);
    const was = [_]Hit{ .{ 240, 240, 48 }, .{ 480, 480, 50 }, .{ 960, 120, 52 } };
    try lay(r, 1, &was);
    try t.click(.{ .note_tool = .reverse });
    try holds(r, &.{ .{ 240, 120, 52 }, .{ 360, 480, 50 }, .{ 840, 240, 48 } });
    try expect(t.ui.key(t.s, '6', .{}));
    try holds(r, &was);
    // A single note has nothing to trade places with.
    try lay(r, 1, &.{.{ 240, 240, 48 }});
    try t.click(.{ .note_tool = .reverse });
    try holds(r, &.{.{ 240, 240, 48 }});
    try t.click(.{ .lane_of = 3 });
    try lay(r, 3, &.{ .{ 0, 240, 36 }, .{ 480, 30, 38 }, .{ 720, 500, 42 } });
    try t.click(.{ .note_tool = .reverse });
    try holds(r, &.{ .{ 0, 500, 42 }, .{ 240, 30, 38 }, .{ 720, 240, 36 } });
}

test "piano tools humanize: small moves that never let a voice run into itself" {
    const r = try Roll.init();
    const t = r.t;
    defer t.deinit();
    t.ui.screen.resize(1920, 1080);
    var hits: [32]Hit = undefined;
    // Without a gap between them, right up to the end of the clip.
    for (&hits, 0..) |*h, i| h.* = .{ @intCast(i * 240), 240, 48 };
    try lay(r, 1, &hits);
    const long: u32 = @intCast(r.clip().length());
    try equal(long, 32 * 240);
    try t.click(.{ .note_tool = .humanize });
    var moved: usize = 0;
    var louder: usize = 0;
    const first = r.clip().played[0..32].*;
    for (first, 0..) |n, i| {
        const off = @abs(@as(i64, n.start) - @as(i64, @intCast(i * 240)));
        try expect(off <= 12 and @abs(@as(i32, n.velocity) - 80) <= 10 and n.length > 200);
        try expect(n.start + n.length <= if (i + 1 < 32) first[i + 1].start else long);
        moved += @intFromBool(off != 0);
        louder += @intFromBool(n.velocity != 80);
    }
    try expect(moved > 16 and louder > 16);
    try expect(try t.s.history.undo(t.s));
    try holds(r, &hits);
    // The next time is another one.
    try expect(t.ui.key(t.s, '7', .{}));
    var other = false;
    for (r.clip().notes(), first) |a, b| other = other or a.start != b.start or a.velocity != b.velocity;
    try expect(other);
    // Notes right beside each other keep their order.
    try lay(r, 1, &.{ .{ 100, 1, 48 }, .{ 101, 1, 48 }, .{ 102, 1, 48 } });
    for (0..50) |_| Ui.notes.pressTool(t.ui, t.s, .humanize);
    try equal(100, r.clip().played[0].start);
    try equal(102, r.clip().played[2].start);
}

test "piano tools add intervals: plain semitones, or the notes of the key" {
    const r = try Roll.init();
    const t = r.t;
    defer t.deinit();
    t.ui.screen.resize(1920, 1080);
    try lay(r, 1, &.{.{ 0, 240, 50 }});
    // Pressed one after the other, they make a chord.
    try t.click(.{ .note_tool = .third });
    try t.click(.{ .note_tool = .fifth });
    try holds(r, &.{ .{ 0, 240, 50 }, .{ 0, 240, 54 }, .{ 0, 240, 57 } });
    try expect(r.clip().played[0].marked and !r.clip().played[1].marked);
    // What is there is not written twice.
    try t.click(.{ .note_tool = .third });
    try equal(3, r.clip().count);
    // In C, D has a small third and B a small fifth. Each note gets its own.
    t.s.chords.home = .{};
    t.s.chords.key = .{};
    t.ui.roll.keyed = true;
    try lay(r, 1, &.{ .{ 0, 240, 50 }, .{ 240, 240, 52 }, .{ 480, 240, 53 }, .{ 720, 240, 59 } });
    try expect(t.ui.key(t.s, '8', .{}));
    try holds(r, &.{ .{ 0, 240, 50 }, .{ 0, 240, 53 }, .{ 240, 240, 52 }, .{ 240, 240, 55 }, .{ 480, 240, 53 }, .{ 480, 240, 57 }, .{ 720, 240, 59 }, .{ 720, 240, 62 } });
    try lay(r, 1, &.{.{ 0, 240, 59 }});
    try expect(t.ui.key(t.s, '9', .{}));
    try holds(r, &.{ .{ 0, 240, 59 }, .{ 0, 240, 65 } });
    // Below, and not past the last key.
    try lay(r, 1, &.{.{ 0, 240, 48 }});
    try expect(t.ui.key(t.s, '8', .{ .shift = true }));
    try expect(t.ui.key(t.s, '0', .{}));
    try equal(3, r.clip().count);
    try equal(45, @min(r.clip().played[1].pitch, r.clip().played[2].pitch));
    try lay(r, 1, &.{ .{ 0, 240, 60 }, .{ 240, 240, 120 } });
    try t.click(.{ .note_tool = .octave });
    try equal(2, r.clip().count);
}
