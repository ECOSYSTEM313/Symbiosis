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
}

/// All navigation, including shortcuts, drag-hover and hardware requests,
/// goes through this check before it can disturb a gesture or hide a page.
pub fn change(ui: *Ui, s: *Session, mode: Mode, to: Ui.View) void {
    const w = &ui.workspace;
    if (ui.preferences.current != null) return;
    // Both focused layouts use the grid. A maximized detail pane can
    // cover Session, and a row or device can replace the clip editor.
    // Reapply either layout even when its mode and view already match.
    if (w.mode == mode and ui.view == to and mode != .clip and mode != .session) {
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
            Ui.Bay.close(ui);
            ui.side = false;
            ui.low = true;
            ui.master = false;
            ui.tab = .clip;
            ui.focus = .clip;
        },
        .session => {
            Ui.Bay.close(ui);
            ui.master = false;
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

/// Reserve space for two groups even while Resume and Back are visible.
/// Only the widest windows fit both on one line with the transport.
pub const tight_width = 1150;
pub const single_row_width = 1630;
pub fn header(ui: *Ui) void {
    const g = &ui.screen;
    const tight = g.w < tight_width;
    const single = g.w >= single_row_width;
    const locked = ui.view_locked;
    const studio = ui.workspace.mode == .studio;
    const y: i32 = if (single) 9 else 1;
    const h: i32 = if (single) 26 else 20;
    const face: @import("../screen.zig").Face = if (tight) .small else .body;
    const group: i32 = if (tight) 328 else 400;
    const second = g.w - group - 8;
    var x = if (single) second - group - 8 else second;
    const view_widths = if (tight) [_]i32{ 32, 56, 32, 26 } else [_]i32{ 40, 68, 40, 32 };
    for ([_]Ui.View{ .grid, .timeline, .rack, .lab }, [_][]const u8{ "GRID", "TIMELINE", "RACK", "LAB" }, view_widths) |v, title, width| {
        const active = studio and ui.view == v;
        ui.plate(x, y, width, h, face, title, if (locked and !active) style.off else style.bright, active, .{ .view = v });
        x += width + 3;
    }
    const modes = if (tight) [_]i32{ 44, 24, 58 } else [_]i32{ 54, 30, 70 };
    for ([_]Mode{ .studio, .dj, .controls }, [_][]const u8{ "STUDIO", "DJ", "CONTROLS" }, modes) |mode, title, width| {
        const active = ui.workspace.mode == mode;
        ui.plate(x, y, width, h, face, title, if (locked and !active) style.off else if (mode == .studio) style.dim else if (active) style.teal else style.bright, active, .{ .workspace = mode });
        x += width + 3;
    }
    ui.plate(x, y, if (tight) 35 else 45, h, face, "MIXER", if (locked) style.off else 0xf3bd79, false, .{ .mix = .window });

    x = second;
    const bottom: i32 = if (single) 9 else 22;
    const widths = if (tight) [_]i32{ 56, 73 } else [_]i32{ 66, 83 };
    for ([_]Mode{ .session, .clip }, [_][]const u8{ "SESSION", "CLIP EDITOR" }, widths) |mode, title, width| {
        const active = ui.workspace.mode == mode;
        const color: u32 = if (mode == .session) style.audio else style.bright;
        ui.plate(x, bottom, width, h, face, title, if (locked and !active) style.off else color, active, .{ .workspace = mode });
        x += width + 3;
    }
    const windows = if (tight) [_]i32{ 67, 63 } else [_]i32{ 94, 87 };
    for ([_]Ui.Touch.View{ .touch_grid, .quick_mix }, windows) |view, width| {
        Ui.Touch.shortcut(ui, view, Ui.Touch.rect(x, bottom, width, h));
        x += width + 3;
    }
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
    // Track creation belongs to the workspace, including empty scenes and Master.
    const right = a.x + a.w - 10;
    const add = right - 144;
    const compact = add < 990;
    ui.small(add, y, 68, 24, "+ MIDI", style.teal, false, .{ .add_track = .midi });
    ui.small(add + 72, y, 72, 24, "+ AUDIO", style.audio, false, .{ .add_track = .audio });
    if (!s.time.front and s.strip().sort().plays()) {
        ui.small(if (compact) 534 else 548, y, 78, 24, if (s.opened() == null) "+ CLIP" else "▶ LAUNCH", tint, s.strip().launched == s.open.scene, if (s.opened() == null) .new_clip else .{ .launch = s.open });
        ui.small(if (compact) 616 else 630, y, if (compact) 54 else 64, 24, "■ STOP", style.dim, false, .{ .stop = i });
        ui.small(if (compact) 674 else 708, y, if (compact) 64 else 92, 24, "▶ SCENE", style.teal, false, .{ .scene = s.open.scene });
    }
    if (!s.time.front) {
        const row = s.scene_settings[s.open.scene];
        const key = if (row.key) |k| @import("clip").music.roots[k.tonic] else "–";
        const label = if (row.tempo) |b| style.print(&text, "ROW  {s}  /  {d:.2} BPM", .{ key, b }) else if (row.key) |k| style.print(&text, "ROW  {s} {s}", .{ key, @import("clip").music.scales[k.scale] }) else "ROW  /  CHRONO";
        const row_x: i32 = if (compact) 742 else 810;
        ui.small(row_x, y, @min(176, add - row_x - 5), 24, style.fit(label, 26), style.teal, ui.tab == .chrono, .{ .row = .{ .open = s.open.scene } });
    }
}
