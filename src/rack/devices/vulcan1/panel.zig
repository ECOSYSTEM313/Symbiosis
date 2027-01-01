//! Vulcan1 instrument strip. The eight bars summarize actual parameter values.
const Ui = @import("../../../app/ui.zig");
const Session = @import("../../../app/session.zig");
const Module = @import("../../module.zig");
const panel = @import("../../../app/ui/panel.zig");
const style = @import("../../../app/ui/style.zig");
const paper = 0xf6eddb;
const shadow = 0x10151c;
fn px(x: i32) f32 {
    return @floatFromInt(x * 2);
}
pub fn draw(ui: *Ui, s: *const Session, m: *const Module, x: i32, y: i32, w: i32) void {
    const g = &ui.screen;
    const accent: u32 = switch (m.kind) {
        .vu_core, .vu_phase, .vu_wave => 0xff9758,
        .vu_motion, .vu_vector => 0x83dfd7,
        .vu_fold, .vu_twin => 0xf5cc70,
        else => 0xc5b2ff,
    };
    g.rect(x + 1, y + 23, w - 2, 356, 0x242931);
    g.rect(x + 5, y + 27, w - 10, 28, shadow);
    g.rect(x + 5, y + 27, 5, 28, accent);
    g.text(.body, x + 17, y + 33, paper, m.about.what);
    const cw = @divTrunc(w - 12, 4);
    for (m.about.params, 0..) |*p, i| {
        const index: i32 = @intCast(i);
        const left = x + 6 + @mod(index, 4) * cw;
        const top = y + 59 + @divTrunc(index, 4) * 99;
        const cx = left + @divTrunc(cw, 2);
        const k = Ui.Setting{ .id = m.id, .index = i };
        const f = m.shareAt(i, m.heard(i));
        g.rect(x + w - 91 + index * 10, y + 33, 6, 16, 0x39434c);
        const h: i32 = @intFromFloat(1 + 15 * f);
        g.rect(x + w - 91 + index * 10, y + 49 - h, 6, h, accent);
        g.rect(left + 1, top, cw - 2, 97, if (i % 4 == 0) 0x353b43 else 0x2c333c);
        g.center(.small, cx, top + 11, paper, style.fit(p.name, style.small(cw - 10)), 0);
        panel.dot(ui, s, m, i, left + 5, top + 10);
        if (p.labels) |labels| {
            const half = @divTrunc(cw, 2);
            g.rect(left + 4, top + 30, cw - 8, 38, shadow);
            g.center(.small, cx, top + 48, accent, labels[@intCast(m.nearest(i))], 0);
            for (0..labels.len) |j| {
                const start = cx - @as(i32, @intCast(labels.len)) * 5;
                g.rect(start + @as(i32, @intCast(j)) * 10, top + 79, 7, 4, if (j == m.nearest(i)) accent else 0x606c78);
            }
            ui.hit(left, top, half, 97, .{ .choice = .{ .setting = k, .by = -1 } });
            ui.hit(left + half, top, cw - half, 97, .{ .choice = .{ .setting = k, .by = 1 } });
        } else {
            const a = px(cx);
            const b = px(top + 49);
            for (0..29) |j| {
                const t = @as(f32, @floatFromInt(j)) / 28;
                const angle = (t - 0.5) * 4.9;
                const dx = @sin(angle);
                const dy = -@cos(angle);
                g.line(a + 46 * dx, b + 46 * dy, a + 54 * dx, b + 54 * dy, 3, if (t <= f) accent else 0x54606d);
            }
            g.disc(a + 2, b + 5, 41, shadow, 1);
            g.disc(a, b - 1, 39, 0x505862, 1);
            g.disc(a, b, 35, 0x191e26, 1);
            const angle = (f - 0.5) * 4.9;
            g.line(a + 14 * @sin(angle), b - 14 * @cos(angle), a + 36 * @sin(angle), b - 36 * @cos(angle), 5, paper);
            var buf: [16]u8 = undefined;
            g.center(.small, cx, top + 84, accent, panel.shown(p, m.nearest(i), &buf), 0);
            ui.hit(left, top, cw, 97, .{ .knob = k });
        }
    }
    g.rect(x + 6, y + 260, w - 12, 91, shadow);
    g.rect(x + 6, y + 260, w - 12, 2, accent);
    g.text(.small, x + 14, y + 361, paper, "V U L C A N 1");
    g.text(.small, x + w - 118, y + 361, accent, "SYMBIOSIS");
}
pub fn jack(ui: *Ui, j: Ui.Jack, at: [2]i32, name: []const u8, fits: bool) void {
    const g = &ui.screen;
    const a = px(at[0]);
    const b = px(at[1]);
    const rim: u32 = if (fits) 0x90ffad else if (j.output) 0xff9758 else 0x83dfd7;
    g.disc(a, b, 21, rim, 1);
    g.disc(a, b, 17, 0x606970, 1);
    g.disc(a, b, 13, 0x06090b, 1);
    g.center(.small, at[0], at[1] + 18, rim, name, 0);
    ui.hit(at[0] - 25, at[1] - 14, 50, 42, .{ .jack = j });
}
