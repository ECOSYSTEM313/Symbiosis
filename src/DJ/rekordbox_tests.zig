//! A stick that is made up here, as small as one can be.
const std = @import("std");
const rekordbox = @import("rekordbox.zig");
const Import = @import("rekordbox_import.zig");
const Library = @import("library.zig");
const Lead = @import("lead.zig");
const alloc = std.testing.allocator;
const expect = std.testing.expect;
const expectEqualStrings = std.testing.expectEqualStrings;

const size = 4096;
fn set(buf: []u8, at: usize, comptime T: type, v: T) void {
    std.mem.writeInt(T, buf[at..][0..@sizeOf(T)], v, .little);
}
fn short(buf: []u8, at: usize, text: []const u8) usize {
    buf[at] = @intCast((text.len + 1) << 1 | 1);
    @memcpy(buf[at + 1 ..][0..text.len], text);
    return text.len + 1;
}
/// One page with its rows, which are put there by `fill`.
fn page(buf: []u8, rows: []const []const u8) void {
    buf[0x18] = @intCast(rows.len);
    var at: usize = 0;
    var present: u16 = 0;
    for (rows, 0..) |row, i| {
        @memcpy(buf[0x28 + at ..][0..row.len], row);
        set(buf, size - 6 - 2 * i, u16, @intCast(at));
        present |= @as(u16, 1) << @intCast(i);
        at += row.len + 8;
    }
    set(buf, size - 4, u16, present);
}
fn stick() ![]u8 {
    const data = try alloc.alloc(u8, 6 * size);
    @memset(data, 0);
    set(data, 4, u32, size);
    set(data, 8, u32, 5);
    for ([_]u32{ 0, 2, 5, 7, 8 }, 0..) |table, i| {
        set(data, 0x1c + 16 * i, u32, table);
        set(data, 0x1c + 16 * i + 8, u32, @intCast(i + 1));
        set(data, 0x1c + 16 * i + 12, u32, @intCast(i + 1));
    }
    var track: [200]u8 = @splat(0);
    set(&track, 0, u16, 0x24);
    set(&track, 0x08, u32, 44100);
    set(&track, 0x20, u32, 3);
    set(&track, 0x38, u32, 12800);
    set(&track, 0x44, u32, 9);
    set(&track, 0x48, u32, 5);
    set(&track, 0x54, u16, 60);
    track[0x59] = 4;
    // All 21 strings are empty but three.
    var at: usize = 0x5e + 2 * 21;
    const none = at;
    at += short(&track, at, "");
    for (0..21) |i| set(&track, 0x5e + 2 * i, u16, @intCast(none));
    for ([_]usize{ 14, 17, 20 }, [_][]const u8{ "/PIONEER/a.DAT", "Night Drive", "/Contents/a.mp3" }) |i, text| {
        set(&track, 0x5e + 2 * i, u16, @intCast(at));
        at += short(&track, at, text);
    }
    page(data[size..][0..size], &.{&track});
    var artist: [40]u8 = @splat(0);
    set(&artist, 0, u16, 0x60);
    set(&artist, 4, u32, 9);
    artist[9] = 10;
    _ = short(&artist, 10, "Somebody");
    page(data[2 * size ..][0..size], &.{&artist});
    var key: [20]u8 = @splat(0);
    set(&key, 0, u32, 3);
    _ = short(&key, 8, "Dbm");
    page(data[3 * size ..][0..size], &.{&key});
    var folder: [40]u8 = @splat(0);
    set(&folder, 12, u32, 1);
    set(&folder, 16, u32, 1);
    _ = short(&folder, 20, "Sets");
    var list: [40]u8 = @splat(0);
    set(&list, 0, u32, 1);
    set(&list, 12, u32, 2);
    _ = short(&list, 20, "Friday");
    page(data[4 * size ..][0..size], &.{ &folder, &list });
    var entry: [12]u8 = @splat(0);
    set(&entry, 0, u32, 1);
    set(&entry, 4, u32, 5);
    set(&entry, 8, u32, 2);
    page(data[5 * size ..][0..size], &.{&entry});
    return data;
}

test "the database of a stick gives its tracks and playlists" {
    const data = try stick();
    defer alloc.free(data);
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const x = try rekordbox.read(arena.allocator(), data);
    try std.testing.expectEqual(1, x.tracks.len);
    const t = x.tracks[0];
    try expectEqualStrings("Night Drive", t.title);
    try expectEqualStrings("Somebody", t.artist);
    try expectEqualStrings("Dbm", t.key);
    try expectEqualStrings("/Contents/a.mp3", t.path);
    try expect(t.bpm == 128 and t.rating == 4 and t.seconds == 60 and t.rate == 44100);
    try expectEqualStrings("Sets / Friday", x.lists[0].name);
    try std.testing.expectEqualSlices(u32, &.{5}, x.lists[0].tracks);
}
test "a damaged database is refused or read in part, and never read past its end" {
    const data = try stick();
    defer alloc.free(data);
    var random = std.Random.DefaultPrng.init(7);
    const r = random.random();
    for (0..4000) |_| {
        const copy = try alloc.dupe(u8, data);
        defer alloc.free(copy);
        for (0..1 + r.uintLessThan(usize, 12)) |_| copy[r.uintLessThan(usize, copy.len)] = r.int(u8);
        var arena = std.heap.ArenaAllocator.init(alloc);
        defer arena.deinit();
        _ = rekordbox.read(arena.allocator(), copy[0..r.intRangeAtMost(usize, 0, copy.len)]) catch {};
        _ = rekordbox.read(arena.allocator(), copy) catch {};
        var got: rekordbox.Analysis = .{};
        rekordbox.analysis(arena.allocator(), &got, copy[size..]) catch {};
    }
}

test "a page far behind what 32 bits can count is damage at the start, and the end of a chain" {
    const data = try stick();
    defer alloc.free(data);
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    // The first page of the tracks. Times the size of a page, two of these come around
    // to a page that is there on a machine of 32 bits.
    for ([_]u32{ 0xffff_ffff, 0x0010_0000, 0x8000_0001, 6 }) |far| {
        set(data, 0x1c + 8, u32, far);
        try std.testing.expectError(error.Damaged, rekordbox.read(arena.allocator(), data));
    }
    set(data, 0x1c + 8, u32, 1);
    // Now the page of the tracks is not the last one, and says which one follows.
    set(data, 0x1c + 12, u32, 99);
    for ([_]u32{ 0xffff_ffff, 0x0010_0000, 0x000f_ffff, 0x8000_0001, 6 }) |far| {
        set(data, size + 0x0c, u32, far);
        const x = try rekordbox.read(arena.allocator(), data);
        try std.testing.expectEqual(1, x.tracks.len);
        try expectEqualStrings("Night Drive", x.tracks[0].title);
    }
}
test "an analysis whose first section or first cue is far behind its end holds nothing" {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    var got: rekordbox.Analysis = .{};
    for ([_]u32{ 0xffff_ffff, 0xffff_fff8, 0xffff_fff4, 0xffff_ffd8 }) |far| {
        var bytes: [64]u8 = @splat(0);
        @memcpy(bytes[0..4], "PMAI");
        std.mem.writeInt(u32, bytes[4..8], far, .big);
        try rekordbox.analysis(arena.allocator(), &got, &bytes);
        // The same for the first cue in a section of cues.
        std.mem.writeInt(u32, bytes[4..8], 12, .big);
        @memcpy(bytes[12..16], "PCOB");
        std.mem.writeInt(u32, bytes[16..20], far, .big);
        std.mem.writeInt(u32, bytes[20..24], 52, .big);
        try rekordbox.analysis(arena.allocator(), &got, &bytes);
    }
    try expect(got.beats.len == 0 and got.cues.len == 0);
}
fn section(out: *std.Io.Writer, tag: []const u8, head: u32, body: []const u8) !void {
    try out.writeAll(tag);
    try out.writeInt(u32, head, .big);
    try out.writeInt(u32, @intCast(12 + body.len), .big);
    try out.writeAll(body);
}
test "beats and cues are read, and the newer cues take the place of the old ones" {
    var bytes: [1024]u8 = undefined;
    var w = std.Io.Writer.fixed(&bytes);
    try w.writeAll("PMAI");
    try w.writeInt(u32, 12, .big);
    try w.writeInt(u32, 0, .big);
    var beats: [12 + 3 * 8]u8 = @splat(0);
    std.mem.writeInt(u32, beats[8..12], 3, .big);
    for (0..3) |i| {
        std.mem.writeInt(u16, beats[12 + 8 * i ..][0..2], @intCast(i + 1), .big);
        std.mem.writeInt(u16, beats[14 + 8 * i ..][0..2], 12000, .big);
        std.mem.writeInt(u32, beats[16 + 8 * i ..][0..4], @intCast(100 + 500 * i), .big);
    }
    try section(&w, "PQTZ", 24, &beats);
    var cue: [12 + 56]u8 = @splat(0);
    std.mem.writeInt(u32, cue[0..4], 24, .big);
    // The entry begins 12 bytes into the body, 24 into the section.
    const e = cue[12..];
    @memcpy(e[0..4], "PCPT");
    std.mem.writeInt(u32, e[8..12], 56, .big);
    std.mem.writeInt(u32, e[12..16], 2, .big);
    e[28] = 2;
    std.mem.writeInt(u32, e[32..36], 1000, .big);
    std.mem.writeInt(u32, e[36..40], 3000, .big);
    try section(&w, "PCOB", 24, &cue);
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    var got: rekordbox.Analysis = .{};
    try rekordbox.analysis(arena.allocator(), &got, w.buffered());
    try std.testing.expectEqual(3, got.beats.len);
    try expect(got.beats[2].seconds == 1.1 and got.beats[0].bpm == 120);
    try std.testing.expectEqual(1, got.cues.len);
    try expect(got.cues[0].hot == 2 and got.cues[0].seconds == 1 and got.cues[0].end.? == 3);
}

const sample = rekordbox.Track{ .id = 1, .path = "/Contents/a.mp3", .analysis = "", .title = "A", .artist = "B", .key = "Dbm", .bpm = 120, .seconds = 300, .rating = 3, .rate = 44100 };

test "a steady grid needs no pins, hot cues keep their pads and memory cues take the others" {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    var beats: [400]rekordbox.Beat = undefined;
    for (&beats, 0..) |*b, i| b.* = .{ .number = @intCast((i + 3) % 4 + 1), .bpm = 120, .seconds = 0.25 + 0.5 * @as(f64, @floatFromInt(i)) };
    const t = try Import.made(a, a, sample, .{ .beats = &beats, .cues = &.{
        .{ .hot = 0, .seconds = 30 },
        .{ .hot = 2, .seconds = 10 },
        .{ .hot = 0, .seconds = 10.01 },
        .{ .hot = 0, .seconds = 5 },
        .{ .hot = 0, .seconds = 900 },
    } }, 0);
    try std.testing.expectApproxEqAbs(120, t.bpm, 1e-6);
    // The first beat of a bar is the second one here.
    try std.testing.expectApproxEqAbs(0.75, t.anchor, 1e-6);
    try expect(t.pins.len == 0);
    try expect(t.cues[0].? == 5 and t.cues[1].? == 10 and t.cues[2].? == 30 and t.cues[3] == null);
    try expectEqualStrings("C#m", t.key);
}
test "what Rekordbox counts before the sound is taken off beats and cues" {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    var beats: [400]rekordbox.Beat = undefined;
    for (&beats, 0..) |*b, i| b.* = .{ .number = @intCast(i % 4 + 1), .bpm = 120, .seconds = 0.02 + 0.5 * @as(f64, @floatFromInt(i)) };
    const t = try Import.made(a, a, sample, .{ .beats = &beats, .cues = &.{
        .{ .hot = 1, .seconds = 0.01 },
        .{ .hot = 2, .seconds = 8 },
    } }, 0.05);
    // The first beat falls before the sound, so the next bar holds the grid.
    try std.testing.expectApproxEqAbs(1.97, t.anchor, 1e-6);
    try expect(t.cues[0].? == 0);
    try std.testing.expectApproxEqAbs(7.95, t.cues[1].?, 1e-9);
}
/// The first frame of an MP3 of 128 kbit/s, with a header of Xing in it.
fn start(out: []u8, encoder: []const u8, delay: u16, sum: bool) void {
    @memset(out, 0);
    out[0..4].* = .{ 0xff, 0xfb, 0x90, 0x00 };
    @memcpy(out[36..][0..4], "Info");
    const at = 44;
    @memcpy(out[at..][0..encoder.len], encoder);
    out[at + 21] = @intCast(delay >> 4);
    out[at + 22] = @intCast((delay & 15) << 4);
    if (sum) std.mem.writeInt(u16, out[at + 34 ..][0..2], Lead.crc(out[0 .. at + 34]), .big);
}
test "the start of an MP3 says how much Rekordbox counts before its sound" {
    var f: [417]u8 = undefined;
    const rate = 44100.0;
    // No header of any kind.
    @memset(&f, 0);
    f[0..4].* = .{ 0xff, 0xfb, 0x90, 0x00 };
    try std.testing.expectApproxEqAbs(529.0 / rate, Lead.mp3("", &f), 1e-12);
    // LAME with a checksum that is right counts its own frame too.
    start(&f, "LAME3.100", 576, true);
    try std.testing.expectApproxEqAbs((576 + 529 + 1152.0) / rate, Lead.mp3("", &f), 1e-12);
    start(&f, "LAME3.100", 576, false);
    try std.testing.expectApproxEqAbs((576 + 529.0) / rate, Lead.mp3("", &f), 1e-12);
    start(&f, "Lavc61.3", 576, true);
    try std.testing.expectApproxEqAbs((576 + 529.0) / rate, Lead.mp3("", &f), 1e-12);
    start(&f, "Lavf61.1", 576, false);
    try std.testing.expectApproxEqAbs(529.0 / rate, Lead.mp3("", &f), 1e-12);
    // What iTunes notes down goes before the rest.
    @memset(&f, 0);
    f[0..4].* = .{ 0xff, 0xfb, 0x90, 0x00 };
    const note = "COMM\x00\x00iTunSMPB\x00 00000000 00000210 00000A2C 00000000003E1234";
    try std.testing.expectApproxEqAbs((528 + 529.0) / rate, Lead.mp3(note, &f), 1e-12);
    try expect(Lead.mp3("", "no frame here at all") == 0);
    try expect(Lead.id3("ID3\x04\x00\x00\x00\x00\x02\x01") == 257 + 10);
    // Damaged data says something or nothing, and no more.
    var random = std.Random.DefaultPrng.init(7);
    for (0..4000) |_| {
        random.random().bytes(&f);
        f[0..2].* = .{ 0xff, 0xfb };
        _ = Lead.mp3(f[0..random.random().uintLessThan(usize, f.len)], f[0..random.random().uintLessThan(usize, f.len)]);
    }
}
test "a grid that drifts keeps its beats within a few milliseconds with few pins" {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    var beats: [600]rekordbox.Beat = undefined;
    var at: f64 = 0.1;
    for (&beats, 0..) |*b, i| {
        b.* = .{ .number = @intCast(i % 4 + 1), .bpm = 120, .seconds = at };
        at += 0.5 + 0.02 * @sin(@as(f64, @floatFromInt(i)) / 50);
    }
    const t = try Import.made(a, a, sample, .{ .beats = &beats }, 0);
    try expect(t.pins.len > 2 and t.pins.len < 100);
    const even = 60 / t.bpm * 44100;
    var k: usize = 0;
    for (beats, 0..) |b, i| {
        const place = beats[0].seconds * 44100 + @as(f64, @floatFromInt(i)) * even;
        while (k + 2 < t.pins.len and t.pins[k + 1].at < place) k += 1;
        const p = t.pins[k];
        const q = t.pins[k + 1];
        const frame = @as(f64, @floatFromInt(p.frame)) + (place - p.at) / (q.at - p.at) * @as(f64, @floatFromInt(q.frame - p.frame));
        try std.testing.expectApproxEqAbs(b.seconds, frame / 44100, 0.007);
    }
}
test "what was prepared here stays, and a second import takes the place of the lists" {
    var l: Library = .{ .alloc = alloc };
    defer l.deinit();
    const own = try l.add("/Volumes/X/Contents/own.mp3");
    l.get(own).?.cues[0] = 0;
    const tracks = [_]Import.Track{
        .{ .number = 1, .path = "/Volumes/X/Contents/own.mp3", .name = "Own", .artist = "B", .key = "Am", .seconds = 100, .bpm = 120, .rating = 5 },
        .{ .number = 2, .path = "/Volumes/X/Contents/new.mp3", .name = "New", .artist = "C", .key = "C#m", .seconds = 100, .bpm = 124, .rating = 2 },
    };
    const lists = [_]rekordbox.List{.{ .name = "Friday", .tracks = &.{ 2, 1, 99 } }};
    try l.merge("X", &tracks, &lists);
    try l.merge("X", &tracks, &lists);
    try std.testing.expectEqual(2, l.songs.items.len);
    try expect(l.get(own).?.bpm == 0 and l.get(own).?.rating == 0);
    try expectEqualStrings("Own", l.get(own).?.title());
    try std.testing.expectEqual(1, l.lists.items.len);
    try expectEqualStrings("X: Friday", l.lists.items[0].name);
    l.turn(1);
    const shown = try l.filter("", 0, .added);
    // The order of the list, not that of the collection.
    try expect(shown.len == 2 and l.get(shown[0]).?.bpm == 124 and shown[1] == own);
    try std.testing.expectEqual(1, (try l.filter("new", 0, .added)).len);

    var dir = std.testing.tmpDir(.{});
    defer dir.cleanup();
    const path = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}/library.json", .{dir.sub_path});
    defer alloc.free(path);
    try l.save(std.testing.io, path);
    var again: Library = .{ .alloc = alloc };
    defer again.deinit();
    try again.load(std.testing.io, path);
    try expectEqualStrings("X: Friday", again.lists.items[0].name);
    try expectEqualStrings("C", again.get(shown[0]).?.artist);
    try expect(again.get(shown[0]).?.imported and again.get(shown[0]).?.manual);
}
