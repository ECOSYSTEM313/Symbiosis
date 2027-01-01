//! The two Cardea6 front panels share one stable set of automation IDs.
const Ui = @import("../../../app/ui.zig");
const Session = @import("../../../app/session.zig");
const Module = @import("../../module.zig");
const Screen = @import("../../../app/screen.zig");
const panel = @import("../../../app/ui/panel.zig");
const style = @import("../../../app/ui/style.zig");
const silver = 0xd1cfc3;
const black = 0x1b2027;
const white = 0xf3ebdd;
const orange = 0xff8a32;
const colors = [_]u32{ 0xc7392a, 0xeeb93c, 0x2b9277, 0x317dbf };
fn px(x: i32) f32 {
    return @floatFromInt(x * 2);
}
fn select(ui: *Ui, m: *const Module, index: usize, x: i32, y: i32, w: i32, h: i32, value: i32) void {
    ui.hit(x, y, w, h, .{ .choice = .{ .setting = .{ .id = m.id, .index = index }, .by = value - m.baseNearest(index) } });
}
fn wire(g: *Screen, x: i32, y: i32, w: i32, color: u32) void {
    g.rect(x, y, w, 1, color);
    for (0..4) |i| {
        const j: i32 = @intCast(i);
        g.rect(x + w - j - 1, y - j, 1, 1 + 2 * j, color);
    }
}
fn control(ui: *Ui, s: *const Session, m: *const Module, modular: bool, index: usize, x: i32, y: i32, w: i32, h: i32, label: []const u8) void {
    const g = &ui.screen;
    const key = Ui.Setting{ .id = m.id, .index = index };
    const spec = &m.about.params[index];
    const cx = x + @divTrunc(w, 2);
    const active = if (modular) index != 26 else index != 25 and index != 27 and index != 28;
    const ink: u32 = if (!active) (if (modular) 0x706e68 else 0x91949a) else if (modular) black else white;
    var buf: [16]u8 = undefined;
    const title = if (ui.turns(key)) panel.shown(spec, m.nearest(index), &buf) else label;
    g.center(.small, cx, y + 7, ink, style.fit(title, style.small(w - 4)), 0);
    panel.dot(ui, s, m, index, x + 3, y + 7);
    if (spec.labels) |labels| {
        const half = @divTrunc(w, 2);
        const v: usize = @intCast(m.nearest(index));
        g.rect(cx - 19, y + 18, 38, 6, 0x0c0e11);
        const at = cx - 15 + @as(i32, @intCast(30 * v / (labels.len - 1)));
        g.rect(at - 4, y + 16, 8, 10, if (modular) 0x626267 else orange);
        g.rect(at - 3, y + 18, 6, 2, white);
        g.rect(x + 4, y + 30, w - 8, 15, if (modular) black else 0x383c41);
        g.center(.small, cx, y + 37, if (active) white else 0xa9a9a9, labels[v], 0);
        ui.hit(x, y, half, h, .{ .choice = .{ .setting = key, .by = -1 } });
        ui.hit(x + half, y, w - half, h, .{ .choice = .{ .setting = key, .by = 1 } });
        return;
    }
    const f = m.shareAt(index, m.heard(index));
    if (modular) {
        const a = px(cx);
        const b = px(y + 32);
        for (0..11) |k| {
            const t = (@as(f32, @floatFromInt(k)) - 5) * 0.49;
            g.line(a + 29 * @sin(t), b - 29 * @cos(t), a + 34 * @sin(t), b - 34 * @cos(t), 2, ink);
        }
        g.disc(a + 2, b + 3, 26, black, 0.32);
        g.disc(a, b, 26, 0x0f1317, 1);
        g.disc(a, b, 21, 0x36373a, 1);
        g.disc(a, b, 14, if (index == 21 or index == 53) 0xb83223 else 0x202326, 1);
        const t = (f - 0.5) * 4.9;
        g.line(a, b, a + 25 * @sin(t), b - 25 * @cos(t), 4, white);
    } else {
        const travel = h - 23;
        for (0..6) |j| g.rect(cx - 11, y + 17 + @divTrunc(@as(i32, @intCast(j)) * travel, 5), 22, 1, 0x8c9296);
        g.rect(cx - 3, y + 14, 6, travel + 7, 0x07090a);
        const pos = y + 17 + travel - @as(i32, @intFromFloat(@round(f * @as(f32, @floatFromInt(travel)))));
        g.rect(cx - 10, pos - 5, 20, 11, 0x07090a);
        g.rect(cx - 9, pos - 4, 18, 9, 0x464649);
        g.rect(cx - 9, pos - 1, 18, 3, if (active) orange else 0x808386);
    }
    ui.hit(x, y, w, h, .{ .knob = key });
}

fn routing(ui: *Ui, s: *const Session, m: *const Module, modular: bool, x: i32, y: i32) void {
    const g = &ui.screen;
    const ink: u32 = if (modular) black else white;
    const names = [_][]const u8{ "B FM", "PWM", "SWEEP", "Q MOD" };
    var patched: [4]bool = @splat(false);
    for (s.patch.cables.items) |c| if (!c.muted and c.to == m.id and c.input >= 6 and c.input < 10) {
        patched[c.input - 6] = true;
    };
    g.center(.small, x + 174, y + 8, ink, if (modular) "MATRIX    /    CONTROL VOLTAGES" else "INTERNAL CONNECTIONS    /    CV", 1);
    if (modular) {
        for (m.about.params[44].labels.?, 0..) |label, j| {
            const cy = y + 40 + @as(i32, @intCast(j)) * 16;
            g.text(.small, x + 5, cy - 5, ink, label);
            g.rect(x + 43, cy, 294, 1, 0x939188);
        }
    }
    for (names, 0..) |name, i| {
        const left = x + 46 + @as(i32, @intCast(i)) * 74;
        const cx = left + 37;
        const j = 44 + i;
        const value = m.nearest(j);
        g.center(.small, cx, y + 24, ink, if (patched[i]) "EXT" else name, 0);
        if (modular) {
            g.rect(cx - 5, y + 34, 10, 109, 0x4a4946);
            g.rect(cx - 2, y + 34, 4, 109, 0x101112);
            for (0..7) |k| {
                const row: i32 = @intCast(k);
                const cy = y + 40 + row * 16;
                g.disc(px(cx), px(cy), 5, 0xb9b4ac, 1);
                if (value == row) {
                    g.rect(cx - 11, cy - 6, 22, 13, black);
                    g.rect(cx - 10, cy - 5, 20, 10, if (patched[i]) 0x878789 else colors[i]);
                    g.rect(cx - 8, cy, 16, 1, white);
                }
                select(ui, m, j, left, cy - 8, 74, 16, row);
            }
            panel.dot(ui, s, m, j, left + 6, y + 24);
        } else {
            g.rect(cx, y + 34, 1, 25, white);
            g.disc(px(cx), px(y + 45), 12, if (patched[i]) orange else white, 1);
            g.disc(px(cx), px(y + 45), 8, black, 1);
            control(ui, s, m, false, j, left, y + 61, 74, 48, "SOURCE");
            g.rect(cx, y + 109, 1, 21, white);
            g.center(.small, cx, y + 138, orange, name, 0);
        }
        control(ui, s, m, modular, 48 + i, left, y + 149, 74, 55, name);
    }
}

pub fn draw(ui: *Ui, s: *const Session, m: *const Module, x: i32, y: i32, w: i32) void {
    const g = &ui.screen;
    const modular = m.nearest(0) == 0;
    const ink: u32 = if (modular) black else white;
    const rule: u32 = if (modular) 0x888781 else 0x8d9092;
    const accent: u32 = if (modular) 0x70412c else orange;
    g.rect(x + 1, y + 23, w - 2, 356, if (modular) silver else black);
    g.rect(x + 2, y + 23, w - 4, 4, accent);
    g.text(.body, x + 12, y + 32, ink, "C A R D E A 6");
    for ([_][]const u8{ "Matrix", "Wire" }, 0..) |label, i| {
        const left = x + 150 + @as(i32, @intCast(i)) * 74;
        const v: i32 = @intCast(i);
        g.rect(left, y + 30, 72, 19, if (v == m.nearest(0)) accent else 0x42464a);
        g.center(.body, left + 36, y + 39, if (!modular and v == 1) black else white, label, 1);
        select(ui, m, 0, left, y + 28, 74, 23, v);
    }
    panel.dot(ui, s, m, 0, x + 145, y + 39);
    g.text(.small, x + 316, y + 34, ink, if (modular) "OSCILLATORS     /     MULTIMODE RESONATOR     /     KEYBOARD PERCUSSION" else "VCO 1 + 2 + 3      /      RING MODULATOR      /      LOW PASS VCF      /      VCA");
    g.text(.small, x + w - 325, y + 34, ink, if (modular) "SELECT A ROW TO ROUTE   /   EXT OVERRIDES" else "PATCH A CV INPUT TO BREAK ITS NORMAL");
    const left = x + 6;
    const span = w - 366;
    const groups = [_]struct { row: i32, start: usize, n: usize, title: []const u8 }{
        .{ .row = 0, .start = 1, .n = 5, .title = "OSCILLATOR A" },       .{ .row = 0, .start = 6, .n = 5, .title = "OSCILLATOR B" }, .{ .row = 0, .start = 11, .n = 5, .title = "OSCILLATOR C" },
        .{ .row = 1, .start = 16, .n = 5, .title = "MIXER / CROSS MOD" }, .{ .row = 1, .start = 21, .n = 5, .title = "FILTER" },      .{ .row = 1, .start = 26, .n = 5, .title = "CIRCUIT" },
        .{ .row = 2, .start = 31, .n = 4, .title = "FILTER CONTOUR" },    .{ .row = 2, .start = 35, .n = 4, .title = "VCA CONTOUR" }, .{ .row = 2, .start = 39, .n = 5, .title = "MODULATION" },
        .{ .row = 2, .start = 52, .n = 4, .title = "OUTPUT" },
    };
    var used = [_]i32{ 0, 0, 0 };
    for (groups) |group| {
        const ri: usize = @intCast(group.row);
        const total: i32 = if (ri == 2) 17 else 15;
        const top = y + 53 + group.row * 69;
        const start = left + @divTrunc(span * used[ri], total);
        used[ri] += @intCast(group.n);
        const end = left + @divTrunc(span * used[ri], total);
        g.frame(start, top, end - start, 69, rule);
        g.center(.small, @divTrunc(start + end, 2), top + 8, accent, group.title, 1);
        if (!modular) wire(g, start + 7, top + 8, 33, orange);
        for (group.start..group.start + group.n, 0..) |idx, k| {
            const name = switch (idx) {
                25 => "MODE",
                26 => "WIRE VCF",
                else => m.about.params[idx].name,
            };
            const label = if (idx <= 15 or (idx >= 31 and idx <= 38)) name[2..] else name;
            const cell = @divTrunc(end - start - 2, @as(i32, @intCast(group.n)));
            control(ui, s, m, modular, idx, start + 1 + cell * @as(i32, @intCast(k)), top + 16, cell, 52, label);
        }
    }
    g.frame(x + w - 355, y + 53, 350, 207, rule);
    routing(ui, s, m, modular, x + w - 355, y + 53);
    g.rect(x + 6, y + 312, w - 12, 1, rule);
    g.rect(x + 6, y + 354, w - 12, 1, rule);
    g.text(.small, x + 16, y + 332, ink, "OUTPUTS");
    wire(g, x + 79, y + 337, 64, accent);
    g.text(.small, x + 638, y + 280, ink, "INPUTS");
    g.center(.small, x + @divTrunc(w, 2), y + 365, ink, if (modular) "M O D U L A R     /     M A T R I X" else "S E M I   M O D U L A R     /     W I R E", 1);
    g.rect(x + 2, y + 374, w - 4, 5, accent);
}
pub fn jack(ui: *Ui, m: *const Module, j: Ui.Jack, at: [2]i32, name: []const u8, fits: bool) void {
    const g = &ui.screen;
    const modular = m.nearest(0) == 0;
    const x = px(at[0]);
    const y = px(at[1]);
    g.disc(x, y, 23, if (fits) 0x56fc89 else if (modular) black else white, 1);
    g.disc(x, y, 19, if (!j.output and j.index >= 6 and j.index < 10) colors[j.index - 6] else 0x747578, 1);
    g.disc(x, y, 13, 0xbebebc, 1);
    g.disc(x, y, 10, 0x0a0a0b, 1);
    g.center(.small, at[0], at[1] + 18, if (modular) black else white, name, 0);
    ui.hit(at[0] - 25, at[1] - 14, 50, 42, .{ .jack = j });
}
