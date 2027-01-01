//! Korg minilogue xd. The USB keyboard and synth have *different* names.
//! The MIDI IN and MIDI OUT jacks on the back are for other instruments.
const std = @import("std");
const Midi = @import("midi.zig");
const Profiles = @import("midi_profiles.zig");
const Widget = @import("widget.zig");
const Session = @import("session.zig");
const Module = @import("../rack/module.zig");
const Courier = Module.Courier;

pub const title = "minilogue xd";
pub const input = "minilogue xd KBD/KNOB";
pub const output = "minilogue xd SOUND";
pub const library = @import("xd_library");
pub const params = library.all[0].params;
pub const pages = [_][]const u8{ "TONE", "MULTI", "VCO", "MOD", "XD FX", "TIDE" };
const colors = [_]u32{ 0xffac5e, 0x4fe1be, 0x86baff, 0xd093ff, 0xff8697, 0x59d9e7 };
pub const Action = enum { reveal, librarian, cli, upload };

pub fn isPort(name: []const u8, side: Midi.Side) bool {
    const base = if (std.ascii.startsWithIgnoreCase(name, "KORG ")) name[5..] else name;
    return std.ascii.eqlIgnoreCase(base, if (side == .in) input else output);
}

pub fn port(m: *const Midi, side: Midi.Side) ?u8 {
    const slots = m.slots.getPtrConst(side);
    var found: ?u8 = null;
    for (slots.items[0..slots.count], 0..) |*slot, i| {
        if (i == Midi.own or slot.endpoint == 0) continue;
        const name = slot.name.text();
        if (std.mem.findScalarLast(u8, name, ' ')) |at| {
            if (isPort(name[0..at], side) and at + 1 < name.len) {
                for (name[at + 1 ..]) |c| {
                    if (!std.ascii.isDigit(c)) break;
                } else return null;
            }
        }
        if (!isPort(name, side)) continue;
        if (found != null) return null;
        found = @intCast(i);
    }
    return found;
}

pub fn existing(s: *const Session, channel: u4) ?*Module {
    for (s.patch.modules.items) |m| {
        if (m.kind == .pigeon and m.get(0) == channel and isPort(m.state.pigeon.name.text(), .out)) return m;
    }
    return null;
}

pub fn profile() *const Profiles.Profile {
    return Profiles.match(title).?;
}

/// The selector pair edits the active program. It has no place in a page
/// that sends all controls on arm and it never writes a flash slot.
pub fn select(channel: u4, slot: u4) [6]u8 {
    const status = 0xb0 | @as(u8, channel);
    return .{ status, 53, 127, status, 103, @as(u8, slot) * 8 };
}

pub fn panel(m: *const Midi, ch: u4) !Widget.Device {
    const src = &m.slots.getPtrConst(.in).items[port(m, .in) orelse return error.NoSuchPort];
    const dst = &m.slots.getPtrConst(.out).items[port(m, .out) orelse return error.NoSuchPort];
    var d = Widget.Device{ .name = .from(title), .out = dst.name, .input = src.name, .channel = ch, .accent = colors[0], .count = pages.len };
    for (pages[0..5], 0..) |name, i| {
        const page = &d.pages[i];
        page.config = .{ .name = d.out, .channel = ch, .title = .from(name), .accent = colors[i] };
        for (profile().bankAt(i), 0..) |param, j| {
            const hi = Courier.xdCCNumber(param.number);
            const slot = &page.config.slots[j];
            slot.* = .{ .name = .from(param.name), .number = param.number, .mode = if (hi) .xd_cc else .cc };
            if ((i == 0 and j >= 4) or (i == 1 and j >= 2 and j <= 4) or i == 4) slot.style = .fader;
            page.values[j] = switch (param.number) {
                54 => Courier.xdCCValue(409),
                43, 44, 104 => Courier.xdCCValue(512),
                else => 8192,
            };
            page.inputs[j] = .{ .device = src.name, .input = src.unique, .channel = ch, .kind = .control, .number = param.number, .top = if (hi) 1023 else 127 };
        }
    }
    setVoice(&d, 1);
    return d;
}

pub fn resource(slot: u4) ?[:0]const u8 {
    inline for (library.all, 1..) |voice, i| {
        if (slot == i) return if (i == 1) "Symbiosis" else std.fmt.comptimePrint("{s}", .{voice.name});
    }
    return null;
}

fn voicePage(out: @import("../rack/label.zig"), ch: u4, slot: u4) Widget.Page {
    var page = Widget.Page{};
    page.config = .{ .name = out, .channel = ch, .title = .from("USER"), .accent = colors[5] };
    const spec = library.bySlot(slot) orelse return page;
    page.config.title = .from(if (slot == 1) pages[5] else spec.name);
    for (spec.params, spec.defaults, 0..) |name, percent, i| {
        page.config.slots[i] = .{ .name = .from(name), .number = @intCast(i + 1), .mode = .xd_user, .column = @intCast(i + 1) };
        page.values[i] = Courier.xdValue(percent);
    }
    return page;
}

pub fn setVoice(d: *Widget.Device, slot: u4) void {
    d.pages[5] = voicePage(d.out, d.channel, slot);
}

/// Only follow slot changes on an unmodified factory USER page. An edited
/// panel belongs to its author. Keep its assignments and automation intact.
pub fn retarget(s: *Session, ch: u4, slot: u4) void {
    const host = existing(s, ch) orelse return;
    const strip = s.stripOf(host.id) orelse return;
    var room: [Session.longest]u32 = undefined;
    const devices = s.devices(strip, &room);
    if (devices.len != pages.len) return;
    const m = s.patch.find(devices[5]) orelse return;
    if (m.kind != .courier) return;
    const c = m.state.courier;
    const old = c.config;
    if (old.channel != ch or !isPort(old.name.text(), .out)) return;
    for (0..library.all.len + 1) |i| {
        const previous = voicePage(old.name, ch, @intCast(i));
        if (!std.meta.eql(old, previous.config)) continue;
        c.arm(false);
        if (slot == i) return;
        const next = voicePage(old.name, ch, slot);
        c.configure(next.config) catch return;
        for (next.values[0..6], 0..) |value, j| {
            if (m.get(j) == previous.values[j]) m.set(j, value);
        }
        return;
    }
}
