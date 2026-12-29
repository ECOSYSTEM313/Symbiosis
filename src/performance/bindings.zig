//! Presentation shared by the project editor and small-screen player.
//! Values come from the device every frame, including automation and CV.
const std = @import("std");
const Session = @import("../app/session.zig");
const Module = @import("../rack/module.zig");
const Panel = @import("../app/ui/panel.zig");
const Reins = @import("../app/ui/reins.zig");
const Layout = @import("layout.zig");
const Hands = @import("../app/hands.zig");

pub fn name(s: *const Session, slot: *const Layout.Slot, m: *const Module, buf: *[48]u8) []const u8 {
    if (slot.name.len != 0) return slot.name.text();
    if (m.kind == .macros) if (Reins.nameOf(s, m.id, slot.index, buf)) |str| return str;
    if (m.kind == .drums) return m.about.params[slot.index].name;
    return Panel.nameOf(m, slot.index) orelse m.about.params[slot.index].name;
}

pub fn value(m: *const Module, index: usize) f32 {
    return std.math.clamp(m.shareAt(index, m.heard(index)), 0, 1);
}

pub fn shown(m: *const Module, index: usize, buf: *[16]u8) []const u8 {
    return Panel.valueOf(m, index, buf);
}

/// Convert once at the edge, using the device's own scaled range.
pub fn set(s: *Session, slot: *const Layout.Slot, raw: u8) void {
    place(s, slot, @as(f32, @floatFromInt(@min(127, raw))) / 127);
}

/// The same for controllers with finer steps: a share of the whole way.
pub fn place(s: *Session, slot: *const Layout.Slot, fraction: f32) void {
    const m = slot.resolve(s) orelse return;
    Hands.pick(s, .{ .id = m.id, .index = slot.index }, @intFromFloat(@round(m.valueAt(slot.index, fraction))));
    if (m.kind == .channel) s.balance();
}

/// An endless knob: 128 steps are the whole way, and each one is at least the smallest
/// change that the device knows.
pub fn turn(s: *Session, slot: *const Layout.Slot, steps: i32) void {
    const m = slot.resolve(s) orelse return;
    if (steps == 0) return;
    const p = &m.about.params[slot.index];
    const now = m.baseNearest(slot.index);
    const share = m.shareAt(slot.index, @floatFromInt(now)) + @as(f32, @floatFromInt(steps)) / 128;
    var to: i32 = @intFromFloat(@round(m.valueAt(slot.index, std.math.clamp(share, 0, 1))));
    // Which way that is depends on the knob.
    const rises = m.valueAt(slot.index, 1) >= m.valueAt(slot.index, 0);
    if (to == now) to = std.math.clamp(now + @as(i32, if ((steps > 0) == rises) 1 else -1), p.min, p.max);
    Hands.pick(s, .{ .id = m.id, .index = slot.index }, to);
    if (m.kind == .channel) s.balance();
}
