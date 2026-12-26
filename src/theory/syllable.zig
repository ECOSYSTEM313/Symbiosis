//! What is sung on a note: one syllable, short enough to lie within the note.
const std = @import("std");
const Syllable = @This();

/// What comes behind it: another word, the rest of this one, or another line.
pub const After = enum(u2) { word, more, line };
pub const longest = 14;
letters: [longest]u8 = @splat(0),
len: u8 = 0,
after: After = .word,

/// What does not fit is cut off, but never within a letter.
pub fn of(str: []const u8, after: After) Syllable {
    var s = Syllable{ .after = after };
    for (str) |c| {
        // Nothing that breaks a line, and no cut that was made by hand.
        if (c < ' ' or c == 0x7f or c == '|') continue;
        if (s.len == longest) break;
        s.letters[s.len] = c;
        s.len += 1;
    }
    while (s.len > 0 and !std.unicode.utf8ValidateSlice(s.text())) s.len -= 1;
    @memset(s.letters[s.len..], 0);
    if (s.len == 0) s.after = .word;
    return s;
}
pub fn text(s: *const Syllable) []const u8 {
    return s.letters[0..s.len];
}
pub fn on(s: *const Syllable) bool {
    return s.len > 0;
}
test "a syllable that is too long ends with a whole letter" {
    const s = Syllable.of("aaaaaaaaaaaaa\xc3\xa9", .more);
    try std.testing.expectEqualStrings("aaaaaaaaaaaaa", s.text());
    try std.testing.expect(std.meta.eql(Syllable.of("\n", .line), Syllable{}) and !Syllable.of("\xff", .more).on());
    try std.testing.expectEqualStrings("fire", Syllable.of("fi|re", .word).text());
}
