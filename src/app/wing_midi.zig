//! Behringer WING MIDI Remote Control. These messages belong on the general
//! USB MIDI port, distinct from the MCU DAW surface. WING Remote Protocols
//! 3.1 pp. 137–143, 232–233. All strip, FX, layer, subcontrol, scene and tag
//! numbers are one-based. Wire channels and data bytes are zero-based.
//! https://cdn-media.empowertribe.com/2106004e217b8eb2639d93672823eef5/WING_Remote-Protocols-3.1-03.pdf#page=137
const std = @import("std");

pub const Group = enum {
    ch,
    aux,
    bus,
    main,
    matrix,
    dca,
    mute_group,
    fx,
    custom,

    pub fn count(group: Group) u8 {
        return switch (group) {
            .ch => 40,
            .aux, .matrix, .mute_group => 8,
            .bus, .dca, .fx, .custom => 16,
            .main => 4,
        };
    }
    pub fn title(group: Group) []const u8 {
        return switch (group) {
            .ch => "CH",
            .aux => "AUX",
            .bus => "BUS",
            .main => "MAIN",
            .matrix => "MATRIX",
            .dca => "DCA",
            .mute_group => "MUTE GROUP",
            .fx => "FX",
            .custom => "CUSTOM",
        };
    }
    pub fn node(group: Group) []const u8 {
        return switch (group) {
            .matrix => "mtx",
            .mute_group => "mgrp",
            .custom => "",
            else => @tagName(group),
        };
    }
};

pub const Field = enum { fader, mute, pan, insert, mix, model, parameter, rotary, button };
pub const Address = struct { channel: u4, number: u7 };
pub const Event = struct { control: Control, value: u7 };

pub fn parameters(fx: u8) u8 {
    return switch (fx) {
        1...8 => 32,
        9...16 => 33,
        else => 0,
    };
}

// A common 76-position CC map. Entries 1..40 cover input channels; each
// of the 16 custom layers takes four positions. FX slots 1..8 and 9..16
// share channels but occupy different, disjoint parts of this map.
fn number(position: u8) u7 {
    return @intCast(switch (position) {
        1...20 => position + 11,
        21...40 => position + 23,
        41...66 => position + 29,
        67...76 => position + 35,
        else => unreachable,
    });
}

fn positionOf(cc: u8) ?u8 {
    return switch (cc) {
        12...31 => cc - 11,
        44...63 => cc - 23,
        70...95 => cc - 29,
        102...111 => cc - 35,
        else => null,
    };
}

pub const Control = struct {
    group: Group,
    index: u8,
    field: Field,
    sub: u8 = 0,

    pub fn cc(self: Control) ?Address {
        const i = self.index;
        if (i == 0 or i > self.group.count()) return null;
        if (self.sub != 0 and self.field != .parameter and self.field != .rotary) return null;
        switch (self.group) {
            .ch, .aux, .bus, .main, .matrix => {
                const offset: u8 = switch (self.group) {
                    .ch => 0,
                    .aux => 40,
                    .bus => 48,
                    .main => 64,
                    .matrix => 68,
                    else => unreachable,
                };
                return .{ .channel = switch (self.field) {
                    .fader => 0,
                    .mute => 1,
                    .pan => 2,
                    else => return null,
                }, .number = number(i + offset) };
            },
            .dca => return .{ .channel = switch (self.field) {
                .fader => 3,
                .mute => 4,
                else => return null,
            }, .number = number(i) },
            .mute_group => return if (self.field == .mute) .{ .channel = 4, .number = number(i + 16) } else null,
            .fx => {
                const position: u8 = switch (self.field) {
                    .insert => 1,
                    .mix => 2,
                    .model => 3,
                    .parameter => if (self.sub != 0 and self.sub <= parameters(i)) 3 + self.sub else return null,
                    else => return null,
                };
                return .{ .channel = @intCast(8 + (i - 1) % 8), .number = number(if (i > 8) position + 40 else position) };
            },
            .custom => {
                if (self.field != .rotary or self.sub == 0 or self.sub > 4) return null;
                return .{ .channel = 5, .number = number(4 * (i - 1) + self.sub) };
            },
        }
    }

    /// Pass a raw seven-bit position. Custom buttons use Note On, with
    /// velocity zero for release. Other fields use controller changes.
    pub fn send(self: Control, value: u7) ?[3]u8 {
        if (self.group == .custom and self.field == .button) {
            if (self.index == 0 or self.index > 16 or self.sub == 0 or self.sub > 8) return null;
            return .{ 0x95, (self.index - 1) * 8 + self.sub - 1, value };
        }
        const a = self.cc() orelse return null;
        return .{ 0xb0 | @as(u8, a.channel), a.number, value };
    }

    /// The FX parameter names depend on the current plug-in. There is no
    /// generic equivalence between the indexed MIDI CCs and those leaves.
    pub fn path(self: Control, buf: []u8) ?[]const u8 {
        _ = self.cc() orelse return null;
        const leaf: []const u8 = switch (self.field) {
            .fader => "fdr",
            .pan => "pan",
            .mute => "mute",
            .model => "mdl",
            else => return null,
        };
        return std.fmt.bufPrint(buf, "/{s}.{d}.{s}", .{ self.group.node(), self.index, leaf }) catch null;
    }
};

/// Parse one complete control message. The desk's custom controls are
/// receive-only; decoding them does not imply the desk echoes them.
pub fn decode(bytes: []const u8) ?Event {
    if (bytes.len != 3 or bytes[1] >= 128 or bytes[2] >= 128) return null;
    const b = bytes[1];
    const v: u7 = @intCast(bytes[2]);
    if (bytes[0] == 0x95 or bytes[0] == 0x85) return .{
        .control = .{ .group = .custom, .index = b / 8 + 1, .field = .button, .sub = b % 8 + 1 },
        .value = if (bytes[0] == 0x85) 0 else v,
    };
    const p = positionOf(b) orelse return null;
    const control: Control = switch (bytes[0]) {
        0xb0...0xb2 => blk: {
            const group: Group, const offset: u8 = switch (p) {
                1...40 => .{ .ch, 0 },
                41...48 => .{ .aux, 40 },
                49...64 => .{ .bus, 48 },
                65...68 => .{ .main, 64 },
                69...76 => .{ .matrix, 68 },
                else => return null,
            };
            break :blk .{ .group = group, .index = p - offset, .field = switch (bytes[0]) {
                0xb0 => .fader,
                0xb1 => .mute,
                else => .pan,
            } };
        },
        0xb3 => if (p <= 16) .{ .group = .dca, .index = p, .field = .fader } else return null,
        0xb4 => if (p <= 16) .{ .group = .dca, .index = p, .field = .mute } else if (p <= 24) .{ .group = .mute_group, .index = p - 16, .field = .mute } else return null,
        0xb5 => if (p <= 64) .{ .group = .custom, .index = (p - 1) / 4 + 1, .field = .rotary, .sub = (p - 1) % 4 + 1 } else return null,
        0xb8...0xbf => blk: {
            if (p > 35 and p <= 40) return null;
            const pos = if (p > 40) p - 40 else p;
            const slot = bytes[0] - 0xb8 + @as(u8, if (p > 40) 9 else 1);
            break :blk .{ .group = .fx, .index = slot, .field = switch (pos) {
                1 => .insert,
                2 => .mix,
                3 => .model,
                else => .parameter,
            }, .sub = pos -| 3 };
        },
        else => return null,
    };
    return .{ .control = control, .value = v };
}

/// Explicit show actions are separate from ordinary controls. CC 0 and
/// program change belong together. Always include the bank, even bank 0.
pub fn recall(tag: bool, index: u16) ?[5]u8 {
    if (index == 0 or index > @as(u16, if (tag) 16384 else 1000)) return null;
    const k = index - 1;
    return .{ if (tag) 0xb7 else 0xb6, 0, @intCast(k >> 7), if (tag) 0xc7 else 0xc6, @intCast(k & 127) };
}
pub const Show = enum(u7) { go = 0, prev = 1, next = 2, go_prev = 3, go_next = 4 };
pub fn show(action: Show) [2]u8 {
    return .{ 0xc8, @backingInt(action) };
}

const header = [_]u8{ 0xf0, 0, 0x20, 0x32, 0x57 };
pub const identify = header ++ [_]u8{ 0x00, 0xf7 };
pub const max_path = 160;
pub const max_value = 64;
pub const max_request = header.len + 1 + max_path + 1 + max_value + 1;

/// A single absolute path in WING node notation. Empty segments move up
/// the tree and are only legal in bulk commands, which we do not create.
fn validPath(path: []const u8) bool {
    if (path.len < 2 or path.len > max_path or path[0] != '/') return false;
    var segments = std.mem.splitScalar(u8, path[1..], '.');
    while (segments.next()) |segment| {
        if (segment.len == 0 or std.mem.eql(u8, segment, "$")) return false;
        for (segment, 0..) |c, i| if (!std.ascii.isAlphanumeric(c) and c != '_' and c != '-' and !(i == 0 and c == '$')) return false;
    }
    return true;
}
fn validValue(value: []const u8) bool {
    if (value.len == 0 or value.len > max_value or std.mem.trim(u8, value, " ").len == 0) return false;
    for (value) |c| switch (c) {
        'a'...'z', 'A'...'Z', '0'...'9', ' ', '_', '+', '-', '.', '%' => {},
        else => return false,
    };
    return true;
}

fn frame(command: u7, path: []const u8, value: ?[]const u8, buf: []u8) ?[]const u8 {
    if (!validPath(path)) return null;
    const n = header.len + 1 + path.len + (if (value) |v| 1 + v.len else 0) + 1;
    if (buf.len < n) return null;
    @memcpy(buf[0..header.len], &header);
    buf[header.len] = command;
    const begin = header.len + 1;
    @memcpy(buf[begin..][0..path.len], path);
    if (value) |v| {
        const offset = begin + path.len;
        buf[offset] = '=';
        @memcpy(buf[offset + 1 ..][0..v.len], v);
    }
    buf[n - 1] = 0xf7;
    return buf[0..n];
}
pub fn read(path: []const u8, buf: []u8) ?[]const u8 {
    return frame(0x03, path, null, buf);
}
pub fn describe(path: []const u8, buf: []u8) ?[]const u8 {
    return frame(0x05, path, null, buf);
}
/// One assignment only. Caller is responsible for checking write permission,
/// that the leaf is writable, and its engineering-unit type and range.
pub fn write(path: []const u8, value: []const u8, buf: []u8) ?[]const u8 {
    if (!validValue(value)) return null;
    return frame(0x02, path, value, buf);
}

pub const Identity = struct {
    ip: []const u8,
    name: []const u8,
    model: []const u8,
    serial: []const u8,
    version: []const u8,

    fn parse(text: []const u8) ?Identity {
        var it = std.mem.splitScalar(u8, text, ',');
        if (!std.mem.eql(u8, it.next() orelse return null, "WING")) return null;
        const id = Identity{
            .ip = it.next() orelse return null,
            .name = it.next() orelse return null,
            .model = it.next() orelse return null,
            .serial = it.next() orelse return null,
            .version = it.next() orelse return null,
        };
        if (it.next() != null or id.model.len == 0 or id.version.len == 0) return null;
        return id;
    }
};

/// Slices borrow the full input frame. A value reply has no request ID or
/// address. Callers must serialize requests and scope replies to one port.
pub const Reply = union(enum) {
    identity: Identity,
    value: []const u8,
    description: []const u8,
    failure: []const u8,
};

pub fn reply(bytes: []const u8) ?Reply {
    if (bytes.len < header.len + 2 or !std.mem.startsWith(u8, bytes, &header) or bytes[bytes.len - 1] != 0xf7) return null;
    const command = bytes[header.len];
    const text = bytes[header.len + 1 .. bytes.len - 1];
    for (text) |c| if (!std.ascii.isPrint(c) and !(command == 6 and (c == '\n' or c == '\r' or c == '\t'))) return null;
    return switch (command) {
        1 => .{ .identity = Identity.parse(text) orelse return null },
        4 => .{ .value = text },
        6 => .{ .description = text },
        7 => if (text.len > 0) .{ .failure = text } else null,
        else => null,
    };
}

const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const same = std.testing.expectEqualStrings;
const eqlBytes = std.testing.expectEqualSlices;

fn wire(address: Control, packet: [3]u8) !void {
    try equal(packet, address.send(@intCast(packet[2])).?);
    const event = decode(&packet) orelse return error.BadPacket;
    try equal(address, event.control);
    try equal(packet[2], event.value);
}

test "WING USB MIDI exact channel, AUX, bus, main, matrix, DCA and mute group boundaries" {
    try wire(.{ .group = .ch, .index = 1, .field = .fader }, .{ 0xb0, 12, 91 });
    try wire(.{ .group = .ch, .index = 20, .field = .fader }, .{ 0xb0, 31, 74 });
    try wire(.{ .group = .ch, .index = 21, .field = .mute }, .{ 0xb1, 44, 127 });
    try wire(.{ .group = .ch, .index = 40, .field = .pan }, .{ 0xb2, 63, 64 });
    try wire(.{ .group = .aux, .index = 1, .field = .fader }, .{ 0xb0, 70, 0 });
    try wire(.{ .group = .bus, .index = 16, .field = .mute }, .{ 0xb1, 93, 0 });
    try wire(.{ .group = .main, .index = 2, .field = .pan }, .{ 0xb2, 95, 127 });
    try wire(.{ .group = .main, .index = 3, .field = .mute }, .{ 0xb1, 102, 127 });
    try wire(.{ .group = .matrix, .index = 8, .field = .mute }, .{ 0xb1, 111, 127 });
    try wire(.{ .group = .dca, .index = 16, .field = .fader }, .{ 0xb3, 27, 99 });
    try wire(.{ .group = .dca, .index = 1, .field = .mute }, .{ 0xb4, 12, 0 });
    try wire(.{ .group = .mute_group, .index = 1, .field = .mute }, .{ 0xb4, 28, 127 });
    try wire(.{ .group = .mute_group, .index = 5, .field = .mute }, .{ 0xb4, 44, 127 });
    try wire(.{ .group = .mute_group, .index = 8, .field = .mute }, .{ 0xb4, 47, 0 });
}

test "WING USB MIDI FX pairs on channel 9-16 and custom layers on channel 6" {
    try wire(.{ .group = .fx, .index = 1, .field = .insert }, .{ 0xb8, 12, 127 });
    try wire(.{ .group = .fx, .index = 2, .field = .mix }, .{ 0xb9, 13, 86 });
    try wire(.{ .group = .fx, .index = 3, .field = .model }, .{ 0xba, 14, 35 });
    try wire(.{ .group = .fx, .index = 1, .field = .parameter, .sub = 17 }, .{ 0xb8, 31, 118 });
    try wire(.{ .group = .fx, .index = 1, .field = .parameter, .sub = 18 }, .{ 0xb8, 44, 10 });
    try wire(.{ .group = .fx, .index = 8, .field = .parameter, .sub = 32 }, .{ 0xbf, 58, 107 });
    try wire(.{ .group = .fx, .index = 9, .field = .insert }, .{ 0xb8, 70, 127 });
    try wire(.{ .group = .fx, .index = 16, .field = .parameter, .sub = 23 }, .{ 0xbf, 95, 64 });
    try wire(.{ .group = .fx, .index = 16, .field = .parameter, .sub = 24 }, .{ 0xbf, 102, 64 });
    try wire(.{ .group = .fx, .index = 16, .field = .parameter, .sub = 33 }, .{ 0xbf, 111, 127 });
    try wire(.{ .group = .custom, .index = 6, .field = .rotary, .sub = 1 }, .{ 0xb5, 44, 99 });
    try wire(.{ .group = .custom, .index = 16, .field = .rotary, .sub = 4 }, .{ 0xb5, 93, 97 });
    try wire(.{ .group = .custom, .index = 16, .field = .button, .sub = 8 }, .{ 0x95, 127, 127 });
    try wire(.{ .group = .custom, .index = 1, .field = .button, .sub = 1 }, .{ 0x95, 0, 0 });
    try equal(0, decode(&.{ 0x85, 127, 127 }).?.value);
}

test "WING USB MIDI all valid controls round-trip and reject unused MIDI values" {
    var total: usize = 0;
    for (0..16) |ch| {
        for (0..128) |cc| {
            const packet = [3]u8{ @intCast(0xb0 + ch), @intCast(cc), 56 };
            if (decode(&packet)) |event| {
                try equal(packet, event.control.send(event.value).?);
                total += 1;
            }
        }
    }
    try equal(76 * 3 + 16 * 2 + 8 + 64 + 8 * (35 + 36), total);
    for ([_][]const u8{ &.{}, &.{ 0xb0, 12 }, &.{ 0xb0, 12, 13, 0 }, &.{ 0xb0, 12, 128 }, &.{ 0xb0, 128, 0 }, &.{ 0xb1, 0, 3 }, &.{ 0xb8, 59, 2 }, &.{ 0xb6, 0, 1 }, &.{ 0x94, 30, 91 }, &.{ 0xf0, 0, 0xf7 } }) |message| try expect(decode(message) == null);
    for ([_]Control{
        .{ .group = .ch, .index = 0, .field = .mute },
        .{ .group = .ch, .index = 41, .field = .mute },
        .{ .group = .dca, .index = 12, .field = .pan },
        .{ .group = .mute_group, .index = 8, .field = .fader },
        .{ .group = .matrix, .index = 1, .field = .fader, .sub = 1 },
        .{ .group = .fx, .index = 8, .field = .parameter, .sub = 33 },
        .{ .group = .fx, .index = 16, .field = .parameter, .sub = 34 },
        .{ .group = .fx, .index = 10, .field = .parameter, .sub = 0 },
        .{ .group = .custom, .index = 16, .field = .rotary, .sub = 5 },
        .{ .group = .custom, .index = 17, .field = .button, .sub = 2 },
        .{ .group = .custom, .index = 1, .field = .button, .sub = 0 },
    }) |c| try expect(c.send(127) == null);
}

test "WING USB MIDI scene and tag recall always send an explicit bank" {
    try equal([5]u8{ 0xb6, 0, 0, 0xc6, 0 }, recall(false, 1).?);
    try equal([5]u8{ 0xb6, 0, 0, 0xc6, 127 }, recall(false, 128).?);
    try equal([5]u8{ 0xb6, 0, 1, 0xc6, 0 }, recall(false, 129).?);
    try equal([5]u8{ 0xb6, 0, 7, 0xc6, 103 }, recall(false, 1000).?);
    try equal([5]u8{ 0xb7, 0, 1, 0xc7, 0 }, recall(true, 129).?);
    try equal([5]u8{ 0xb7, 0, 127, 0xc7, 127 }, recall(true, 16384).?);
    try expect(recall(true, 0) == null and recall(false, 1001) == null and recall(true, 16385) == null);
    for (std.enums.values(Show), 0..) |act, i| try equal([2]u8{ 0xc8, @intCast(i) }, show(act));
}

test "WING USB MIDI SysEx uses single absolute nodes and strict ASCII payloads" {
    var b: [max_request]u8 = undefined;
    var path: [max_path]u8 = undefined;
    const c = Control{ .group = .ch, .index = 1, .field = .fader };
    try same("/ch.1.fdr", c.path(&path).?);
    try eqlBytes(u8, &.{ 0xf0, 0, 0x20, 0x32, 0x57, 0, 0xf7 }, &identify);
    try eqlBytes(u8, "\xf0\x00\x20\x32\x57\x03/ch.1.fdr\xf7", read(c.path(&path).?, &b).?);
    try eqlBytes(u8, "\xf0\x00\x20\x32\x57\x05/aux\xf7", describe("/aux", &b).?);
    try eqlBytes(u8, "\xf0\x00\x20\x32\x57\x02/ch.1.fdr=-1.0\xf7", write("/ch.1.fdr", "-1.0", &b).?);
    try expect(read("/ch.2.$name", &b) != null and write("/io.out.USB.48.grp", "LCL", &b) != null);
    try expect(read("/ch.1.fdr", b[0..15]) == null);
    try expect(write("/ch.1.fdr", "-1", b[0..18]) == null);
    for ([_][]const u8{ "", "/", "a.b", "/.a", "/a.", "/a..b", "/ch.1.fdr/", "/ch.1.fdr=0", "/ch.1.mute,fdr", "/ch.3.fdr\x00", "/ch.3.\xf7", "/ch.*.mute", "/ch.1.??", &@as([max_path + 1]u8, @splat('a')) }) |bad| {
        try expect(read(bad, &b) == null and describe(bad, &b) == null and write(bad, "1", &b) == null);
    }
    for ([_][]const u8{ "", " ", "0,mute=1", "0,fdr", "1=1", "/ch.1.mute", "\x00", "1\r", "\x80", "\xf7", &@as([max_value + 1]u8, @splat('a')) }) |bad| try expect(write("/ch.2.name", bad, &b) == null);
}

test "WING USB MIDI SysEx checks full replies, preserves empty values and multiline descriptions" {
    const result = reply("\xf0\x00\x20\x32\x57\x01WING,192.168.1.1,Room,wing-rack,TEST0001,3.1.0\xf7").?;
    try same("Room", result.identity.name);
    try same("wing-rack", result.identity.model);
    try same("3.1.0", result.identity.version);
    try same("-1.0", reply("\xf0\x00\x20\x32\x57\x04-1.0\xf7").?.value);
    try same("", reply("\xf0\x00\x20\x32\x57\x04\xf7").?.value);
    try same("a\nb", reply("\xf0\x00\x20\x32\x57\x06a\nb\xf7").?.description);
    try same("NODE NOT FOUND", reply("\xf0\x00\x20\x32\x57\x07NODE NOT FOUND\xf7").?.failure);
    for ([_][]const u8{ &identify, &.{}, "\xf0\x00\x20\x32\x57\x04-1.0", "\xf0\x00\x20\x32\x57\x04\x00\xf7", "\xf0\x00\x20\x32\x57\x01WING,name\xf7", "\xf0\x00\x20\x32\x57\x04\x80\xf7", "\xf0\x00\x20\x32\x56\x04-1\xf7", "\xf0\x00\x20\x32\x57\x02test\xf7" }) |bad| try expect(reply(bad) == null);
}
