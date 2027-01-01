//! Pales3 native plates. Retain rack coordinates, setting actions and CV pins.
const Ui = @import("../../../app/ui.zig");
const Session = @import("../../../app/session.zig");
const Module = @import("../../module.zig");
const panel = @import("../../../app/ui/panel.zig");
const fit = @import("../../../app/ui/style.zig").fit;
const ink = 0x153e79;
const blue = 0x154db0;
const plate = 0xe5e4db;
const steel = 0xb2b8bd;

pub fn minimum(k: Module.Kind) i32 {
    return switch (k) {
        .pales3_prism => 540,
        .pales3_tide, .pales3_orbit, .pales3_dune, .pales3_trace => 360,
        else => 0,
    };
}
pub fn active(s: *const Session, m: *const Module) bool {
    if (Module.pacificOf(m.kind) != null) return true;
    switch (m.kind) {
        .voices, .lyrebird, .dandelion, .fiddlehead, .rc_envelope, .ba662, .hot_spring, .mix => {},
        else => return false,
    }
    const strip = s.stripOf(m.id) orelse return false;
    const item = s.strips.items[strip].made orelse return false;
    return item == .ready and item.ready == .pales3;
}
fn px(a: i32) f32 {
    return @floatFromInt(a * 2);
}

pub fn jack(ui: *Ui, j: Ui.Jack, at: [2]i32, name: []const u8, audio: bool, fits: bool) void {
    const g = &ui.screen;
    const x = px(at[0]);
    const y = px(at[1]);
    const color: u32 = if (audio) (if (j.output) 0x247c86 else 0x555a63) else (if (j.output) 0xcc3026 else 0xef8d1e);
    g.disc(x, y + 2, 22, steel, 1);
    g.disc(x, y, 21, if (fits) 0x24ff65 else 0x263849, 1);
    g.disc(x, y, if (fits) 15 else 19, color, 1);
    g.disc(x, y, 11, 0xf9d690, 1);
    g.disc(x, y, 8, 0x14181c, 1);
    g.center(.small, at[0], at[1] + 18, ink, fit(name, 8), 0);
    ui.hit(at[0] - 25, at[1] - 14, 50, 42, .{ .jack = j });
}

pub fn draw(ui: *Ui, s: *const Session, m: *const Module, x: i32, y: i32, w: i32) void {
    const g = &ui.screen;
    g.rect(x + 1, y + 23, w - 2, 356, plate);
    g.rect(x + 6, y + 263, w - 12, 1, ink);
    g.rect(x + 6, y + 356, w - 12, 1, ink);
    g.center(.small, x + @divTrunc(w, 2), y + 367, ink, "P A L E S   3", 0);
    for ([_]i32{ x + 10, x + w - 10 }) |a| {
        g.disc(px(a), px(y + 367), 9, 0x727a80, 1);
        g.disc(px(a), px(y + 367), 7, steel, 1);
        g.rect(a - 3, y + 367, 6, 1, 0x455361);
    }
    const n: i32 = @intCast(m.about.params.len);
    const cols: i32 = switch (m.kind) {
        .pales3_rise, .pales3_glow, .pales3_trace => 4,
        .pales3_dune, .pales3_tide, .pales3_orbit => 5,
        .pales3_prism => 6,
        .pales3_kite, .pales3_mirage => 3,
        else => @max(1, @divTrunc(n + 3, 4)),
    };
    const side = m.kind == .pales3_rise or m.kind == .pales3_glow or m.kind == .pales3_orbit;
    const bank = m.kind == .pales3_prism;
    const rows = if (side) @as(i32, 4) else if (bank) @as(i32, 1) else @divTrunc(n + cols - 1, cols);
    if (rows == 0) return;
    const cw = @divTrunc(w - 10, cols);
    const h = if (bank) @as(i32, 84) else @divTrunc(232, rows);
    const top = y + 28 + @as(i32, if (bank) 148 else 0);
    for (1..@intCast(rows)) |r| g.rect(x + 6, top + h * @as(i32, @intCast(r)), w - 12, 1, 0x91a6b8);
    if (side) g.rect(x + w - 5 - cw, top, 1, 232, ink);
    const lights = if (m.state == .pacific) m.state.pacific.lamps.load(.monotonic) else 0;
    for (m.about.params, 0..) |*p, i| {
        const k = Ui.Setting{ .id = m.id, .index = i };
        const f = m.shareAt(i, m.heard(i));
        var buf: [16]u8 = undefined;
        const label = if (ui.turns(k)) panel.shown(p, m.nearest(i), &buf) else p.name;
        const idx: i32 = @intCast(i);
        if (bank and i < 16) {
            const sw = @divTrunc(w - 10, 16);
            const cx = x + @divTrunc(w - sw * 16 + sw, 2) + idx * sw;
            const cy = y + 145 - @as(i32, @intFromFloat(98 * f));
            for (0..11) |j| g.rect(cx - 8, y + 47 + @divTrunc(@as(i32, @intCast(j)) * 98, 10), 16, 1, 0x8394a5);
            g.rect(cx - 2, y + 42, 4, 108, ink);
            g.rect(cx - 10, cy - 6, 20, 13, if (i % 2 == 0) blue else 0x263749);
            g.rect(cx - 9, cy, 18, 1, 0xffffff);
            g.center(.small, cx, y + 162, ink, label, 0);
            panel.dot(ui, s, m, i, cx, y + 34);
            ui.hit(cx - @divTrunc(sw, 2), y + 28, sw, 146, .{ .knob = k });
            continue;
        }
        const group = if (side) cols - 1 else cols;
        const j = if (bank) idx - 16 else idx;
        const extra = side and j >= group * 4;
        const col = if (extra) group else @mod(j, group);
        const row = if (extra) j - group * 4 else @divTrunc(j, group);
        const left = x + @divTrunc(w - cols * cw, 2) + col * cw;
        const upper = top + row * h;
        const cx = left + @divTrunc(cw, 2);
        const cy = upper + @divTrunc(h - 12, 2);
        const stage = m.kind == .pales3_dune and row == 0;
        const lamp = col == 0 and (m.kind == .pales3_rise or m.kind == .pales3_trace or m.kind == .pales3_glow);
        if (stage or lamp) {
            const lit = lights & (@as(u8, 1) << @intCast(if (stage) col else row)) != 0;
            const led = px(left + cw - 13);
            g.disc(led, px(cy), 10, 0x793126, 1);
            g.disc(led, px(cy), 8, if (lit) 0xff4324 else 0xab3626, 1);
            g.disc(led - 2, px(cy) - 3, 3, if (lit) 0xfff88a else 0xe18a69, 1);
        }
        const room: usize = @intCast(@max(1, @divTrunc(cw - 2, 6)));
        g.center(.small, cx, cy + @min(44, @divTrunc(h, 2) - 3), ink, fit(label, room), 0);
        panel.dot(ui, s, m, i, left + 6, upper + 8);
        if (p.labels) |labels| {
            const half = @divTrunc(cw, 2);
            g.rect(left + 4, cy - 10, cw - 8, 21, ink);
            g.center(.small, cx, cy, 0xffffff, fit(labels[@intCast(m.nearest(i))], room - 1), 0);
            for ([_]i32{ -1, 1 }, [_]i32{ left, left + half }) |by, l| ui.hit(l, upper, half, h, .{ .choice = .{ .setting = k, .by = by } });
        } else {
            const a = px(cx);
            const b = px(cy);
            const r: f32 = @floatFromInt(@min(50, h - 29, cw - 17));
            for (0..13) |mark| {
                const t = (@as(f32, @floatFromInt(mark)) - 6) * 0.39269908;
                g.disc(a + (r + 7) * @sin(t), b - (r + 7) * @cos(t), if (mark % 3 == 0) 2.5 else 1.4, ink, 1);
            }
            g.disc(a + 2, b + 3, r + 1, 0x909697, 1);
            g.disc(a, b, r, ink, 1);
            g.disc(a, b, r - 2, blue, 1);
            g.disc(a, b, r * 0.67, steel, 1);
            g.disc(a, b - 1, r * 0.57, 0xeeeeea, 1);
            const t = (f - 0.5) * 4.712389;
            g.stroke(a, b, a + r * @sin(t), b - r * @cos(t), 4, 0x101c2b, 1, false);
            ui.hit(left, upper, cw, h, .{ .knob = k });
        }
    }
}
