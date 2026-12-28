//! A short text of its own, for names that come from outside.
const std = @import("std");
const Label = @This();
pub const room = 96;
bytes: [room]u8 = @splat(0),
len: usize = 0,

/// As many whole letters as there is room for. Nothing if it is no text.
pub fn from(str: []const u8) Label {
    var l = Label{};
    if (!std.unicode.utf8ValidateSlice(str)) return l;
    var it = std.unicode.Utf8View.initUnchecked(str).iterator();
    while (it.nextCodepointSlice()) |c| {
        if (c.len == 1 and (c[0] < ' ' or c[0] == 0x7f)) continue;
        if (l.len + c.len > l.bytes.len) break;
        @memcpy(l.bytes[l.len..][0..c.len], c);
        l.len += c.len;
    }
    return l;
}
/// Without the last letter.
pub fn shorten(l: *Label) void {
    while (l.len > 0) {
        l.len -= 1;
        if (l.bytes[l.len] & 0xc0 != 0x80) break;
    }
}
pub fn append(l: *Label, str: []const u8) void {
    var buf: [2 * room]u8 = undefined;
    l.* = .from(std.fmt.bufPrint(&buf, "{s}{s}", .{ l.text(), str }) catch return);
}
pub fn text(l: *const Label) []const u8 {
    return l.bytes[0..l.len];
}
test "a label keeps whole letters and drops what is no text" {
    try std.testing.expectEqualStrings("Käse", from("Kä\nse\x7f").text());
    try std.testing.expectEqualStrings("", from("\xff\xfe").text());
    var many: [1 + 2 * 60]u8 = undefined;
    many[0] = 'x';
    for (0..60) |i| many[1 + 2 * i ..][0..2].* = "ä".*;
    const long = from(&many);
    try std.testing.expectEqual(room - 1, long.len);
    try std.testing.expect(std.unicode.utf8ValidateSlice(long.text()));
}
