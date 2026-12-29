//! The control surface belongs to the project. Only stable knob references
//! and labels are kept here. Every view reads the rack for the current value.
const std = @import("std");
const Session = @import("../app/session.zig");
const Module = @import("../rack/module.zig");
const Label = @import("../rack/label.zig");
const Drum = @import("../rack/drum.zig");
const Plugin = Module.Plugin;
const Layout = @This();

pub const Kind = enum { knob, fader, button };
pub const Slot = struct {
    id: u32 = 0,
    index: u16 = 0,
    kind: Kind = .knob,
    name: Label = .{},
    /// A plug-in's numbered knob may point to another parameter later.
    /// Never retarget a performance control when the panel is reassigned.
    parameter: ?u32 = null,

    pub fn bind(slot: *Slot, s: *const Session, id: u32, index: usize) bool {
        const m = s.patch.find(id) orelse return false;
        if (!allowed(m, index)) return false;
        slot.index = std.math.cast(u16, index) orelse return false;
        slot.id = id;
        slot.parameter = if (pluginKnob(m, index)) |k| parameterOf(m, k) else null;
        return true;
    }

    pub fn resolve(slot: *const Slot, s: *const Session) ?*Module {
        if (slot.id == 0) return null;
        const m = s.patch.find(slot.id) orelse return null;
        if (!allowed(m, slot.index)) return null;
        if (pluginKnob(m, slot.index)) |k| {
            if (slot.parameter == null or parameterOf(m, k) != slot.parameter) return null;
        }
        return m;
    }

    pub fn allowed(m: *const Module, index: usize) bool {
        // Tape MONITOR can open a live input and cause feedback. Fixed
        // routing, hidden controls and coupled SOLO use the rack rules.
        if (m.kind == .tape or !m.moves(index)) return false;
        if (m.state == .protein and m.state.protein.knobName(index) == null) return false;
        if (pluginKnob(m, index)) |k| if (parameterOf(m, k) == null) return false;
        if (m.parent != 0 and index >= Drum.onPad(Module.synthOf(m.kind) orelse return false, m.params.len)) return false;
        const p = &m.about.params[index];
        return p.min < p.max;
    }

    fn pluginKnob(m: *const Module, index: usize) ?usize {
        if (m.kind != .plugin) return null;
        if (Plugin.knobAt(index)) |k| return k;
        if (index >= Plugin.amountAt(0) and index < Plugin.first_knob) return index - Plugin.amountAt(0);
        return Plugin.amountOf(index);
    }

    fn parameterOf(m: *const Module, k: usize) ?u32 {
        const p = m.state.plugin;
        if (p.core == null) return p.missed.knobs[k];
        return p.parameters[p.aim(k) orelse return null].id;
    }
};
pub const Bank = struct {
    name: Label = .{},
    slots: [8]Slot = @splat(.{}),
};

banks: [4]Bank = @splat(.{}),
bubble: bool = false,
bubble_bank: u2 = 0,
/// Position in thousandths of the available travel, independent of monitor size.
x: u16 = 1000,
y: u16 = 0,

pub fn same(a: *const Layout, b: *const Layout) bool {
    if (a.bubble != b.bubble or a.bubble_bank != b.bubble_bank or a.x != b.x or a.y != b.y) return false;
    for (&a.banks, &b.banks) |*l, *r| {
        if (!std.mem.eql(u8, l.name.text(), r.name.text())) return false;
        for (&l.slots, &r.slots) |*u, *v| {
            if (u.id != v.id or u.index != v.index or u.kind != v.kind or u.parameter != v.parameter or
                !std.mem.eql(u8, u.name.text(), v.name.text())) return false;
        }
    }
    return true;
}

pub fn contains(a: *const Layout, id: u32, index: usize) bool {
    for (&a.banks) |*b| for (&b.slots) |*slot| {
        if (slot.id == id and slot.index == index) return true;
    };
    return false;
}

pub fn rename(a: *Layout, old: u32, new: u32) void {
    for (&a.banks) |*b| for (&b.slots) |*slot| {
        if (slot.id == old) slot.id = new;
    };
}

pub fn prune(a: *Layout, s: *const Session) void {
    for (&a.banks) |*b| for (&b.slots) |*slot| {
        if (slot.id != 0 and s.patch.find(slot.id) == null) slot.* = .{};
    };
}
