//! Where a written word comes apart into syllables. Its letters are laid along its
//! sounds, the sounds are cut as one sings them, and the letters are cut where those are.
const std = @import("std");
const phones = @import("phone.zig");
const speech = @import("say.zig");
const book = @import("book.zig");
const Phone = phones.Phone;
const Sound = phones.Sound;

pub const most = 12;
/// Where each syllable begins, in the bytes of the word and in its sounds.
pub const Cut = struct {
    letters: [most + 1]u8 = undefined,
    sounds: [most + 1]u8 = undefined,
    count: u8 = 0,
    pub fn stress(c: *const Cut, way: []const Sound, i: usize) phones.Stress {
        for (way[c.sounds[i]..c.sounds[i + 1]]) |s| if (s.vowel()) return s.stress;
        return .none;
    }
};

/// What a sound is written with, besides the letters that anybody would expect.
const written = std.enums.EnumArray(Phone, []const []const u8).init(.{
    .aa = &.{ "o", "a", "ah", "ow", "ho", "au", "e" },
    .ae = &.{ "a", "au", "ai", "ha" },
    .ah = &.{ "a", "e", "i", "o", "u", "ou", "oo", "io", "ea", "ia", "ai", "y", "eo", "ah", "ie", "ue", "oe", "ha", "he", "iou", "eou", "oi", "ua", "'" },
    .ao = &.{ "o", "a", "au", "aw", "ough", "augh", "oa", "ou", "oo", "ho", "e" },
    .aw = &.{ "ou", "ow", "ough", "au", "hou" },
    .ay = &.{ "i", "y", "igh", "ie", "ei", "eye", "uy", "ai", "ye", "eigh", "is", "ig", "hi", "ey" },
    .eh = &.{ "e", "ea", "a", "ai", "ie", "ay", "eo", "he", "u", "ei", "ae" },
    .er = &.{ "er", "ir", "ur", "or", "ear", "ar", "our", "re", "yr", "r", "eur", "ure", "err", "urr", "irr", "ere", "oar", "olo", "her", "ier", "ro", "oor", "orr", "arr" },
    .ey = &.{ "a", "ai", "ay", "ei", "ey", "ea", "eigh", "aigh", "e", "au", "et", "ee", "hei", "ae" },
    .ih = &.{ "i", "e", "y", "ui", "a", "ee", "ea", "u", "ie", "ia", "ei", "hi", "ai", "o" },
    .iy = &.{ "e", "ee", "ea", "y", "i", "ie", "ei", "ey", "eo", "ae", "he", "ay", "oe", "eye" },
    .ow = &.{ "o", "oa", "ow", "ough", "oe", "ou", "eau", "ew", "oh", "au", "ho", "aux" },
    .oy = &.{ "oi", "oy" },
    .uh = &.{ "oo", "u", "ou", "o", "eu" },
    .uw = &.{ "oo", "u", "ew", "ue", "ou", "o", "ui", "ough", "oe", "eu", "wo", "ieu", "iew", "hu", "ueue" },
    .b = &.{ "b", "bb", "be" },
    .ch = &.{ "ch", "tch", "t", "c", "cc", "ci", "ti", "te", "cz" },
    .d = &.{ "d", "dd", "ed", "ld", "de", "'d" },
    .dh = &.{ "th", "the" },
    .f = &.{ "f", "ff", "ph", "gh", "lf", "fe", "ft" },
    .g = &.{ "g", "gg", "gh", "gu", "gue", "x" },
    .hh = &.{ "h", "wh", "j", "g" },
    .jh = &.{ "j", "g", "dge", "ge", "dg", "gg", "d", "di", "gi", "dj" },
    .k = &.{ "k", "c", "ck", "ch", "q", "qu", "cc", "lk", "que", "ke", "kh", "x", "cu", "kk", "cqu", "xc" },
    .l = &.{ "l", "ll", "le", "sl", "lle", "ln", "el" },
    .m = &.{ "m", "mm", "mb", "mn", "lm", "me", "gm", "mme" },
    .n = &.{ "n", "nn", "kn", "gn", "ne", "pn", "mn", "nne", "on", "en", "dn", "nd" },
    .ng = &.{ "ng", "n", "ngue" },
    .p = &.{ "p", "pp", "pe", "ph" },
    .r = &.{ "r", "rr", "wr", "rh", "re", "rre", "er", "ur", "ar", "or", "rrh" },
    .s = &.{ "s", "ss", "c", "sc", "ce", "se", "ps", "st", "sse", "sw", "z", "x", "ts", "sce", "xc" },
    .sh = &.{ "sh", "ti", "ci", "ssi", "si", "ch", "s", "ss", "ce", "sci", "sch", "c", "che", "xi", "t" },
    .t = &.{ "t", "tt", "ed", "te", "bt", "ght", "pt", "tte", "th", "tw", "d", "ct", "'t" },
    .th = &.{ "th", "tth", "the" },
    .v = &.{ "v", "ve", "f", "vv", "lve", "w", "ph" },
    .w = &.{ "w", "wh", "u", "o", "ou" },
    .y = &.{ "y", "i", "j", "u", "e", "ll" },
    .z = &.{ "z", "s", "zz", "se", "x", "ze", "es", "ss", "cz", "ts", "'s", "ds" },
    .zh = &.{ "s", "si", "g", "ge", "z", "j", "ti", "zi", "x" },
});
/// Two sounds that a letter can stand for by itself.
const pairs = [_]struct { []const u8, Phone, Phone }{ .{ "x", .k, .s }, .{ "x", .g, .z }, .{ "xc", .k, .s }, .{ "u", .y, .uw }, .{ "u", .y, .uh }, .{ "ew", .y, .uw }, .{ "eau", .y, .uw }, .{ "eu", .y, .uw }, .{ "ue", .y, .uw }, .{ "iew", .y, .uw }, .{ "u", .y, .ah }, .{ "u", .y, .er }, .{ "qu", .k, .w }, .{ "o", .w, .ah }, .{ "o", .w, .aa }, .{ "oi", .w, .aa }, .{ "z", .t, .s }, .{ "zz", .t, .s }, .{ "le", .ah, .l }, .{ "'ll", .ah, .l }, .{ "'ve", .ah, .v }, .{ "'t", .ah, .t }, .{ "n't", .ah, .n }, .{ "m", .ah, .m }, .{ "ire", .er, .y }, .{ "ed", .ah, .d } };

const room = 48;
/// Which letters belong to each sound, as cheaply as it goes. `out` gets where the
/// letters of each sound begin.
fn lay(word: []const u8, way: []const Sound, out: []u8) void {
    const never = 1e9;
    var cost: [room + 1][phones.longest + 1]f32 = @splat(@splat(never));
    var from: [room + 1][phones.longest + 1][2]u8 = undefined;
    cost[0][0] = 0;
    for (0..word.len + 1) |i| for (0..way.len + 1) |j| {
        const now = cost[i][j];
        if (now >= never) continue;
        const go = struct {
            fn f(c: *[room + 1][phones.longest + 1]f32, b: *[room + 1][phones.longest + 1][2]u8, a: usize, z: usize, di: usize, dj: usize, x: f32) void {
                if (x >= c[a + di][z + dj]) return;
                c[a + di][z + dj] = x;
                b[a + di][z + dj] = .{ @intCast(di), @intCast(dj) };
            }
        }.f;
        // A letter that says nothing. That is mostly an E at the end.
        if (i < word.len) go(&cost, &from, i, j, 1, 0, now + @as(f32, switch (word[i]) {
            '\'' => 0.1,
            'e' => 0.9,
            'h', 'w', 't', 'b', 'g' => 1.6,
            else => 2.2,
        }));
        if (j == way.len) continue;
        const p = way[j].phone;
        go(&cost, &from, i, j, 0, 1, now + 2.5);
        for (written.getPtrConst(p).*, 0..) |g, n| if (std.mem.startsWith(u8, word[i..], g)) {
            // Long ones say more than short ones, and the first ones are the usual ones.
            go(&cost, &from, i, j, g.len, 1, now + 0.02 * @as(f32, @floatFromInt(n)) + 0.3 / @as(f32, @floatFromInt(g.len)));
        };
        if (i < word.len) go(&cost, &from, i, j, 1, 1, now + 3);
        if (j + 1 < way.len) for (pairs) |x| if (x[1] == p and x[2] == way[j + 1].phone and std.mem.startsWith(u8, word[i..], x[0])) go(&cost, &from, i, j, x[0].len, 2, now + 0.5);
    };
    var i = word.len;
    var j = way.len;
    while (i > 0 or j > 0) {
        const step = from[i][j];
        i -= step[0];
        for (0..step[1]) |k| out[j - 1 - k] = @intCast(i);
        j -= step[1];
    }
}
/// Whether English begins a syllable with these.
fn opens(s: []const Sound) bool {
    if (s.len <= 1) return s.len == 0 or s[0].phone != .ng and s[0].phone != .zh;
    const a = s[0].phone;
    const b = s[1].phone;
    if (s.len == 2) return switch (b) {
        .r => switch (a) {
            .p, .b, .t, .d, .k, .g, .f, .th, .sh => true,
            else => false,
        },
        .l => switch (a) {
            .p, .b, .k, .g, .f, .s => true,
            else => false,
        },
        .w => switch (a) {
            .t, .d, .k, .g, .s, .th => true,
            else => false,
        },
        .y => switch (a) {
            .p, .b, .k, .g, .f, .v, .m, .hh => true,
            else => false,
        },
        .p, .t, .k, .m, .n => a == .s,
        else => false,
    };
    return s.len == 3 and a == .s and (b == .p or b == .t or b == .k) and opens(s[1..]);
}
/// Cuts a word that is said like this. `word` is as `say.plain` gives it.
pub fn cut(word: []const u8, way: []const Sound) Cut {
    var c = Cut{};
    var peaks: [phones.longest]u8 = undefined;
    var n: usize = 0;
    for (way, 0..) |s, i| if (s.vowel()) {
        peaks[n] = @intCast(i);
        n += 1;
    };
    // Each of them needs a letter.
    n = @min(@max(1, n), most, @max(1, word.len));
    c.count = @intCast(n);
    c.letters[0] = 0;
    c.sounds[0] = 0;
    c.letters[n] = @intCast(word.len);
    c.sounds[n] = @intCast(way.len);
    if (n == 1) return c;
    var at: [phones.longest]u8 = @splat(0);
    if (word.len <= room) lay(word, way, &at) else for (0..way.len) |i| {
        at[i] = @intCast(i * word.len / way.len);
    }
    for (1..n) |k| {
        const a = peaks[k - 1];
        const b = peaks[k];
        // As many consonants as can begin a syllable go to the right one.
        var first = a + 1;
        while (first < b and !opens(way[first..b])) first += 1;
        // A short vowel with stress keeps one: cit-y, mis-ter.
        if (first == a + 1 and first < b and way[a].phone.short() and way[a].stress != .none) first += 1;
        var x: usize = if (first < way.len) at[first] else word.len;
        // An X is two sounds, and stays with the first.
        if (first > 0 and first < b and at[first] == at[first - 1]) x += 1;
        // Two of the same letter are parted, as in hap-py. One that is only written twice
        // belongs to both.
        if (first < b or first > a + 1) {
            const end = if (first + 1 < way.len) at[first + 1] else word.len;
            if (first < b and x + 1 < end and word[x] == word[x + 1] and std.mem.findScalar(u8, "aeiou", word[x]) == null) x += 1;
            if (first == b and x >= 2 and word[x - 1] == word[x - 2] and std.mem.findScalar(u8, "aeiou", word[x - 1]) == null) x -= 1;
        }
        // What is only an ending stays whole: wait-ing.
        for ([_][]const u8{ "ing", "ings" }) |e| if (k == n - 1 and std.mem.endsWith(u8, word, e) and word.len > e.len) {
            const stem = word[0 .. word.len - e.len];
            const twice = stem.len > 2 and stem[stem.len - 1] == stem[stem.len - 2] and !base(stem);
            const own = twice or base(stem) or withE(stem);
            if (own) x = stem.len - @intFromBool(twice);
            if (own) first = if (twice) @min(first, b) else b;
        };
        x = std.math.clamp(x, c.letters[k - 1] + 1, word.len - (n - k));
        c.letters[k] = @intCast(x);
        c.sounds[k] = @intCast(@max(first, c.sounds[k - 1] + 1));
    }
    return c;
}
fn base(word: []const u8) bool {
    // Names are none.
    return if (book.find(word)) |e| e.level > 0 else false;
}
fn withE(word: []const u8) bool {
    var buf: [80]u8 = undefined;
    return base(std.fmt.bufPrint(&buf, "{s}e", .{word}) catch return false);
}

test "words come apart where a singer takes them apart" {
    var wrong: usize = 0;
    for ([_][]const u8{
        "mu-sic",      "e-lec-tric",   "cit-y",       "hap-py",     "run-ning",   "wait-ing",    "beau-ti-ful", "for-ev-er",
        "shad-ow",     "mis-ter",      "through",     "strengths",  "a-way",      "day-light",   "to-night",    "de-light",
        "vi-bra-tion", "cre-a-tion",   "danc-ing",    "sum-mer",    "win-dow",    "lit-tle",     "peo-ple",     "ta-ble",
        "nev-er",      "riv-er",       "o-cean",      "mo-tion",    "ma-chine",   "sil-ver",     "fi-re",       "re-mem-ber",
        "to-mor-row",  "yes-ter-day",  "but-ter-fly", "mel-o-dy",   "har-mo-ny",  "sing-ing",    "burn-ing",    "o-pen",
        "bro-ken",     "a-lone",       "be-lieve",    "heav-en",    "an-gel",     "dia-mond",    "sto-ry",      "don't",
        "an-y-thing",  "eve-ry-thing", "un-der",      "u-ni-verse", "sym-pho-ny", "won-der",     "let-ter",     "ex-act",
        "ques-tion",   "qui-et",       "i-de-a",      "noi-sy",     "cir-cle",    "tel-e-phone", "wa-ter",      "let-ting",
        "fall-ing",    "smil-ing",     "whis-per",    "se-cret",    "hun-gry",    "lone-ly",     "care-less",   "some-times",
    }) |x| {
        var word: [40]u8 = undefined;
        const n = std.mem.replace(u8, x, "-", "", &word);
        const w = word[0 .. x.len - n];
        const said = speech.say(w);
        // Of several ways to say it, the test takes the one with this many syllables.
        var way = said.first();
        for (said.ways[0..said.many]) |*y| if (y.syllables() == n + 1) {
            way = y;
            break;
        };
        const c = cut(w, way.list());
        var got: [60]u8 = undefined;
        var g = std.Io.Writer.fixed(&got);
        for (0..c.count) |i| try g.print("{s}{s}", .{ if (i > 0) "-" else "", w[c.letters[i]..c.letters[i + 1]] });
        if (!std.mem.eql(u8, g.buffered(), x)) {
            std.debug.print("{s} instead of {s}\n", .{ g.buffered(), x });
            wrong += 1;
        }
    }
    try std.testing.expect(wrong == 0);
}
test "every word of the dictionary comes apart into syllables with letters and a vowel" {
    var walk = book.Walk.from(0);
    while (walk.next()) |e| for (e.list()) |way| {
        const c = cut(e.word(), way);
        var n: usize = 0;
        for (way) |s| n += @intFromBool(s.vowel());
        try std.testing.expect(c.count == @max(1, @min(n, e.len, most)) and c.letters[c.count] == e.len and c.sounds[c.count] == way.len);
        for (0..c.count) |i| {
            errdefer std.debug.print("{s}\n", .{e.word()});
            try std.testing.expect(c.letters[i] < c.letters[i + 1] and c.sounds[i] <= c.sounds[i + 1]);
        }
    };
}
