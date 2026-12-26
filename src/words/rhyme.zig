//! What rhymes, and how well. A rhyme begins at the last vowel that has stress, and goes
//! to the end.
const std = @import("std");
const phones = @import("phone.zig");
const book = @import("book.zig");
const speech = @import("say.zig");
const Sound = phones.Sound;

pub const Kind = enum {
    /// The same word again.
    same,
    /// Light and night.
    perfect,
    /// Nearly: time and line, home and stone.
    near,
    /// Only the vowels agree: rain and fade.
    vowel,
    none,
};
/// From the last vowel with stress to the end. All of a word that has none.
pub fn tail(way: []const Sound) []const Sound {
    var i = way.len;
    var last: ?usize = null;
    while (i > 0) {
        i -= 1;
        if (!way[i].vowel()) continue;
        if (way[i].stress == .first or way[i].stress == .second) return way[i..];
        if (last == null) last = i;
    }
    return way[last orelse 0 ..];
}
fn vowelsOf(s: []const Sound, out: *[phones.longest]Sound) []const Sound {
    var n: usize = 0;
    for (s) |x| if (x.vowel()) {
        out[n] = x;
        n += 1;
    };
    return out[0..n];
}
fn alike(a: []const Sound, b: []const Sound) bool {
    if (a.len != b.len) return false;
    for (a, b) |x, y| if (x.phone != y.phone) return false;
    return true;
}
/// 1 for two tails that are the same, and 0 for two that have nothing in common.
pub fn likeness(a: []const Sound, b: []const Sound) f32 {
    if (a.len == 0 or b.len == 0) return 0;
    var one: [phones.longest]Sound = undefined;
    var two: [phones.longest]Sound = undefined;
    const x = vowelsOf(a, &one);
    const y = vowelsOf(b, &two);
    if (x.len == 0 or x.len != y.len) return 0;
    var far: f32 = 0;
    for (x, y, 0..) |p, q, i| far += phones.apart(p.phone, q.phone) * @as(f32, if (i == 0) 1.4 else 0.7);
    // The consonants, and how many more one of them has.
    const all = phones.distance(a, b);
    return @max(0, 1 - far - 0.45 * all);
}
pub fn compare(a: []const Sound, b: []const Sound) Kind {
    if (alike(a, b)) return .same;
    const x = tail(a);
    const y = tail(b);
    // Night and night are no rhyme, and neither are night and knight.
    if (alike(x, y)) return .perfect;
    const how = likeness(x, y);
    if (how >= 0.7) return .near;
    var one: [phones.longest]Sound = undefined;
    var two: [phones.longest]Sound = undefined;
    if (x.len > 0 and y.len > 0 and alike(vowelsOf(x, &one), vowelsOf(y, &two))) return .vowel;
    return .none;
}
/// The best of all ways to say both.
pub fn words(a: *const speech.Said, b: *const speech.Said) Kind {
    var best = Kind.none;
    for (a.ways[0..a.many]) |*x| for (b.ways[0..b.many]) |*y| {
        const k = compare(x.list(), y.list());
        if (@backingInt(k) < @backingInt(best)) best = k;
    };
    return best;
}
/// How many syllables at the end sound alike, counted from the last one. It goes on
/// before the tail, as in creation and vibration.
pub fn depth(a: []const Sound, b: []const Sound) usize {
    var i = a.len;
    var j = b.len;
    var n: usize = 0;
    while (i > 0 and j > 0) {
        i -= 1;
        j -= 1;
        // Only the vowels have to agree, as they do for whoever raps.
        while (i > 0 and !a[i].vowel()) i -= 1;
        while (j > 0 and !b[j].vowel()) j -= 1;
        if (!a[i].vowel() or !b[j].vowel() or phones.apart(a[i].phone, b[j].phone) > 0.2) break;
        n += 1;
    }
    return n;
}

pub const Found = struct { index: u32, kind: Kind, level: u4, syllables: u8, score: f32 };
pub const Wish = struct {
    /// So many syllables would be best. Zero for any.
    syllables: u8 = 0,
    /// Only words that are known, or all that the dictionary has.
    rare: bool = false,
};
/// Words of the dictionary that rhyme with this, the best ones first.
pub fn search(way: []const Sound, own: ?u32, wish: Wish, out: []Found) []Found {
    const end = tail(way);
    var n: usize = 0;
    if (end.len == 0 or out.len == 0) return out[0..0];
    var walk = book.Walk.from(0);
    while (walk.next()) |e| {
        if (e.index == own or e.level == 0 and !wish.rare) continue;
        var best: ?Found = null;
        for (e.list()) |x| {
            const kind = compare(way, x);
            if (kind == .none or kind == .same) continue;
            var many: u8 = 0;
            for (x) |s| many += @intFromBool(s.vowel());
            var score: f32 = switch (kind) {
                .perfect => 84,
                .near => 30 + 30 * likeness(end, tail(x)),
                else => 12,
            };
            score += @as(f32, @floatFromInt(e.level)) * 2.2 + @as(f32, @floatFromInt(@min(4, depth(way, x)))) * 2;
            if (wish.syllables > 0) score -= 18 * @as(f32, @floatFromInt(@abs(@as(i32, many) - wish.syllables)));
            // Whoever asks for bright does not mean light's plural.
            if (best == null or score > best.?.score) best = .{ .index = e.index, .kind = kind, .level = e.level, .syllables = many, .score = score };
        }
        const x = best orelse continue;
        var i = n;
        if (n == out.len) {
            if (out[n - 1].score >= x.score) continue;
            i = n - 1;
        } else n += 1;
        while (i > 0 and out[i - 1].score < x.score) : (i -= 1) out[i] = out[i - 1];
        out[i] = x;
    }
    return out[0..n];
}

const expect = std.testing.expect;
fn sayAs(a: []const u8, b: []const u8, kind: Kind) !void {
    const x = speech.say(a);
    const y = speech.say(b);
    const k = words(&x, &y);
    errdefer std.debug.print("{s} and {s}: {t}, {d:.2}\n", .{ a, b, k, likeness(tail(x.first().list()), tail(y.first().list())) });
    try expect(k == kind);
}
test "rhymes go by the sound and not by the letters" {
    try sayAs("light", "night", .perfect);
    try sayAs("motion", "ocean", .perfect);
    try sayAs("day", "way", .perfect);
    try sayAs("though", "snow", .perfect);
    try sayAs("night", "knight", .same);
    try sayAs("love", "move", .none);
    try sayAs("time", "line", .near);
    try sayAs("home", "stone", .near);
    try sayAs("rain", "fade", .vowel);
    try sayAs("cat", "moon", .none);
    try sayAs("creation", "vibration", .perfect);
    const a = speech.say("creation");
    const b = speech.say("vibration");
    try expect(depth(a.first().list(), b.first().list()) >= 2);
}
test "a search finds usual words first, with as many syllables as are wanted" {
    var room: [60]Found = undefined;
    const said = speech.say("light");
    const any = search(said.first().list(), said.index, .{}, &room);
    try expect(any.len == room.len and any[0].kind == .perfect);
    var night = false;
    for (any[0..12]) |x| night = night or std.mem.eql(u8, book.get(x.index).word(), "night");
    try expect(night);
    const two = search(said.first().list(), said.index, .{ .syllables = 2 }, &room);
    try expect(two[0].syllables == 2 and two[3].syllables == 2);
    var tonight = false;
    for (two[0..12]) |x| tonight = tonight or std.mem.eql(u8, book.get(x.index).word(), "tonight");
    try expect(tonight);
}
