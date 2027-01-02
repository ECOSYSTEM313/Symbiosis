//! Device pages use the same setting addresses as automation and the patch bay.
const Ui = @import("../ui.zig");
const Module = @import("../../rack/module.zig");
const Session = @import("../session.zig");
const panel = @import("panel.zig");
pub const width = 756;

// Put the optional filter switch ahead of its knobs. The model-specific
// LFO moves next to the FM or resonator controls. Parameter IDs never move.
fn parameterAt(kind: Module.Kind, slot: usize) usize {
    if (kind != .keys and kind != .mallet) return slot;
    return switch (slot) {
        24 => 48,
        25...35 => slot - 1,
        48 => 35,
        else => slot,
    };
}
pub fn pageOf(kind: Module.Kind, index: usize) usize {
    if (kind == .keys or kind == .mallet) {
        if (index == 48) return 2;
        if (index == 35) return 4;
    }
    return index / 12;
}

pub fn draw(ui: *Ui, s: *const Session, m: *const Module, x: i32, y: i32) void {
    const g = &ui.screen;
    const paint = Ui.PolyVintage.paint(m.kind);
    const accent = paint.accent;
    const back = paint.metal;
    const page = m.state.poly_keys.page;
    const struck = m.kind == .keys or m.kind == .mallet;
    g.rect(x, y, width, 106, back);
    g.rect(x + 3, y + 3, 145, 21, accent);
    if (struck) Ui.PolyVintage.emblem(g, m.kind, x + 9, y + 7, 1, back, accent);
    g.text(.small, x + @as(i32, if (struck) 45 else 8), y + 8, 0x15202a, m.about.name);
    g.text(.small, x + 101, y + 8, 0x15202a, "EXPAND");
    ui.hit(x + 3, y + 3, 145, 21, .{ .poly_edit = .{ .id = m.id, .op = .open } });
    const tabs = [_][]const u8{
        "VOICE",
        switch (m.kind) {
            .keys => "ACTION",
            .mallet => "STRIKE",
            .helix_f8 => "FM A-C",
            else => "OSC",
        },
        "FILTER",
        "AMP / FX",
        switch (m.kind) {
            .keys => "FM + VA",
            .mallet => "BODIES",
            .helix_f8 => "D-H LINK",
            .artemis => "PAIRS",
            .octavia => "CIRCUIT",
            else => "ORCH",
        },
    };
    for (tabs[0 .. m.about.params.len / 12], 0..) |name, j| {
        const left = x + 4 + @as(i32, @intCast(j % 2)) * 72;
        const top = y + 28 + @as(i32, @intCast(j / 2)) * 26;
        g.rect(left, top, 69, 23, if (page == j) accent else 0x10141e);
        g.center(.small, left + 34, top + 12, if (page == j) 0x10141e else accent, name, 0);
        ui.hit(left, top, 69, 23, .{ .poly_page = .{ .id = m.id, .page = j } });
    }
    const engine = m.about.params[2].labels.?[@intCast(m.nearest(2))];
    const mode = m.about.params[1].labels.?[@intCast(m.nearest(1))];
    if (m.about.params.len == 48) g.center(.small, x + 39, y + 91, accent, engine, 0);
    if (struck) g.rect(x + 76, y + 80, 69, 23, 0x0d1417);
    g.center(.small, x + 110, y + 91, accent, if (struck) engine else mode, 0);
    for (0..12) |j| {
        const index = parameterAt(m.kind, page * 12 + j);
        const left = x + 153 + @as(i32, @intCast(j % 6)) * 100;
        const top = y + 3 + @as(i32, @intCast(j / 6)) * 51;
        g.rect(left, top, 98, 49, if (struck) paint.face else @import("../screen.zig").mix(paint.face, back, 35, 100));
        if (m.about.params[index].labels != null) {
            panel.setting(ui, s, m, index, left, top);
        } else {
            panel.setting(ui, s, m, index, left + 2, top);
            var buf: [16]u8 = undefined;
            const ratio = if (m.kind == .helix_f8) Ui.PolyVintage.ratioLabel(index, m.nearest(index), &buf) else null;
            g.center(.small, left + 73, top + 21, accent, ratio orelse panel.shown(&m.about.params[index], m.nearest(index), &buf), 0);
            g.rect(left + 55, top + 34, 36, 2, back);
            g.rect(left + 55, top + 34, @intFromFloat(36 * m.shareAt(index, m.heard(index))), 2, accent);
        }
    }
}

test "compact poly filter switch and instrument modulation retain automation addresses" {
    const expectEqual = @import("std").testing.expectEqual;
    for ([_]Module.Kind{ .keys, .mallet, .helix_f8, .artemis, .octavia, .traveler }) |kind| {
        const struck = kind == .keys or kind == .mallet;
        try expectEqual(if (struck) @as(usize, 48) else 24, parameterAt(kind, 24));
        try expectEqual(if (struck) @as(usize, 35) else 48, parameterAt(kind, 48));
        var seen: [60]bool = @splat(false);
        for (0..60) |slot| {
            const id = parameterAt(kind, slot);
            try expectEqual(false, seen[id]);
            try expectEqual(slot / 12, pageOf(kind, id));
            seen[id] = true;
        }
    }
}
