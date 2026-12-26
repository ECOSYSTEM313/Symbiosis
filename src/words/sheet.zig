//! The text of a song. It is plain text, and all that is known about it is read out of
//! it again after each change:
//!
//!     [Verse 1]
//!     Through the city, through the night
//!     ~ Through the empty streets at night
//!     # The second one is quieter
//!
//!     [Chorus]
//!
//! A heading stands in brackets. One without any lines says the lines of the first one
//! with this name again. A line that begins with ~ could stand in the place of the one
//! above it, and one with # is a note to oneself. A | within a word cuts its syllables by
//! hand, as in fi|re.
const std = @import("std");
const phones = @import("phone.zig");
const speech = @import("say.zig");
const cutting = @import("cut.zig");
const rhymes = @import("rhyme.zig");
const meter = @import("meter.zig");
const Sheet = @This();

pub const longest = 60_000;
pub const Span = struct {
    from: u32,
    to: u32,
    pub fn of(s: Span, text: []const u8) []const u8 {
        return text[s.from..s.to];
    }
};
pub const Syllable = struct {
    /// Its letters with whatever stands beside them, as they are sung and printed.
    text: Span,
    /// Its letters alone, without a mark or a quote.
    letters: Span,
    word: u32,
    /// How much it wants to be on a strong beat, from 0 to 1.
    weight: f32,
    stress: phones.Stress,
    /// Its sounds, in those of the word.
    sounds: [2]u8,
    /// Whether the word goes on behind it.
    more: bool,
};
pub const Word = struct {
    text: Span,
    said: speech.Said,
    /// Which way to say it is taken.
    way: u8 = 0,
    syllables: [2]u32,
    line: u32,
    /// Lines that rhyme somewhere else than at their end share a number.
    inner: u8 = 0,
    pub fn sounds(w: *const Word) []const phones.Sound {
        return w.said.ways[w.way].list();
    }
};
pub const What = enum { sung, other, remark, heading, empty };
pub const Line = struct {
    what: What,
    text: Span,
    section: u32,
    words: [2]u32 = .{ 0, 0 },
    syllables: [2]u32 = .{ 0, 0 },
    /// Lines of a section that rhyme share a letter, counted from 1. 0 for one that
    /// rhymes with none.
    rhyme: u8 = 0,
    pub fn count(l: *const Line) usize {
        return l.syllables[1] - l.syllables[0];
    }
};
pub const Kind = enum { verse, chorus, bridge, intro, hook, drop, outro, other };
pub const Section = struct {
    /// Empty for lines before any heading.
    name: Span,
    kind: Kind,
    lines: [2]u32,
    /// The one whose lines it says again.
    again: ?u32 = null,
    foot: ?meter.Found = null,
};

arena: std.heap.ArenaAllocator,
text: []const u8,
sections: []Section = &.{},
lines: []Line = &.{},
words: []Word = &.{},
syllables: []Syllable = &.{},

pub fn deinit(s: *Sheet) void {
    s.arena.deinit();
    s.* = undefined;
}
pub fn kindOf(name: []const u8) Kind {
    const list = [_]struct { []const u8, Kind }{ .{ "pre", .bridge }, .{ "verse", .verse }, .{ "chorus", .chorus }, .{ "refrain", .chorus }, .{ "hook", .hook }, .{ "bridge", .bridge }, .{ "break", .bridge }, .{ "intro", .intro }, .{ "outro", .outro }, .{ "ending", .outro }, .{ "drop", .drop }, .{ "build", .drop } };
    for (list) |x| if (std.ascii.findIgnoreCase(name, x[0]) != null) return x[1];
    return .other;
}
/// Small words that hold a sentence together. They take a beat only if nothing better is
/// there.
fn small(w: *const Word) bool {
    return w.said.known and w.said.level == 14;
}
fn inWord(c: u21) bool {
    return switch (c) {
        '0'...'9', '|' => true,
        else => speech.fold(c).len > 0 or c >= 0x370 and (c < 0x2000 or c > 0x206f) and !(c >= 0x3000 and c <= 0x303f),
    };
}
/// Languages that write a sign for each syllable.
fn alone(c: u21) bool {
    return c >= 0x3040 and c <= 0x30ff or c >= 0x3400 and c <= 0x9fff or c >= 0xac00 and c <= 0xd7a3;
}
const Piece = struct { from: u32, to: u32, c: u21 };
fn letterAt(text: []const u8, i: usize) Piece {
    const n = std.unicode.utf8ByteSequenceLength(text[i]) catch 1;
    const end = @min(text.len, i + n);
    return .{ .from = @intCast(i), .to = @intCast(end), .c = if (n == 1) text[i] else std.unicode.utf8Decode(text[i..end]) catch 0xfffd };
}

/// Remembers how words are said, so that a letter typed does not ask for all of them
/// again.
pub const Memory = struct {
    map: std.StringHashMapUnmanaged(speech.Said) = .empty,
    arena: ?std.heap.ArenaAllocator = null,
    pub fn deinit(m: *Memory) void {
        if (m.arena) |*a| a.deinit();
        m.* = .{};
    }
    fn say(m: *Memory, word: []const u8) !speech.Said {
        if (m.map.count() > 20_000) {
            const from = m.arena.?.child_allocator;
            m.deinit();
            m.arena = .init(from);
        }
        const a = m.arena.?.allocator();
        const e = try m.map.getOrPut(a, word);
        if (!e.found_existing) {
            errdefer _ = m.map.remove(word);
            e.key_ptr.* = try a.dupe(u8, word);
            e.value_ptr.* = speech.say(word);
            sung(e.value_ptr);
        }
        return e.value_ptr.*;
    }
};

/// Of several ways to say a word, singers take the short one: ev'ry, fam'ly.
fn sung(s: *speech.Said) void {
    var best: usize = 0;
    for (s.ways[0..s.many], 0..) |*w, i| if (w.syllables() < s.ways[best].syllables()) {
        best = i;
    };
    if (best > 0) std.mem.swap(speech.Way, &s.ways[0], &s.ways[best]);
}

pub fn read(alloc: std.mem.Allocator, memory: *Memory, source: []const u8) !Sheet {
    var s = Sheet{ .arena = .init(alloc), .text = "" };
    errdefer s.arena.deinit();
    if (memory.arena == null) memory.arena = .init(alloc);
    const a = s.arena.allocator();
    s.text = try a.dupe(u8, source[0..@min(source.len, longest)]);
    const text = s.text;
    var sections: std.ArrayList(Section) = .empty;
    var lines: std.ArrayList(Line) = .empty;
    var words: std.ArrayList(Word) = .empty;
    var syllables: std.ArrayList(Syllable) = .empty;
    try sections.append(a, .{ .name = .{ .from = 0, .to = 0 }, .kind = .other, .lines = .{ 0, 0 } });
    var at: u32 = 0;
    var it = std.mem.splitScalar(u8, text, '\n');
    while (it.next()) |raw| {
        defer at += @intCast(raw.len + 1);
        const lead: u32 = @intCast(raw.len - std.mem.trimStart(u8, raw, " \t").len);
        const body = std.mem.trim(u8, raw, " \t\r");
        const what: What = if (body.len == 0) .empty else if (body[0] == '[' and body[body.len - 1] == ']') .heading else switch (body[0]) {
            '#' => .remark,
            '~' => .other,
            else => .sung,
        };
        if (what == .heading) {
            sections.items[sections.items.len - 1].lines[1] = @intCast(lines.items.len);
            const name = Span{ .from = at + lead + 1, .to = @intCast(at + lead + body.len - 1) };
            try sections.append(a, .{ .name = name, .kind = kindOf(name.of(text)), .lines = .{ @intCast(lines.items.len), 0 } });
        }
        const n: u32 = @intCast(lines.items.len);
        var l = Line{ .what = what, .text = .{ .from = at, .to = @intCast(at + raw.len) }, .section = @intCast(sections.items.len - 1) };
        l.words = .{ @intCast(words.items.len), 0 };
        l.syllables = .{ @intCast(syllables.items.len), 0 };
        if (what == .sung or what == .other) try takeWords(a, memory, text, at + lead + @intFromBool(what == .other), at + lead + @as(u32, @intCast(body.len)), n, &words, &syllables);
        l.words[1] = @intCast(words.items.len);
        l.syllables[1] = @intCast(syllables.items.len);
        try lines.append(a, l);
    }
    sections.items[sections.items.len - 1].lines[1] = @intCast(lines.items.len);
    s.sections = sections.items;
    s.lines = lines.items;
    s.words = words.items;
    s.syllables = syllables.items;
    for (s.sections, 0..) |*x, i| {
        if (i > 0 and !s.sings(x)) x.again = for (s.sections[1..i], 1..) |*y, j| {
            if (y.again == null and s.sings(y) and std.ascii.eqlIgnoreCase(std.mem.trim(u8, y.name.of(text), " "), std.mem.trim(u8, x.name.of(text), " "))) break @intCast(j);
        } else null;
        s.scheme(x);
        try s.walk(x);
    }
    return s;
}
fn sings(s: *const Sheet, x: *const Section) bool {
    for (s.lines[x.lines[0]..x.lines[1]]) |*l| if (l.what == .sung and l.count() > 0) return true;
    return false;
}
fn takeWords(a: std.mem.Allocator, memory: *Memory, text: []const u8, from: u32, to: u32, line: u32, words: *std.ArrayList(Word), syllables: *std.ArrayList(Syllable)) !void {
    const first = syllables.items.len;
    var i = from;
    while (i < to) {
        var p = letterAt(text[0..to], i);
        if (!inWord(p.c) or p.c == '|') {
            i = p.to;
            continue;
        }
        const start = i;
        var end = p.to;
        const single = alone(p.c);
        while (!single and end < to) {
            p = letterAt(text[0..to], end);
            if (!inWord(p.c) or alone(p.c)) break;
            end = p.to;
        }
        // An apostrophe is only a part of the word if letters are on both sides, or if it
        // stands for some that are missing.
        i = end;
        const raw = text[start..end];
        const n: u32 = @intCast(words.items.len);
        const sy: u32 = @intCast(syllables.items.len);
        if (std.mem.trim(u8, raw, "'|").len == 0 or std.mem.eql(u8, raw, "\xe2\x80\x98") or std.mem.eql(u8, raw, "\xe2\x80\x99")) continue;
        var w = Word{ .text = .{ .from = start, .to = end }, .said = undefined, .syllables = .{ sy, sy }, .line = line };
        // The letters without the cuts, and where each of them stands in the text.
        var plain: [64]u8 = undefined;
        var place: [65]u32 = undefined;
        var m: usize = 0;
        var cuts: [cutting.most]u8 = undefined;
        var by_hand: usize = 0;
        var strange = false;
        var k = start;
        while (k < end) {
            const q = letterAt(text, k);
            k = q.to;
            if (q.c == '|') {
                if (m > 0 and by_hand < cuts.len - 1 and (by_hand == 0 or cuts[by_hand - 1] != m)) {
                    cuts[by_hand] = @intCast(m);
                    by_hand += 1;
                }
                continue;
            }
            const f = speech.fold(q.c);
            strange = strange or f.len == 0;
            for (if (f.len == 0) "x" else f) |ch| if (m < plain.len) {
                plain[m] = ch;
                place[m] = q.from;
                m += 1;
            };
        }
        place[m] = end;
        // The word itself, without apostrophes around it.
        var lead: usize = 0;
        while (lead < m and plain[lead] == '\'') lead += 1;
        var tail = m;
        while (tail > lead and plain[tail - 1] == '\'') tail -= 1;
        w.said = if (strange) .{ .many = 1 } else try memory.say(plain[0..m]);
        if (strange) w.said.ways[0] = .{};
        const bare = plain[lead..tail];
        var c = cutting.cut(bare, w.sounds());
        if (by_hand > 0) {
            while (by_hand > 0 and cuts[by_hand - 1] >= tail) by_hand -= 1;
            // Of several ways to say it, the one with so many syllables.
            for (w.said.ways[0..w.said.many], 0..) |*x, j| if (x.syllables() == by_hand + 1) {
                w.way = @intCast(j);
                break;
            };
            c = cutting.cut(bare, w.sounds());
            var own = cutting.Cut{ .count = 1 };
            own.letters[0] = 0;
            for (cuts[0..by_hand]) |x| if (x > lead + own.letters[own.count - 1]) {
                own.letters[own.count] = @intCast(x - lead);
                own.count += 1;
            };
            own.letters[own.count] = @intCast(bare.len);
            // The sounds go along as far as they can.
            for (0..own.count + 1) |j| own.sounds[j] = if (own.count == c.count) c.sounds[j] else @intCast(w.sounds().len * j / own.count);
            c = own;
        }
        for (0..c.count) |j| {
            const stress = c.stress(w.sounds(), j);
            const one = c.count == 1;
            const weight: f32 = if (one) (if (small(&w)) @as(f32, if (stress == .none) 0.1 else 0.3) else 0.85) else switch (stress) {
                .first => 1,
                .second => 0.6,
                .none => 0.05,
                .unknown => 0.5,
            };
            const f = if (j == 0) start else place[lead + c.letters[j]];
            var t = if (j + 1 == c.count) end else place[lead + c.letters[j + 1]];
            while (t > f + 1 and text[t - 1] == '|') t -= 1;
            try syllables.append(a, .{ .text = .{ .from = f, .to = t }, .letters = .{ .from = f, .to = t }, .word = n, .weight = weight, .stress = stress, .sounds = .{ c.sounds[j], c.sounds[j + 1] }, .more = j + 1 < c.count });
        }
        w.syllables[1] = @intCast(syllables.items.len);
        try words.append(a, w);
    }
    // Marks go with the syllable before them, and quotes and brackets that open with the
    // one behind.
    const list = syllables.items[first..];
    for (list, 0..) |*y, k| {
        if (k == 0) {
            y.text.from = clear(text, from, y.text.from);
        }
        const next = if (k + 1 < list.len) list[k + 1].text.from else to;
        const between = text[y.text.to..next];
        const gap = std.mem.findAny(u8, between, " \t") orelse between.len;
        y.text.to += @intCast(std.mem.trimEnd(u8, between[0..gap], "|").len);
        if (k + 1 < list.len and gap < between.len) list[k + 1].text.from = clear(text, y.text.to, next);
    }
}
/// The place from which on there is no gap any more before `to`.
fn clear(text: []const u8, from: u32, to: u32) u32 {
    var i = to;
    while (i > from and text[i - 1] != ' ' and text[i - 1] != '\t') i -= 1;
    return i;
}
/// The last word of a line, which has to rhyme.
pub fn last(s: *const Sheet, l: *const Line) ?*const Word {
    return if (l.words[0] == l.words[1]) null else &s.words[l.words[1] - 1];
}
fn scheme(s: *Sheet, x: *const Section) void {
    var next: u8 = 1;
    const lines = s.lines[x.lines[0]..x.lines[1]];
    for (lines, 0..) |*l, i| {
        if (l.what != .sung) continue;
        const w = s.last(l) orelse continue;
        // The nearest line before it that it rhymes with, best a true rhyme.
        var best: ?*Line = null;
        var how = rhymes.Kind.vowel;
        var k = i;
        while (k > 0) {
            k -= 1;
            const o = &lines[k];
            if (o.what != .sung) continue;
            const q = s.last(o) orelse continue;
            const kind = rhymes.words(&w.said, &q.said);
            const twin = if (kind == .same) .perfect else kind;
            if (@backingInt(twin) < @backingInt(how)) {
                how = twin;
                best = o;
            }
            if (i - k > 12) break;
        }
        const o = best orelse continue;
        if (o.rhyme == 0) {
            o.rhyme = next;
            next +|= 1;
        }
        l.rhyme = o.rhyme;
    }
    // The letters go in the order in which the lines come.
    var seen: [256]u8 = @splat(0);
    var n: u8 = 0;
    for (lines) |*l| if (l.rhyme > 0) {
        if (seen[l.rhyme] == 0) {
            n += 1;
            seen[l.rhyme] = n;
        }
        l.rhyme = seen[l.rhyme];
    };
}
fn walk(s: *Sheet, x: *Section) !void {
    var list: std.ArrayList([]const f32) = .empty;
    const a = s.arena.allocator();
    for (s.lines[x.lines[0]..x.lines[1]]) |*l| if (l.what == .sung and l.count() > 1) try list.append(a, try s.weights(a, l));
    x.foot = meter.find(list.items);
}
pub fn weights(s: *const Sheet, a: std.mem.Allocator, l: *const Line) ![]f32 {
    const own = s.syllables[l.syllables[0]..l.syllables[1]];
    const w = try a.alloc(f32, own.len);
    for (w, own) |*y, z| y.* = z.weight;
    return w;
}
/// Whose lines it says: its own ones, or those of the section that it repeats.
pub fn meant(s: *const Sheet, x: *const Section) *const Section {
    return if (x.again) |i| &s.sections[i] else x;
}
pub fn lineAt(s: *const Sheet, at: usize) usize {
    for (s.lines, 0..) |*l, i| if (at <= l.text.to) return i;
    return s.lines.len - 1;
}
pub fn wordAt(s: *const Sheet, at: usize) ?usize {
    const l = &s.lines[s.lineAt(at)];
    var best: ?usize = null;
    for (s.words[l.words[0]..l.words[1]], l.words[0]..) |*w, i| if (w.text.from <= at) {
        best = i;
    };
    return best orelse if (l.words[0] < l.words[1]) l.words[0] else null;
}
/// Lines that could stand where this one is, and the one that does. They follow each
/// other in the text.
pub fn choices(s: *const Sheet, i: usize) [2]usize {
    var from = i;
    while (from > 0 and s.lines[from].what == .other) from -= 1;
    var to = from + 1;
    while (to < s.lines.len and s.lines[to].what == .other) to += 1;
    return .{ from, to };
}

/// How many of the words that matter begin like another one, and how many have the vowel
/// of another one, in percent.
pub fn sound(s: *const Sheet, l: *const Line) struct { starts: u8, vowels: u8 } {
    var first: [39]u8 = @splat(0);
    var vowel: [39]u8 = @splat(0);
    var n: u32 = 0;
    for (s.words[l.words[0]..l.words[1]]) |*w| {
        if (small(w) or w.sounds().len == 0) continue;
        n += 1;
        if (!w.sounds()[0].vowel()) first[@backingInt(w.sounds()[0].phone)] +|= 1;
        const t = rhymes.tail(w.sounds());
        if (t.len > 0) vowel[@backingInt(t[0].phone)] +|= 1;
    }
    var a: u32 = 0;
    var b: u32 = 0;
    for (first, vowel) |x, y| {
        if (x > 1) a += x;
        if (y > 1) b += y;
    }
    return if (n < 2) .{ .starts = 0, .vowels = 0 } else .{ .starts = @intCast(@min(100, a * 100 / n)), .vowels = @intCast(@min(100, b * 100 / n)) };
}

const expect = std.testing.expect;
const example =
    \\[Verse 1]
    \\Through the city, through the night
    \\~ Through the empty streets at night
    \\We become electric light
    \\Every shadow fades away
    \\# quieter
    \\"We are waiting" for the day!
    \\
    \\[Chorus]
    \\Fi|re, don't let go
    \\
    \\[chorus]
;
test "a song is read into sections, lines, words and syllables" {
    const alloc = std.testing.allocator;
    var memory = Memory{};
    defer memory.deinit();
    var s = try read(alloc, &memory, example);
    defer s.deinit();
    try expect(s.sections.len == 4 and s.sections[1].kind == .verse and s.sections[2].kind == .chorus);
    try expect(s.sections[3].again == 2 and s.meant(&s.sections[3]) == &s.sections[2] and s.sections[1].again == null);
    const counts = [_]struct { usize, usize, u8 }{ .{ 1, 7, 1 }, .{ 2, 7, 0 }, .{ 3, 7, 1 }, .{ 4, 7, 2 }, .{ 5, 0, 0 }, .{ 6, 7, 2 }, .{ 9, 5, 0 } };
    for (counts) |x| {
        errdefer std.debug.print("line {d}: {d} syllables, rhyme {d}\n", .{ x[0], s.lines[x[0]].count(), s.lines[x[0]].rhyme });
        try expect(s.lines[x[0]].count() == x[1] and s.lines[x[0]].rhyme == x[2]);
    }
    try expect(s.sections[1].foot.?.foot == .trochee and s.sections[1].foot.?.feet == 4);
    // What is sung is what stands there, with its marks.
    const six = s.syllables[s.lines[6].syllables[0]..s.lines[6].syllables[1]];
    const want = [_][]const u8{ "\"We", "are", "wait", "ing\"", "for", "the", "day!" };
    for (six, want) |*y, x| try std.testing.expectEqualStrings(x, y.text.of(s.text));
    try expect(six[2].more and !six[3].more);
    const nine = s.syllables[s.lines[9].syllables[0]..s.lines[9].syllables[1]];
    try std.testing.expectEqualStrings("Fi", nine[0].text.of(s.text));
    try std.testing.expectEqualStrings("re,", nine[1].text.of(s.text));
    try std.testing.expectEqualStrings("don't", nine[2].text.of(s.text));
    try expect(s.choices(2)[0] == 1 and s.choices(1)[1] == 3);
    try std.testing.expectEqualStrings("city", s.words[s.wordAt(23).?].text.of(s.text));
}
test "whatever is written can be read, and its syllables stay in their lines" {
    const alloc = std.testing.allocator;
    var memory = Memory{};
    defer memory.deinit();
    var random = std.Random.DefaultPrng.init(8);
    const r = random.random();
    const bits = [_][]const u8{ "a", "e", "night", " ", " ", "\n", "|", "'", "\xe2\x80\x99", "\xc3\xa9", "\xe3\x81\x82", "\xd0\xb6", "[", "]", "~", "#", "-", ",", "\"", "xyz", "7", "\xff", "\t", "ing", "love" };
    for (0..600) |_| {
        var text: std.ArrayList(u8) = .empty;
        defer text.deinit(alloc);
        for (0..r.uintLessThan(usize, 60)) |_| try text.appendSlice(alloc, bits[r.uintLessThan(usize, bits.len)]);
        var s = try read(alloc, &memory, text.items);
        defer s.deinit();
        for (s.lines) |*l| {
            var at = l.text.from;
            for (s.syllables[l.syllables[0]..l.syllables[1]]) |*y| {
                errdefer std.debug.print("{s}\n", .{text.items});
                try expect(y.text.from >= at and y.text.to > y.text.from and y.text.to <= l.text.to);
                at = y.text.to;
            }
        }
        _ = s.lineAt(r.uintAtMost(usize, text.items.len));
        _ = s.wordAt(r.uintAtMost(usize, text.items.len));
    }
}
