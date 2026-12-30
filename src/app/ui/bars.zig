//! Rows of bars that are drawn with the mouse: the steps of Drawn Steps, the curve
//! of Drawn Ducker, the bands of Tuned Bands, the notes and chances of Orb Weaver, the
//! notes of Melody Walker, the steps of DICE, and the four floors of Beehive. A stroke
//! across them sets every bar on its way, two clicks bring one back to where it
//! began. One stroke is one thing to undo.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Module = @import("../../rack/module.zig");
const fx = @import("fx");
const Works = Module.Works;
const Wilds = Module.Wilds;
const Marsh = Module.Marsh;
const Automation = @import("automation.zig");
const style = @import("style.zig");
const panel = @import("panel.zig");
const Hands = Session.Hands;

const Row = struct { first: u8, name: []const u8 };
fn rows(kind: Module.Kind) []const Row {
    return switch (kind) {
        .drawn_steps => &.{.{ .first = fx.Caterpillar.first, .name = "STEPS" }},
        .drawn_ducker => &.{.{ .first = fx.Undertow.first, .name = "CURVE" }},
        .curve_lab => &.{.{ .first = Module.Motion.curve_start, .name = "CURVE" }},
        .motion_field => &.{.{ .first = Module.Motion.flow_start, .name = "FLOW" }},
        .orb_weaver => &.{ .{ .first = Works.first_note, .name = "NOTES" }, .{ .first = Works.first_chance, .name = "CHANCES" } },
        .melody_walker => &.{.{ .first = Marsh.first_note, .name = "NOTES" }},
        .dice => &.{.{ .first = Module.Dice.first, .name = "STEPS" }},
        .tuned_bands => &.{.{ .first = fx.Rainbow.first, .name = "BANDS" }},
        .beehive => &.{ .{ .first = Wilds.first_cell, .name = "FLOOR 1" }, .{ .first = Wilds.first_cell + 16, .name = "FLOOR 2" }, .{ .first = Wilds.first_cell + 32, .name = "FLOOR 3" }, .{ .first = Wilds.first_cell + 48, .name = "FLOOR 4" } },
        else => &.{},
    };
}
const many = 16;
/// How wide one bar is, with the gap behind it.
const step = 11;
pub const w = many * step + 9;
pub fn width(kind: Module.Kind) i32 {
    return if (rows(kind).len == 0) 0 else columns(kind) * (w + 6);
}
/// Four rows would be too low to draw in, so they stand two by two.
fn columns(kind: Module.Kind) i32 {
    return if (rows(kind).len > 2) 2 else 1;
}

/// A row on the screen: whose it is, the number of its first setting, and where
/// its bars stand.
pub const Place = struct { id: u32, first: u8, x: i32, y: i32, h: i32 };
/// What the mouse holds: the row, which bars it has touched, and where it was.
pub const Grip = struct { place: Place, held: u16 = 0, last: ?i32 = null, y: i32 = 0 };

fn knob(p: *const Place, i: usize) Hands.Knob {
    return .{ .id = p.id, .index = @intCast(p.first + i) };
}
pub fn down(ui: *Ui, s: *Session, p: Place, x: i32, y: i32, twice: bool) void {
    const m = s.patch.find(p.id) orelse return;
    ui.drag = .{ .bars = .{ .place = p } };
    if (!twice) return move(ui, s, x, y);
    const i = under(&p, x);
    set(ui, s, i, m.shareAt(p.first + i, @floatFromInt(m.about.params[p.first + i].initial)));
}
fn under(p: *const Place, x: i32) usize {
    return @intCast(std.math.clamp(@divFloor(x - p.x, step), 0, many - 1));
}
fn shareOf(p: *const Place, y: i32) f32 {
    return std.math.clamp(@as(f32, @floatFromInt(p.y + p.h - 1 - y)) / @as(f32, @floatFromInt(@max(1, p.h - 1))), 0, 1);
}
/// A quick stroke skips bars. They get what lies on the straight line between.
pub fn move(ui: *Ui, s: *Session, x: i32, y: i32) void {
    const g = &ui.drag.bars;
    const p = g.place;
    const to: i32 = @intCast(under(&p, x));
    const from = g.last orelse to;
    const was = g.y;
    const by: i32 = if (to < from) -1 else 1;
    var i = if (g.last == null or to == from) to else from + by;
    while (true) : (i += by) {
        const at = if (to == from) y else was + @divTrunc((y - was) * (i - from), to - from);
        set(ui, s, @intCast(i), shareOf(&p, at));
        if (i == to) break;
    }
    g.last = to;
    g.y = y;
}
fn set(ui: *Ui, s: *Session, i: usize, share: f32) void {
    const g = &ui.drag.bars;
    const k = knob(&g.place, i);
    const bit = @as(u16, 1) << @intCast(i);
    if (g.held & bit == 0) Hands.hold(s, k, null);
    g.held |= bit;
    Hands.turn(s, k, share);
    ui.owns(s, k);
    Automation.touch(ui, s, k);
}
pub fn leave(s: *Session, g: *const Grip) void {
    for (0..many) |i| if (g.held >> @intCast(i) & 1 != 0) Hands.leave(s, knob(&g.place, i));
}

pub fn draw(ui: *Ui, m: *const Module, x: i32, y: i32, lines: i32) void {
    const g = &ui.screen;
    const all = rows(m.kind);
    const tall = lines * panel.line - 6;
    const beside = columns(m.kind);
    const each = @divTrunc(tall * beside, @as(i32, @intCast(all.len)));
    // Steps that are not played are dim, and the one that is on now is bright.
    const count: usize = switch (m.kind) {
        .drawn_ducker, .tuned_bands, .beehive => many,
        .drawn_steps => @intCast(m.nearest(fx.Caterpillar.count)),
        .dice => @intCast(m.nearest(Module.Dice.count_at)),
        else => @intCast(m.nearest(3)),
    };
    const now: ?usize = switch (m.state) {
        .works => |b| b.shown.load(.monotonic),
        .wilds => |b| b.shown.load(.monotonic),
        .marsh => |b| b.shown.load(.monotonic),
        .dice => |b| b.shown.load(.monotonic),
        .fx => |f| switch (f.fx) {
            .drawn_steps => |e| e.state.shown.load(.monotonic),
            .drawn_ducker => |e| e.state.shown.load(.monotonic),
            else => null,
        },
        else => null,
    };
    for (all, 0..) |r, k| {
        const place: i32 = @intCast(k);
        const across = x + @rem(place, beside) * (w + 6);
        const top = y + 2 + @divTrunc(place, beside) * each;
        const h = each - @as(i32, if (all.len > 1) 4 else 0);
        g.rect(across, top, w, h, style.deep);
        g.frame(across, top, w, h, style.edge);
        g.text(.small, across + 5, top + 4, style.dim, r.name);
        const p = Place{ .id = m.id, .first = r.first, .x = across + 5, .y = top + 17, .h = h - 22 };
        const spec = &m.about.params[r.first];
        const both = spec.min < 0;
        const hive = m.kind == .beehive;
        const rests = hive or m.kind == .dice;
        const held = ui.drag == .bars and ui.drag.bars.place.id == m.id and ui.drag.bars.place.first == r.first;
        if (held) if (ui.drag.bars.last) |i| {
            var buf: [24]u8 = undefined;
            const value = m.nearest(r.first + @as(usize, @intCast(i)));
            const words = if (rests and value == Wilds.rest) style.print(&buf, "{d}: rest", .{i + 1}) else if (both) style.print(&buf, "{d}: {s}{d}", .{ i + 1, if (value > 0) "+" else "", value }) else style.print(&buf, "{d}: {d} %", .{ i + 1, value });
            g.text(.small, across + 60, top + 4, style.bright, words);
        };
        const mid = p.y + @divTrunc(p.h, 2);
        if (both) g.rect(p.x, mid, many * step - 2, 1, style.edge);
        for (0..many) |i| {
            const left = p.x + @as(i32, @intCast(i)) * step;
            const share = m.shareAt(r.first + i, m.heard(r.first + i));
            const at = p.y + p.h - 1 - @as(i32, @intFromFloat(@round(share * @as(f32, @floatFromInt(p.h - 1)))));
            // Outside of the sizes, a cell is never reached.
            const idle = i >= count or hive and (i % 4 >= m.nearest(5) or i / 4 >= m.nearest(6) or k >= m.nearest(7));
            const on = if (hive) now == k * many + i else now == i;
            const ink: u32 = if (idle) style.off else if (on) style.bright else if (k == 0) style.teal else style.cv;
            if (rests and m.nearest(r.first + i) == Wilds.rest) {
                g.rect(left + 3, mid - 1, 3, 3, if (on) style.bright else style.off);
            } else if (both) {
                g.rect(left, @min(at, mid), step - 2, @max(2, @as(i32, @intCast(@abs(at - mid)))), ink);
            } else {
                g.rect(left, at, step - 2, p.y + p.h - at, ink);
            }
            // Beats of four.
            if (i % 4 == 0) g.rect(left, p.y + p.h + 2, step - 2, 1, style.dim);
        }
        // Where the row of levels has wandered to.
        if (m.state == .fx and m.state.fx.fx == .tuned_bands) {
            const moved = @as(f32, @floatFromInt(m.state.fx.fx.tuned_bands.state.shown.load(.monotonic))) / 100;
            if (@abs(moved) > 0.02) for (0..many) |i| {
                const from = @mod(@as(f32, @floatFromInt(i)) - moved, many);
                const whole: usize = @min(many - 1, @as(usize, @intFromFloat(from)));
                const next = (whole + 1) % many;
                const a = m.shareAt(r.first + whole, m.heard(r.first + whole));
                const b = m.shareAt(r.first + next, m.heard(r.first + next));
                const share = a + (b - a) * (from - @floor(from));
                g.rect(p.x + @as(i32, @intCast(i)) * step, p.y + p.h - 2 - @as(i32, @intFromFloat(share * @as(f32, @floatFromInt(p.h - 2)))), step - 2, 2, style.bright);
            };
        }
        ui.hit(across, top, w, h, .{ .bars = p });
    }
}
