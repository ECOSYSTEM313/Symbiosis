//! Launch Control XL and Mk2 only. Selection and LED updates are volatile.
//! Novation Launch Control XL Programmer's Reference, pp. 3 and 7–8.
const std = @import("std");
const Model = @import("model.zig");
pub const mix: u4 = 8;
pub const device: u4 = 0;
const prefix = [_]u8{ 0xf0, 0, 0x20, 0x29, 2, 0x11 };

pub fn read(b: []const u8) ?u4 {
    if (b.len != 9 or !std.mem.eql(u8, b[0..6], &prefix) or b[6] != 0x77 or b[7] >= 16 or b[8] != 0xf7) return null;
    return @intCast(b[7]);
}

pub fn select(t: u4) [9]u8 {
    return prefix ++ [_]u8{ 0x77, t, 0xf7 };
}

pub fn layer(t: u4) bool {
    return t == mix or t == device;
}

// LED numbers are physical positions, independent of any reassigned CCs.
pub fn index(at: Model.Address) ?u8 {
    const n: u8 = at.number;
    return switch (at.kind) {
        .control => switch (n) {
            13...20 => n - 13,
            29...36 => n - 29 + 8,
            49...56 => n - 49 + 16,
            104...107 => n - 104 + 44,
            else => null,
        },
        .note => switch (n) {
            41...44 => n - 41 + 24,
            57...60 => n - 57 + 28,
            73...76 => n - 73 + 32,
            89...92 => n - 89 + 36,
            105...108 => n - 105 + 40,
            else => null,
        },
        else => null,
    };
}

pub const Lights = struct {
    bytes: [105]u8 = undefined,
    len: usize = 8,
    pub fn init(t: u4) Lights {
        var out = Lights{};
        out.bytes[0..8].* = prefix ++ [_]u8{ 0x78, t };
        return out;
    }
    pub fn put(l: *Lights, i: u8, value: u7) void {
        l.bytes[l.len..][0..2].* = .{ i, value };
        l.len += 2;
    }
    pub fn message(l: *Lights) []const u8 {
        l.bytes[l.len] = 0xf7;
        return l.bytes[0 .. l.len + 1];
    }
};
