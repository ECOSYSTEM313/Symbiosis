//! The dictionary, as tools/words.py has baked it: how words sound, how usual they are,
//! and which ones mean the same.
const std = @import("std");
const Sound = @import("phone.zig").Sound;
const data = @embedFile("book.bin");
const start = 22;

fn number(at: usize) u32 {
    return std.mem.readInt(u32, data[at..][0..4], .little);
}
fn three(at: usize) u32 {
    return std.mem.readInt(u24, data[at..][0..3], .little);
}
const per_block = 16;
pub fn count() u32 {
    return number(6);
}
fn blocks() u32 {
    return number(10);
}
fn body() usize {
    return start + 4 * @as(usize, blocks());
}
fn setsAt() usize {
    return body() + number(18);
}
pub const longest = 28;
pub const most_ways = 6;
pub const Way = []const Sound;
pub const Entry = struct {
    index: u32,
    letters: [longest]u8,
    len: u8,
    /// From 0 for names and what nobody has counted to 15 for the most usual words.
    level: u4,
    ways: [most_ways]Way,
    many: u8,
    pub fn word(e: *const Entry) []const u8 {
        return e.letters[0..e.len];
    }
    pub fn list(e: *const Entry) []const Way {
        return e.ways[0..e.many];
    }
};
/// Goes through all words in the order of their letters.
pub const Walk = struct {
    entry: Entry = undefined,
    next_index: u32 = 0,
    at: usize = 0,

    pub fn from(block: u32) Walk {
        return .{ .next_index = block * per_block, .at = if (block < blocks()) body() + number(start + 4 * @as(usize, block)) else 0 };
    }
    /// It holds until the next one is asked for.
    pub fn next(w: *Walk) ?*const Entry {
        if (w.next_index >= count()) return null;
        const e = &w.entry;
        const same = data[w.at];
        const more = data[w.at + 1];
        @memcpy(e.letters[same..][0..more], data[w.at + 2 ..][0..more]);
        e.len = same + more;
        w.at += 2 + @as(usize, more);
        const byte = data[w.at];
        w.at += 1;
        e.level = @truncate(byte);
        e.many = byte >> 4;
        for (e.ways[0..e.many]) |*x| {
            const n = data[w.at];
            x.* = @ptrCast(data[w.at + 1 ..][0..n]);
            w.at += 1 + @as(usize, n);
        }
        e.index = w.next_index;
        w.next_index += 1;
        return e;
    }
};
pub fn get(index: u32) Entry {
    var w = Walk.from(index / per_block);
    while (true) {
        const e = w.next().?;
        if (e.index == index) return e.*;
    }
}
/// In small letters, with a straight apostrophe.
pub fn find(word: []const u8) ?Entry {
    if (word.len == 0 or word.len > longest) return null;
    // The last block that begins at or before the word.
    var low: u32 = 0;
    var high: u32 = blocks();
    while (high - low > 1) {
        const middle = (low + high) / 2;
        var w = Walk.from(middle);
        if (std.mem.order(u8, w.next().?.word(), word) == .gt) high = middle else low = middle;
    }
    var w = Walk.from(low);
    for (0..per_block) |_| {
        const e = w.next() orelse return null;
        switch (std.mem.order(u8, e.word(), word)) {
            .eq => return e.*,
            .gt => return null,
            .lt => {},
        }
    }
    return null;
}

pub const Tie = enum(u2) { same, opposite, wider, close };
pub const Kin = struct { index: u32, tie: Tie, level: u4 };
const Set = struct {
    kind: u8,
    words: usize,
    many: usize,
    near: usize,
    end: usize,
    fn read(at: usize) Set {
        const n: usize = data[at] & 15;
        const m: usize = data[at] >> 4;
        return .{ .kind = data[at + 1], .words = at + 2, .many = n, .near = at + 2 + 3 * n, .end = at + 2 + 3 * (n + m) };
    }
    fn has(s: Set, index: u32) bool {
        for (0..s.many) |i| if (three(s.words + 3 * i) == index) return true;
        return false;
    }
};
/// Words that mean the same, the opposite, or something near. The most usual ones of
/// each sort come first.
pub fn kin(index: u32, out: []Kin) []Kin {
    var wanted: [256]struct { set: u32, tie: Tie } = undefined;
    var n: usize = 0;
    var many: usize = 0;
    var at = setsAt();
    for (0..number(14)) |_| {
        const s = Set.read(at);
        at = s.end;
        if (!s.has(index)) continue;
        for (0..s.many) |i| add(out, &many, three(s.words + 3 * i), .same, index);
        for (0..(s.end - s.near) / 3) |i| if (n < wanted.len) {
            const x = three(s.near + 3 * i);
            wanted[n] = .{ .set = x & 0x3fffff, .tie = switch (x >> 22) {
                0 => .opposite,
                1 => .wider,
                else => .close,
            } };
            n += 1;
        };
    }
    std.mem.sort(@TypeOf(wanted[0]), wanted[0..n], {}, struct {
        fn before(_: void, a: @TypeOf(wanted[0]), b: @TypeOf(wanted[0])) bool {
            return a.set < b.set;
        }
    }.before);
    at = setsAt();
    var k: usize = 0;
    for (0..number(14)) |i| {
        if (k == n) break;
        const s = Set.read(at);
        at = s.end;
        while (k < n and wanted[k].set == i) : (k += 1) for (0..s.many) |j| add(out, &many, three(s.words + 3 * j), wanted[k].tie, index);
    }
    for (out[0..many]) |*x| x.level = get(x.index).level;
    std.mem.sort(Kin, out[0..many], {}, struct {
        fn before(_: void, a: Kin, b: Kin) bool {
            return if (a.tie != b.tie) @backingInt(a.tie) < @backingInt(b.tie) else a.level > b.level;
        }
    }.before);
    return out[0..many];
}
fn add(out: []Kin, many: *usize, index: u32, tie: Tie, own: u32) void {
    if (index == own or many.* == out.len) return;
    for (out[0..many.*]) |*x| if (x.index == index) return;
    out[many.*] = .{ .index = index, .tie = tie, .level = 0 };
    many.* += 1;
}

const expect = std.testing.expect;
test "every word of the dictionary is found again" {
    try expect(std.mem.startsWith(u8, data, "WORDS1"));
    var w = Walk.from(0);
    var last: [longest]u8 = undefined;
    var len: usize = 0;
    while (w.next()) |e| {
        try expect(e.many > 0 and std.mem.order(u8, last[0..len], e.word()) == .lt);
        for (e.list()) |way| for (way) |s| try expect(@backingInt(s.phone) < 39);
        len = e.len;
        @memcpy(last[0..len], e.word());
        if (e.index % 97 == 0) {
            const again = find(e.word()).?;
            try expect(again.index == e.index and again.many == e.many);
        }
    }
    try expect(w.next_index == count() and w.at + body() - body() == setsAt());
    try expect(find("qwertz") == null and find("") == null and find("zzzzzz") == null);
}
test "words that mean the same are known, and so is the opposite" {
    var room: [200]Kin = undefined;
    const all = kin(find("bright").?.index, &room);
    var brilliant = false;
    for (all) |x| brilliant = brilliant or std.mem.eql(u8, get(x.index).word(), "brilliant");
    try expect(brilliant);
    var dark = false;
    for (kin(find("light").?.index, &room)) |x| dark = dark or x.tie == .opposite and std.mem.eql(u8, get(x.index).word(), "dark");
    try expect(dark);
}
