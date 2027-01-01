const Ui = @import("../../../app/ui.zig");
const Session = @import("../../../app/session.zig");
const Module = @import("../../module.zig");
const panel = @import("../../../app/ui/panel.zig");
const orange = 0xff812a;
const black = 0x101113;
const white = 0xffe5bf;
fn f(n: i32) f32 {
    return @floatFromInt(n);
}
pub fn draw(ui: *Ui, s: *const Session, m: *const Module, x: i32, y: i32, w: i32) void {
    const g = &ui.screen;
    g.rect(x + 1, y + 23, w - 2, 356, black);
    g.rect(x + 6, y + 27, w - 12, 22, orange);
    g.text(.body, x + 15, y + 30, black, m.about.name);
    g.text(.small, x + w - 118, y + 32, black, m.about.what);
    const cw = @divTrunc(w - 16, 4);
    for (m.about.params, 0..) |*p, j| {
        const index: i32 = @intCast(j);
        const left = x + 8 + @mod(index, 4) * cw;
        const top = y + 53 + @divTrunc(index, 4) * 67;
        const mid = left + @divTrunc(cw, 2);
        const k = Ui.Setting{ .id = m.id, .index = j };
        g.rect(left, top, cw - 3, 65, 0x202124);
        g.center(.small, mid, top + 8, white, p.name, 0);
        panel.dot(ui, s, m, j, left + 5, top + 7);
        if (p.labels) |labels| {
            g.rect(left + 6, top + 22, cw - 14, 28, orange);
            g.center(.body, mid, top + 36, black, labels[@intCast(m.nearest(j))], 0);
            const half = @divTrunc(cw, 2);
            for (0..2) |i| ui.hit(left + if (i == 0) @as(i32, 0) else half, top, half, 65, .{ .choice = .{ .setting = k, .by = if (i == 0) -1 else 1 } });
        } else {
            const a = f(mid * 2);
            const b = f(2 * top + 69);
            const angle = (m.shareAt(j, m.heard(j)) - 0.5) * 4.9;
            for (0..15) |i| {
                const t = (@as(f32, @floatFromInt(i)) / 14 - 0.5) * 4.9;
                g.disc(a + 34 * @sin(t), b - 34 * @cos(t), 2.4, if (t <= angle) orange else 0x626262, 1);
            }
            g.disc(a, b, 28, 0x505054, 1);
            g.disc(a, b, 26, black, 1);
            g.line(a, b, a + 26 * @sin(angle), b - 26 * @cos(angle), 5, orange);
            var buf: [16]u8 = undefined;
            g.center(.small, mid, top + 57, orange, panel.shown(p, m.nearest(j), &buf), 0);
            ui.hit(left, top, cw - 3, 65, .{ .knob = k });
        }
    }
    g.rect(x + 6, y + 256, w - 12, 94, 0x302119);
    for (0..9) |i| g.rect(x + 10 + @as(i32, @intCast(i)) * 7, y + 359, 4, 12, orange);
    g.text(.small, x + 88, y + 359, orange, "KING FLY    /    CMOS MONO");
}
pub const jack = @import("../dial_cards.zig").Plate(black, orange, orange, black, "", "").jack;
