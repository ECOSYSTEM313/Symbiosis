//! S5.2. Controls and paint strokes target normal Morph knobs.
const std = @import("std");
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Hands = Session.Hands;
const Module = @import("../../rack/module.zig");
const Morph = Module.Cl1Morph;
const Screen = @import("../screen.zig");
const style = @import("style.zig");
const panel = @import("panel.zig");
const dial = @import("wave16_metal.zig").dial;
const Area = style.Area;
const print = style.print;
pub const width = 914;
pub const per_page = 12;
const pages = (Morph.params.len + per_page - 1) / per_page;
const ink = 0x0b1018;
const card = 0x151d29;
const edge = 0x2a3747;
const dim = 0x93a5bb;
const white = 0xe6eff8;
const mint = 0x5ce4c3;
const coral = 0xff9574;
const lilac = 0xb6a0ff;
const colors = [_]u32{ mint, coral };
const Op = enum { open, close, play, page, bank, paint, clear, vector };
pub const Action = struct { id: u32, what: Op, value: usize = 0 };
pub const Grip = struct { id: u32, layer: usize, area: Area, last: ?i32 = null, y: i32 = 0, held: u32 = 0 };
fn int(x: usize) i32 {
    return @intCast(x);
}
fn fl(x: anytype) f32 {
    return @floatFromInt(x);
}
fn div(x: i32, y: i32) i32 {
    return @divTrunc(x, y);
}
fn first(layer: usize) usize {
    return if (layer == 2) Morph.pad_first + 1 else Morph.first + layer * 32;
}
fn knob(m: *const Module, i: usize) Ui.Setting {
    return .{ .id = m.id, .index = i };
}
pub fn close(ui: *Ui, s: *Session) void {
    ui.letGo(s);
    ui.spectral = null;
    ui.count = 0;
    ui.draw(s);
}
fn indexOf(area: Area, x: i32) i32 {
    return std.math.clamp(div((x - area.x) * 32, @max(1, area.w)), 0, 31);
}
fn write(ui: *Ui, s: *Session, g: *Grip, i: usize, db: i32) void {
    const k = Hands.Knob{ .id = g.id, .index = @intCast(first(g.layer) + i) };
    const bit = @as(u32, 1) << @intCast(i);
    if (g.held & bit == 0) Hands.hold(s, k, null);
    g.held |= bit;
    Hands.turn(s, k, if (g.layer == 2) fl(db) / 100 else fl(db + 60) / 78);
    ui.owns(s, k);
    @import("automation.zig").touch(ui, s, k);
}
pub fn leave(s: *Session, g: *const Grip) void {
    for (0..32) |i| if (g.held & (@as(u32, 1) << @intCast(i)) != 0) Hands.leave(s, .{ .id = g.id, .index = @intCast(first(g.layer) + i) });
}
pub fn move(ui: *Ui, s: *Session, g: *Grip, x: i32, y: i32) void {
    if (ui.spectral != g.id or ui.view_locked or ui.map.on) return;
    if (g.layer == 2) {
        write(ui, s, g, 0, std.math.clamp(div((x - g.area.x) * 100, g.area.w - 1), 0, 100));
        write(ui, s, g, 1, std.math.clamp(div((y - g.area.y) * 100, g.area.h - 1), 0, 100));
        return;
    }
    const to = indexOf(g.area, x);
    const start = g.last orelse to;
    const by: i32 = if (start > to) -1 else 1;
    var i = if (to == start) to else start + by;
    const now = std.math.clamp(y - g.area.y, 0, g.area.h - 1);
    while (true) : (i += by) {
        const pos = if (start == to) now else g.y + div((now - g.y) * (i - start), to - start);
        const t = 1 - 2 * fl(pos) / fl(g.area.h - 1);
        const db: i32 = @intFromFloat(@round(if (t < 0) 60 * t else 18 * t));
        write(ui, s, g, @intCast(i), db);
        if (i == to) break;
    }
    g.last = to;
    g.y = now;
}
pub fn press(ui: *Ui, s: *Session, a: Action, area: Area, x: i32, y: i32, twice: bool) void {
    const m = s.patch.find(a.id) orelse return;
    if (m.kind != .cl1_morph or ((ui.map.on or ui.view_locked) and a.what != .close)) return;
    switch (a.what) {
        .open => {
            ui.spectral = m.id;
            ui.spectral_page = 0;
            ui.focus = .{ .device = m.id };
        },
        .close => close(ui, s),
        .play => ui.playOrStop(s),
        .page => ui.spectral_page = a.value,
        .bank => m.state.cl1_morph.rack_page = a.value,
        .paint, .clear, .vector => {
            if (s.mix.preview) return;
            ui.drag = .{ .partials = .{ .id = a.id, .layer = a.value, .area = area } };
            const grip = &ui.drag.partials;
            if (a.what == .vector and twice) {
                write(ui, s, grip, 0, 50);
                write(ui, s, grip, 1, 50);
            } else if (a.what == .clear) {
                for (0..32) |i| write(ui, s, grip, i, 0);
                leave(s, grip);
                ui.drag = .none;
            } else if (twice) write(ui, s, grip, @intCast(indexOf(area, x)), 0) else move(ui, s, grip, x, y);
        },
    }
}
const Draw = struct {
    ui: *Ui,
    s: *const Session,
    m: *const Module,
    g: *Screen,
    fn init(ui: *Ui, s: *const Session, m: *const Module) Draw {
        return .{ .ui = ui, .s = s, .m = m, .g = &ui.screen };
    }
    fn act(d: Draw, x: i32, y: i32, w: i32, h: i32, what: Op, n: usize) void {
        d.ui.hit(x, y, w, h, .{ .spectral = .{ .id = d.m.id, .what = what, .value = n } });
    }
    fn button(d: Draw, x: i32, y: i32, w: i32, h: i32, txt: []const u8, color: u32, on: bool, what: Op, n: usize) void {
        d.g.rect(x, y, w, h, if (on) color else edge);
        d.g.center(.small, x + div(w, 2), y + div(h, 2), if (on) ink else white, txt, 1);
        d.act(x, y, w, h, what, n);
    }
    fn control(d: Draw, i: usize, x: i32, y: i32, w: i32, h: i32, hue: u32, small: bool) void {
        const g = d.g;
        const p = d.m.about.params[i];
        const k = knob(d.m, i);
        const cx = x + div(w, 2);
        const cy = y + div(h, 2);
        var buf: [16]u8 = undefined;
        const txt = panel.valueOf(d.m, i, &buf);
        const hot = d.ui.turns(k);
        const label = style.fit(p.name, style.small(w - 4));
        g.center(.small, cx, y + 10, if (hot) white else dim, label, 0);
        if (p.labels != null) {
            const top = if (small) y + 20 else cy - 10;
            const height = if (small) h - 22 else 28;
            g.rect(x + 3, top, w - 6, height, edge);
            g.center(.small, cx, top + div(height, 2), hue, style.fit(txt, style.small(w - 25)), 0);
            g.center(.small, x + 8, top + div(height, 2), dim, "<", 0);
            g.center(.small, x + w - 8, top + div(height, 2), dim, ">", 0);
            const half = div(w, 2);
            d.ui.hit(x, top, half, height, .{ .choice = .{ .setting = k, .by = -1 } });
            d.ui.hit(x + half, top, w - half, height, .{ .choice = .{ .setting = k, .by = 1 } });
        } else {
            const share = d.m.shareAt(i, d.m.heard(i));
            const zero = if (p.min < 0) d.m.shareAt(i, 0) else 0;
            if (small) {
                g.rect(x + 6, cy, w - 12, 3, edge);
                const left: i32 = @intFromFloat(fl(w - 12) * @min(zero, share));
                g.rect(x + 6 + left, cy, @max(1, @as(i32, @intFromFloat(fl(w - 12) * @abs(share - zero)))), 3, hue);
            } else {
                const r = std.math.clamp(@min(div(w - 16, 2), div(h - 38, 2)), 10, 32);
                dial(&d.ui.wave16_dials, g, cx, cy, r, zero, share, hue, hot);
            }
            g.center(.small, cx, y + h - 10, hue, txt, 0);
            d.ui.hit(x, y, w, h, .{ .knob = k });
        }
        panel.dot(d.ui, d.s, d.m, i, x + w - 4, y + 4);
    }
    fn field(d: Draw, x: i32, y: i32, w: i32, h: i32) void {
        const g = d.g;
        const m = d.m;
        const base = Morph.pad_first;
        g.rect(x, y, w, h, card);
        const xx = x + 20;
        const yy = y + 38;
        const ww = w - 40;
        const hh = h - 76;
        g.rect(xx, yy, ww, hh, ink);
        for (0..9) |j| {
            g.rect(xx + div(ww * int(j), 8), yy, 1, hh, edge);
            g.rect(xx, yy + div(hh * int(j), 8), ww, 1, edge);
        }
        g.spaced(.small, xx, y + 15, mint, "DIVIDE DOWN", 1);
        g.spaced(.small, xx + ww - 116, y + 15, coral, "TABLE + LAND", 1);
        g.spaced(.small, xx, y + h - 24, lilac, "CHOIR", 1);
        g.spaced(.small, xx + ww - 116, y + h - 24, white, "BODY + WIND", 1);
        const px = xx + div(m.get(base + 1) * ww, 100);
        const py = yy + div(m.get(base + 2) * hh, 100);
        g.rect(px, yy, 1, hh, mint);
        g.rect(xx, py, ww, 1, mint);
        g.rect(px - 6, py - 6, 13, 13, mint);
        g.rect(px - 4, py - 4, 9, 9, ink);
        const live = m.state.cl1_morph.pad.cursor.load(.monotonic);
        if (live != 0) {
            const u = xx + div(@as(i32, @intCast(live & 1023)) * ww, 1000);
            const v = yy + div(@as(i32, @intCast((live >> 10) & 1023)) * hh, 1000);
            g.rect(u - 4, v - 4, 9, 9, coral);
        }
        d.act(xx, yy, ww, hh, .vector, 2);
        const right = x + w + 12;
        g.rect(right, y, w, h, card);
        const lfo = @import("synth").lfo;
        const q = div(h - 30, 3);
        for ([_]usize{ 48, 51 }, 0..) |idx, j| {
            const shape: usize = @intCast(m.get(base + idx));
            const top = y + 8 + int(j) * q;
            const hue = colors[j];
            g.text(.small, right + 16, top, hue, if (j == 0) "X" else "Y");
            g.text(.small, right + 40, top, white, lfo.names[shape]);
            const cy = top + div(q + 12, 2);
            g.rect(right + 16, cy, w - 32, 1, edge);
            var last = fl(cy);
            for (0..257) |i| {
                const f = fl(i) / 256;
                const point = fl(cy) - lfo.value(shape, f) * fl(div(q - 22, 2));
                const u = fl(right + 16) + fl(w - 32) * f;
                const z = Screen.scale;
                if (i != 0) g.line(z * (u - fl(w - 32) / 256), z * last, z * u, z * point, z * 1.6, hue);
                last = point;
            }
        }
        const cy = y + div(5 * q, 2) + 15;
        const cell = div(w - 32, 8);
        g.rect(right + 16, cy, w - 32, 1, edge);
        for (0..8) |i| {
            const ht = div(m.get(base + 56 + i) * (q - 6), 200);
            const hue: u32 = if (live != 0 and (live >> 20) - 1 == i) coral else lilac;
            g.rect(right + 16 + int(i) * cell, cy - @max(0, ht), cell - 3, @max(1, @as(i32, @intCast(@abs(ht)))), hue);
        }
    }
    fn layer(d: Draw, n: usize, amps: [32]f32, x: i32, y: i32, w: i32, h: i32) void {
        const g = d.g;
        const hue = colors[n];
        g.rect(x, y, w, h, card);
        g.rect(x, y, w, 2, hue);
        g.spaced(.value, x + 16, y + 12, hue, if (n == 0) "A" else "B", 0);
        g.spaced(.small, x + 42, y + 16, white, if (n == 0) "NEURAL BLEND" else "SECOND LAYER", 1);
        d.button(x + w - 87, y + 9, 74, 23, "FLAT", hue, false, .clear, n);
        const left = x + 16;
        const wide = w - 32;
        const mid = y + 38 + div(h - 76, 5);
        const half = @max(8, div(h - 76, 5) - 4);
        const top = mid + half + 10;
        const tall = @max(20, y + h - top - 25);
        g.rect(left, mid - half, wide, 2 * half, ink);
        g.rect(left, mid, wide, 1, edge);
        // Reconstruct a single signed Fourier cycle with a stable display scale.
        var wave: [257]f32 = undefined;
        var peak: f32 = 0.06;
        for (&wave, 0..) |*z, k| {
            const a = std.math.tau * fl(k) / 256;
            const c = 2 * @cos(a);
            var prev: f32 = 0;
            var cur = @sin(a);
            z.* = 0;
            for (amps) |amp| {
                z.* += cur * amp;
                const next = c * cur - prev;
                prev = cur;
                cur = next;
            }
            peak = @max(peak, @abs(z.*));
        }
        var last = fl(mid);
        for (wave[1..], 0..) |z, k| {
            const next = fl(mid) - z / peak * fl(half - 3);
            // Screen.line uses backing pixels, unlike rect and text.
            const scale: f32 = Screen.scale;
            const dx = fl(wide) * scale / 256;
            const x0 = fl(left) * scale + dx * fl(k);
            g.line(x0, last * scale, x0 + dx, next * scale, 1.65 * scale, hue);
            last = next;
        }
        g.rect(left, top, wide, tall, ink);
        const base = top + div(tall - 1, 2);
        g.rect(left, base, wide, 1, 0x536478);
        for (0..32) |i| {
            const a = left + div(int(i) * wide, 32);
            const b = left + div(int(i + 1) * wide, 32);
            if (i % 4 == 0) g.rect(a, top, 1, tall, edge);
            const db = d.m.get(first(n) + i);
            const height = div(db * (tall - 1), if (db < 0) 120 else 36);
            const yy = base - height;
            g.tint(a + 2, @min(yy, base), b - a - 3, @max(1, @as(i32, @intCast(@abs(height)))), hue, 115);
            g.rect(a + 1, yy - 1, b - a - 2, 3, hue);
            if (i == 0 or i % 4 == 3) {
                var buf: [8]u8 = undefined;
                g.center(.small, div(a + b, 2), top + tall + 12, dim, print(&buf, "{d}", .{i + 1}), 0);
            }
        }
        d.act(left, top, wide, tall, .paint, n);
        if (d.ui.drag == .partials) {
            const grip = &d.ui.drag.partials;
            if (grip.layer == n) if (grip.last) |j| {
                var buf: [32]u8 = undefined;
                const value = d.m.get(first(n) + @as(usize, @intCast(j)));
                g.center(.small, x + w - 153, y + 20, hue, print(&buf, "H{d}  {d} dB", .{ j + 1, value }), 0);
            };
        }
    }
};
pub fn compact(ui: *Ui, s: *const Session, m: *const Module, x: i32, y: i32) void {
    const d = Draw.init(ui, s, m);
    const page = m.state.cl1_morph.rack_page;
    d.g.rect(x, y, width, 108, card);
    d.button(x + 5, y + 5, 175, 48, "S5   /   EXPAND", mint, true, .open, 0);
    d.button(x + 5, y + 59, 37, 41, "<", white, false, .bank, (page + pages - 1) % pages);
    d.button(x + 143, y + 59, 37, 41, ">", white, false, .bank, (page + 1) % pages);
    var buf: [24]u8 = undefined;
    d.g.center(.small, x + 92, y + 80, dim, print(&buf, "{d} / {d}", .{ page + 1, pages }), 0);
    for (page * per_page..@min(Morph.params.len, (page + 1) * per_page)) |i| {
        const j = int(i % per_page);
        d.control(i, x + 188 + @mod(j, 6) * 120, y + div(j, 6) * 54, 117, 52, if (i >= 96) coral else mint, true);
    }
}
const groups = [_][16]usize{
    .{ 0, 1, 2, 12, 3, 4, 5, 7, 8, 9, 10, 11, 30, 31, 32, 6 },
    .{ 13, 14, 15, 16, 17, 27, 28, 29, 18, 19, 20, 21, 22, 23, 24, 25 },
    .{ 33, 34, 35, 36, 37, 38, 39, 40, 41, 42, 43, 44, 45, 46, 53, 26 },
    .{ 54, 55, 56, 57, 58, 59, 60, 61, 62, 63, 47, 48, 49, 50, 51, 52 },
};
pub fn draw(ui: *Ui, s: *const Session, m: *const Module) void {
    const d = Draw.init(ui, s, m);
    const g = d.g;
    g.ink = null;
    g.rect(0, 0, g.w, g.h, ink);
    const margin = @max(14, div(g.w, 50));
    const w = g.w - 2 * margin;
    const half = div(w - 12, 2);
    const top = 60;
    const h = std.math.clamp(div(g.h * 46, 100), 174, @max(174, g.h - 303));
    g.spaced(.value, margin, 20, mint, "S5", 2);
    g.spaced(.body, margin + 46, 22, white, "SPECTRAL WORKSTATION", 2);
    d.control(Morph.voice_limit, g.w - margin - 282, 2, 88, 52, mint, true);
    d.button(g.w - margin - 184, 14, 88, 30, if (s.engine.playing.load(.monotonic)) "STOP" else "PLAY", mint, false, .play, 0);
    d.button(g.w - margin - 88, 14, 88, 30, "CLOSE", mint, false, .close, 0);
    if (ui.spectral_page >= 6 and ui.spectral_page < 11) d.field(margin, top, half, h) else {
        const pair = Morph.source(m);
        for (pair, 0..) |amps, n| d.layer(n, amps, margin + int(n) * (half + 12), top, half, h);
    }
    const nav = top + h + 10;
    const tab = div(w, 13);
    for ([_][]const u8{ "PERFORM", "OSC", "FILTER", "TONE + FX", "MATRIX", "COLOR", "VECTOR", "VOICES", "ACOUSTIC", "PATTERN", "PAD ENV", "STACK", "TUNE" }, 0..) |name, i| d.button(margin + int(i) * tab, nav, tab - 3, 33, name, if (i == 4) lilac else mint, ui.spectral_page == i, .page, i);
    const y = nav + 43;
    const height = g.h - y - 36;
    g.rect(margin, y, w, height, card);
    if (ui.spectral_page != 4) {
        const cw = div(w, 8);
        const ch = div(height, 2);
        for (0..16) |j| {
            const i = if (ui.spectral_page >= 5) Morph.first + Morph.work.color + (ui.spectral_page - 5) * 16 + j else groups[ui.spectral_page][j];
            d.control(i, margin + int(j % 8) * cw, y + int(j / 8) * ch + 2, cw, ch - 4, if (j < 8) mint else coral, ch < 70);
        }
    } else {
        const row = div(height, 4);
        for (0..4) |i| {
            const yy = y + int(i) * row;
            g.rect(margin, yy, w, 1, edge);
            const first_knob = Morph.first + Morph.work.matrix + 3 * i;
            const col = div(w - 80, 3);
            var buf: [12]u8 = undefined;
            g.center(.value, margin + 31, yy + div(row, 2), lilac, print(&buf, "0{d}", .{i + 1}), 0);
            for (0..3) |j| d.control(first_knob + j, margin + 60 + col * int(j), yy + 2, col - 4, row - 4, lilac, true);
        }
    }
    g.text(.small, margin, g.h - 23, dim, if (ui.spectral_page == 12) "Fine tuning in cents  /  Fan spreads the sources  /  Slow Drift moves each pitch independently" else if (ui.spectral_page == 11) "Play Mode selects mono or legato  /  Stack sets the voice count  /  raise Dual Mix for oscillators 1 and 2" else if (ui.spectral_page >= 6) "Drag the vector  /  double-click to center  /  orange follows motion  /  raise PAD MIX to hear the layers" else "Drag harmonic gains  /  double-click to reset  /  top +18 dB   center 0 dB   bottom mute");
}

test "S5.2 paint one layer, undo stroke and assign matrix" {
    const t = try @import("tests.zig").Test.init();
    defer t.deinit();
    const s = t.s;
    try s.unload(0);
    const m = try s.load(0, .{ .kind = .cl1_morph }, null);
    const id = m.id;
    t.ui.view = .rack;
    t.ui.low = false;
    @import("rack.zig").reveal(t.ui, s, id);
    try s.history.mark(s);
    try t.click(.{ .spectral = .{ .id = id, .what = .open } });
    t.ui.draw(s);
    const a = for (t.ui.hits[0..t.ui.count]) |hit| {
        if (hit.action == .spectral and hit.action.spectral.what == .paint) break hit.at;
    } else return error.MissingGrid;
    t.drag(.{ a.x + 1, a.y }, .{ a.x + a.w - 1, a.y + a.h - 1 });
    try std.testing.expect(m.get(64) == 18 and m.get(95) == -60 and m.get(96) == 0);
    for (65..96) |i| try std.testing.expect(m.get(i) < m.get(i - 1));
    t.ui.command(s, .undo);
    const restored = s.patch.find(id).?;
    for (64..128) |i| try std.testing.expectEqual(0, restored.get(i));
    t.ui.command(s, .redo);
    const active = s.patch.find(id).?;
    try std.testing.expectEqual(-60, active.get(95));
    try t.click(.{ .spectral = .{ .id = id, .what = .clear } });
    for (64..96) |i| try std.testing.expectEqual(0, active.get(i));
    var seen: [Morph.params.len]bool = @splat(false);
    for (0..13) |page| {
        try t.click(.{ .spectral = .{ .id = id, .what = .page, .value = page } });
        t.ui.draw(s);
        for (t.ui.hits[0..t.ui.count]) |hit| switch (hit.action) {
            .knob => |k| seen[k.index] = true,
            .choice => |c| seen[c.setting.index] = true,
            .spectral => |a2| if (a2.what == .paint) {
                @memset(seen[first(a2.value)..][0..32], true);
            },
            else => {},
        };
    }
    for (seen) |visible| try std.testing.expect(visible);
    try t.click(.{ .spectral = .{ .id = id, .what = .page, .value = 6 } });
    t.ui.draw(s);
    const field = for (t.ui.hits[0..t.ui.count]) |hit| {
        if (hit.action == .spectral and hit.action.spectral.what == .vector) break hit.at;
    } else return error.MissingVector;
    t.drag(.{ field.x + 2, field.y + 2 }, .{ field.x + field.w - 1, field.y + field.h - 1 });
    try std.testing.expect(active.get(Morph.pad_first + 1) == 100 and active.get(Morph.pad_first + 2) == 100);
    try t.press(.{ .spectral = .{ .id = id, .what = .vector, .value = 2 } }, 2);
    try std.testing.expectEqual(50, active.get(Morph.pad_first + 1));
    try t.click(.{ .spectral = .{ .id = id, .what = .page, .value = 4 } });
    try t.click(.{ .choice = .{ .setting = .{ .id = id, .index = 128 }, .by = 1 } });
    try std.testing.expectEqual(1, active.get(128));
    try t.click(.{ .spectral = .{ .id = id, .what = .close } });
    try std.testing.expect(t.ui.spectral == null);
}
