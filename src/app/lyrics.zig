//! The words of the song, as plain text. What they mean is read out of them whenever it
//! is needed, see src/words/sheet.zig.
const std = @import("std");
const words = @import("words");
const Lyrics = @This();

pub const longest = words.Sheet.longest;
text: std.ArrayList(u8) = .empty,
/// Letters that are typed in one go have the same number. They are taken back together.
/// Zero stands alone.
burst: u32 = 0,

pub fn deinit(l: *Lyrics, alloc: std.mem.Allocator) void {
    l.text.deinit(alloc);
    l.* = .{};
}
pub fn on(l: *const Lyrics) bool {
    return l.text.items.len > 0;
}
/// Only whole letters of a text get in.
pub fn set(l: *Lyrics, alloc: std.mem.Allocator, text: []const u8) !void {
    if (text.len > longest) return error.TextTooLong;
    if (!std.unicode.utf8ValidateSlice(text)) return error.NoText;
    try l.text.ensureTotalCapacity(alloc, text.len);
    l.text.clearRetainingCapacity();
    l.text.appendSliceAssumeCapacity(text);
}
