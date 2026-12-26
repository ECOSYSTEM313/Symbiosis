//! How a word is said. The dictionary knows most of them, some are made of one that it
//! knows and an ending, and the others are read letter by letter.
const std = @import("std");
const phones = @import("phone.zig");
const book = @import("book.zig");
const Phone = phones.Phone;
const Sound = phones.Sound;

pub const Way = struct {
    sounds: [phones.longest]Sound = undefined,
    len: u8 = 0,
    pub fn list(w: *const Way) []const Sound {
        return w.sounds[0..w.len];
    }
    fn of(s: []const Sound) Way {
        var w = Way{ .len = @intCast(s.len) };
        @memcpy(w.sounds[0..s.len], s);
        return w;
    }
    fn add(w: *Way, p: Phone, stress: phones.Stress) void {
        if (w.len == w.sounds.len) return;
        w.sounds[w.len] = .{ .phone = p, .stress = stress };
        w.len += 1;
    }
    /// A word without any vowel is one long sound, as hmm is.
    pub fn syllables(w: *const Way) usize {
        var n: usize = 0;
        for (w.list()) |s| n += @intFromBool(s.vowel());
        return @max(1, n);
    }
};
pub const Said = struct {
    ways: [book.most_ways]Way = undefined,
    many: u8 = 0,
    level: u4 = 0,
    /// Where the dictionary has it, if it has.
    index: ?u32 = null,
    /// Whether somebody has written down how it is said.
    known: bool = false,
    pub fn first(s: *const Said) *const Way {
        return &s.ways[0];
    }
};
/// Small letters without accents and with a straight apostrophe, and nothing else.
pub fn plain(word: []const u8, out: *[64]u8) []const u8 {
    var n: usize = 0;
    var i: usize = 0;
    while (i < word.len and n + 2 <= out.len) {
        const long = std.unicode.utf8ByteSequenceLength(word[i]) catch 1;
        const end = @min(word.len, i + long);
        defer i = end;
        const c = if (long == 1) word[i] else std.unicode.utf8Decode(word[i..end]) catch continue;
        for (fold(c)) |x| {
            out[n] = x;
            n += 1;
        }
    }
    return std.mem.trim(u8, out[0..n], "'");
}
/// What an accent stands on.
pub fn fold(c: u21) []const u8 {
    const small = "abcdefghijklmnopqrstuvwxyz";
    return switch (c) {
        'a'...'z' => small[c - 'a' ..][0..1],
        'A'...'Z' => small[c - 'A' ..][0..1],
        '\'', 0x2018, 0x2019 => "'",
        0xc0...0xc5, 0xe0...0xe5, 0x100...0x105 => "a",
        0xc6, 0xe6 => "ae",
        0xc7, 0xe7, 0x106...0x10d => "c",
        0xc8...0xcb, 0xe8...0xeb, 0x112...0x11b => "e",
        0xcc...0xcf, 0xec...0xef, 0x128...0x131 => "i",
        0xd1, 0xf1, 0x143...0x148 => "n",
        0xd2...0xd6, 0xd8, 0xf2...0xf6, 0xf8, 0x14c...0x151 => "o",
        0x152, 0x153 => "oe",
        0xd9...0xdc, 0xf9...0xfc, 0x168...0x173 => "u",
        0xdd, 0xfd, 0xff, 0x178 => "y",
        0xdf => "ss",
        0x141, 0x142 => "l",
        0x154...0x159 => "r",
        0x15a...0x161 => "s",
        0x10e...0x111 => "d",
        0x162...0x167 => "t",
        0x179...0x17e => "z",
        else => "",
    };
}
pub fn say(word: []const u8) Said {
    var room: [64]u8 = undefined;
    const w = plain(word, &room);
    // 'cause has an apostrophe that is part of it.
    if (known(w)) |x| return x;
    var again: [66]u8 = undefined;
    for ([_][2][]const u8{ .{ "'", "" }, .{ "", "'" } }) |x| if (known(std.fmt.bufPrint(&again, "{s}{s}{s}", .{ x[0], w, x[1] }) catch "")) |y| return y;
    if (ending(w)) |x| return x;
    var out = Said{ .many = 1 };
    out.ways[0] = spell(w);
    return out;
}
fn known(w: []const u8) ?Said {
    const e = book.find(w) orelse return null;
    var out = Said{ .many = e.many, .level = e.level, .index = e.index, .known = true };
    for (e.list(), out.ways[0..e.many]) |x, *y| y.* = .of(x);
    return out;
}
fn ending(w: []const u8) ?Said {
    const Rule = struct { end: []const u8, others: []const []const u8, says: enum { s, d, ing, in, er, est, y, ly, less, ness, full } };
    const rules = [_]Rule{
        .{ .end = "'s", .others = &.{""}, .says = .s },
        .{ .end = "in'", .others = &.{ "", "e", "ing" }, .says = .in },
        .{ .end = "in", .others = &.{ "", "e" }, .says = .in },
        .{ .end = "ing", .others = &.{ "", "e" }, .says = .ing },
        .{ .end = "ies", .others = &.{"y"}, .says = .s },
        .{ .end = "es", .others = &.{ "e", "" }, .says = .s },
        .{ .end = "s", .others = &.{""}, .says = .s },
        .{ .end = "ed", .others = &.{ "", "e" }, .says = .d },
        .{ .end = "er", .others = &.{ "", "e" }, .says = .er },
        .{ .end = "est", .others = &.{ "", "e" }, .says = .est },
        .{ .end = "less", .others = &.{""}, .says = .less },
        .{ .end = "ness", .others = &.{""}, .says = .ness },
        .{ .end = "ful", .others = &.{""}, .says = .full },
        .{ .end = "ly", .others = &.{""}, .says = .ly },
        .{ .end = "y", .others = &.{ "", "e" }, .says = .y },
    };
    // The apostrophe of a word like dancin' is gone already.
    for (rules) |r| if (w.len > r.end.len + 2 and std.mem.endsWith(u8, w, r.end)) {
        const stem = w[0 .. w.len - r.end.len];
        var found: ?Said = null;
        for (r.others) |o| {
            var room: [80]u8 = undefined;
            found = known(std.fmt.bufPrint(&room, "{s}{s}", .{ stem, o }) catch continue);
            if (found != null) break;
        }
        // Running is run with one n more.
        if (found == null and stem.len > 2 and stem[stem.len - 1] == stem[stem.len - 2]) found = known(stem[0 .. stem.len - 1]);
        var x = found orelse continue;
        if (x.level == 0) continue;
        for (x.ways[0..x.many]) |*way| {
            if (way.len == 0) continue;
            const last = way.sounds[way.len - 1].phone;
            switch (r.says) {
                .s => switch (last) {
                    .s, .z, .sh, .zh, .ch, .jh => {
                        way.add(.ah, .none);
                        way.add(.z, .none);
                    },
                    .p, .t, .k, .f, .th => way.add(.s, .none),
                    else => way.add(.z, .none),
                },
                .d => switch (last) {
                    .t, .d => {
                        way.add(.ah, .none);
                        way.add(.d, .none);
                    },
                    .p, .k, .f, .th, .s, .sh, .ch => way.add(.t, .none),
                    else => way.add(.d, .none),
                },
                .ing, .in => {
                    way.add(if (r.says == .ing) .ih else .ah, .none);
                    way.add(if (r.says == .ing) .ng else .n, .none);
                },
                .er => way.add(.er, .none),
                .est => for ([_]Phone{ .ah, .s, .t }) |p| way.add(p, .none),
                .y => way.add(.iy, .none),
                .ly => for ([_]Phone{ .l, .iy }) |p| way.add(p, .none),
                .less => for ([_]Phone{ .l, .ah, .s }) |p| way.add(p, .none),
                .ness => for ([_]Phone{ .n, .ah, .s }) |p| way.add(p, .none),
                .full => for ([_]Phone{ .f, .ah, .l }) |p| way.add(p, .none),
            }
        }
        x.index = null;
        x.level = @max(1, x.level -| 2);
        return x;
    };
    return null;
}

/// What letters stand for. The first line that fits is taken. Before and behind, `#` is
/// a vowel letter, `+` a consonant, `_` the edge of the word and `~` one that makes C and
/// G soft.
const Letters = struct { []const u8, []const u8, []const u8, []const Phone };
const spelling = [_]Letters{
    .{ "", "tion", "", &.{ .sh, .ah, .n } },
    .{ "#", "sion", "", &.{ .zh, .ah, .n } },
    .{ "", "sion", "", &.{ .sh, .ah, .n } },
    .{ "", "cious", "", &.{ .sh, .ah, .s } },
    .{ "", "tious", "", &.{ .sh, .ah, .s } },
    .{ "#", "ture", "_", &.{ .ch, .er } },
    .{ "", "ture", "_", &.{ .ch, .er } },
    .{ "", "eigh", "", &.{.ey} },
    .{ "", "igh", "", &.{.ay} },
    .{ "", "augh", "", &.{.ao} },
    .{ "", "ough", "t", &.{.ao} },
    .{ "", "ough", "", &.{.ow} },
    .{ "", "tch", "", &.{.ch} },
    .{ "", "sch", "", &.{ .s, .k } },
    .{ "", "dge", "", &.{.jh} },
    .{ "", "ous", "_", &.{ .ah, .s } },
    .{ "+", "ing", "_", &.{ .ih, .ng } },
    .{ "+", "le", "_", &.{ .ah, .l } },
    .{ "+", "les", "_", &.{ .ah, .l, .z } },
    .{ "", "air", "", &.{ .eh, .r } },
    .{ "", "are", "_", &.{ .eh, .r } },
    .{ "", "ear", "", &.{ .ih, .r } },
    .{ "", "eer", "", &.{ .ih, .r } },
    .{ "", "ore", "", &.{ .ao, .r } },
    .{ "", "our", "", &.{ .aw, .er } },
    .{ "", "ire", "", &.{ .ay, .er } },
    .{ "", "ure", "", &.{ .y, .uh, .r } },
    .{ "", "ch", "", &.{.ch} },
    .{ "", "sh", "", &.{.sh} },
    .{ "", "th", "", &.{.th} },
    .{ "", "ph", "", &.{.f} },
    .{ "_", "wh", "", &.{.w} },
    .{ "_", "wr", "", &.{.r} },
    .{ "_", "kn", "", &.{.n} },
    .{ "", "ck", "", &.{.k} },
    .{ "", "gh", "", &.{} },
    .{ "", "ng", "_", &.{.ng} },
    .{ "", "nk", "", &.{ .ng, .k } },
    .{ "", "qu", "", &.{ .k, .w } },
    .{ "", "ee", "", &.{.iy} },
    .{ "", "ea", "", &.{.iy} },
    .{ "", "ie", "_", &.{.iy} },
    .{ "", "ie", "", &.{.iy} },
    .{ "", "ei", "", &.{.iy} },
    .{ "", "ey", "_", &.{.iy} },
    .{ "", "oo", "k", &.{.uh} },
    .{ "", "oo", "", &.{.uw} },
    .{ "", "oa", "", &.{.ow} },
    .{ "", "oe", "_", &.{.ow} },
    .{ "", "oi", "", &.{.oy} },
    .{ "", "oy", "", &.{.oy} },
    .{ "", "ou", "", &.{.aw} },
    .{ "", "ow", "_", &.{.ow} },
    .{ "", "ow", "", &.{.aw} },
    .{ "", "ai", "", &.{.ey} },
    .{ "", "ay", "", &.{.ey} },
    .{ "", "au", "", &.{.ao} },
    .{ "", "aw", "", &.{.ao} },
    .{ "", "ew", "", &.{.uw} },
    .{ "", "ue", "_", &.{.uw} },
    .{ "", "ui", "", &.{.uw} },
    .{ "", "ar", "", &.{ .aa, .r } },
    .{ "", "or", "", &.{ .ao, .r } },
    .{ "", "er", "", &.{.er} },
    .{ "", "ir", "", &.{.er} },
    .{ "", "ur", "", &.{.er} },
    .{ "", "a", "+e_", &.{.ey} },
    .{ "", "i", "+e_", &.{.ay} },
    .{ "", "o", "+e_", &.{.ow} },
    .{ "", "u", "+e_", &.{.uw} },
    .{ "", "e", "+e_", &.{.iy} },
    .{ "", "a", "_", &.{.ah} },
    .{ "+", "e", "_", &.{} },
    .{ "", "e", "_", &.{.iy} },
    .{ "t", "ed", "_", &.{ .ah, .d } },
    .{ "d", "ed", "_", &.{ .ah, .d } },
    .{ "", "ed", "_", &.{.d} },
    .{ "", "i", "_", &.{.iy} },
    .{ "", "o", "_", &.{.ow} },
    .{ "", "u", "_", &.{.uw} },
    .{ "_+", "y", "_", &.{.ay} },
    .{ "", "y", "_", &.{.iy} },
    .{ "_", "y", "#", &.{.y} },
    .{ "", "a", "", &.{.ae} },
    .{ "", "e", "", &.{.eh} },
    .{ "", "i", "", &.{.ih} },
    .{ "", "o", "", &.{.aa} },
    .{ "", "u", "", &.{.ah} },
    .{ "", "y", "", &.{.ih} },
    .{ "", "c", "~", &.{.s} },
    .{ "", "g", "~", &.{.jh} },
    .{ "", "x", "", &.{ .k, .s } },
    .{ "#", "s", "_", &.{.z} },
};
const vowels = "aeiouy";
fn fits(word: []const u8, from: usize, r: Letters) bool {
    if (!std.mem.startsWith(u8, word[from..], r[1])) return false;
    var i = from;
    var k = r[0].len;
    while (k > 0) {
        k -= 1;
        if (r[0][k] == '_') {
            if (i != 0) return false;
        } else {
            if (i == 0) return false;
            i -= 1;
            if (!is(word[i], r[0][k])) return false;
        }
    }
    i = from + r[1].len;
    for (r[2]) |p| {
        if (p == '_') {
            if (i != word.len) return false;
        } else {
            if (i == word.len or !is(word[i], p)) return false;
            i += 1;
        }
    }
    return true;
}
fn is(c: u8, what: u8) bool {
    const vowel = std.mem.findScalar(u8, vowels, c) != null;
    return switch (what) {
        '#' => vowel,
        '+' => !vowel,
        '~' => c == 'e' or c == 'i' or c == 'y',
        else => c == what,
    };
}
/// Letter by letter.
pub fn spell(word: []const u8) Way {
    var w = Way{};
    var i: usize = 0;
    outer: while (i < word.len) {
        for (spelling) |r| if (fits(word, i, r)) {
            for (r[3]) |p| w.add(p, .none);
            i += r[1].len;
            continue :outer;
        };
        // Two of the same are one sound.
        if (i > 0 and word[i] == word[i - 1]) {
            i += 1;
            continue;
        }
        const one: ?Phone = switch (word[i]) {
            'b' => .b,
            'c', 'k', 'q' => .k,
            'd' => .d,
            'f' => .f,
            'g' => .g,
            'h' => .hh,
            'j' => .jh,
            'l' => .l,
            'm' => .m,
            'n' => .n,
            'p' => .p,
            'r' => .r,
            's' => .s,
            't' => .t,
            'v' => .v,
            'w' => .w,
            'z' => .z,
            else => null,
        };
        if (one) |p| w.add(p, .none);
        i += 1;
    }
    const n = w.syllables();
    // Two syllables lean on the first, more of them on the last but two.
    const strong = if (n <= 3) 0 else n - 3;
    var k: usize = 0;
    for (w.sounds[0..w.len]) |*s| if (s.vowel()) {
        s.stress = if (k == strong) .first else .none;
        k += 1;
    };
    return w;
}

const expect = std.testing.expect;
test "words are said as the dictionary says, by their endings, or letter by letter" {
    const Case = struct { []const u8, usize, bool };
    for ([_]Case{
        .{ "Through", 1, true },     .{ "electric", 3, true }, .{ "don\xe2\x80\x99t", 1, true }, .{ "'cause", 1, true },
        .{ "Caf\xc3\xa9", 2, true }, .{ "dancin'", 2, true },  .{ "neonlight", 3, false },       .{ "synthwave", 2, false },
        .{ "blorping", 2, false },   .{ "hmm", 1, true },      .{ "", 1, false },
    }) |x| {
        const s = say(x[0]);
        errdefer std.debug.print("{s}: {d}\n", .{ x[0], s.first().syllables() });
        try expect(s.first().syllables() == x[1] or x[0].len > 5 and !x[2] and s.first().syllables() <= x[1] + 1);
        try expect(s.known == x[2]);
    }
}
test "the letters are read well enough to count syllables" {
    // Of words that the dictionary has, as if it had them not.
    var walk = book.Walk.from(0);
    var all: usize = 0;
    var right: usize = 0;
    while (walk.next()) |e| if (e.level >= 5) {
        all += 1;
        const n = spell(e.word()).syllables();
        for (e.list()) |way| {
            var m: usize = 0;
            for (way) |s| m += @intFromBool(s.vowel());
            if (m == n) {
                right += 1;
                break;
            }
        }
    };
    errdefer std.debug.print("{d} of {d}\n", .{ right, all });
    try expect(right * 100 > all * 80);
}
