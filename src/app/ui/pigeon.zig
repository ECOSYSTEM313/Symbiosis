//! Beside the knobs of a Homing Pigeon: the device that it plays, and how long the way
//! there and back is.
const Ui = @import("../ui.zig");
const Session = @import("../session.zig");
const Module = @import("../../rack/module.zig");
const Pigeons = @import("../pigeons.zig");
const panel = @import("panel.zig");
const style = @import("style.zig");

pub const Press = struct { id: u32, by: i32 };
const w = 3 * panel.unit;
pub const width: i32 = w + 10;

pub fn press(ui: *Ui, s: *Session, what: Press) void {
    const m = s.patch.find(what.id) orelse return;
    Pigeons.next(s, m, what.by);
    ui.status = if (m.state.pigeon.name.len == 0) "It plays nothing. The arrows choose one of the MIDI devices." else if (Pigeons.portOf(s, &m.state.pigeon.name)) |i|
        (if (i == 0) "Other programs see a MIDI device called Symbiosis. Listen to that there." else "Set CHANNEL as on the device. RETURN is the input of the interface that its sound comes in by.")
    else
        "";
}
pub fn draw(ui: *Ui, s: *const Session, m: *const Module, x: i32, y: i32, lines: i32) void {
    const p = m.state.pigeon;
    const there = Pigeons.portOf(s, &p.name) != null;
    // One that is not there is still remembered.
    panel.pick(ui, x, y, w, "PLAYS", if (p.name.len == 0) "No device" else p.name.text(), if (p.name.len == 0) style.dim else if (there) style.bright else style.red);
    for ([_]i32{ -1, 1 }, [_]i32{ x, x + w / 2 }) |by, left| ui.hit(left, y, w / 2, 48, .{ .pigeon = .{ .id = m.id, .by = by } });
    if (lines < 2) return;
    var buf: [48]u8 = undefined;
    const g = &ui.screen;
    const at = y + panel.line;
    if (p.layer == 0) ui.small(x + 4, at + 23, w - 8, 23, "WIDGET", style.teal, false, .{ .board = .{ .widget = .{ .open = m.id } } });
    if (p.name.len > 0 and !there) return g.text(.small, x + 5, at + 6, style.red, "This device is not there.");
    const says = if (Module.Pigeon.way(m) == null) "Its sound stays outside." else if (Pigeons.trip(m)) |ms| style.print(&buf, "Home after {d:.1} ms", .{ms}) else "Nothing comes in.";
    g.text(.small, x + 5, at + 6, style.dim, says);
}
