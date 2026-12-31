//! The words of a song as something to be spoken by a device: of each word its sounds and
//! its letters, in the order of the text. It has a fixed size, so that it can be handed to
//! the audio thread.
const std = @import("std");
const phones = @import("phone.zig");
const speech = @import("say.zig");
const Recital = @This();

pub const most_words = 256;
const most_sounds = 2048;
const most_letters = 2048;
/// Letters of one word that are spelled out. A longer word loses its end.
pub const most_spelled = 24;

pub const Word = struct {
    sound: u16 = 0,
    sounds: u8 = 0,
    letter: u16 = 0,
    letters: u8 = 0,
    /// Where it stands in the text, and the number of its line among the sung ones.
    from: u16 = 0,
    to: u16 = 0,
    line: u16 = 0,
};

words: [most_words]Word = @splat(.{}),
sounds: [most_sounds]phones.Sound = @splat(.{ .phone = .ah }),
/// 0 to 25 are A to Z, and 26 to 35 the digits.
letters: [most_letters]u8 = @splat(0),
count: u16 = 0,

pub fn list(r: *const Recital) []const Word {
    return r.words[0..r.count];
}
pub fn soundsOf(r: *const Recital, w: Word) []const phones.Sound {
    return r.sounds[w.sound..][0..w.sounds];
}
pub fn lettersOf(r: *const Recital, w: Word) []const u8 {
    return r.letters[w.letter..][0..w.letters];
}

/// Takes what is sung of a lyric sheet. Headings, notes and second choices of a line are
/// left out. What does not fit is left out too.
pub fn read(r: *Recital, text: []const u8) void {
    r.count = 0;
    var sound: usize = 0;
    var letter: usize = 0;
    var lines = std.mem.splitScalar(u8, text[0..@min(text.len, std.math.maxInt(u16))], '\n');
    var number: u16 = 0;
    while (lines.next()) |raw| {
        const line = std.mem.trim(u8, raw, " \t\r");
        if (line.len == 0 or line[0] == '#' or line[0] == '~' or line[0] == '[' and line[line.len - 1] == ']') continue;
        defer number += 1;
        const start = @intFromPtr(line.ptr) - @intFromPtr(text.ptr);
        var i: usize = 0;
        while (i < line.len) {
            if (!inWord(line, i)) {
                i += width(line, i);
                continue;
            }
            const from = i;
            // A figure is a word of its own.
            if (std.ascii.isDigit(line[i])) i += 1 else while (i < line.len and !std.ascii.isDigit(line[i]) and inWord(line, i)) i += width(line, i);
            const before = r.count;
            if (r.count == most_words or !r.add(line[from..i], &sound, &letter)) return;
            if (r.count > before) {
                const w = &r.words[before];
                w.from = @intCast(start + from);
                w.to = @intCast(start + i);
                w.line = number;
            }
        }
    }
}
fn width(line: []const u8, i: usize) usize {
    return @min(line.len - i, std.unicode.utf8ByteSequenceLength(line[i]) catch 1);
}
fn inWord(line: []const u8, i: usize) bool {
    if (std.ascii.isDigit(line[i]) or line[i] == '|') return true;
    const c = std.unicode.utf8Decode(line[i..][0..width(line, i)]) catch return false;
    return speech.fold(c).len > 0;
}
const figures = [10][]const u8{ "zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine" };

fn add(r: *Recital, word: []const u8, sound: *usize, letter: *usize) bool {
    var room: [64]u8 = undefined;
    const figure = std.ascii.isDigit(word[0]);
    const small = if (figure) figures[word[0] - '0'] else speech.plain(word, &room);
    // A lone apostrophe or cut mark says nothing.
    if (small.len == 0) return true;
    const said = speech.say(small);
    const way = said.first().list();
    if (way.len == 0) return true;
    var spelled: [most_spelled]u8 = undefined;
    var n: usize = 0;
    if (figure) {
        spelled[0] = 26 + word[0] - '0';
        n = 1;
    } else for (small) |c| {
        if (c < 'a' or c > 'z' or n == most_spelled) continue;
        spelled[n] = c - 'a';
        n += 1;
    }
    if (sound.* + way.len > most_sounds or letter.* + n > most_letters) return false;
    @memcpy(r.sounds[sound.*..][0..way.len], way);
    @memcpy(r.letters[letter.*..][0..n], spelled[0..n]);
    r.words[r.count] = .{ .sound = @intCast(sound.*), .sounds = @intCast(way.len), .letter = @intCast(letter.*), .letters = @intCast(n) };
    r.count += 1;
    sound.* += way.len;
    letter.* += n;
    return true;
}

test "a lyric sheet becomes words with their sounds and letters" {
    var r: Recital = .{};
    r.read("[Verse]\n# not this\nThe cat's 2 dre|ams,\n~ nor this\n\n");
    try std.testing.expectEqual(4, r.count);
    try std.testing.expectEqualSlices(u8, &.{ 2, 0, 19, 18 }, r.lettersOf(r.list()[1]));
    try std.testing.expectEqualSlices(u8, &.{28}, r.lettersOf(r.list()[2]));
    try std.testing.expectEqual(phones.Phone.k, r.soundsOf(r.list()[1])[0].phone);
    try std.testing.expectEqual(phones.Phone.t, r.soundsOf(r.list()[2])[0].phone);
    r.read("la");
    try std.testing.expectEqual(1, r.count);
}
