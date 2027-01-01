//! Tests of the wide buttons above a clip, of the segments of its loop, and of a game
//! controller that edits it.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Screen = @import("../screen.zig");
const Gamepad = @import("../gamepad.zig");
const Track = @import("../../rack/track.zig");
const Drum = @import("../../rack/drum.zig");
const tests = @import("tests.zig");
const Test = tests.Test;
const Segments = Ui.Segments;
const Control = Ui.Control;
const Buttons = Gamepad.Buttons;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const near = std.testing.expectApproxEqAbs;

const step = Track.ticks_per_step;

/// An empty clip of four bars in the piano roll, on the lane of the bass, and a controller.
const Hand = struct {
    t: Test,
    state: Gamepad.State = .{ .id = 7 },
    fn init() !Hand {
        const t = try Test.init();
        errdefer t.deinit();
        try t.s.newClip(.{ .strip = 0, .scene = 3 });
        t.s.setLength(64);
        const c = &t.s.slot().?.clip;
        if (c.sequencer) t.s.toggleSequencer();
        try t.click(.roll);
        try t.click(.{ .lane_of = 1 });
        try t.s.history.mark(t.s);
        var h = Hand{ .t = t };
        _ = h.wait(0.01);
        _ = h.wait(0.01);
        return h;
    }
    fn wait(h: *Hand, dt: f32) bool {
        defer h.t.ui.draw(h.t.s);
        return Control.update(h.t.ui, h.t.s, h.state, dt);
    }
    fn down(h: *Hand, comptime name: []const u8) void {
        @field(h.state.held, name) = true;
        _ = h.wait(0.01);
    }
    fn up(h: *Hand, comptime name: []const u8) void {
        @field(h.state.held, name) = false;
        _ = h.wait(0.01);
    }
    fn tap(h: *Hand, comptime name: []const u8, times: usize) void {
        for (0..times) |_| {
            h.down(name);
            h.up(name);
        }
    }
    fn clip(h: *const Hand) *Track.Clip {
        return &h.t.s.slot().?.clip;
    }
    fn at(h: *const Hand) [2]i32 {
        return .{ @intCast(h.t.ui.roll.at / step), h.t.ui.control.key };
    }
    fn expectNotes(h: *const Hand, want: []const [3]i32) !void {
        errdefer for (h.clip().notes()) |n| std.debug.print("{any}\n", .{n});
        try equal(want.len, h.clip().count);
        for (want, h.clip().notes()) |w, n| try equal(w, [3]i32{ @intCast(n.start / step), @intCast(n.length / step), n.pitch });
    }
};

test "the buttons above a clip have room for their words, and none lies over another one" {
    const t = try Test.init();
    defer t.deinit();
    const ui = t.ui;
    const s = t.s;
    s.setLength(128);
    for ([_][2]i32{ .{ Screen.least.w, Screen.least.h }, .{ 1280, 800 }, .{ 1440, 900 }, .{ 2560, 1440 }, .{ Screen.most.w, Screen.most.h } }) |size| {
        ui.screen.resize(size[0], size[1]);
        for (0..6) |mode| {
            // The piano roll twice more, with the rest of its commands.
            ui.roll.page = if (mode == 4) .edit else if (mode == 5) .add else .stabs;
            ui.auto.on = false;
            ui.showTracker(s, mode == 3);
            if (mode < 3) ui.unroll(s, mode == 1);
            if (mode >= 4) {
                ui.showTracker(s, false);
                ui.unroll(s, true);
            }
            if (mode == 2) ui.automate(s, true);
            ui.draw(s);
            var bar = Ui.Tools{};
            Ui.clip.equip(&bar, ui, s, s.opened().?, null);
            const d = ui.areas().detail;
            bar.place(d.x + 16, d.y + 28, d.w - 32);
            for (bar.items[0..bar.count], 0..) |*a, i| {
                try expect(Screen.measure(.body, a.label, 0) <= a.at.w - 6);
                try expect(a.at.x >= 16 and a.at.x + a.at.w <= size[0] - 16);
                for (bar.items[0..i]) |*b| try expect(a.at.cut(b.at) == null);
            }
            // The segments and what the clip shows begin below them.
            const below = Ui.clip.under(ui, s);
            for (ui.hits[0..ui.count]) |*h| if (h.action == .segment) {
                for (bar.items[0..bar.count]) |*a| try expect(a.at.cut(h.at) == null);
                try expect(h.at.y + h.at.h <= below and h.at.x + h.at.w <= size[0] - 16);
            };
            try expect(Ui.clip.roll(ui, s).h > 60);
            // On a usual window they are all wider than they have to be, in a single row.
            if (size[0] >= 1440) {
                errdefer std.debug.print("{d}: mode {d} needs {d} of {d}\n", .{ size[0], mode, bar.whole(), d.w - 32 });
                try equal(1, bar.rows(d.w - 32));
                try expect(bar.items[0].at.w >= bar.items[0].least);
            }
        }
    }
}
test "a click on a segment fills the view with it, and what is written there belongs to it" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    try t.s.newClip(.{ .strip = 0, .scene = 3 });
    try t.click(.roll);
    // A single bar has nothing to choose from.
    try t.gone(.{ .segment = .all });
    s.setLength(64);
    ui.draw(s);
    try equal(4, Segments.count(ui, s));
    const whole = Ui.clip.scale(ui, s);
    try t.click(.{ .segment = .{ .pick = 2 } });
    const r = Ui.clip.roll(ui, s);
    const k = Ui.clip.scale(ui, s);
    try near(32 * step, k.tickAt(r.x), 0.01);
    try near(48 * step, k.tickAt(r.x + r.w), 0.01);
    // Its steps are much wider than before.
    try expect(k.per > 4 * whole.per);
    // A note in its second step.
    const x = @divFloor(k.x(33.5 * step), 2);
    const y = Ui.notes.shape(ui, s).field.y + 30;
    for (1..3) |n| {
        ui.down(s, x, y, n);
        ui.up(s, x, y);
    }
    const c = &s.slot().?.clip;
    try equal(1, c.count);
    try equal(33 * step, c.played[0].start);
    // On and back, around both ends, with the buttons, the keys and the menu.
    try t.click(.{ .segment = .{ .by = 1 } });
    try equal(3, Segments.chosen(ui, s).?);
    try t.click(.{ .segment = .{ .by = 1 } });
    try equal(0, Segments.chosen(ui, s).?);
    try expect(ui.key(s, ',', .{}));
    try equal(3, Segments.chosen(ui, s).?);
    try expect(ui.key(s, 0xf72c, .{}));
    try equal(2, Segments.chosen(ui, s).?);
    ui.command(s, .next_segment);
    try equal(3, Segments.chosen(ui, s).?);
    // The wheel leafs, and stops at the end.
    for (0..9) |_| ui.wheel(s, r.x + 50, r.y + 20, 60, 0);
    try equal(3, Segments.chosen(ui, s).?);
    for (0..2) |_| ui.wheel(s, r.x + 50, r.y + 20, -60, 0);
    try equal(2, Segments.chosen(ui, s).?);
    // Two bars each, and the same time stays in sight.
    try t.click(.{ .segment = .size });
    try equal(2, Segments.count(ui, s));
    try equal(1, Segments.chosen(ui, s).?);
    try t.click(.{ .segment = .size });
    try equal(4, Segments.count(ui, s));
    // A shorter clip has fewer.
    try t.click(.{ .segment = .{ .pick = 3 } });
    s.setLength(24);
    ui.draw(s);
    try equal(1, Segments.chosen(ui, s).?);
    s.setLength(64);
    // Zooming goes on from what is in sight.
    try t.click(.{ .segment = .{ .pick = 1 } });
    const before = Ui.clip.scale(ui, s).tickAt(r.x + 200);
    ui.zoom(s, r.x + 200, r.y + 20, 1);
    ui.draw(s);
    try expect(Segments.chosen(ui, s) == null);
    try near(before, Ui.clip.scale(ui, s).tickAt(r.x + 200), 0.01);
    try t.click(.{ .segment = .all });
    try near(0, Ui.clip.scale(ui, s).tickAt(r.x), 0.01);
    try equal(1, ui.sight.zoom);
    // Another clip is seen whole.
    try t.click(.{ .segment = .{ .pick = 1 } });
    try t.click(.{ .cell = .{ .strip = 0, .scene = 0 } });
    ui.draw(s);
    try expect(ui.segments.at == null);
}
test "even the longest clip has no more segments than can be read" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    for ([_]i32{ 17, 64, 255, 256, 257, 700, Track.Clip.max_steps }) |long| {
        s.setLength(long);
        for (0..5) |_| {
            const n = Segments.count(ui, s);
            try expect(n >= 1 and n <= 16);
            // Together they are the clip.
            try expect(Segments.start(ui, s, n) >= @as(u32, @intCast(long)) * step and Segments.start(ui, s, n - 1) < @as(u32, @intCast(long)) * step);
            try equal(n - 1, Segments.of(ui, s, @as(u32, @intCast(long)) * step - 1));
            try t.click(.{ .segment = .{ .pick = n - 1 } });
            try t.click(.{ .segment = .size });
        }
    }
}
test "the view follows the song from segment to segment until a hand turns the page" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    s.setLength(64);
    try t.click(.roll);
    try t.click(.{ .segment = .follow });
    try equal(0, Segments.chosen(ui, s).?);
    s.launch(s.open);
    var seen: [4]bool = @splat(false);
    var last: u32 = 0;
    for (0..2000) |_| {
        t.render(1);
        ui.draw(s);
        const i = Segments.chosen(ui, s).?;
        try expect(i == last or i == (last + 1) % 4);
        last = i;
        seen[i] = true;
        if (s.where()) |at| {
            const r = Ui.clip.roll(ui, s);
            const x = @divFloor(Ui.clip.scale(ui, s).x(@mod(at, 64 * step)), 2);
            try expect(x >= r.x - 1 and x <= r.x + r.w);
        }
        if (seen[3]) break;
    }
    try equal([4]bool{ true, true, true, true }, seen);
    try t.click(.{ .segment = .{ .pick = 1 } });
    t.render(4);
    ui.draw(s);
    try equal(1, Segments.chosen(ui, s).?);
    try expect(!ui.segments.follow);
}
test "a segment is copied into another one with its rests" {
    var h = try Hand.init();
    defer h.t.deinit();
    const t = h.t;
    const s = t.s;
    const ui = t.ui;
    const c = h.clip();
    for ([_]u32{ 3, 6, 20 }) |x| try expect(c.add(.{ .start = x * step, .length = step, .lane = 1, .pitch = 40, .velocity = 90 }));
    try expect(c.add(.{ .start = 5 * step, .length = step, .lane = 0, .pitch = 70, .velocity = 90 }));
    s.commit();
    try t.click(.{ .segment = .{ .pick = 0 } });
    // All is what is in sight, on the lane of the keys.
    ui.command(s, .all);
    ui.command(s, .copy);
    try t.click(.{ .segment = .{ .pick = 2 } });
    ui.command(s, .paste);
    try h.expectNotes(&.{ .{ 3, 1, 40 }, .{ 5, 1, 70 }, .{ 6, 1, 40 }, .{ 20, 1, 40 }, .{ 35, 1, 40 }, .{ 38, 1, 40 } });
    // At a place that was clicked, the first note lies right there.
    ui.command(s, .undo);
    const r = Ui.notes.shape(ui, s).field;
    const x = @divFloor(Ui.clip.scale(ui, s).x(41.5 * step), 2);
    ui.down(s, x, r.y + 5, 1);
    ui.up(s, x, r.y + 5);
    ui.command(s, .paste);
    try equal(41 * step, h.clip().played[4].start);
    try equal(44 * step, h.clip().played[5].start);
}
test "a controller writes, carries, stretches and takes notes away" {
    var h = try Hand.init();
    defer h.t.deinit();
    const s = h.t.s;
    const ui = h.t.ui;
    // Nothing happens as long as nobody touches it.
    try expect(!h.wait(0.5) and !ui.control.active);
    h.tap("right", 1);
    try expect(ui.control.active);
    const key = ui.control.key;
    try equal([2]i32{ 1, key }, h.at());
    while (s.engine.typed.pop()) |_| {}
    // It sounds as long as A is held.
    h.down("a");
    try h.expectNotes(&.{.{ 1, 1, key }});
    try expect(s.engine.typed.pop().?.on and s.engine.typed.pop() == null);
    // Meanwhile the cross takes it along, and the cursor too.
    h.tap("right", 2);
    h.tap("up", 1);
    try h.expectNotes(&.{.{ 3, 1, key + 1 }});
    try equal([2]i32{ 3, key + 1 }, h.at());
    h.up("a");
    var sounds = true;
    while (s.engine.typed.pop()) |e| sounds = e.on;
    try expect(!sounds);
    // All of that comes back in one go.
    h.tap("view", 1);
    try equal(0, h.clip().count);
    ui.command(s, .redo);
    try h.expectNotes(&.{.{ 3, 1, key + 1 }});
    // Longer and louder. It is found from any of its steps.
    h.down("y");
    h.tap("right", 3);
    h.tap("up", 2);
    h.up("y");
    try h.expectNotes(&.{.{ 3, 4, key + 1 }});
    try equal(108, h.clip().played[0].velocity);
    h.tap("right", 2);
    h.down("y");
    h.tap("left", 1);
    // Louder than loud it does not get, and the way back begins at once.
    h.tap("up", 20);
    try equal(127, h.clip().played[0].velocity);
    h.tap("down", 1);
    try equal(120, h.clip().played[0].velocity);
    h.tap("left", 20);
    h.tap("right", 1);
    h.up("y");
    try h.expectNotes(&.{.{ 3, 2, key + 1 }});
    // The next note is as loud as the last one was.
    h.tap("right", 4);
    h.tap("a", 1);
    try equal(120, h.clip().played[1].velocity);
    // Dropped on another one, that one goes.
    const from = h.at();
    h.down("a");
    h.tap("left", @intCast(from[0] - 3));
    h.up("a");
    try h.expectNotes(&.{.{ 3, 1, key + 1 }});
    // B takes away whatever the cursor goes over.
    h.tap("right", 1);
    for (0..3) |_| {
        h.tap("a", 1);
        h.tap("right", 1);
    }
    try equal(4, h.clip().count);
    h.down("b");
    h.tap("left", 3);
    h.up("b");
    try h.expectNotes(&.{.{ 3, 1, key + 1 }});
    // And that is one gesture as well.
    h.tap("view", 1);
    try equal(4, h.clip().count);
}
test "the piano roll grid cycles through long note values and keeps the original grid indices" {
    const r = try tests.Roll.init();
    defer r.t.deinit();
    const ui = r.t.ui;
    const grids = [Ui.notes.step_count]struct { usize, []const u8, u32 }{
        .{ 0, "1/16", 240 },
        .{ 1, "1/32", 120 },
        .{ 7, "OFF", 1 },
        .{ 13, "1/32 T", 80 },
        .{ 6, "1/16 T", 160 },
        .{ 5, "1/8 T", 320 },
        .{ 4, "1/8", 480 },
        .{ 12, "1/4 T", 640 },
        .{ 3, "1/4", 960 },
        .{ 8, "1/2", 1920 },
        .{ 2, "1/1", 3840 },
        .{ 9, "2/1", 7680 },
        .{ 10, "4/1", 15360 },
        .{ 11, "8/1", 30720 },
    };
    for (grids) |g| {
        try equal(g[0], ui.roll.step);
        try std.testing.expectEqualStrings(g[1], Ui.notes.stepName(ui));
        try equal(g[2], Ui.notes.gridOf(ui));
        try equal(if (g[2] == 1) step else g[2], Ui.notes.stepOf(ui));
        try r.t.click(.next_step);
    }
    try equal(0, ui.roll.step);
}

test "double-clicking the piano roll draws long notes at their exact tick lengths" {
    const r = try tests.Roll.init();
    defer r.t.deinit();
    r.t.s.setLength(256);
    const ui = r.t.ui;
    ui.roll.step = 3; // Quarter notes.
    for ([_]u32{ 1920, 3840, 7680, 15360, 30720 }) |length| {
        try r.t.click(.next_step);
        try r.t.press(.notes, 2);
        try equal(1, r.clip().count);
        const note = r.clip().played[0];
        try equal(length, note.length);
        try equal(0, note.start % length);
        try expect(note.start + length <= r.clip().length());
        Ui.notes.erase(r.t.s);
    }
}

test "the controller writes and stretches long notes with a grid wider than the view" {
    var h = try Hand.init();
    defer h.t.deinit();
    const s = h.t.s;
    const ui = h.t.ui;
    s.setLength(256);
    const field = Ui.clip.roll(ui, s);
    Ui.clip.zoom(ui, s, field.x, 8);
    h.tap("l3", Ui.notes.step_count - 1);
    try std.testing.expectEqualStrings("8/1", Ui.notes.stepName(ui));
    const key = h.at()[1];
    h.tap("a", 1);
    try h.expectNotes(&.{.{ 0, 128, key }});
    h.down("y");
    h.tap("right", 1);
    try h.expectNotes(&.{.{ 0, 256, key }});
    h.tap("left", 1);
    h.up("y");
    try h.expectNotes(&.{.{ 0, 128, key }});
    h.tap("right", 1);
    try equal(128, h.at()[0]);
    for (0..3) |_| {
        _ = h.wait(0.01);
        const k = Ui.clip.scale(ui, s);
        try near(@as(f64, @floatFromInt(ui.roll.at)), k.tickAt(field.x), 1);
    }
    h.tap("a", 1);
    try h.expectNotes(&.{ .{ 0, 128, key }, .{ 128, 128, key } });
    h.tap("right", 1);
    try equal(0, h.at()[0]);
    s.setLength(16);
    h.tap("left", 1);
    try equal(0, h.at()[0]);
}

test "the cursor of a controller stays on the clip, in sight and on the grid" {
    var h = try Hand.init();
    defer h.t.deinit();
    const s = h.t.s;
    const ui = h.t.ui;
    // The loop goes around.
    h.tap("left", 1);
    try equal(63, h.at()[0]);
    h.tap("right", 1);
    try equal(0, h.at()[0]);
    // Far up and down the rows come along.
    for ([_]i32{ 127, 0 }) |end| {
        h.state.right[1] = if (end == 127) 1 else -1;
        for (0..400) |_| {
            _ = h.wait(0.02);
            const low = ui.roll.low;
            try expect(ui.control.key >= low and ui.control.key < low + Ui.notes.visible(ui, s));
        }
        h.state.right[1] = 0;
        _ = h.wait(0.01);
        try equal(end, ui.control.key);
    }
    // The right stick goes by beats.
    h.state.right[0] = 1;
    _ = h.wait(0.01);
    h.state.right[0] = 0;
    _ = h.wait(0.01);
    try equal(4, h.at()[0]);
    // A clip that ends in the middle of a step of the grid.
    s.setLength(30);
    h.tap("l3", 8);
    try std.testing.expectEqualStrings("1/4", Ui.notes.stepName(ui));
    h.tap("left", 2);
    try equal(28, h.at()[0]);
    s.setLength(27);
    h.tap("up", 1);
    try equal(24, h.at()[0]);
    h.tap("a", 1);
    try equal(24 * step, h.clip().played[0].start);
    // With the mouse's zoom, the picture comes along too.
    const r = Ui.clip.roll(ui, s);
    ui.zoom(s, r.x, r.y + 20, 6);
    for (0..9) |_| {
        h.tap("right", 1);
        const k = Ui.clip.scale(ui, s);
        try expect(k.tickAt(r.x) <= @as(f64, @floatFromInt(ui.roll.at)) + 1 and k.tickAt(r.x + r.w) + 1 >= @as(f64, @floatFromInt(ui.roll.at + step)));
    }
}
test "bumpers turn the segments of the loop, and walking over an edge does it too" {
    var h = try Hand.init();
    defer h.t.deinit();
    const s = h.t.s;
    const ui = h.t.ui;
    h.tap("right", 5);
    // Out of the whole clip, the first one leads to where the cursor is.
    h.tap("rb", 1);
    try equal(0, Segments.chosen(ui, s).?);
    try equal(5, h.at()[0]);
    h.tap("rb", 1);
    try equal(1, Segments.chosen(ui, s).?);
    try equal(16 + 5, h.at()[0]);
    h.tap("lb", 2);
    try equal(3, Segments.chosen(ui, s).?);
    try equal(48 + 5, h.at()[0]);
    h.tap("left", 6);
    try equal(2, Segments.chosen(ui, s).?);
    try equal(47, h.at()[0]);
    // A note can be carried into the next segment.
    h.down("a");
    h.tap("right", 1);
    h.up("a");
    try equal(3, Segments.chosen(ui, s).?);
    try equal(48 * step, h.clip().played[0].start);
    // Triggers change the lane, all the way round.
    for ([_]usize{ 2, 3, 0, 1 }) |i| {
        h.tap("rt", 1);
        try equal(i, s.lane());
    }
    h.tap("lt", 1);
    try equal(0, s.lane());
    // Within one bar there is nothing to turn.
    s.setLength(16);
    h.tap("rb", 1);
    try expect(ui.status.len > 0 and ui.segments.at != null);
    try expect(Segments.chosen(ui, s) == null);
}
test "a direction that is held repeats, and a stick goes faster the further it is pushed" {
    var h = try Hand.init();
    defer h.t.deinit();
    h.down("right");
    try equal(1, h.at()[0]);
    for (0..20) |_| _ = h.wait(0.01);
    try equal(1, h.at()[0]);
    for (0..100) |_| _ = h.wait(0.01);
    const cross = h.at()[0];
    try expect(cross > 9 and cross < 16);
    // A second direction joins in without a step of the first one.
    const key = h.at()[1];
    h.down("up");
    try equal([2]i32{ cross, key + 1 }, h.at());
    h.up("up");
    try equal(cross, h.at()[0]);
    h.up("right");
    var went: [2]i32 = undefined;
    for (&went, [_]f32{ 0.6, 1 }) |*w, push| {
        const from = h.at()[0];
        h.state.left[0] = push;
        for (0..60) |_| _ = h.wait(0.01);
        h.state.left[0] = 0;
        _ = h.wait(0.01);
        w.* = h.at()[0] - from;
    }
    try expect(went[0] >= 2 and went[1] > 2 * went[0]);
    // A stick that trembles in the middle does nothing, and neither does one that is
    // pushed a little.
    const at = h.at();
    for ([_]f32{ 0.1, -0.2, 0.5, 0.3, 0.52 }) |x| {
        h.state.left = .{ x, -x };
        try expect(!h.wait(0.5));
    }
    try equal(at, h.at());
}
test "with Menu a controller walks through the clips, opens, writes and launches them" {
    var h = try Hand.init();
    defer h.t.deinit();
    const s = h.t.s;
    const ui = h.t.ui;
    h.tap("menu", 1);
    h.tap("down", 1);
    try equal(4, s.open.scene);
    try expect(s.opened() == null);
    // An empty place gets a clip, and the cursor is on its notes.
    h.tap("a", 1);
    try expect(s.slot() != null and s.slot().?.clip.count == 0);
    h.tap("a", 1);
    try equal(1, s.slot().?.clip.count);
    h.tap("menu", 1);
    h.tap("up", 1);
    try equal(3, s.open.scene);
    h.tap("y", 1);
    h.t.render(4);
    try expect(s.where() != null);
    h.tap("x", 1);
    h.t.render(4);
    try expect(s.where() == null);
    // Out of the four lanes and of the automation, A leads to the notes.
    ui.unroll(s, false);
    h.tap("a", 1);
    try expect(ui.roll.on and ui.focus == .notes);
    ui.automate(s, true);
    h.tap("a", 1);
    try expect(!ui.auto.on and h.clip().count == 0);
    // A sound has no notes.
    const i = try s.addTrack(.audio);
    ui.select(s, i);
    h.tap("a", 1);
    try expect(ui.status.len > 0 and s.opened() == null);
}
test "a controller writes into the tracker" {
    var h = try Hand.init();
    defer h.t.deinit();
    const s = h.t.s;
    const ui = h.t.ui;
    ui.showTracker(s, true);
    ui.draw(s);
    h.tap("down", 2);
    try equal(2, ui.tracker.row);
    h.down("a");
    try equal(1, h.clip().count);
    const key: i32 = h.clip().played[0].pitch;
    // Held, up and down turn the field, and sideways in octaves.
    h.tap("up", 2);
    h.tap("right", 1);
    h.up("a");
    try h.expectNotes(&.{.{ 2, 1, key + 14 }});
    h.down("y");
    h.tap("right", 2);
    h.tap("down", 1);
    h.up("y");
    try h.expectNotes(&.{.{ 2, 3, key + 14 }});
    try equal(96, h.clip().played[0].velocity);
    // The next one is the same key.
    h.tap("down", 1);
    h.tap("a", 1);
    try equal(key + 14, h.clip().played[1].pitch);
    // The segments are places in the list.
    h.tap("rb", 1);
    try equal(16 + 3, ui.tracker.row);
    h.tap("lb", 2);
    try equal(48 + 3, ui.tracker.row);
    h.tap("rb", 1);
    try equal(3, ui.tracker.row);
    h.tap("b", 1);
    try equal(1, h.clip().count);
    h.tap("view", 1);
    try equal(2, h.clip().count);
    // The columns are the pads of a drum rack.
    _ = try s.addStrip(.drums);
    try s.newClip(.{ .strip = s.strips.items.len - 1, .scene = 0 });
    s.pickLane(Track.drum_lane);
    ui.draw(s);
    h.state.right[0] = 1;
    _ = h.wait(0.01);
    h.state.right[0] = 0;
    h.tap("a", 1);
    const at: i32 = @intCast(ui.tracker.column);
    try equal(Drum.first_key + at, h.clip().played[0].pitch);
}
test "a controller lets go when the mouse comes, when it is unplugged and when the window leaves" {
    var h = try Hand.init();
    defer h.t.deinit();
    const s = h.t.s;
    const ui = h.t.ui;
    for (0..4) |way| {
        h.tap("right", 1);
        h.down("a");
        try expect(ui.control.holds() and ui.roll.held != null);
        switch (way) {
            0 => {
                const p = try h.t.spot(.play);
                ui.down(s, p[0], p[1], 1);
                ui.up(s, p[0], p[1]);
            },
            1 => ui.letGo(s),
            2 => h.state.id = 0,
            else => ui.command(s, .undo),
        }
        _ = h.wait(0.01);
        try expect(!ui.control.holds() and ui.roll.held == null);
        // The button is still down, and that is no new press.
        h.state.id = 7;
        const n = h.clip().count;
        for (0..3) |_| _ = h.wait(0.01);
        try equal(n, h.clip().count);
        h.up("a");
        _ = h.wait(0.01);
    }
    // While somebody writes a name, it does nothing.
    ui.command(s, .rename);
    const n = h.clip().count;
    h.tap("a", 2);
    try equal(n, h.clip().count);
    try expect(ui.typing != .none);
}
test "whatever a controller does in any order, the clip and the cursor stay in order" {
    var h = try Hand.init();
    defer h.t.deinit();
    const s = h.t.s;
    const ui = h.t.ui;
    var prng = std.Random.DefaultPrng.init(11);
    const r = prng.random();
    for (0..6000) |k| {
        // Some buttons come and go, and most of the time few of them.
        h.state.held = @bitCast(r.int(u16) & r.int(u16) & r.int(u16));
        // Recording and playing are not what this is about.
        h.state.held.r3 = false;
        h.state.held.x = false;
        if (r.uintLessThan(u32, 4) == 0) for ([_]*[2]f32{ &h.state.left, &h.state.right }) |x| {
            x.* = if (r.boolean()) .{ 0, 0 } else .{ r.float(f32) * 2 - 1, r.float(f32) * 2 - 1 };
        };
        if (k % 400 == 399) s.setLength(r.intRangeAtMost(i32, 1, 200));
        if (k % 700 == 699) ui.showTracker(s, !ui.tracker.on);
        _ = Control.update(ui, s, h.state, r.float(f32) * 0.2);
        if (k % 7 == 0) ui.draw(s);
        const c = (s.slot() orelse continue).clip;
        for (c.notes(), 0..) |n, i| {
            try expect(n.length > 0 and n.velocity > 0 and (i == 0 or c.played[i - 1].start <= n.start));
        }
        try expect(ui.control.key >= 0 and ui.control.key < 128);
    }
}
