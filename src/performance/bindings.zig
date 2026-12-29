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
    const m = slot.resolve(s) orelse return;
    const fraction = @as(f32, @floatFromInt(@min(127, raw))) / 127;
    Hands.pick(s, .{ .id = m.id, .index = slot.index }, @intFromFloat(@round(m.valueAt(slot.index, fraction))));
    if (m.kind == .channel) s.balance();
}
