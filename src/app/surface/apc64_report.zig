//! Decode only complete APC64 replies. Never put a device serial number in a call.
const std = @import("std");
pub const Event = union(enum) { identity: bool, view: u7 };

pub fn read(bytes: []const u8) ?Event {
    if (bytes.len == 9 and std.mem.eql(u8, bytes[0..7], &.{ 0xf0, 0x47, 0, 0x53, 0x19, 0, 1 }) and
        bytes[7] < 128 and bytes[8] == 0xf7) return .{ .view = @intCast(bytes[7]) };
    if (bytes.len < 14 or bytes[bytes.len - 1] != 0xf7 or
        !std.mem.eql(u8, bytes[0..9], &.{ 0xf0, 0x7e, 0, 6, 2, 0x47, 0x53, 0, 0x19 })) return null;
    for (bytes[9 .. bytes.len - 1]) |v| if (v >= 128) return null;
    return .{ .identity = std.mem.eql(u8, bytes[9..13], &.{ 1, 2, 1, 6 }) };
}
