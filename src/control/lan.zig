//! What travels in datagrams between computers and controllers of one network. Every
//! packet begins with the same four letters and goes on like a frame of a controller.
const std = @import("std");
const wire = @import("wire.zig");

/// Where everybody listens for others.
pub const port = 47813;
pub const magic = "SYM1";
/// The most that one packet can have, with the letters in front.
pub const most = magic.len + wire.most_frame;
pub const longest_name = 60;

pub const Packet = union(enum(u8)) {
    /// Somebody is here. `control` is the TCP port of a controller, or 0. `data` is
    /// where pings go.
    announce: struct { id: u64, leads: bool, data: u16, control: u16, name: []const u8 } = 1,
    /// What time is it there? `follow` asks for the clock of the song, and `lost` to
    /// hear again where the song is.
    ping: struct { id: u64, follow: bool, lost: bool, t0: u64 } = 2,
    pong: struct { id: u64, leads: bool, t0: u64, t1: u64, t2: u64 } = 3,
    /// The last pulses of the song, by the clock of the sender. Each comes several
    /// times, so that one lost packet does no harm. `first` counts them.
    pulses: struct { id: u64, first: u32, bytes: []const u8 } = 4,
    bye: u64 = 5,
};
/// A message of the MIDI clock and when it is heard. `late` ones only tell somebody who
/// has just begun to follow where the song is.
pub const Pulse = struct {
    pub const size = 12;
    time: u64,
    status: u8 = 0xf8,
    late: bool = false,
    place: u14 = 0,

    pub fn write(p: *const Pulse, to: *[size]u8) void {
        std.mem.writeInt(u64, to[0..8], p.time, .little);
        to[8] = p.status;
        to[9] = @intFromBool(p.late);
        std.mem.writeInt(u16, to[10..12], p.place, .little);
    }
    pub fn read(from: *const [size]u8) ?Pulse {
        switch (from[8]) {
            0xf2, 0xf8, 0xfa, 0xfb, 0xfc => {},
            else => return null,
        }
        return .{
            .time = std.mem.readInt(u64, from[0..8], .little),
            .status = from[8],
            .late = from[9] != 0,
            .place = std.math.cast(u14, std.mem.readInt(u16, from[10..12], .little)) orelse return null,
        };
    }
};
/// How many pulses one packet repeats.
pub const repeat = 16;
comptime {
    std.debug.assert(1 + 2 + 8 + 4 + repeat * Pulse.size <= wire.most_frame);
}

pub fn write(buf: *[most]u8, p: Packet) []const u8 {
    buf[0..magic.len].* = magic.*;
    var w = wire.Writer.init(buf[magic.len..], 0);
    std.debug.assert(w.add(p));
    return buf[0 .. magic.len + w.len];
}
pub fn read(bytes: []const u8) ?Packet {
    if (!std.mem.startsWith(u8, bytes, magic)) return null;
    var r = wire.Reader(Packet).init(bytes[magic.len..]);
    return r.next();
}
