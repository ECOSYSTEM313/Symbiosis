//! Finds the first sound track in an MP4, M4A or QuickTime file: how it is packed, what
//! its decoder has to know, and where each packet lies. Files that come in pieces, as
//! some websites send them, have none of that at one place and are no sound here.
const std = @import("std");
const Packet = @import("alac.zig").Packet;

const Box = struct { name: [4]u8, body: []const u8 };
/// One box after the other.
const Boxes = struct {
    left: []const u8,
    fn next(b: *Boxes) ?Box {
        if (b.left.len < 8) return null;
        var head: usize = 8;
        var size: u64 = std.mem.readInt(u32, b.left[0..4], .big);
        if (size == 1) {
            if (b.left.len < 16) return null;
            size = std.mem.readInt(u64, b.left[8..16], .big);
            head = 16;
        } else if (size == 0) size = b.left.len;
        if (size < head) return null;
        // What was cut off ends with the file.
        const n: usize = @intCast(@min(size, b.left.len));
        const box = Box{ .name = b.left[4..8].*, .body = b.left[head..n] };
        b.left = b.left[n..];
        return box;
    }
};
fn find(in: []const u8, name: *const [4]u8) ?[]const u8 {
    var all = Boxes{ .left = in };
    while (all.next()) |x| if (std.mem.eql(u8, &x.name, name)) return x.body;
    return null;
}
fn word(b: []const u8, at: usize) ?u32 {
    return if (at + 4 <= b.len) std.mem.readInt(u32, b[at..][0..4], .big) else null;
}

/// What the decoder is: "alac", or "mp4a" for AAC, or another name of four letters.
codec: [4]u8,
/// What stands beside the name, with the boxes that the decoder reads.
entry: []const u8,
table: []const u8,
const Mp4 = @This();

pub fn is(file: []const u8) bool {
    if (file.len < 12) return false;
    for ([_]*const [4]u8{ "ftyp", "moov", "mdat", "wide" }) |x| if (std.mem.eql(u8, file[4..8], x)) return true;
    return false;
}
pub fn from(file: []const u8) ?Mp4 {
    var tracks = Boxes{ .left = find(file, "moov") orelse return null };
    while (tracks.next()) |t| {
        if (!std.mem.eql(u8, &t.name, "trak")) continue;
        const media = find(t.body, "mdia") orelse continue;
        const kind = find(media, "hdlr") orelse continue;
        if (kind.len < 12 or !std.mem.eql(u8, kind[8..12], "soun")) continue;
        const table = find(find(media, "minf") orelse continue, "stbl") orelse continue;
        const list = find(table, "stsd") orelse continue;
        if (list.len < 8) continue;
        var entries = Boxes{ .left = list[8..] };
        const e = entries.next() orelse continue;
        return .{ .codec = e.name, .entry = e.body, .table = table };
    }
    return null;
}
/// What the decoder of Apple Lossless has to know.
pub fn cookie(m: *const Mp4) ?[]const u8 {
    if (m.entry.len < 28) return null;
    // QuickTime has more in front of the boxes.
    const more: usize = switch (std.mem.readInt(u16, m.entry[8..10], .big)) {
        0 => 0,
        1 => 16,
        else => return null,
    };
    if (m.entry.len < 28 + more) return null;
    const inside = m.entry[28 + more ..];
    const x = find(inside, "alac") orelse find(find(inside, "wave") orelse return null, "alac") orelse return null;
    return if (x.len > 4) x[4..] else null;
}
/// Where the packets lie, in order. Packets that are not there any more are left out.
pub fn packets(m: *const Mp4, alloc: std.mem.Allocator, file: []const u8) error{ NotASound, OutOfMemory }![]Packet {
    const no = error.NotASound;
    const sizes = find(m.table, "stsz") orelse return no;
    const runs = find(m.table, "stsc") orelse return no;
    const wide = find(m.table, "co64");
    const places = wide orelse find(m.table, "stco") orelse return no;
    const each = word(sizes, 4) orelse return no;
    const count = word(sizes, 8) orelse return no;
    const chunks = word(places, 4) orelse return no;
    const run_count = word(runs, 4) orelse return no;
    // Each of them has a size of its own, or at least one byte.
    if (count > if (each == 0) (sizes.len - 12) / 4 else file.len) return no;
    if (chunks > (places.len - 8) / @as(usize, if (wide == null) 4 else 8) or run_count > (runs.len - 8) / 12) return no;
    var all: std.ArrayList(Packet) = .empty;
    errdefer all.deinit(alloc);
    try all.ensureTotalCapacity(alloc, count);
    var run: usize = 0;
    outer: for (0..chunks) |c| {
        // From this place on another number of packets lies in each.
        while (run + 1 < run_count and word(runs, 8 + 12 * (run + 1)).? <= c + 1) run += 1;
        if (run_count == 0) break;
        var at: u64 = if (wide == null) word(places, 8 + 4 * c).? else std.mem.readInt(u64, places[8 + 8 * c ..][0..8], .big);
        for (0..word(runs, 8 + 12 * run + 4).?) |_| {
            if (all.items.len == count) break :outer;
            const n: u64 = if (each != 0) each else word(sizes, 12 + 4 * all.items.len).?;
            if (at > file.len or n > file.len - at) break :outer;
            all.appendAssumeCapacity(.{ .at = @intCast(at), .len = @intCast(n) });
            at += n;
        }
    }
    return all.toOwnedSlice(alloc);
}
