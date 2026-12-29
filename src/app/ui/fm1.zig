//! The two four-knob pages double as ordinary rack knobs. Existing MIDI
//! Learn, CV jacks, automation lanes and macros own the actual assignments.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Module = @import("../../rack/module.zig");
const panel = @import("panel.zig");
const style = @import("style.zig");
pub const width = 460;
pub const Action = struct {
    id: u32,
    what: enum { previous, next, read, patch, clip, source, bank, emulator, merge, panel, hardware },
    code: u8 = 0,
};

pub fn press(ui: *Ui, s: *Session, p: Action) void {
    if (ui.view_locked) return;
    const m = s.patch.find(p.id) orelse return;
    if (m.state != .pocket) return;
    switch (p.what) {
        .previous => ui.fm1_slot -%= 1,
        .next => ui.fm1_slot +%= 1,
        .emulator => ui.say(emulator(ui, s)),
        .bank => {
            var empty: ?usize = null;
            for (&s.surface.banks, 0..) |*bank, i| {
                var own = true;
                var available = bank.name.len == 0;
                for (&bank.slots, 0..) |*slot, k| {
                    own = own and slot.index == k and slot.resolve(s) == m;
                    available = available and slot.id == 0 and slot.name.len == 0 and slot.kind == .knob;
                }
                if (own) return select(ui, i);
                if (available and empty == null) empty = i;
            }
            const i = empty orelse {
                ui.status = "All four Controls banks are in use. Free a bank or bind individual controls in My Banks.";
                return;
            };
            var result = s.surface.banks[i];
            result.name = .from(m.title());
            for (&result.slots, 0..) |*slot, k| {
                if (!slot.bind(s, m.id, k)) return;
                slot.name = .from(m.about.params[k].name);
            }
            s.surface.banks[i] = result;
            select(ui, i);
        },
        else => ui.wants = .{ .fm1 = p },
    }
}
fn select(ui: *Ui, i: usize) void {
    ui.controls_page.selected = .{ .bank = @intCast(i), .slot = 0 };
    ui.status = switch (i) {
        0 => "Controls bank A selected. Map eight knobs with MIDI Learn → CONTROLS → BANK 1.",
        1 => "Controls bank B selected. Map eight knobs with MIDI Learn → CONTROLS → BANK 2.",
        2 => "Controls bank C selected. Map eight knobs with MIDI Learn → CONTROLS → BANK 3.",
        else => "Controls bank D selected. Map eight knobs with MIDI Learn → CONTROLS → BANK 4.",
    };
}
pub fn draw(ui: *Ui, s: *const Session, m: *const Module, x: i32, y: i32, lines: i32) void {
    const g = &ui.screen;
    const id = m.id;
    const bass = m.kind == .fm1_pocket;
    var buf: [24]u8 = undefined;
    for (0..2) |page| {
        const top = y + @as(i32, @intCast(page)) * panel.line;
        const c: u32 = if (page == 0) style.teal else style.cv;
        g.rect(x + 2, top + 4, 2, 45, c);
        g.text(.small, x + 9, top + 20, c, if (page == 0) "A" else "B");
        for (0..4) |i| panel.setting(ui, s, m, page * 4 + i, x + 23 + @as(i32, @intCast(i)) * 56, top);
    }
    const r = x + 253;
    g.rect(r - 5, y + 1, 210, 105, style.back);
    ui.small(r, y + 4, 74, 20, "PANEL", style.teal, false, .{ .fm1 = .{ .id = id, .what = .panel } });
    ui.small(r + 78, y + 4, 24, 20, "<", style.dim, false, .{ .fm1 = .{ .id = id, .what = .previous } });
    g.center(.small, r + 140, y + 14, style.bright, style.print(&buf, "SLOT {d}", .{@as(u8, ui.fm1_slot) + 1}), 0);
    ui.small(r + 176, y + 4, 24, 20, ">", style.dim, false, .{ .fm1 = .{ .id = id, .what = .next } });
    ui.small(r, y + 28, 97, 22, "OPEN", style.audio, false, .{ .fm1 = .{ .id = id, .what = .read } });
    ui.small(r + 101, y + 28, 99, 22, if (bass) "SAVE TONE" else "SAVE NOTES", style.audio, false, .{ .fm1 = .{ .id = id, .what = if (bass) .patch else .clip } });
    ui.small(r, y + 54, 97, 22, if (bass) "SAVE CLIP" else "CONTROLS", style.teal, false, .{ .fm1 = .{ .id = id, .what = if (bass) .clip else .bank } });
    ui.small(r + 101, y + 54, 99, 22, "MERGE COPY", style.teal, false, .{ .fm1 = .{ .id = id, .what = .merge } });
    if (bass) ui.small(r, y + 80, 97, 22, "CONTROLS", style.bright, false, .{ .fm1 = .{ .id = id, .what = .bank } });
    ui.small(if (bass) r + 101 else r, y + 80, if (bass) 99 else 200, 22, if (bass) "SOURCE" else "EXPORT SOURCE", style.cv, false, .{ .fm1 = .{ .id = id, .what = .source } });
    if (lines < 3) return;
    g.rect(x + 2, y + 112, width - 4, 44, style.deep);
    ui.small(x + 356, y + 119, 95, 30, "+ FM1-EMU", style.audio, false, .{ .fm1 = .{ .id = id, .what = .emulator } });
    for (0..8) |i| {
        const left = x + 10 + @as(i32, @intCast(i)) * 43;
        const color: u32 = if (i < 4) style.teal else style.cv;
        const value = m.get(i);
        g.text(.small, left, y + 119, style.dim, style.print(&buf, "CC{d}", .{20 + i}));
        g.rect(left, y + 131, 36, 2, style.edge);
        g.rect(left, y + 131, @divTrunc(value * 36, 127), 2, color);
        g.text(.small, left, y + 138, color, style.print(&buf, "{d}", .{value}));
    }
}

test "FM-1 device panel assigns a free Controls bank and sends the selected slot to file dialogs" {
    const Test = @import("tests.zig").Test;
    const t = try Test.init();
    defer t.deinit();
    const ui = t.ui;
    const s = t.s;
    const m = try s.load(0, .{ .kind = .fm1_pocket }, null);
    ui.screen.resize(1280, 800);
    ui.low = true;
    ui.show(s, m.id);
    const expect = std.testing.expect;
    try t.click(.{ .fm1 = .{ .id = m.id, .what = .previous } });
    try std.testing.expectEqual(7, ui.fm1_slot);
    try t.click(.{ .fm1 = .{ .id = m.id, .what = .next } });
    try std.testing.expectEqual(0, ui.fm1_slot);
    s.surface.banks[0].name = .from("Reserved");
    try t.click(.{ .fm1 = .{ .id = m.id, .what = .bank } });
    for (&s.surface.banks[1].slots) |*slot| try expect(slot.resolve(s) == m);
    try t.click(.{ .fm1 = .{ .id = m.id, .what = .bank } });
    try expect(s.surface.banks[2].slots[0].id == 0);
    inline for (.{ .read, .patch, .clip, .source, .merge, .panel }) |which| {
        try t.click(.{ .fm1 = .{ .id = m.id, .what = which } });
        try expect(ui.wants.?.fm1.what == which);
        ui.wants = null;
    }
}
// An emulator is a normal approved host instrument on a separate track.
// Match published class IDs, never a filename, a project-supplied path or
// a similarly named instrument. Prefer CLAP, then VST3, then Audio Unit.
const Plugin = Module.Plugin;
const emulators = [_]Plugin.Id{
    .{ .clap = .from("io.github.joakimeriksson.fm1-emu") },
    .{ .vst3 = .{ 0x96, 0x62, 0x88, 0x95, 0x31, 0x67, 0x54, 0xdb, 0xa4, 0x49, 0x8c, 0xc1, 0xd2, 0x9d, 0xcc, 0x0f } },
    .{ .unit = .{ .type = 0x61756d75, .subtype = 0x466d3173, .maker = 0x466d3165 } },
};
fn findEmulator(all: []const *const Plugin.Entry) ?*const Plugin.Entry {
    for (&emulators) |*class| for (all) |e| {
        if (e.sort == .instrument and class.same(&e.id)) return e;
    };
    return null;
}
fn emulator(ui: *Ui, s: *Session) !void {
    if (s.recording() or s.mix.preview) {
        ui.status = "Finish recording or mix preview before adding the FM-1 emulator.";
        return;
    }
    const plugins = &ui.browser.plugins;
    try plugins.find(s.engine.alloc);
    const e = findEmulator(plugins.all.items) orelse {
        ui.status = if (plugins.progress() != null) "Scanning plug-ins. Press FM1-EMU again when the scan finishes." else "Install fm1-emu for complete firmware and rescan in Settings → Plug-ins. Source instruments work independently.";
        return;
    };
    const old = s.open;
    const i = try s.addTrack(.midi);
    errdefer {
        s.removeStrip(i) catch {};
        s.show(old);
    }
    const inst = try s.load(i, .{ .plugin = e }, null);
    s.strips.items[i].name = .from("FM-1 OS");
    ui.select(s, i);
    ui.show(s, inst.id);
    ui.asked = inst.id;
    ui.status = "New FM-1 OS track. Choose Load firmware / save in the emulator editor.";
}

test "FM-1 emulator lookup requires the right class and an instrument" {
    const expect = std.testing.expect;
    var entry = Plugin.Entry{ .id = emulators[0], .name = .from("FM-1"), .sort = .effect };
    try expect(findEmulator(&.{&entry}) == null);
    entry.sort = .instrument;
    entry.id = .{ .clap = .from("other.fm-1") };
    try expect(findEmulator(&.{&entry}) == null);
    for (emulators) |id| {
        entry.id = id;
        try expect(findEmulator(&.{&entry}) == &entry);
    }
}
