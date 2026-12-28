//! How devices want their numbers. The rack counts in floats, and many devices do not.
const std = @import("std");
pub const Kind = enum {
    f32,
    s32,
    /// 24 bits in the upper part of 32, as Windows has them.
    s24_high,
    /// 24 bits in the lower part of 32, as ALSA has them.
    s24_low,
    s24_packed,
    s16,
    pub fn size(k: Kind) u32 {
        return switch (k) {
            .f32, .s32, .s24_high, .s24_low => 4,
            .s24_packed => 3,
            .s16 => 2,
        };
    }
    pub fn bits(k: Kind) u32 {
        return switch (k) {
            .f32, .s32 => 32,
            .s24_high, .s24_low, .s24_packed => 24,
            .s16 => 16,
        };
    }
};
/// The nearest whole number, with as many steps below zero as above. What is no number at
/// all is silence.
fn whole(x: f32, comptime bits: comptime_int) i32 {
    const top: f64 = @floatFromInt((1 << (bits - 1)) - 1);
    const v: f64 = if (std.math.isNan(x)) 0 else std.math.clamp(x, -1, 1);
    return @intFromFloat(@round(v * top));
}
/// `to` has room for all of `from`.
pub fn write(k: Kind, from: []const f32, to: []u8) void {
    std.debug.assert(to.len >= from.len * k.size());
    switch (k) {
        .f32 => @memcpy(to[0 .. from.len * 4], std.mem.sliceAsBytes(from)),
        .s32 => for (from, 0..) |x, i| std.mem.writeInt(i32, to[i * 4 ..][0..4], whole(x, 32), .little),
        .s24_high => for (from, 0..) |x, i| std.mem.writeInt(i32, to[i * 4 ..][0..4], whole(x, 24) << 8, .little),
        .s24_low => for (from, 0..) |x, i| std.mem.writeInt(i32, to[i * 4 ..][0..4], whole(x, 24), .little),
        .s24_packed => for (from, 0..) |x, i| std.mem.writeInt(i24, to[i * 3 ..][0..3], @intCast(whole(x, 24)), .little),
        .s16 => for (from, 0..) |x, i| std.mem.writeInt(i16, to[i * 2 ..][0..2], @intCast(whole(x, 16)), .little),
    }
}

test "every kind of number has silence, both ends and nothing beyond them" {
    const from = [_]f32{ 0, 1, -1, 2, -7, std.math.nan(f32), 0.5, std.math.inf(f32) };
    inline for (.{ .{ Kind.s16, 0x7fff }, .{ Kind.s24_packed, 0x7fffff }, .{ Kind.s24_low, 0x7fffff }, .{ Kind.s24_high, 0x7fffff00 }, .{ Kind.s32, 0x7fffffff } }) |c| {
        var room: [from.len * 4]u8 = undefined;
        write(c[0], &from, &room);
        const size = c[0].size();
        for ([_]i64{ 0, c[1], -c[1], c[1], -c[1], 0 }, 0..) |want, i| {
            const have: i64 = switch (size) {
                2 => std.mem.readInt(i16, room[i * 2 ..][0..2], .little),
                3 => std.mem.readInt(i24, room[i * 3 ..][0..3], .little),
                else => std.mem.readInt(i32, room[i * 4 ..][0..4], .little),
            };
            try std.testing.expectEqual(want, have);
        }
    }
    var same: [from.len * 4]u8 = undefined;
    write(.f32, &from, &same);
    try std.testing.expectEqualSlices(u8, std.mem.sliceAsBytes(&from), &same);
}
