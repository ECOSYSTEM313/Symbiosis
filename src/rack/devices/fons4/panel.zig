const Ui = @import("../../../app/ui.zig");
const Session = @import("../../../app/session.zig");
const Module = @import("../../module.zig");
const Screen = @import("../../../app/screen.zig");
const panel = @import("../../../app/ui/panel.zig");
const style = @import("../../../app/ui/style.zig");
fn px(x: i32) f32 {
    return @floatFromInt(x * 2);
}
fn select(ui: *Ui, m: *const Module, index: usize, x: i32, y: i32, w: i32, h: i32, value: i32) void {
    ui.hit(x, y, w, h, .{ .choice = .{ .setting = .{ .id = m.id, .index = index }, .by = value - m.baseNearest(index) } });
}
const std = @import("std");
const board = @import("dsp.zig");
const black = 0x241f1b;
const white = 0xfffae9;
const paper = 0xeadfbd;
const brass = 0xa69672;
const pins = [_]u32{ 0x11100f, 0xf5eee0, 0x479e74, 0xc64232 };
fn num(i: usize) i32 {
    return @intCast(i);
}
fn strip(g: *Screen, x: i32, y: i32, w: i32, name: []const u8) void {
    g.rect(x, y, w, 14, black);
    g.center(.small, x + @divTrunc(w, 2), y + 7, white, name, 1);
}
const labels = [_][]const u8{ "FREQ 1", "SHAPE", "SINE", "SAW", "FREQ 2", "SHAPE", "PULSE", "TRI", "FREQ 3", "SHAPE", "PULSE", "TRI", "RING MOD", "FREQ", "RESPONSE", "LEVEL", "ATTACK", "ON", "DECAY", "OFF", "MIX", "REVERB", "TRAPEZOID", "SIGNAL", "COLOUR", "NOISE", "INPUT 1", "INPUT 2", "TONE 1", "TONE 2", "LEVEL 1", "PAN 1", "PAN 2", "LEVEL 2", "X", "Y", "X RANGE", "Y RANGE", "FINE 1", "FINE 2", "FINE 3", "DRIFT", "BLEED", "DRIVE" };
fn knob(ui: *Ui, s: *const Session, m: *const Module, i: usize, x: i32, y: i32, w: i32) void {
    const g = &ui.screen;
    const key = Ui.Setting{ .id = m.id, .index = i };
    var buf: [16]u8 = undefined;
    const text = if (ui.turns(key)) panel.shown(&m.about.params[i], m.nearest(i), &buf) else labels[i];
    g.center(.small, x, y + 7, black, style.fit(text, style.small(w - 2)), 0);
    const a = px(x);
    const b = px(y + 34);
    const vernier = i == 0 or i == 4 or i == 8 or i == 13;
    for (0..11) |k| {
        const angle = (@as(f32, @floatFromInt(k)) - 5) * 0.49;
        const sn = @sin(angle);
        const cs = @cos(angle);
        const length: f32 = if (k % 5 == 0) 41 else 38;
        g.line(a + 35 * sn, b - 35 * cs, a + length * sn, b - length * cs, 2, black);
    }
    g.disc(a + 3, b + 5, 31, black, 0.22);
    g.disc(a, b, 30, black, 1);
    g.disc(a, b, 27, if (vernier) 0xb7aa90 else 0x514d46, 1);
    if (vernier) {
        g.disc(a, b, 24, 0xe5deca, 1);
        g.disc(a, b, 21, 0x766f63, 1);
    }
    g.disc(a, b, 19, 0x151413, 1);
    g.disc(a, b - 3, 16, 0x34302c, 1);
    g.disc(a - 4, b - 8, 9, white, 0.095);
    const t = (m.shareAt(i, m.heard(i)) - 0.5) * 4.9;
    g.line(a + 10 * @sin(t), b - 10 * @cos(t), a + 28 * @sin(t), b - 28 * @cos(t), 4, white);
    const half = @divTrunc(w, 2);
    panel.dot(ui, s, m, i, x - half + 5, y + 7);
    ui.hit(x - half, y, w, 55, .{ .knob = key });
}
fn matrix(ui: *Ui, m: *const Module, x: i32, y: i32) void {
    const g = &ui.screen;
    const sources = [_][]const u8{ "1  OUT 1", "2  OUT 2", "3  OSC 1", "4  OSC 2", "5  PULSE 3", "6  TRI 3", "7  NOISE", "8  INPUT 1", "9  INPUT 2", "10 FILTER", "11 TRAP", "12 SIGNAL", "13 RING", "14 REVERB", "15 STICK X", "16 STICK Y" };
    const dest = [_][]const u8{ "1", "VU", "2", "EG", "R1", "R2", "RV", "LP", "F1", "F2", "F3", "D", "MX", "FC", "L1", "L2" };
    strip(g, x + 4, y + 1, 103, "PIN BOARD");
    g.center(.small, x + 55, y + 24, black, "SOURCES", 1);
    g.rect(x + 109, y + 31, 276, 276, 0x232225);
    for (dest, 0..) |name, j| {
        const a = x + 119 + 17 * num(j);
        g.center(.small, a, y + 8, black, name, 0);
        g.center(.small, a, y + 23, black, "ABCDEFGHIJKLMNOP"[j .. j + 1], 0);
        if (j == 3 or j == 8 or j == 11 or j == 14) g.rect(a - 9, y + 1, 1, 305, brass);
        for (sources, 0..) |src, i| {
            const b = y + 41 + 17 * num(i);
            if (j == 0) {
                g.text(.small, x + 9, b - 6, black, src);
                if (i == 2 or i == 7 or i == 9 or i == 14) g.rect(x + 5, b - 9, 380, 1, brass);
                for (0..4) |step| g.rect(x + 104 + num(step), b - 3 + num(step), 1, 7 - 2 * num(step), black);
                g.rect(x + 5, b + 8, 102, 1, brass);
            }
            const c = board.color(m, i, j);
            g.disc(px(a), px(b), 10, 0x7f7561, 1);
            g.disc(px(a), px(b) + 1, 8, pins[0], 1);
            if (c != 0) {
                g.disc(px(a) + 2, px(b) + 3, 14, 0, 0.6);
                g.disc(px(a), px(b), 13, pins[c], 1);
                g.disc(px(a) - 3, px(b) - 4, 6, white, 0.45);
            }
            ui.hit(a - 8, b - 8, 17, 17, .{ .putney_pin = .{ .id = m.id, .row = @intCast(i), .col = @intCast(j) } });
        }
    }
    for (m.about.params[45].labels.?, 0..) |name, k| {
        const a = x + 6 + num(k) * 95;
        const active = m.get(45) == num(k);
        g.rect(a, y + 312, 92, 23, if (active) black else brass);
        g.disc(px(a + 13), px(y + 323), 12, pins[(k + 1) % 4], 1);
        g.center(.small, a + 54, y + 323, if (active) white else black, name, 1);
        select(ui, m, 45, a, y + 312, 92, 23, num(k));
    }
}
fn performance(ui: *Ui, s: *const Session, m: *const Module, x: i32, y: i32) void {
    const g = &ui.screen;
    strip(g, x + 3, y, 135, "JOYSTICK");
    const a = px(x + 70);
    const b = px(y + 78);
    g.disc(a, b, 111, brass, 1);
    g.disc(a, b, 107, black, 1);
    for (0..5) |k| g.disc(a, b, 99 - @as(f32, @floatFromInt(k)) * 15, if (k % 2 == 0) 0x3a3430 else 0x181714, 1);
    const u = a + (m.shareAt(34, m.heard(34)) - 0.5) * 206;
    const v = b - (m.shareAt(35, m.heard(35)) - 0.5) * 206;
    g.line(a, b, u, v, 13, 0x918d80);
    g.line(a - 2, b, u - 2, v, 4, white);
    g.disc(u, v, 20, black, 1);
    g.disc(u, v, 17, 0xb6ab93, 1);
    g.disc(u - 3, v - 4, 12, white, 1);
    ui.hit(x + 9, y + 17, 122, 122, .{ .stick = .{ .id = m.id, .first = 34, .size = 122 } });
    knob(ui, s, m, 36, x + 181, y + 16, 80);
    knob(ui, s, m, 37, x + 181, y + 78, 80);
    const state = m.state.fons4;
    const meter: f32 = @bitCast(state.needle.load(.monotonic));
    const light: f32 = @bitCast(state.lamp.load(.monotonic));
    const cx = x + 293;
    strip(g, cx - 62, y, 124, "METER   B");
    g.rect(cx - 59, y + 20, 118, 76, brass);
    g.rect(cx - 56, y + 23, 112, 69, white);
    const mx = px(cx);
    const my = px(y + 83);
    for (0..21) |j| {
        const t = (@as(f32, @floatFromInt(j)) - 10) * 0.09;
        const d: f32 = if (j % 5 == 0) 96 else 89;
        g.line(mx + 82 * @sin(t), my - 82 * @cos(t), mx + d * @sin(t), my - d * @cos(t), 2, if (j >= 17) 0xb33422 else black);
    }
    const t = std.math.clamp(if (m.get(46) == 0) meter * 2.1 - 0.9 else meter, -0.96, 0.96);
    g.line(mx, my, mx + 100 * @sin(t), my - 100 * @cos(t), 3, black);
    g.disc(mx, my, 10, black, 1);
    g.disc(px(cx - 42), px(y + 118), 15, 0x591b17, 1);
    g.disc(px(cx - 42), px(y + 118), 12, 0xff4525, light);
    g.center(.small, cx + 13, y + 118, black, "TRAP", 2);
    for ([_]usize{ 44, 46, 47 }, 0..) |index, j| {
        const left = x + 4 + num(j) * 120;
        strip(g, left, y + 143, 116, m.about.params[index].name);
        const val = m.nearest(index);
        g.center(.small, left + 58, y + 170, black, m.about.params[index].labels.?[@intCast(val)], 0);
        g.text(.small, left + 5, y + 164, black, "<");
        g.text(.small, left + 101, y + 164, black, ">");
        select(ui, m, index, left, y + 143, 58, 37, val - 1);
        select(ui, m, index, left + 58, y + 143, 58, 37, val + 1);
    }
    strip(g, x + 4, y + 186, 177, "OUTPUT CH 1");
    strip(g, x + 184, y + 186, 176, "OUTPUT CH 2");
    for ([_]usize{ 30, 31, 28, 29, 32, 33 }, 0..) |k, j| knob(ui, s, m, k, x + 34 + 60 * num(j), y + 203, 60);
}
pub fn draw(ui: *Ui, s: *const Session, m: *const Module, x: i32, y: i32, w: i32) void {
    const g = &ui.screen;
    g.rect(x + 1, y + 23, w - 2, 356, 0x502c17);
    for (0..5) |i| g.frame(x + 3 + num(i), y + 24 + num(i), w - 6 - 2 * num(i), 354 - 2 * num(i), ([_]u32{ 0x703c1c, 0x8c4d22, 0x955829, 0x80461d, 0x77431d })[i]);
    g.rect(x + 13, y + 31, w - 26, 338, paper);
    for ([_]i32{ 655, 1050 }) |j| g.rect(x + j, y + 31, 2, 338, black);
    for (0..4) |row| {
        const top = y + 32 + 59 * num(row);
        if (row != 0) g.rect(x + 14, top - 1, 641, 1, black);
        g.rect(x + 334, top, 2, 58, black);
        if (row == 0) g.rect(x + 414, top, 1, 58, black);
        if (row == 2) g.rect(x + 494, top, 1, 58, black);
        for (0..8) |col| {
            const k = if (row == 3) 24 + col else if (col < 4) row * 4 + col else 8 + row * 4 + col;
            if (k >= 28) continue;
            knob(ui, s, m, k, x + 54 + num(col) * 80, top, 78);
        }
    }
    strip(g, x + 340, y + 212, 309, "F O N S 4    /    P I N S");
    g.center(.small, x + 495, y + 243, black, "VOLTAGE CONTROLLED STUDIO", 2);
    g.rect(x + 14, y + 267, 641, 1, black);
    for (0..6) |j| knob(ui, s, m, 38 + j, x + 337 + num(j) * 57, y + 277, 56);
    strip(g, x + 313, y + 342, 337, "OSCILLATOR TRIM     /     CIRCUIT");
    strip(g, x + 20, y + 320, 276, "KEYBOARD   /   EXTERNAL INPUTS");
    g.center(.small, x + 158, y + 350, black, "0.32 V PER OCTAVE", 2);
    matrix(ui, m, x + 658, y + 31);
    performance(ui, s, m, x + 1057, y + 34);
}
pub fn jack(ui: *Ui, m: *const Module, j: Ui.Jack, at: [2]i32, name: []const u8, fits: bool) void {
    const g = &ui.screen;
    _ = m;
    const x = px(at[0]);
    const y = px(at[1]);
    g.disc(x, y, 23, if (fits) 0x56fc89 else black, 1);
    g.disc(x, y, 19, 0x747578, 1);
    g.disc(x, y, 13, 0xbebebc, 1);
    g.disc(x, y, 10, 0x0a0a0b, 1);
    g.center(.small, at[0], at[1] + 18, black, name, 0);
    ui.hit(at[0] - 25, at[1] - 14, 50, 42, .{ .jack = j });
}
