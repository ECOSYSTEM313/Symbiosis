//! The rack: every module of every track on rows, joined by cables.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Module = @import("../../rack/module.zig");
const Track = @import("../../rack/track.zig");
const Patch = @import("../../rack/patch.zig");
const Screen = @import("../screen.zig");
const style = @import("style.zig");
const panel = @import("panel.zig");
const Presets = @import("presets.zig");
const Jack = Ui.Jack;
const unit = panel.unit;
const fit = style.fit;
pub const row_h = 176;
pub const step = row_h + 4;

/// Where a module stands on the screen.
pub const Box = struct { id: u32, kind: Module.Kind, x: i32, y: i32, w: i32, row: u8 };

/// Works out where everything stands.
pub fn place(ui: *Ui, s: *const Session) void {
    const a = ui.areas().main;
    var ends: [Session.rows]i32 = @splat(a.x + 8 - ui.scroll_x);
    ui.box_count = 0;
    for (s.places.items) |p| {
        const m = s.patch.find(p.id) orelse continue;
        const kind = m.kind;
        const d = Module.describe(kind);
        // The name of a plugin may be cut off, but not those of our own.
        const head = if (kind == .plugin) 0 else headWidth(m, true);
        const w = @max(panel.width(m, 2) + 8, (many(m, false, d.in.len) + many(m, true, d.out.len)) * unit + 8, head);
        ui.boxes[ui.box_count] = .{ .id = p.id, .kind = kind, .x = ends[p.row], .y = a.y + 4 - ui.scroll_y + @as(i32, p.row) * step, .w = w, .row = p.row };
        ui.box_count += 1;
        ends[p.row] += w + 6;
    }
}
pub fn box(ui: *const Ui, id: u32) ?*const Box {
    for (ui.boxes[0..ui.box_count]) |*b| if (b.id == id) return b;
    return null;
}
/// How many of the first jacks are on the panel.
fn many(m: *const Module, output: bool, first: usize) i32 {
    var n: i32 = 0;
    for (0..first) |i| n += @intFromBool(m.shows(output, i));
    return n;
}
fn jackAt(m: *const Module, b: *const Box, output: bool, index: usize) [2]i32 {
    const n = if (output) many(m, true, m.about.out.len) else 0;
    const i = many(m, output, index);
    return .{ if (output) b.x + b.w - 4 - unit * (n - i) + unit / 2 else b.x + 4 + unit * i + unit / 2, b.y + 146 };
}
fn portOf(s: *const Session, j: Jack) ?Module.Port {
    const d = Module.describe((s.patch.find(j.id) orelse return null).kind);
    return if (j.output) d.out[j.index] else d.in[j.index];
}
/// The cable from one jack to another, if they fit together.
pub fn between(s: *const Session, a: Jack, b: Jack) ?Patch.Cable {
    if (a.output == b.output) return null;
    const from, const to = if (a.output) .{ a, b } else .{ b, a };
    if (!(portOf(s, from) orelse return null).type.feeds((portOf(s, to) orelse return null).type)) return null;
    return .{ .from = from.id, .output = from.index, .to = to.id, .input = to.index };
}

pub fn scroll(ui: *Ui, s: *const Session, dx: i32, dy: i32) void {
    const a = ui.areas().main;
    place(ui, s);
    var right: i32 = 0;
    var bottom: i32 = 0;
    for (ui.boxes[0..ui.box_count]) |b| {
        right = @max(right, b.x + b.w + ui.scroll_x - a.x);
        bottom = @max(bottom, b.row);
    }
    ui.scroll_x = std.math.clamp(ui.scroll_x + dx, 0, @max(0, right + 8 - a.w));
    // One empty row stays in reach, to drag modules to.
    ui.scroll_y = std.math.clamp(ui.scroll_y + dy, 0, @max(0, (@min(bottom + 2, Session.rows)) * step - a.h + 4));
}
/// The rows of the open track.
pub fn home(ui: *Ui, s: *const Session) void {
    ui.scroll_x = 0;
    const id = if (ui.master) s.out.id else s.strip().module.id;
    for (s.places.items) |p| if (p.id == id) {
        ui.scroll_y = @as(i32, p.row) * step;
    };
    scroll(ui, s, 0, 0);
}
/// Brings a module into sight.
pub fn reveal(ui: *Ui, s: *const Session, id: u32) void {
    place(ui, s);
    const a = ui.areas().main;
    const b = box(ui, id) orelse return;
    const y = b.y - a.y;
    if (y < 0 or y + row_h > a.h) ui.scroll_y = @as(i32, b.row) * step;
    ui.scroll_x += @max(0, b.x + b.w + 8 - a.x - a.w);
    if (b.x < a.x) ui.scroll_x += b.x - a.x - 8;
    scroll(ui, s, 0, 0);
}
pub const Gap = struct { row: u8, before: ?u32, x: i32 };
/// Where something would stand if it were let go of here.
pub fn gap(ui: *Ui, s: *const Session, x: i32, y: i32) Gap {
    place(ui, s);
    const a = ui.areas().main;
    var g = Gap{ .row = @intCast(std.math.clamp(@divFloor(y - a.y - 4 + ui.scroll_y, step), 0, Session.rows - 1)), .before = null, .x = a.x + 5 - ui.scroll_x };
    for (ui.boxes[0..ui.box_count]) |b| {
        if (b.row != g.row) continue;
        g.x = b.x - 3;
        if (x < b.x + @divTrunc(b.w, 2)) {
            g.before = b.id;
            return g;
        }
        g.x = b.x + b.w + 3;
    }
    return g;
}
/// Takes the end of a cable out of an input, or begins a new cable.
pub fn pull(ui: *Ui, s: *Session, j: Jack, x: i32, y: i32) void {
    var end = j;
    if (!j.output) {
        var i = s.patch.cables.items.len;
        while (i > 0) {
            i -= 1;
            const c = s.patch.cables.items[i];
            if (c.to != j.id or c.input != j.index) continue;
            end = .{ .id = c.from, .output = true, .index = c.output };
            ui.say(s.disconnect(c));
            break;
        }
    }
    ui.drag = .{ .cable = .{ .end = end, .x = x, .y = y } };
}

fn colorOf(m: *const Module, output: usize) u32 {
    return switch (Module.describe(m.kind).out[output].type) {
        .notes => if (m.kind == .zones) style.lanes[output] else if (output >= Track.first_lane and output < Track.first_lane + Track.lanes) style.lanes[output - Track.first_lane] else style.bright,
        .audio => style.audio,
        .cv => style.cv,
    };
}
pub fn draw(ui: *Ui, s: *const Session) void {
    const g = &ui.screen;
    const a = ui.areas().main;
    scroll(ui, s, 0, 0);
    place(ui, s);
    ui.within(a);
    defer ui.whole();
    g.rect(a.x, a.y, a.w, a.h, style.deep);
    ui.hit(a.x, a.y, a.w, a.h, .rack);
    for (0..Session.rows) |i| g.rect(a.x, a.y + 2 - ui.scroll_y + @as(i32, @intCast(i)) * step, a.w, 1, style.panel);
    for (ui.boxes[0..ui.box_count]) |*b| if (b.x < a.x + a.w and b.x + b.w > a.x and b.y < a.y + a.h and b.y + row_h > a.y) drawModule(ui, s, b);
    for (s.patch.cables.items) |c| {
        const from = box(ui, c.from) orelse continue;
        const to = box(ui, c.to) orelse continue;
        const giver = s.patch.find(c.from).?;
        drawCable(g, jackAt(giver, from, true, c.output), jackAt(s.patch.find(c.to).?, to, false, c.input), colorOf(giver, c.output));
    }
    if (ui.drag == .cable) {
        const c = ui.drag.cable;
        const b = box(ui, c.end.id) orelse return;
        const fixed = jackAt(s.patch.find(c.end.id) orelse return, b, c.end.output, c.end.index);
        const loose = [2]i32{ c.x, c.y };
        if (c.end.output) drawCable(g, fixed, loose, style.bright) else drawCable(g, loose, fixed, style.bright);
    }
}
/// The title of a module with what can be done to it, for the rack and the
/// device view. Tells how much room is left for the title.
pub fn drawHead(ui: *Ui, s: *const Session, m: *const Module, x: i32, y: i32, w: i32, color: u32, cross: bool) void {
    const g = &ui.screen;
    g.rect(x, y, w, 2, color);
    var right = x + w - 4;
    if (cross) {
        g.center(.body, right - 8, y + 11, style.dim, "×", 0);
        ui.hit(right - 18, y, 22, 20, .{ .remove = m.id });
        right -= 18;
    }
    if (m.switches()) {
        panel.power(ui, right - 8, y + 11, m.off.load(.monotonic));
        ui.hit(right - 18, y, 18, 20, .{ .power = m.id });
        right -= 18;
    }
    if (Presets.suits(m)) {
        const open = ui.bay.of == m.id and ui.bay.page == .presets;
        if (open) g.rect(right - 15, y + 3, 15, 16, style.teal);
        for (0..5) |i| {
            const k: i32 = @intCast(i);
            g.rect(right - 12 + k, y + 9 + k, 9 - 2 * k, 1, if (open) style.back else style.dim);
        }
        ui.hit(right - 17, y, 17, 20, .{ .preset = .{ .open = m.id } });
        right -= 18;
    }
    if (m.kind == .plugin and m.state.plugin.entry != null) if (m.state.plugin.core != null) {
        const core = m.state.plugin.core.?;
        const retry = core == .live and core.live.failed.load(.acquire);
        g.center(.small, right - 23, y + 11, if (retry) style.red else style.teal, if (retry) "RETRY" else "WINDOW", 0);
        ui.hit(right - 46, y, 46, 20, .{ .edit = m.id });
        right -= 46;
        const open = ui.bay.of == m.id and ui.bay.page == .jacks;
        if (open) g.rect(right - 40, y + 3, 36, 16, style.cv);
        g.center(.small, right - 22, y + 11, if (open) style.back else style.cv, "JACKS", 0);
        ui.hit(right - 42, y, 42, 20, .{ .bay = .{ .open = m.id } });
        right -= 44;
    } else if (m.state.plugin.asleep) {
        g.center(.small, right - 23, y + 11, style.cv, "WAKE", 0);
        ui.hit(right - 46, y, 46, 20, .{ .wake = m.id });
        right -= 50;
    } else {
        g.center(.small, right - 25, y + 11, style.red, if (m.state.plugin.rejected) "BAD STATE" else "MISSING", 0);
        right -= 50;
    };
    if (m.kind == .macros) {
        const open = ui.bay.of == m.id and ui.bay.page == .jacks;
        if (open) g.rect(right - 38, y + 3, 34, 16, style.teal);
        g.center(.small, right - 21, y + 11, if (open) style.back else style.teal, "LINKS", 0);
        ui.hit(right - 40, y, 40, 20, .{ .bay = .{ .open = m.id } });
        right -= 42;
    }
    if (m.state == .protein) {
        const failed = m.state.protein.failed() != null;
        g.center(.small, right - 15, y + 11, if (failed) style.red else style.teal, "EDIT", 0);
        ui.hit(right - 30, y, 30, 20, .{ .lab = .{ .open = m.id } });
        right -= 32;
    }
    var buf: [128]u8 = undefined;
    const focused = ui.focus == .device and ui.focus.device == m.id;
    const name = if (m.kind == .track or m.kind == .tape or m.kind == .channel) blk: {
        const i = s.stripOf(m.id) orelse break :blk m.title();
        var other: [@import("../../rack/label.zig").room + 8]u8 = undefined;
        break :blk style.print(&buf, "{s} · {s}", .{ s.title(i, &other), if (m.kind == .channel) "Channel" else "Clips" });
    } else m.title();
    g.text(.body, x + 8, y + 4, if (focused) 0xffffff else style.bright, fit(name, style.body(right - x - 10)));
    // The name of a track can leave no room for what it is.
    const at = x + 16 + Screen.measure(.body, name, 0);
    var ink: u32 = style.dim;
    var what = Module.describe(m.kind).what;
    if (m.kind == .cv_in) {
        const live = m.state.cv_in.reading();
        if (live.input != 0) {
            ink = if (live.peak) style.red else if (live.gate) style.teal else style.bright;
            what = style.print(&buf, "IN {d}  {d:.3} V{s}", .{
                live.input,
                @as(f32, @floatFromInt(live.mv)) / 1000,
                if (live.peak) " PEAK" else if (live.gate) " GATE" else "",
            });
        } else if (ui.interface != null and ui.interface.?.cv.receiving) what = "Waiting for input";
    }
    if (at + Screen.measure(.small, what, 0) <= right - 4) g.text(.small, at, y + 5, ink, what);
    const loud: f32 = @bitCast(m.level.load(.monotonic));
    g.rect(x + 1, y + 20, @intFromFloat(@min(1, @max(0, loud)) * @as(f32, @floatFromInt(w - 2))), 2, color);
}
/// How much a title needs, with what the module is.
pub fn headWidth(m: *const Module, cross: bool) i32 {
    const what = Module.describe(m.kind).what;
    const more: i32 = if (m.kind == .plugin) 90 else if (what.len > 0) 8 + Screen.measure(.small, what, 0) else 0;
    return Screen.measure(.body, m.title(), 0) + 14 + more + (if (cross) @as(i32, 20) else 4) + (if (m.switches()) @as(i32, 18) else 0) + (if (m.state == .protein) @as(i32, 32) else 0) + (if (m.kind == .macros) @as(i32, 42) else 0) + (if (Presets.suits(m)) @as(i32, 18) else 0);
}
fn drawModule(ui: *Ui, s: *const Session, b: *const Box) void {
    const g = &ui.screen;
    const m = s.patch.find(b.id) orelse return;
    const d = Module.describe(b.kind);
    g.rect(b.x, b.y, b.w, row_h, style.panel);
    g.frame(b.x, b.y, b.w, row_h, if (ui.focus == .device and ui.focus.device == b.id) style.bright else style.edge);
    // Clicks on a panel's bare parts must not pan the rack.
    ui.hit(b.x, b.y, b.w, row_h, .{ .title = b.id });
    drawHead(ui, s, m, b.x, b.y, b.w, if (s.stripOf(b.id)) |i| style.tracks[s.strips.items[i].number] else style.dim, !s.fixed(b.id));
    panel.draw(ui, s, m, b.x + 4, b.y + 24, 2);
    if (b.kind == .wolf16) panel.drawSample(ui, m, b.x + 4 + 3 * unit + 8, b.y + 134);
    for ([_]bool{ false, true }) |output| for (if (output) d.out else d.in, 0..) |port, i| {
        if (!m.shows(output, i)) continue;
        var buf: [64]u8 = undefined;
        const j = Jack{ .id = b.id, .output = output, .index = @intCast(i) };
        const at = jackAt(m, b, output, i);
        const color: u32 = if (output) colorOf(m, i) else switch (port.type) {
            .notes => style.bright,
            .audio => style.audio,
            .cv => style.cv,
        };
        // While a cable is in hand, the jacks where it fits light up.
        const fits = ui.drag == .cable and between(s, ui.drag.cable.end, j) != null;
        const x: f32 = @floatFromInt(at[0] * 2);
        const y: f32 = @floatFromInt(at[1] * 2);
        if (output) g.rect(at[0] - unit / 2 + 1, at[1] - 12, unit - 2, 38, style.edge);
        g.disc(x, y, 14, if (fits) style.bright else style.dim, 1);
        g.disc(x, y, 11, style.back, 1);
        g.disc(x, y, 5, color, 1);
        g.center(.small, at[0], at[1] + 18, if (fits) style.bright else style.dim, if (b.kind == .plugin) style.brief(&buf, m.jackName(output, i), 8) else port.name, 0);
        ui.hit(at[0] - unit / 2, at[1] - 14, unit, 42, .{ .jack = j });
    };
}
fn drawCable(g: *Screen, from: [2]i32, to: [2]i32, color: u32) void {
    const a = [2]f32{ @floatFromInt(from[0] * 2), @floatFromInt(from[1] * 2) };
    const b = [2]f32{ @floatFromInt(to[0] * 2), @floatFromInt(to[1] * 2) };
    // Cables hang, the more the longer they are.
    const sag = 24 + @min(90, @abs(b[0] - a[0]) * 0.12);
    var last = a;
    for (1..29) |i| {
        const t = @as(f32, @floatFromInt(i)) / 28;
        const hang = 4 * t * (1 - t) * sag;
        const p = [2]f32{ a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t + hang };
        g.stroke(last[0], last[1], p[0], p[1], 5, color, 0.55, false);
        last = p;
    }
    g.disc(a[0], a[1], 7, color, 1);
    g.disc(b[0], b[1], 7, color, 1);
}
