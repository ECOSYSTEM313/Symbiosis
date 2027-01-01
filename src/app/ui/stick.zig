//! The stick of a vector synth: a square that stands on one of its corners, with
//! a sound at each of them. The mouse drags the stick, or the points of the path
//! that moves it, and lights show where the voices are. The same settings have
//! knobs beside it, for the keys and for MIDI. The snapshots of a plug-in stand around
//! such a square as well, which `bay.zig` draws.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Module = @import("../../rack/module.zig");
const Automation = @import("automation.zig");
const style = @import("style.zig");
const panel = @import("panel.zig");
const Hands = Session.Hands;

/// What the mouse holds: the number of the setting for X, with the one for Y
/// behind it. Both are shares of their ways.
pub const Grip = struct { id: u32, first: u8, size: i32, height: i32 = 0, x: i32, y: i32, at: [2]f32, held: bool = false };
/// The settings that have a point here.
fn points(kind: Module.Kind) []const u8 {
    return switch (kind) {
        .vector_mixer => &.{0},
        .vector_path => &.{ 0, 3, 6, 9, 12 },
        else => &.{},
    };
}
fn side(lines: i32) i32 {
    return lines * panel.line - 6;
}
/// So that points at the very end are still inside of the frame.
const margin = 9;
/// How much room it takes in front of the knobs.
pub fn width(kind: Module.Kind, lines: i32) i32 {
    return if (points(kind).len == 0) 0 else side(lines) + 10;
}

fn knobs(id: u32, first: u8) [2]Hands.Knob {
    return .{ .{ .id = id, .index = first }, .{ .id = id, .index = first + 1 } };
}
/// Where a point is drawn, with what cables add to it at this moment.
fn sharesOf(m: *const Module, first: u8) [2]f32 {
    return .{ m.shareAt(first, m.heard(first)), m.shareAt(first + 1, m.heard(first + 1)) };
}
/// Where its knobs stand, which is where a hand takes it from.
fn restOf(m: *const Module, first: u8) [2]f32 {
    return .{ m.shareAt(first, m.baseValue(first)), m.shareAt(first + 1, m.baseValue(first + 1)) };
}
/// A point of the picture, and how large that is. It may be on the screen twice.
/// A rectangular response plot supplies the horizontal and vertical travel
/// of the two parameters. The square stick retains its inset margins.
pub const Point = struct { id: u32, first: u8, size: i32, height: i32 = 0 };
/// The stick jumps to the mouse, and the points of a path wait until it moves.
/// Two clicks bring either of them back to where it began.
pub fn down(ui: *Ui, s: *Session, p: Point, area: style.Area, x: i32, y: i32, twice: bool) void {
    const m = s.patch.find(p.id) orelse return;
    ui.drag = .{ .stick = .{ .id = p.id, .first = p.first, .size = p.size, .height = p.height, .x = x, .y = y, .at = restOf(m, p.first) } };
    const g = &ui.drag.stick;
    if (twice) {
        for (&g.at, p.first..) |*a, i| a.* = m.shareAt(i, @floatFromInt(m.about.params[i].initial));
    } else if (m.kind == .vector_mixer or m.kind == .putney or m.kind == .plugin) {
        g.at = .{ part(x - area.x, p.size), 1 - part(y - area.y, p.size) };
    } else return;
    turn(ui, s);
}
fn part(x: i32, w: i32) f32 {
    return std.math.clamp(@as(f32, @floatFromInt(x - margin)) / @as(f32, @floatFromInt(w - 1 - 2 * margin)), 0, 1);
}
pub fn move(ui: *Ui, s: *Session, x: i32, y: i32) void {
    const g = &ui.drag.stick;
    const fine: f32 = if (ui.fine) 10 else 1;
    const way = @as(f32, @floatFromInt(if (g.height > 0) g.size else g.size - 1 - 2 * margin)) * fine;
    const vertical = if (g.height > 0) @as(f32, @floatFromInt(g.height)) * fine else way;
    const by = [2]f32{ @as(f32, @floatFromInt(x - g.x)) / way, @as(f32, @floatFromInt(g.y - y)) / vertical };
    g.x = x;
    g.y = y;
    if (by[0] == 0 and by[1] == 0) return;
    for (&g.at, by) |*a, b| a.* = std.math.clamp(a.* + b, 0, 1);
    turn(ui, s);
}
fn turn(ui: *Ui, s: *Session) void {
    const g = &ui.drag.stick;
    for (knobs(g.id, g.first), g.at) |k, share| {
        if (!g.held) Hands.hold(s, k, null);
        Hands.turn(s, k, share);
        ui.owns(s, k);
    }
    g.held = true;
    Automation.touch(ui, s, knobs(g.id, g.first)[0]);
}
pub fn leave(s: *Session, g: *const Grip) void {
    if (g.held) for (knobs(g.id, g.first)) |k| Hands.leave(s, k);
}

pub fn draw(ui: *Ui, m: *const Module, x: i32, y: i32, lines: i32) void {
    const g = &ui.screen;
    const n = side(lines);
    const top = y + 2;
    g.rect(x, top, n, n, style.deep);
    g.frame(x, top, n, n, style.edge);
    const half = @divTrunc(n, 2);
    const Spot = struct {
        /// In the points of the display itself.
        fn at(left: i32, above: i32, size: i32, share: [2]f32) [2]f32 {
            const room: f32 = @floatFromInt(2 * (size - 1 - 2 * margin));
            return .{ @as(f32, @floatFromInt(2 * (left + margin) + 1)) + share[0] * room, @as(f32, @floatFromInt(2 * (above + margin) + 1)) + (1 - share[1]) * room };
        }
    };
    const corners = [_][2]f32{ .{ 0, 0.5 }, .{ 0.5, 1 }, .{ 1, 0.5 }, .{ 0.5, 0 } };
    for (corners, 0..) |c, i| {
        const a = Spot.at(x, top, n, c);
        const b = Spot.at(x, top, n, corners[(i + 1) % 4]);
        g.line(a[0], a[1], b[0], b[1], 2, style.edge);
    }
    for ([_][]const u8{ "A", "B", "C", "D" }, [_][2]i32{ .{ x + margin + 10, top + half }, .{ x + half, top + margin + 12 }, .{ x + n - margin - 10, top + half }, .{ x + half, top + n - margin - 12 } }) |name, p| g.center(.small, p[0], p[1], style.dim, name, 0);
    const all = points(m.kind);
    if (m.kind == .vector_mixer) ui.hit(x, top, n, n, .{ .stick = .{ .id = m.id, .first = 0, .size = n } });
    // The way from point to point. The last one is for the time after the key.
    if (m.kind == .vector_path) {
        const loop: usize = @intCast(m.nearest(15));
        const back = if (loop == 0) null else (loop - 1) % 3;
        for (0..4) |i| {
            const a = Spot.at(x, top, n, sharesOf(m, all[i]));
            const b = Spot.at(x, top, n, sharesOf(m, all[i + 1]));
            const lit = if (back) |from| i >= from and i < 3 else false;
            g.line(a[0], a[1], b[0], b[1], if (lit) 4 else 2, if (i == 3) style.dim else style.cv);
        }
        // Where it jumps back to.
        if (loop >= 1 and loop <= 3) {
            const a = Spot.at(x, top, n, sharesOf(m, all[3]));
            const b = Spot.at(x, top, n, sharesOf(m, all[back.?]));
            g.line(a[0], a[1], b[0], b[1], 2, style.lanes[1]);
        }
    }
    if (m.state == .vintage) if (m.state.vintage.seen()) |seen| for (0..seen.at.len) |v| if (seen.get(v)) |p| {
        const at = Spot.at(x, top, n, .{ (p[0] + 1) / 2, (p[1] + 1) / 2 });
        g.glow(at[0], at[1], 16, style.teal, 0.5);
        g.disc(at[0], at[1], 5, style.teal, 1);
    };
    for (all, 0..) |first, i| {
        const share = sharesOf(m, first);
        const at = Spot.at(x, top, n, share);
        const held = ui.drag == .stick and ui.drag.stick.id == m.id and ui.drag.stick.first == first;
        const ink = if (held) style.bright else if (i == 4) style.dim else style.colorFor(m);
        if (all.len == 1) {
            g.disc(at[0], at[1], 11, ink, 1);
            g.disc(at[0], at[1], 7, style.deep, 1);
            continue;
        }
        g.disc(at[0], at[1], 14, ink, 1);
        const px: i32 = @intFromFloat(@divFloor(at[0], 2));
        const py: i32 = @intFromFloat(@divFloor(at[1], 2));
        g.center(.small, px, py, style.back, &.{'0' + @as(u8, @intCast(i))}, 0);
        ui.hit(px - 9, py - 9, 18, 18, .{ .stick = .{ .id = m.id, .first = first, .size = n } });
    }
}
