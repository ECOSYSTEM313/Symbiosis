//! The 4 × 4 rack lives inside DRUMS. These are the same children and the
//! same note editor as the device strip, even with another Rack window open.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Module = @import("../../rack/module.zig");
const Drum = @import("../../rack/drum.zig");
const Keys = @import("drum_keys.zig");
const View = @import("drum_rack.zig");
const Chain = Session.PadChain;
const style = @import("style.zig");
const Screen = @import("../screen.zig");
const panel = Ui.panel;
const Area = style.Area;
const Editor = @This();
const inspector = 436;
const cell_h = 156;
const min_w = 114;
const cols = 4;
const pad_colors = [_]u32{ 0xff794a, 0x6ec7ef, 0xe396fc, 0xf3cd67, 0x61dbbc, 0xfa8296 };

origin: ?Area = null,
id: u32 = 0,
top: i32 = 0,
left: i32 = 0,
end_y: i32 = 0,
end_x: i32 = 0,
split: i32 = 0,
cell_w: i32 = 0,
row_h: i32 = 80,
loose: u32 = 0,
page: usize = 0,
address: ?Ui.Setting = null,

pub fn wheel(e: *Editor, ui: *const Ui, s: *const Session, x: i32, y: i32, dx: i32, dy: i32) bool {
    if (e.under(ui, s, x, y) == null) return false;
    e.top = std.math.clamp(e.top + dy, 0, e.end_y);
    e.left = std.math.clamp(e.left + dx, 0, e.end_x);
    return true;
}
pub fn under(e: *const Editor, ui: *const Ui, s: *const Session, x: i32, y: i32) ?Ui.Setting {
    if (ui.tab != .canyon or !ui.low or !ui.canyon.modules or ui.canyon.box.on) return null;
    const bounds = e.origin orelse return null;
    if (!bounds.has(x, y)) return null;
    const kit = Ui.Canyon.kitOf(ui, s) orelse return null;
    if (kit.id != e.id) return null;
    if (ui.canyon.xox) {
        const row = @divTrunc(y + e.top - bounds.y, e.row_h);
        const col = @divTrunc(x + e.left - bounds.x, e.cell_w);
        if (row >= 8 or col >= 2) return null;
        return .{ .id = kit.id, .index = kit.chosen / Drum.bank * Drum.bank + @as(usize, @intCast(row * 2 + col)) };
    }
    const ux = x + e.left - bounds.x;
    const uy = y + e.top - bounds.y;
    if (ux >= e.split) return .{ .id = kit.id, .index = kit.chosen };
    if (uy >= cell_h * 4 or ux < 0 or uy < 0) return null;
    const col: usize = @intCast(@divTrunc(ux, e.cell_w));
    const row: usize = @intCast(@divTrunc(uy, cell_h));
    if (col >= 4 or row >= 4) return null;
    return .{ .id = kit.id, .index = (kit.chosen / Drum.bank) * Drum.bank + (3 - row) * cols + col };
}

pub fn draw(e: *Editor, ui: *Ui, s: *const Session, kit: *const Module, bounds: Area) void {
    const rail: i32 = 68;
    if (bounds.w <= rail or bounds.h < 32) return;
    const faces = ui.canyon.rack_faces;
    var a = bounds;
    a.x += rail;
    a.w -= rail;
    ui.within(bounds);
    ui.screen.rect(bounds.x, bounds.y, rail, bounds.h, style.deep);
    ui.small(bounds.x + 4, bounds.y + 5, 60, 23, "SEQ", style.teal, !faces and !ui.canyon.xox, .{ .drum_rack = .{ .faces = false } });
    ui.small(bounds.x + 4, bounds.y + 32, 60, 23, "RACK", style.drums, faces, .{ .drum_rack = .{ .faces = true } });
    ui.small(bounds.x + 4, bounds.y + 59, 60, 23, "XOX", style.teal, ui.canyon.xox, .{ .drum_rack = .xox });
    const first = kit.chosen / Drum.bank * Drum.bank;
    panel.overview(ui, s, kit, .{ .x = bounds.x + 4, .y = bounds.y + 86, .w = 60, .h = bounds.h - 90 }, first, Drum.bank, kit.chosen);
    if (kit.kind != .drums or a.h <= 0 or a.w <= 0) return;
    const g = &ui.screen;
    if (e.id != kit.id) e.* = .{ .id = kit.id };
    if (e.address == null or e.address.?.index != kit.chosen) {
        e.address = .{ .id = kit.id, .index = kit.chosen };
        e.loose = 0;
        e.page = 0;
    }
    if (ui.canyon.xox) return wall(e, ui, s, kit, a);
    e.origin = a;
    e.cell_w = std.math.clamp(@divTrunc(a.w - inspector - 8, cols), min_w, 285);
    e.split = e.cell_w * cols;
    e.end_x = @max(0, e.split + inspector + 6 - a.w);
    e.left = @min(e.left, e.end_x);
    ui.within(a);
    g.rect(a.x, a.y, a.w, a.h, style.back);
    const x = a.x - e.left;
    const y = a.y - e.top;
    const start = kit.chosen / Drum.bank * Drum.bank;
    const pads = forBank(s, kit, start);
    for (0..4) |r| {
        const top = y + @as(i32, @intCast(r)) * cell_h;
        Ui.rack.drawRail(g, x, top, e.split);
        for (0..cols) |c| {
            const at = (3 - r) * cols + c;
            const pad: u8 = @intCast(start + at);
            face(ui, s, kit, pads[at], pad, x + @as(i32, @intCast(c)) * e.cell_w + 2, top + 10, e.cell_w - 4);
        }
    }
    Ui.rack.drawRail(g, x, y + 4 * cell_h, e.split);
    const height = side(e, ui, s, kit, pads[kit.chosen % Drum.bank], x + e.split + 4, y);
    e.end_y = @max(0, @max(height, 4 * cell_h + 10) - a.h);
    e.top = @min(e.top, e.end_y);
    if (e.end_y > 0) {
        const bar = @max(6, @divTrunc(a.h * a.h, e.end_y + a.h));
        g.rect(a.x + a.w - 3, a.y + @divTrunc((a.h - bar) * e.top, e.end_y), 3, bar, style.edge);
    }
}
fn wall(e: *Editor, ui: *Ui, s: *const Session, kit: *const Module, bounds: Area) void {
    const g = &ui.screen;
    g.rect(bounds.x, bounds.y, bounds.w, bounds.h, style.back);
    Keys.layers(ui, bounds.x + 3, bounds.y + 4, 50);
    Keys.navigation(ui, s, bounds.x + 459, bounds.y + 4);
    var a = bounds;
    a.y += 31;
    a.h -= 31;
    if (a.h <= 0) return;
    e.origin = a;
    e.cell_w = @max(420, @divTrunc(a.w - 4, 2));
    e.row_h = std.math.clamp(@divTrunc(a.h, 8), 76, 160);
    e.split = e.cell_w * 2;
    e.end_y = @max(0, 8 * e.row_h - a.h);
    e.end_x = @max(0, e.split - a.w);
    e.top = @min(e.top, e.end_y);
    e.left = @min(e.left, e.end_x);
    ui.within(a);
    const start = kit.chosen / Drum.bank * Drum.bank;
    const pads = forBank(s, kit, start);
    for (pads, 0..) |child, j| {
        const i: i32 = @intCast(j);
        const pad: u8 = @intCast(start + j);
        const x = a.x + @mod(i, 2) * e.cell_w - e.left;
        const y = a.y + @divTrunc(i, 2) * e.row_h - e.top;
        if (y >= a.y + a.h or y + e.row_h <= a.y) continue;
        const w = e.cell_w - 3;
        const selected = pad == kit.chosen or Ui.Canyon.marked(ui, kit.id, pad);
        const color = Keys.Palette.rainbow.color(j);
        g.rect(x, y, w, e.row_h - 3, style.panel);
        g.frame(x, y, w, e.row_h - 3, if (selected) color else style.edge);
        g.rect(x + 3, y + 3, 4, 19, color);
        var buf: [80]u8 = undefined;
        var name: [48]u8 = undefined;
        g.text(.small, x + 12, y + 7, if (selected) color else style.bright, style.print(&buf, "{d:0>2}   {s}", .{ @as(usize, pad) + 1, if (child) |voice| Drum.padTitle(voice, &name) else "DROP VOICE" }));
        ui.hit(x, y, w, e.row_h - 3, .{ .pad = .{ .id = kit.id, .index = pad } });
        if (child) |voice| {
            panel.padSwitch(ui, kit, Drum.control(Drum.mute, pad), x + w - 53, y + 3, 23, 19, "M");
            panel.padSwitch(ui, kit, Drum.control(Drum.solo, pad), x + w - 28, y + 3, 23, 19, "S");
            Keys.strip(ui, s, voice, x + 3, y + 25, w - 6, e.row_h - 31);
        }
    }
    if (e.end_y > 0) g.rect(a.x + a.w - 3, a.y + @divTrunc(e.top * a.h, 8 * e.row_h), 3, @divTrunc(a.h * a.h, 8 * e.row_h), style.teal);
}
fn forBank(s: *const Session, kit: *const Module, start: usize) [Drum.bank]?*Module {
    var result: [Drum.bank]?*Module = @splat(null);
    for (s.patch.modules.items) |m| if (m.parent == kit.id and m.pad >= start and m.pad < start + Drum.bank) {
        result[m.pad - start] = m;
    };
    return result;
}

fn face(ui: *Ui, s: *const Session, kit: *const Module, child: ?*const Module, i: u8, x: i32, y: i32, w: i32) void {
    const g = &ui.screen;
    const selected = kit.chosen == i or Ui.Canyon.marked(ui, kit.id, i);
    const color: u32 = if (child) |m| pad_colors[@as(usize, @backingInt(m.kind)) % pad_colors.len] else style.off;
    const metal: u32 = if (child == null) style.deep else if (selected) Screen.mix(style.raised, color, 14, 100) else style.panel;
    var buf: [48]u8 = undefined;
    const h = cell_h - 11;
    g.rect(x, y, w, h, metal);
    g.frame(x, y, w, h, if (selected) style.drums else style.edge);
    g.rect(x + 2, y + 2, w - 4, 22, if (selected) style.drums else Screen.mix(style.deep, color, 20, 100));
    const ink: u32 = if (selected) style.back else color;
    g.text(.small, x + 6, y + 8, ink, style.print(&buf, "{d:0>2}", .{@as(usize, i) + 1}));
    var title: [48]u8 = undefined;
    const label = if (child) |m| Drum.padTitle(m, &title) else "EMPTY";
    g.text(.small, x + 30, y + 8, if (selected) style.back else style.bright, style.fit(label, style.small(w - 36)));
    ui.hit(x, y, w, h, .{ .pad = .{ .id = kit.id, .index = i } });
    const cx = x + @divTrunc(w, 2);
    if (child) |m| {
        if (ui.canyon.rack_faces) {
            // Same device and control IDs as the full inspector. Selectors take two slots.
            var left = x + 5;
            for (m.about.params, 0..) |param, j| {
                const span: i32 = if (param.labels == null) 50 else 100;
                if (left + span > x + w - 4) break;
                panel.setting(ui, s, m, j, left, y + 29);
                left += span;
            }
            g.rect(x + 5, y + 82, w - 10, 1, style.edge);
            panel.padSwitch(ui, kit, Drum.control(Drum.mute, i), x + 6, y + 88, 24, 21, "M");
            panel.padSwitch(ui, kit, Drum.control(Drum.solo, i), x + 33, y + 88, 24, 21, "S");
            g.text(.small, x + 61, y + 94, style.dim, style.print(&buf, "K{d}", .{Drum.keyOf(i)}));
            if (w >= 160) g.text(.small, x + w - 58, y + 94, color, style.fit(m.about.what, 8));
        } else {
            const has_knob = w >= 157;
            const kp = if (has_knob) x + 6 else cx - 48;
            Keys.drawSquare(ui, s, m, kp, y + 29);
            if (has_knob) {
                const knob_x = if (w >= 209) x + w - 103 else x + w - 53;
                panel.setting(ui, s, kit, Drum.control(Drum.level, i), knob_x, y + 31);
                if (w >= 209) panel.setting(ui, s, kit, Drum.control(Drum.side, i), knob_x + 50, y + 31);
                panel.padSwitch(ui, kit, Drum.control(Drum.mute, i), knob_x, y + 88, 22, 21, "M");
                panel.padSwitch(ui, kit, Drum.control(Drum.solo, i), knob_x + 24, y + 88, 22, 21, "S");
                if (w >= 209) g.text(.small, knob_x + 53, y + 94, style.dim, style.print(&buf, "K{d}", .{Drum.keyOf(i)}));
            }
        }
        const peak = std.math.clamp(@as(f32, @bitCast(m.level.load(.monotonic))), 0, 1);
        const route = Drum.outputs[@intCast(kit.nearest(Drum.bus(i)))];
        g.rect(x + 6, y + 116, w - 12, 2, style.deep);
        g.rect(x + 6, y + 116, @intFromFloat(@as(f32, @floatFromInt(w - 12)) * peak), 2, color);
        g.center(.small, cx, y + 132, color, style.print(&buf, "+ FX  /  {s}", .{route}), 0);
        ui.hit(x + 15, y + 121, w - 30, 22, .{ .drum_rack = .{ .inspect = .{ .id = kit.id, .index = i } } });
    } else {
        g.center(.value, cx, y + 63, style.dim, "+", 0);
        g.center(.small, cx, y + 88, style.off, "DROP VOICE", 0);
        g.center(.small, cx, y + 132, style.off, style.print(&buf, "KEY {d}", .{Drum.keyOf(i)}), 0);
    }
    Ui.rack.screw(g, x + 8, y + 132, true);
    Ui.rack.screw(g, x + w - 9, y + 132, false);
}

fn side(e: *Editor, ui: *Ui, s: *const Session, kit: *const Module, child: ?*const Module, x: i32, y: i32) i32 {
    const g = &ui.screen;
    const i = kit.chosen;
    var buf: [88]u8 = undefined;
    const bright = style.bright;
    const ink = style.drums;
    const w = inspector;
    Ui.rack.drawRail(g, x, y, w);
    const m = child orelse {
        g.frame(x, y + 10, w, 435, style.edge);
        g.text(.body, x + 19, y + 39, ink, style.print(&buf, "PAD {d}   /   KEY {d}", .{ @as(usize, i) + 1, Drum.keyOf(i) }));
        g.text(.body, x + 19, y + 78, bright, if (ui.rack_window.detached) "Empty pad" else "Drop a drum synth or sample here.");
        g.text(.small, x + 19, y + 111, style.dim, if (ui.rack_window.detached) "Add a sound to this pad in the project window." else "Use SYNTHS or SAMPLES above to open the library.");
        ui.hit(x, y + 10, w, 435, .{ .pad = .{ .id = kit.id, .index = i } });
        return 447;
    };
    const count = Drum.onPad(Module.synthOf(m.kind).?, m.params.len);
    var lay: [128]panel.Cell = undefined;
    var lines: i32 = 2;
    while (lines < 10 and panel.arrange(m, m.about.params[0..count], lines, &lay)[1] > 8) lines += 1;
    const top = y + @as(i32, if (ui.canyon.rack_faces) 44 else 173);
    const split = top + lines * panel.line + 3;
    const lower = split + 161;
    const footer = lower + 138;
    g.rect(x, y + 10, w, footer - y - 10, style.panel);
    g.frame(x, y + 10, w, footer - y - 10, style.edge);
    g.rect(x + 1, y + 11, w - 2, 25, style.raised);
    g.text(.body, x + 9, y + 17, bright, style.fit(m.title(), 26));
    g.text(.small, x + 255, y + 19, ink, style.fit(m.about.what, 20));
    if (!ui.canyon.rack_faces) Keys.drawPair(ui, s, m, x + 9, y + 43);
    panel.settings(ui, s, m, m.about.params[0..count], x + 16, top, lines);
    g.rect(x + 4, split, w - 8, 1, style.edge);
    g.text(.small, x + 12, split + 12, ink, "OUTPUT");
    for (Drum.outputs, 0..) |out, port| {
        ui.small(x + 69 + @as(i32, @intCast(port)) * 38, split + 5, 36, 21, out, View.colors[port], kit.nearest(Drum.bus(i)) == port, .{ .drum_rack = .{ .chain = .{ .route = @intCast(port) } } });
    }
    const bus: usize = @intCast(kit.nearest(Drum.bus(i)));
    const first = View.destination(s, kit.id, bus) orelse if (bus != 0) "Main" else "Unpatched";
    g.text(.small, x + 267, split + 12, style.dim, style.fit(first, 20));
    panel.padEffects(ui, kit, x + 12, split + 33);
    for ([_]usize{ Drum.level, Drum.side, Drum.attack, Drum.sustain }, 0..) |base, k| {
        panel.setting(ui, s, kit, Drum.control(base, i), x + 209 + @as(i32, @intCast(k)) * 52, split + 39);
    }
    panel.setting(ui, s, kit, Drum.control(Drum.choke, i), x + 208, split + 98);
    panel.padSwitch(ui, kit, Drum.control(Drum.mute, i), x + 316, split + 108, 47, 22, "MUTE");
    panel.padSwitch(ui, kit, Drum.control(Drum.solo, i), x + 367, split + 108, 47, 22, "SOLO");
    e.chain(ui, s, kit, x + 10, lower);
    Ui.rack.drawRail(g, x, footer, w);
    return footer + 10 - y;
}

pub const Action = union(enum) {
    page: i8,
    loose: i8,
    add: u32,
    detach: u32,
    view: u32,
    route: u3,
};
pub fn press(e: *Editor, ui: *Ui, s: *Session, action: Action) void {
    const target = e.address orelse return;
    const kit = s.patch.find(target.id) orelse return;
    if (kit.kind != .drums or kit.chosen != target.index) return;
    // Routing follows the pinned rack even while the project is editing a
    // different track. The lower DRUMS tab still follows the open track.
    const pinned = ui.view == .rack and ui.rack_mode == .panels and
        ui.drum_rack.mode == .modules and ui.drum_rack.kit == kit.id;
    if (!pinned and Ui.Canyon.kitOf(ui, s) != kit) return;
    const pad = kit.chosen;
    switch (action) {
        .page => |by| e.page = if (by < 0) e.page -| 1 else e.page + 1,
        .route => |port| ui.say(Chain.route(s, kit.id, pad, port)),
        .loose => |by| e.loose = e.candidate(s, by),
        .add => |id| {
            if (!Chain.available(s, kit.id, id)) return;
            Chain.attach(s, kit.id, pad, id) catch |err| return ui.say(err);
            e.loose = 0;
            e.page = Chain.max;
        },
        .detach => |id| {
            Chain.remove(s, kit.id, pad, id) catch |err| return ui.say(err);
            e.loose = id;
            ui.status = "Processor detached. It is still available in the rack.";
        },
        .view => |id| {
            if (ui.navigationBlocked()) return;
            var buf: [Chain.max]u32 = undefined;
            if (std.mem.findScalar(u32, Chain.list(s, kit.id, pad, &buf), id) == null) return;
            ui.visit(s, .rack);
            ui.drum_rack.kit = 0;
            ui.focus = .{ .device = id };
            Ui.rack.reveal(ui, s, id);
        },
    }
}

fn candidate(e: *const Editor, s: *const Session, by: i8) u32 {
    var first: u32 = 0;
    var prev: u32 = 0;
    var seen = false;
    for (s.patch.modules.items) |m| {
        if (!Chain.available(s, e.id, m.id)) continue;
        if (first == 0) first = m.id;
        if (seen and by > 0) return m.id;
        if (m.id == e.loose) {
            if (by == 0) return m.id;
            if (by < 0 and prev != 0) return prev;
            seen = true;
        }
        prev = m.id;
    }
    return if (by < 0) prev else first;
}

fn click(ui: *Ui, x: i32, y: i32, w: i32, label: []const u8, color: u32, a: Action) void {
    ui.small(x, y, w, 22, label, color, false, .{ .drum_rack = .{ .chain = a } });
}
fn chain(e: *Editor, ui: *Ui, s: *const Session, kit: *const Module, x: i32, y: i32) void {
    const g = &ui.screen;
    var buf: [80]u8 = undefined;
    var nodes: [Chain.max]u32 = undefined;
    const items = Chain.list(s, kit.id, kit.chosen, &nodes);
    const tint = style.teal;
    g.rect(x, y, 416, 129, style.deep);
    g.frame(x, y, 416, 129, style.edge);
    g.text(.small, x + 8, y + 8, tint, style.print(&buf, "PAD {d}   /   RACK CHAIN   /   {d}", .{ @as(usize, kit.chosen) + 1, items.len }));
    g.text(.small, x + 8, y + 26, style.dim, if (ui.rack_window.detached) "Attach a processor or drop one on this pad in DRUMS." else "Drop an audio module, plug-in or saved chain here.");
    ui.hit(x, y, 416, 129, .{ .pad = .{ .id = kit.id, .index = kit.chosen } });
    e.page = @min(e.page, items.len -| 1);
    if (items.len != 0) {
        const m = s.patch.find(items[e.page]) orelse return;
        click(ui, x + 7, y + 45, 23, "<", tint, .{ .page = -1 });
        click(ui, x + 32, y + 45, 23, ">", tint, .{ .page = 1 });
        click(ui, x + 58, y + 45, 272, style.print(&buf, "{d}/{d}   {s}", .{ e.page + 1, items.len, style.fit(m.title(), 28) }), tint, .{ .view = m.id });
        click(ui, x + 334, y + 45, 75, "DETACH", style.dim, .{ .detach = m.id });
    } else {
        g.text(.small, x + 8, y + 51, style.off, "VOICE  >  PAD FX  >  MIXER  >  OUTPUT");
    }
    g.text(.small, x + 8, y + 78, style.dim, "AVAILABLE IN RACK");
    if (s.patch.find(e.candidate(s, 0))) |other| {
        e.loose = other.id;
        click(ui, x + 7, y + 96, 23, "<", style.dim, .{ .loose = -1 });
        click(ui, x + 32, y + 96, 23, ">", style.dim, .{ .loose = 1 });
        g.text(.small, x + 65, y + 102, style.bright, style.fit(other.title(), 33));
        click(ui, x + 334, y + 96, 75, "ATTACH", tint, .{ .add = other.id });
    } else g.text(.small, x + 8, y + 102, style.off, "No unpatched processors on this track.");
}
