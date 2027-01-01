//! Horizontal chains for every track. A strip stays at the left when the
//! devices scroll. Collapsing a row is a view operation, never a cable edit.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Patch = @import("../../rack/patch.zig");
const rack = @import("rack.zig");
const strip = @import("rack_strip.zig");
const style = @import("style.zig");
const Area = style.Area;
const pad = 5;
const fold_w = 24;
const gutter = strip.strip_w + fold_w + pad * 2;

pub const Flips = std.StaticBitSet(Session.max_strips + 1);
fn key(s: *const Session, i: usize) usize {
    return if (i == s.strips.items.len) Session.max_strips else s.strips.items[i].number;
}
pub fn expanded(ui: *const Ui, s: *const Session, i: usize) bool {
    return (ui.rack_mode == .core) != ui.rack_flips.isSet(key(s, i));
}
pub fn flip(ui: *Ui, s: *const Session, i: usize) void {
    if (i > s.strips.items.len) return;
    ui.rack_flips.toggle(key(s, i));
    scroll(ui, s, 0, 0);
}

fn panel(ui: *Ui, s: *const Session, id: u32, i: usize, x: *i32, y: i32, role: rack.Box.Role) void {
    const m = s.patch.find(id) orelse return;
    const w = strip.coreWidth(m);
    rack.stand(ui, .{ .id = id, .kind = m.kind, .row = @intCast(i), .x = x.*, .y = y, .w = w, .role = role });
    x.* += w + pad;
}
const Size = struct { w: i32, h: i32 };

/// Routing can cross tracks. Reserve all MIDI and insert devices before
/// consulting their original panel owners, even for collapsed rows.
const Routes = struct {
    ids: [Patch.max_modules]u32 = undefined,
    used: std.StaticBitSet(Patch.max_modules) = .empty,
    rows: [Session.max_strips + 1]struct { first: usize, fx: usize, end: usize } = undefined,
    len: usize = 0,

    fn take(list: *Routes, s: *const Session, chain: []const u32) void {
        for (chain) |id| {
            const k = s.patch.indexOf(id) orelse continue;
            if (list.used.isSet(k)) continue;
            list.used.set(k);
            list.ids[list.len] = id;
            list.len += 1;
        }
    }
    fn collect(list: *Routes, s: *const Session) void {
        var room: [Session.longest]u32 = undefined;
        for (0..s.strips.items.len + 1) |i| {
            const first = list.len;
            list.take(s, s.devices(i, &room));
            const fx = list.len;
            list.take(s, s.chain(i, &room));
            list.rows[i] = .{ .first = first, .fx = fx, .end = list.len };
        }
    }
};

/// Use signal order for MIDI and inserts. Keep the patch in the order the
/// player arranged it, including unconnected helpers and parallel branches.
pub fn place(ui: *Ui, s: *const Session) Size {
    const a = rack.viewport(ui);
    var y = a.y + pad - ui.scroll_y;
    var right = a.x;
    ui.box_count = 0;
    var routes: Routes = .{};
    if (ui.rack_mode == .core or ui.rack_flips.count() != 0) routes.collect(s);
    for (0..s.strips.items.len + 1) |i| {
        const open = expanded(ui, s, i);
        const goal = s.goal(i);
        const owner = if (i == s.strips.items.len) 0 else s.strips.items[i].module.id;
        const w = if (open) strip.strip_w else a.w - 2 * pad - fold_w;
        rack.stand(ui, .{ .id = goal.id, .kind = goal.kind, .x = a.x + pad + fold_w, .y = y, .w = w, .row = @intCast(i), .role = .strip });
        if (open) {
            var x = a.x + gutter - ui.scroll_x;
            const r = routes.rows[i];
            for (routes.ids[r.first..r.fx]) |id| panel(ui, s, id, i, &x, y, .midi);
            for (s.places.items) |p| {
                if (p.owner != owner or p.id == owner or p.id == goal.id) continue;
                const k = s.patch.indexOf(p.id) orelse continue;
                if (!routes.used.isSet(k)) panel(ui, s, p.id, i, &x, y, .patch);
            }
            for (routes.ids[r.fx..r.end]) |id| panel(ui, s, id, i, &x, y, .audio);
            right = @max(right, x + ui.scroll_x);
        }
        y += pad + @as(i32, if (open) strip.core_h else strip.strip_h);
    }
    return .{ .w = right - a.x, .h = y + ui.scroll_y - a.y };
}
pub fn scroll(ui: *Ui, s: *const Session, dx: i32, dy: i32) void {
    const a = rack.viewport(ui);
    const size = place(ui, s);
    const x = std.math.clamp(ui.scroll_x + dx, 0, @max(0, size.w - a.w));
    const y = std.math.clamp(ui.scroll_y + dy, 0, @max(0, size.h - a.h));
    if (x != ui.scroll_x or y != ui.scroll_y) {
        ui.scroll_x = x;
        ui.scroll_y = y;
        _ = place(ui, s);
    }
}
fn height(b: rack.Box) i32 {
    return if (b.role == .strip and b.w != strip.strip_w) strip.strip_h else strip.core_h;
}
pub fn reveal(ui: *Ui, s: *const Session, id: u32) void {
    const a = rack.viewport(ui);
    _ = place(ui, s);
    const i = s.chainOf(id) orelse s.stripOf(id) orelse s.strips.items.len;
    const b = rack.box(ui, id) orelse rack.box(ui, s.goal(i).id) orelse return;
    const top = b.y - a.y - pad;
    const left = b.x - a.x - gutter;
    const dx = if (b.role == .strip) 0 else @min(left, @max(0, b.x + b.w + pad - a.x - a.w));
    scroll(ui, s, dx, @min(top, @max(0, b.y + height(b.*) + pad - a.y - a.h)));
}

pub fn draw(ui: *Ui, s: *const Session) void {
    const g = &ui.screen;
    const a = rack.viewport(ui);
    const main = ui.areas().main;
    const body = Area{ .x = a.x + gutter, .y = a.y, .w = a.w - gutter, .h = a.h };
    const clip = rack.project(ui, body).cut(main) orelse return;
    var right = a.x;
    var bottom = a.y;
    for (ui.boxes[0..ui.box_count], 0..) |b, k| {
        const h = height(b);
        bottom = @max(bottom, b.y + h + pad + ui.scroll_y);
        if (b.role != .strip) right = @max(right, b.x + b.w + pad + ui.scroll_x);
        if (b.y + h <= a.y or b.y >= a.y + a.h) continue;
        if (b.role == .strip) {
            ui.window = a;
            g.within(main.x, main.y, main.w, main.h);
            const open = expanded(ui, s, b.row);
            const skin = ui.look.dress(g, s, s.goal(b.row).skin.text());
            defer ui.look.back(g, skin);
            ui.small(b.x - fold_w, b.y, fold_w - 3, h, if (open) "-" else "+", style.teal, false, .{ .rack_fold = b.row });
            strip.drawStrip(ui, s, b.row, b.x, b.y, b.w, h);
            if (open and (k + 1 == ui.box_count or ui.boxes[k + 1].role == .strip))
                g.text(.small, body.x + 12, b.y + 34, style.dim, "Drop a device here");
            continue;
        }
        if (b.x + b.w <= body.x or b.x >= a.x + a.w) continue;
        ui.window = body;
        g.within(clip.x, clip.y, clip.w, clip.h);
        const m = s.patch.find(b.id) orelse continue;
        const skin = ui.look.dress(g, s, s.goal(b.row).skin.text());
        defer ui.look.back(g, skin);
        const device = ui.look.dress(g, s, Ui.Theme.nameOf(m));
        defer ui.look.back(g, device);
        strip.drawCore(ui, s, m, b.x, b.y, b.w);
    }
    ui.window = a;
    g.within(main.x, main.y, main.w, main.h);
    if (right > a.x + a.w) {
        const all: i64 = right - body.x;
        g.rect(body.x + @as(i32, @intCast(@divTrunc(@as(i64, ui.scroll_x) * body.w, all))), a.y + a.h - 4, @max(8, @divTrunc(body.w * body.w, @as(i32, @intCast(all)))), 3, style.dim);
    }
    if (bottom > a.y + a.h)
        g.rect(a.x + a.w - 4, a.y + @divTrunc(ui.scroll_y * a.h, bottom - a.y), 3, @max(8, @divTrunc(a.h * a.h, bottom - a.y)), style.dim);
}

/// A drop on a track appends to its chain. Aim left of a matching insert
/// to put it before that insert, including off the first screenful.
pub fn aim(ui: *Ui, s: *const Session, cargo: Ui.Cargo, x: i32, y: i32) ?Ui.Goal {
    const p = rack.local(ui, x, y);
    const a = rack.viewport(ui);
    for (ui.boxes[0..ui.box_count], 0..) |b, k| {
        if (b.role != .strip or p[1] < b.y or p[1] >= b.y + height(b)) continue;
        var goal = ui.onto(s, cargo, b.row);
        // A CV or utility device belongs to the chosen channel but needs
        // a free patch position rather than an insert in its audio path.
        if (cargo == .part) {
            for (s.places.items) |position| if (position.id == b.id) {
                goal.to = .{ .rack = .{ .row = position.row, .strip = b.row } };
                goal.fits = true;
                break;
            };
        }
        var at = Area{ .x = a.x + pad, .y = b.y, .w = a.w - 2 * pad, .h = height(b) };
        if (p[0] >= a.x + gutter and (cargo == .effect or cargo == .device)) {
            for (ui.boxes[k + 1 .. ui.box_count]) |d| {
                // An insert beyond the viewport has no visible drop marker.
                // Dropping on a patch with no visible insert appends instead.
                if (d.row != b.row or d.x >= a.x + a.w) break;
                if (d.role != (if (cargo == .effect) rack.Box.Role.audio else rack.Box.Role.midi)) continue;
                if (p[0] >= d.x + @divTrunc(d.w, 2)) continue;
                goal.to.chain.before = d.id;
                at.x = @max(a.x + gutter, d.x - 3);
                at.w = 3;
                break;
            }
        }
        goal.at = rack.project(ui, at).cut(ui.areas().main) orelse return null;
        return goal;
    }
    return null;
}
