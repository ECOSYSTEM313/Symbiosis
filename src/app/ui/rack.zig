//! The rack: every module of every track on rows, joined by cables.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Module = @import("../../rack/module.zig");
const Track = @import("../../rack/track.zig");
const Patch = @import("../../rack/patch.zig");
const Screen = @import("../screen.zig");
const Cables = @import("cables.zig");
const style = @import("style.zig");
const Eighties = @import("eighties.zig");
const Pedals = @import("pedals.zig");
const Minerva1 = @import("../../rack/devices/minerva1/panel.zig");
const Romulus1 = @import("../../rack/devices/romulus1/panel.zig");
const Bench = @import("../../rack/devices/workbench/panel.zig");
const Fly = @import("../../rack/devices/king_fly/panel.zig");
const Primo1 = @import("../../rack/devices/primo1/panel.zig");
const Apollo1 = @import("../../rack/devices/apollo1/panel.zig");
const Vulcan = @import("../../rack/devices/vulcan1/panel.zig");
const Fusion = @import("../../rack/devices/consus7/panel.zig");
const Putney = @import("../../rack/devices/fons4/panel.zig");
const Meridian = @import("../../rack/devices/cardea6/panel.zig");
const Classic = @import("../../rack/devices/classic_panel.zig");
const Coast = @import("../../rack/devices/pales3/panel.zig");
const panel = @import("panel.zig");
const Presets = @import("presets.zig");
const Bundles = @import("bundles.zig");
const Bundle = Session.Bundle;
const Jack = Ui.Jack;
const unit = panel.unit;
const fit = style.fit;
pub const row_h = 176;
pub const step = row_h + 4;
/// At 15 points per HP a 128.5 mm panel is 379.4 points high.
/// A standard bay is 12 HP. Wider devices occupy two, three or more bays.
pub const plate_h = 380;
pub const bay_w = 12 * 15;
pub const Rows = @import("rack_rows.zig");
pub const Mode = enum { panels, core, strips };
const Area = style.Area;

pub fn lens(ui: *const Ui) Screen.Zoom {
    const a = ui.areas().main;
    return .{ .percent = ui.rack_zoom, .x = a.x, .y = a.y };
}
/// The unscaled canvas shares its origin with the viewport. All layout,
/// including cable endpoints, is in this space until the frame is complete.
pub fn viewport(ui: *const Ui) Area {
    const a = ui.areas().main;
    const z = lens(ui);
    return .{ .x = a.x, .y = a.y, .w = z.undo(a.w), .h = z.undo(a.h) };
}
pub fn local(ui: *const Ui, x: i32, y: i32) [2]i32 {
    return lens(ui).point(x, y);
}
fn transform(z: Screen.Zoom, a: Area) Area {
    const x = z.apply(a.x - z.x);
    const y = z.apply(a.y - z.y);
    return .{ .x = x + z.x, .y = y + z.y, .w = z.apply(a.x + a.w - z.x) - x, .h = z.apply(a.y + a.h - z.y) - y };
}
pub fn project(ui: *const Ui, a: Area) Area {
    return transform(lens(ui), a);
}
pub fn zoomAt(ui: *Ui, s: *const Session, x: i32, y: i32, percent: f64) void {
    if (!std.math.isFinite(percent)) return;
    ui.rack_factor = std.math.clamp(percent, 50, 200);
    const next: i32 = @intFromFloat(@round(ui.rack_factor));
    if (next == ui.rack_zoom) return;
    const before = local(ui, x, y);
    ui.rack_zoom = next;
    ui.rack_remainder = .{ 0, 0 };
    const after = local(ui, x, y);
    scroll(ui, s, before[0] - after[0], before[1] - after[1]);
}
pub fn pan(ui: *Ui, s: *const Session, dx: i32, dy: i32) void {
    // Keep fractions between trackpad events. At 200% a one-point
    // movement has to count as half a layout point in either direction.
    var delta: [2]i32 = undefined;
    for ([2]i32{ dx, dy }, &ui.rack_remainder, &delta) |n, *rest, *by| {
        const total = @as(i64, n) * 100 + rest.*;
        by.* = @intCast(@divTrunc(total, ui.rack_zoom));
        rest.* = @intCast(@rem(total, ui.rack_zoom));
    }
    scroll(ui, s, delta[0], delta[1]);
}
pub fn mode(ui: *Ui, s: *const Session, to: Mode, plates: bool) void {
    ui.drum_rack = .{};
    const same = ui.rack_mode == .panels and to == .panels;
    const row = @divTrunc(ui.scroll_y + @divTrunc(pitch(ui), 2), pitch(ui));
    ui.rack_mode = to;
    ui.rack_flips = .empty;
    ui.rack_remainder = .{ 0, 0 };
    ui.faceplates = to == .panels and plates;
    if (same) {
        ui.scroll_x = 0;
        ui.scroll_y = row * pitch(ui);
        scroll(ui, s, 0, 0);
    } else home(ui, s);
    if (ui.focus == .device and s.patch.find(ui.focus.device) != null) reveal(ui, s, ui.focus.device);
    ui.status = switch (to) {
        .panels => if (plates) "3U panels in 12 HP bays. Drag between jacks to patch." else "Wide panels with jacks along the bottom.",
        .core => "Scroll across the chain. Select a device title to open its full panel.",
        .strips => "Use + on any channel to show its devices.",
    };
    const w = ui.look.wardrobe orelse return;
    w.faceplates = ui.faceplates;
    w.rack_mode = @backingInt(to);
    w.remember(ui.look.skin()) catch {
        ui.status = "The rack layout could not be saved.";
    };
}

const rail = 10;
/// Most lines of knobs on a faceplate.
const plate_lines = 4;

pub fn height(ui: *const Ui) i32 {
    return if (ui.faceplates) plate_h else row_h;
}
/// From one row to the next.
pub fn pitch(ui: *const Ui) i32 {
    return if (ui.faceplates) plate_h + rail else step;
}
/// Where the jacks of a panel are.
pub fn jackY(b: *const Box, output: bool) i32 {
    if (!b.plate) return b.y + 146;
    return b.y + plate_h - @as(i32, if (output) 52 else 96);
}

/// Where a module stands on the screen.
pub const Box = struct {
    pub const Role = enum { strip, midi, patch, audio };
    role: Role = .patch,
    id: u32,
    kind: Module.Kind,
    x: i32,
    y: i32,
    w: i32,
    row: u16,
    /// Several modules look like one, or a plate stands before them.
    sort: enum { module, folded, plate } = .module,
    bundle: u32 = 0,
    // Clipped controls drawn on this rack panel, including device-specific layouts.
    first: usize = 0,
    end: usize = 0,
    /// It stands as a faceplate, with its knobs in so many lines.
    plate: bool = false,
    lines: u8 = 2,
};
pub const Lead = struct {
    end: Jack,
    x: i32,
    y: i32,
    cv: bool,
    previous: ?Patch.Cable = null,
};

/// Works out where everything stands.
pub fn place(ui: *Ui, s: *const Session) void {
    if (ui.rack_mode != .panels) {
        _ = Rows.place(ui, s);
        return;
    }
    const a = viewport(ui);
    var ends: [Session.rows]i32 = @splat(a.x + 8 - ui.scroll_x);
    ui.box_count = 0;
    const top = a.y + 4 - ui.scroll_y + @as(i32, if (ui.faceplates) rail - 4 else 0);
    const apart: i32 = if (ui.faceplates) 2 else 6;
    for (s.places.items) |p| {
        const m = s.patch.find(p.id) orelse continue;
        const kind = m.kind;
        if (p.bundle.on()) {
            const n = p.bundle.number;
            if (Bundle.first(s, n).?.id == p.id) {
                const w = widthFor(ui, if (p.bundle.folded) Bundles.width(s, n) else Bundles.plate_w);
                stand(ui, .{ .id = p.id, .kind = kind, .x = ends[p.row], .y = top + @as(i32, p.row) * pitch(ui), .w = w, .row = p.row, .sort = if (p.bundle.folded) .folded else .plate, .bundle = n, .plate = ui.faceplates });
                ends[p.row] += w + apart;
            }
            if (p.bundle.folded) continue;
        }
        const d = Module.describe(kind);
        // The name of a plugin may be cut off, but not those of our own.
        const head = if (kind == .plugin) 0 else headWidth(m, true) - if (ui.faceplates) whatWidth(m) else 0;
        const lines = if (ui.faceplates) linesFor(m, head) else 2;
        const in = many(m, false, d.in.len);
        const out = many(m, true, d.out.len);
        // On a faceplate the outputs have a line of their own.
        const jacks = if (ui.faceplates) @max(in, out) else in + out;
        const body = if (ui.faceplates and Pedals.forKind(m.kind) != null) Pedals.forKind(m.kind).?.bay() else if (ui.faceplates and Module.minerva1Of(m.kind) != null) @as(i32, 360) else if (ui.faceplates and Module.romulus1Of(m.kind) != null) @as(i32, 360) else if (ui.faceplates and (Module.workshopOf(m.kind) != null or Module.flyOf(m.kind) != null or Module.primo1Of(m.kind) != null)) @as(i32, 360) else if (ui.faceplates and Module.apollo1Of(m.kind) != null) @as(i32, 360) else if (ui.faceplates and Module.vulcanOf(m.kind) != null) @as(i32, 360) else if (ui.faceplates and Module.fusionOf(m.kind) != null) Fusion.width(m) else if (ui.faceplates and (m.kind == .cardea6 or m.kind == .fons4)) @as(i32, 1440) else if (ui.faceplates and !Coast.active(s, m) and Classic.skin(s, m) != null) Classic.width(m) else panel.width(m, lines) + 8;
        const w = widthFor(ui, @max(body, jacks * unit + 8, head, if (ui.faceplates) Coast.minimum(m.kind) else 0));
        stand(ui, .{ .id = p.id, .kind = kind, .x = ends[p.row], .y = top + @as(i32, p.row) * pitch(ui), .w = w, .row = p.row, .plate = ui.faceplates, .lines = @intCast(lines) });
        ends[p.row] += w + apart;
    }
}
/// As few lines as it takes to be as narrow as the panel has to be anyway. Those
/// with a picture or a layout of their own keep their two lines.
fn linesFor(m: *const Module, least: i32) i32 {
    if (!panel.stacks(m.kind)) return 2;
    var lines: i32 = 2;
    while (lines < plate_lines and panel.width(m, lines) + 8 > @max(least, 2 * unit + 8)) lines += 1;
    return lines;
}
fn widthFor(ui: *const Ui, minimum: i32) i32 {
    if (!ui.faceplates) return minimum;
    return @divTrunc(minimum + bay_w - 1, bay_w) * bay_w;
}
pub fn stand(ui: *Ui, b: Box) void {
    if (ui.box_count == ui.boxes.len) return;
    ui.boxes[ui.box_count] = b;
    ui.box_count += 1;
}
pub fn box(ui: *const Ui, id: u32) ?*const Box {
    for (ui.boxes[0..ui.box_count]) |*b| if (b.id == id and b.sort != .plate) return b;
    return null;
}
/// The same for a module that may be behind a panel.
fn boxOf(ui: *const Ui, s: *const Session, id: u32) ?*const Box {
    const n = Bundle.hidden(s, id) orelse return box(ui, id);
    for (ui.boxes[0..ui.box_count]) |*b| if (b.sort == .folded and b.bundle == n) return b;
    return null;
}
/// Where a cable ends.
fn socket(s: *const Session, m: *const Module, b: *const Box, output: bool, index: u8) ?[2]i32 {
    // Per-pad returns are grouped at the rack's output edge. The individual
    // endpoints are named in Cables and edited in the pad chain.
    if (m.kind == .drums and output and !m.shows(true, index) and b.sort != .folded)
        return .{ b.x + b.w - 8, jackY(b, true) - 24 };
    return if (b.sort == .folded) Bundles.where(s, b, .{ .id = m.id, .output = output, .index = index }) else jackAt(m, b, output, index);
}
/// How many of the first jacks are on the panel.
fn many(m: *const Module, output: bool, first: usize) i32 {
    var n: i32 = 0;
    for (0..first) |i| n += @intFromBool(m.shows(output, i));
    return n;
}
pub fn jackAt(m: *const Module, b: *const Box, output: bool, index: usize) [2]i32 {
    const n = if (output) many(m, true, m.about.out.len) else 0;
    const i = many(m, output, index);
    return .{ if (output) b.x + b.w - 4 - unit * (n - i) + unit / 2 else b.x + 4 + unit * i + unit / 2, jackY(b, output) };
}
fn cvSource(s: *const Session, j: Jack) bool {
    if (!j.output) return false;
    const m = s.patch.find(j.id) orelse return false;
    return j.index < m.about.out.len and m.about.out[j.index].type == .cv;
}
/// The cable from one jack to another, if they fit together.
pub fn between(s: *const Session, a: Jack, b: Jack) ?Patch.Cable {
    if (a.output == b.output) return null;
    const from, const to = if (a.output) .{ a, b } else .{ b, a };
    const giver = s.patch.find(from.id) orelse return null;
    const receiver = s.patch.find(to.id) orelse return null;
    if (from.index >= giver.about.out.len) return null;
    const out = giver.about.out[from.index].type;
    const input = receiver.inputType(to.index) orelse return null;
    if (!out.feeds(input) or (receiver.cvParam(to.index) != null and out != .cv)) return null;
    return .{ .from = from.id, .output = from.index, .to = to.id, .input = to.index };
}
pub fn setting(action: Ui.Action) ?Ui.Setting {
    return switch (action) {
        .knob => |k| k,
        .choice => |v| v.setting,
        else => null,
    };
}
pub fn drop(ui: *Ui, s: *Session, lead: Lead, x: i32, y: i32) void {
    const h = ui.over(x, y) orelse return;
    const j: Jack = if (h.action == .jack) h.action.jack else blk: {
        if (!ui.areas().main.has(x, y)) return;
        const k = setting(h.action) orelse return;
        const m = s.patch.find(k.id) orelse return;
        if (!lead.cv or m.cvInput(k.index) == null) {
            // A large device has more controls than a cable can name.
            const beyond = lead.cv and m.parent == 0 and k.index >= 256 - Module.cv_base and m.kind == .drums;
            ui.status = if (beyond) "Cables reach pads 1 to 16 and the levels up to pad 32. Link this control to a macro." else "Use a CV output and a highlighted control.";
            return;
        }
        break :blk .{ .id = k.id, .output = false, .index = m.cvInput(k.index).? };
    };
    if (std.meta.eql(j, lead.end)) return;
    var c = between(s, lead.end, j) orelse {
        ui.status = "These two do not fit together.";
        return;
    };
    if (lead.previous) |previous| {
        c.muted = previous.muted;
        if (c.input >= Module.cv_base) c.depth = previous.depth;
    }
    s.connect(c) catch |err| return ui.say(err);
    Cables.added(ui, s, c);
}

pub fn scroll(ui: *Ui, s: *const Session, dx: i32, dy: i32) void {
    if (ui.drum_rack.scroll(ui, s, dx, dy)) return;
    if (ui.rack_mode != .panels) return Rows.scroll(ui, s, dx, dy);
    const a = viewport(ui);
    place(ui, s);
    var right: i32 = 0;
    var bottom: i32 = 0;
    for (ui.boxes[0..ui.box_count]) |b| {
        right = @max(right, b.x + b.w + ui.scroll_x - a.x);
        bottom = @max(bottom, b.row);
    }
    ui.scroll_x = std.math.clamp(ui.scroll_x + dx, 0, @max(0, right + 8 - a.w));
    // One empty row stays in reach, to drag modules to.
    ui.scroll_y = std.math.clamp(ui.scroll_y + dy, 0, @max(0, (@min(bottom + 2, Session.rows)) * pitch(ui) - a.h + 4));
}
/// The rows of the open track.
pub fn home(ui: *Ui, s: *const Session) void {
    ui.scroll_x = 0;
    const id = if (ui.master) s.out.id else s.strip().module.id;
    if (ui.rack_mode != .panels) {
        ui.scroll_y = 0;
        return Rows.reveal(ui, s, id);
    }
    for (s.places.items) |p| if (p.id == id) {
        ui.scroll_y = @as(i32, p.row) * pitch(ui);
    };
    scroll(ui, s, 0, 0);
}
/// Brings a module into sight.
pub fn reveal(ui: *Ui, s: *const Session, id: u32) void {
    if (id != ui.drum_rack.kit) ui.drum_rack = .{};
    if (ui.rack_mode != .panels) return Rows.reveal(ui, s, id);
    place(ui, s);
    const a = viewport(ui);
    const b = boxOf(ui, s, id) orelse return;
    const y = b.y - a.y;
    if (y < 0 or y + height(ui) > a.h) ui.scroll_y = @as(i32, b.row) * pitch(ui);
    // On a wide device, reveal its left edge first (pad grid and mixer).
    ui.scroll_x += @min(b.x - a.x - 8, @max(0, b.x + b.w + 8 - a.x - a.w));
    scroll(ui, s, 0, 0);
}
pub const Gap = struct { row: u16, before: ?u32, x: i32 };
/// Where something would stand if it were let go of here.
pub fn gap(ui: *Ui, s: *const Session, px: i32, py: i32) Gap {
    place(ui, s);
    const x, const y = local(ui, px, py);
    const a = viewport(ui);
    var g = Gap{ .row = @intCast(std.math.clamp(@divFloor(y - a.y - 4 + ui.scroll_y, pitch(ui)), 0, Session.rows - 1)), .before = null, .x = a.x + 5 - ui.scroll_x };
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
    if (!j.output) {
        var i = s.patch.cables.items.len;
        while (i > 0) {
            i -= 1;
            const c = s.patch.cables.items[i];
            if (c.to != j.id or c.input != j.index) continue;
            return unplug(ui, s, c, x, y);
        }
    }
    ui.drag = .{ .cable = .{ .end = j, .x = x, .y = y, .cv = cvSource(s, j) } };
}
pub fn unplug(ui: *Ui, s: *Session, c: Patch.Cable, x: i32, y: i32) void {
    const end = Jack{ .id = c.from, .output = true, .index = c.output };
    ui.say(s.disconnect(c));
    ui.drag = .{ .cable = .{ .end = end, .x = x, .y = y, .cv = cvSource(s, end), .previous = c } };
}

fn colorOf(m: *const Module, output: usize) u32 {
    return switch (Module.describe(m.kind).out[output].type) {
        .notes => if (m.kind == .zones) style.lanes[output] else if (output >= Track.first_lane and output < Track.first_lane + Track.lanes) style.lanes[output - Track.first_lane] else style.bright,
        .audio => style.audio,
        .cv => style.cv,
    };
}
/// Use the actual hit regions. Choices have two halves and a drum pad or
/// matrix page can hide a target while its existing cable remains attached.
fn pin(a: style.Area) [2]i32 {
    return .{ a.x + @min(7, a.w - 1), a.y + @max(0, a.h - 9) };
}
fn anchor(ui: *const Ui, b: *const Box, id: u32, index: usize) [2]i32 {
    for (ui.hits[b.first..b.end]) |*h| {
        const k = setting(h.action) orelse continue;
        if (k.id == id and k.index == index) return pin(h.at);
    }
    // The control is off-screen or another bank is selected.
    return .{ b.x + 10, b.y + 12 };
}
pub fn targets(ui: *Ui, s: *const Session, b: *const Box) void {
    if (ui.drag != .cable or !ui.drag.cable.cv) return;
    const drag = ui.drag.cable;
    const g = &ui.screen;
    var i = b.first;
    while (i < b.end) : (i += 1) {
        const k = setting(ui.hits[i].action) orelse continue;
        if (b.sort == .module and k.id != b.id) continue;
        const m = s.patch.find(k.id) orelse continue;
        if (m.cvInput(k.index) == null) continue;
        var a = ui.hits[i].at;
        if (i + 1 < b.end) if (setting(ui.hits[i + 1].action)) |other| {
            if (std.meta.eql(k, other)) {
                i += 1;
                a.w += ui.hits[i].at.w;
            }
        };
        if (a.w < 4 or a.h < 4) continue;
        const ink: u32 = if (project(ui, a).has(drag.x, drag.y)) style.bright else style.cv;
        g.frame(a.x + 1, a.y + 1, a.w - 2, a.h - 2, ink);
        const point = pin(a);
        g.disc(@floatFromInt(point[0] * 2), @floatFromInt(point[1] * 2), 7, ink, 1);
    }
}

pub fn draw(ui: *Ui, s: *const Session) void {
    const g = &ui.screen;
    const main = ui.areas().main;
    Cables.bar(ui, s);
    scroll(ui, s, 0, 0);
    const a = viewport(ui);
    ui.within(main);
    g.rect(main.x, main.y, main.w, main.h, style.deep);
    ui.hit(main.x, main.y, main.w, main.h, .rack);
    const first = ui.count;
    ui.window = a;
    g.zoom = lens(ui);
    defer {
        // Cable pin and bundle overlays need the original layout until all
        // panels have been drawn. The rest of the UI uses window coordinates.
        if (g.zoom.percent != 100) for (ui.hits[first..ui.count]) |*hit| {
            hit.at = transform(g.zoom, hit.at).cut(main) orelse .{ .x = 0, .y = 0, .w = 0, .h = 0 };
        };
        g.zoom = .{};
        ui.whole();
    }
    if (ui.drum_rack.draw(ui, s)) return;
    if (ui.rack_mode != .panels) return Rows.draw(ui, s);
    place(ui, s);
    for (0..Session.rows) |i| {
        const y = a.y - ui.scroll_y + @as(i32, @intCast(i)) * pitch(ui);
        if (ui.faceplates) drawRail(g, a.x, y, a.w) else g.rect(a.x, y + 2, a.w, 1, style.panel);
    }
    for (ui.boxes[0..ui.box_count]) |*b| if (b.x < a.x + a.w and b.x + b.w > a.x and b.y < a.y + a.h and b.y + height(ui) > a.y) switch (b.sort) {
        .module => drawModule(ui, s, b),
        .folded => Bundles.drawFolded(ui, s, b),
        .plate => Bundles.drawPlate(ui, s, b),
    };
    for (s.patch.cables.items) |c| {
        const from = boxOf(ui, s, c.from) orelse continue;
        const to = boxOf(ui, s, c.to) orelse continue;
        // It is behind the panel.
        if (from == to and from.sort == .folded) continue;
        const giver = s.patch.find(c.from) orelse continue;
        const receiver = s.patch.find(c.to) orelse continue;
        if (!ui.cables.visible(giver, receiver) or c.output >= giver.about.out.len) continue;
        const parameter = receiver.cvParam(c.input);
        const at = if (parameter) |i| anchor(ui, to, c.to, i) else if (c.input < receiver.about.in.len) socket(s, receiver, to, false, c.input) orelse continue else continue;
        const start = socket(s, giver, from, true, c.output) orelse continue;
        const chosen = Cables.active(ui) and ui.cables.chosen != null and ui.cables.chosen.?.same(c);
        const ink: u32 = if (chosen) style.bright else if (c.muted) style.dim else colorOf(giver, c.output);
        drawCable(g, start, at, ink, c.muted);
        if (parameter != null and ui.drag != .cable) {
            ui.hit(at[0] - 6, at[1] - 6, 12, 12, .{ .cables = .{ .inspect = c } });
        }
    }
    if (ui.drag == .cable) {
        const c = ui.drag.cable;
        const b = boxOf(ui, s, c.end.id) orelse return;
        const fixed = socket(s, s.patch.find(c.end.id) orelse return, b, c.end.output, c.end.index) orelse return;
        const loose = local(ui, c.x, c.y);
        if (c.end.output) drawCable(g, fixed, loose, style.bright, false) else drawCable(g, loose, fixed, style.bright, false);
    }
}
pub fn voiceHeaderWidth(kind: Module.Kind) i32 {
    const index = Module.voiceIndex(kind) orelse return 0;
    const all: i32 = if (Module.describe(kind).params[index].min == 0) 36 else 0;
    return 44 + (voiceButtonsLimit(kind, index) - 1) * 22 + all + 10;
}

fn voiceButtonsLimit(kind: Module.Kind, index: usize) i32 {
    const bank: i32 = if (kind == .wave16 or kind == .sample_keys) 16 else 8;
    return @min(bank, Module.describe(kind).params[index].max);
}

pub fn voiceButtons(ui: *Ui, m: *const Module, index: usize, start: i32, y: i32) void {
    const cards = m.nearest(index);
    const count = if (m.kind == .voices) @divTrunc(cards, @min(cards, m.nearest(4))) else cards;
    var x = start;
    const bank = [_][]const u8{ "MONO", "2", "3", "4", "5", "6", "7", "8", "9", "10", "11", "12", "13", "14", "15", "16" };
    const limit: usize = @intCast(voiceButtonsLimit(m.kind, index));
    for (0..limit + 1) |i| {
        const n = (i + 1) % (limit + 1);
        const label = if (n == 0) "ALL" else bank[i];
        if (n == 0 and m.about.params[index].min != 0) break;
        const w: i32 = if (n == 1) 44 else if (n == 0) 36 else 22;
        const active = n == count;
        const ink: u32 = if (active) style.teal else style.dim;
        const g = &ui.screen;
        g.rect(x, y + 4, w - 2, 15, if (active) ink else style.deep);
        g.center(.small, x + @divTrunc(w - 2, 2), y + 11, if (active) style.back else ink, label, 0);
        ui.hit(x, y + 1, w, 20, .{ .voice_count = .{ .id = m.id, .notes = @intCast(n) } });
        x += w;
    }
}

/// The title of a module with what can be done to it, for the rack and the
/// device view. Tells how much room is left for the title.
pub fn drawHead(ui: *Ui, s: *const Session, m: *const Module, x: i32, y: i32, w: i32, color: u32, cross: bool) void {
    const g = &ui.screen;
    g.rect(x, y, w, 2, color);
    var right = x + w - 4;
    // A drum rack can be wider than the viewport. Keep the preset arrow
    // and switches in reach while the pad grid is visible on the left.
    if (m.kind == .drums) {
        if (ui.window) |a| right = @min(right, @max(x + headWidth(m, cross), a.x + a.w - 10));
    }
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
        // A patch has no window. It opens in the lab.
        g.center(.small, right - 23, y + 11, if (retry) style.red else style.teal, if (retry) "RETRY" else if (core == .pd) "EDIT" else "WINDOW", 0);
        ui.hit(right - 46, y, 46, 20, if (core == .pd) .{ .lab = .{ .open = m.id } } else .{ .edit = m.id });
        right -= 46;
        const open = ui.bay.of == m.id and ui.bay.page == .jacks;
        if (open) g.rect(right - 40, y + 3, 36, 16, style.cv);
        const asks = core == .pd and core.pd.asks();
        g.center(.small, right - 22, y + 11, if (open) style.back else if (asks) style.red else style.cv, if (asks) "ASKS" else "JACKS", 0);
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
    if (Ui.Lab.Starters.onPanel(s, m)) |source| {
        g.center(.small, right - 17, y + 11, style.teal, "LAB+", 0);
        ui.hit(right - 34, y, 34, 20, .{ .lab = .{ .derive = source } });
        right -= 36;
    }
    if (m.state == .protein) {
        const failed = m.state.protein.failed() != null;
        g.center(.small, right - 15, y + 11, if (failed) style.red else style.teal, "EDIT", 0);
        ui.hit(right - 30, y, 30, 20, .{ .lab = .{ .open = m.id } });
        right -= 32;
    }
    var buf: [128]u8 = undefined;
    if (ui.profile.on and right - x >= voiceHeaderWidth(m.kind) + 62) {
        ui.profile.badge(ui, s, m.id, right - 20, y + 11);
        right -= 40;
    }
    const focused = ui.focus == .device and ui.focus.device == m.id;
    if (Pedals.forKind(m.kind)) |f| return f.heading(g, x, y, right - x, m.off.load(.monotonic));
    if (Eighties.forKind(m.kind)) |fx| return fx.title(g, m, x, y, right - x, focused);
    const name = if (m.kind == .track or m.kind == .tape or m.kind == .channel) blk: {
        const i = s.stripOf(m.id) orelse break :blk m.title();
        var other: [@import("../../rack/label.zig").room + 8]u8 = undefined;
        break :blk style.print(&buf, "{s} · {s}", .{ s.title(i, &other), if (m.kind == .channel) "Channel" else "Clips" });
    } else m.title();
    const reserve = if (ui.profile.on) voiceHeaderWidth(m.kind) else 0;
    const shown = fit(name, style.body(right - x - 10 - reserve));
    g.text(.body, x + 8, y + 4, if (focused) 0xffffff else style.bright, shown);
    // The name of a track can leave no room for what it is.
    var at = x + 16 + Screen.measure(.body, if (ui.profile.on) shown else name, 0);
    if (Module.voiceIndex(m.kind)) |index| {
        voiceButtons(ui, m, index, at, y);
        at += voiceHeaderWidth(m.kind) - 4;
    }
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
/// The bar that faceplates are screwed to.
pub fn drawRail(g: *Screen, x: i32, y: i32, w: i32) void {
    g.rect(x, y, w, rail, style.raised);
    g.rect(x, y, w, 1, style.edge);
    g.rect(x, y + rail - 1, w, 1, style.back);
    var at = x + 12;
    while (at < x + w) : (at += 30) g.disc(@floatFromInt(at * 2), @floatFromInt((y + rail / 2) * 2), 3, style.back, 1);
}
/// The foot of a faceplate: a plate behind the outputs, a lamp that shows that there
/// is sound, the mark, and a screw in each corner.
fn drawFoot(g: *Screen, m: *const Module, b: *const Box, color: u32) void {
    g.rect(b.x + 1, jackY(b, true) - 18, b.w - 2, 1, style.edge);
    var buf: [48]u8 = undefined;
    const mark = style.print(&buf, "SYMBIOSIS  {d} HP", .{@divTrunc(b.w, 15)});
    const y = b.y + plate_h - 9;
    if (b.w >= Screen.measure(.small, mark, 2) + 40) g.center(.small, b.x + @divTrunc(b.w, 2), y, style.off, mark, 2);
    const loud: f32 = @bitCast(m.level.load(.monotonic));
    const lamp: f32 = @floatFromInt((b.x + b.w - 22) * 2);
    g.disc(lamp, @floatFromInt(y * 2), 4, style.back, 1);
    g.disc(lamp, @floatFromInt(y * 2), 3, color, std.math.clamp(0.15 + 3 * loud, 0.15, 1));
    // Only at the foot. At the head they would cover the title and its buttons.
    for ([_]i32{ b.x + 8, b.x + b.w - 7 }, 0..) |x, side| screw(g, x, b.y + plate_h - 8, side == 0);
}
pub fn screw(g: *Screen, x: i32, y: i32, leans: bool) void {
    const cx: f32 = @floatFromInt(x * 2);
    const cy: f32 = @floatFromInt(y * 2);
    g.disc(cx, cy, 7, style.edge, 1);
    g.disc(cx, cy, 5, style.dim, 1);
    const d: f32 = if (leans) 3 else -3;
    g.line(cx - 3, cy - d, cx + 3, cy + d, 2, style.back);
}
fn whatWidth(m: *const Module) i32 {
    const what = Module.describe(m.kind).what;
    return if (m.kind == .plugin or what.len == 0) 0 else 8 + Screen.measure(.small, what, 0);
}
/// How much a title needs, with what the module is.
pub fn headWidth(m: *const Module, cross: bool) i32 {
    const what = Module.describe(m.kind).what;
    const more: i32 = if (m.kind == .plugin) 90 else if (what.len > 0) 8 + Screen.measure(.small, what, 0) else 0;
    const voices = voiceHeaderWidth(m.kind);
    return Screen.measure(.body, m.title(), 0) + 14 + more + voices + (if (cross) @as(i32, 20) else 4) + (if (m.switches()) @as(i32, 18) else 0) + (if (m.state == .protein) @as(i32, 32) else if (m.kind == .drums or Ui.Lab.Starters.available(m.kind)) @as(i32, 36) else 0) + (if (m.kind == .macros) @as(i32, 42) else 0) + (if (Presets.suits(m)) @as(i32, 18) else 0);
}
fn drawModule(ui: *Ui, s: *const Session, b: *Box) void {
    const g = &ui.screen;
    const m = s.patch.find(b.id) orelse return;
    const d = Module.describe(b.kind);
    const window = ui.look.dress(g, s, if (s.stripOf(b.id)) |i| s.goal(i).skin.text() else "");
    defer ui.look.back(g, window);
    _ = ui.look.dress(g, s, Ui.Theme.nameOf(m));
    const h = height(ui);
    g.rect(b.x, b.y, b.w, h, style.panel);
    const stomp = Pedals.forKind(m.kind);
    if (stomp) |f| {
        f.shell(g, b.x, b.y, b.w, h);
        if (!b.plate) f.foot(g, b.x, b.y, b.w);
    }
    const retro = Eighties.forKind(m.kind);
    if (retro) |fx| {
        fx.panel(g, b.x, b.y, b.w, h);
        fx.sockets(g, m, b.x, b.y, b.w, h, b.plate);
    }
    g.frame(b.x, b.y, b.w, h, if (ui.focus == .device and ui.focus.device == b.id) style.bright else style.edge);
    // Clicks on a panel's bare parts must not pan the rack.
    ui.hit(b.x, b.y, b.w, h, .{ .title = b.id });
    drawHead(ui, s, m, b.x, b.y, b.w, if (s.stripOf(b.id)) |i| style.tracks[s.strips.items[i].number] else style.dim, !s.fixed(b.id));
    b.first = ui.count;
    // On a faceplate the knobs stand in the middle of it.
    const spare = if (b.plate) @divTrunc(b.w - 8 - panel.width(m, b.lines), 2) else 0;
    const coast = b.plate and Coast.active(s, m);
    const classic = if (b.plate and !coast) Classic.skin(s, m) else null;
    const twin = b.plate and b.kind == .cardea6;
    const fons4 = b.plate and b.kind == .fons4;
    const minerva1 = b.plate and Module.minerva1Of(m.kind) != null;
    const romulus1 = b.plate and Module.romulus1Of(m.kind) != null;
    const bench = b.plate and Module.workshopOf(m.kind) != null;
    const fly = b.plate and Module.flyOf(m.kind) != null;
    const primo1 = b.plate and Module.primo1Of(m.kind) != null;
    const apollo1 = b.plate and Module.apollo1Of(m.kind) != null;
    const vulcan = b.plate and Module.vulcanOf(m.kind) != null;
    const fusion = b.plate and Module.fusionOf(m.kind) != null;
    if (b.plate and stomp != null) stomp.?.plate(ui, s, m, b.x, b.y, b.w) else if (minerva1) Minerva1.draw(ui, s, m, b.x, b.y, b.w) else if (romulus1) Romulus1.draw(ui, s, m, b.x, b.y, b.w) else if (bench) Bench.draw(ui, s, m, b.x, b.y, b.w) else if (fly) Fly.draw(ui, s, m, b.x, b.y, b.w) else if (primo1) Primo1.draw(ui, s, m, b.x, b.y, b.w) else if (apollo1) Apollo1.draw(ui, s, m, b.x, b.y, b.w) else if (vulcan) Vulcan.draw(ui, s, m, b.x, b.y, b.w) else if (fusion) Fusion.draw(ui, s, m, b.x, b.y, b.w) else if (fons4) Putney.draw(ui, s, m, b.x, b.y, b.w) else if (twin) Meridian.draw(ui, s, m, b.x, b.y, b.w) else if (classic) |face| Classic.draw(ui, s, m, face, b.x, b.y, b.w) else if (coast) Coast.draw(ui, s, m, b.x, b.y, b.w) else panel.draw(ui, s, m, b.x + 4 + spare, b.y + 24, b.lines);
    b.end = ui.count;
    if (fly) Fly.keys(ui, m, b.x, b.y, b.w);
    targets(ui, s, b);
    if (b.kind == .wolf16) panel.drawSample(ui, m, b.x + 4 + spare + 3 * unit + 8, b.y + 134);
    if (stomp == null and retro == null and b.plate and !coast and !twin and !fons4 and !fusion and !minerva1 and !romulus1 and !bench and !fly and !primo1 and !apollo1 and !vulcan and classic == null) drawFoot(g, m, b, if (s.stripOf(b.id)) |i| style.tracks[s.strips.items[i].number] else style.teal);
    for ([_]bool{ false, true }) |output| for (if (output) d.out else d.in, 0..) |port, i| {
        if (!m.shows(output, i)) continue;
        var buf: [64]u8 = undefined;
        const j = Jack{ .id = b.id, .output = output, .index = @intCast(i) };
        const at = jackAt(m, b, output, i);
        if (minerva1) Minerva1.jack(ui, j, at, port.name, ui.drag == .cable and between(s, ui.drag.cable.end, j) != null) else if (romulus1) Romulus1.jack(ui, j, at, port.name, ui.drag == .cable and between(s, ui.drag.cable.end, j) != null) else if (bench) Bench.jack(ui, m, j, at, port.name, ui.drag == .cable and between(s, ui.drag.cable.end, j) != null) else if (fly) Fly.jack(ui, j, at, port.name, ui.drag == .cable and between(s, ui.drag.cable.end, j) != null) else if (primo1) Primo1.jack(ui, j, at, port.name, ui.drag == .cable and between(s, ui.drag.cable.end, j) != null) else if (apollo1) Apollo1.jack(ui, j, at, port.name, ui.drag == .cable and between(s, ui.drag.cable.end, j) != null) else if (vulcan) Vulcan.jack(ui, j, at, port.name, ui.drag == .cable and between(s, ui.drag.cable.end, j) != null) else if (fusion) Fusion.jack(ui, j, at, port.name, ui.drag == .cable and between(s, ui.drag.cable.end, j) != null) else if (fons4) Putney.jack(ui, m, j, at, port.name, ui.drag == .cable and between(s, ui.drag.cable.end, j) != null) else if (twin) Meridian.jack(ui, m, j, at, port.name, ui.drag == .cable and between(s, ui.drag.cable.end, j) != null) else if (classic) |face| Classic.jack(ui, face, j, at, port.name, ui.drag == .cable and between(s, ui.drag.cable.end, j) != null) else if (coast) Coast.jack(ui, j, at, port.name, port.type == .audio, ui.drag == .cable and between(s, ui.drag.cable.end, j) != null) else drawJack(ui, s, m, j, at, if (b.kind == .plugin) style.brief(&buf, m.jackName(output, i), 8) else port.name);
    };
    Bundles.overlay(ui, s, b, m);
}
pub fn drawJack(ui: *Ui, s: *const Session, m: *const Module, j: Jack, at: [2]i32, name: []const u8) void {
    const g = &ui.screen;
    const d = Module.describe(m.kind);
    const color: u32 = if (j.output) colorOf(m, j.index) else switch (d.in[j.index].type) {
        .notes => style.bright,
        .audio => style.audio,
        .cv => style.cv,
    };
    // While a cable is in hand, the jacks where it fits light up.
    const fits = ui.drag == .cable and between(s, ui.drag.cable.end, j) != null;
    if (Pedals.forKind(m.kind)) |f| {
        f.jack(g, at, name, j.output, fits);
        ui.hit(at[0] - unit / 2, at[1] - 14, unit, 42, .{ .jack = j });
        return;
    }
    if (Eighties.forKind(m.kind)) |fx| {
        fx.jack(g, at, name, j.output, fits);
        ui.hit(at[0] - unit / 2, at[1] - 14, unit, 42, .{ .jack = j });
        return;
    }
    const x: f32 = @floatFromInt(at[0] * 2);
    const y: f32 = @floatFromInt(at[1] * 2);
    if (j.output) g.rect(at[0] - unit / 2 + 1, at[1] - 12, unit - 2, 38, style.edge);
    g.disc(x, y, 14, if (fits) style.bright else style.dim, 1);
    g.disc(x, y, 11, style.back, 1);
    g.disc(x, y, 5, color, 1);
    g.center(.small, at[0], at[1] + 18, if (fits) style.bright else style.dim, name, 0);
    ui.hit(at[0] - unit / 2, at[1] - 14, unit, 42, .{ .jack = j });
}
fn drawCable(g: *Screen, from: [2]i32, to: [2]i32, color: u32, muted: bool) void {
    const a = [2]f32{ @floatFromInt(from[0] * 2), @floatFromInt(from[1] * 2) };
    const b = [2]f32{ @floatFromInt(to[0] * 2), @floatFromInt(to[1] * 2) };
    // Cables hang, the more the longer they are.
    const sag = 24 + @min(90, @abs(b[0] - a[0]) * 0.12);
    var last = a;
    for (1..29) |i| {
        const t = @as(f32, @floatFromInt(i)) / 28;
        const hang = 4 * t * (1 - t) * sag;
        const p = [2]f32{ a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t + hang };
        if (!muted or i % 2 == 1) g.stroke(last[0], last[1], p[0], p[1], if (muted) 3 else 5, color, if (muted) 0.35 else 0.55, false);
        last = p;
    }
    g.disc(a[0], a[1], 7, color, 1);
    g.disc(b[0], b[1], 7, color, 1);
}
