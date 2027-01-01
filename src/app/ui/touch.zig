//! The two live windows share only the song. Their sizing, scrolling and
//! pending gestures belong to their respective views.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Screen = @import("../screen.zig");
const Menus = @import("../menus.zig");
const style = @import("style.zig");
const Area = style.Area;
const Mix = @import("touch_mix.zig");
pub const Grid = @import("touch_grid.zig");
const Touch = @This();

pub const View = enum { touch_grid, quick_mix };
pub const Key = union(enum) {
    window: View,
    smaller,
    larger,
    timing,
    transport,
    select,
    left,
    right,
    up,
    down,
    page_up,
    page_down,
    locate,
    pad: struct { spot: Session.Spot, track_id: u32, clip_id: u32, armed: bool },
    track: u32,
    scene: usize,
    stop: u32,
    stop_all,
    canvas,
};

pub const round = @import("keycap.zig").round;
pub const box = @import("keycap.zig").box;
pub const bg: u32 = 0x0b0e13;
pub const surface: u32 = 0x161b23;
pub const line: u32 = 0x2c3441;
pub const text: u32 = 0xeff4fa;
pub const muted: u32 = 0x93a2b6;
pub const accent: u32 = 0x55efc6;
pub const red: u32 = 0xff6578;
pub const amber: u32 = 0xffc364;
const head = 68;

view: View = .touch_grid,
size: u8 = 2,
area: Area = .{ .x = 0, .y = head, .w = 0, .h = 0 },
grid: Grid.State = .{},
mix: Mix.State = .{},
press: ?struct { key: Key, x: i32, y: i32, ox: i32, oy: i32, moved: bool = false } = null,

pub fn open(ui: *Ui, mode: View) void {
    if (ui.view_locked or ui.wants != null) return;
    ui.wants = .{ .menu = if (mode == .touch_grid) &Menus.touch_grid else &Menus.quick_mix };
}
pub fn rect(x: i32, y: i32, w: i32, h: i32) Area {
    return .{ .x = x, .y = y, .w = w, .h = h };
}
pub fn label(g: *Screen, a: Area, face: Screen.Face, color: u32, str: []const u8) void {
    const room = @divTrunc(2 * @max(0, a.w - 4), @as(i32, @intCast(@import("../font.zig").cell(face).w)));
    g.center(face, a.x + @divTrunc(a.w, 2), a.y + @divTrunc(a.h, 2), color, style.fit(str, @intCast(room)), 0);
}
pub fn hit(ui: *Ui, a: Area, key: Key) void {
    ui.hit(a.x, a.y, a.w, a.h, if (key == .window) .{ .touch_window = key.window } else .{ .touch_key = key });
}
pub fn held(ui: *const Ui, key: Key) bool {
    const p = ui.touch.press orelse return false;
    return !p.moved and std.meta.eql(p.key, key);
}
fn icon(g: *Screen, mode: View, x: i32, y: i32, color: u32) void {
    switch (mode) {
        .touch_grid => for (0..3) |r| {
            for (0..3) |c| g.rect(x - 8 + @as(i32, @intCast(c)) * 6, y - 8 + @as(i32, @intCast(r)) * 6, 4, 4, color);
        },
        .quick_mix => for ([_]i32{ -6, 0, 6 }, [_]i32{ -3, 4, -1 }) |cx, cy| {
            g.rect(x + cx - 1, y - 8, 2, 16, color);
            g.rect(x + cx - 2, y + cy - 2, 4, 4, color);
        },
    }
}
pub fn shortcuts(ui: *Ui, left: i32, right: i32) void {
    if (right - left < 60) return;
    const w = @min(106, @divTrunc(right - left - 4, 2));
    const g = &ui.screen;
    for ([_]View{ .touch_grid, .quick_mix }, 0..) |view, i| {
        const x = left + @as(i32, @intCast(i)) * (w + 4);
        const tint: u32 = if (ui.view_locked) style.off else if (i == 0) style.teal else 0xf3bd79;
        const a = rect(x, 9, w, 26);
        box(g, a, 4, style.panel, Screen.mix(style.edge, tint, 2, 3));
        icon(g, view, x + (if (w >= 88) @as(i32, 16) else @divTrunc(w, 2)), 22, tint);
        if (w >= 88) label(g, rect(x + 26, 9, w - 28, 26), .small, tint, if (i == 0) "TOUCH GRID" else "QUICK MIX");
        hit(ui, a, .{ .window = view });
    }
}

pub fn button(ui: *Ui, a: Area, key: Key, name: []const u8, color: u32, on: bool, enabled: bool) void {
    const g = &ui.screen;
    const lit = held(ui, key) or on;
    const fg: u32 = if (!enabled) 0x566172 else if (lit) color else text;
    const fill = if (lit) Screen.mix(surface, color, 16, 100) else surface;
    box(g, a, 7, fill, if (lit) color else line);
    label(g, a, .value, fg, name);
    if (enabled) hit(ui, a, key);
}
fn header(ui: *Ui, s: *const Session) void {
    const g = &ui.screen;
    g.rect(0, 0, g.w, head - 1, 0x10141b);
    g.rect(0, head - 1, g.w, 1, line);
    const wide = g.w >= 1000;
    const slim = g.w < 790;
    var x: i32 = 12;
    if (wide) {
        g.spaced(.value, 20, 26, text, "SYMBIOSIS", 3);
        g.rect(118, 19, 1, 30, line);
        x = 136;
    }
    const w: i32 = if (slim) 106 else 134;
    for ([_]View{ .touch_grid, .quick_mix }, [_][]const u8{ "Touch Grid", "Quick Mix" }) |mode, name| {
        const key = Key{ .window = mode };
        const a = rect(x, 10, w, 48);
        const active = ui.touch.view == mode;
        const color: u32 = if (mode == .touch_grid) accent else amber;
        const fg = if (active) color else if (ui.view_locked) 0x566172 else muted;
        box(g, a, 8, if (active or held(ui, key)) Screen.mix(surface, color, 12, 100) else surface, if (active) color else line);
        icon(g, mode, x + (if (slim) @as(i32, 16) else 23), 34, fg);
        label(g, rect(x + 25, 10, w - 28, 48), if (slim) .body else .value, fg, name);
        if (!ui.view_locked) hit(ui, a, key);
        x += w + 6;
    }

    const play = s.engine.playing.load(.monotonic);
    const right = g.w - 12;
    const pw: i32 = if (slim) 80 else 104;
    const tx = right - pw;
    button(ui, rect(tx, 10, pw, 48), .transport, if (play) "■ STOP" else "▶ PLAY", accent, play, true);
    const tw: i32 = if (slim) 72 else 90;
    const qx = tx - tw - 8;
    const timing = rect(qx, 10, tw, 48);
    box(g, timing, 7, surface, if (held(ui, .timing)) accent else line);
    g.center(.small, qx + @divTrunc(tw, 2), 24, muted, "LAUNCH", 1);
    g.center(.value, qx + @divTrunc(tw, 2), 43, text, s.quantize.words(), 0);
    hit(ui, timing, .timing);

    const sx = qx - (if (slim) @as(i32, 102) else 161);
    button(ui, rect(sx, 10, 46, 48), .smaller, "-", accent, false, ui.touch.size > 0);
    button(ui, rect(qx - 54, 10, 46, 48), .larger, "+", accent, false, ui.touch.size < 4);
    if (!slim) {
        g.center(.small, sx + 76, 25, muted, "SIZE", 1);
        for (0..5) |i| g.rect(sx + 57 + 8 * @as(i32, @intCast(i)), 40, 6, 4, if (i <= ui.touch.size) accent else line);
    }
    var buf: [32]u8 = undefined;
    const middle = @divTrunc(x + sx, 2);
    const tick = Session.Timeline.counted(s) orelse Session.Timeline.place(s);
    const bar = s.time.meters.at(tick);
    const two = sx - x >= 214;
    const clock = middle - @as(i32, if (two) 53 else 0);
    g.center(.value, clock, 25, text, style.print(&buf, "{d:.1} BPM", .{s.engine.speed()}), 0);
    const meter = Session.Timeline.Meter.choices[bar.meter];
    const count: i32 = @intCast(meter.beats);
    const pitch = @divTrunc(76, count);
    const beat = bar.beat(tick);
    for (0..@intCast(count)) |i| g.rect(clock - @divTrunc(pitch * count, 2) + @as(i32, @intCast(i)) * pitch, 43, @max(1, pitch - 3), 3, if (!play) line else if (i == beat) accent else 0x31554f);
    if (two) {
        g.rect(middle, 19, 1, 30, line);
        g.center(.small, middle + 53, 24, muted, "BAR · BEAT", 0);
        g.center(.value, middle + 53, 43, text, style.print(&buf, "{d} · {d}", .{ bar.number + 1, beat + 1 }), 0);
    }
}

pub fn draw(ui: *Ui, s: *Session, owner: *Ui, view: View) void {
    const g = &ui.screen;
    if (!g.ensure()) return;
    ui.count = 0;
    ui.window = null;
    ui.touch.view = view;
    ui.touch.area = rect(0, head, g.w, g.h - head);
    const ink = g.bare();
    defer g.ink = ink;
    g.rect(0, 0, g.w, g.h, bg);
    switch (view) {
        .touch_grid => Grid.draw(ui, s, owner),
        .quick_mix => Mix.draw(ui, s, owner, ui.touch.area),
    }
    ui.whole();
    header(ui, s);
}

fn at(ui: *const Ui, x: i32, y: i32) ?Key {
    const h = ui.over(x, y) orelse return null;
    return switch (h.action) {
        .touch_window => |v| .{ .window = v },
        .touch_key => |key| key,
        else => null,
    };
}

pub fn down(ui: *Ui, s: *Session, owner: *Ui, x: i32, y: i32, clicks: usize) void {
    const t = &ui.touch;
    if (t.press != null) resign(ui, s);
    if (t.view == .quick_mix and y >= head) return Mix.down(ui, s, owner, x, y, clicks);
    const key = at(ui, x, y) orelse return;
    t.press = .{ .key = key, .x = x, .y = y, .ox = t.grid.x, .oy = t.grid.y };
}
pub fn move(ui: *Ui, s: *Session, x: i32, y: i32) void {
    const t = &ui.touch;
    if (t.press) |*p| {
        const dx = p.x - x;
        const dy = p.y - y;
        if (!p.moved and @max(@abs(dx), @abs(dy)) < 9) return;
        p.moved = true;
        switch (p.key) {
            .canvas, .track, .scene, .pad => Grid.pan(ui, s, p.ox +| dx, p.oy +| dy),
            else => {},
        }
    } else if (t.view == .quick_mix) Mix.move(ui, s, x, y);
}
pub fn up(ui: *Ui, s: *Session, owner: *Ui, x: i32, y: i32) void {
    const t = &ui.touch;
    if (t.press == null) {
        if (t.view == .quick_mix) Mix.up(ui, s, owner, x, y);
        return;
    }
    move(ui, s, x, y);
    const p = t.press.?;
    t.press = null;
    if (p.moved) {
        if (t.view == .touch_grid) Grid.settle(ui, s);
        return;
    }
    const key = at(ui, x, y) orelse return;
    if (!std.meta.eql(key, p.key)) return;
    switch (key) {
        .window => |v| if (v != t.view) open(ui, v),
        .smaller, .larger => {
            const old = t.size;
            t.size = if (key == .smaller) old -| 1 else @min(4, old + 1);
            if (t.view == .touch_grid) Grid.resize(ui, s, old);
        },
        .transport => s.toggle(),
        .timing => owner.nextLaunchTiming(s),
        else => if (t.view == .touch_grid) Grid.perform(ui, s, owner, key),
    }
}
pub fn wheel(ui: *Ui, s: *Session, x: i32, y: i32, dx: i32, dy: i32) void {
    const t = &ui.touch;
    if (!t.area.has(x, y)) return;
    t.press = null;
    if (t.view == .quick_mix) return Mix.wheel(ui, s, x, y, dx, dy);
    const across = ui.fine and dx == 0;
    Grid.pan(ui, s, t.grid.x +| (if (across) dy else dx), t.grid.y +| (if (across) 0 else dy));
}
pub fn resign(ui: *Ui, s: *Session) void {
    ui.touch.press = null;
    if (ui.touch.view == .quick_mix) Mix.resign(ui, s);
}

test {
    _ = @import("touch_tests.zig");
}
