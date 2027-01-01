//! Full instrument panels. Only the open editor ID is kept in UI state.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const voice = @import("../voice.zig");
const Module = @import("../../rack/module.zig");
const Screen = @import("../screen.zig");
const panel = @import("panel.zig");
const print = @import("style.zig").print;
const Op = enum { open, close, program, note };
pub const Action = struct { id: u32, op: Op, value: usize = 0 };
fn act(m: *const Module, op: Op, n: usize) Ui.Action {
    return .{ .poly_edit = .{ .id = m.id, .op = op, .value = n } };
}
pub fn close(ui: *Ui, s: *Session) void {
    ui.letGo(s);
    ui.poly_editor = null;
    ui.count = 0;
    ui.draw(s);
}
fn bank(kind: Module.Kind) [8]voice.Ready {
    var a: [8]voice.Ready = undefined;
    var n: usize = 0;
    for (std.enums.values(voice.Ready)) |k| {
        if (voice.programRole(k) == null or voice.about(k).patch.parts[0].kind != kind) continue;
        a[n] = k;
        n += 1;
    }
    std.debug.assert(n == a.len);
    return a;
}
pub fn press(ui: *Ui, s: *Session, a: Action) void {
    const m = s.patch.find(a.id) orelse return;
    if (m.state != .poly_keys or ((ui.map.on or ui.view_locked) and a.op != .close)) return;
    switch (a.op) {
        .open => {
            if (s.stripOf(a.id)) |i| if (i < s.strips.items.len) ui.select(s, i);
            ui.focus = .{ .device = a.id };
            ui.poly_editor = a.id;
        },
        .close => close(ui, s),
        .note => {
            Ui.notes.hold(ui, s, @intCast(a.value), 103);
            ui.drag = .widget_preview;
        },
        .program => {
            const k = bank(m.kind)[a.value];
            const part = voice.about(k).patch.parts[0];
            s.history.mark(s) catch |err| return ui.say(err);
            for (m.about.params, 0..) |p, j| m.set(j, p.initial);
            for (part.set) |item| _ = m.setNamed(item[0], item[1]);
            if (s.stripOf(m.id)) |i| if (i < s.strips.items.len) {
                var room: [Session.longest]u32 = undefined;
                const ids = s.instrument(i, &room);
                if (ids.len == 1 and ids[0] == m.id) s.strips.items[i].made = .{ .ready = k };
            };
            s.balance();
            ui.mark(s);
        },
    }
}
fn matches(m: *const Module, k: voice.Ready) bool {
    const part = voice.about(k).patch.parts[0];
    for (m.about.params, 0..) |p, i| {
        const v = for (part.set) |kv| {
            if (std.mem.eql(u8, p.name, kv[0])) break kv[1];
        } else p.initial;
        if (v != m.get(i)) return false;
    }
    return true;
}
const Paint = struct { wood: u32, metal: u32, face: u32, ink: u32, accent: u32, light: u32, cap: u32 };
pub fn paint(k: Module.Kind) Paint {
    return switch (k) {
        .leto => .{ .wood = 0x633425, .metal = 0x211c22, .face = 0x363038, .ink = 0xf1ddbf, .accent = 0xf19b58, .light = 0xffcd83, .cap = 0xd8c5ac },
        .ceres => .{ .wood = 0x172934, .metal = 0x0b141b, .face = 0x1d2e38, .ink = 0xc7dfe2, .accent = 0x69e2c6, .light = 0x9dffdb, .cap = 0x597581 },
        else => .{ .wood = 0x703823, .metal = 0x30251f, .face = 0xd2bf98, .ink = 0x2a211c, .accent = 0xe87036, .light = 0xffb15e, .cap = 0x362c25 },
    };
}
fn f(n: anytype) f32 {
    return @floatFromInt(n);
}
fn int(n: anytype) i32 {
    return @intCast(n);
}
fn half(n: i32) i32 {
    return @divTrunc(n, 2);
}
const black = 0x0e1012;
const ivory = 0xf1e8d2;
fn dial(g: *Screen, mid: i32, cy: i32, r: i32, t: f32, p: Paint, lit: bool) void {
    const x = f(2 * mid);
    const y = f(2 * cy);
    const radius = f(2 * r);
    for (0..21) |j| {
        const a = (f(j) / 20 - 0.5) * 4.9;
        const s = @sin(a);
        const b = -@cos(a);
        const hi = radius + @as(f32, if (j % 5 == 0) 12 else 8);
        g.line(x + (radius + 5) * s, y + (radius + 5) * b, x + hi * s, y + hi * b, if (j % 5 == 0) 3 else 2, if (lit and f(j) <= t * 20) p.light else p.ink);
    }
    g.disc(x + 3, y + 5, radius + 1, black, 0.45);
    g.disc(x, y, radius + 1, black, 1);
    g.disc(x, y - 1, radius - 2, 0x736e66, 1);
    g.disc(x, y + 1, radius - 3, 0x191a1c, 1);
    for (0..32) |j| {
        const theta = f(j) * std.math.tau / 32;
        const dx = @sin(theta);
        const dy = @cos(theta);
        g.line(x + radius * 0.75 * dx, y + radius * 0.75 * dy, x + radius * 0.9 * dx, y + radius * 0.9 * dy, 2, if (dy < 0) 0x49484a else 0x09090a);
    }
    g.disc(x, y, radius * 0.74, p.cap, 1);
    g.disc(x - 1, y - 2, radius * 0.68, ivory, 0.22);
    g.disc(x, y - 1, radius * 0.67, black, 0.2);
    const a = (t - 0.5) * 4.9;
    g.line(x + 0.21 * radius * @sin(a), y - 0.21 * radius * @cos(a), x + radius * @sin(a), y - radius * @cos(a), 4, if (p.cap == 0xd8c5ac) black else p.light);
}
fn slider(g: *Screen, x: i32, y: i32, r: i32, t: f32, p: Paint) void {
    g.rect(x - 3, y - r, 6, 2 * r, black);
    for (0..9) |j| {
        const h = y - r + @divTrunc(int(j) * r, 4);
        g.rect(x - 15, h, if (j % 2 == 0) 8 else 4, 1, p.ink);
        g.rect(x + 8, h, if (j % 2 == 0) 8 else 4, 1, p.ink);
    }
    const h = y + r - @as(i32, @intFromFloat(f(2 * r) * t));
    g.rect(x - 12, h - 5, 25, 14, black);
    g.rect(x - 11, h - 5, 22, 11, 0x4a443c);
    g.rect(x - 11, h - 5, 22, 1, 0xa59481);
    g.rect(x - 11, h, 22, 2, p.light);
}
fn control(ui: *Ui, s: *const Session, m: *const Module, p: Paint, j: usize, x: i32, y: i32, w: i32, h: i32) void {
    const param = &m.about.params[j];
    const setting = Ui.Setting{ .id = m.id, .index = j };
    const g = &ui.screen;
    const mid = x + half(w);
    const cy = y + half(h);
    const t = std.math.clamp(m.shareAt(j, m.heard(j)), 0, 1);
    const r = std.math.clamp(half(h - 44), 12, 28);
    g.center(.small, mid, y + 9, p.ink, param.name, 0);
    panel.dot(ui, s, m, j, x + 4, y + 6);
    if (param.labels) |labels| {
        const n: usize = @intCast(m.nearest(j));
        g.rect(x + 4, cy - 12, w - 8, 24, black);
        g.frame(x + 4, cy - 12, w - 8, 24, 0x655d52);
        g.center(.body, mid, cy, p.light, labels[n], 0);
        const step = @divTrunc(w - 16, int(labels.len));
        for (labels, 0..) |_, k| g.rect(x + 8 + step * int(k), cy + 15, step - 2, 3, if (n == k) p.accent else 0x605c58);
        for (0..2) |i| ui.hit(x + int(i) * half(w), y, half(w), h, .{ .choice = .{ .setting = setting, .by = if (i == 0) -1 else 1 } });
    } else {
        const env = (j >= 29 and j <= 32) or (j >= 36 and j <= 39);
        if ((m.kind == .traveler and (env or j >= 54)) or (m.kind == .ceres and j >= 12 and j <= 23)) slider(g, mid, cy, r, t, p) else dial(g, mid, cy, r, t, p, m.kind == .ceres);
        var buf: [16]u8 = undefined;
        g.center(.small, mid, y + h - 8, if (m.kind == .traveler) 0x843615 else p.light, panel.shown(param, m.nearest(j), &buf), 0);
        ui.hit(x, y, w, h, .{ .knob = setting });
    }
}
fn keyboard(ui: *Ui, m: *const Module, p: Paint, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    var held: [128]bool = @splat(false);
    const display = m.state.poly_keys.display.load(.monotonic);
    for (0..8) |i| {
        const key: u8 = @truncate(display >> @intCast(i * 8));
        if (key > 0) held[key - 1] = true;
    }
    const white = [_]usize{ 0, 2, 4, 5, 7, 9, 11 };
    const count = 28;
    const size = @divTrunc(w, count);
    const left = x + half(w - count * size);
    g.rect(left - 3, y - 4, count * size + 5, h + 6, black);
    g.rect(left, y - 3, count * size, 3, 0x9f382a);
    for (0..2) |dark| for (0..count) |j| {
        if (dark == 1 and (j % 7 == 2 or j % 7 == 6)) continue;
        const n = 36 + j / 7 * 12 + white[j % 7] + dark;
        const a = left + int(j) * size + if (dark == 0) 0 else @divTrunc(size * 2, 3);
        const kw = if (dark == 0) size - 1 else @divTrunc(size * 2, 3);
        const kh = if (dark == 0) h else @divTrunc(h * 3, 5);
        const on = held[n] or ui.roll.held == @as(u7, @intCast(n));
        g.rect(a, y, kw, kh, if (on) p.accent else if (dark == 1) black else ivory);
        g.tint(a, y, kw, 6, black, 55);
        g.rect(a, y + kh - 4, kw, 4, if (dark == 0) 0xafa796 else 0x090909);
        if (dark == 1) g.rect(a + 2, y + 2, kw - 4, kh - 9, if (on) p.light else 0x333437);
        if (n % 12 == 0) {
            var b: [12]u8 = undefined;
            g.center(.small, a + half(kw), y + kh - 14, 0x62584c, print(&b, "C{d}", .{n / 12 - 1}), 0);
        }
        ui.hit(a, y, kw, kh, act(m, .note, n));
    };
}
// Two normalized ADSR plots show the relative shape as the knobs turn.
fn contour(g: *Screen, m: *const Module, x: i32, y: i32, w: i32, index: usize, label: []const u8, tint: u32) void {
    g.rect(x, y, w, 34, black);
    g.text(.small, x + 5, y + 11, tint, label);
    const a = @sqrt(m.heard(index));
    const d = @sqrt(m.heard(index + 1));
    const sustain = m.heard(index + 2) * 0.01;
    const r = @sqrt(m.heard(index + 3));
    const scale = f(2 * (w - 39)) / (a + d + r + 22);
    const x0 = f(2 * x + 62);
    const floor = f(2 * y + 58);
    const points = [_]f32{ x0, x0 + a * scale, x0 + (a + d) * scale, x0 + (a + d + 22) * scale, f((x + w) * 2 - 16) };
    const levels = [_]f32{ 0, 1, sustain, sustain, 0 };
    for (0..4) |i| {
        g.line(points[i], floor - levels[i] * 46, points[i + 1], floor - levels[i + 1] * 46, 2.5, tint);
        g.disc(points[i + 1], floor - levels[i + 1] * 46, 3, tint, 1);
    }
}
pub fn draw(ui: *Ui, s: *const Session, m: *const Module) void {
    const g = &ui.screen;
    g.ink = null;
    const p = paint(m.kind);
    g.rect(0, 0, g.w, g.h, 0x0e1014);
    const w = @min(g.w, 1610);
    const h = @min(g.h, 1000);
    const x = half(g.w - w);
    const y = half(g.h - h);
    g.rect(x, y, w, h, p.metal);
    for ([_]i32{ x + 3, x + w - 19 }) |left| {
        g.rect(left, y + 2, 16, h - 4, p.wood);
        for (0..7) |i| g.tint(left + 1 + 2 * int(i), y + 3, 1, h - 6, if (i % 2 == 0) ivory else black, @intCast(9 + i * 3));
        for ([_]i32{ y + 17, y + h - 17 }) |b| {
            g.disc(f(2 * left + 16), f(2 * b), 9, 0x958877, 1);
            g.rect(left + 5, b, 6, 1, black);
        }
    }
    const a = x + 26;
    const area = w - 52;
    g.text(.stage, a + 7, y + 5, ivory, m.about.name);
    const desc = switch (m.kind) {
        .leto => "TOUCH  /  ANALOG",
        .ceres => "DCO  +  VCO",
        else => "COUNTER  /  ORCHESTRA",
    };
    g.text(.small, a + 253, y + 19, p.light, desc);
    const names = bank(m.kind);
    var current: ?usize = null;
    for (names, 0..) |k, i| if (matches(m, k)) {
        current = i;
        break;
    };
    const display = a + area - 400;
    const held = m.state.poly_keys.display.load(.monotonic);
    const lamps = a + 404;
    for (0..8) |i| {
        const b = lamps + int(i) * 15;
        const on = (held >> @intCast(i * 8)) & 255 != 0;
        g.disc(f(2 * b), f(2 * y + 45), 10, black, 1);
        g.disc(f(2 * b), f(2 * y + 45), 6, if (on) p.light else 0x51443d, 1);
        if (on) g.disc(f(2 * b), f(2 * y + 45), 14, p.light, 0.2);
    }
    if (display - lamps > 340) {
        const size = half(display - lamps - 136);
        contour(g, m, lamps + 120, y + 6, size - 6, 29, "VCF", p.light);
        contour(g, m, lamps + 120 + size, y + 6, size - 6, 36, "VCA", p.light);
    }
    g.rect(display, y + 7, 255, 32, black);
    g.frame(display, y + 7, 255, 32, 0x665949);
    g.text(.value, display + 12, y + 15, p.light, if (current) |i| voice.about(names[i]).name else "EDITED");
    g.text(.small, display + 195, y + 17, ivory, if (current) |i| voice.about(names[i]).what else "USER");
    g.rect(a + area - 128, y + 7, 126, 32, p.accent);
    g.center(.body, a + area - 65, y + 23, black, "CLOSE   ESC", 0);
    ui.hit(a + area - 128, y + 7, 126, 32, act(m, .close, 0));
    for (names, 0..) |k, j| {
        const left = a + @divTrunc(int(j) * area, 8);
        const width = @divTrunc(area, 8) - 3;
        const name = voice.about(k).name;
        const active = current == j;
        g.rect(left, y + 46, width, 26, if (active) p.accent else 0x100f12);
        g.rect(left + 1, y + 47, width - 2, 1, if (active) ivory else 0x52494a);
        g.center(.small, left + half(width), y + 59, if (active) black else ivory, name[(std.mem.findScalar(u8, name, ' ') orelse 0) + 1 ..], 0);
        ui.hit(left, y + 46, width, 26, act(m, .program, j));
    }
    const rows = @divExact(int(m.about.params.len), 12);
    const key_h = std.math.clamp(@divTrunc(h, 8), 65, 120);
    const row_h = @divTrunc(h - key_h - 95, rows);
    const titles = [_][]const u8{ "VOICE ASSIGNMENT", "TUNING  /  CHORD", "OSCILLATOR I", "OSCILLATOR II  /  MIX", "FILTER", "CONTOUR  /  TOUCH", "AMPLIFIER  /  LFO", "ENSEMBLE  /  ARP", "DUAL FILTER ROUTING", "ORCHESTRA" };
    for (0..@intCast(rows * 2)) |i| {
        const left = a + int(i % 2) * half(area);
        const top = y + 79 + int(i / 2) * row_h;
        const width = half(area) - 4;
        g.rect(left, top, width, row_h - 4, p.face);
        for (0..8) |band| {
            const yy = top + 16 + @divTrunc(int(band) * (row_h - 20), 8);
            g.tint(left, yy, width, @divTrunc(row_h - 20, 8) + 1, black, @intCast(4 * band));
        }
        g.tint(left, top + 16, width, 1, ivory, 65);
        g.rect(left, top, width, 16, if (m.kind == .traveler) 0x573627 else 0x14171c);
        g.rect(left, top, 6, 16, p.accent);
        g.text(.small, left + 12, top + 2, p.light, titles[i]);
        for (0..6) |j| {
            const xx = left + @divTrunc(int(j) * width, 6);
            const next = left + @divTrunc(int(j + 1) * width, 6);
            if (j != 0) g.tint(xx, top + 20, 1, row_h - 30, black, 50);
            control(ui, s, m, p, 6 * i + j, xx + 1, top + 16, next - xx - 2, row_h - 20);
        }
    }
    keyboard(ui, m, p, a, y + h - key_h - 6, area, key_h);
}

test "native poly expandable panels expose all controls and share changes at minimum size" {
    const t = try @import("tests.zig").Test.init();
    defer t.deinit();
    const eq = std.testing.expectEqual;
    t.ui.screen.resize(1000, 640);
    t.ui.low = false;
    t.ui.view = .rack;
    for ([_]Module.Kind{ .traveler, .leto, .ceres }) |kind| {
        const m = try t.s.load(0, .{ .kind = kind }, null);
        Ui.rack.reveal(t.ui, t.s, m.id);
        try t.click(act(m, .open, 0));
        try eq(m.id, t.ui.poly_editor.?);
        for (m.about.params, 0..) |p, i| {
            const setting = Ui.Setting{ .id = m.id, .index = i };
            _ = try t.spot(if (p.labels == null) .{ .knob = setting } else .{ .choice = .{ .setting = setting, .by = 1 } });
        }
        for (bank(kind), 0..) |k, i| {
            try t.click(act(m, .program, i));
            try std.testing.expect(matches(m, k));
            try eq(k, t.s.strip().made.?.ready);
        }
        const spot = try t.spot(act(m, .note, 61));
        t.ui.down(t.s, spot[0], spot[1], 1);
        try eq(61, t.ui.roll.held.?);
        t.ui.up(t.s, spot[0], spot[1]);
        try std.testing.expect(t.ui.roll.held == null);
        const knob = try t.spot(.{ .knob = .{ .id = m.id, .index = 5 } });
        t.drag(knob, .{ knob[0], knob[1] - 500 });
        try eq(100, m.get(5));
        try std.testing.expect(t.ui.key(t.s, 27, .{}));
        try std.testing.expect(t.ui.poly_editor == null);
        try eq(100, m.get(5));
        if (kind == .traveler) {
            try t.click(.{ .poly_page = .{ .id = m.id, .page = 4 } });
            _ = try t.spot(.{ .knob = .{ .id = m.id, .index = 56 } });
        }
        try t.click(act(m, .open, 0));
        try t.click(act(m, .close, 0));
        try std.testing.expect(t.ui.poly_editor == null);
    }
}
