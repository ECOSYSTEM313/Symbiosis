//! Inspection panels consume atomic snapshots only.
const Ui = @import("../ui.zig");
const Mod = @import("../../rack/module.zig");
const Session = @import("../session.zig");
const panel = @import("panel.zig");
const style = @import("style.zig");

pub fn draw(ui: *Ui, s: *const Session, m: *const Mod, x: i32, y: i32) void {
    const g = &ui.screen;
    if (m.kind == .pulse_follow) {
        panel.setting(ui, s, m, 0, x, y);
        panel.setting(ui, s, m, 1, x + 100, y);
        panel.setting(ui, s, m, 2, x + 200, y);
        panel.setting(ui, s, m, 3, x + 250, y);
        const beat = m.state.pulse_follow.bpm.load(.acquire);
        var buf: [40]u8 = undefined;
        g.rect(x + 4, y + 55, 338, 42, 0x0b171a);
        g.text(.body, x + 15, y + 62, 0x82f2d8, if (beat == 0) "WAITING FOR PULSES" else style.print(&buf, "INPUT  {d}.{d:0>2} BPM", .{ beat / 100, beat % 100 }));
        g.text(.small, x + 15, y + 81, 0x8eb3bb, "EDGE  /  TEMPO CV   ·   1.0 = 300 BPM");
        return;
    }
    const scope = &m.state.events;
    panel.setting(ui, s, m, 0, x, y);
    panel.setting(ui, s, m, 1, x, y + 52);
    g.rect(x + 104, y + 1, 246, 99, 0x0b141a);
    g.text(.small, x + 111, y + 5, 0x7797a8, "FRAME   CH   EVENT        VALUE");
    const head = scope.written.load(.acquire);
    for (0..6) |row| {
        const e = scope.read(head -% 1 -% @as(u32, @intCast(row)));
        if (e.kind == .empty) continue;
        var buf: [56]u8 = undefined;
        var label: [22]u8 = undefined;
        const key: []const u8 = switch (e.kind) {
            .on, .off => style.print(&label, "{s} {d}", .{ if (e.kind == .on) @as([]const u8, "ON") else "OFF", e.note }),
            .turn => switch (e.control) {
                128 => "PRESS",
                129 => "BEND",
                else => style.print(&label, "CC {d}", .{e.control}),
            },
            else => unreachable,
        };
        const yy = y + 18 + @as(i32, @intCast(row)) * 13;
        const ink: u32 = if (row == 0) 0x7ef8cf else 0xb2c3ce;
        g.text(.small, x + 111, yy, ink, style.print(&buf, "{d}", .{e.frame}));
        g.text(.small, x + 165, yy, ink, if (e.per_note) style.print(&buf, "{d}", .{@as(u8, e.channel) + 1}) else style.print(&buf, "L{d}", .{@as(u8, e.lane) + 1}));
        g.text(.small, x + 202, yy, ink, key);
        g.text(.small, x + 292, yy, ink, style.print(&buf, "{d}", .{e.value}));
    }
}
