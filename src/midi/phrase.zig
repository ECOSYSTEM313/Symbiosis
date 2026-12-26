//! A MIDI message with blanks, written as text: `F0 41 10 42 12 [ 40 00 04 {v} {sum} F7`.
//! It is read once, by whoever has time for that, and then filled in as often as
//! needed, also by the audio thread.
//!
//! | | |
//! |---|---|
//! | `F0`, `7` | A byte in hexadecimal digits |
//! | `B{ch}` | A digit and the channel behind it |
//! | `{v}` | The value, 0 to 127 |
//! | `{msb}` `{lsb}` | The value from 0 to 16383, in two bytes of seven bits |
//! | `{n3}` … `{n0}` | One of its half bytes, the lowest is `{n0}` |
//! | `{num}` `{nmsb}` `{nlsb}` | The number of a control, whole or in two bytes |
//! | `{ch}` `{id}` | The channel from 0, and the number of the device |
//! | `{r}` `{g}` `{b}` | A color, each part from 0 to 127 |
//! | `{text}` | Letters |
//! | `[` | The sum begins here |
//! | `{sum}` `{xor}` | What Roland and Yamaha put at the end, or all of it by exclusive or |
const std = @import("std");
const Phrase = @This();

/// Bytes, blanks and marks together.
pub const most = 96;
pub const Blank = enum { byte, nibble, v, msb, lsb, n0, n1, n2, n3, num, nmsb, nlsb, ch, id, r, g, b, text, begin, sum, xor };
const Part = struct { what: Blank, byte: u8 = 0 };
parts: [most]Part = undefined,
count: usize = 0,

/// What goes into the blanks.
pub const Fill = struct {
    value: u14 = 0,
    number: u14 = 0,
    channel: u4 = 0,
    id: u7 = 0x10,
    /// Red, green and blue from 0 to 127.
    color: [3]u7 = @splat(0),
    text: []const u8 = "",
};
pub const Mistake = error{ NotHex, NoSuchBlank, TooLong, NoEnd, DataTooLarge };

pub fn read(said: []const u8) Mistake!Phrase {
    var p = Phrase{};
    var it = std.mem.tokenizeAny(u8, said, " \t\r\n,");
    while (it.next()) |word| {
        if (std.mem.eql(u8, word, "[")) {
            try p.add(.{ .what = .begin });
            continue;
        }
        const open = std.mem.findScalar(u8, word, '{') orelse {
            // Digits may stand together, as they do in many a list.
            if (word.len > 2 and word.len % 2 == 0) {
                var i: usize = 0;
                while (i < word.len) : (i += 2) try p.add(.{ .what = .byte, .byte = try hex(word[i..][0..2]) });
            } else try p.add(.{ .what = .byte, .byte = try hex(word) });
            continue;
        };
        if (word[word.len - 1] != '}') return error.NoSuchBlank;
        const name = word[open + 1 .. word.len - 1];
        const what = std.meta.stringToEnum(Blank, name) orelse return error.NoSuchBlank;
        if (what == .byte or what == .nibble or what == .begin) return error.NoSuchBlank;
        if (open == 0) {
            try p.add(.{ .what = what });
        } else {
            if (open != 1 or what != .ch) return error.NoSuchBlank;
            try p.add(.{ .what = .nibble, .byte = try hex(word[0..1]) << 4 });
        }
    }
    try p.check();
    return p;
}
fn hex(word: []const u8) Mistake!u8 {
    if (word.len == 0 or word.len > 2) return error.NotHex;
    return std.fmt.parseInt(u8, word, 16) catch error.NotHex;
}
fn add(p: *Phrase, x: Part) Mistake!void {
    if (p.count == most) return error.TooLong;
    p.parts[p.count] = x;
    p.count += 1;
}
/// Long data has an end, and nothing in it looks like the beginning of something else.
fn check(p: *const Phrase) Mistake!void {
    var inside = false;
    for (p.parts[0..p.count]) |x| {
        if (x.what == .nibble) {
            if (inside and x.byte >= 0x80) return error.DataTooLarge;
        } else if (x.what == .byte) {
            if (x.byte == 0xf0) {
                if (inside) return error.NoEnd;
                inside = true;
            } else if (x.byte == 0xf7) {
                if (!inside) return error.NoEnd;
                inside = false;
            } else if (inside and x.byte >= 0x80) return error.DataTooLarge;
        }
    }
    if (inside) return error.NoEnd;
}
/// Whether it asks for something.
pub fn asks(p: *const Phrase, what: Blank) bool {
    for (p.parts[0..p.count]) |x| if (x.what == what) return true;
    return false;
}
/// Writes the message into `out`, as far as there is room. Never waits or allocates.
pub fn write(p: *const Phrase, f: *const Fill, out: []u8) []u8 {
    var n: usize = 0;
    var from: usize = 0;
    for (p.parts[0..p.count]) |x| {
        const v: u16 = f.value;
        const byte: u8 = switch (x.what) {
            .byte => x.byte,
            .nibble => x.byte | f.channel,
            .v => @min(127, v),
            .msb => @intCast(v >> 7),
            .lsb => @intCast(v & 127),
            .n0 => @intCast(v & 15),
            .n1 => @intCast(v >> 4 & 15),
            .n2 => @intCast(v >> 8 & 15),
            .n3 => @intCast(v >> 12),
            .num => @min(127, f.number),
            .nmsb => @intCast(f.number >> 7),
            .nlsb => @intCast(f.number & 127),
            .ch => f.channel,
            .id => f.id,
            .r => f.color[0],
            .g => f.color[1],
            .b => f.color[2],
            .begin => {
                from = n;
                continue;
            },
            .text => {
                for (f.text) |c| {
                    if (n == out.len) return out[0..n];
                    out[n] = if (c >= ' ' and c < 0x7f) c else ' ';
                    n += 1;
                }
                continue;
            },
            .sum => blk: {
                var all: u32 = 0;
                for (out[from..n]) |y| all += y;
                break :blk @intCast((128 - all % 128) % 128);
            },
            .xor => blk: {
                var all: u8 = 0;
                for (out[from..n]) |y| all ^= y;
                break :blk all & 127;
            },
        };
        if (n == out.len) break;
        out[n] = byte;
        n += 1;
    }
    return out[0..n];
}
/// Bytes as text, the way they are read.
pub fn say(bytes: []const u8, out: []u8) []const u8 {
    const digits = "0123456789ABCDEF";
    var n: usize = 0;
    for (bytes) |x| {
        if (n + 3 > out.len) break;
        if (n > 0) {
            out[n] = ' ';
            n += 1;
        }
        out[n..][0..2].* = .{ digits[x >> 4], digits[x & 15] };
        n += 2;
    }
    return out[0..n];
}

const same = std.testing.expectEqualSlices;
fn becomes(said: []const u8, f: Fill, want: []const u8) !void {
    var buf: [256]u8 = undefined;
    const p = try read(said);
    try same(u8, want, p.write(&f, &buf));
}
test "a message is written with its blanks filled in" {
    try becomes("B{ch} 4A {v}", .{ .channel = 3, .value = 99 }, &.{ 0xb3, 0x4a, 99 });
    try becomes("b{ch} {num} {msb} B{ch} {num} {lsb}", .{ .value = 9000, .number = 7 }, &.{ 0xb0, 7, 70, 0xb0, 7, 40 });
    try becomes("f0002029 020c 03 03 {num} {r} {g} {b} f7", .{ .number = 11, .color = .{ 1, 2, 127 } }, &.{ 0xf0, 0, 0x20, 0x29, 2, 0xc, 3, 3, 11, 1, 2, 127, 0xf7 });
    try becomes("{n3} {n2} {n1} {n0}", .{ .value = 0x3a5c }, &.{ 3, 10, 5, 12 });
    try becomes("B{ch} 63 {nmsb} B{ch} 62 {nlsb} B{ch} 6 {msb}", .{ .number = 300, .value = 16383 }, &.{ 0xb0, 99, 2, 0xb0, 98, 44, 0xb0, 6, 127 });
    try becomes("F0 12 {text} F7", .{ .text = "Hä!" }, &.{ 0xf0, 0x12, 'H', ' ', ' ', '!', 0xf7 });
    // A value that is too large for its blank stays below the next message.
    try becomes("{v}", .{ .value = 5000 }, &.{127});
}
test "Roland's sum brings the address and the data to a multiple of 128" {
    // The example in the manuals of the GS synths: the reverb macro.
    try becomes("F0 41 10 42 12 [ 40 01 30 {v} {sum} F7", .{ .value = 2 }, &.{ 0xf0, 0x41, 0x10, 0x42, 0x12, 0x40, 0x01, 0x30, 0x02, 0x0d, 0xf7 });
    // The sum of nothing is nothing, and not 128.
    try becomes("[ {sum}", .{}, &.{0});
    try becomes("[ 40 40 {sum}", .{}, &.{ 0x40, 0x40, 0 });
    try becomes("[ 55 0F {xor}", .{}, &.{ 0x55, 0x0f, 0x5a });
}
test "mistakes in the text are found before anything is sent" {
    const wrong = [_]struct { []const u8, Mistake }{ .{ "F0 4G F7", error.NotHex }, .{ "F0 123 F7", error.NotHex }, .{ "F0 {w} F7", error.NoSuchBlank }, .{ "F0 {v F7", error.NoSuchBlank }, .{ "F0 {byte} F7", error.NoSuchBlank }, .{ "B{v} 1 2", error.NoSuchBlank }, .{ "F0 41 10", error.NoEnd }, .{ "41 F7", error.NoEnd }, .{ "F0 F0 F7", error.NoEnd }, .{ "F0 90 F7", error.DataTooLarge }, .{ "F0 9{ch} F7", error.DataTooLarge }, .{ &@as([2 * most + 2]u8, @splat('0')), error.TooLong } };
    for (wrong) |x| try std.testing.expectError(x[1], read(x[0]));
    // What does not fit is cut off, and nothing is written behind the end.
    var buf: [3]u8 = undefined;
    const p = try read("1 2 {text} 3");
    try same(u8, &.{ 1, 2, 'a' }, p.write(&.{ .text = "abc" }, &buf));
    var said: [8]u8 = undefined;
    try std.testing.expectEqualStrings("F0 00 7F", say(&.{ 0xf0, 0, 0x7f }, &said));
    try std.testing.expectEqualStrings("01 02 03", say(&.{ 1, 2, 3, 4 }, &said));
}
