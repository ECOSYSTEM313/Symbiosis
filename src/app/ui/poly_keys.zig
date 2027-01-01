//! Device pages use the same setting addresses as automation and the patch bay.
const Ui = @import("../ui.zig");
const Module = @import("../../rack/module.zig");
const Session = @import("../session.zig");
const panel = @import("panel.zig");
pub const width = 756;
pub fn draw(ui: *Ui, s: *const Session, m: *const Module, x: i32, y: i32) void {
    const g = &ui.screen;
    const paint = Ui.PolyVintage.paint(m.kind);
    const accent = paint.accent;
    const back = paint.metal;
    const page = m.state.poly_keys.page;
    g.rect(x, y, width, 106, back);
    g.rect(x + 3, y + 3, 145, 21, accent);
    g.text(.small, x + 8, y + 8, 0x15202a, m.about.name);
    g.text(.small, x + 101, y + 8, 0x15202a, "EXPAND");
    ui.hit(x + 3, y + 3, 145, 21, .{ .poly_edit = .{ .id = m.id, .op = .open } });
    const tabs = [_][]const u8{ "VOICE", "OSC", "FILTER", "AMP / FX", if (m.kind == .artemis) "PAIRS" else if (m.kind == .octavia) "CIRCUIT" else "ORCH" };
    for (tabs[0 .. m.about.params.len / 12], 0..) |name, j| {
        const left = x + 4 + @as(i32, @intCast(j % 2)) * 72;
        const top = y + 28 + @as(i32, @intCast(j / 2)) * 26;
        g.rect(left, top, 69, 23, if (page == j) accent else 0x10141e);
        g.center(.small, left + 34, top + 12, if (page == j) 0x10141e else accent, name, 0);
        ui.hit(left, top, 69, 23, .{ .poly_page = .{ .id = m.id, .page = j } });
    }
    const engine = m.about.params[2].labels.?[@intCast(m.nearest(2))];
    const mode = m.about.params[1].labels.?[@intCast(m.nearest(1))];
    if (m.about.params.len == 48) g.center(.small, x + 39, y + 91, accent, engine, 0);
    g.center(.small, x + 110, y + 91, accent, mode, 0);
    for (0..12) |j| {
        const index = page * 12 + j;
        const left = x + 153 + @as(i32, @intCast(j % 6)) * 100;
        const top = y + 3 + @as(i32, @intCast(j / 6)) * 51;
        g.rect(left, top, 98, 49, 0x151c25);
        if (m.about.params[index].labels != null) {
            panel.setting(ui, s, m, index, left, top);
        } else {
            panel.setting(ui, s, m, index, left + 2, top);
            var buf: [16]u8 = undefined;
            g.center(.small, left + 73, top + 21, accent, panel.shown(&m.about.params[index], m.nearest(index), &buf), 0);
            g.rect(left + 55, top + 34, 36, 2, back);
            g.rect(left + 55, top + 34, @intFromFloat(36 * m.shareAt(index, m.heard(index))), 2, accent);
        }
    }
}
