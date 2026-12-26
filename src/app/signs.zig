//! Coverage masks for the signs of the score, baked by tools/signs.py in three sizes.
const std = @import("std");
const data = @embedFile("assets/signs.bin");
/// Device pixels from one line of the staff to the next.
pub const spaces = [_]i32{ 12, 16, 20 };
/// In the order of the file.
pub const Sign = enum {
    treble,
    bass,
    drums,
    zero,
    one,
    two,
    three,
    four,
    five,
    six,
    seven,
    eight,
    nine,
    whole,
    half,
    black,
    cross_whole,
    cross_half,
    cross,
    eighth_up,
    eighth_down,
    sixteenth_up,
    sixteenth_down,
    thirty_second_up,
    thirty_second_down,
    two_flats,
    flat,
    natural,
    sharp,
    two_sharps,
    dot,
    rest_whole,
    rest_half,
    rest_quarter,
    rest_eighth,
    rest_sixteenth,
    rest_thirty_second,
    staccato_above,
    staccato_below,
    tenuto_above,
    tenuto_below,
    accent_above,
    accent_below,
    marcato_above,
    marcato_below,
    staccatissimo_above,
    staccatissimo_below,
    piano,
    mezzo,
    forte,
    triplet,
};
const count = std.enums.values(Sign).len;
const entry = 12;
const head = spaces.len * count * entry;
/// Where it lies around its origin, in device pixels, and how much of each is covered.
pub const Mask = struct { left: i32, top: i32, w: i32, h: i32, bits: []const u8 };
pub fn mask(size: usize, sign: Sign) Mask {
    const at = (size * count + @backingInt(sign)) * entry;
    const x = data[at..][0..entry];
    const w: usize = std.mem.readInt(u16, x[4..6], .little);
    const h: usize = std.mem.readInt(u16, x[6..8], .little);
    const from: usize = std.mem.readInt(u32, x[8..12], .little);
    return .{ .left = std.mem.readInt(i16, x[0..2], .little), .top = std.mem.readInt(i16, x[2..4], .little), .w = @intCast(w), .h = @intCast(h), .bits = data[head + from ..][0 .. w * h] };
}
pub fn digit(n: usize) Sign {
    return @fromBackingInt(@intCast(@backingInt(Sign.zero) + n % 10));
}
test "every sign is there in every size, and larger ones are larger" {
    for (0..spaces.len) |size| for (std.enums.values(Sign)) |sign| {
        const m = mask(size, sign);
        try std.testing.expect(m.w > 0 and m.h > 0 and m.w < 8 * spaces[size] and m.h < 9 * spaces[size]);
        if (size > 0) try std.testing.expect(m.w >= mask(size - 1, sign).w);
    };
    const m = mask(1, .black);
    // The head of a note is as high as a space.
    try std.testing.expectApproxEqAbs(@as(f32, 16), @as(f32, @floatFromInt(m.h)), 2);
}
