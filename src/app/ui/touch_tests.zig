//! Exercise the same press/move/release path that AppKit sends to both
//! performance panes, including a session edited underneath a pending tap.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const T = Ui.Touch;
const Test = @import("tests.zig").Test;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const Point = [2]i32;

fn point(t: Test, key: T.Key) !Point {
    for (t.ui.hits[0..t.ui.count]) |h| {
        if (key == .window) {
            if (h.action != .touch_window or h.action.touch_window != key.window) continue;
        } else if (h.action != .touch_key or !std.meta.eql(key, h.action.touch_key)) continue;
        return .{ h.at.x + @divTrunc(h.at.w, 2), h.at.y + @divTrunc(h.at.h, 2) };
    }
    return error.MissingTouchKey;
}
fn cell(t: Test, track: usize, scene: usize) !Point {
    for (t.ui.hits[0..t.ui.count]) |h| {
        if (h.action != .touch_key or h.action.touch_key != .pad) continue;
        const spot = h.action.touch_key.pad.spot;
        if (spot.strip == track and spot.scene == scene) return point(t, h.action.touch_key);
    }
    return error.MissingPad;
}
fn show(t: Test) void {
    T.draw(t.ui, t.s, t.ui, .touch_grid);
}
fn start(t: Test, p: Point) void {
    T.down(t.ui, t.s, t.ui, p[0], p[1], 1);
}
fn release(t: Test, p: Point) void {
    T.up(t.ui, t.s, t.ui, p[0], p[1]);
}
fn tap(t: Test, p: Point) void {
    start(t, p);
    release(t, p);
    show(t);
}

test "Touch Grid default bank shows sixteen tracks by ten scenes and keeps every hit distinct" {
    const t = try Test.init();
    defer t.deinit();
    for (1..16) |_| _ = try t.s.addTrack(.midi);
    t.ui.screen.resizeTouch(1240, 790);
    show(t);
    var seen: [16][10]bool = @splat(@splat(false));
    for (t.ui.hits[0..t.ui.count]) |h| {
        if (h.action != .touch_key or h.action.touch_key != .pad) continue;
        const spot = h.action.touch_key.pad.spot;
        try expect(h.at.w >= 44 and h.at.h >= 44 and spot.scene < 10);
        try expect(!seen[spot.strip][spot.scene]);
        seen[spot.strip][spot.scene] = true;
        const top = t.ui.over(h.at.x + 2, h.at.y + h.at.h - 2) orelse return error.MissingPad;
        try equal(spot, top.action.touch_key.pad.spot);
    }
    for (seen) |strip| for (strip) |found| try expect(found);
}

test "Touch Grid pads, scenes and dedicated stops share playback and leave selection to Select" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    const i = try s.addTrack(.midi);
    for ([_]usize{ 0, i }) |k| try s.blankClip(.{ .strip = k, .scene = 1 });
    s.pick(0);
    s.stopAll();
    t.ui.screen.resizeTouch(1024, 700);
    show(t);
    const p = try cell(t, i, 1);
    start(t, p);
    try equal(null, s.strips.items[i].launched);
    release(t, p);
    try equal(1, s.strips.items[i].launched.?);
    try equal(0, s.open.strip);
    tap(t, try point(t, .{ .scene = 1 }));
    for (s.strips.items) |*track| try equal(1, track.launched.?);
    try std.testing.expectError(error.MissingTouchKey, point(t, .{ .scene = 2 }));
    try s.blankClip(.{ .strip = i, .scene = 2 });
    show(t);
    const scene = try point(t, .{ .scene = 2 });
    start(t, scene);
    s.remove(.{ .strip = i, .scene = 2 });
    release(t, scene);
    for (s.strips.items) |*track| try equal(1, track.launched.?);
    tap(t, try point(t, .{ .stop = s.strips.items[i].channel.id }));
    try equal(null, s.strips.items[i].launched);
    try equal(1, s.strips.items[0].launched.?);
    tap(t, try point(t, .select));
    tap(t, try cell(t, i, 1));
    try equal(i, s.open.strip);
    try equal(1, s.open.scene);
    try equal(null, s.strips.items[i].launched);
    tap(t, try point(t, .select));
    tap(t, try point(t, .stop_all));
    for (s.strips.items) |*track| try equal(null, track.launched);
    const old = s.quantize;
    tap(t, try point(t, .timing));
    try expect(s.quantize != old);
}

test "Touch Grid swipes never fire a clip and both axes page to the last slot at all five sizes" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    for (0..17) |_| _ = try s.addTrack(.midi);
    const last = s.strips.items.len - 1;
    try s.blankClip(.{ .strip = last, .scene = Session.scenes - 1 });
    s.pick(0);
    s.stopAll();
    t.ui.screen.resizeTouch(640, 400);
    show(t);
    const p = try cell(t, 0, 0);
    start(t, p);
    T.move(t.ui, s, p[0] - 125, p[1] - 95);
    try expect(t.ui.touch.grid.x > 0 and t.ui.touch.grid.y > 0);
    release(t, p);
    try equal(null, s.strips.items[0].launched);
    for (0..5) |size| {
        t.ui.touch.size = @intCast(size);
        T.wheel(t.ui, s, 90, 190, 100000, 100000);
        show(t);
        const corner = try cell(t, last, Session.scenes - 1);
        try expect(corner[0] < 640 and corner[1] < 400);
        tap(t, try point(t, .locate));
        _ = try cell(t, 0, 0);
        tap(t, try point(t, .right));
        try expect(t.ui.touch.grid.x > 0);
        tap(t, try point(t, .down));
        try expect(t.ui.touch.grid.y > 0);
    }
    T.wheel(t.ui, s, 90, 190, 100000, 100000);
    show(t);
    tap(t, try cell(t, last, Session.scenes - 1));
    try equal(Session.scenes - 1, s.strips.items[last].launched.?);
}

test "Touch Grid discards stale taps and focus changes and offers both windows from the desktop" {
    const t = try Test.init();
    defer t.deinit();
    const s = t.s;
    for ([_]i32{ 1000, 1360, 1520 }) |w| {
        t.ui.screen.resize(w, 700);
        t.ui.draw(s);
        for ([_]T.View{ .touch_grid, .quick_mix }) |view| {
            const p = try point(t, .{ .window = view });
            t.ui.down(s, p[0], p[1], 1);
            try expect(t.ui.wants != null and t.ui.wants.? == .menu);
            try expect(std.mem.eql(u8, @tagName(view), @tagName(t.ui.wants.?.menu.window.?)));
            t.ui.wants = null;
        }
    }
    s.stopAll();
    show(t);
    const p = try cell(t, 0, 0);
    start(t, p);
    T.resign(t.ui, s);
    release(t, p);
    try equal(null, s.strips.items[0].launched);
    start(t, p);
    s.remove(.{ .strip = 0, .scene = 0 });
    try s.blankClip(.{ .strip = 0, .scene = 0 });
    release(t, p);
    try equal(null, s.strips.items[0].launched);
    const old = t.ui.touch.size;
    tap(t, try point(t, .larger));
    try equal(old + 1, t.ui.touch.size);
    tap(t, try point(t, .smaller));
    try equal(old, t.ui.touch.size);
}

test "Touch Grid single rows and full pages move independently at both ends of the set" {
    const t = try Test.init();
    defer t.deinit();
    const ui = t.ui;
    const s = t.s;
    s.stopAll();
    for ([_]i32{ 640, 880, 940, 1240 }) |width| {
        ui.screen.resizeTouch(width, if (width == 640) 400 else 640);
        ui.touch.grid = .{};
        show(t);
        const start_y = (try cell(t, 0, 0))[1];
        const pitch = (try cell(t, 0, 1))[1] - start_y;
        var visible: i32 = 0;
        for (ui.hits[0..ui.count]) |h| {
            if (h.action == .touch_key and h.action.touch_key == .pad and h.action.touch_key.pad.spot.strip == 0) visible += 1;
        }
        try expect(visible > 1 and visible < Session.scenes);
        try std.testing.expectError(error.MissingTouchKey, point(t, .up));
        try std.testing.expectError(error.MissingTouchKey, point(t, .page_up));
        tap(t, try point(t, .down));
        try equal(pitch, ui.touch.grid.y);
        try equal(start_y, (try cell(t, 0, 1))[1]);
        for ([_]T.Key{ .up, .down, .page_up, .page_down, .select, .locate }) |key| {
            const at = try point(t, key);
            const h = ui.over(at[0], at[1]) orelse return error.MissingTouchKey;
            try expect(std.meta.eql(key, h.action.touch_key));
            try expect(h.at.w >= 44 and h.at.h >= 44);
        }
        tap(t, try point(t, .up));
        try equal(0, ui.touch.grid.y);
        tap(t, try point(t, .page_down));
        try equal(@min(visible, Session.scenes - visible) * pitch, ui.touch.grid.y);
        tap(t, try point(t, .page_up));
        try equal(0, ui.touch.grid.y);
        for (0..Session.scenes) |_| {
            const p = point(t, .page_down) catch break;
            tap(t, p);
        }
        try equal((Session.scenes - visible) * pitch, ui.touch.grid.y);
        try std.testing.expectError(error.MissingTouchKey, point(t, .down));
        try std.testing.expectError(error.MissingTouchKey, point(t, .page_down));
        try equal(null, s.strips.items[0].launched);
    }
}
