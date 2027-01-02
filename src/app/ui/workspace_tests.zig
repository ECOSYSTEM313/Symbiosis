//! Performance layouts share the same session, transport and selected clips.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Decks = @import("../decks.zig");
const Test = @import("tests.zig").Test;
const Area = @import("style.zig").Area;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const clip = Ui.Action{ .workspace = .clip };
const session = Ui.Action{ .workspace = .session };
const dj = Ui.Action{ .workspace = .dj };
const studio = Ui.Action{ .workspace = .studio };

test "workspace header remains reachable with manual overrides and timeline return controls" {
    const t = try Test.init();
    defer t.deinit();
    const ui = t.ui;
    try t.click(.map);
    try expect(ui.map.on);
    // MAP shows both conditional controls even before the first edit.
    const actions = [_]Ui.Action{ .play, .lane, .keyboard, .midi, .map, .{ .touch_window = .touch_grid }, .{ .touch_window = .quick_mix }, .{ .mix = .window }, .{ .view = .grid }, .{ .view = .timeline }, .{ .view = .rack }, .{ .view = .lab }, .regain, .{ .timeline = .back_all }, clip, session, dj, studio, .{ .workspace = .controls }, .view_lock };
    for ([_]i32{ 1000, 1149, 1150, 1230, 1359, 1360, 1600, 1629, 1630, 1920 }) |width| {
        ui.screen.resize(width, 640);
        ui.draw(t.s);
        var boxes: [actions.len]Area = undefined;
        for (actions, 0..) |action, i| {
            const a = for (ui.hits[0..ui.count]) |h| {
                if (h.at.y < ui.areas().main.y and std.meta.eql(h.action, action)) break h.at;
            } else return error.MissingHeaderControl;
            try expect(a.x >= 0 and a.w > 0 and a.x + a.w <= width);
            try expect(a.y >= 0 and a.h > 0 and a.y + a.h <= ui.areas().main.y);
            if (action == .touch_window) try expect(a.w >= 64 or (action.touch_window == .quick_mix and a.w >= 58));
            if (std.meta.eql(action, session)) try expect(a.w >= 56 and a.h >= 20);
            const hit = ui.over(a.x + @divTrunc(a.w, 2), a.y + @divTrunc(a.h, 2)) orelse return error.NotOnScreen;
            try expect(std.meta.eql(hit.action, action));
            for (boxes[0..i]) |other| try expect(a.cut(other) == null);
            boxes[i] = a;
        }
    }
}

test "workspace Clip Session and DJ make space and Studio restores the original panels without pausing playback" {
    const t = try Test.init();
    defer t.deinit();
    const ui = t.ui;
    const s = t.s;
    ui.screen.resize(1230, 820);
    try t.click(.{ .tab = .devices });
    ui.tall.set(.devices, 298);
    const previous = ui.areas();
    const selected = s.opened().?.id();
    try t.click(.play);
    t.render(2);
    const start = s.engine.where().?;
    try t.click(clip);
    try expect(ui.workspace.mode == .clip and ui.view == .grid);
    try expect(ui.low and ui.tab == .clip and ui.areas().detail.h > previous.detail.h);
    try equal(selected, s.opened().?.id());
    try t.click(session);
    try expect(ui.workspace.mode == .session and ui.view == .grid);
    try expect(!ui.side and !ui.low);
    try expect(ui.areas().main.w > previous.main.w and ui.areas().main.h > previous.main.h);
    _ = try t.spot(.{ .cell = s.open });
    try t.click(dj);
    try expect(ui.workspace.mode == .dj and ui.view == .dj);
    try expect(!ui.side and !ui.low);
    _ = try t.spot(.{ .dj = .{ .wave = 0 } });
    try t.click(studio);
    try expect(ui.workspace.mode == .studio and ui.view == .grid and ui.tab == .devices);
    try equal(previous, ui.areas());
    try equal(selected, s.opened().?.id());
    t.render(2);
    try expect(s.engine.playing.load(.monotonic) and s.engine.where().? > start);
}

test "workspace Clip keeps a selected timeline block and Studio finds it after Session and DJ" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    const source = s.opened().?;
    s.setLength(16);
    _ = try Session.Timeline.add(s, 0, 0, source, null);
    const id = try Session.Timeline.add(s, 0, 2 * Session.Timeline.bar, source, null);
    try t.click(.{ .view = .timeline });
    try Session.Timeline.show(s, id);
    try t.click(clip);
    try expect(ui.view == .timeline and s.time.front and ui.workspace.mode == .clip);
    try equal(id, s.time.open.?);
    try t.click(session);
    try expect(ui.view == .grid and !s.time.front);
    try t.click(dj);
    try t.click(studio);
    try expect(ui.view == .timeline and s.time.front and ui.workspace.mode == .studio);
    try equal(id, s.time.open.?);
}

test "workspace DJ keeps its selection when a timeline edit finishes in the background" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    const id = try Session.Timeline.add(s, 0, 0, s.opened().?, null);
    try t.click(.{ .view = .timeline });
    try Session.Timeline.show(s, id);
    try t.click(dj);
    try expect(!s.time.front);
    // This is the source selection restored when transcription finishes.
    try Session.Timeline.show(s, id);
    ui.mark(s);
    try expect(ui.view == .dj and !s.time.front and s.time.open == null);
    try t.click(studio);
    try expect(ui.view == .timeline and s.time.front);
    try equal(id, s.time.open.?);
}

test "workspace lock blocks header keyboard menu and drag navigation while transport still works" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    const cell = try t.spot(.{ .cell = s.open });
    const timeline = try t.spot(.{ .view = .timeline });
    const before = ui.areas();
    try t.click(.view_lock);
    try expect(ui.view_locked);
    for ([_]Ui.Action{ clip, session, dj, .{ .workspace = .controls }, .{ .view = .timeline } }) |a| {
        try t.click(a);
        try expect(ui.workspace.mode == .studio and ui.view == .grid and ui.view_locked);
    }
    _ = ui.key(s, '\t', .{});
    try expect(ui.view == .grid);
    for ([_]Ui.Command{ .page, .rack, .lab, .detail, .session_view, .dj_view, .clip_view, .stage, .browser, .tab }) |cmd| {
        ui.command(s, cmd);
        try expect(ui.view == .grid and !s.time.front);
        try equal(before, ui.areas());
    }
    ui.down(s, cell[0], cell[1], 1);
    ui.move(s, timeline[0], timeline[1]);
    try expect(ui.view == .grid and !s.time.front);
    ui.up(s, timeline[0], timeline[1]);
    try expect(s.opened() != null);
    try t.click(.play);
    t.render(2);
    try expect(s.engine.playing.load(.monotonic));
    try t.click(.view_lock);
    try expect(!ui.view_locked);
    t.drag(cell, timeline);
    try expect(ui.view == .timeline and s.time.front);
}

test "workspace lock keeps DJ controls live and blocks rack navigation" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    try t.click(dj);
    try t.click(.{ .dj = .{ .add = 0 } });
    const deck = Decks.get(s, 0).?;
    try t.click(.view_lock);
    try t.click(.{ .dj = .{ .patch = 0 } });
    try expect(ui.view_locked and ui.view == .dj and ui.workspace.mode == .dj);
    try t.click(studio);
    try expect(ui.view == .dj);
    try t.click(.{ .dj = .{ .deck = .{ .number = 0, .op = .sync } } });
    try expect(deck.deck.settings.sync);
    _ = ui.key(s, 'b', .{});
    try equal(@as(u3, 1), ui.dj.focus);
    try t.click(.view_lock);
    try t.click(.{ .dj = .{ .patch = 0 } });
    try expect(ui.view == .rack);
}

test "workspace lock leaves clip navigation and live scene launch available" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    ui.screen.resize(1000, 640);
    const first = s.open;
    const next = Session.Spot{ .strip = first.strip, .scene = first.scene + 1 };
    _ = try s.addTrack(.midi);
    try s.newClip(next);
    s.show(first);
    try t.click(clip);
    try t.click(.view_lock);
    try t.click(.{ .clip_step = .next_clip });
    try equal(next, s.open);
    try t.click(.{ .launch = next });
    try equal(next.scene, s.strip().launched.?);
    try t.click(.{ .stop = next.strip });
    try expect(s.strip().launched == null);
    try t.click(.{ .clip_step = .previous_clip });
    try equal(first, s.open);
    try t.click(.{ .clip_step = .next_track });
    try equal(first.strip + 1, s.open.strip);
    try t.click(.{ .clip_step = .previous_track });
    try equal(first, s.open);
    try t.click(session);
    try expect(ui.workspace.mode == .clip and ui.tab == .clip and ui.low);
    try t.click(.view_lock);
    try t.click(session);
    try t.click(.view_lock);
    try t.click(.{ .scene = next.scene });
    try equal(next.scene, s.strips.items[next.strip].launched.?);
    try t.click(dj);
    try expect(ui.workspace.mode == .session and !ui.low and !ui.side);
}

test "workspace Session and Clip Editor return to their own layout even after detail edits" {
    const t = try Test.init();
    defer t.deinit();
    const ui = t.ui;
    const s = t.s;
    ui.screen.resize(1000, 640);
    try t.click(session);
    const grid = ui.areas();
    try t.click(.show_detail);
    try t.click(.{ .tab = .clip });
    try t.click(.{ .pane = .maximum });
    try expect(ui.expandedClip());
    try t.click(session);
    try equal(grid, ui.areas());
    try expect(!ui.expandedClip() and !ui.low);
    _ = try t.spot(.{ .cell = s.open });
    try t.click(.show_browser);
    ui.command(s, .session_view);
    try equal(grid, ui.areas());
    try t.click(clip);
    try t.click(.{ .tab = .chrono });
    try expect(ui.tab == .chrono);
    try t.click(clip);
    try expect(ui.tab == .clip and ui.expandedClip());
    try t.click(.{ .tab = .devices });
    try expect(ui.tab == .devices);
    ui.command(s, .clip_view);
    try expect(ui.tab == .clip and ui.expandedClip());
    ui.command(s, .session_view);
    try equal(grid, ui.areas());
}

test "workspace performance windows are available from every layout and preserve the selected view" {
    const t = try Test.init();
    defer t.deinit();
    const ui = t.ui;
    ui.screen.resize(1000, 640);
    for ([_]Ui.Action{ session, clip, .{ .view = .timeline }, .{ .view = .rack }, .{ .view = .lab }, dj, .{ .workspace = .controls }, studio }) |a| {
        try t.click(a);
        const mode = ui.workspace.mode;
        const view = ui.view;
        for ([_]Ui.Touch.View{ .touch_grid, .quick_mix }) |v| {
            try t.click(.{ .touch_window = v });
            try expect(ui.wants != null and ui.wants.? == .menu);
            try expect(std.mem.eql(u8, @tagName(v), @tagName(ui.wants.?.menu.window.?)));
            ui.wants = null;
            try equal(mode, ui.workspace.mode);
            try equal(view, ui.view);
        }
    }
    try t.click(.view_lock);
    try t.click(.{ .touch_window = .quick_mix });
    try t.click(.{ .touch_window = .touch_grid });
    try equal(null, ui.wants);
}

test "workspace Clip quick track buttons work on empty scenes and Master" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const ui = t.ui;
    ui.screen.resize(1000, 640);
    try t.click(clip);
    s.show(.{ .strip = 0, .scene = 3 });
    try expect(s.opened() == null);
    for ([_]Session.Kind{ .midi, .audio }) |kind| {
        const n = s.strips.items.len;
        ui.select(s, n);
        try expect(ui.master);
        try t.click(.{ .add_track = kind });
        try equal(n + 1, s.strips.items.len);
        try expect(!ui.master and ui.expandedClip() and ui.tab == .clip);
        try equal(kind, s.strip().sort());
        try equal(3, s.open.scene);
        try expect(s.opened() == null);
    }
    try t.click(.{ .add_track = .midi });
    try equal(4, s.strips.items.len);
    _ = try t.spot(.new_clip);
    _ = try t.spot(.{ .row = .{ .open = 3 } });
}
