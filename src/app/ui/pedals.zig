//! Die-cast stompboxes. The footswitch and the host power icon use the
//! same bypass action. All controls use the rack's original automation hits.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Screen = @import("../screen.zig");
const Module = @import("../../rack/module.zig");
const style = @import("style.zig");
const panel = @import("panel.zig");
const Self = @This();
const Modern = @import("modern_pedals.zig").Device;

pub const span = 310;
const black = 0x191715;
const ivory = 0xffefd1;
const nick = 0xc4b7a4;
modern: ?Modern = null,
mark: enum { sun, wave, peak, eclipse, ridge, bolt, bloom, echo },
case: u32,
plinth: u32,
stripe: [3]u32,
title: []const u8,
caption: []const u8,
pub fn forKind(kind: Module.Kind) ?Self {
    return switch (kind) {
        .fang_x => .{ .modern = .metal, .mark = .bolt, .case = 0x14151b, .plinth = black, .stripe = .{ 0xd9fa66, 0xe55c6a, 0x75f0d2 }, .title = "FANG X", .caption = "HIGH GAIN" },
        .cinder_x => .{ .modern = .drive, .mark = .bolt, .case = 0x13151a, .plinth = black, .stripe = .{ 0, 0, 0 }, .title = "CINDER X", .caption = "MULTISTAGE DRIVE" },
        .spiral_d2 => .{ .modern = .delay, .mark = .echo, .case = 0x13151a, .plinth = black, .stripe = .{ 0, 0, 0 }, .title = "SPIRAL D2", .caption = "DUAL DELAY" },
        .fuzz701 => .{ .mark = .sun, .case = 0x853922, .plinth = 0x301d1b, .stripe = .{ 0xe95b2d, 0xff9b33, 0xffdc76 }, .title = "FUZZ 701", .caption = "TRANSISTOR FUZZ" },
        .wah701 => .{ .mark = .wave, .case = 0x19504f, .plinth = 0x102c2e, .stripe = .{ 0x51aaa0, 0xcade79, 0xffbf56 }, .title = "WAH 701", .caption = "ENVELOPE WAH" },
        .boost701 => .{ .mark = .peak, .case = 0x73501d, .plinth = 0x2d2416, .stripe = .{ 0xf07035, 0xffbf34, 0xffe39d }, .title = "BOOST 701", .caption = "TREBLE BOOST" },
        .fuzz702 => .{ .mark = .eclipse, .case = 0x7f2c45, .plinth = 0x371724, .stripe = .{ 0xd55854, 0xff9669, 0xffdd93 }, .title = "FUZZ 702", .caption = "FEEDBACK PAIR" },
        .fuzz703 => .{ .mark = .ridge, .case = 0x354f31, .plinth = 0x18271b, .stripe = .{ 0x8faa56, 0xe9be52, 0xfde8ba }, .title = "FUZZ 703", .caption = "SUSTAIN FUZZ" },
        .drive701 => .{ .mark = .bolt, .case = 0x3d3a34, .plinth = 0x1d1d1a, .stripe = .{ 0xe45132, 0xf59933, 0xffda62 }, .title = "DRIVE 701", .caption = "HARD CLIP" },
        .vibe701 => .{ .mark = .bloom, .case = 0x523967, .plinth = 0x2a1a36, .stripe = .{ 0xb180df, 0xff958e, 0xffcc73 }, .title = "VIBE 701", .caption = "LAMP PHASER" },
        .chorus701 => .{ .mark = .echo, .case = 0x28507b, .plinth = 0x12243d, .stripe = .{ 0x65b1d7, 0x94dcd4, 0xfbeaaf }, .title = "CHORUS 701", .caption = "ANALOG CHORUS" },
        else => null,
    };
}

pub fn width(f: Self) i32 {
    return if (f.modern) |v| v.width() else span;
}
pub fn bay(f: Self) i32 {
    return if (f.modern != null) 360 else 180;
}
fn px(x: i32) f32 {
    return @floatFromInt(x * Screen.scale);
}
pub fn shell(f: Self, g: *Screen, x: i32, y: i32, w: i32, h: i32) void {
    if (f.modern) |v| return v.shell(g, x, y, w, h);
    g.rect(x + 1, y + 1, w - 2, h - 2, f.case);
    g.rect(x + 1, y + 1, w - 2, 20, f.plinth);
    g.rect(x + 1, y + 21, w - 2, 1, f.stripe[1]);
    g.rect(x + 1, y + 22, w - 2, 1, black);
    const edge = Screen.mix(f.case, ivory, 2, 10);
    g.rect(x + 1, y + 23, 2, h - 25, edge);
    g.rect(x + 3, y + 23, w - 6, 1, edge);
    g.rect(x + w - 3, y + 23, 2, h - 24, f.plinth);
    g.rect(x + 3, y + h - 3, w - 5, 2, f.plinth);
}

pub fn heading(f: Self, g: *Screen, x: i32, y: i32, w: i32, off: bool) void {
    if (f.modern) |v| return v.heading(g, x, y, w, off, f.title, f.caption);
    for (f.stripe, 0..) |ink, i| {
        const a = px(x + 6 + 5 * @as(i32, @intCast(i)));
        g.stroke(a, px(y + 16), a + 8, px(y + 6), 7, ink, 1, true);
    }
    g.spaced(.value, x + 26, y + 4, black, f.title, 2);
    g.spaced(.value, x + 26, y + 3, if (off) nick else ivory, f.title, 2);
    const caption_x = @max(108, 33 + Screen.measure(.value, f.title, 2));
    if (w > caption_x + 2 + Screen.measure(.small, f.caption, 1)) g.spaced(.small, x + caption_x, y + 5, f.stripe[2], f.caption, 1);
}

fn bolt(g: *Screen, x: i32, y: i32) void {
    const a = px(x);
    const b = px(y);
    g.disc(a, b + 1, 7, black, 1);
    g.disc(a, b, 5, nick, 1);
    g.line(a - 3, b - 2, a + 3, b + 2, 2, black);
}
fn jewel(g: *Screen, x: i32, y: i32, on: bool) void {
    const a = px(x);
    const b = px(y);
    g.disc(a, b, 12, black, 1);
    g.disc(a, b, 10, 0x9f8876, 1);
    g.disc(a, b, 8, if (on) 0xf83a16 else 0x541e14, 1);
    if (on) {
        g.glow(a, b, 26, 0xff4b1b, 0.65);
        g.disc(a - 2, b - 2, 4, 0xffd17a, 1);
    }
}
fn stomp(ui: *Ui, m: *const Module, x: i32, y: i32) void {
    const g = &ui.screen;
    const a = px(x);
    const b = px(y);
    g.disc(a + 2, b + 4, 35, black, 0.78);
    g.disc(a, b, 34, 0x62594e, 1);
    g.disc(a, b - 1, 32, ivory, 1);
    g.disc(a, b + 1, 30, 0x827f79, 1);
    g.disc(a, b, 26, black, 1);
    g.disc(a, b, 23, 0x6e6864, 1);
    g.disc(a, b - 3, 21, 0xe9e3d2, 1);
    g.disc(a, b - 1, 19, 0xb9b8b1, 1);
    g.disc(a, b - 3, 15, 0xdeddd4, 1);
    for (0..5) |i| {
        const dy = @as(i32, @intCast(i)) * 4 - 8;
        const dx: f32 = if (@abs(dy) == 8) 8 else 12;
        const line = b - 2 + @as(f32, @floatFromInt(dy));
        g.line(a - dx, line, a + dx, line, 1, 0xb5afa5);
    }
    ui.hit(x - 21, y - 21, 42, 42, .{ .power = m.id });
}
// Each pedal has its own screen-printed emblem at either rack size.
fn crest(f: Self, g: *Screen, x: i32, y: i32) void {
    const a = px(x);
    const b = px(y);
    switch (f.mark) {
        .peak, .ridge => for (f.stripe, 0..) |ink, i| {
            const k: f32 = @floatFromInt(i);
            const h = if (f.mark == .peak) 23 - k * 3 else 12 + k * 6;
            const mid = if (f.mark == .peak) a else a - 16 + 16 * k;
            const dx = if (f.mark == .peak) 25 - k * 8 else 14;
            const base = b + 17;
            const top = if (f.mark == .peak) b + 6 - k * 12 else base - h * 1.55;
            g.stroke(mid - dx, base, mid, top, 5, ink, 1, true);
            g.stroke(mid, top, mid + dx, base, 5, ink, 1, true);
        },
        .eclipse => {
            for (f.stripe, 0..) |ink, i| {
                const dx = @as(f32, @floatFromInt(i)) * 11;
                g.disc(a + dx - 12, b, 20, ink, 1);
                g.disc(a + dx - 6, b - 4, 17, f.plinth, 1);
            }
        },
        .echo => for (f.stripe, 0..) |ink, i| {
            const radius = 25 - 8 * @as(f32, @floatFromInt(i));
            g.disc(a, b, radius, ink, 1);
            g.disc(a, b, radius - 4, f.plinth, 1);
        },
        .bolt => for (f.stripe, 0..) |ink, i| {
            const dx = a + 14 * @as(f32, @floatFromInt(i)) - 14;
            g.stroke(dx + 8, b - 19, dx - 7, b + 1, 6, ink, 1, true);
            g.stroke(dx - 7, b + 1, dx + 7, b - 1, 6, ink, 1, true);
            g.stroke(dx + 7, b - 1, dx - 8, b + 19, 6, ink, 1, true);
        },
        .bloom => {
            for (0..10) |i| {
                const angle = @as(f32, @floatFromInt(i)) * 0.62831853;
                g.line(a, b, a + 22 * @cos(angle), b + 22 * @sin(angle), 8, f.stripe[i % 2]);
            }
            g.disc(a, b, 12, f.plinth, 1);
            g.disc(a, b, 8, f.stripe[2], 1);
        },
        .sun => {
            g.disc(a, b, 25, f.stripe[2], 1);
            g.rect(x - 14, y, 28, 14, f.plinth);
            for (0..3) |i| {
                const d: i32 = @intCast(i);
                g.rect(x - 15 + d * 3, y + d * 4, 30 - 6 * d, 3, f.stripe[2 - i]);
            }
        },
        .wave => {
            for (f.stripe, 0..) |ink, i| {
                const v = b + @as(f32, @floatFromInt(i)) * 10 - 10;
                for (0..16) |k| {
                    const t = @as(f32, @floatFromInt(k));
                    const x0 = a + 4 * t - 32;
                    g.stroke(x0, v - 11 * @sin(t * 0.3926991), x0 + 4, v - 11 * @sin((t + 1) * 0.3926991), 5, ink, 1, true);
                }
            }
        },
    }
}

pub fn wide(f: Self, ui: *Ui, s: *const Session, m: *const Module, x: i32, y: i32) void {
    if (f.modern) |v| return v.wide(ui, s, m, x, y);
    const g = &ui.screen;
    for (1..6) |i| panel.setting(ui, s, m, i, x + 50 * @as(i32, @intCast(i - 1)), y);
    panel.setting(ui, s, m, 0, x, y + 53);
    panel.setting(ui, s, m, 6, x + 100, y + 53);
    panel.setting(ui, s, m, 7, x + 150, y + 53);
    g.rect(x + 251, y + 3, 55, 99, f.plinth);
    for (f.stripe, 0..) |ink, i| g.rect(x + 251, y + 41 + @as(i32, @intCast(i)) * 4, 55, 3, ink);
    f.crest(g, x + 278, y + 21);
    stomp(ui, m, x + 278, y + 77);
    const on = !m.off.load(.monotonic);
    jewel(g, x + 225, y + 83, on);
    g.center(.small, x + 225, y + 62, ivory, if (on) "ON" else "BYPASS", 0);
}

pub fn plate(f: Self, ui: *Ui, s: *const Session, m: *const Module, x: i32, y: i32, w: i32) void {
    if (f.modern) |v| return v.plate(ui, s, m, x, y, w);
    const g = &ui.screen;
    const mid = x + @divTrunc(w, 2);
    for (1..7) |i| {
        const j: i32 = @intCast(i - 1);
        panel.setting(ui, s, m, i, mid - 80 + 55 * @mod(j, 3), y + 28 + 55 * @divTrunc(j, 3));
    }
    panel.setting(ui, s, m, 0, mid - 76, y + 138);
    panel.setting(ui, s, m, 7, mid + 30, y + 138);
    g.rect(x + 5, y + 193, w - 10, 72, f.plinth);
    for (f.stripe, 0..) |ink, i| g.rect(x + 5, y + 193 + @as(i32, @intCast(i)) * 4, w - 10, 3, ink);
    f.crest(g, mid - 55, y + 233);
    stomp(ui, m, mid, y + 234);
    const on = !m.off.load(.monotonic);
    jewel(g, mid + 54, y + 227, on);
    g.center(.small, mid + 54, y + 246, ivory, if (on) "ON" else "BYPASS", 1);
    g.rect(x + 5, y + 267, w - 10, 86, Screen.mix(f.case, f.plinth, 4, 10));
    g.center(.small, mid, y + 365, ivory, f.caption, 1);
    bolt(g, x + 10, y + 365);
    bolt(g, x + w - 10, y + 365);
}
pub fn foot(f: Self, g: *Screen, x: i32, y: i32, w: i32) void {
    if (f.modern) |v| return v.foot(g, x, y, w);
    g.rect(x + 4, y + 131, w - 8, 41, f.plinth);
    const mid = x + @divTrunc(w, 2) + 25;
    for (f.stripe, 0..) |ink, i| g.rect(mid - 78, y + 148 + 4 * @as(i32, @intCast(i)), 156, 3, ink);
    g.rect(mid - 33, y + 141, 66, 24, f.plinth);
    g.center(.small, mid, y + 153, ivory, "SERIES 70", 0);
}
pub fn select(f: Self, g: *Screen, x: i32, y: i32, label: []const u8, value: []const u8) void {
    if (f.modern) |v| return v.select(g, x, y, label, value);
    g.center(.small, x + 50, y + 7, ivory, label, 2);
    g.rect(x + 5, y + 17, 90, 26, black);
    g.rect(x + 7, y + 18, 86, 22, f.stripe[2]);
    g.center(.body, x + 50, y + 29, black, value, 0);
    for (0..4) |j| {
        const k: i32 = @intCast(j);
        g.rect(x + 11 + k, y + 29 - k, 1, 2 * k + 1, black);
        g.rect(x + 88 - k, y + 29 - k, 1, 2 * k + 1, black);
    }
}
pub fn control(f: Self, g: *Screen, x: i32, y: i32, label: []const u8, val: f32, turning: bool, main: bool) void {
    if (f.modern) |v| return v.control(g, x, y, label, val, turning);
    const a = px(x + 25);
    const b = px(y + 31);
    const ink = if (turning or main) f.stripe[2] else ivory;
    g.center(.small, x + 25, y + 7, ink, style.fit(label, 8), 0);
    for (0..11) |i| {
        const t: f32 = (@as(f32, @floatFromInt(i)) - 5) * 0.47;
        const dx = @sin(t);
        const dy = -@cos(t);
        const r: f32 = if (i % 5 == 0) 35 else 32;
        g.line(a + 28 * dx, b + 28 * dy, a + r * dx, b + r * dy, if (i % 5 == 0) 2.6 else 1.6, ivory);
    }
    g.disc(a + 1, b + 4, 26, black, 0.67);
    g.disc(a, b, 25, black, 1);
    g.disc(a, b - 2, 22, 0x554d44, 1);
    g.disc(a, b, 21, 0x24221e, 1);
    // Fluted skirt, cream insert and a long painted pointer.
    for (0..18) |i| {
        const t = @as(f32, @floatFromInt(i)) * (std.math.tau / 18.0);
        const dx = @sin(t);
        const dy = -@cos(t);
        g.line(a + 18 * dx, b + 18 * dy, a + 22 * dx, b + 22 * dy, 1.6, 0x605951);
    }
    g.disc(a, b - 1, 16, if (main) f.stripe[2] else 0xe7d7b9, 1);
    const angle = (std.math.clamp(val, 0, 1) - 0.5) * 4.7;
    const dx = @sin(angle);
    const dy = -@cos(angle);
    g.line(a + 4 * dx, b + 4 * dy, a + 15 * dx, b + 15 * dy, 3, black);
    g.line(a + 16 * dx, b + 16 * dy, a + 24 * dx, b + 24 * dy, 3, ink);
}
pub fn jack(f: Self, g: *Screen, at: [2]i32, name: []const u8, output: bool, fits: bool) void {
    if (f.modern) |v| return v.jack(g, at, name, output, fits);
    const x = px(at[0]);
    const y = px(at[1]);
    g.disc(x, y + 1, 20, black, 1);
    g.disc(x, y, 18, if (output) f.stripe[2] else ivory, 1);
    g.disc(x, y + 1, 15, 0x837d70, 1);
    g.disc(x, y, 12, nick, 1);
    g.disc(x, y, 10, black, 1);
    if (fits) g.glow(x, y, 23, 0xffcd62, 0.8);
    g.center(.small, at[0], at[1] + 17, ivory, name, 0);
}
