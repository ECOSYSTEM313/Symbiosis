//! The steps of Millipede: a row of sixteen buttons for each of eight drums, in four
//! groups with a color of their own, as on the drum machines that began with it. A click
//! takes an empty step to a hit, a hit to a loud one, and a loud one away. What the first
//! step of a stroke became, all steps on its way become as well. The name of a row
//! silences it.
//!
//! The panel shows the pattern that is chosen. While another one of a chain plays, the
//! step that is on goes along the edge only.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Module = @import("../../rack/module.zig");
const mill = Module.Works.mill;
const style = @import("style.zig");
const panel = @import("panel.zig");

const many = 16;
const cell = 18;
/// Between two groups of four.
const gap = 4;
const names = 50;
const wide = names + many * cell + 3 * gap;
pub fn width(kind: Module.Kind) i32 {
    return if (kind == .millipede) wide + 10 else 0;
}

/// Where the grid stands: whose it is, and how tall a row is.
pub const Place = struct { id: u32, x: i32, y: i32, row: i32 };
/// A hit that is not loud has its color at half its strength.
fn softer(color: u32) u32 {
    return (color >> 1 & 0x7f7f7f) + (style.panel >> 1 & 0x7f7f7f);
}
const Step = enum { empty, hit, loud };
/// What the stroke leaves behind, and where it was.
pub const Grip = struct { place: Place, to: Step, last: [2]i32 };

fn leftOf(i: usize) i32 {
    const k: i32 = @intCast(i);
    return names + k * cell + @divTrunc(k, 4) * gap;
}
fn rowAt(p: *const Place, y: i32) i32 {
    return std.math.clamp(@divFloor(y - p.y, p.row), 0, mill.rows - 1);
}
fn stepAt(p: *const Place, x: i32) i32 {
    const group = @divFloor(x - p.x - names, 4 * cell + gap);
    const inside = @min(3, @divFloor(@mod(x - p.x - names, 4 * cell + gap), cell));
    return std.math.clamp(4 * group + inside, 0, many - 1);
}
fn chosen(m: *const Module) usize {
    return @intCast(m.nearest(mill.pattern));
}
fn look(m: *const Module, p: usize, row: usize, i: usize) Step {
    if (m.get(mill.steps_at(p, row)) >> @intCast(i) & 1 == 0) return .empty;
    return if (m.get(mill.loud_at(p, row)) >> @intCast(i) & 1 == 0) .hit else .loud;
}
fn put(m: *Module, row: usize, i: usize, to: Step) void {
    const p = chosen(m);
    const bit = @as(i32, 1) << @intCast(i);
    for ([_]usize{ mill.steps_at(p, row), mill.loud_at(p, row) }, [_]bool{ to != .empty, to == .loud }) |at, on| {
        const now = m.get(at);
        m.set(at, if (on) now | bit else now & ~bit);
    }
}
pub fn down(ui: *Ui, s: *Session, p: Place, x: i32, y: i32) void {
    const m = s.patch.find(p.id) orelse return;
    const row = rowAt(&p, y);
    if (x < p.x + names - 2) {
        m.set(mill.mutes, m.get(mill.mutes) ^ @as(i32, 1) << @intCast(row));
        return;
    }
    const i = stepAt(&p, x);
    const to: Step = switch (look(m, chosen(m), @intCast(row), @intCast(i))) {
        .empty => .hit,
        .hit => .loud,
        .loud => .empty,
    };
    put(m, @intCast(row), @intCast(i), to);
    ui.drag = .{ .treads = .{ .place = p, .to = to, .last = .{ i, row } } };
}
/// A quick stroke skips steps. They lie on the straight line between.
pub fn move(ui: *Ui, s: *Session, x: i32, y: i32) void {
    const g = &ui.drag.treads;
    const m = s.patch.find(g.place.id) orelse return;
    const to = [2]i32{ stepAt(&g.place, x), rowAt(&g.place, y) };
    const far = @max(@abs(to[0] - g.last[0]), @abs(to[1] - g.last[1]));
    if (far == 0) return;
    const n: i32 = @intCast(far);
    for (1..far + 1) |k| {
        const part: i32 = @intCast(k);
        const i = g.last[0] + @divTrunc((to[0] - g.last[0]) * part, n);
        const row = g.last[1] + @divTrunc((to[1] - g.last[1]) * part, n);
        put(m, @intCast(row), @intCast(i), g.to);
    }
    g.last = to;
}

pub fn draw(ui: *Ui, m: *const Module, x: i32, y: i32, lines: i32) void {
    const g = &ui.screen;
    const tall = lines * panel.line - 6;
    const row_h = @divTrunc(tall, mill.rows);
    const place = Place{ .id = m.id, .x = x, .y = y + 2, .row = row_h };
    const p = chosen(m);
    const count: usize = @intCast(m.nearest(mill.count));
    const shown = m.state.works.shown.load(.monotonic);
    const playing: ?usize = if (shown == mill.rests) null else shown & 15;
    const here = shown >> 4 == p;
    const mutes = m.get(mill.mutes);
    // Four colors, one for each beat.
    const beats = [4]u32{ style.red, style.lanes[1], style.cv, style.teal };
    g.rect(x - 2, y, wide + 4, row_h * mill.rows + 6, style.deep);
    for (0..mill.rows) |row| {
        const top = place.y + @as(i32, @intCast(row)) * row_h;
        const silent = mutes >> @intCast(row) & 1 != 0;
        g.text(.small, x + 2, top + @divTrunc(row_h - 9, 2), if (silent) style.off else style.dim, mill.names[row]);
        if (silent) g.rect(x + 2, top + @divTrunc(row_h, 2), names - 10, 1, style.red);
        for (0..many) |i| {
            const left = x + leftOf(i);
            const is = look(m, p, row, i);
            const on = playing == i and here;
            const color = beats[i / 4];
            const h = row_h - 2;
            const idle = i >= count or silent;
            switch (is) {
                .empty => g.rect(left, top, cell - 2, h, if (on) style.dim else if (idle) style.deep else style.panel),
                .hit => g.rect(left, top, cell - 2, h, if (on) style.bright else if (idle) style.off else softer(color)),
                .loud => {
                    g.rect(left, top, cell - 2, h, if (on) style.bright else if (idle) style.off else color);
                    // A loud one has a light in it, so it does not need its color.
                    g.rect(left + 5, top + @divTrunc(h, 2) - 1, cell - 12, 3, if (idle) style.dim else if (on) color else style.bright);
                },
            }
            g.frame(left, top, cell - 2, h, if (idle) style.panel else style.edge);
        }
    }
    if (playing) |i| g.rect(x + leftOf(i), place.y + row_h * mill.rows, cell - 2, 2, if (here) style.bright else style.dim);
    ui.hit(x - 2, y, wide + 4, row_h * mill.rows + 6, .{ .treads = place });
}
