//! Reads what Rekordbox writes to a stick for players: the database
//! PIONEER/rekordbox/export.pdb with tracks and playlists, and for each track the
//! analysis files with its beats and cues. It only reads. The layout of both has been
//! worked out by others, above all by Deep Symmetry for Crate Digger. Nothing here
//! trusts a length or an offset from a file.
const std = @import("std");
const Allocator = std.mem.Allocator;

pub const Track = struct {
    id: u32,
    /// From the top of the stick, as "/Contents/...".
    path: []const u8,
    analysis: []const u8,
    title: []const u8,
    artist: []const u8 = "",
    key: []const u8 = "",
    bpm: f64,
    seconds: u32,
    rating: u8,
    rate: u32,
};
/// A playlist, with the folders it is in as part of its name.
pub const List = struct { name: []const u8, tracks: []const u32 };
pub const Export = struct { tracks: []const Track, lists: []const List };

fn int(comptime T: type, data: []const u8, at: usize, order: std.builtin.Endian) !T {
    if (at > data.len or data.len - at < @sizeOf(T)) return error.Damaged;
    return std.mem.readInt(T, data[at..][0..@sizeOf(T)], order);
}
fn le(comptime T: type, data: []const u8, at: usize) !T {
    return int(T, data, at, .little);
}
fn be(comptime T: type, data: []const u8, at: usize) !T {
    return int(T, data, at, .big);
}
fn part(data: []const u8, at: usize, len: usize) ![]const u8 {
    if (at > data.len or data.len - at < len) return error.Damaged;
    return data[at..][0..len];
}

/// UTF-16 to UTF-8, up to a zero. What is no character becomes a mark for that.
fn wide(a: Allocator, bytes: []const u8, order: std.builtin.Endian) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (i + 1 < bytes.len) : (i += 2) {
        var c: u21 = std.mem.readInt(u16, bytes[i..][0..2], order);
        if (c == 0) break;
        if (c >= 0xd800 and c < 0xdc00 and i + 3 < bytes.len) {
            const low = std.mem.readInt(u16, bytes[i + 2 ..][0..2], order);
            if (low >= 0xdc00 and low < 0xe000) {
                c = 0x10000 + ((c - 0xd800) << 10) + (low - 0xdc00);
                i += 2;
            }
        }
        var buf: [4]u8 = undefined;
        const n = std.unicode.utf8Encode(c, &buf) catch std.unicode.utf8Encode(0xfffd, &buf) catch unreachable;
        try out.appendSlice(a, buf[0..n]);
    }
    return out.toOwnedSlice(a);
}
/// Each byte as the letter of that number.
fn narrow(a: Allocator, bytes: []const u8) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    for (bytes) |b| {
        if (b == 0) break;
        var buf: [2]u8 = undefined;
        const n = std.unicode.utf8Encode(b, &buf) catch unreachable;
        try out.appendSlice(a, buf[0..n]);
    }
    return out.toOwnedSlice(a);
}
/// A string of the database, at `at`.
fn string(a: Allocator, row: []const u8, at: usize) ![]const u8 {
    const kind = (try part(row, at, 1))[0];
    if (kind & 1 != 0) return narrow(a, try part(row, at + 1, (kind >> 1) -| 1));
    const len = try le(u16, row, at + 1);
    if (len < 4) return error.Damaged;
    const body = try part(row, at + 4, len - 4);
    return if (kind == 0x90) wide(a, body, .little) else narrow(a, body);
}

const Table = enum(u32) { tracks = 0, artists = 2, keys = 5, lists = 7, entries = 8 };
/// The rows of one table, each as all that follows its beginning in its page.
const Rows = struct {
    data: []const u8,
    size: usize,
    page: u32,
    last: u32,
    left: usize,
    at: usize = 0,
    count: usize = 0,
    done: bool = false,

    fn init(data: []const u8, table: Table) !Rows {
        const size = try le(u32, data, 4);
        if (size < 512 or size > 65536 or !std.math.isPowerOfTwo(size)) return error.NotRekordbox;
        const tables = try le(u32, data, 8);
        for (0..@min(tables, 64)) |i| {
            const entry = 0x1c + i * 16;
            if (try le(u32, data, entry) != @backingInt(table)) continue;
            var r = Rows{ .data = data, .size = size, .page = try le(u32, data, entry + 8), .last = try le(u32, data, entry + 12), .left = data.len / size };
            try r.open();
            return r;
        }
        return .{ .data = data, .size = size, .page = 0, .last = 0, .left = 0, .done = true };
    }
    fn sheet(r: *const Rows) ![]const u8 {
        // A page number is whatever the file says, and may be past what 32 bits can count.
        const at = std.math.mul(usize, r.page, r.size) catch return error.Damaged;
        return part(r.data, at, r.size);
    }
    fn open(r: *Rows) !void {
        const p = try r.sheet();
        r.at = 0;
        // Some pages hold no rows but notes of their own.
        r.count = 0;
        if (p[0x1b] & 0x40 != 0) return;
        const small: usize = p[0x18];
        // The count of row places has 13 bits, shared with the count of rows.
        r.count = small | @as(usize, p[0x19] & 0x1f) << 8;
        if (r.count > (r.size - 0x28) / 2) return error.Damaged;
    }
    fn next(r: *Rows) !?[]const u8 {
        while (!r.done) {
            const p = try r.sheet();
            while (r.at < r.count) {
                const i = r.at;
                r.at += 1;
                const group = r.size - (i / 16) * 0x24;
                if (group < 0x24) return error.Damaged;
                const present = try le(u16, p, group - 4);
                if (present >> @intCast(i % 16) & 1 == 0) continue;
                const offset = try le(u16, p, group - 6 - 2 * (i % 16));
                if (0x28 + @as(usize, offset) >= r.size) return error.Damaged;
                return p[0x28 + @as(usize, offset) ..];
            }
            // A chain of pages that comes around would never end.
            if (r.page == r.last or r.left == 0) r.done = true else {
                r.left -= 1;
                r.page = try le(u32, p, 0x0c);
                if (r.page >= r.data.len / r.size) r.done = true else try r.open();
            }
        }
        return null;
    }
};

/// The whole database. Everything it returns is in `a`, which should be an arena.
pub fn read(a: Allocator, data: []const u8) !Export {
    var artists: std.AutoHashMapUnmanaged(u32, []const u8) = .empty;
    var keys: std.AutoHashMapUnmanaged(u32, []const u8) = .empty;
    var rows = try Rows.init(data, .artists);
    while (try rows.next()) |row| {
        const far = try le(u16, row, 0) & 4 != 0;
        const at: usize = if (far) try le(u16, row, 0x0a) else (try part(row, 9, 1))[0];
        try artists.put(a, try le(u32, row, 4), try string(a, row, at));
    }
    rows = try Rows.init(data, .keys);
    while (try rows.next()) |row| try keys.put(a, try le(u32, row, 0), try string(a, row, 8));

    var tracks: std.ArrayList(Track) = .empty;
    rows = try Rows.init(data, .tracks);
    while (try rows.next()) |row| {
        const text = struct {
            fn get(al: Allocator, r: []const u8, i: usize) ![]const u8 {
                return string(al, r, try le(u16, r, 0x5e + 2 * i));
            }
        }.get;
        try tracks.append(a, .{
            .id = try le(u32, row, 0x48),
            .rate = try le(u32, row, 0x08),
            .bpm = @as(f64, @floatFromInt(try le(u32, row, 0x38))) / 100,
            .seconds = try le(u16, row, 0x54),
            .rating = @min(5, (try part(row, 0x59, 1))[0]),
            .artist = artists.get(try le(u32, row, 0x44)) orelse "",
            .key = keys.get(try le(u32, row, 0x20)) orelse "",
            .analysis = try text(a, row, 14),
            .title = try text(a, row, 17),
            .path = try text(a, row, 20),
        });
    }

    const Node = struct { parent: u32, order: u32, id: u32, folder: bool, name: []const u8 };
    var nodes: std.AutoArrayHashMapUnmanaged(u32, Node) = .empty;
    rows = try Rows.init(data, .lists);
    while (try rows.next()) |row| {
        const node = Node{ .parent = try le(u32, row, 0), .order = try le(u32, row, 8), .id = try le(u32, row, 12), .folder = try le(u32, row, 16) != 0, .name = try string(a, row, 20) };
        try nodes.put(a, node.id, node);
    }
    const Entry = struct {
        list: u32,
        index: u32,
        track: u32,
        fn before(_: void, x: @This(), y: @This()) bool {
            return if (x.list != y.list) x.list < y.list else x.index < y.index;
        }
    };
    var entries: std.ArrayList(Entry) = .empty;
    rows = try Rows.init(data, .entries);
    while (try rows.next()) |row| try entries.append(a, .{ .index = try le(u32, row, 0), .track = try le(u32, row, 4), .list = try le(u32, row, 8) });
    std.mem.sort(Entry, entries.items, {}, Entry.before);

    var lists: std.ArrayList(List) = .empty;
    for (nodes.values()) |node| {
        if (node.folder) continue;
        var name = node.name;
        var parent = node.parent;
        for (0..8) |_| {
            const up = nodes.get(parent) orelse break;
            name = try std.fmt.allocPrint(a, "{s} / {s}", .{ up.name, name });
            parent = up.parent;
        }
        var own: std.ArrayList(u32) = .empty;
        for (entries.items) |e| if (e.list == node.id) try own.append(a, e.track);
        try lists.append(a, .{ .name = name, .tracks = try own.toOwnedSlice(a) });
    }
    const byName = struct {
        fn before(_: void, x: List, y: List) bool {
            return std.ascii.lessThanIgnoreCase(x.name, y.name);
        }
    }.before;
    std.mem.sort(List, lists.items, {}, byName);
    return .{ .tracks = try tracks.toOwnedSlice(a), .lists = try lists.toOwnedSlice(a) };
}

pub const Beat = struct { number: u16, bpm: f64, seconds: f64 };
pub const Cue = struct {
    /// 0 is a memory cue, 1 is hot cue A.
    hot: u32,
    seconds: f64,
    /// Where a loop ends.
    end: ?f64 = null,
};
pub const Analysis = struct { beats: []const Beat = &.{}, cues: []const Cue = &.{} };

fn milliseconds(v: u32) f64 {
    return @as(f64, @floatFromInt(v)) / 1000;
}
/// Adds what one analysis file knows. The .DAT has beats and cues, the .EXT has the
/// cues of newer players, which take the place of the old ones.
pub fn analysis(a: Allocator, into: *Analysis, data: []const u8) !void {
    if (!std.mem.eql(u8, try part(data, 0, 4), "PMAI")) return error.NotRekordbox;
    var at: usize = try be(u32, data, 4);
    var old: std.ArrayList(Cue) = .empty;
    var new: std.ArrayList(Cue) = .empty;
    while (at +| 12 <= data.len) {
        const len = try be(u32, data, at + 8);
        if (len < 12) return error.Damaged;
        const section = try part(data, at, len);
        at += len;
        const tag = section[0..4];
        if (std.mem.eql(u8, tag, "PQTZ")) {
            const count = try be(u32, section, 20);
            if (count > (section.len -| 24) / 8) return error.Damaged;
            const beats = try a.alloc(Beat, count);
            for (beats, 0..) |*b, i| b.* = .{
                .number = try be(u16, section, 24 + 8 * i),
                .bpm = @as(f64, @floatFromInt(try be(u16, section, 26 + 8 * i))) / 100,
                .seconds = milliseconds(try be(u32, section, 28 + 8 * i)),
            };
            into.beats = beats;
        } else if (std.mem.eql(u8, tag, "PCOB") or std.mem.eql(u8, tag, "PCO2")) {
            const newer = tag[3] == '2';
            var e: usize = try be(u32, section, 4);
            while (e +| 40 <= section.len) {
                const size = try be(u32, section, e + 8);
                if (size < 40) return error.Damaged;
                const entry = try part(section, e, size);
                e += size;
                const loop = entry[if (newer) 16 else 28] == 2;
                const from: usize = if (newer) 20 else 32;
                const cue = Cue{ .hot = try be(u32, entry, 12), .seconds = milliseconds(try be(u32, entry, from)), .end = if (loop) milliseconds(try be(u32, entry, from + 4)) else null };
                try (if (newer) &new else &old).append(a, cue);
            }
        }
    }
    if (new.items.len > 0) into.cues = try new.toOwnedSlice(a) else if (old.items.len > 0) {
        // Hot cues and memory cues are in sections of their own.
        var all: std.ArrayList(Cue) = .empty;
        try all.appendSlice(a, into.cues);
        try all.appendSlice(a, old.items);
        into.cues = try all.toOwnedSlice(a);
    }
}
