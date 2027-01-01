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
const ink = 0x171615;
const cream = 0xfff7df;
const silver = 0xc4bfb5;

pub fn width(m: *const Module) i32 {
    return switch (m.kind) {
        .consus7_stage => 720,
        .consus7_vco, .consus7_formant, .consus7_contour, .consus7_hold, .consus7_mixer, .consus7_ring, .consus7_vca => 360,
        else => 180,
    };
}
fn lamp(g: *Screen, x: i32, y: i32, on: bool) void {
    g.disc(px(x), px(y), 10, 0x0e0b0a, 1);
    if (on) g.disc(px(x), px(y), 15, 0xff4236, 0.21);
    g.disc(px(x), px(y), 7, if (on) 0xff3924 else 0x651d18, 1);
    g.disc(px(x) - 2, px(y) - 2, 2, cream, 0.75);
}
fn dial(ui: *Ui, s: *const Session, m: *const Module, i: usize, x: i32, y: i32, w: i32, h: i32) void {
    const g = &ui.screen;
    const key = Ui.Setting{ .id = m.id, .index = i };
    const p = &m.about.params[i];
    var buf: [16]u8 = undefined;
    const label = if (ui.turns(key)) panel.shown(p, m.nearest(i), &buf) else p.name;
    const cx = x + @divTrunc(w, 2);
    g.center(.small, cx, y + 8, cream, style.fit(label, style.small(w - 3)), 0);
    panel.dot(ui, s, m, i, x + 4, y + 7);
    if (p.labels) |names| {
        const n = m.nearest(i);
        const half = @divTrunc(w, 2);
        g.rect(x + 3, y + 17, w - 6, h - 19, 0x100f0e);
        g.frame(x + 3, y + 17, w - 6, h - 19, 0x625e53);
        const center = y + @divTrunc(h + 14, 2);
        g.center(.small, cx, center, cream, names[@intCast(n)], 0);
        g.text(.small, x + 6, center - 6, cream, "<");
        g.text(.small, x + w - 13, center - 6, cream, ">");
        select(ui, m, i, x, y, half, h, n - 1);
        select(ui, m, i, x + half, y, w - half, h, n + 1);
        return;
    }
    const a = px(cx);
    const b = px(y + @divTrunc(h + 14, 2));
    const r: f32 = @floatFromInt(@min(h - 18, w - 3, 80));
    for (0..41) |k| {
        if (r < 50 and k % 4 != 0) continue;
        const t = (@as(f32, @floatFromInt(k)) - 20) * 0.123;
        const end = r * (if (k % 4 == 0) @as(f32, 0.98) else 0.84);
        g.line(a + 0.76 * r * @sin(t), b - 0.76 * r * @cos(t), a + end * @sin(t), b - end * @cos(t), if (k % 4 == 0) 2.4 else 1, cream);
    }
    g.disc(a + 4, b + 6, r * 0.7, 0, 0.6);
    g.disc(a, b, r * 0.72, 0x0a0908, 1);
    g.disc(a, b - 2, r * 0.62, 0x4b463e, 1);
    g.disc(a, b - 2, r * 0.51, 0x141414, 1);
    g.disc(a, b - 2, r * 0.45, silver, 1);
    for (0..24) |k| {
        const t = @as(f32, @floatFromInt(k)) * std.math.tau / 24;
        g.line(a, b - 2, a + 0.42 * r * @sin(t), b - 2 - 0.42 * r * @cos(t), r * 0.07, if ((k + 2) % 12 < 6) 0xebe7dd else 0xafa99b);
    }
    const t = (m.shareAt(i, m.heard(i)) - 0.5) * 4.92;
    g.line(a + 0.46 * r * @sin(t), b - 0.46 * r * @cos(t), a + 0.76 * r * @sin(t), b - 0.76 * r * @cos(t), 4, cream);
    ui.hit(x, y, w, h, .{ .knob = key });
}
pub fn draw(ui: *Ui, s: *const Session, m: *const Module, x: i32, y: i32, w: i32) void {
    const g = &ui.screen;
    g.rect(x + 1, y + 23, w - 2, 356, 0x282720);
    g.frame(x + 2, y + 24, w - 4, 354, 0x514f47);
    g.rect(x + 4, y + 26, w - 8, 2, 0x393830);
    const center = x + @divTrunc(w, 2);
    for ([2]i32{ x + 15, x + w - 15 }) |a| for ([2]i32{ y + 36, y + 366 }) |b| {
        g.disc(px(a) + 2, px(b) + 3, 11, ink, 1);
        g.disc(px(a), px(b), 9, silver, 1);
        g.line(px(a) - 6, px(b) - 3, px(a) + 6, px(b) + 3, 2, ink);
    };
    const title = switch (m.kind) {
        .consus7_random => "Random signal",
        .consus7_lpf => "Low pass filter",
        else => m.about.what,
    };
    g.center(.small, center, y + 37, cream, title, 0);
    g.center(.small, center, y + 366, cream, "CONSUS7", 2);
    const lights = m.state.fusion.lights.load(.monotonic);
    switch (m.kind) {
        .consus7_vco => {
            for (m.about.params[0].labels.?, 0..) |name, j| {
                const b = y + 61 + 30 * @as(i32, @intCast(5 - j));
                g.rect(x + 20, b, 58, 29, 0x0c0b0a);
                g.rect(x + 22, b + 2, 35, 24, 0x403f39);
                g.rect(x + 22, b + 2, 35, 1, 0x716d5f);
                lamp(g, x + 68, b + 14, m.get(0) == j);
                g.text(.small, x + 85, b + 8, cream, name);
                select(ui, m, 0, x + 16, b, 102, 29, @intCast(j));
            }
            dial(ui, s, m, 1, x + 124, y + 51, 111, 105);
            dial(ui, s, m, 3, x + 124, y + 158, 111, 97);
            dial(ui, s, m, 2, x + 243, y + 52, 95, 54);
            dial(ui, s, m, 4, x + 243, y + 114, 95, 54);
            dial(ui, s, m, 5, x + 243, y + 177, 95, 78);
        },
        .consus7_stage => {
            for (0..16) |j| {
                const a = x + 17 + @as(i32, @intCast(j)) * 43;
                lamp(g, a + 21, y + 58, lights & (@as(u32, 1) << @intCast(j)) != 0);
                dial(ui, s, m, 2 + 2 * j, a, y + 70, 43, 62);
                for (m.about.params[3 + 2 * j].labels.?, 0..) |name, k| {
                    const active = m.nearest(3 + 2 * j) == k;
                    const b = y + 134 + 19 * @as(i32, @intCast(k));
                    g.rect(a + 1, b, 41, 18, if (active) 0xddd6be else ink);
                    g.center(.small, a + 21, b + 9, if (active) ink else silver, name, 0);
                    select(ui, m, 3 + 2 * j, a, b, 43, 19, @intCast(k));
                }
            }
            dial(ui, s, m, 0, center - 105, y + 197, 98, 65);
            dial(ui, s, m, 1, center + 7, y + 197, 98, 65);
        },
        else => {
            const cols: usize = switch (m.kind) {
                .consus7_contour => 4,
                .consus7_formant, .consus7_ring => 3,
                .consus7_mixer, .consus7_vca, .consus7_hold => 2,
                else => 1,
            };
            const rows = (m.about.params.len + cols - 1) / cols;
            const cw = @divTrunc(w - 18, @as(i32, @intCast(cols)));
            const ch = @divTrunc(207, @as(i32, @intCast(rows)));
            for (m.about.params, 0..) |_, j| {
                const col = if (m.kind == .consus7_contour) (j / 6) * 2 + j % 2 else j % cols;
                const row = if (m.kind == .consus7_contour) (j % 6) / 2 else j / cols;
                dial(ui, s, m, j, x + 9 + cw * @as(i32, @intCast(col)), y + 52 + ch * @as(i32, @intCast(row)), cw, ch);
            }
            if (m.kind == .consus7_contour) {
                g.rect(center, y + 52, 1, 202, 0x726e5e);
                lamp(g, center - 13, y + 196, lights & 1 != 0);
                lamp(g, x + w - 22, y + 196, lights & 2 != 0);
            }
        },
    }
}
pub fn jack(ui: *Ui, j: Ui.Jack, at: [2]i32, name: []const u8, fits: bool) void {
    const g = &ui.screen;
    const a = px(at[0]);
    const b = px(at[1]);
    g.disc(a, b, 24, if (fits) 0x55ffa4 else 0x8f8268, 1);
    g.disc(a, b, 21, cream, 1);
    g.disc(a, b, 16, 0x827258, 1);
    g.disc(a, b, 13, silver, 1);
    g.disc(a, b, 11, 0x0a0909, 1);
    g.center(.small, at[0], at[1] + 18, cream, name, 0);
    ui.hit(at[0] - 25, at[1] - 14, 50, 42, .{ .jack = j });
}
