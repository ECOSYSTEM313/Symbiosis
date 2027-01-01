//! The upper row plays the hardware. The lower row edits the selected knob.
const std = @import("std");
const Ui = @import("../ui.zig");
const Midi = @import("../midi.zig");
const Session = @import("../session.zig");
const Module = @import("../../rack/module.zig");
const Label = @import("../../rack/label.zig");
const panel = @import("panel.zig");
const style = @import("style.zig");
const Courier = Module.Courier;
const Pigeons = Session.Pigeons;

pub const width = 732;
const Field = enum { name, number, pattern };
pub const Edit = struct { id: u32, index: u8, field: Field, replace: bool = true };
const Action = enum { output, channel, mode, name, number, pattern, arm, changes, resend };
pub const Press = struct { id: u32, what: Action, by: i32 = 1 };

fn port(s: *const Session, cfg: *const Courier.Config) ?u8 {
    const name = &cfg.name;
    const i = Pigeons.portOf(s, name) orelse return null;
    // A saved name must select one unambiguous destination.
    for (s.goals[i + 1 ..]) |*other| if (std.mem.eql(u8, name.text(), other.text())) return null;
    if (cfg.slots[0].mode == .bend) {
        const Model = @import("../analog_synth.zig").Model;
        for (std.enums.values(Model)) |model| if (model.ambiguous(s, i)) return null;
    }
    return i;
}
fn route(s: *const Session, midi: *const Midi, c: *Courier) void {
    const to = port(s, &c.config);
    if (to) |i| {
        const target = &midi.slots.getPtrConst(.out).items[i];
        c.routeOutput(i, midi.endpoint(i), target.unique);
    } else c.route(null, 0);
}
pub fn tend(s: *const Session, midi: *const Midi) bool {
    var changed = false;
    for (s.patch.modules.items) |m| if (m.kind == .courier) {
        const c = m.state.courier;
        const was = c.armed();
        route(s, midi, c);
        if (c.armed() != was) changed = true;
    };
    return changed;
}
fn apply(ui: *Ui, c: *Courier, config: Courier.Config) void {
    const was = c.armed();
    c.configure(config) catch |err| return ui.say(err);
    if (was and !c.armed()) ui.status = "Assignment changed. Check the message and arm MIDI Control again.";
}
pub fn press(ui: *Ui, s: *Session, p: Press) void {
    const m = s.patch.find(p.id) orelse return;
    if (m.kind != .courier) return;
    const c = m.state.courier;
    var cfg = c.config;
    const slot = &cfg.slots[m.chosen];
    switch (p.what) {
        .output => cfg.name = Pigeons.nextName(s, &cfg.name, p.by),
        .channel => cfg.channel = @intCast(@mod(@as(i32, cfg.channel) + p.by, 16)),
        .mode => {
            // Keep Off between SysEx and CC in the picker, independently of
            // the enum order used by previously saved MIDI Control devices.
            const modes = [_]Courier.Mode{ .off, .cc, .pair, .nrpn, .xd_cc, .xd_user, .pro800_cc, .pro800_switch, .dm_nrpn, .bend, .sysex };
            const at: i32 = @intCast(std.mem.findScalar(Courier.Mode, &modes, slot.mode).?);
            slot.mode = modes[@intCast(@mod(at + p.by, @as(i32, modes.len)))];
            switch (slot.mode) {
                .cc => slot.number = @min(slot.number, 119),
                .pair => slot.number = @min(slot.number, 31),
                .pro800_cc => if (Courier.pro800Fine(slot.number) == null) {
                    slot.number = 15;
                },
                .pro800_switch => if (!Courier.pro800Switch(slot.number)) {
                    slot.number = 48;
                },
                .xd_cc => if (!Courier.xdCCNumber(slot.number)) {
                    slot.number = 43;
                },
                .bend => slot.number = 0,
                .dm_nrpn => if (!Courier.dmNumber(slot.number)) {
                    slot.number = 39;
                },
                .xd_user => slot.number = std.math.clamp(slot.number, 1, 6),
                .sysex => if (slot.pattern.len == 0) {
                    slot.pattern = .from("F0 7D 01 {v} F7");
                },
                else => {},
            }
        },
        .arm, .changes, .resend => {
            if (p.what != .resend and c.armed()) {
                c.arm(false);
                ui.status = "Page disarmed.";
                return;
            }
            if (ui.midi) |midi| route(s, midi, c) else c.route(null, 0);
            if (port(s, &cfg) == null) {
                ui.status = "Choose a connected MIDI output with a unique name.";
                return;
            }
            for (&cfg.slots) |*a| {
                if (a.mode != .off) break;
            } else {
                ui.status = "Select a knob and choose a message before arming MIDI Control.";
                return;
            }
            switch (p.what) {
                .changes => c.armChanges(m),
                .arm => c.arm(true),
                .resend => c.resend(),
                else => unreachable,
            }
            ui.status = if (!c.armed()) "Arm MIDI Control to send the current values." else if (c.changesOnly()) "ON MOVE armed. Only controls that change, including automation, will send." else "Sending all assigned values on this page, then changes.";
            return;
        },
        .name, .number, .pattern => {
            const field: Field = switch (p.what) {
                .name => .name,
                .number => .number,
                .pattern => .pattern,
                else => unreachable,
            };
            ui.typing = .{ .courier = .{ .id = m.id, .index = m.chosen, .field = field } };
            var buf: [16]u8 = undefined;
            ui.text = switch (field) {
                .name => slot.name,
                .number => .from(style.print(&buf, "{d}", .{slot.number})),
                .pattern => slot.pattern,
            };
            ui.status = "Type to replace. Return keeps the change. Escape cancels.";
            return;
        },
    }
    const center = p.what == .mode and slot.mode == .bend and c.config.slots[m.chosen].mode != .bend;
    apply(ui, c, cfg);
    if (center and c.config.slots[m.chosen].mode == .bend) m.set(m.chosen, 8192);
}
/// While a text field has focus, a paste must never insert another device.
pub fn edits(ui: *Ui, s: *Session, what: Ui.Command) bool {
    const e = &ui.typing.courier;
    switch (what) {
        .all => e.replace = true,
        .copy, .cut, .delete => {
            if (what != .delete) if (ui.board) |b| b.put(ui.text.text());
            if (what != .copy) {
                ui.text = .{};
                e.replace = false;
            }
        },
        .paste => if (ui.board) |b| {
            const text = b.get(s.engine.alloc) orelse return true;
            defer s.engine.alloc.free(text);
            for (text) |*ch| if (std.ascii.isWhitespace(ch.*)) {
                ch.* = ' ';
            };
            const words = std.mem.trim(u8, text, " ");
            // Never silently shorten a template or join bytes across a line break.
            const label = Label.from(words);
            if (words.len == 0 or !std.mem.eql(u8, words, label.text())) {
                ui.status = "Paste up to 96 bytes of plain text. The field is unchanged.";
                return true;
            }
            ui.text = label;
            e.replace = false;
        },
        .undo, .redo, .duplicate => {},
        else => return false,
    }
    return true;
}
pub fn finish(ui: *Ui, s: *Session, e: Edit) void {
    const m = s.patch.find(e.id) orelse return;
    if (m.kind != .courier or e.replace) return;
    const c = m.state.courier;
    var cfg = c.config;
    const slot = &cfg.slots[e.index];
    switch (e.field) {
        .name => slot.name = ui.text,
        .number => {
            const number = std.fmt.parseInt(u14, ui.text.text(), 10) catch null;
            if (slot.mode == .pro800_cc and (number == null or Courier.pro800Fine(number.?) == null)) {
                ui.status = "Choose a PRO-800 coarse CC from 8 to 37 or 39 to 42.";
                return;
            }
            if (slot.mode == .pro800_switch and (number == null or !Courier.pro800Switch(number.?))) {
                ui.status = "Choose a PRO-800 switch CC from 48-56, 58, 61-63, 65, 72, 74-77 or 79.";
                return;
            }
            if (slot.mode == .dm_nrpn and (number == null or !Courier.dmNumber(number.?))) {
                ui.status = "Choose a continuous DeepMind NRPN with a 0-255 range, such as 39 for cutoff.";
                return;
            }
            if (slot.mode == .xd_cc and (number == null or !Courier.xdCCNumber(number.?))) {
                ui.status = "Choose minilogue xd CC 43, 44, 54 or 104.";
                return;
            }
            if (slot.mode == .xd_user and (number == null or number.? < 1 or number.? > 6)) {
                ui.status = "Choose a minilogue xd USER parameter from 1 to 6.";
                return;
            }
            slot.number = number orelse return ui.say(error.BadControlNumber);
        },
        .pattern => slot.pattern = ui.text,
    }
    apply(ui, c, cfg);
}
pub fn shown(m: *const Module, index: usize, value: i32, buf: *[16]u8) []const u8 {
    return switch (m.state.courier.config.slots[index].mode) {
        .cc => style.print(buf, "{d}", .{value >> 7}),
        .pro800_switch => if (value >= 8192) "ON" else "OFF",
        .bend => if (value == 8192) "CENTER" else style.print(buf, "{d}", .{value - 8192}),
        .dm_nrpn => style.print(buf, "{d}", .{Courier.dmRaw(@intCast(std.math.clamp(value, 0, Courier.full)))}),
        .xd_cc => style.print(buf, "{d}", .{value >> 4}),
        .xd_user => style.print(buf, "{d}%", .{Courier.xdPercent(@intCast(std.math.clamp(value, 0, Courier.full)))}),
        else => style.print(buf, "{d}", .{value}),
    };
}
fn pick(ui: *Ui, m: *const Module, what: Action, x: i32, y: i32, w: i32, title: []const u8, word: []const u8, ink: u32) void {
    panel.pick(ui, x, y, w, title, word, ink);
    const half = @divTrunc(w, 2);
    for ([_]i32{ -1, 1 }, [_]i32{ x, x + half }) |by, left| ui.hit(left, y, half, 45, .{ .courier = .{ .id = m.id, .what = what, .by = by } });
}
fn fieldBox(ui: *Ui, m: *const Module, what: Field, x: i32, y: i32, w: i32, title: []const u8, text: []const u8) void {
    const active = ui.typing == .courier and ui.typing.courier.id == m.id and ui.typing.courier.field == what;
    const g = &ui.screen;
    const mid = x + @divTrunc(w, 2);
    g.center(.small, mid, y + 7, if (active) style.teal else style.dim, title, 0);
    g.rect(x + 4, y + 17, w - 8, 22, style.deep);
    g.frame(x + 4, y + 17, w - 8, 22, if (active) style.teal else style.edge);
    var buf: [Label.room + 1]u8 = undefined;
    const size = style.small(w - 16);
    var word = if (active) style.print(&buf, "{s}_", .{ui.text.text()}) else text;
    if (active) while (style.fit(word, size).len < word.len) {
        word = word[style.fit(word, 1).len..];
    };
    g.center(.small, mid, y + 28, style.bright, style.fit(word, size), 0);
    ui.hit(x, y, w, 45, .{ .courier = .{ .id = m.id, .what = switch (what) {
        .name => .name,
        .number => .number,
        .pattern => .pattern,
    } } });
}
fn preview(ui: *Ui, x: i32, y: i32, w: i32, slot: Courier.Slot, channel: u4, v: u14) void {
    const g = &ui.screen;
    const mid = x + @divTrunc(w, 2);
    var raw: [96]u8 = undefined;
    const bytes = Courier.encode(slot, channel, v, &raw) catch return;
    var buf: [96 * 3]u8 = undefined;
    const hex = "0123456789ABCDEF";
    for (bytes, 0..) |b, i| buf[i * 3 ..][0..3].* = .{ hex[b >> 4], hex[b & 15], ' ' };
    g.center(.small, mid, y + 7, style.dim, "MESSAGE PREVIEW", 0);
    g.center(.small, mid, y + 28, style.teal, style.fit(buf[0 .. bytes.len * 3], style.small(w - 12)), 0);
}
pub fn draw(ui: *Ui, s: *const Session, m: *const Module, x: i32, y: i32, lines: i32) void {
    const g = &ui.screen;
    const c = m.state.courier;
    const cfg = &c.config;
    const slot = &cfg.slots[m.chosen];
    const ready = port(s, cfg) != null;
    var buf: [64]u8 = undefined;
    pick(ui, m, .output, x, y, 150, "MIDI OUTPUT", if (cfg.name.len == 0) "No device" else cfg.name.text(), if (ready) style.bright else if (cfg.name.len == 0) style.dim else style.red);
    pick(ui, m, .channel, x + 150, y, 78, "CHANNEL", style.print(&buf, "{d}", .{@as(u8, cfg.channel) + 1}), style.bright);
    for (0..Courier.count) |i| {
        const left = x + 234 + @as(i32, @intCast(i)) * panel.unit;
        if (m.chosen == i) g.rect(left + 2, y, panel.unit - 4, 49, style.raised);
        panel.setting(ui, s, m, i, left, y);
        if (cfg.slots[i].mode != .off or m.chosen == i) g.rect(left + 7, y + 49, panel.unit - 14, 2, if (m.chosen == i) style.teal else style.dim);
    }
    ui.small(x + 644, y + 1, 82, 21, if (c.changesOnly()) "ON MOVE" else if (c.armed()) "ARMED" else "ARM", if (c.changesOnly()) style.teal else style.red, c.armed(), .{ .courier = .{ .id = m.id, .what = .arm } });
    ui.small(x + 644, y + 26, 82, 21, "SEND ALL", if (c.armed()) style.teal else style.off, false, .{ .courier = .{ .id = m.id, .what = .resend } });
    const lower = y + panel.line + 3;
    fieldBox(ui, m, .name, x, lower, 150, style.print(&buf, "KNOB {d} NAME", .{m.chosen + 1}), if (slot.name.len > 0) slot.name.text() else "Rename");
    pick(ui, m, .mode, x + 150, lower, 112, "MESSAGE", switch (slot.mode) {
        .off => "Off",
        .cc => "CC 7-bit",
        .pair => "CC 14-bit",
        .pro800_cc => "PRO-800 14b",
        .pro800_switch => "PRO-800 SW",
        .nrpn => "NRPN",
        .bend => "BEND",
        .dm_nrpn => "DM NRPN",
        .xd_cc => "xd 10-bit",
        .xd_user => "xd USER",
        .sysex => "SysEx",
    }, style.teal);
    if (slot.mode == .off) {
        g.text(.small, x + 278, lower + 20, style.dim, "Choose a message to assign this knob.");
    } else {
        if (slot.mode == .bend) g.text(.small, x + 270, lower + 20, style.dim, "14-BIT") else fieldBox(ui, m, .number, x + 262, lower, 86, switch (slot.mode) {
            .cc => "CC 0–119",
            .pair => "CC 0–31",
            .pro800_cc => "COARSE CC",
            .pro800_switch => "SWITCH CC",
            .nrpn => "0–16383",
            .dm_nrpn => "DM NRPN",
            .xd_cc => "xd CC",
            .xd_user => "USER 1–6",
            else => "NUMBER",
        }, style.print(&buf, "{d}", .{slot.number}));
        const value: u14 = @intCast(m.nearest(m.chosen));
        if (slot.mode == .sysex) {
            fieldBox(ui, m, .pattern, x + 348, lower, width - 348, "SYSEX TEMPLATE", slot.pattern.text());
            if (lines > 2) preview(ui, x + 348, lower + panel.line, width - 348, slot.*, cfg.channel, value);
        } else preview(ui, x + 348, lower, width - 348, slot.*, cfg.channel, value);
    }
    if (lines > 2) {
        const tip = if (c.changesOnly()) "ON MOVE armed. SEND ALL transmits the page." else if (c.armed()) "Armed. Editing an assignment stops output." else if (!ready) "Choose a MIDI output to arm this device." else "ARM sends all assigned values, then changes.";
        g.text(.small, x + 6, lower + panel.line + 18, if (c.armed()) style.teal else style.dim, tip);
    }
}
