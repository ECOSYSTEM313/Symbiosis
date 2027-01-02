//! What stands on the open track, side by side in the order in which notes and
//! sound pass it: MIDI effects, the instrument and the audio effects.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Module = @import("../../rack/module.zig");
const style = @import("style.zig");
const Eighties = @import("eighties.zig");
const Pedals = @import("pedals.zig");
const panel = @import("panel.zig");
const rack = @import("rack.zig");
const Reins = @import("reins.zig");
const Area = style.Area;
const Role = Session.Item.Role;

const top = 26;
pub const Shown = struct { id: u32, role: Role, x: i32, w: i32 };
/// The track in the device view, or the number after the last one for the master.
pub fn strip(ui: *const Ui, s: *const Session) usize {
    return if (ui.master) s.strips.items.len else s.open.strip;
}
fn lines(kind: Module.Kind) i32 {
    // The sound of a sampler needs the room of the third line, and so do the links of
    // the macros.
    return if (kind == .wolf16 or kind == .macros) 2 else 3;
}
fn width(m: *const Module, cross: bool) i32 {
    return @max(panel.width(m, lines(m.kind)) + 8, rack.headWidth(m, cross));
}
/// A patch of several modules has a strip of its own in front.
const patch_w = 74;

fn workspace(ui: *const Ui) Area {
    var a = ui.areas().detail;
    if (ui.profile.on) {
        const inset = @import("load.zig").width;
        a.x += inset;
        a.w -= inset;
    }
    return a;
}

/// Works out where everything stands, from the left edge of the view.
pub fn place(ui: *Ui, s: *const Session) void {
    const a = workspace(ui);
    const i = strip(ui, s);
    var x = a.x + 8 - ui.device_x;
    ui.shown_count = 0;
    const put = struct {
        fn f(u: *Ui, id: u32, role: Role, at: *i32, w: i32) void {
            if (u.shown_count == u.shown.len) return;
            u.shown[u.shown_count] = .{ .id = id, .role = role, .x = at.*, .w = w };
            u.shown_count += 1;
            at.* += w + 6;
        }
    }.f;
    var room: [Session.longest]u32 = undefined;
    if (i < s.strips.items.len) switch (s.strips.items[i].sort()) {
        .midi => put(ui, s.strips.items[i].module.id, .part, &x, panel.ears_w + 16),
        .audio => put(ui, s.strips.items[i].module.id, .part, &x, 116),
        .back, .group => {},
    };
    if (i < s.strips.items.len and Session.Groups.below(s, i) != null) {
        ui.patch_x = x;
        x += Ui.Ice.wide;
    }
    for (s.devices(i, &room)) |id| put(ui, id, .device, &x, width(s.patch.find(id).?, true));
    const made = s.instrument(i, &room);
    if (made.len > 1) {
        ui.patch_x = x;
        x += patch_w + 2;
    }
    for (made) |id| put(ui, id, .instrument, &x, width(s.patch.find(id).?, made.len == 1));
    if (made.len == 0 and i < s.strips.items.len and s.strips.items[i].sort() == .midi) {
        ui.patch_x = x;
        x += 160;
    }
    for (s.chain(i, &room)) |id| put(ui, id, .effect, &x, width(s.patch.find(id).?, true));
    ui.device_end = x;
}
pub fn scroll(ui: *Ui, s: *const Session, dx: i32) void {
    const a = workspace(ui);
    place(ui, s);
    // Some bare room stays behind the last one, to drop things on.
    ui.device_x = std.math.clamp(ui.device_x + dx, 0, @max(0, ui.device_end + ui.device_x + 120 - a.x - a.w));
    place(ui, s);
}
pub fn reveal(ui: *Ui, s: *const Session, id: u32) void {
    const a = workspace(ui);
    place(ui, s);
    for (ui.shown[0..ui.shown_count]) |d| if (d.id == id) {
        if (d.x < a.x + 8) scroll(ui, s, d.x - a.x - 8) else if (d.x + d.w > a.x + a.w - 8) scroll(ui, s, @min(d.x - a.x - 8, d.x + d.w + 8 - a.x - a.w));
        return;
    };
}
/// The effect or MIDI device that something would go in front of here, and
/// where that is.
pub fn gap(ui: *Ui, s: *const Session, role: Role, x: i32) struct { before: ?u32, x: i32 } {
    place(ui, s);
    var at: ?i32 = null;
    for (ui.shown[0..ui.shown_count]) |d| {
        if (d.role != role) {
            // MIDI devices end where the instrument begins.
            if (at == null and role == .device and d.role != .part) at = d.x - 4;
            continue;
        }
        if (x < d.x + @divTrunc(d.w, 2)) return .{ .before = d.id, .x = d.x - 4 };
        at = d.x + d.w + 2;
    }
    return .{ .before = null, .x = at orelse if (role == .device) ui.patch_x - 4 else ui.device_end - 4 };
}

pub fn draw(ui: *Ui, s: *const Session) void {
    const g = &ui.screen;
    const d = workspace(ui);
    const i = strip(ui, s);
    const a = Area{ .x = d.x, .y = d.y + top, .w = d.w, .h = d.h - top };
    // The track has its skin, and in it each device can have one of its own.
    const window = ui.look.dress(g, s, s.goal(i).skin.text());
    defer ui.look.back(g, window);
    g.rect(a.x, a.y, a.w, a.h, style.deep);
    if (ui.profile.on) ui.profile.card(ui, s, i, .{ .x = ui.areas().detail.x, .y = a.y, .w = @import("load.zig").width, .h = a.h });
    scroll(ui, s, 0);
    ui.within(a);
    defer ui.whole();
    ui.hit(a.x, a.y, a.w, a.h, .{ .strip = i });
    const h = a.h - 8;
    const y = a.y + 2;
    var made: usize = 0;
    for (ui.shown[0..ui.shown_count]) |x| made += @intFromBool(x.role == .instrument);
    const midi = i < s.strips.items.len and s.strips.items[i].sort() == .midi;
    if (midi and made == 0) {
        g.frame(ui.patch_x, y, 152, h, style.edge);
        g.center(.small, ui.patch_x + 76, y + @divTrunc(h, 2) - 8, style.dim, "Drop an instrument", 0);
        g.center(.small, ui.patch_x + 76, y + @divTrunc(h, 2) + 8, style.dim, "or a sound here", 0);
    }
    if (i < s.strips.items.len and Session.Groups.below(s, i) != null) Ui.Ice.draw(ui, s, i, ui.patch_x, y, h);
    if (!ui.profile.on) Ui.Ice.drawButton(ui, s, i, ui.device_end + 10, y + 4);
    if (made > 1) {
        const x = ui.patch_x;
        g.rect(x, y, patch_w - 4, h, style.raised);
        g.rect(x, y, patch_w - 4, 2, style.lanes[1]);
        g.text(.body, x + 7, y + 6, style.bright, "Patch");
        g.center(.body, x + patch_w - 14, y + 13, style.dim, "×", 0);
        ui.hit(x + patch_w - 24, y, 20, 24, .{ .unload = i });
        var buf: [16]u8 = undefined;
        g.text(.small, x + 7, y + 24, style.dim, style.print(&buf, "{d} modules", .{made}));
        ui.small(x + 7, y + 46, patch_w - 18, 22, "CABLES", style.lanes[1], false, .{ .view = .rack });
    }
    for (ui.shown[0..ui.shown_count]) |x| {
        if (x.x > a.x + a.w or x.x + x.w < a.x) continue;
        const m = s.patch.find(x.id) orelse continue;
        const track = ui.look.dress(g, s, Ui.Theme.nameOf(m));
        defer ui.look.back(g, track);
        g.rect(x.x, y, x.w, h, style.panel);
        if (Pedals.forKind(m.kind)) |f| f.shell(g, x.x, y, x.w, h);
        if (Eighties.forKind(m.kind)) |fx| fx.panel(g, x.x, y, x.w, h);
        g.frame(x.x, y, x.w, h, if (ui.focus == .device and ui.focus.device == x.id) style.bright else style.edge);
        ui.hit(x.x, y, x.w, h, .{ .title = x.id });
        rack.drawHead(ui, s, m, x.x, y, x.w, if (x.role == .part) style.dim else style.colorFor(m), !s.fixed(x.id) and !(x.role == .instrument and made > 1));
        switch (m.kind) {
            .tape => panel.input(ui, s, i, x.x + 8, y + 25),
            .track => panel.ears(ui, s, i, x.x + 8, y + 25),
            else => panel.draw(ui, s, m, x.x + 4, y + 25, lines(m.kind)),
        }
        if (m.kind == .macros) Reins.buttons(ui, s, m, x.x + 4, y + 25 + 2 * panel.line + 4);
        if (m.kind == .wolf16) panel.drawSample(ui, m, x.x + 4, y + 25 + 2 * panel.line + 6);
    }
    if (ui.shown_count == 0 or ui.shown[ui.shown_count - 1].role != .effect) g.text(.small, ui.device_end + 10, y + @divTrunc(h, 2) - 6, style.dim, "Drop effects here");
    if (ui.device_end + ui.device_x > a.x + a.w) {
        const all = ui.device_end + ui.device_x + 120 - a.x;
        g.rect(a.x + @divTrunc(ui.device_x * a.w, all), a.y + a.h - 3, @divTrunc(a.w * a.w, all), 3, style.edge);
    }
}
