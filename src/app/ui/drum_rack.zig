//! Live view of a Drum Station's internal note distribution and stereo buses.
//! Every row edits the actual pad module. No copies or second audio graph.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Module = @import("../../rack/module.zig");
const Drum = @import("../../rack/drum.zig");
const Editor = @import("drum_modules.zig");
const panel = Ui.panel;
const style = @import("style.zig");
const View = @This();
const header = 42;
const step = 196;
pub const colors = [_]u32{ style.teal, 0xff7954, 0xffc84a, 0x6cbdff, 0xca8aff };
pub const Mode = enum { modules, steps, rows };
pub const Press = union(enum) {
    mode: Mode,
    faces: bool,
    xox,
    patch,
    chain: Editor.Action,
    inspect: Ui.Setting,
    bank: u3,
    select: u8,
    inserts: u8,
    route: struct { pad: u8, port: u3 },
    page: i8,
};
mode: Mode = .modules,
editor: Editor = .{},
kit: u32 = 0,
fx: ?u8 = null,
x: i32 = 0,
y: i32 = 0,

pub fn open(ui: *Ui, s: *Session, id: u32) void {
    if (ui.navigationBlocked()) return;
    const owner = s.stripOf(id) orelse return;
    const m = s.patch.find(id) orelse return;
    if (m.kind != .drums) return;
    if (s.open.strip != owner or ui.master) ui.select(s, owner);
    Ui.RackWindow.show(ui, s, id);
}

pub fn focus(ui: *Ui, s: *const Session, id: u32) void {
    const kit = s.patch.find(id) orelse return;
    if (kit.kind != .drums) return;
    ui.rack_mode = .panels;
    ui.drum_rack = .{ .kit = id };
    ui.canyon.preferred = id;
    ui.canyon.first_row = kit.chosen / Drum.bank * Drum.bank;
    ui.drum_rack.jump(s, kit.chosen);
    ui.focus = .{ .device = id };
    ui.box_count = 0;
    ui.status = "Kit Rack   •   Select a pad to play it. Choose a bus, then PATCH to wire its jack.";
}

fn jump(v: *View, s: *const Session, pad: usize) void {
    v.y = 0;
    for (s.patch.modules.items) |m| {
        if (m.parent == v.kit and m.pad < pad) v.y += step;
    }
}

fn active(v: *View, ui: *const Ui, s: *const Session) ?*Module {
    if (v.kit == 0) return null;
    if (ui.rack_mode == .panels) {
        if (s.patch.find(v.kit)) |m| if (m.kind == .drums) return m;
    }
    v.* = .{};
    return null;
}

pub fn press(v: *View, ui: *Ui, s: *Session, p: Press) void {
    if (p == .faces or p == .xox) {
        if (ui.navigationBlocked()) return;
        ui.canyon.xox = p == .xox;
        ui.canyon.rack_faces = p == .faces and p.faces;
        v.editor.top = 0;
        v.editor.left = 0;
        return;
    }
    if (p == .chain) return v.editor.press(ui, s, p.chain);
    if (p == .inspect) {
        const target = p.inspect;
        if (s.patch.find(target.id)) |k| if (k.kind == .drums and target.index < Drum.pads) {
            Ui.Canyon.select(ui, k, target.index);
            v.editor.top = v.editor.end_y;
            v.editor.left = v.editor.end_x;
        };
        return;
    }
    const kit = v.active(ui, s) orelse return;
    switch (p) {
        .chain, .inspect, .xox, .faces => unreachable,
        .mode => |mode| {
            if (ui.navigationBlocked()) return;
            v.mode = mode;
            ui.canyon.first_row = kit.chosen / Drum.bank * Drum.bank;
            if (mode == .steps) ui.canyon.first_row = Ui.Canyon.revealPad(kit.chosen, Ui.rack.viewport(ui).h - header + 73);
            if (mode == .rows) v.jump(s, kit.chosen);
            ui.status = "";
        },
        .patch => {
            if (ui.navigationBlocked()) return;
            v.* = .{};
            Ui.rack.reveal(ui, s, kit.id);
            ui.status = "Drag from Out, A, B, C or D on Drum Station to an effect or mixer input.";
        },
        .select => |pad| {
            if (pad >= Drum.pads) return;
            Ui.Canyon.select(ui, kit, pad);
            Drum.audition(kit, pad);
        },
        .inserts => |pad| {
            if (pad >= Drum.pads) return;
            Ui.Canyon.select(ui, kit, pad);
            v.fx = if (v.fx == pad) null else pad;
        },
        .route => |r| {
            if (r.port >= Drum.outputs.len or r.pad >= Drum.pads or s.patch.onPad(kit.id, r.pad) == null) return;
            Ui.Canyon.select(ui, kit, r.pad);
            Session.PadChain.route(s, kit.id, r.pad, r.port) catch |err| return ui.say(err);
            ui.status = if (r.port != 0 and destination(s, kit.id, r.port) == null) "Unpatched bus. Sound returns to Main until you connect the jack in PATCH." else "Pad routed after its inserts, level and pan.";
        },
        .bank => |b| {
            const first = @as(usize, b) * Drum.bank;
            if (v.mode != .rows) {
                Ui.Canyon.select(ui, kit, first + kit.chosen % Drum.bank);
                ui.canyon.first_row = if (v.mode == .steps) Ui.Canyon.revealPad(kit.chosen, Ui.rack.viewport(ui).h - header + 73) else @intCast(first);
                v.editor.top = 0;
                return;
            }
            for (first..first + Drum.bank) |i| if (s.patch.onPad(kit.id, @intCast(i)) != null) {
                Ui.Canyon.select(ui, kit, i);
                v.jump(s, i);
                return;
            };
            ui.status = "Empty bank. Load a sound in Drum Station to add a row.";
        },
        .page => |by| _ = v.scroll(ui, s, by * @as(i32, 360), 0),
    }
}

pub fn destination(s: *const Session, id: u32, port: usize) ?[]const u8 {
    for (s.patch.cables.items) |c| {
        if (c.muted or c.from != id or c.output != port) continue;
        if (s.patch.find(c.to)) |m| return m.title();
    }
    return null;
}

pub fn scroll(v: *View, ui: *Ui, s: *const Session, dx: i32, dy: i32) bool {
    _ = v.active(ui, s) orelse return false;
    const a = Ui.rack.viewport(ui);
    if (v.mode == .modules) {
        v.editor.top = std.math.clamp(v.editor.top + dy, 0, v.editor.end_y);
        v.editor.left = std.math.clamp(v.editor.left + dx, 0, v.editor.end_x);
        return true;
    }
    if (v.mode == .steps) {
        ui.canyon.first_row = std.math.clamp(ui.canyon.first_row + @divTrunc(dy, 10), 0, Drum.pads - 1);
        return true;
    }
    var high: i32 = header + 8;
    var wide: i32 = 0;
    for (s.patch.modules.items) |m| if (m.parent == v.kit) {
        high += step;
        wide = @max(wide, panel.width(m, 2) + 338);
    };
    v.x = std.math.clamp(v.x + dx, 0, @max(0, wide - a.w));
    v.y = std.math.clamp(v.y + dy, 0, @max(0, high - a.h));
    return true;
}

fn line(ui: *Ui, x: i32, y: i32, end: i32, color: u32) void {
    const g = &ui.screen;
    g.rect(x, y - 1, end - x, 3, color);
    for ([_]i32{ x, end }) |at| {
        g.rect(at - 5, y - 5, 11, 11, style.back);
        g.frame(at - 5, y - 5, 11, 11, color);
        g.rect(at - 2, y - 2, 5, 5, color);
    }
}

pub fn inlineRack(ui: *Ui, s: *const Session, kit: *const Module, a: style.Area) void {
    ui.drum_rack.editor.draw(ui, s, kit, a);
}

pub fn draw(v: *View, ui: *Ui, s: *const Session) bool {
    const kit = v.active(ui, s) orelse return false;
    const a = Ui.rack.viewport(ui);
    ui.box_count = 0;
    const g = &ui.screen;
    var children: [Drum.pads]?*Module = @splat(null);
    var banks: [Drum.banks]bool = @splat(false);
    var count: usize = 0;
    var width: i32 = 0;
    for (s.patch.modules.items) |m| if (m.parent == kit.id) {
        children[m.pad] = m;
        width = @max(width, panel.width(m, 2));
        banks[m.pad / Drum.bank] = true;
        count += 1;
    };
    var buf: [80]u8 = undefined;
    var title: [48]u8 = undefined;
    const top = a.y + header;
    var y = top + 3 - v.y;
    var body = a;
    body.y += header;
    body.h = @max(0, body.h - header);
    ui.window = body;
    // The open clip belongs to the main window's selected track. Never
    // show the pinned kit's rows over another instrument's notes.
    if (v.mode == .steps and s.stripOf(kit.id) != s.open.strip) {
        g.text(.body, a.x + 20, top + 22, style.dim, "Select this Drum Station track in the project to edit its clip.");
    } else if (v.mode == .modules) {
        v.editor.draw(ui, s, kit, body);
        ui.within(a);
    } else if (v.mode == .steps) {
        Ui.Canyon.rackSteps(ui, s, kit, body);
        ui.within(a);
    } else for (children, 0..) |child, i| {
        const m = child orelse continue;
        defer y += step;
        if (y + step <= top or y >= a.y + a.h) continue;
        const pad: u8 = @intCast(i);
        const selected = kit.chosen == i;
        const x = a.x + 10 - v.x;
        const w = @max(panel.width(m, 2), @min(width, a.w - 338));
        const right = x + w + 112;
        const bus: u3 = @intCast(kit.nearest(Drum.bus(i)));
        const color = colors[bus];
        const back: u32 = if (selected) style.raised else style.panel;
        g.rect(x, y, w + 314, step - 6, back);
        g.frame(x, y, w + 314, step - 6, if (selected) style.drums else style.edge);
        g.rect(x + 2, y + 2, 4, step - 10, color);
        ui.small(x + 12, y + 8, 76, 23, style.print(&buf, "PAD {d:0>2}", .{i + 1}), style.drums, selected, .{ .drum_rack = .{ .select = pad } });
        g.text(.small, x + 18, y + 41, style.dim, style.print(&buf, "KEY {d}", .{Drum.keyOf(i)}));
        line(ui, x + 26, y + 67, x + 96, style.drums);
        panel.padSwitch(ui, kit, Drum.control(Drum.mute, i), x + 12, y + 85, 35, 22, "M");
        panel.padSwitch(ui, kit, Drum.control(Drum.solo, i), x + 51, y + 85, 35, 22, "S");
        const sound_name = Drum.padTitle(m, &title);
        g.text(.body, x + 104, y + 12, style.bright, style.fit(sound_name, 20));
        const detail = if (std.mem.eql(u8, sound_name, m.title())) m.about.what else m.title();
        g.text(.small, x + 283, y + 13, style.dim, style.fit(detail, 18));
        ui.hit(x + 98, y + 3, w, 28, .{ .pad = .{ .id = kit.id, .index = i } });
        panel.draw(ui, s, m, x + 98, y + 32, 2);
        line(ui, right - 12, y + 18, right + 9, color);
        const label = if (destination(s, kit.id, bus)) |dest|
            style.print(&buf, "{s} > {s}", .{ Drum.outputs[bus], style.fit(dest, 15) })
        else if (bus == 0) "MAIN UNPATCHED" else "UNPATCHED > MAIN";
        g.text(.small, right + 20, y + 11, color, label);
        for (Drum.outputs, 0..) |name, port| {
            const xx = right + @as(i32, @intCast(port)) * 38;
            ui.small(xx, y + 33, 36, 23, name, colors[port], bus == port, .{ .drum_rack = .{ .route = .{ .pad = pad, .port = @intCast(port) } } });
        }
        ui.small(x + 12, y + 117, 74, 22, if (selected and v.fx == pad) "MIXER" else "INSERTS", color, selected and v.fx == pad, .{ .drum_rack = .{ .inserts = pad } });
        if (selected and v.fx == pad) {
            panel.padEffects(ui, kit, right, y + 62);
            continue;
        }
        panel.setting(ui, s, kit, Drum.control(Drum.level, i), right, y + 64);
        panel.setting(ui, s, kit, Drum.control(Drum.side, i), right + 50, y + 64);
        panel.setting(ui, s, kit, Drum.control(Drum.choke, i), right + 100, y + 64);
        panel.setting(ui, s, kit, Drum.control(Drum.attack, i), right, y + 123);
        panel.setting(ui, s, kit, Drum.control(Drum.sustain, i), right + 50, y + 123);
        const peak: f32 = std.math.clamp(@as(f32, @bitCast(m.level.load(.monotonic))), 0, 1);
        g.rect(right + 110, y + 148, 72, 5, style.deep);
        g.rect(right + 110, y + 148, @intFromFloat(72 * peak), 5, color);
    }
    ui.window = a;
    if (count == 0 and v.mode == .rows) g.text(.body, a.x + 16, top + 28, style.dim, "This kit is empty. Add sounds on the Drum Station pads.");
    g.rect(a.x, a.y, a.w, header, style.deep);
    g.text(.body, a.x + 10, a.y + 14, style.drums, style.print(&buf, "KIT RACK / {d}", .{count}));
    ui.small(a.x + 145, a.y + 9, 62, 24, "PATCH", style.teal, false, .{ .drum_rack = .patch });
    const active_bank: usize = if (v.mode == .steps) @intCast(@divTrunc(ui.canyon.first_row, Drum.bank)) else kit.chosen / Drum.bank;
    for (banks, 0..) |on, i| {
        ui.small(a.x + 218 + @as(i32, @intCast(i)) * 30, a.y + 9, 27, 24, &.{'A' + @as(u8, @intCast(i))}, if (on) style.drums else style.off, active_bank == i, .{ .drum_rack = .{ .bank = @intCast(i) } });
    }
    if (v.mode == .rows or (v.mode == .modules and v.editor.end_x > 0)) {
        ui.small(a.x + 468, a.y + 9, 30, 24, "<", style.teal, false, .{ .drum_rack = .{ .page = -1 } });
        ui.small(a.x + 502, a.y + 9, 30, 24, ">", style.teal, false, .{ .drum_rack = .{ .page = 1 } });
    }
    for ([_][]const u8{ "MODULES", "STEPS", "ROWS" }, 0..) |label, k| {
        const mode: Mode = @fromBackingInt(@intCast(k));
        ui.small(a.x + 542 + @as(i32, @intCast(k)) * 68, a.y + 9, 65, 24, label, style.teal, v.mode == mode, .{ .drum_rack = .{ .mode = mode } });
    }
    return true;
}

test "Kit Rack edits a live pad, reaches the last bank and returns to the patch" {
    const t = try @import("tests.zig").Test.init();
    defer t.deinit();
    const ui = t.ui;
    const s = t.s;
    const kit = s.patch.find(Ui.notes.kitOf(s).?.id).?;
    try s.setPad(kit.id, 127, .relay_metal);
    const last = s.patch.onPad(kit.id, 127).?;
    ui.screen.resize(1750, 820);
    ui.rack_window.detached = true;
    open(ui, s, kit.id);
    try std.testing.expectEqual(kit.id, ui.drum_rack.kit);
    try t.click(.{ .drum_rack = .{ .mode = .steps } });
    const clip = &s.slot().?.clip;
    clip.sequencer = false;
    const count = clip.count;
    try t.click(.{ .canyon = .{ .key_style = .chrono } });
    try t.click(.{ .canyon = .{ .cell = .{ .pad = 0, .step = 0 } } });
    try std.testing.expectEqual(count + 1, clip.count);
    try t.click(.{ .drum_rack = .{ .mode = .rows } });
    try t.click(.{ .drum_rack = .{ .bank = 7 } });
    try std.testing.expectEqual(127, kit.chosen);
    try t.click(.{ .drum_rack = .{ .route = .{ .pad = 127, .port = 3 } } });
    try std.testing.expectEqual(3, kit.get(Drum.bus(127)));
    try t.click(.{ .drum_rack = .{ .inserts = 127 } });
    try t.click(.{ .choice = .{ .setting = .{ .id = kit.id, .index = Drum.insert(127, 0) }, .by = 1 } });
    try std.testing.expectEqual(1, kit.get(Drum.insert(127, 0)));
    try std.testing.expect(last == s.patch.onPad(kit.id, 127).?);
    ui.view_locked = true;
    ui.drum_rack.press(ui, s, .patch);
    try std.testing.expectEqual(kit.id, ui.drum_rack.kit);
    ui.view_locked = false;
    try t.click(.{ .drum_rack = .patch });
    try std.testing.expectEqual(0, ui.drum_rack.kit);
}
