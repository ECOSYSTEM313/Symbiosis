//! Both images enumerate as "PRO 800". Only an explicit choice selects the
//! alternate NRPN table. No flash, program change, or patch-write commands.
const std = @import("std");
const Midi = @import("midi.zig");
const Session = @import("session.zig");
const Module = @import("../rack/module.zig");
const Widget = @import("widget.zig");
const Profiles = @import("midi_profiles.zig");

pub const Firmware = enum {
    factory,
    klaine,

    pub fn title(self: Firmware) []const u8 {
        return if (self == .factory) "PRO-800" else "PRO-8000";
    }
};

pub fn profile() *const Profiles.Profile {
    return Profiles.match("PRO 800").?;
}

pub fn matches(name: []const u8) bool {
    const plain = if (std.ascii.startsWithIgnoreCase(name, "Behringer ")) name[10..] else name;
    for ([_][]const u8{ "PRO 800", "PRO-800", "PRO800", "PRO 800 MIDI", "USB PRO 800 MIDI", "PRO 800 PRO 800" }) |label| {
        if (std.ascii.eqlIgnoreCase(plain, label)) return true;
    }
    return false;
}

fn port(m: *const Midi, side: Midi.Side) ?u8 {
    const slots = m.slots.getPtrConst(side);
    var found: ?u8 = null;
    for (slots.items[0..slots.count], 0..) |*s, i| {
        if (i == Midi.own or s.endpoint == 0) continue;
        const label = s.name.text();
        if (matches(label)) {
            if (found != null) return null;
            found = @intCast(i);
        } else if (Profiles.match(label) == profile()) {
            // Includes a numbered second instance. No automatic guessing.
            return null;
        }
    }
    return found;
}

pub const Ports = struct {
    input: u8,
    output: u8,
    source: u32,
    destination: u32,
    uid: i32,
    output_uid: i32,

    pub fn find(m: *const Midi) ?Ports {
        const i = port(m, .in) orelse return null;
        const o = port(m, .out) orelse return null;
        const src = &m.slots.getPtrConst(.in).items[i];
        const dst = &m.slots.getPtrConst(.out).items[o];
        return .{ .input = i, .output = o, .source = src.endpoint, .destination = dst.endpoint, .uid = src.unique, .output_uid = dst.unique };
    }
    pub fn connected(p: Ports, m: *const Midi) bool {
        return !m.stale.load(.acquire) and std.meta.eql(p, find(m) orelse return false);
    }
};

pub fn existing(s: *const Session, ch: u4) ?*Module {
    for (s.patch.modules.items) |m| {
        if (m.kind == .pigeon and m.get(0) == ch and matches(m.state.pigeon.name.text())) return m;
    }
    return null;
}

pub fn panel(allocator: std.mem.Allocator, m: *const Midi, ch: u4, fw: Firmware) !Widget.Device {
    const ports = Ports.find(m) orelse return error.NoSuchPort;
    var d = try layout(allocator, ch, fw, m.slots.getPtrConst(.out).items[ports.output].name);
    d.input = m.slots.getPtrConst(.in).items[ports.input].name;
    for (d.pages[0..d.count]) |*page| {
        for (&page.inputs) |*in| if (in.*) |*src| {
            src.device = d.input;
            src.input = ports.uid;
            src.channel = ch;
        };
    }
    return d;
}

/// Existing sessions can be edited offline. This template never binds an input.
pub fn layout(allocator: std.mem.Allocator, ch: u4, fw: Firmware, out: @import("../rack/label.zig")) !Widget.Device {
    const bytes: []const u8 = if (fw == .factory) @embedFile("pro800_widget") else @embedFile("pro8000_widget");
    var d = try Widget.parse(allocator, bytes, null);
    d.out = out;
    d.channel = ch;
    for (d.pages[0..d.count]) |*page| {
        page.config.name = d.out;
        page.config.channel = ch;
    }
    return d;
}

/// Symbiosis extension v1. This is the only query we send. A wrong token,
/// unknown layout, or incomplete snapshot never replaces editor values.
const prefix = [_]u8{ 0xf0, 0, 0x20, 0x32, 0, 1, 0x24, 0, 0x41, 'S', 'Y', 'M', 1 };
pub fn request(token: u7) [15]u8 {
    return prefix ++ [_]u8{ token, 0xf7 };
}
pub const Snapshot = struct {
    pub const count = 36;
    pub const size = 19 + count * 4 + 1;
    version: [3]u8,
    links: u7,
    knobs: [2][count]u14,

    pub fn read(bytes: []const u8, token: u7) ?Snapshot {
        if (bytes.len != size or !std.mem.startsWith(u8, bytes, &prefix) or bytes[13] != token or
            bytes[18] != count or bytes[size - 1] != 0xf7) return null;
        for (bytes[1 .. size - 1]) |v| if (v > 127) return null;
        var result: Snapshot = .{ .version = bytes[14..17].*, .links = @intCast(bytes[17]), .knobs = undefined };
        var index: usize = 19;
        for (&result.knobs) |*layer| for (layer) |*v| {
            v.* = @as(u14, bytes[index]) * 128 + bytes[index + 1];
            index += 2;
        };
        return if (result.valid()) result else null;
    }
    pub fn valid(x: *const Snapshot) bool {
        for (x.version) |v| if (v > 127) return false;
        for ([_]usize{ 8, 13, 14, 15, 21, 22, 25 }) |id| {
            if (x.knobs[0][id] != x.knobs[1][id]) return false;
        }
        return true;
    }

    pub fn populate(x: *const Snapshot, d: *Widget.Device) !void {
        if (!std.mem.eql(u8, d.name.text(), Firmware.klaine.title())) return error.InvalidWidget;
        for (d.pages[0..d.count]) |*page| {
            for (&page.config.slots, &page.values) |*slot, *v| {
                if (slot.mode == .off) continue;
                const layer = slot.number >> 7;
                const id = slot.number & 127;
                if (slot.mode != .nrpn or layer < 1 or layer > 3 or id >= count or id == 20) return error.InvalidWidget;
                v.* = x.knobs[@intFromBool(layer == 2)][id];
            }
        }
    }
};

pub const check = Widget.check;
pub const apply = Widget.apply;
