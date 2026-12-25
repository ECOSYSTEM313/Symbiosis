//! What some devices have to show beside their knobs: how loud it is, and how far the
//! channels of a console are driven.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Module = @import("../../rack/module.zig");
const fx = @import("fx");
const style = @import("style.zig");
const panel = @import("panel.zig");
const Loudness = fx.Loudness;

/// How much room it takes in front of the knobs.
pub fn width(kind: Module.Kind) i32 {
    return switch (kind) {
        .loudness => 290,
        .console => 152,
        else => 0,
    };
}
pub fn draw(ui: *Ui, m: *const Module, x: i32, y: i32, lines: i32) void {
    const w = width(m.kind) - 10;
    const h = lines * panel.line - 6;
    ui.screen.rect(x, y + 2, w, h, style.deep);
    ui.screen.frame(x, y + 2, w, h, style.edge);
    switch (m.state.fx.fx) {
        .loudness => |e| loudness(ui, m, &e.state, x, y + 2, w, h),
        .console => |e| console(ui, &e.state, x, y + 2, w, h),
        else => {},
    }
}
/// It measures from the beginning again.
pub fn again(s: *Session, id: u32) void {
    const m = s.patch.find(id) orelse return;
    if (m.kind == .loudness) m.state.fx.fx.loudness.state.again.store(true, .release);
}
fn said(buf: []u8, what: Loudness.Said, v: f32) []const u8 {
    if (v <= Loudness.nothing + 1) return "-";
    // No minus in front of a zero.
    const n = if (@abs(v) < 0.05) 0 else v;
    return if (what == .width) style.print(buf, "{d:.2}", .{n}) else style.print(buf, "{d:.1}", .{n});
}
fn loudness(ui: *Ui, m: *const Module, t: *const Loudness, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    const target: f32 = @floatFromInt(m.nearest(0));
    const left = 122;
    const rows = [_]struct { Loudness.Said, []const u8 }{ .{ .integrated, "INTEGRATED" }, .{ .short, "3 SECONDS" }, .{ .momentary, "0.4 SECONDS" }, .{ .range, "RANGE" }, .{ .peak, "TRUE PEAK" }, .{ .width, "ALIKE" } };
    const many: i32 = @min(rows.len, @divTrunc(h, 15));
    const step = @divTrunc(h, many);
    for (rows[0..@intCast(many)], 0..) |r, i| {
        var buf: [16]u8 = undefined;
        const v = t.get(r[0]);
        const at = y + @as(i32, @intCast(i)) * step + @divTrunc(step, 2) - 4;
        const ink: u32 = switch (r[0]) {
            .integrated => if (v > target + 1) style.red else if (v > target - 1) style.teal else style.bright,
            .peak => if (v > -1) style.red else style.bright,
            // The sides cancel each other when they are added up.
            .width => if (v < 0 and v > Loudness.nothing) style.red else style.bright,
            else => style.bright,
        };
        g.text(.small, x + 6, at, style.dim, r[1]);
        const words = said(&buf, r[0], v);
        g.text(.small, x + left - 6 - 6 * @as(i32, @intCast(words.len)), at, ink, words);
    }
    // The last seconds, between -40 and 0.
    const Way = struct {
        fn of(v: f32, tall: i32) i32 {
            return @intFromFloat(std.math.clamp(-v / 40, 0, 1) * @as(f32, @floatFromInt(tall)));
        }
    };
    const right = w - left - 6;
    const tall = h - 8;
    const n: i32 = @min(right, Loudness.drawn);
    const turns = t.turns.load(.acquire);
    var i: i32 = 0;
    while (i < n) : (i += 1) {
        const back: u32 = @intCast(n - i);
        if (back > turns) continue;
        const v: f32 = @bitCast(t.curve[(turns - back) % Loudness.drawn].load(.monotonic));
        const at = Way.of(v, tall);
        if (at < tall) g.rect(x + left + right - n + i, y + 4 + at, 1, tall - at, if (v > target + 3) style.lanes[1] else style.teal);
    }
    g.rect(x + left, y + 4 + Way.of(target, tall), right, 1, style.cv);
    ui.hit(x, y, w, h, .{ .gauge = m.id });
}
fn console(ui: *Ui, t: *const fx.Console, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    const n: i32 = @intCast(t.shown.load(.acquire));
    var buf: [24]u8 = undefined;
    g.text(.small, x + 6, y + 5, style.dim, if (n == 1) "1 CHANNEL" else style.print(&buf, "{d} CHANNELS", .{n}));
    if (n == 0) return;
    if (n == 1) for ([_][]const u8{ "First on a group or", "the master, it has", "one for each track." }, 0..) |words, i| g.text(.small, x + 24, y + 22 + 14 * @as(i32, @intCast(i)), style.off, words);
    const step = @min(12, @divTrunc(w - 12, n));
    const tall = h - 26;
    for (0..@intCast(n)) |i| {
        const v: f32 = @bitCast(t.tops[i].load(.monotonic));
        // Where its amplifier gives way, it stands at three quarters.
        const part = std.math.clamp(v / 1.4 * 0.75, 0, 1);
        const lit: i32 = @intFromFloat(@sqrt(part) * @as(f32, @floatFromInt(tall)));
        const at = x + 6 + @as(i32, @intCast(i)) * step;
        g.rect(at, y + 20, @max(1, step - 2), tall, style.back);
        g.rect(at, y + 20 + tall - lit, @max(1, step - 2), lit, if (v > 1.4) style.red else if (v > 0.5) style.lanes[1] else style.teal);
    }
}
