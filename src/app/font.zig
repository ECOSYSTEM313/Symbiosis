//! Coverage masks for the editor's lettering, baked by tools/font.py at two pixels per
//! point. Letters with accents, and the large ones of the stage, come from
//! tools/letters.py and have half a byte for each pixel.
const std = @import("std");
const data = @embedFile("assets/font.bin");
const extra = [_]u21{ '·', '×', '→', '←', '▶', '■', '●', '▾' };
const count = 95 + extra.len;
const more = @embedFile("assets/letters.bin");
pub const Face = enum { small, body, value, stage };
/// Device pixels. The advance of every glyph is the cell width.
pub const Cell = struct { w: usize, h: usize };
const cells = [_]Cell{ .{ .w = 12, .h = 26 }, .{ .w = 13, .h = 28 }, .{ .w = 15, .h = 32 }, .{ .w = 32, .h = 68 } };
/// Those that font.bin has as well.
const plain = 3;
pub const logo = Cell{ .w = 34, .h = 50 };
const starts = blk: {
    var a: [plain + 1]usize = undefined;
    a[0] = 0;
    for (cells[0..plain], 0..) |c, i| a[i + 1] = a[i] + c.w * c.h * count;
    break :blk a;
};
/// From ¡ to ſ, and what typographers want.
const accents = 0x180 - 0xa1;
const quotes = [_]u21{ '‘', '’', '“', '”', '–', '—', '…' };
const others = accents + quotes.len;
fn packed_size(c: Cell) usize {
    return (c.w + 1) / 2 * c.h;
}
const more_starts = blk: {
    var a: [cells.len + 1]usize = undefined;
    a[0] = 0;
    for (cells, 0..) |c, i| a[i + 1] = a[i] + packed_size(c) * (others + if (i == plain) count else 0);
    break :blk a;
};
comptime {
    std.debug.assert(data.len == starts[plain] + 5 * logo.w * logo.h);
    std.debug.assert(more.len == more_starts[cells.len]);
}
pub fn cell(face: Face) Cell {
    return cells[@backingInt(face)];
}
threadlocal var room: [cells[plain].w * cells[plain].h]u8 = undefined;
/// Good until the next one is asked for.
pub fn glyph(face: Face, ch: u21) []const u8 {
    const c = cell(face);
    const own: ?usize = if (ch >= 32 and ch < 127) ch - 32 else if (std.mem.findScalar(u21, &extra, ch)) |k| 95 + k else null;
    if (own == null or face == .stage) {
        const i = own orelse (if (face == .stage) @as(usize, count) else 0) + if (ch >= 0xa1 and ch < 0x180) ch - 0xa1 else accents + (std.mem.findScalar(u21, &quotes, ch) orelse return glyph(face, '?'));
        const wide = (c.w + 1) / 2;
        const from = more[more_starts[@backingInt(face)] + i * packed_size(c) ..][0..packed_size(c)];
        for (0..c.h) |y| for (0..c.w) |x| {
            const two = from[y * wide + x / 2];
            room[y * c.w + x] = (if (x % 2 == 0) two >> 4 else two & 15) * 17;
        };
        return room[0 .. c.w * c.h];
    }
    const i = own.?;
    return data[starts[@backingInt(face)] + i * c.w * c.h ..][0 .. c.w * c.h];
}
pub fn letter(i: usize) []const u8 {
    return data[starts[plain] + i * logo.w * logo.h ..][0 .. logo.w * logo.h];
}
/// File names can be cut in the middle of a character, so a bad byte reads as '?'.
pub const Text = struct {
    str: []const u8,
    pub fn next(t: *Text) ?u21 {
        if (t.str.len == 0) return null;
        const n = std.unicode.utf8ByteSequenceLength(t.str[0]) catch 1;
        const take = @min(n, t.str.len);
        defer t.str = t.str[take..];
        return std.unicode.utf8Decode(t.str[0..take]) catch '?';
    }
};
pub fn length(str: []const u8) usize {
    var t = Text{ .str = str };
    var n: usize = 0;
    while (t.next()) |_| n += 1;
    return n;
}
test "every cell is in range and a cut name stays readable" {
    for ([_]Face{ .small, .body, .value, .stage }) |face| for ([_]u21{ ' ', '~', '▾', 'é', 'ſ', '…', 0x1f600 }) |ch| {
        const c = cell(face);
        try std.testing.expectEqual(c.w * c.h, glyph(face, ch).len);
    };
    // An accent is something more than its letter.
    for ([_]Face{ .small, .body, .value, .stage }) |face| {
        var ink: [2]u32 = @splat(0);
        for ([_]u21{ 'e', 'é' }, &ink) |ch, *n| for (glyph(face, ch)) |v| {
            n.* += v;
        };
        try std.testing.expect(ink[1] > ink[0] and ink[0] > 0);
    }
    try std.testing.expectEqual(2, length("a\xe2\x96c"));
    try std.testing.expectEqual(2, length("a\xe2"));
}
