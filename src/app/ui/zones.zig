//! The panel of the zones: one line for each layer, with its keys as a picture and its
//! limits as numbers that one can drag.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Module = @import("../../rack/module.zig");
const Reins = @import("reins.zig");
const style = @import("style.zig");
const panel = @import("panel.zig");
const Split = Module.Zones;
const Part = Split.Part;
const Zones = @This();

/// The zone that the next instrument from the browser goes to.
waits: ?Which = null,

pub const Which = struct { id: u32, zone: u8 };
/// A `row` is only there to drop something on.
pub const Press = union(enum) { add: Which, cut: Which, row: Which };

const top = 15;
const letter = 20;
const name_w = 104;
const keys_w = 128;
const cell = 38;
const shown = [_]Part{ .low, .high, .from, .to, .shift };
const keys_x = letter + name_w + 26;
const cells_x = keys_x + keys_w + 6;
const mode_x = cells_x + @as(i32, shown.len) * cell + 6;
pub const width = mode_x + 2 * panel.unit;

/// The track that these zones split.
pub fn stripOf(s: *const Session, id: u32) ?usize {
    return for (0..s.strips.items.len) |i| {
        if (s.zonesOf(i)) |m| if (m.id == id) break i;
    } else null;
}
pub fn press(ui: *Ui, s: *Session, what: Press) void {
    switch (what) {
        .row => |w| ui.focus = .{ .device = w.id },
        .cut => |w| if (stripOf(s, w.id)) |i| ui.say(s.unlayer(i, w.zone)),
        .add => |w| {
            if (std.meta.eql(ui.zones.waits, w)) {
                ui.zones.waits = null;
                return;
            }
            if (stripOf(s, w.id) == null) {
                ui.status = "These zones stand by themselves. Drag cables from their jacks in the rack.";
                return;
            }
            ui.zones.waits = w;
            ui.side = true;
            ui.status = "Now double-click an instrument in the browser, or drop one on this line.";
        },
    }
}
/// The zone below the mouse, for something that is dragged there.
pub fn under(ui: *const Ui, x: i32, y: i32) ?struct { of: Which, at: style.Area } {
    var i = ui.count;
    while (i > 0) {
        i -= 1;
        const h = &ui.hits[i];
        if (h.action == .zone and h.action.zone == .row and h.at.has(x, y)) return .{ .of = h.action.zone.row, .at = h.at };
    }
    return null;
}

pub fn draw(ui: *Ui, s: *const Session, m: *const Module, x: i32, y: i32, lines: i32) void {
    const g = &ui.screen;
    const z = m.state.zones;
    const tall = @divTrunc(lines * panel.line - top - 2, Split.count);
    var buf: [16]u8 = undefined;
    g.text(.small, x + keys_x, y, style.dim, "KEYS");
    for (shown, 0..) |part, i| g.center(.small, x + cells_x + @as(i32, @intCast(i)) * cell + cell / 2, y + 6, style.dim, switch (part) {
        .low => "LOW",
        .high => "HIGH",
        .from => "SOFT",
        .to => "LOUD",
        .shift => "SHIFT",
        .on => unreachable,
    }, 0);
    for (0..Split.count) |k| {
        const w = Which{ .id = m.id, .zone = @intCast(k) };
        const at = y + top + @as(i32, @intCast(k)) * tall;
        const h = tall - 3;
        const mid = at + @divTrunc(h, 2);
        const on = m.nearest(Split.at(k, .on)) != 0;
        const plays = s.heardBy(m.id, w.zone);
        const waits = std.meta.eql(ui.zones.waits, w);
        const ink: u32 = if (on and plays != null) style.lanes[k % style.lanes.len] else style.dim;
        ui.hit(x, at, width, h, .{ .zone = .{ .row = w } });
        // Its letter switches it off.
        const switches = Ui.Setting{ .id = m.id, .index = Split.at(k, .on) };
        g.rect(x + 2, at, letter - 4, h, if (on) style.raised else style.back);
        if (Reins.mark(ui, s, m, switches.index)) |has| g.frame(x + 2, at, letter - 4, h, if (has) style.teal else style.edge);
        g.center(.body, x + letter / 2, mid, ink, &.{'A' + @as(u8, @intCast(k))}, 0);
        panel.dot(ui, s, m, switches.index, x + letter - 5, at + 4);
        ui.hit(x, at, letter, h, .{ .choice = .{ .setting = switches, .by = 1 } });
        const to = x + letter + 2;
        g.rect(to, at, name_w - 2, h, style.deep);
        g.frame(to, at, name_w - 2, h, if (waits) style.teal else style.edge);
        if (plays) |p| {
            g.center(.small, to + name_w / 2 - 1, mid, if (on) style.bright else style.dim, style.fit(p.title(), style.small(name_w - 10)), 0);
            g.center(.body, to + name_w + 9, mid, style.dim, "×", 0);
            ui.hit(to + name_w, at, 20, h, .{ .zone = .{ .cut = w } });
        } else {
            g.center(.small, to + name_w / 2 - 1, mid, style.teal, if (waits) "PICK ONE" else "+ LAYER", 0);
            ui.hit(to, at, name_w, h, .{ .zone = .{ .add = w } });
        }
        // One point for each key, with a line at every C.
        const px = x + keys_x;
        const a = m.nearest(Split.at(k, .low));
        const b = m.nearest(Split.at(k, .high));
        g.rect(px, at, keys_w, h, style.deep);
        g.rect(px + @min(a, b), at + 2, @max(a, b) - @min(a, b) + 1, h - 4, @TypeOf(g.*).mix(style.deep, ink, 110, 255));
        var c: i32 = 12;
        while (c < 128) : (c += 12) g.rect(px + c, at + h - 4, 1, 4, if (c == 60) style.bright else style.edge);
        for (0..128) |p| if (z.lit[k][p / 64].load(.monotonic) >> @intCast(p % 64) & 1 != 0) g.rect(px + @as(i32, @intCast(p)) - 1, at, 3, h, style.bright);
        for (shown, 0..) |part, i| {
            const index = Split.at(k, part);
            const cx = x + cells_x + @as(i32, @intCast(i)) * cell;
            const what = Ui.Setting{ .id = m.id, .index = index };
            const mark = Reins.mark(ui, s, m, index);
            g.rect(cx + 1, at, cell - 2, h, if (mark orelse false) style.raised else style.back);
            g.frame(cx + 1, at, cell - 2, h, if (mark orelse false or ui.turns(what)) style.teal else style.edge);
            g.center(.small, cx + cell / 2, mid, if (on) style.bright else style.dim, panel.valueOf(m, index, &buf), 0);
            panel.dot(ui, s, m, index, cx + cell - 5, at + 4);
            ui.hit(cx, at, cell, h, .{ .knob = what });
        }
    }
    const mx = x + mode_x;
    const what = Ui.Setting{ .id = m.id, .index = Split.mode };
    panel.choice(ui, mx, y + top, "WHO PLAYS", m.about.params[Split.mode].labels.?[@intCast(m.nearest(Split.mode))]);
    panel.dot(ui, s, m, Split.mode, mx + 2 * panel.unit - 9, y + top + 8);
    for ([_]i32{ -1, 1 }, [_]i32{ mx, mx + panel.unit }) |by, left| ui.hit(left, y + top, panel.unit, 48, .{ .choice = .{ .setting = what, .by = by } });
}
