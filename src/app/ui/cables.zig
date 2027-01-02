//! The rack's cable list. Actions remember endpoints, so scrolling, undo or
//! unplugging a different wire can never redirect an edit to another cable.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Module = @import("../../rack/module.zig");
const Cable = @import("../../rack/patch.zig").Cable;
const style = @import("style.zig");
const Cables = @This();

pub const toolbar = 28;
const head = 57;
const line = 76;
const foot = 26;
pub const Filter = enum { all, parameters, plugins };

open: bool = false,
hide_plugins: bool = false,
filter: Filter = .all,
first: usize = 0,
wheel: i32 = 0,
chosen: ?Cable = null,

pub const Press = union(enum) {
    list,
    visibility,
    /// Wide panels or faceplates.
    faceplates,
    filter: Filter,
    previous,
    next,
    inspect: Cable,
    source: Cable,
    destination: Cable,
    toggle: Cable,
    remove: Cable,
    subtract: Cable,
    add: Cable,
    depth: Cable,
};
/// A click on a CV dot opens its row. Dragging unplugs just that cable.
pub const Pin = struct {
    cable: Cable,
    x: i32,
    y: i32,

    pub fn move(p: Pin, ui: *Ui, s: *Session, x: i32, y: i32) void {
        if (@abs(x - p.x) + @abs(y - p.y) < 5) return;
        Ui.rack.unplug(ui, s, current(s, p.cable) orelse return, x, y);
    }
};
pub const Grip = struct {
    cable: Cable,
    x: i32,
    y: i32,
    remainder: i32 = 0,

    // Keep sub-percent movement between events in fine mode. Use incremental
    // changes so pressing Shift during a drag never jumps the modulation.
    pub fn move(g: *Grip, ui: *Ui, s: *Session, x: i32, y: i32) void {
        const distance = (x - g.x) - (y - g.y);
        g.x = x;
        g.y = y;
        const amount = g.remainder + distance * @as(i32, if (ui.fine) 1 else 5);
        g.remainder = @rem(amount, 5);
        const step = @divTrunc(amount, 5);
        if (step == 0) return;
        const c = current(s, g.cable) orelse return;
        const depth: i16 = @intCast(std.math.clamp(c.depth + step, -100, 100));
        if (depth != c.depth) ui.say(s.setCable(c, c.muted, depth));
    }
};

pub fn active(ui: *const Ui) bool {
    return ui.view == .rack and ui.cables.open and ui.bay.of == null and !ui.map.on;
}
fn plugin(from: *const Module, to: *const Module) bool {
    return from.kind == .plugin or to.kind == .plugin;
}
pub fn visible(list: *const Cables, from: *const Module, to: *const Module) bool {
    return !list.hide_plugins or !plugin(from, to);
}
fn accepts(list: *const Cables, s: *const Session, c: Cable) bool {
    return switch (list.filter) {
        .all => true,
        .parameters => c.input >= Module.cv_base,
        .plugins => plugin(s.patch.find(c.from) orelse return false, s.patch.find(c.to) orelse return false),
    };
}
fn current(s: *const Session, saved: Cable) ?Cable {
    for (s.patch.cables.items) |c| if (c.same(saved)) return c;
    return null;
}
fn rows(ui: *const Ui) usize {
    return @intCast(@max(1, @divTrunc(ui.areas().side.h - head - foot, line)));
}
pub fn scroll(ui: *Ui, dy: i32) void {
    const list = &ui.cables;
    list.wheel += std.math.clamp(dy, -10000, 10000);
    const by = @divTrunc(list.wheel, line);
    list.wheel = @rem(list.wheel, line);
    if (by < 0) list.first -|= @abs(by) else list.first += @intCast(by);
}
fn show(ui: *Ui, s: *Session) void {
    if (ui.map.on) Ui.Map.flip(ui);
    if (ui.reins.waits != null) Ui.Reins.wait(ui, s, null);
    Ui.Bay.close(ui);
    ui.cables.open = true;
}
pub fn added(ui: *Ui, s: *const Session, c: Cable) void {
    const list = &ui.cables;
    list.chosen = c;
    list.first = 0;
    list.wheel = 0;
    if (!list.accepts(s, c)) list.filter = .all;
    if (c.input >= Module.cv_base) ui.status = "CV connected. Open CABLES to set the depth or reverse the modulation.";
}

pub fn press(ui: *Ui, s: *Session, what: Press, x: i32, y: i32, twice: bool) void {
    if (ui.view != .rack) return;
    const list = &ui.cables;
    const saved = switch (what) {
        .list => {
            if (twice or ui.navigationBlocked()) return;
            if (active(ui)) list.open = false else show(ui, s);
            return;
        },
        .faceplates => {
            if (twice) return;
            ui.turnPanels(s);
            return;
        },
        .visibility => {
            if (twice) return;
            list.hide_plugins = !list.hide_plugins;
            ui.status = if (list.hide_plugins) "Plug-in wires hidden. All connections stay in place." else "Plug-in wires visible.";
            return;
        },
        .filter => |filter| {
            list.filter = filter;
            list.first = 0;
            list.wheel = 0;
            return;
        },
        .previous, .next => {
            list.wheel = 0;
            if (what == .previous) list.first -|= rows(ui) else list.first += rows(ui);
            return;
        },
        inline else => |c| c,
    };
    const c = current(s, saved) orelse return;
    list.chosen = c;
    switch (what) {
        .inspect => {
            if (!active(ui) and ui.navigationBlocked()) return;
            show(ui, s);
            list.filter = .parameters;
            list.first = 0;
            list.wheel = 0;
            var n = s.patch.cables.items.len;
            while (n > 0) {
                n -= 1;
                const other = s.patch.cables.items[n];
                if (other.same(c)) break;
                if (list.accepts(s, other)) list.first += 1;
            }
        },
        .source, .destination => {
            const id = if (what == .source) c.from else c.to;
            ui.focus = .{ .device = id };
            if (ui.rack_mode != .panels) Ui.rack.mode(ui, s, .panels, true);
            Ui.rack.reveal(ui, s, id);
            const m = s.patch.find(id) orelse return;
            ui.status = style.print(&ui.words, "{s}  /  {s}", .{ m.title(), m.jackName(what == .source, if (what == .source) c.output else c.input) });
        },
        .toggle => if (!twice) ui.say(s.setCable(c, !c.muted, c.depth)),
        .remove => if (!twice) ui.say(s.disconnect(c)),
        .depth, .add, .subtract => {
            const m = s.patch.find(c.to) orelse return;
            _ = m.cvParam(c.input) orelse return;
            if (what == .depth and !twice) {
                ui.drag = .{ .cable_depth = .{ .cable = c, .x = x, .y = y } };
                return;
            }
            const step: i16 = if (ui.fine) 1 else 5;
            const value = if (what == .depth) 100 else std.math.clamp(c.depth + if (what == .add) step else -step, -100, 100);
            if (value != c.depth) ui.say(s.setCable(c, c.muted, value));
        },
        else => unreachable,
    }
}

pub fn bar(ui: *Ui, s: *const Session) void {
    const g = &ui.screen;
    const a = ui.areas().main;
    const y = a.y - toolbar;
    g.rect(a.x, y, a.w, toolbar, style.deep);
    g.rect(a.x, a.y - 1, a.w, 1, style.edge);
    var buf: [32]u8 = undefined;
    ui.small(a.x + 8, y + 4, 88, 20, style.print(&buf, "CABLES  {d}", .{s.patch.cables.items.len}), if (ui.view_locked) style.off else style.teal, active(ui), .{ .cables = .list });
    ui.small(a.x + 104, y + 4, 48, 20, "WIDE", style.teal, ui.rack_mode == .panels and !ui.faceplates, .{ .rack_mode = .panels });
    ui.small(a.x + 156, y + 4, 38, 20, "3U", style.teal, ui.faceplates, .{ .cables = .faceplates });
    ui.small(a.x + 198, y + 4, 48, 20, "CORE", style.teal, ui.rack_mode == .core, .{ .rack_mode = .core });
    ui.small(a.x + 250, y + 4, 56, 20, "STRIPS", style.teal, ui.rack_mode == .strips, .{ .rack_mode = .strips });
    ui.small(a.x + 316, y + 4, 24, 20, "-", style.dim, false, .{ .rack_zoom = -25 });
    ui.small(a.x + 344, y + 4, 50, 20, style.print(&buf, "{d}%", .{ui.rack_zoom}), style.bright, false, .{ .rack_zoom = 0 });
    ui.small(a.x + 398, y + 4, 24, 20, "+", style.dim, false, .{ .rack_zoom = 25 });
    const separate = Ui.RackWindow.native and !ui.rack_window.detached;
    if (ui.rack_mode != .panels) {
        if (separate) ui.small(a.x + 432, y + 4, 70, 20, "WINDOW", style.teal, false, .{ .rack_window = .open });
        const start: i32 = if (separate) 514 else 436;
        const tip = if (ui.rack_mode == .core) "Select a device title for its 3U panel." else "Use + to open a channel's devices.";
        if (style.small(a.w - start - 4) >= tip.len) g.text(.small, a.x + start, y + 8, style.dim, tip);
        return;
    }
    ui.small(a.x + 432, y + 4, 134, 20, if (ui.cables.hide_plugins) "SHOW PLUG-IN WIRES" else "HIDE PLUG-IN WIRES", style.audio, ui.cables.hide_plugins, .{ .cables = .visibility });
    const cv = ui.drag == .cable and ui.drag.cable.cv;
    var x = Ui.Bundles.bar(ui, a.x + 572, y + 4);
    if (separate) {
        const w: i32 = if (a.x + a.w - x >= 70) 64 else 40;
        ui.small(x, y + 4, w, 20, if (w >= 64) "WINDOW" else "WIN", style.teal, false, .{ .rack_window = .open });
        x += w + 5;
    }
    const hint = Ui.Bundles.hint(ui) orelse if (cv) "Drop on a highlighted control or input." else "Drag a CV output to a knob or input.";
    if (style.small(a.x + a.w - x - 6) >= hint.len) g.text(.small, x + 4, y + 8, if (cv) style.cv else style.dim, hint);
}

pub fn draw(ui: *Ui, s: *const Session) void {
    const a = ui.areas().side;
    ui.within(a);
    defer ui.whole();
    const list = &ui.cables;
    const g = &ui.screen;
    const all = s.patch.cables.items;
    var count: usize = 0;
    for (all) |c| count += @intFromBool(list.accepts(s, c));
    const page = rows(ui);
    list.first = @min(list.first, count -| page);
    const end = @min(count, list.first + page);
    g.rect(a.x, a.y, a.w, a.h, style.back);
    g.rect(a.x + a.w - 1, a.y, 1, a.h, style.edge);
    g.text(.body, 10, a.y + 8, style.bright, "CABLES");
    ui.small(a.w - 56, a.y + 5, 46, 18, "CLOSE", style.dim, false, .{ .cables = .list });
    for ([_]Filter{ .all, .parameters, .plugins }, [_][]const u8{ "ALL", "PARAM CV", "PLUG-IN" }, [_]i32{ 9, 62, 148 }, [_]i32{ 48, 81, 74 }) |f, label, x, w| {
        ui.small(x, a.y + 30, w, 20, label, style.teal, list.filter == f, .{ .cables = .{ .filter = f } });
    }
    var n = all.len;
    var index: usize = 0;
    while (n > 0 and index < end) {
        n -= 1;
        const c = all[n];
        if (!list.accepts(s, c)) continue;
        defer index += 1;
        if (index < list.first) continue;
        row(ui, s, c, a.y + head + @as(i32, @intCast(index - list.first)) * line);
    }
    if (count == 0) {
        g.text(.small, 10, a.y + head + 12, style.dim, switch (list.filter) {
            .all => "Drag between jacks to connect.",
            .parameters => "Drag a CV output onto a knob.",
            .plugins => "No plug-in cables.",
        });
    }
    const y = a.y + a.h - foot;
    var buf: [48]u8 = undefined;
    g.text(.small, 10, y + 6, style.dim, style.print(&buf, "{d}-{d} OF {d}", .{ @min(list.first + 1, count), end, count }));
    if (list.first > 0) ui.small(123, y + 2, 47, 19, "PREV", style.bright, false, .{ .cables = .previous });
    if (end < count) ui.small(175, y + 2, 47, 19, "NEXT", style.bright, false, .{ .cables = .next });
}
fn row(ui: *Ui, s: *const Session, c: Cable, y: i32) void {
    const g = &ui.screen;
    const from = s.patch.find(c.from) orelse return;
    const to = s.patch.find(c.to) orelse return;
    const param = to.cvParam(c.input) != null;
    const ink: u32 = if (c.muted) style.dim else switch (from.about.out[c.output].type) {
        .notes => style.teal,
        .audio => style.audio,
        .cv => style.cv,
    };
    const chosen = if (ui.cables.chosen) |v| v.same(c) else false;
    g.rect(6, y, 220, line - 4, if (chosen) style.raised else style.panel);
    g.rect(6, y, 2, line - 4, ink);
    for ([_]*const Module{ from, to }, [_]bool{ true, false }) |m, output| {
        const at = if (output) y + 3 else y + 22;
        var title: [64]u8 = undefined;
        var jack: [64]u8 = undefined;
        const name = m.jackName(output, if (output) c.output else c.input);
        g.text(.small, 13, at + 3, ink, if (output) "OUT" else "IN");
        g.text(.small, 39, at + 3, style.bright, style.brief(&title, m.title(), 14));
        g.text(.small, 130, at + 3, ink, style.brief(&jack, name, 15));
        ui.hit(10, at, 212, 19, .{ .cables = if (output) .{ .source = c } else .{ .destination = c } });
    }
    ui.small(13, y + 45, 34, 20, if (c.muted) "OFF" else "ON", ink, !c.muted, .{ .cables = .{ .toggle = c } });
    if (param) {
        var buf: [32]u8 = undefined;
        const depth = c.depth;
        ui.small(52, y + 45, 19, 20, "-", style.dim, false, .{ .cables = .{ .subtract = c } });
        ui.small(72, y + 45, 70, 20, style.print(&buf, "DEPTH {s}{d}%", .{ if (depth > 0) "+" else "", depth }), ink, false, .{ .cables = .{ .depth = c } });
        ui.small(143, y + 45, 19, 20, "+", style.dim, false, .{ .cables = .{ .add = c } });
        const width = @divTrunc(@as(i32, @abs(depth)) * 34, 100);
        g.rect(if (depth < 0) 107 - width else 107, y + 66, width, 2, ink);
    } else {
        const kind = switch (from.about.out[c.output].type) {
            .notes => "NOTES",
            .audio => "AUDIO",
            .cv => "CV",
        };
        g.text(.small, 60, y + 50, style.dim, if (ui.cables.visible(from, to)) kind else "WIRE HIDDEN");
    }
    ui.small(169, y + 45, 51, 20, "REMOVE", style.dim, false, .{ .cables = .{ .remove = c } });
}
