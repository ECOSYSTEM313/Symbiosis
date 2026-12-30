//! Parse a query just once for a whole collection. A saved crate rule and a
//! temporary filter have the same semantics, and neither modifies membership.
const std = @import("std");
const Library = @import("library.zig");
const Song = Library.Song;
const Search = @This();

pub const Order = enum { added, title, bpm, key, rating };
valid: bool = false,
order: Order = .added,
crates: u8 = 0,
query: std.ArrayList(u8) = .empty,
ids: std.ArrayList(u64) = .empty,

pub fn deinit(s: *Search, a: std.mem.Allocator) void {
    s.ids.deinit(a);
    s.query.deinit(a);
}

pub fn find(s: *Search, l: *const Library, query: []const u8, crates: u8, order: Order) ![]const u64 {
    if (s.valid and order == s.order and crates == s.crates and std.mem.eql(u8, s.query.items, query)) return s.ids.items;
    s.valid = false;
    try s.query.resize(l.alloc, query.len);
    @memcpy(s.query.items, query);
    try s.ids.ensureTotalCapacity(l.alloc, l.songs.items.len);
    s.ids.clearRetainingCapacity();
    const terms = Query.parse(query);
    var rules: [8]?Query = @splat(null);
    for (l.rules, 0..) |rule, i| {
        if (rule.len > 0 and (crates >> @intCast(i)) & 1 != 0) rules[i] = Query.parse(rule);
    }
    // A list has an order of its own, which it keeps unless another one is asked for.
    const list: ?[]const u64 = if (l.shown) |i| l.lists.items[i].ids else null;
    const many = if (list) |ids| ids.len else l.songs.items.len;
    try s.ids.ensureTotalCapacity(l.alloc, many);
    for (0..many) |k| {
        const index = if (list) |ids| l.indices.get(ids[k]) orelse continue else k;
        const song = &l.songs.items[index];
        if (!terms.matches(song)) continue;
        if (crates != 0 and song.crates & crates == 0) {
            for (&rules) |*rule| {
                if (rule.*) |*r| if (r.matches(song)) break;
            } else continue;
        }
        s.ids.appendAssumeCapacity(@intCast(index));
    }
    if (order != .added) std.mem.sortUnstable(u64, s.ids.items, Sorting{ .by = order, .songs = l.songs.items }, Sorting.before);
    for (s.ids.items) |*i| i.* = l.songs.items[@intCast(i.*)].id;
    s.order = order;
    s.crates = crates;
    s.valid = true;
    return s.ids.items;
}

const Sorting = struct {
    by: Order,
    songs: []const Song,
    fn before(ctx: Sorting, left: u64, right: u64) bool {
        const a = &ctx.songs[@intCast(left)];
        const b = &ctx.songs[@intCast(right)];
        switch (ctx.by) {
            .bpm => if (a.bpm != b.bpm) return b.bpm == 0 or (a.bpm != 0 and a.bpm < b.bpm),
            .rating => if (a.rating != b.rating) return a.rating > b.rating,
            .key => if (!std.mem.eql(u8, a.camelot, b.camelot)) {
                if (a.camelot.len == 0 or b.camelot.len == 0) return b.camelot.len == 0;
                if (a.camelot.len != b.camelot.len) return a.camelot.len < b.camelot.len;
                return std.mem.lessThan(u8, a.camelot, b.camelot);
            },
            .title => {},
            .added => return left < right,
        }
        if (std.ascii.eqlIgnoreCase(a.title(), b.title())) return left < right;
        return std.ascii.lessThanIgnoreCase(a.title(), b.title());
    }
};

const Query = struct {
    const Term = union(enum) {
        word: []const u8,
        tag: []const u8,
        key: []const u8,
        near: []const u8,
        rating: u8,
        bpm: [2]f64,

        fn parse(word: []const u8) !Term {
            if (std.mem.findScalar(u8, word, ':')) |sep| {
                const name = word[0..sep];
                const value = word[sep + 1 ..];
                const eq = std.ascii.eqlIgnoreCase;
                if (eq(name, "tag")) return .{ .tag = value };
                if (eq(name, "key")) return .{ .key = value };
                if (eq(name, "near")) return .{ .near = value };
                if (eq(name, "rating")) return .{ .rating = try std.fmt.parseInt(u8, value, 10) };
                if (eq(name, "bpm")) {
                    const end = std.mem.findScalar(u8, value, '-') orelse value.len;
                    const low = try std.fmt.parseFloat(f64, value[0..end]);
                    const high = if (end == value.len) low else try std.fmt.parseFloat(f64, value[end + 1 ..]);
                    return .{ .bpm = .{ low, high } };
                }
            }
            return .{ .word = word };
        }
    };
    terms: [32]Term = undefined,
    count: usize = 0,
    valid: bool = false,

    fn parse(text: []const u8) Query {
        var q: Query = .{};
        var it = std.mem.tokenizeAny(u8, text, " \t\n\r");
        while (it.next()) |word| {
            if (q.count == q.terms.len) return q;
            q.terms[q.count] = Term.parse(word) catch return q;
            q.count += 1;
        }
        q.valid = true;
        return q;
    }
    fn matches(q: *const Query, song: *const Song) bool {
        if (!q.valid) return false;
        const has = std.ascii.findIgnoreCase;
        const eq = std.ascii.eqlIgnoreCase;
        for (q.terms[0..q.count]) |term| switch (term) {
            .word => |w| if (has(song.path, w) == null and has(song.name, w) == null and has(song.artist, w) == null and has(song.tags, w) == null and !eq(song.key, w) and !eq(song.camelot, w)) return false,
            .tag => |w| if (has(song.tags, w) == null) return false,
            .rating => |n| if (song.rating < n) return false,
            .bpm => |range| if (song.bpm == 0 or !(song.bpm >= range[0] and song.bpm <= range[1])) return false,
            .key => |w| if (!eq(song.key, w) and !eq(song.camelot, w)) return false,
            .near => |w| if (!compatible(w, song.camelot)) return false,
        };
        return true;
    }
};

/// A matching number includes its relative major or minor. Adjacent numbers
/// must share the same letter, including the 12–1 boundary.
fn compatible(a: []const u8, b: []const u8) bool {
    if (a.len < 2 or a.len > 3 or b.len < 2) return false;
    const letter = std.ascii.toUpper(a[a.len - 1]);
    if (letter != 'A' and letter != 'B') return false;
    const x = std.fmt.parseInt(u8, a[0 .. a.len - 1], 10) catch return false;
    if (x < 1 or x > 12) return false;
    const y = std.fmt.parseInt(u8, b[0 .. b.len - 1], 10) catch return false;
    const delta = @max(x, y) - @min(x, y);
    return delta == 0 or (letter == b[b.len - 1] and (delta == 1 or delta == 11));
}
