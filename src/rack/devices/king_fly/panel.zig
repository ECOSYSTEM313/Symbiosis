//! King Fly's face: a small black case with grain, knobs with orange or black caps on two
//! rails that name their sections, fat lettering with the insect beside it, and a flat
//! keyboard that is printed in orange and plays.
const std = @import("std");
const Ui = @import("../../../app/ui.zig");
const Session = @import("../../../app/session.zig");
const Screen = @import("../../../app/screen.zig");
const Module = @import("../../module.zig");
const panel = @import("../../../app/ui/panel.zig");
const Kind = @import("dsp.zig").Kind;
const orange = 0xff812a;
const dim = 0x8a4a20;
const black = 0x0c0c0d;
const casing = 0x19191a;
const cream = 0xffe5bf;
/// A key on the panel: whose it is, and which one.
pub const Key = struct { id: u32, pitch: u7 };
/// The lowest key, two octaves below middle C.
pub const lowest = 36;
pub const keys_count = 25;

const Group = struct { name: []const u8, knobs: []const u8 };
/// The knobs by their numbers, in the order in which the sound goes through them.
const rows = [2][]const Group{
    &.{ .{ .name = "KEYBOARD", .knobs = &.{4} }, .{ .name = "OSCILLATOR", .knobs = &.{ 0, 1, 2, 3 } }, .{ .name = "OUTPUT", .knobs = &.{11} } },
    &.{ .{ .name = "FILTER", .knobs = &.{ 5, 6, 7 } }, .{ .name = "ENVELOPE", .knobs = &.{ 8, 9, 10 } } },
};
const columns = 6;
/// Black caps choose something or set a time. The others are for playing.
fn plain(i: usize) bool {
    return switch (i) {
        2, 5, 8, 9, 10 => true,
        else => false,
    };
}
fn f(n: i32) f32 {
    return @floatFromInt(n);
}
fn int(n: usize) i32 {
    return @intCast(n);
}

pub fn draw(ui: *Ui, s: *const Session, m: *const Module, x: i32, y: i32, w: i32) void {
    const g = &ui.screen;
    g.rect(x + 1, y + 23, w - 2, 356, casing);
    grain(g, x + 2, y + 24, w - 4, 353);
    g.rect(x + 8, y + 28, w - 16, 222, 0x2c2c2e);
    g.rect(x + 9, y + 29, w - 18, 220, black);
    for ([_]i32{ x + 5, x + w - 5 }) |a| for ([_]i32{ y + 31, y + 372 }) |b| {
        g.disc(f(2 * a), f(2 * b), 5, 0x6a6864, 1);
        g.line(f(2 * a - 3), f(2 * b - 2), f(2 * a + 3), f(2 * b + 2), 1.5, black);
    };
    const cw = @divTrunc(w - 20, columns);
    for (rows, 0..) |groups, r| {
        const top = y + 31 + int(r) * 80;
        const rail = top + 66;
        g.rect(x + 10, rail, w - 20, 1, orange);
        var column: i32 = 0;
        for (groups, 0..) |group, n| {
            const left = x + 10 + column * cw;
            const wide = int(group.knobs.len) * cw;
            if (n > 0) g.rect(left, top + 2, 1, 76, orange);
            g.center(.small, left + @divTrunc(wide, 2), rail + 8, orange, group.name, 1);
            for (group.knobs, 0..) |index, k| control(ui, s, m, index, left + int(k) * cw, top, cw);
            column += int(group.knobs.len);
        }
    }
    const kind = Module.flyOf(m.kind) orelse return;
    lettering(g, x + 20, y + 203);
    insect(g, kind, f(2 * (x + 276)), f(2 * (y + 219)));
    const right = x + w - 18;
    for ([_][]const u8{ name(kind), m.about.what }, [_]i32{ 205, 222 }, [_]u32{ orange, cream }, [_]Screen.Face{ .value, .small }) |str, down, color, face| {
        // On a narrow panel the insect says enough.
        const long = Screen.measure(face, str, 0);
        if (right - long > x + 318) g.text(face, right - long, y + down, color, str);
    }
    g.rect(x + 10, y + 256, w - 20, 1, orange);
    g.text(.small, right - 42, y + 361, orange, "OUTPUTS");
}
fn name(kind: Kind) []const u8 {
    return switch (kind) {
        .kf_hornet => "HORNET",
        .kf_house => "HOUSE FLY",
        .kf_bee => "BEE",
        .kf_ant => "ANT",
    };
}
/// Little dents, always the same ones.
fn grain(g: *Screen, x: i32, y: i32, w: i32, h: i32) void {
    var seed: u32 = 0x2f6e2b1;
    for (0..150) |i| {
        seed = seed *% 1664525 +% 1013904223;
        const a = @mod(@as(i32, @intCast(seed >> 8 & 0xffff)), w - 5);
        const b = @mod(@as(i32, @intCast(seed >> 16)), h - 1);
        g.rect(x + a, y + b, 2 + @as(i32, @intCast(i % 3)), 1, if (i % 2 == 0) 0x242426 else 0x101011);
    }
}
fn control(ui: *Ui, s: *const Session, m: *const Module, i: usize, x: i32, y: i32, w: i32) void {
    const g = &ui.screen;
    const p = &m.about.params[i];
    const mid = x + @divTrunc(w, 2);
    const a = f(2 * mid);
    const b = f(2 * (y + 20));
    const sweep = 4.9;
    const share = m.shareAt(i, m.heard(i));
    const stops: usize = if (p.labels) |labels| labels.len else 11;
    for (0..stops) |k| {
        const t = @as(f32, @floatFromInt(k)) / @as(f32, @floatFromInt(stops - 1));
        const angle = (t - 0.5) * sweep;
        g.disc(a + 38 * @sin(angle), b - 38 * @cos(angle), if (p.labels != null) 3 else 2, if (@abs(t - share) < 0.02) cream else if (t < share and p.labels == null) orange else dim, 1);
    }
    // A cap of plastic on a ribbed skirt.
    g.disc(a + 2, b + 4, 31, 0x000000, 0.6);
    g.disc(a, b, 30, 0x2b2b2d, 1);
    const angle = (share - 0.5) * sweep;
    for (0..14) |k| {
        const t = angle + @as(f32, @floatFromInt(k)) * std.math.tau / 14;
        g.line(a + 23 * @sin(t), b - 23 * @cos(t), a + 29 * @sin(t), b - 29 * @cos(t), 2, 0x101011);
    }
    const cap: u32 = if (plain(i)) 0x171718 else orange;
    g.disc(a, b, 21, if (plain(i)) 0x3c3c3f else 0xffb06f, 1);
    g.disc(a + 0.5, b + 1, 20, cap, 1);
    g.line(a + 20 * @sin(angle), b - 20 * @cos(angle), a + 28 * @sin(angle), b - 28 * @cos(angle), 4, if (plain(i)) orange else cream);
    g.line(a + 6 * @sin(angle), b - 6 * @cos(angle), a + 19 * @sin(angle), b - 19 * @cos(angle), 3, if (plain(i)) orange else black);

    var room: [16]u8 = undefined;
    const title = std.ascii.upperString(&room, p.name[0..@min(p.name.len, room.len)]);
    g.center(.small, mid, y + 46, orange, title, 0);
    var buf: [16]u8 = undefined;
    g.center(.small, mid, y + 57, cream, if (p.labels) |labels| labels[@intCast(m.nearest(i))] else panel.shown(p, m.nearest(i), &buf), 0);
    panel.dot(ui, s, m, i, x + 4, y + 5);
    const k = Ui.Setting{ .id = m.id, .index = i };
    if (p.labels == null) return ui.hit(x + 1, y, w - 1, 64, .{ .knob = k });
    const half = @divTrunc(w, 2);
    ui.hit(x + 1, y, half - 1, 64, .{ .choice = .{ .setting = k, .by = -1 } });
    ui.hit(x + half, y, w - half, 64, .{ .choice = .{ .setting = k, .by = 1 } });
}

/// Where the pen goes for each letter, in a field of four by six.
const Stroke = [4]f32;
const letters = [_]struct { at: f32, pen: []const Stroke }{
    .{ .at = 0, .pen = &.{ .{ 0, 0, 0, 6 }, .{ 3.6, 0, 0.3, 3.1 }, .{ 1.2, 2.5, 3.8, 6 } } },
    .{ .at = 6, .pen = &.{.{ 0, 0, 0, 6 }} },
    .{ .at = 8.4, .pen = &.{ .{ 0, 6, 0, 0 }, .{ 0, 0, 3.8, 6 }, .{ 3.8, 6, 3.8, 0 } } },
    .{ .at = 14.6, .pen = &.{ .{ 3.8, 0.9, 2.8, 0 }, .{ 2.8, 0, 1.1, 0 }, .{ 1.1, 0, 0, 1.2 }, .{ 0, 1.2, 0, 4.8 }, .{ 0, 4.8, 1.1, 6 }, .{ 1.1, 6, 3.8, 6 }, .{ 3.8, 6, 3.8, 3.4 }, .{ 3.8, 3.4, 2.2, 3.4 } } },
    .{ .at = 23.4, .pen = &.{ .{ 0, 6, 0, 0 }, .{ 0, 0, 3.6, 0 }, .{ 0, 3, 2.8, 3 } } },
    .{ .at = 29.2, .pen = &.{ .{ 0, 0, 0, 6 }, .{ 0, 6, 3.4, 6 } } },
    .{ .at = 34.6, .pen = &.{ .{ 0, 0, 2, 3 }, .{ 4, 0, 2, 3 }, .{ 2, 3, 2, 6 } } },
};
/// Three pens, one after the other: an orange tube with a black heart and a thread of light.
fn lettering(g: *Screen, x: i32, y: i32) void {
    const size = 10.4;
    for ([_]f32{ 17, 10.5, 2.5 }, [_]u32{ orange, black, orange }) |thick, color| for (letters) |l| for (l.pen) |p| {
        g.line(f(2 * x) + (l.at + p[0]) * size, f(2 * y) + p[1] * size, f(2 * x) + (l.at + p[2]) * size, f(2 * y) + p[3] * size, thick, color);
    };
}
/// Draws around a point, half as large again as the numbers say.
const Pen = struct {
    g: *Screen,
    x: f32,
    y: f32,
    const size = 1.5;
    fn line(p: Pen, x0: f32, y0: f32, x1: f32, y1: f32, thick: f32, color: u32) void {
        p.g.line(p.x + x0 * size, p.y + y0 * size, p.x + x1 * size, p.y + y1 * size, thick * size, color);
    }
    fn disc(p: Pen, x0: f32, y0: f32, r: f32, color: u32, alpha: f32) void {
        p.g.disc(p.x + x0 * size, p.y + y0 * size, r * size, color, alpha);
    }
};
/// Seen from above, on its way to the right.
fn insect(g: *Screen, kind: Kind, x: f32, y: f32) void {
    const pen = Pen{ .g = g, .x = x, .y = y };
    const Body = struct { tail: f32, thick: f32, belt: usize, wing: f32, sting: bool, feeler: f32 };
    const b: Body = switch (kind) {
        .kf_hornet => .{ .tail = 30, .thick = 15, .belt = 4, .wing = 31, .sting = true, .feeler = 13 },
        .kf_house => .{ .tail = 15, .thick = 20, .belt = 0, .wing = 30, .sting = false, .feeler = 4 },
        .kf_bee => .{ .tail = 19, .thick = 22, .belt = 3, .wing = 22, .sting = false, .feeler = 9 },
        .kf_ant => .{ .tail = 20, .thick = 18, .belt = 0, .wing = 0, .sting = false, .feeler = 15 },
    };
    for ([_]f32{ -1, 1 }) |side| {
        for ([_]f32{ -5, 2, 8 }, [_]f32{ -13, 2, 14 }) |from, to| {
            pen.line(from, side * 5, (from + to) / 2 + 1, side * 17, 2, orange);
            pen.line((from + to) / 2 + 1, side * 17, to, side * 26, 1.5, orange);
        }
        if (b.wing > 0) {
            pen.line(2, side * 6, 2 - b.wing, side * 21, 11, orange);
            pen.line(2, side * 6, 2 - b.wing, side * 21, 7.5, 0x3a2212);
            pen.line(2, side * 6, 2 - b.wing, side * 21, 1.5, orange);
        }
        pen.line(21, side * 3, 21 + b.feeler, side * 10, 2, orange);
    }
    if (b.sting) pen.line(-10 - b.tail, 0, -20 - b.tail, 0, 2.5, orange);
    pen.line(-11, 0, -10 - b.tail, 0, b.thick, orange);
    for (0..b.belt) |i| {
        const a = -12 - @as(f32, @floatFromInt(i)) * (b.tail / @as(f32, @floatFromInt(b.belt)));
        pen.line(a, 2.5 - b.thick / 2, a, b.thick / 2 - 2.5, 2.6, black);
    }
    pen.disc(3, 0, 8.5, orange, 1);
    pen.disc(18, 0, 7.5, orange, 1);
    for ([_]f32{ -1, 1 }) |side| pen.disc(21, side * 4, 2.3, black, 1);
}

/// The keyboard, left of the outputs. `draw` only has what belongs to a knob.
pub fn keys(ui: *Ui, m: *const Module, x: i32, y: i32, w: i32) void {
    const g = &ui.screen;
    const naturals = 15;
    const size = @divTrunc(w - 194, naturals);
    const left = x + 10;
    const top = y + 310;
    const tall = 60;
    if (size < 8) return;
    // The natural key that each of the twelve is, or that is to the left of it.
    const steps = [_]i32{ 0, 0, 1, 1, 2, 3, 3, 4, 4, 5, 5, 6 };
    g.rect(left - 1, top - 1, naturals * size + 1, tall + 2, black);
    for ([_]bool{ false, true }) |sharp| for (0..keys_count) |i| {
        const step = steps[i % 12];
        if (sharp != (switch (i % 12) {
            1, 3, 6, 8, 10 => true,
            else => false,
        })) continue;
        const pitch: u7 = @intCast(lowest + i);
        const on = ui.roll.held == pitch;
        const at = left + (int(i / 12) * 7 + step) * size;
        const broad = @divTrunc(size * 5, 8);
        const a = if (sharp) at + size - @divTrunc(broad, 2) else at;
        const b = if (sharp) broad else size - 1;
        const h: i32 = if (sharp) 36 else tall;
        g.rect(a, top, b, h, if (on) cream else if (sharp) black else orange);
        ui.hit(a, top, b, h, .{ .fly_key = .{ .id = m.id, .pitch = pitch } });
    };
}
pub fn press(ui: *Ui, s: *Session, k: Key) void {
    const m = s.patch.find(k.id) orelse return;
    if (s.homeOf(m)) |i| if (i < s.strips.items.len and i != s.open.strip) ui.select(s, i);
    Ui.notes.hold(ui, s, k.pitch, 100);
    ui.drag = .widget_preview;
}
pub const jack = @import("../dial_cards.zig").Plate(black, orange, orange, casing, "", "").jack;
