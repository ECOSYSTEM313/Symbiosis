//! Several modules that look like one. They stay ordinary modules with ordinary cables,
//! so everything that knows about knobs and jacks goes on working. All that they have
//! in common is a number and what the panel says that stands for them, and each of them
//! carries that along with its place on the rack. So undo, copies and files need no list
//! of their own.
const std = @import("std");
const Session = @import("session.zig");
const Project = @import("project.zig");
const Patch = @import("../rack/patch.zig");
const Module = @import("../rack/module.zig");
const Label = @import("../rack/label.zig");
const Bundle = @This();

/// No bundle has the number 0.
number: u32 = 0,
name: Label = .{},
/// Only the one panel is there to see.
folded: bool = false,
/// The settings of this module that are on the panel, and its jacks.
knobs: u128 = 0,
ins: u64 = 0,
outs: u64 = 0,

/// Further settings of a module cannot be on the panel.
pub const most_knobs = 128;
/// So many modules at most look like one.
pub const most = 48;
/// So many knobs and jacks at most fit on a panel.
pub const widest = 48;

pub fn on(b: *const Bundle) bool {
    return b.number != 0;
}
pub fn has(b: *const Bundle, index: usize) bool {
    return index < most_knobs and b.knobs >> @intCast(index) & 1 != 0;
}
pub fn hasJack(b: *const Bundle, output: bool, index: usize) bool {
    return index < 64 and (if (output) b.outs else b.ins) >> @intCast(index) & 1 != 0;
}
pub fn flip(b: *Bundle, index: usize) void {
    if (index < most_knobs) b.knobs ^= @as(u128, 1) << @intCast(index);
}
pub fn flipJack(b: *Bundle, output: bool, index: usize) void {
    if (index < 64) (if (output) &b.outs else &b.ins).* ^= @as(u64, 1) << @intCast(index);
}

/// What a module belongs to, or nothing.
pub fn of(s: *const Session, id: u32) ?*Bundle {
    for (s.places.items) |*p| if (p.id == id) return if (p.bundle.on()) &p.bundle else null;
    return null;
}
/// The number of the panel that a module is hidden behind.
pub fn hidden(s: *const Session, id: u32) ?u32 {
    const b = of(s, id) orelse return null;
    return if (b.folded) b.number else null;
}
/// The first of its modules, which stands for all of them.
pub fn first(s: *const Session, number: u32) ?*Session.Place {
    if (number == 0) return null;
    for (s.places.items) |*p| if (p.bundle.number == number) return p;
    return null;
}
pub fn members(s: *const Session, number: u32, out: *[most]u32) []const u32 {
    var n: usize = 0;
    if (number != 0) for (s.places.items) |*p| if (p.bundle.number == number and n < most) {
        out[n] = p.id;
        n += 1;
    };
    return out[0..n];
}
pub fn top(s: *const Session) u32 {
    var n: u32 = 0;
    for (s.places.items) |*p| n = @max(n, p.bundle.number);
    return n;
}
/// Whether a module can be behind a panel with others.
pub fn fits(s: *const Session, id: u32) bool {
    const m = s.patch.find(id) orelse return false;
    if (m.parent != 0 or s.fixed(id) or of(s, id) != null) return false;
    // The layers of external instruments belong to their track.
    return !(m.kind == .pigeon and m.state.pigeon.layer != 0);
}
/// Makes one of several modules, open at first. What is wired to others is on its panel
/// by itself.
pub fn gather(s: *Session, ids: []const u32, name: []const u8) !u32 {
    if (ids.len < 2) return error.NeedsMore;
    if (ids.len > most) return error.TooManyInside;
    for (ids) |id| if (!fits(s, id)) return error.NotInside;
    const number = std.math.add(u32, top(s), 1) catch return error.TooManyInside;
    for (s.places.items) |*p| if (std.mem.findScalar(u32, ids, p.id) != null) {
        p.bundle = .{ .number = number, .name = .from(name) };
    };
    return number;
}
/// Walk the rack by ownership, not by following the first input. That
/// includes parallel returns, control sources and instruments in all zones.
/// Existing bundles and protected track endpoints stay outside.
pub fn boxTrack(s: *Session, track: usize) !u32 {
    if (track > s.strips.items.len) return error.NotInside;
    const master = track == s.strips.items.len;
    const owner = if (master) 0 else s.strips.items[track].module.id;
    var ids: [most]u32 = undefined;
    var count: usize = 0;
    for (s.places.items) |place| {
        if (place.owner != owner or !fits(s, place.id)) continue;
        if (count == most) return error.TooManyInside;
        ids[count] = place.id;
        count += 1;
    }
    const name = if (master) "Master rack" else if (s.strips.items[track].name.len > 0) s.strips.items[track].name.text() else "Track rack";
    const number = try gather(s, ids[0..count], name);
    // Live cables expose boundary jacks automatically. A reusable premade
    // keeps internal cables only, so pin the boundaries on its face too.
    for (s.patch.cables.items) |cable| {
        const sends = within(s, number, cable.from);
        const receives = within(s, number, cable.to);
        if (sends == receives) continue;
        if (sends) {
            if (cable.output < 64) of(s, cable.from).?.outs |= @as(u64, 1) << @intCast(cable.output);
        } else if (cable.input < 64) {
            of(s, cable.to).?.ins |= @as(u64, 1) << @intCast(cable.input);
        }
    }
    // Give macro banks, layer levels and split returns first claim on a
    // short playable face. Panel editing can expose any other control.
    var room: usize = 16;
    for (0..2) |pass| for (ids[0..count]) |id| {
        if (room == 0) break;
        const m = s.patch.find(id).?;
        const b = of(s, id).?;
        if (pass == 0) {
            const spots: []const usize = switch (m.kind) {
                .macros => &.{ 0, 1, 2, 3, 4, 5, 6, 7 },
                .zones => &.{@import("../rack/zones.zig").mode},
                .blend => &.{ 0, 1, 2, 3 },
                .board_split => &.{ 1, 3, 4 },
                .board_return => &.{ 2, 3, 4 },
                else => continue,
            };
            for (spots) |i| {
                if (room == 0) break;
                b.flip(i);
                room -= 1;
            }
        } else if (b.knobs == 0 and m.kind != .plugin) {
            for ([_][]const u8{ "MIX", "CUTOFF", "GAIN", "LEVEL", "RATE", "AMOUNT", "SHIFT", "VOLUME" }) |key| {
                const i = m.settingIndex(key) orelse continue;
                if (i >= most_knobs or m.hides(i)) continue;
                b.flip(i);
                room -= 1;
                break;
            }
        }
    };
    fold(s, number, true);
    return number;
}

/// The modules stay, and each of them stands for itself again.
pub fn dissolve(s: *Session, number: u32) void {
    if (number != 0) for (s.places.items) |*p| if (p.bundle.number == number) {
        p.bundle = .{};
    };
}
pub fn fold(s: *Session, number: u32, folded: bool) void {
    if (number != 0) for (s.places.items) |*p| if (p.bundle.number == number) {
        p.bundle.folded = folded;
    };
}
pub fn rename(s: *Session, number: u32, name: Label) void {
    if (number != 0) for (s.places.items) |*p| if (p.bundle.number == number) {
        p.bundle.name = .from(name.text());
    };
}
/// All of it goes. Effects and MIDI devices leave their neighbours joined.
pub fn remove(s: *Session, number: u32) !void {
    var room: [most]u32 = undefined;
    const all = members(s, number, &room);
    if (all.len == 0) return;
    for (all) |id| s.takeOut(id);
    s.attend();
    try s.engine.publish(&s.patch);
}
/// Its modules keep their rows, counted from the first one.
pub fn move(s: *Session, number: u32, row: u16, before: ?u32) void {
    var room: [most]u32 = undefined;
    const all = members(s, number, &room);
    if (all.len == 0) return;
    // Before itself is where it is.
    if (before) |b| if (std.mem.findScalar(u32, all, b) != null) return;
    const old: i32 = first(s, number).?.row;
    for (all) |id| {
        const mine: i32 = for (s.places.items) |*p| {
            if (p.id == id) break p.row;
        } else continue;
        const to: u16 = @intCast(std.math.clamp(row + mine - old, 0, Session.rows - 1));
        s.moveModule(id, to, if (to == row) before else null);
    }
}

pub const Jack = struct { id: u32, output: bool, index: u8 };
/// What is on the panel, in the order of its modules. A jack with a cable that goes
/// somewhere else is there as well, or nobody could see where that goes.
pub fn jacks(s: *const Session, number: u32, output: bool, out: *[widest]Jack) []const Jack {
    var n: usize = 0;
    for (s.places.items) |*p| {
        if (number == 0 or p.bundle.number != number) continue;
        const m = s.patch.find(p.id) orelse continue;
        for (0..if (output) m.about.out.len else m.about.in.len) |i| {
            if (n == widest) return out[0..n];
            if (!m.shows(output, i)) continue;
            if (!p.bundle.hasJack(output, i) and !leaves(s, number, p.id, output, i)) continue;
            out[n] = .{ .id = p.id, .output = output, .index = @intCast(i) };
            n += 1;
        }
    }
    return out[0..n];
}
fn leaves(s: *const Session, number: u32, id: u32, output: bool, index: usize) bool {
    for (s.patch.cables.items) |c| {
        if (output and c.from == id and c.output == index) {
            if (!within(s, number, c.to)) return true;
        } else if (!output and c.to == id and c.input == index) {
            if (!within(s, number, c.from)) return true;
        }
    }
    return false;
}
pub fn within(s: *const Session, number: u32, id: u32) bool {
    const b = of(s, id) orelse return false;
    return b.number == number;
}
pub const Knob = struct { id: u32, index: u8 };
pub fn face(s: *const Session, number: u32, out: *[widest]Knob) []const Knob {
    var n: usize = 0;
    for (s.places.items) |*p| {
        if (number == 0 or p.bundle.number != number) continue;
        const m = s.patch.find(p.id) orelse continue;
        for (0..@min(m.params.len, most_knobs)) |i| if (n < widest and p.bundle.has(i) and !m.hides(i)) {
            out[n] = .{ .id = p.id, .index = @intCast(i) };
            n += 1;
        };
    }
    return out[0..n];
}

/// How a file says it. Settings go by their names, as everywhere.
pub const Told = struct {
    number: u32,
    name: []const u8 = "",
    folded: bool = false,
    knobs: []const []const u8 = &.{},
    ins: []const u16 = &.{},
    outs: []const u16 = &.{},
};
pub fn told(a: std.mem.Allocator, b: *const Bundle, m: *const Module) !?Told {
    if (!b.on()) return null;
    var names: std.ArrayList([]const u8) = .empty;
    for (m.about.params, 0..) |*p, i| if (b.has(i)) try names.append(a, p.name);
    return .{ .number = b.number, .name = try a.dupe(u8, b.name.text()), .folded = b.folded, .knobs = names.items, .ins = try listOf(a, b.ins), .outs = try listOf(a, b.outs) };
}
fn listOf(a: std.mem.Allocator, bits: u64) ![]const u16 {
    var all: std.ArrayList(u16) = .empty;
    for (0..64) |i| if (bits >> @intCast(i) & 1 != 0) try all.append(a, @intCast(i));
    return all.items;
}
/// What this version does not know is left out.
pub fn heard(t: *const Told, m: *const Module) Bundle {
    var b = Bundle{ .number = t.number, .name = .from(t.name), .folded = t.folded };
    if (!b.on()) return .{};
    for (t.knobs) |name| if (m.settingIndex(name)) |i| {
        if (i < most_knobs) b.knobs |= @as(u128, 1) << @intCast(i);
    };
    for (t.ins) |i| if (i < @min(64, m.about.in.len)) {
        b.ins |= @as(u64, 1) << @intCast(i);
    };
    for (t.outs) |i| if (i < @min(64, m.about.out.len)) {
        b.outs |= @as(u64, 1) << @intCast(i);
    };
    return b;
}
/// Copies come with the numbers of what they were made from. `above` is the highest one
/// from before.
pub fn renumber(p: *Session.Place, above: u32) void {
    if (p.bundle.on()) p.bundle.number +|= above;
}
