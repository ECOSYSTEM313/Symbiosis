//! Graphite and copper fader plate with graduated position markings.
const Ui = @import("../../../app/ui.zig");
const Session = @import("../../../app/session.zig");
const Module = @import("../../module.zig");
const panel = @import("../../../app/ui/panel.zig");
const ink = 0xf4ddb9;
const ivory = 0x282425;
const rust = 0xffaa69;
fn px(i: i32) f32 {
    return @floatFromInt(2 * i);
}
pub fn draw(ui: *Ui, s: *const Session, m: *const Module, x: i32, y: i32, w: i32) void {
    const g = &ui.screen;
    g.rect(x + 1, y + 23, w - 2, 356, 0x423837);
    g.rect(x + 7, y + 29, w - 14, 222, ivory);
    g.rect(x + 7, y + 29, 8, 22, rust);
    g.text(.body, x + 21, y + 33, ink, m.about.what);
    g.text(.small, x + w - 100, y + 35, ink, "ROMULUS1");
    const cw = @divTrunc(w - 16, 4);
    for (m.about.params, 0..) |*p, i| {
        const index: i32 = @intCast(i);
        const left = x + 8 + @mod(index, 4) * cw;
        const top = y + 55 + @divTrunc(index, 4) * 97;
        const mid = left + @divTrunc(cw, 2);
        const k = Ui.Setting{ .id = m.id, .index = i };
        const f = m.shareAt(i, m.heard(i));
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
            g.rect(mid - 3, top + 22, 6, 52, 0x100f12);
            for (0..7) |j| {
                const row = top + 24 + @as(i32, @intCast(j)) * 8;
                g.rect(mid - 24, row, if (j % 3 == 0) 14 else 8, 1, ink);
                g.rect(mid + 12, row, 12, 1, ink);
            }
            const pos = top + 72 - @as(i32, @intFromFloat(48 * f));
            g.rect(mid - 15, pos - 5, 30, 12, 0x100f12);
            g.rect(mid - 14, pos - 5, 28, 10, if (i < 4) rust else ink);
            g.rect(mid - 12, pos, 24, 1, ivory);
            var buf: [16]u8 = undefined;
            g.center(.small, mid, top + 83, rust, panel.shown(p, m.nearest(i), &buf), 0);
            ui.hit(left, top, cw, 95, .{ .knob = k });
        }
    }
    g.rect(x + 7, y + 257, w - 14, 95, 0x171416);
    g.text(.small, x + 13, y + 362, ink, m.about.name);
    const family = switch (m.kind) {
        .rm_strike, .rm_string, .rm_bridge, .rm_body => "ACOUSTIC",
        else => "ANALOG",
    };
    g.text(.small, x + w - 94, y + 362, ink, family);
}
pub fn jack(ui: *Ui, j: Ui.Jack, at: [2]i32, name: []const u8, fits: bool) void {
    const g = &ui.screen;
    const a = px(at[0]);
    const b = px(at[1]);
    const tint: u32 = if (fits) 0x80f6bd else if (j.output) 0xff9665 else ink;
    g.disc(a, b, 21, tint, 1);
    g.disc(a, b, 14, 0x091620, 1);
    g.center(.small, at[0], at[1] + 18, tint, name, 0);
    ui.hit(at[0] - 25, at[1] - 14, 50, 42, .{ .jack = j });
}
