const std = @import("std");
const Library = @import("library.zig");
const wav = @import("wav.zig");
const a = std.testing.allocator;
const io = std.testing.io;
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const same = std.testing.expectEqualStrings;

test "DJ library filters, tags, Camelot neighbors and dynamic crates" {
    var l = Library{ .alloc = a };
    defer l.deinit();
    const one = try l.add("/a/Copper.wav");
    const two = try l.add("/b/Amber.wav");
    const three = try l.add("/c/Blue.flac");
    try equal(two, try l.add("/b/Amber.wav"));
    const x = l.get(one).?;
    const y = l.get(two).?;
    const z = l.get(three).?;
    x.key = "G#m";
    x.camelot = "1A";
    x.bpm = 123.5;
    x.rating = 3;
    y.key = "C#m";
    y.camelot = "12A";
    y.bpm = 125;
    y.rating = 5;
    z.crates = 4;
    try l.setTags(two, "Late house");
    try l.setRule(2, "rating:4 bpm:120-130");
    const list = try l.filter("amber TAG:house near:1a", 0, .added);
    try std.testing.expectEqualSlices(u64, &.{two}, list);
    try equal(list.ptr, (try l.filter("amber TAG:house near:1a", 0, .added)).ptr);
    try std.testing.expectEqualSlices(u64, &.{one}, try l.filter("near:1b", 0, .added));
    try std.testing.expectEqualSlices(u64, &.{two}, try l.filter("key:C#m", 0, .added));
    try std.testing.expectEqualSlices(u64, &.{ two, three, one }, try l.filter("", 0, .title));
    try std.testing.expectEqualSlices(u64, &.{ two, one, three }, try l.filter("", 0, .rating));
    try std.testing.expectEqualSlices(u64, &.{ one, two, three }, try l.filter("", 0, .key));
    try std.testing.expectEqualSlices(u64, &.{ one, two, three }, try l.filter("", 0, .bpm));
    try std.testing.expectEqualSlices(u64, &.{ two, three }, try l.filter("", 4, .added));
    x.rating = 4;
    l.changed();
    try std.testing.expectEqualSlices(u64, &.{ one, two, three }, try l.filter("", 4, .added));
    try l.setRule(2, "");
    try std.testing.expectEqualSlices(u64, &.{three}, try l.filter("", 4, .added));
    try equal(0, (try l.filter("bpm:foo", 0, .added)).len);
    try equal(0, (try l.filter("near:0a", 0, .added)).len);
}

test "DJ library stable IDs, relink, persistence and transactional validation" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const file = try std.fmt.allocPrint(a, ".zig-cache/tmp/{s}/sets/library.json", .{tmp.sub_path});
    defer a.free(file);
    var l = Library{ .alloc = a };
    defer l.deinit();
    const x = try l.add("/a/old.wav");
    const y = try l.add("/b/one.mp3");
    const z = try l.add("/b/two.aiff");
    try std.testing.expectError(error.DuplicateRecord, l.relink(x, "/b/one.mp3"));
    try std.testing.expectError(error.InvalidPath, l.relink(x, "bad\x00.wav"));
    const s = l.get(x).?;
    s.seconds = 181.8;
    s.cues[7] = 160;
    s.manual = true;
    s.bpm = 124.5;
    s.anchor = 1.23;
    s.rating = 4;
    s.crates = 8;
    s.key = "Am";
    s.camelot = "8A";
    try l.setRule(2, "rating:4");
    try l.setTags(x, "bright");
    try l.relink(x, "/moved/one.wav");
    l.remove(y);
    try same("two", l.get(z).?.title());
    l.remove(z);
    try expect(l.dirty);
    try l.save(io, file);
    try expect(!l.dirty);
    l.remove(x);
    try l.load(io, file);
    const song = l.get(x).?;
    try same("/moved/one.wav", song.path);
    try same("bright", song.tags);
    try same("Am", song.key);
    try same("8A", song.camelot);
    try equal(160.0, song.cues[7].?);
    try equal(124.5, song.bpm);
    try equal(1.23, song.anchor);
    try expect(song.manual and song.rating == 4 and song.crates == 8);
    try std.testing.expectEqualSlices(u64, &.{x}, try l.filter("", 4, .added));
    try expect(try l.add("/new.wav") > z);
    for ([_][]const u8{
        \\{"next":2,"songs":[{"id":1,"path":"a","rating":6}]}
        ,
        \\{"next":2,"songs":[{"id":2,"path":"a"}]}
        ,
        \\{"next":2,"songs":[{"id":1,"path":"a","bpm":500}]}
        ,
        \\{"next":2,"songs":[{"id":1,"path":"a","seconds":2,"anchor":3}]}
        ,
        \\{"next":2,"songs":[{"id":1,"path":"a","key":"C","camelot":"8A"}]}
        ,
        \\{"next":2,"songs":[{"id":1,"path":"a","cues":[5,null,null,null,null,null,null,null]}]}
        ,
    }) |invalid| {
        try std.Io.Dir.cwd().writeFile(io, .{ .sub_path = file, .data = invalid });
        try std.testing.expectError(error.InvalidLibrary, l.load(io, file));
        try same("one", l.get(x).?.title());
    }
}

fn clicks(path: []const u8) !void {
    const rate = 8000;
    const data = try a.alloc(i16, rate * 8 * 2);
    defer a.free(data);
    @memset(data, 0);
    for (0..16) |beat| {
        const i = rate / 10 + beat * (rate / 2);
        for (i..i + 40) |p| {
            data[2 * p] = 12000;
            data[2 * p + 1] = -12000;
        }
    }
    try wav.write(io, path, .{ .rate = rate, .channels = 2, .data = data });
}

fn next(l: *Library) !?Library.Result {
    while (l.busy()) {
        if (l.poll()) |result| return result;
        try io.sleep(.fromMilliseconds(1), .awake);
    }
    return null;
}

test "DJ library background import, deck load priority, grid corrections and stale loads" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const dir = try std.fmt.allocPrint(a, ".zig-cache/tmp/{s}", .{tmp.sub_path});
    defer a.free(dir);
    const file = try std.fs.path.join(a, &.{ dir, "Test.wav" });
    defer a.free(file);
    try clicks(file);
    try std.testing.expectError(error.PathAlreadyExists, clicks(file));
    try tmp.dir.writeFile(io, .{ .sub_path = "notes.txt", .data = "Set notes" });
    var l = Library{ .alloc = a };
    defer l.deinit();
    try l.folderIn(io, dir, 2);
    try l.folder(io, ".zig-cache/no-such-folder");
    var first = (try next(&l)).?;
    var other = (try next(&l)).?;
    if (first.trouble != null) std.mem.swap(Library.Result, &first, &other);
    if (first.trouble) |err| return err;
    try expect(other.trouble != null and other.id == 0);
    defer first.sound.?.release();
    try equal(6, first.deck);
    try equal(1, l.songs.items.len);
    const id = first.id;
    const s = l.get(id).?;
    try same(file, s.path);
    try equal(2, s.crates);
    try equal(8.0, s.seconds);
    try std.testing.expectApproxEqAbs(120.0, s.bpm, 0.1);
    try std.testing.expectApproxEqAbs(0.1, s.anchor, 0.01);
    try expect(s.signature != 0);
    try l.start(id, Library.analyze);
    s.bpm = 118;
    s.anchor = 0.55;
    s.manual = true;
    s.cues[1] = 4.25;
    l.changed();
    const missing = try l.add("/missing/audio.wav");
    try l.start(missing, Library.analyze);
    try l.start(missing, 5);
    try l.start(id, 5);
    try std.testing.expectError(error.NoDeck, l.start(id, 7));
    try std.testing.expectError(error.NoRecord, l.start(999, 0));
    const second = (try next(&l)).?;
    if (second.trouble) |err| return err;
    defer second.sound.?.release();
    try equal(id, second.id);
    try equal(118.0, l.get(id).?.bpm);
    try equal(0.55, l.get(id).?.anchor);
    try equal(4.25, l.get(id).?.cues[1].?);
    const third = (try next(&l)).?;
    if (third.trouble) |err| return err;
    defer third.sound.?.release();
    try equal(5, third.deck);
    try equal(id, third.id);
    const fourth = (try next(&l)).?;
    try equal(missing, fourth.id);
    try expect(fourth.trouble != null and fourth.sound == null);
    try l.start(id, 3);
    try l.start(id, 4);
    l.cancel(3);
    l.cancel(4);
    try expect(try next(&l) == null);
    try l.start(id, 0);
    try l.relink(id, "/missing/relinked.wav");
    try expect(try next(&l) == null);
    try l.relink(id, file);
    try l.start(id, 1);
    l.remove(id);
    try expect(try next(&l) == null);
}

test "DJ library automatic checkpoints keep edits after the snapshot and surface disk errors" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const file = try std.fmt.allocPrint(a, ".zig-cache/tmp/{s}/library.json", .{tmp.sub_path});
    defer a.free(file);
    var l = Library{ .alloc = a };
    defer l.deinit();
    var read = Library{ .alloc = a };
    defer read.deinit();
    const id = try l.add("/a.wav");
    try l.setTags(id, "red");
    try l.autosave(io, file);
    try l.relink(id, "/b.wav");
    try l.setTags(id, "blue");
    const result = (try next(&l)).?;
    try equal(Library.written, result.deck);
    try expect(result.trouble == null and l.dirty);
    try read.load(io, file);
    try same("/a.wav", read.get(id).?.path);
    try same("red", read.get(id).?.tags);
    try l.autosave(io, file);
    try expect((try next(&l)).?.trouble == null and !l.dirty);
    try read.load(io, file);
    try same("/b.wav", read.get(id).?.path);
    try same("blue", read.get(id).?.tags);
    const bad = try std.fs.path.join(a, &.{ file, "sub.json" });
    defer a.free(bad);
    l.remove(id);
    try l.autosave(io, bad);
    try expect((try next(&l)).?.trouble != null and l.dirty);
    try l.autosave(io, file);
    const two = try l.add("/c.wav");
    try l.save(io, file);
    try read.load(io, file);
    try same("/c.wav", read.get(two).?.path);
    try expect(read.get(id) == null);
}
