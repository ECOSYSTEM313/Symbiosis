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
    try l.folderIn(dir, 2);
    try l.folder(".zig-cache/no-such-folder");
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

fn prepared(l: *Library) !usize {
    var total: usize = 0;
    while (try next(l)) |r| {
        if (r.trouble) |err| return err;
        defer r.sound.?.release();
        try equal(Library.analyze, r.deck);
        total += 1;
    }
    return total;
}

test "DJ source folders discover nested tracks once and keep crate drops separate" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var arena = std.heap.ArenaAllocator.init(a);
    defer arena.deinit();
    const paths = arena.allocator();
    const root = try tmp.dir.realPathFileAlloc(io, ".", paths);
    const set = try std.fs.path.join(paths, &.{ root, "Dance/Set A" });
    const song = try std.fs.path.join(paths, &.{ set, "Record.WAV" });
    try tmp.dir.createDirPath(io, "Dance/Set A");
    try clicks(song);
    try tmp.dir.symLink(io, "../..", "Dance/Set A/loop", .{ .is_directory = true });
    for ([_][]const u8{ ".hidden", "Synth.app", "Photos.photoslibrary" }) |name| {
        try tmp.dir.createDirPath(io, name);
        try tmp.dir.writeFile(io, .{ .sub_path = try std.fs.path.join(paths, &.{ name, "Ignore.wav" }), .data = "" });
    }
    for ([_][]const u8{ ".ignored.wav", "notes.txt", "sample.brr" }) |name| {
        try tmp.dir.writeFile(io, .{ .sub_path = name, .data = "" });
    }
    var l = Library{ .alloc = a };
    defer l.deinit();
    try l.sources(&.{ root, set, root });
    try equal(1, try prepared(&l));
    try equal(1, l.songs.items.len);
    const id = l.paths.get(song).?;
    const original = l.get(id).?;
    original.cues[2] = 2;
    original.rating = 4;
    original.crates = 1;
    try l.setTags(id, "warmup");
    const version = l.revision;
    try l.sources(&.{set});
    try equal(0, try prepared(&l));
    try equal(version, l.revision);

    // A changed preference supersedes both the current and pending walks,
    // even if the worker finished before the UI got around to polling it.
    const fresh = try std.fs.path.join(paths, &.{ set, "New.wav" });
    try clicks(fresh);
    try l.sources(&.{ root, set });
    try l.folderIn(root, 8);
    try l.sources(&.{});
    try equal(0, try prepared(&l));
    try equal(1, l.songs.items.len);
    try l.folderIn(set, 2);
    try l.sources(&.{root});
    try equal(1, try prepared(&l));
    try equal(2, l.songs.items.len);
    try equal(id, l.paths.get(song).?);
    try equal(3, l.get(id).?.crates);
    try equal(4, l.get(id).?.rating);
    try equal(2, l.get(id).?.cues[2].?);
    try same("warmup", l.get(id).?.tags);
    try equal(2, l.get(l.paths.get(fresh).?).?.crates);
}

test "DJ source folders respect manual removal across restarts until deliberately imported" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var arena = std.heap.ArenaAllocator.init(a);
    defer arena.deinit();
    const paths = arena.allocator();
    const root = try tmp.dir.realPathFileAlloc(io, ".", paths);
    const track = try std.fs.path.join(paths, &.{ root, "Forgotten.wav" });
    const file = try std.fs.path.join(paths, &.{ root, "library.json" });
    try clicks(track);
    var l = Library{ .alloc = a };
    defer l.deinit();
    const id = try l.add(track);
    try l.save(io, file);
    const old = try tmp.dir.readFileAlloc(io, "library.json", paths, .limited(10000));
    try expect(std.mem.find(u8, old, "excluded") == null);
    try l.load(io, file);
    try l.forget(id);
    try l.autosave(io, file);
    _ = try l.add(track);
    try expect(!l.excluded.contains(track));
    try expect((try next(&l)).?.trouble == null);
    try l.load(io, file);
    try l.sources(&.{root});
    try equal(0, try prepared(&l));
    try equal(0, l.songs.items.len);
    try expect(l.excluded.contains(track));
    try l.folderIn(root, 4);
    try equal(1, try prepared(&l));
    try expect(!l.excluded.contains(track));
    try equal(4, l.songs.items[0].crates);
    try tmp.dir.writeFile(io, .{ .sub_path = "library.json", .data =
        \\{"next":3,"songs":[],"excluded":["a","a"]}
    });
    try std.testing.expectError(error.InvalidLibrary, l.load(io, file));
    try equal(1, l.songs.items.len);
}

test "DJ RELINK keeps preparation when a saved folder has discovered the moved recording" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var arena = std.heap.ArenaAllocator.init(a);
    defer arena.deinit();
    const paths = arena.allocator();
    const root = try tmp.dir.realPathFileAlloc(io, ".", paths);
    const old = try std.fs.path.join(paths, &.{ root, "before.wav" });
    const new = try std.fs.path.join(paths, &.{ root, "after.wav" });
    try clicks(old);
    var l = Library{ .alloc = a };
    defer l.deinit();
    try l.sources(&.{root});
    try equal(1, try prepared(&l));
    const id = l.paths.get(old).?;
    const original = l.get(id).?;
    original.cues[2] = 2;
    original.rating = 4;
    original.crates = 5;
    original.manual = true;
    original.bpm = 119;
    original.anchor = 0.5;
    try l.setTags(id, "warmup");
    try tmp.dir.rename("before.wav", tmp.dir, "after.wav", io);
    try l.sources(&.{root});
    try equal(1, try prepared(&l));
    const another = l.paths.get(new).?;
    try expect(another != id);
    try expect(l.get(another).?.cues[2] == null);
    try equal(l.get(id).?.signature, l.get(another).?.signature);
    // The old path has an outstanding failed decode. A second request for
    // this ID must reach the new path even if that first job is still live.
    try l.start(id, Library.analyze);
    // Relink using a borrowed path. The folder entry is freed when merged.
    try l.relink(id, l.get(another).?.path);
    try l.start(id, Library.analyze);
    try equal(id, l.paths.get(new).?);
    try expect(!l.paths.contains(old) and l.get(another) == null);
    try equal(1, try prepared(&l));
    try l.sources(&.{root});
    try equal(0, try prepared(&l));
    const file = try std.fs.path.join(paths, &.{ root, "library.json" });
    try l.save(io, file);
    try l.load(io, file);
    try equal(1, l.songs.items.len);
    const saved = l.get(id).?;
    try same(new, saved.path);
    try same("warmup", saved.tags);
    try equal(2, saved.cues[2].?);
    try expect(saved.rating == 4 and saved.crates == 5);
    try expect(saved.manual and saved.bpm == 119 and saved.anchor == 0.5);
}

test "DJ RELINK protects independent preparation and unrelated recordings" {
    var l = Library{ .alloc = a };
    defer l.deinit();
    const other = try l.add("/a/replacement.wav");
    const original = try l.add("/a/original.wav");
    l.get(original).?.signature = 1;
    try l.setTags(original, "keep me");
    const target = l.get(other).?;
    target.signature = 2;
    try std.testing.expectError(error.DuplicateRecord, l.relink(original, target.path));
    target.signature = 1;
    target.rating = 4;
    try std.testing.expectError(error.PreparedRecord, l.relink(original, target.path));
    target.rating = 0;
    target.crates = 8;
    try std.testing.expectError(error.PreparedRecord, l.relink(original, target.path));
    target.crates = 0;
    target.manual = true;
    try std.testing.expectError(error.PreparedRecord, l.relink(original, target.path));
    target.manual = false;
    target.cues[5] = 0;
    try std.testing.expectError(error.PreparedRecord, l.relink(original, target.path));
    target.cues[5] = null;
    try l.setTags(other, "also keep me");
    const rev = l.revision;
    try std.testing.expectError(error.PreparedRecord, l.relink(original, target.path));
    try equal(rev, l.revision);
    try same("also keep me", l.get(other).?.tags);
    try same("keep me", l.get(original).?.tags);
    // Removing the earlier row shifts the original down in the array.
    try l.setTags(other, "");
    try l.relink(original, target.path);
    try equal(original, l.paths.get("/a/replacement.wav").?);
    try same("keep me", l.get(original).?.tags);
}

test "DJ RESCAN retries failed analysis once after a file is repaired" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var arena = std.heap.ArenaAllocator.init(a);
    defer arena.deinit();
    const paths = arena.allocator();
    const root = try tmp.dir.realPathFileAlloc(io, ".", paths);
    try tmp.dir.createDirPath(io, "Set");
    const set = try std.fs.path.join(paths, &.{ root, "Set" });
    const path = try std.fs.path.join(paths, &.{ root, "Set/song.wav" });
    try tmp.dir.writeFile(io, .{ .sub_path = "Set/song.wav", .data = "" });
    var l = Library{ .alloc = a };
    defer l.deinit();
    try l.sources(&.{ root, set });
    const r = (try next(&l)).?;
    try expect(r.trouble != null);
    const id = l.paths.get(path).?;
    try equal(0, l.get(id).?.signature);
    try expect(try next(&l) == null);
    // The same unknown song can appear in the startup list and two roots.
    try l.sources(&.{ set, root });
    try l.resumeAnalysis();
    try expect((try next(&l)).?.trouble != null);
    try expect(try next(&l) == null);
    try tmp.dir.deleteFile(io, "Set/song.wav");
    try clicks(path);
    try l.sources(&.{ root, set });
    try equal(1, try prepared(&l));
    try expect(l.get(id).?.signature != 0);
    try l.sources(&.{ root, set });
    try equal(0, try prepared(&l));
}

test "DJ background preparation follows a queued relink, coalesces requests and yields to deck loads" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var arena = std.heap.ArenaAllocator.init(a);
    defer arena.deinit();
    const root = try tmp.dir.realPathFileAlloc(io, ".", arena.allocator());
    const path = try std.fs.path.join(arena.allocator(), &.{ root, "new.wav" });
    try clicks(path);
    var l = Library{ .alloc = a };
    defer l.deinit();
    const id = try l.add("/missing/old.wav");
    const deck = try l.add(try std.fs.path.join(arena.allocator(), &.{ root, "deck.wav" }));
    try clicks(l.get(deck).?.path);
    try l.resumeAnalysis();
    // Ask for the deck before the first analysis starts. A job already
    // decoding always runs to completion, regardless of priority.
    try l.start(deck, 0);
    try l.relink(id, path);
    try l.start(id, Library.analyze);
    try l.start(id, Library.analyze);
    try l.sources(&.{root});
    const first = (try next(&l)).?;
    if (first.trouble) |err| return err;
    defer first.sound.?.release();
    try equal(0, first.deck);
    try equal(deck, first.id);
    // Deck 0 has already been analyzed. Only the relink needs a decode.
    try equal(1, try prepared(&l));
    try expect(l.get(id).?.signature != 0 and l.get(deck).?.signature != 0);
}

test "DJ library lets go of a folder that is still being walked, without waiting for it" {
    const Jobs = @import("library_jobs.zig");
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try tmp.dir.realPathFileAlloc(io, ".", a);
    defer a.free(root);
    const dead = try std.fs.path.join(a, &.{ root, "Dead" });
    defer a.free(dead);
    try tmp.dir.createDirPath(io, "Dead");
    try tmp.dir.writeFile(io, .{ .sub_path = "Dead/one.wav", .data = "" });
    const before = Jobs.walking();
    Jobs.stuck.store(true, .release);
    defer Jobs.stuck.store(false, .release);
    {
        var l = Library{ .alloc = a };
        defer l.deinit();
        try l.sources(&.{dead});
        try l.sources(&.{});
        try expect(!l.busy());
        try equal(0, l.songs.items.len);
        try l.sources(&.{dead});
    }
    // Both still wait for the drive, and the library is gone.
    try equal(before + 2, Jobs.walking());
    Jobs.stuck.store(false, .release);
    for (0..5000) |_| {
        if (Jobs.walking() == before) break;
        try io.sleep(.fromMilliseconds(1), .awake);
    } else return error.StillWalking;
}

test "DJ library goes on with other folders while one drive does not answer" {
    const Jobs = @import("library_jobs.zig");
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var arena = std.heap.ArenaAllocator.init(a);
    defer arena.deinit();
    const paths = arena.allocator();
    const root = try tmp.dir.realPathFileAlloc(io, ".", paths);
    for ([_][]const u8{ "Dead", "Good" }) |name| {
        try tmp.dir.createDirPath(io, name);
        try tmp.dir.writeFile(io, .{ .sub_path = try std.fmt.allocPrint(paths, "{s}/{s}.wav", .{ name, name }), .data = "" });
    }
    const dead = try std.fs.path.join(paths, &.{ root, "Dead" });
    const good = try std.fs.path.join(paths, &.{ root, "Good" });
    const was = Jobs.patience;
    defer Jobs.patience = was;
    Jobs.patience = 20 * std.time.ns_per_ms;
    Jobs.stuck.store(true, .release);
    defer Jobs.stuck.store(false, .release);
    var l = Library{ .alloc = a };
    defer l.deinit();
    try l.folderIn(dead, 1);
    try l.folderIn(good, 2);
    const there = try std.fs.path.join(paths, &.{ good, "Good.wav" });
    for (0..3000) |_| {
        _ = l.poll();
        if (l.paths.contains(there)) break;
        try io.sleep(.fromMilliseconds(1), .awake);
    } else return error.Blocked;
    try expect(l.busy());
    try equal(2, l.get(l.paths.get(there).?).?.crates);
    // It answers after all, and nothing of it is lost.
    Jobs.stuck.store(false, .release);
    while (l.busy()) {
        _ = l.poll();
        try io.sleep(.fromMilliseconds(1), .awake);
    }
    try equal(1, l.get(l.paths.get(try std.fs.path.join(paths, &.{ dead, "Dead.wav" })).?).?.crates);
}
