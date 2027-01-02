//! Bind the full panels to the same module IDs and parameter indices as the rack.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const voice = @import("../voice.zig");
const Module = @import("../../rack/module.zig");
const Screen = @import("../screen.zig");
const panel = @import("panel.zig");
const print = @import("style.zig").print;
const catalog = @import("../../instruments/poly/catalog.zig");
const style = @import("style.zig");
pub fn supports(k: Module.Kind) bool {
    return k == .voices or catalog.get(k) != null;
}
pub fn rail(k: Module.Kind) i32 {
    return switch (k) {
        .keys, .mallet, .helix_f8, .artemis, .octavia, .ceres, .leto, .traveler => 0,
        else => if (supports(k)) 78 else 0,
    };
}
pub fn mini(ui: *Ui, m: *const Module, x: i32, y: i32, lines: i32) i32 {
    const w = rail(m.kind);
    if (w == 0) return 0;
    const p = paint(m.kind);
    const g = &ui.screen;
    const h = lines * 50;
    g.rect(x, y, w - 4, h, p.metal);
    g.rect(x, y, w - 4, 23, p.accent);
    g.center(.small, x + 37, y + 12, black, "EXPAND", 0);
    ui.hit(x, y, w - 4, 23, act(m, .open, 0));
    const info = catalog.get(m.kind);
    g.center(.small, x + 37, y + 36, p.light, if (info) |a| a.voices else "RACK", 0);
    if (h >= 90) {
        g.center(.small, x + 37, y + 52, ivory, "VOICES", 0);
        for (0..8) |i| g.rect(x + 8 + int(i) * 8, y + 68, 4, 13, p.accent);
    }
    return w;
}
const Op = enum { open, close, program, note, page, part };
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
    if (!supports(m.kind) or ((ui.map.on or ui.view_locked) and a.op != .close)) return;
    switch (a.op) {
        .open => {
            if (s.stripOf(a.id)) |i| if (i < s.strips.items.len) ui.select(s, i);
            ui.focus = .{ .device = a.id };
            ui.poly_editor = a.id;
            ui.poly_bank = 0;
            ui.poly_part = 0;
        },
        .close => close(ui, s),
        .note => {
            Ui.notes.hold(ui, s, @intCast(a.value), 103);
            ui.drag = .widget_preview;
        },
        .page => ui.poly_bank = a.value,
        .part => {
            ui.poly_bank = 0;
            ui.poly_part = a.value;
        },
        .program => {
            if (m.state != .poly_keys or a.value >= 8) return;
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
        .keys => .{ .wood = 0x704531, .metal = 0x14252c, .face = 0x253f48, .ink = 0xf3e9d7, .accent = 0x87ddcb, .light = 0xa1f1de, .cap = 0xd8c5ac },
        .mallet => .{ .wood = 0x65311e, .metal = 0x21191d, .face = 0x392c30, .ink = 0xf2dcc0, .accent = 0xf2bc75, .light = 0xffd888, .cap = 0x995039 },
        .leto => .{ .wood = 0x633425, .metal = 0x211c22, .face = 0x48352e, .ink = 0xf1ddbf, .accent = 0xf19b58, .light = 0xffcd83, .cap = 0xd8c5ac },
        .ceres => .{ .wood = 0x172934, .metal = 0x0b141b, .face = 0x1d2e38, .ink = 0xc7dfe2, .accent = 0x69e2c6, .light = 0x9dffdb, .cap = 0x597581 },
        .helix_f8 => .{ .wood = 0x393447, .metal = 0x161927, .face = 0x15232b, .ink = 0xf0edda, .accent = 0xaef588, .light = 0x9fe5fc, .cap = 0x7673a0 },
        .artemis => .{ .wood = 0x373546, .metal = 0x171726, .face = 0x33254a, .ink = 0xe6e7ff, .accent = 0x9fbaff, .light = 0x86fbe9, .cap = 0x7979a3 },
        .octavia => .{ .wood = 0x59423c, .metal = 0x151821, .face = 0x323644, .ink = 0xf6ecdc, .accent = 0xff8068, .light = 0xffad80, .cap = 0xa29c90 },
        else => if (k != .traveler) blk: {
            const tint = if (catalog.get(k)) |c| c.accent else 0xf3bc74;
            break :blk .{ .wood = 0x53372b, .metal = 0x16191e, .face = 0x24282c + ((tint >> 4) & 0x0f0f0f), .ink = 0xf3ede3, .accent = tint, .light = tint, .cap = 0xaaa293 };
        } else .{ .wood = 0x703823, .metal = 0x30251f, .face = 0xd2bf98, .ink = 0x2a211c, .accent = 0xe87036, .light = 0xffb15e, .cap = 0x362c25 },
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
/// A seven-note keybed or a set of graduated bars, engraved on both panels.
pub fn emblem(g: *Screen, k: Module.Kind, x: i32, y: i32, scale: i32, ink: u32, back: u32) void {
    for (0..7) |i| {
        const a = x + 4 * int(i) * scale;
        if (k == .mallet) {
            g.rect(a, y + half(int(i) * scale), 3 * scale, (13 - int(i)) * scale, ink);
            g.rect(a + scale, y + 5 * scale, scale, scale, back);
        } else {
            g.rect(a, y, 3 * scale, 13 * scale, ink);
        }
    }
    if (k == .keys) for ([_]i32{ 1, 2, 4, 5, 6 }) |i| {
        g.rect(x + (4 * i - 2) * scale, y, 3 * scale, 7 * scale, back);
    };
}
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
// Display physical units without changing the stored automation values.
fn struckValue(k: Module.Kind, j: usize, v: i32, buf: *[16]u8) []const u8 {
    if (j == 40) return print(buf, "{d:.1} Hz", .{@as(f32, @floatFromInt(v)) * 0.1});
    const unit: []const u8 = switch (j) {
        3, 29, 30, 32, 36, 37, 39 => " ms",
        8, 9, 10 => " st",
        24 => " Hz",
        15, 17 => if (k == .mallet) " Hz" else "",
        19, 20, 21, 52 => if (k == .mallet) " ms" else "",
        49, 50 => if (k == .keys) ":1" else "",
        51 => if (k == .mallet) " st" else "",
        55 => if (k == .keys) " ct" else "",
        else => "",
    };
    return print(buf, "{d}{s}", .{ v, unit });
}
pub fn ratioLabel(j: usize, value: i32, buf: *[16]u8) ?[]const u8 {
    if (j % 2 != 0 or !((j >= 18 and j <= 22) or (j >= 48 and j <= 56))) return null;
    return if (value < 0) print(buf, "{d} Hz", .{-value}) else print(buf, "{d:.2}x", .{@as(f32, @floatFromInt(value)) * 0.01});
}
fn control(ui: *Ui, s: *const Session, m: *const Module, p: Paint, j: usize, x: i32, y: i32, w: i32, h: i32) void {
    const param = &m.about.params[j];
    const setting = Ui.Setting{ .id = m.id, .index = j };
    const g = &ui.screen;
    const mid = x + half(w);
    const cy = y + half(h);
    const t = if (param.min == param.max) 0 else std.math.clamp(m.shareAt(j, m.heard(j)), 0, 1);
    const r = std.math.clamp(half(h - 44), 12, 28);
    g.center(.small, mid, y + 9, p.ink, style.fit(param.name, @intCast(@max(1, @divTrunc(w - 6, 7)))), 0);
    panel.dot(ui, s, m, j, x + 4, y + 6);
    if (param.labels) |labels| {
        const n: usize = @intCast(m.nearest(j));
        g.rect(x + 4, cy - 12, w - 8, 24, black);
        g.frame(x + 4, cy - 12, w - 8, 24, 0x655d52);
        const large = m.state == .poly_keys and Screen.measure(.body, labels[n], 0) <= w - 12;
        g.center(if (large) .body else .small, mid, cy, p.light, style.fit(labels[n], style.small(w - 12)), 0);
        const step = @divTrunc(w - 16, int(labels.len));
        if (step > 2) for (labels, 0..) |_, k| g.rect(x + 8 + step * int(k), cy + 15, step - 2, 3, if (n == k) p.accent else 0x605c58);
        for (0..2) |i| ui.hit(x + int(i) * half(w), y, half(w), h, .{ .choice = .{ .setting = setting, .by = if (i == 0) -1 else 1 } });
    } else {
        const env = (j >= 29 and j <= 32) or (j >= 36 and j <= 39);
        const slide = switch (m.kind) {
            .keys => env or (j >= 49 and j <= 54),
            .mallet => env or j == 19 or j == 20 or j == 21 or j == 52,
            .helix_f8 => env or j == 14 or j == 15 or ((j >= 18 and j <= 23 or j >= 48 and j <= 57) and j % 2 == 1),
            .artemis => env or j == 14 or j == 15 or (j >= 48 and j % 3 == 2),
            .octavia => env or j >= 12 and j < 24,
            .traveler => env or j >= 54,
            .ceres => j >= 12 and j <= 23,
            .leto => env,
            else => false,
        };
        if (m.kind == .traveler and j >= 54) {
            // Six organ stops with long, numbered tabs.
            const stop = cy + r - @as(i32, @intFromFloat(2 * f(r) * t));
            g.rect(mid - 6, cy - r, 12, 2 * r, black);
            for (0..9) |n| g.rect(mid + 10, cy + r - @divTrunc(int(n) * r, 4), if (n % 2 == 0) 8 else 4, 1, p.ink);
            const tab: u32 = switch (j) {
                54, 55 => 0xffefd0,
                56, 57 => 0xd46c32,
                else => 0x65493b,
            };
            g.rect(mid - 16, stop - 7, 32, 17, black);
            g.rect(mid - 15, stop - 6, 30, 13, tab);
            g.rect(mid - 15, stop - 6, 30, 2, ivory);
            g.rect(mid - 10, stop + 2, 20, 1, black);
        } else if (m.kind == .ceres and slide) {
            for (0..11) |n| {
                const yy = cy + r - @divTrunc(int(n) * r, 5);
                const on = f(n) <= t * 10;
                g.rect(mid - 14, yy - 1, 28, 3, if (on) p.light else p.metal);
            }
        } else if (slide) slider(g, mid, cy, r, t, p) else instrumentDial(g, m.kind, mid, cy, r, t, p);
        var buf: [16]u8 = undefined;
        const value = if (m.kind == .helix_f8) ratioLabel(j, m.nearest(j), &buf) orelse struckValue(m.kind, j, m.nearest(j), &buf) else if (m.kind == .keys or m.kind == .mallet) struckValue(m.kind, j, m.nearest(j), &buf) else panel.shown(param, m.nearest(j), &buf);
        g.center(.small, mid, y + h - 8, if (m.kind == .traveler) 0x843615 else p.light, value, 0);
        ui.hit(x, y, w, h, .{ .knob = setting });
    }
}
fn keyboard(ui: *Ui, m: *const Module, p: Paint, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    var held: [128]bool = @splat(false);
    if (m.state == .poly_keys) for ([_]u64{ m.state.poly_keys.display.load(.monotonic), m.state.poly_keys.upper.load(.monotonic) }) |display| for (0..8) |i| {
        const key: u8 = @truncate(display >> @intCast(i * 8));
        if (key > 0) held[key - 1] = true;
    };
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
        if (m.kind == .mallet) {
            // Staggered bars. Keep the same MIDI ranges and hit priority as a keyboard.
            const top = y + if (dark == 0) half(h) else @as(i32, 0);
            const bottom = y + kh - 1;
            const bar = if (on) p.light else if (dark == 1) @as(u32, 0x9b4f35) else 0xd5945f;
            g.rect(a, top, kw, bottom - top, black);
            g.rect(a + 1, top + 1, kw - 2, bottom - top - 2, bar);
            g.tint(a + 2, top + 2, 2, bottom - top - 4, ivory, 90);
            g.tint(a + kw - 4, top + 2, 3, bottom - top - 4, black, 65);
            g.tint(a + 1, bottom - 4, kw - 2, 3, black, 90);
            g.disc(f(2 * a + kw), f(2 * top + 14), 3, p.wood, 1);
        } else {
            g.rect(a, y, kw, kh, if (on) p.accent else if (dark == 1) black else ivory);
            g.tint(a, y, kw, 6, black, 55);
            g.rect(a, y + kh - 4, kw, 4, if (dark == 0) 0xafa796 else 0x090909);
            if (dark == 1) g.rect(a + 2, y + 2, kw - 4, kh - 9, if (on) p.light else 0x333437);
        }
        if (n % 12 == 0) {
            var b: [12]u8 = undefined;
            g.center(.small, a + half(kw), y + kh - 14, if (m.kind == .mallet) black else 0x62584c, print(&b, "C{d}", .{n / 12 - 1}), 0);
        }
        const offset = if (m.kind == .mallet and dark == 0) half(h) else 0;
        ui.hit(a, y + offset, kw, kh - offset, act(m, .note, n));
    };
}
// Group signal paths on the full panels without changing preset or automation indices.
const Section = struct {
    title: []const u8,
    params: []const usize,
    source: enum { always, fm, analog, filter } = .always,
    strike: ?usize = null,
};
const piano_sections = [_][]const Section{
    &.{
        .{ .title = "HAMMER ACTION", .params = &.{ 2, 12, 13, 23 }, .strike = 13 },
        .{ .title = "STRINGS", .params = &.{ 14, 15, 16, 17 } },
        .{ .title = "PICKUP  /  MECHANICS", .params = &.{ 18, 19, 20, 21, 22 } },
    },
    &.{
        .{ .title = "FM DX   /   BODY + BELL", .params = &.{ 49, 51, 50, 52, 53, 54, 55, 56 }, .source = .fm },
        .{ .title = "ANALOG   /   PULSE", .params = &.{ 57, 58, 59 }, .source = .analog },
    },
};
const resonators = [_][]const Section{
    &.{
        .{ .title = "RESONATOR A", .params = &.{ 2, 21, 22, 23, 49 }, .strike = 23 },
        .{ .title = "RESONATOR B", .params = &.{ 50, 52, 53, 54, 55, 51 }, .strike = 54 },
    },
    &.{
        .{ .title = "MALLET", .params = &.{ 12, 13, 14, 15 } },
        .{ .title = "BRUSH  /  NOISE", .params = &.{ 16, 17, 18, 19, 20 } },
        .{ .title = "COUPLING", .params = &.{ 56, 57, 58, 59 } },
    },
};
const performance = [_][]const Section{
    &.{
        .{ .title = "FILTER", .params = &.{ 48, 24, 25, 26, 27, 28 }, .source = .filter },
        .{ .title = "FILTER CONTOUR", .params = &.{ 29, 30, 31, 32 }, .source = .filter },
        .{ .title = "TOUCH", .params = &.{ 33, 34 } },
    },
    &.{
        .{ .title = "AMPLIFIER", .params = &.{ 36, 37, 38, 39 } },
        .{ .title = "MODULATION", .params = &.{ 40, 41, 35, 42 } },
        .{ .title = "ENSEMBLE  /  OUTPUT", .params = &.{ 43, 44, 45, 11 } },
    },
    &.{
        .{ .title = "VOICE ASSIGNMENT", .params = &.{ 0, 1, 3, 4 } },
        .{ .title = "TUNING  /  CHORD", .params = &.{ 5, 6, 7, 8, 9, 10 } },
        .{ .title = "ARPEGGIO", .params = &.{ 46, 47 } },
    },
};

// Each row follows a playable gesture. Parameter addresses stay in the engine.
fn group(title: []const u8, params: []const usize) Section {
    return .{ .title = title, .params = params };
}
const assign = &[_]Section{ group("PLAY", &.{ 0, 1, 2, 3, 4 }), group("UNISON", &.{ 5, 6, 7 }), group("CHORD", &.{ 8, 9, 10 }), group("OUT", &.{11}) };
const tone = &[_]Section{ group("FILTER", &.{ 24, 25, 26, 27, 28 }), group("CONTOUR", &.{ 29, 30, 31, 32 }), group("TOUCH", &.{ 33, 34, 35 }) };
const mod = &[_]Section{ group("AMPLIFIER", &.{ 36, 37, 38, 39 }), group("LFO", &.{ 40, 41, 42 }), group("ENSEMBLE", &.{ 43, 44, 45 }), group("ARP", &.{ 46, 47 }) };
const waves = &[_]Section{ group("OSCILLATOR I", &.{ 12, 13, 14, 15 }), group("OSCILLATOR II", &.{ 16, 17, 18, 19, 20, 21 }), group("MIX", &.{ 22, 23 }) };
const Layout = []const []const Section;
fn layout(k: Module.Kind) Layout {
    return switch (k) {
        .leto => comptime &.{ waves, tone, mod, assign },
        .ceres => comptime &.{ &.{ group("DCO BANK", &.{ 12, 13, 14, 15 }), group("VCO BANK", &.{ 16, 17, 18, 21 }), group("BEAT", &.{ 19, 20 }), group("HYBRID", &.{ 22, 23 }) }, &.{ group("TONE", &.{ 24, 25, 26, 27, 28 }), group("MOTION", &.{ 35, 40, 41, 42 }), group("CHORUS", &.{ 43, 44, 45 }) }, &.{ group("VCF", &.{ 29, 30, 31, 32 }), group("VCA", &.{ 36, 37, 38, 39 }), group("TOUCH", &.{ 33, 34 }), group("ARP", &.{ 46, 47 }) }, assign },
        .traveler => comptime &.{
            &.{ group("ORCHESTRA", &.{ 54, 55, 56, 57, 58, 59 }), group("DIVIDER", &.{ 48, 23 }), group("ENSEMBLE", &.{ 43, 44, 45, 11 }) },
            &.{ group("LOWER", &.{ 12, 13, 14, 15 }), group("UPPER", &.{ 16, 17, 18, 21 }), group("TUNING", &.{ 19, 20, 22, 35 }) },
            &.{ group("LOWER MANUAL", &.{ 49, 50, 51, 52, 53 }), group("UPPER FILTER", &.{ 24, 25, 26, 27, 28 }), group("TOUCH", &.{ 33, 34 }) },
            &.{ group("SWELL", &.{ 29, 30, 31, 32 }), group("AMPLIFIER", &.{ 36, 37, 38, 39 }), group("VIBRATO", &.{ 40, 41, 42 }) },
            &.{ group("REGISTRATION", &.{ 0, 1, 2, 3, 4 }), group("CHORD", &.{ 8, 9, 10 }), group("SPREAD", &.{ 5, 6, 7 }), group("ARP", &.{ 46, 47 }) },
        },
        .octavia => comptime &.{
            &.{ group("VCO A", &.{ 12, 13, 14, 15 }), group("SYNC", &.{ 48, 19, 20 }), group("VCO B", &.{ 16, 17, 18, 21 }), group("MIX", &.{ 22, 23 }) },
            &.{ group("STATE A", &.{ 52, 24, 25, 49 }), group("TOPOLOGY", &.{ 53, 54, 59 }), group("STATE B", &.{ 56, 55, 57, 58 }), group("SLEW", &.{ 50, 51 }) },
            &.{ group("TRACKING", &.{ 26, 27, 28 }), group("FILTER ENVELOPE", &.{ 29, 30, 31, 32 }), group("EXPRESSION", &.{ 33, 34, 35 }) },
            mod,
            assign,
        },
        .artemis => comptime &.{
            &.{ group("PHASE DISTORTION", &.{ 12, 13, 14, 15, 16, 17 }), group("CASCADE", &.{ 18, 19, 20, 21 }), group("DAC", &.{ 22, 23 }) },
            &.{ group("PAIR A", &.{ 48, 49, 50 }), group("PAIR B", &.{ 51, 52, 53 }), group("PAIR C", &.{ 54, 55, 56 }), group("PAIR D", &.{ 57, 58, 59 }) },
            tone,
            mod,
            assign,
        },
        .helix_f8 => comptime &.{
            &.{ group("GRAPH A", &.{ 12, 14, 15 }), group("GRAPH B", &.{ 13, 16, 17 }), group("PATCH", &.{ 58, 59 }) },
            &.{ group("A", &.{ 18, 19 }), group("B", &.{ 20, 21 }), group("C", &.{ 22, 23 }), group("D", &.{ 48, 49 }), group("E", &.{ 50, 51 }), group("F", &.{ 52, 53 }), group("G", &.{ 54, 55 }), group("H", &.{ 56, 57 }) },
            tone,
            mod,
            assign,
        },
        else => unreachable,
    };
}
const knobs = @import("theme/knobs.zig");
const kits = @import("theme/kit.zig");
fn instrumentDial(g: *Screen, k: Module.Kind, x: i32, y: i32, r: i32, v: f32, p: Paint) void {
    const hardware: struct { knobs.Knob, kits.Kit } = switch (k) {
        .leto => .{ .chicken, .fifties },
        .traveler => .{ .bakelite, .sixties },
        .artemis => .{ .halo, .synthwave },
        .octavia => .{ .skirt, .seventies },
        .helix_f8 => .{ .segment, .cyber },
        .ceres => .{ .knurl, .hifi },
        .keys => .{ .ivory, .console },
        .mallet => .{ .dome, .seventies },
        else => return dial(g, x, y, r, v, p, false),
    };
    const palette = kits.own(hardware[1]);
    if (r >= 22) for (0..13) |j| {
        const angle = (f(j) / 12 - 0.5) * 4.75;
        g.disc(f(2 * x) + 48 * @sin(angle), f(2 * y) - 48 * @cos(angle), if (j % 3 == 0) 2.5 else 1.4, if (f(j) <= 12 * v) p.accent else p.ink, 0.84);
    };
    knobs.draw(g, hardware[0], &palette, x, y, r < 15, 0, v, p.accent);
}
fn synthPanel(ui: *Ui, s: *const Session, m: *const Module, p: Paint, x: i32, y: i32, w: i32, rh: i32) void {
    const g = &ui.screen;
    const colors = [_]u32{ 0x6affe0, 0x80c5ff, 0xc29dff, 0xff94c4, 0xffad75, 0xffdd79, 0xc7fb7d, 0x68e8a0 };
    for (layout(m.kind), 0..) |sections, row| {
        const top = y + int(row) * rh;
        var count: i32 = 0;
        for (sections) |sec| count += int(sec.params.len);
        var at: i32 = 0;
        for (sections, 0..) |sec, index| {
            const left = x + @divTrunc(w * at, count);
            at += int(sec.params.len);
            const width = x + @divTrunc(w * at, count) - left - 4;
            const tint = switch (m.kind) {
                .artemis => colors[(index + row + 1) % 4],
                .helix_f8 => if (row == 1) colors[index] else p.accent,
                .traveler => if (row == 0) @as(u32, 0xffac54) else 0xf3d498,
                .octavia => if (index % 2 == 0) @as(u32, 0xff9068) else 0xb0d2f0,
                .ceres => if (row == 0) @as(u32, 0x83ffe1) else 0x91c7e8,
                else => p.accent,
            };
            var local = p;
            local.accent = tint;
            if (m.kind != .traveler) local.light = tint;
            const ribbon = m.kind == .octavia or m.kind == .helix_f8 and row == 1 or m.kind == .artemis and row == 1;
            const face = Screen.mix(p.face, tint, if (ribbon) 10 else 3, 100);
            g.rect(left, top, width, rh - 4, face);
            for (0..6) |i| g.tint(left, top + 16 + @divTrunc(int(i) * (rh - 20), 6), width, @divTrunc(rh - 20, 6) + 1, black, @intCast(i * 5));
            g.rect(left, top, width, 16, if (ribbon) tint else p.metal);
            if (!ribbon) g.rect(left, top + 13, width, 2, tint);
            const ink = if (ribbon) black else tint;
            g.spaced(.small, left + 7, top + 1, ink, sec.title, 1);
            if (m.kind == .helix_f8 and row == 0 and index < 2) {
                var buf: [80]u8 = undefined;
                const links = @import("../../instruments/poly/helix.zig").routing(&buf, @intCast(m.nearest(12 + index)), @intCast(m.nearest(58)), @intCast(m.nearest(59)), m.nearest(2) == 1);
                const skip: i32 = 72;
                g.text(.small, left + skip, top + 1, p.light, style.fit(links, style.small(width - skip - 5)));
            }
            if (m.kind == .helix_f8 and row == 1) {
                const level = sec.params[1];
                const amount = m.shareAt(level, m.heard(level));
                g.rect(left + 24, top + 5, width - 31, 5, Screen.mix(tint, black, 20, 100));
                g.rect(left + 24, top + 5, @intFromFloat(f(width - 31) * amount), 5, black);
            }
            for (sec.params, 0..) |j, b| {
                const a = left + @divTrunc(int(b) * width, int(sec.params.len));
                const end = left + @divTrunc(int(b + 1) * width, int(sec.params.len));
                if (b > 0) g.tint(a, top + 23, 1, rh - 34, black, 42);
                control(ui, s, m, local, j, a + 1, top + 16, end - a - 2, rh - 20);
            }
        }
    }
}

fn struckPanel(ui: *Ui, s: *const Session, m: *const Module, p: Paint, x: i32, y: i32, w: i32, row_h: i32) void {
    const g = &ui.screen;
    const rows = if (m.kind == .keys) piano_sections ++ performance else resonators ++ performance;
    for (rows, 0..) |sections, row| {
        const top = y + int(row) * row_h;
        var total: i32 = 0;
        for (sections) |section| total += int(section.params.len);
        var offset: i32 = 0;
        for (sections) |section| {
            const left = x + @divTrunc(offset * w, total);
            const count = int(section.params.len);
            offset += count;
            const width = x + @divTrunc(offset * w, total) - left - 4;
            const active = switch (section.source) {
                .always => true,
                .fm => m.nearest(2) == 5,
                .analog => m.nearest(2) == 6,
                .filter => m.nearest(48) != 0,
            };
            g.rect(left, top, width, row_h - 4, p.face);
            g.tint(left, top + 16, width, 1, ivory, 66);
            for (0..6) |band| {
                const yy = top + 17 + @divTrunc(int(band) * (row_h - 21), 6);
                g.tint(left, yy, width, @divTrunc(row_h - 21, 6) + 1, black, @intCast(6 * band));
            }
            const stripe = if (row == 0) p.accent else if (active) p.wood else black;
            const ink = if (row == 0) p.metal else if (active) ivory else p.ink;
            g.rect(left, top, width, 16, stripe);
            g.tint(left, top, width, 1, ivory, 46);
            g.spaced(.small, left + 9, top + 2, ink, section.title, 1);
            if (section.strike) |index| {
                // Physical strike position along the active string or bar.
                const size = @divTrunc(width, 3);
                const start = left + width - size - 12;
                const hit: i32 = @intFromFloat(f(size) * std.math.clamp(m.shareAt(index, m.heard(index)), 0, 1));
                g.rect(start, top + 7, size, 2, ink);
                g.rect(start + hit - 2, top + 3, 4, 10, ink);
            } else if (section.source != .always) {
                g.disc(f(2 * (left + width - 11)), f(2 * top + 16), 8, black, 1);
                g.disc(f(2 * (left + width - 11)), f(2 * top + 16), 5, if (active) p.light else 0x513f3c, 1);
            }
            for (section.params, 0..) |index, i| {
                const a = @divTrunc(int(i) * width, count);
                const b = @divTrunc(int(i + 1) * width, count);
                if (i != 0) g.tint(left + a, top + 21, 1, row_h - 30, black, 55);
                control(ui, s, m, p, index, left + a + 1, top + 16, b - a - 2, row_h - 20);
            }
        }
    }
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
    const title = if (m.kind == .voices) blk: {
        const i = s.stripOf(m.id) orelse break :blk m.about.name;
        if (i < s.strips.items.len) if (s.strips.items[i].made) |item| {
            if (item == .ready) break :blk voice.about(item.ready).name;
        };
        break :blk m.about.name;
    } else m.about.name;
    const struck = m.kind == .keys or m.kind == .mallet;
    if (struck) emblem(g, m.kind, a + 5, y + 10, 2, p.accent, p.metal);
    g.text(.stage, a + @as(i32, if (struck) 74 else 7), y + 5, ivory, style.fit(title, 18));
    if (m.state != .poly_keys) return expanded(ui, s, m, p, a, y, area, h);
    const desc = switch (m.kind) {
        .keys => "PIANO  /  FM  /  VA",
        .mallet => "DUAL RESONATORS",
        .helix_f8 => "FM  /  8 OPERATORS",
        .artemis => "PD  /  MATRIX",
        .octavia => "VCO  /  STATE",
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
    const upper = m.state.poly_keys.upper.load(.monotonic);
    for (0..@as(usize, if (m.about.params[0].max == 16) 16 else 8)) |i| {
        const b = lamps + int(i % 8) * 15;
        const on = ((if (i < 8) held else upper) >> @intCast(i % 8 * 8)) & 255 != 0;
        const led_y = 2 * y + if (m.about.params[0].max == 16) @as(i32, 32 + int(i / 8) * 28) else 45;
        g.disc(f(2 * b), f(led_y), 10, black, 1);
        g.disc(f(2 * b), f(led_y), 6, if (on) p.light else 0x51443d, 1);
        if (on) g.disc(f(2 * b), f(led_y), 14, p.light, 0.2);
    }
    if (display - lamps > 340) {
        const size = half(display - lamps - 136);
        contour(g, m, lamps + 120, y + 6, size - 6, 29, "VCF", p.light);
        contour(g, m, lamps + 120 + size, y + 6, size - 6, 36, "VCA", p.light);
    }
    g.rect(display, y + 7, 255, 32, black);
    g.frame(display, y + 7, 255, 32, 0x665949);
    g.text(.value, display + 12, y + 15, p.light, if (current) |i| voice.about(names[i]).name else "EDITED");
    const role = if (current) |i| voice.about(names[i]).what else "USER";
    g.text(.small, display + @min(195, 245 - Screen.measure(.small, role, 0)), y + 17, ivory, role);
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
    if (struck) {
        struckPanel(ui, s, m, p, a, y + 79, area, row_h);
        return keyboard(ui, m, p, a, y + h - key_h - 6, area, key_h);
    }
    synthPanel(ui, s, m, p, a, y + 79, area, row_h);
    keyboard(ui, m, p, a, y + h - key_h - 6, area, key_h);
}

test "native poly expandable panels expose all controls and share changes at minimum size" {
    const t = try @import("tests.zig").Test.init();
    defer t.deinit();
    const eq = std.testing.expectEqual;
    t.ui.screen.resize(1000, 640);
    t.ui.low = false;
    t.ui.view = .rack;
    for ([_]Module.Kind{ .keys, .mallet, .helix_f8, .artemis, .octavia, .traveler, .leto, .ceres }) |kind| {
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
        if (kind == .traveler or kind == .keys or kind == .mallet or kind == .helix_f8) {
            try t.click(.{ .poly_page = .{ .id = m.id, .page = 4 } });
            _ = try t.spot(.{ .knob = .{ .id = m.id, .index = if (kind == .mallet) 57 else 56 } });
        }
        try t.click(act(m, .open, 0));
        try t.click(act(m, .close, 0));
        try std.testing.expect(t.ui.poly_editor == null);
    }
}

// Existing engines retain their specialist rack panels. These pages bind
// directly to parameter indices, including controls outside the mini strip.
fn expanded(ui: *Ui, s: *const Session, root: *const Module, p: Paint, a: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    const card = catalog.get(root.kind);
    var ids: [Session.longest]u32 = undefined;
    const parts = if (root.kind == .voices) blk: {
        const i = s.stripOf(root.id) orelse break :blk &[_]u32{root.id};
        if (i < s.strips.items.len) break :blk s.instrument(i, &ids);
        break :blk &[_]u32{root.id};
    } else &[_]u32{root.id};
    const m = if (ui.poly_part < parts.len) s.patch.find(parts[ui.poly_part]) orelse root else root;
    var buf: [128]u8 = undefined;
    g.text(.small, a + 295, y + 14, p.light, if (card) |c| c.osc else print(&buf, "{d}/{d}   {s}", .{ ui.poly_part + 1, parts.len, m.about.name }));
    g.text(.small, a + 295, y + 30, ivory, if (card) |c| c.roles else style.fit(m.about.what, 44));
    g.rect(a + w - 128, y + 7, 126, 32, p.accent);
    g.center(.body, a + w - 65, y + 23, black, "CLOSE   ESC", 0);
    ui.hit(a + w - 128, y + 7, 126, 32, act(root, .close, 0));
    if (parts.len > 1) {
        const col = a + w - 340;
        for (0..2) |i| {
            const left = col + int(i) * 88;
            g.rect(left, y + 7, 84, 32, p.face);
            g.center(.small, left + 42, y + 23, p.light, if (i == 0) "< PART" else "PART >", 0);
            ui.hit(left, y + 7, 84, 32, act(root, .part, (ui.poly_part + if (i == 0) parts.len - 1 else 1) % parts.len));
        }
    } else if (card) |c| g.text(.body, a + w - 310, y + 14, p.light, print(&buf, "{s} VOICES", .{c.voices}));
    const per = 32;
    const n = m.about.params.len;
    const pages = @max(1, (n + per - 1) / per);
    const page = @min(ui.poly_bank, pages - 1);
    const first = page * per;
    const count = @min(per, n - first);
    for (0..pages) |i| {
        const width = @divTrunc(w, int(pages));
        const left = a + width * int(i);
        const label = if (n == 0) "ROUTING" else if (width < 88) print(&buf, "{d}", .{i + 1}) else print(&buf, "{d}   /   {s}", .{ i + 1, m.about.params[i * per].name });
        g.rect(left, y + 52, width - 3, 27, if (page == i) p.accent else p.face);
        g.center(.small, left + half(width), y + 65, if (page == i) black else ivory, style.fit(label, @intCast(@max(1, @divTrunc(width - 10, 7)))), 0);
        ui.hit(left, y + 52, width - 3, 27, act(root, .page, i));
    }
    const key_h = std.math.clamp(@divTrunc(h, 6), 80, 155);
    const bottom = y + h - key_h - 12;
    const rows = @max(1, (count + 7) / 8);
    const cols = @max(1, (count + rows - 1) / rows);
    const rh = @divTrunc(bottom - y - 123, int(rows));
    const cw = @divTrunc(w, int(cols));
    for (0..count) |i| {
        const x = a + int(i % cols) * cw;
        const top = y + 88 + int(i / cols) * rh;
        g.rect(x, top, cw - 3, rh - 4, p.face);
        g.tint(x, top, cw - 3, 2, p.light, if (i % 4 == 0) 200 else 60);
        const height = @min(143, rh - 10);
        control(ui, s, m, p, first + i, x + 2, top + half(rh - height), cw - 7, height);
    }
    if (pages > 4) g.text(.small, a + 6, bottom - 24, p.light, print(&buf, "PAGE {d}     {s}   /   {s}", .{ page + 1, m.about.params[first].name, m.about.params[first + count - 1].name })) else g.text(.small, a + 6, bottom - 24, p.light, if (card) |c| c.notes else "PART   /   Follow the signal through the rack with the part buttons.");
    g.text(.small, a + w - 150, bottom - 24, ivory, print(&buf, "{d} CONTROLS", .{n}));
    keyboard(ui, root, p, a, bottom + 6, w, key_h);
}

test "native poly catalog has both rack and expanded controls for every engine" {
    const t = try @import("tests.zig").Test.init();
    defer t.deinit();
    t.ui.screen.resize(1000, 640);
    t.ui.low = false;
    t.ui.view = .rack;
    for (std.enums.values(Module.Kind)) |kind| {
        try std.testing.expectEqual(Ui.Browser.shelfOf(kind) == .poly, catalog.get(kind) != null);
        if (catalog.get(kind) == null) continue;
        errdefer std.debug.print("panel {t}\n", .{kind});
        const m = try t.s.load(0, .{ .kind = kind }, null);
        if (m.state == .poly_keys) continue;
        Ui.rack.reveal(t.ui, t.s, m.id);
        try t.click(act(m, .open, 0));
        try std.testing.expectEqual(m.id, t.ui.poly_editor.?);
        for (0..(m.about.params.len + 31) / 32) |page| {
            try t.click(act(m, .page, page));
            t.ui.draw(t.s);
            for (page * 32..@min((page + 1) * 32, m.about.params.len)) |index| {
                const setting = Ui.Setting{ .id = m.id, .index = index };
                const action: Ui.Action = if (m.about.params[index].labels != null) .{ .choice = .{ .setting = setting, .by = 1 } } else .{ .knob = setting };
                for (t.ui.hits[0..t.ui.count]) |hit| {
                    if (std.meta.eql(hit.action, action)) break;
                } else return error.MissingControl;
            }
        }
        try t.click(act(m, .close, 0));
    }
}

test "native poly rack voice expansion follows the selected part of Delphi" {
    const t = try @import("tests.zig").Test.init();
    defer t.deinit();
    t.ui.screen.resize(1200, 740);
    t.ui.low = false;
    t.ui.view = .rack;
    _ = try t.s.load(0, .{ .ready = .delphi }, null);
    var ids: [Session.longest]u32 = undefined;
    const parts = t.s.instrument(0, &ids);
    const root = for (parts) |id| {
        const m = t.s.patch.find(id).?;
        if (m.kind == .voices) break m;
    } else return error.NoVoice;
    Ui.rack.reveal(t.ui, t.s, root.id);
    try t.click(act(root, .open, 0));
    try std.testing.expect(parts.len > 1);
    try t.click(act(root, .part, 1));
    try std.testing.expectEqual(1, t.ui.poly_part);
    const part = t.s.patch.find(parts[1]).?;
    const first = Ui.Setting{ .id = part.id, .index = 0 };
    _ = try t.spot(if (part.about.params[0].labels != null) .{ .choice = .{ .setting = first, .by = 1 } } else .{ .knob = first });
    try t.click(act(root, .close, 0));
}
