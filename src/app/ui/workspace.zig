//! Master layouts are window state. They share the project's clip selection,
//! transport, mixer and decks. The normal pages stay directly accessible.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Label = @import("../../rack/label.zig");
const style = @import("style.zig");
const Workspace = @This();

pub const Mode = enum { studio, clip, session, dj, controls };
pub const Step = enum { previous_track, next_track, previous_clip, next_clip };
const Layout = struct {
    view: Ui.View,
    page: Ui.View,
    tab: Ui.Tab,
    low: bool,
    side: bool,
    focus: Ui.Focus,
    pane: Pane,
    restore_browser: bool,
};
pub const Pane = enum { minimum, restore, maximum };
mode: Mode = .studio,
pane: Pane = .restore,
restore_browser: bool = false,
studio: ?Layout = null,

pub fn open(ui: *Ui, s: *Session, mode: Mode) void {
    const to: Ui.View = switch (mode) {
        .studio => if (ui.workspace.studio) |saved| saved.view else ui.view,
        .session => .grid,
        .clip => if (s.time.front) .timeline else .grid,
        .dj => .dj,
        .controls => .controls,
    };
    change(ui, s, mode, to);
    if (mode == .clip and ui.workspace.mode == .clip and !ui.view_locked and ui.preferences.current == null) ui.sizePane(s, .maximum);
}

/// All navigation, including shortcuts, drag-hover and hardware requests,
/// goes through this check before it can disturb a gesture or hide a page.
pub fn change(ui: *Ui, s: *Session, mode: Mode, to: Ui.View) void {
    const w = &ui.workspace;
    if (ui.preferences.current != null) return;
    if (w.mode == mode and ui.view == to) {
        if (mode == .studio and ui.expandedClip() and !ui.navigationBlocked()) ui.sizePane(s, .restore);
        return;
    }
    if (ui.navigationBlocked()) return;
    ui.empty(s);
    if (w.mode == .studio and mode != .studio) {
        w.studio = .{ .view = ui.view, .page = ui.page, .tab = ui.tab, .side = ui.side, .low = ui.low, .focus = ui.focus, .pane = w.pane, .restore_browser = w.restore_browser };
    }
    if (ui.view == .lab) Ui.Lab.leave(ui, s);
    if (ui.view == .dj) Ui.DJ.leave(ui);
    if (mode == .studio and w.restore_browser) ui.side = true;
    w.restore_browser = false;
    w.mode = mode;
    w.pane = if (mode == .clip) .maximum else .restore;
    switch (mode) {
        .studio => if (w.studio) |saved| {
            if (to == saved.view and (to == .rack or to == .lab)) {
                ui.page = saved.page;
                if (saved.page == .timeline and !s.time.front) Ui.Timeline.enter(ui, s);
                if (saved.page == .grid and s.time.front) Ui.Timeline.leave(ui, s);
            }
            ui.side = saved.side;
            ui.low = saved.low;
            ui.tab = saved.tab;
            w.pane = saved.pane;
            w.restore_browser = saved.restore_browser;
            ui.focus = saved.focus;
            if (ui.focus == .device and s.patch.find(ui.focus.device) == null) ui.focus = .track;
            if (ui.focus == .notes and s.slot() == null) ui.focus = .clip;
            w.studio = null;
        },
        .clip => {
            ui.side = false;
            ui.low = true;
            ui.master = false;
            ui.tab = .clip;
            ui.focus = .clip;
        },
        .session => {
            ui.side = false;
            ui.low = false;
            ui.focus = .clip;
        },
        .controls => {
            Ui.Board.cancel(ui);
            Ui.Bay.close(ui);
            Ui.Reins.wait(ui, s, null);
            ui.side = false;
            ui.low = false;
            ui.master = false;
            ui.focus = .clip;
        },
        .dj => {},
    }
    ui.view = to;
    if (to == .grid or to == .timeline) ui.page = to;
    switch (to) {
        .lab => Ui.Lab.enter(ui, s),
        .dj => Ui.DJ.enter(ui, s),
        .controls => if (s.time.front) Ui.Timeline.leave(ui, s),
        .rack => {
            Ui.rack.home(ui, s);
            if (ui.focus == .device) Ui.rack.reveal(ui, s, ui.focus.device);
        },
        .grid => {
            if (s.time.front) Ui.Timeline.leave(ui, s);
            if (mode != .clip) Ui.grid.reveal(ui, s);
        },
        .timeline => if (mode != .clip or !s.time.front) Ui.Timeline.enter(ui, s),
    }
    if (mode == .clip) focusClip(ui, s);
    if (mode == .studio and ui.focus == .lab and to != .lab) ui.focus = .track;
}

fn focusClip(ui: *Ui, s: *const Session) void {
    if (ui.tab != .clip) return;
    ui.focus = if (ui.tracker.on) .tracker else if (ui.score.on) .score else if (Ui.clip.rolls(ui, s)) .notes else if (s.time.front) .timeline else .clip;
}
pub fn step(ui: *Ui, s: *Session, direction: Step) void {
    switch (direction) {
        .previous_track => ui.step(s, -1, 0),
        .next_track => ui.step(s, 1, 0),
        .previous_clip => ui.step(s, 0, -1),
        .next_clip => ui.step(s, 0, 1),
    }
    focusClip(ui, s);
}

pub fn toggle(ui: *Ui, s: *Session) void {
    if (ui.reins.waits != null) Ui.Reins.wait(ui, s, null);
    Ui.Board.cancel(ui);
    if (ui.map.on) Ui.Map.flip(ui);
    ui.view_locked = !ui.view_locked;
    ui.status = if (ui.view_locked) "View locked. Playback and editing stay live. Click LOCKED to switch views again." else "View unlocked.";
}

/// Compact windows keep two rows inside the same transport bar. Positions
/// stay fixed even when automation resume and timeline return appear.
pub const compact_width = 1360;
pub const wide_width = 572;
pub const narrow_width = 236;
pub fn header(ui: *Ui) void {
    const g = &ui.screen;
    const narrow = g.w < compact_width;
    const locked = ui.view_locked;
    const studio = ui.workspace.mode == .studio;
    const y: i32 = if (narrow) 2 else 9;
    const h: i32 = if (narrow) 18 else 26;
    const face = if (narrow) @as(@import("../screen.zig").Face, .small) else .body;
    var x = g.w - @as(i32, if (narrow) narrow_width else wide_width);
    const view_widths = if (narrow) [_]i32{ 33, 54, 33, 25 } else [_]i32{ 38, 60, 38, 32 };
    for ([_]Ui.View{ .grid, .timeline, .rack, .lab }, [_][]const u8{ "GRID", "TIMELINE", "RACK", "LAB" }, view_widths) |v, title, width| {
        const active = studio and ui.view == v;
        ui.plate(x, y, width, h, face, title, if (locked and !active) style.off else style.bright, active, .{ .view = v });
        x += width + 3;
    }
    ui.plate(x, y, if (narrow) 44 else 48, h, face, "STUDIO", if (locked and !studio) style.off else style.dim, studio, .{ .workspace = .studio });
    x += if (narrow) @as(i32, 47) else 51;
    ui.plate(x, y, if (narrow) 24 else 51, h, face, if (narrow) "MIX" else "MIXER", if (locked) style.off else 0xf3bd79, false, .{ .mix = .window });
    x = if (narrow) g.w - narrow_width else x + 61;
    const bottom: i32 = if (narrow) 23 else 9;
    const widths = if (narrow) [_]i32{ 29, 45, 21, 55 } else [_]i32{ 40, 58, 32, 69 };
    for ([_]Mode{ .clip, .session, .dj, .controls }, [_][]const u8{ "CLIP", "SESSION", "DJ", "CONTROLS" }, widths) |mode, title, width| {
        const active = ui.workspace.mode == mode;
        ui.plate(x, bottom, width, h, face, title, if (locked and !active) style.off else if (active) style.teal else style.bright, active, .{ .workspace = mode });
        x += width + 3;
    }
    x += 2;
    const width = g.w - x - 8;
    const color: u32 = if (locked) style.cv else style.dim;
    const ink = if (locked) style.back else color;
    g.rect(x, bottom, width, h, if (locked) color else style.panel);
    g.frame(x, bottom, width, h, color);
    const cy = bottom + @divTrunc(h, 2);
    const hook = x + @as(i32, if (locked) 7 else 10);
    g.frame(hook, cy - 6, 7, 7, ink);
    if (!locked) g.rect(hook, cy - 2, 4, 3, style.panel);
    g.rect(x + 5, cy - 1, 11, 7, ink);
    g.center(.small, x + @divTrunc(width + 14, 2), cy, ink, if (locked) "LOCKED" else "LOCK", 0);
    ui.hit(x, bottom, width, h, .view_lock);
}

/// A compact track and scene navigator replaces the mixer in the focused
/// editor. A temporarily opened browser still needs a usable drop target.
pub const navigator_h = 36;
pub fn navigator(ui: *Ui, s: *const Session) void {
    const a = ui.areas().main;
    const i = s.open.strip;
    const tint = Ui.grid.colorAt(s, i);
    const y = a.y + 6;
    var title: [Label.room + 8]u8 = undefined;
    var text: [Label.room + 56]u8 = undefined;
    const g = &ui.screen;
    g.rect(a.x, a.y, a.w, a.h, style.back);
    ui.small(12, y, 26, 24, "←", tint, false, .{ .clip_step = .previous_track });
    g.rect(41, y, 184, 24, style.panel);
    g.text(.body, 48, y + 5, tint, style.fit(s.title(i, &title), 23));
    ui.small(228, y, 26, 24, "→", tint, false, .{ .clip_step = .next_track });
    ui.small(270, y, 26, 24, "←", style.bright, false, .{ .clip_step = .previous_clip });
    const name = if (s.time.front) Ui.Timeline.titleOf(s, "BLOCK", &text) else style.print(&text, "SCENE {d}", .{s.open.scene + 1});
    g.rect(299, y, 200, 24, style.panel);
    g.center(.small, 399, y + 12, style.bright, style.fit(name, 29), 0);
    ui.small(502, y, 26, 24, "→", style.bright, false, .{ .clip_step = .next_clip });
    if (!s.time.front and s.strip().sort().plays()) {
        ui.small(548, y, 78, 24, if (s.opened() == null) "+ CLIP" else "▶ LAUNCH", tint, s.strip().launched == s.open.scene, if (s.opened() == null) .new_clip else .{ .launch = s.open });
        ui.small(630, y, 64, 24, "■ STOP", style.dim, false, .{ .stop = i });
        ui.small(708, y, 92, 24, "▶ SCENE", style.teal, false, .{ .scene = s.open.scene });
    }
    if (!s.time.front) {
        const row = s.scene_settings[s.open.scene];
        const key = if (row.key) |k| @import("clip").music.roots[k.tonic] else "–";
        const label = if (row.tempo) |b| style.print(&text, "ROW  {s}  /  {d:.2} BPM", .{ key, b }) else if (row.key) |k| style.print(&text, "ROW  {s} {s}", .{ key, @import("clip").music.scales[k.scale] }) else "ROW  /  CHRONO";
        ui.small(810, y, 176, 24, style.fit(label, 26), style.teal, ui.tab == .chrono, .{ .row = .{ .open = s.open.scene } });
    }
}
