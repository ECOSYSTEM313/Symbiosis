const Ui = @import("../../app/ui.zig");
const Session = @import("../../app/session.zig");
const Module = @import("../module.zig");
const panel = @import("../../app/ui/panel.zig");
pub fn Plate(comptime ink: u32, comptime ivory: u32, comptime rust: u32, comptime back: u32, comptime title: []const u8, comptime footer: []const u8) type {
    return struct {
        fn px(i: i32) f32 {
            return @floatFromInt(2 * i);
        }
        pub fn draw(ui: *Ui, s: *const Session, m: *const Module, x: i32, y: i32, w: i32) void {
            const g = &ui.screen;
            g.rect(x + 1, y + 23, w - 2, 356, back);
            g.rect(x + 7, y + 29, w - 14, 22, ivory);
            g.rect(x + 7, y + 29, 8, 22, rust);
            g.text(.body, x + 21, y + 33, ink, m.about.what);
            g.text(.small, x + w - 100, y + 35, ink, title);
            const cw = @divTrunc(w - 16, 4);
            for (m.about.params, 0..) |*p, i| {
                const index: i32 = @intCast(i);
                const left = x + 8 + @mod(index, 4) * cw;
                const top = y + 55 + @divTrunc(index, 4) * 97;
                const mid = left + @divTrunc(cw, 2);
                const k = Ui.Setting{ .id = m.id, .index = i };
                const f = m.shareAt(i, m.heard(i));
                g.rect(left + 1, top, cw - 2, 94, ivory);
                g.rect(left + 2, top, cw - 4, 2, if (i < 4) ink else rust);
                g.center(.small, mid, top + 11, ink, p.name, 0);
                panel.dot(ui, s, m, i, left + 5, top + 10);
                if (p.labels) |labels| {
                    g.rect(left + 10, top + 30, cw - 20, 36, ink);
                    g.center(.small, mid, top + 47, ivory, labels[@intCast(m.nearest(i))], 0);
                    const half = @divTrunc(cw, 2);
                    ui.hit(left, top, half, 95, .{ .choice = .{ .setting = k, .by = -1 } });
                    ui.hit(left + half, top, cw - half, 95, .{ .choice = .{ .setting = k, .by = 1 } });
                } else {
                    const a = px(mid);
                    const b = px(top + 49);
                    for (0..13) |j| {
                        const theta = (@as(f32, @floatFromInt(j)) / 12 - 0.5) * 4.8;
                        const dx = @sin(theta);
                        const dy = -@cos(theta);
                        g.line(a + 44 * dx, b + 44 * dy, a + 53 * dx, b + 53 * dy, if (j % 3 == 0) 4 else 2, ink);
                    }
                    g.disc(a + 2, b + 4, 40, back, 1);
                    g.disc(a, b, 39, ink, 1);
                    g.disc(a, b, 29, if (i % 4 == 0) rust else back, 1);
                    const angle = (f - 0.5) * 4.8;
                    g.line(a, b, a + 36 * @sin(angle), b - 36 * @cos(angle), 5, ivory);
                    var buf: [16]u8 = undefined;
                    g.center(.small, mid, top + 83, rust, panel.shown(p, m.nearest(i), &buf), 0);
                    ui.hit(left, top, cw, 95, .{ .knob = k });
                }
            }
            g.rect(x + 7, y + 257, w - 14, 95, ink);
            g.text(.small, x + 13, y + 362, ivory, m.about.name);
            g.text(.small, x + w - 94, y + 362, ivory, footer);
        }
        pub fn jack(ui: *Ui, j: Ui.Jack, at: [2]i32, name: []const u8, fits: bool) void {
            const g = &ui.screen;
            const a = px(at[0]);
            const b = px(at[1]);
            const tint: u32 = if (fits) 0x80f6bd else if (j.output) 0xff9665 else ivory;
            g.disc(a, b, 21, tint, 1);
            g.disc(a, b, 14, 0x091620, 1);
            g.center(.small, at[0], at[1] + 18, tint, name, 0);
            ui.hit(at[0] - 25, at[1] - 14, 50, 42, .{ .jack = j });
        }
    };
}
