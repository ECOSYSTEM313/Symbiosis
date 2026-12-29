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
    for (std.enums.values(Ui.notes.Tool)) |tool| _ = try t.spot(.{ .note_tool = tool });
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
