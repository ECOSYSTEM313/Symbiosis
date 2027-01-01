//! Browser folders for sounds and notes, drum samples, or projects.
//! A folder is read when somebody opens it, or searches for the first time. A song is one
//! as well, with its tracks in it.
const std = @import("std");
const Sound = @import("../sound.zig");
const Project = @import("../project.zig");
const Luggage = @import("../luggage.zig");
const Files = @This();

/// With `track` it is one of the tracks of a song, by its place there.
pub const File = struct { path: []const u8, name: []const u8, track: ?usize = null, what: []const u8 = "", drum_sample: bool = false };
const Section = enum { sounds, songs, samples };
pub const Folder = struct {
    path: []const u8,
    name: []const u8,
    section: Section = .sounds,
    open: bool = false,
    known: bool = false,
    unavailable: bool = false,
    /// It is a project.
    song: bool = false,
    folders: []*Folder = &.{},
    files: []*File = &.{},
};
/// More than this is not looked through for a search.
const most = 60_000;
const deepest = 12;

arena: ?std.heap.ArenaAllocator = null,
places: std.ArrayList(*Folder) = .empty,
section: Section = .sounds,
/// Everything was looked through, or will be as soon as nothing is left to do.
whole: bool = false,
/// Where the search still has to look, the next one last, and how much it may read.
todo: std.ArrayList(Stop) = .empty,
left: usize = 0,
const Stop = struct { folder: *Folder, depth: usize };
extern fn clock_gettime_nsec_np(clock: c_int) u64;

pub fn deinit(f: *Files) void {
    if (f.arena) |*a| a.deinit();
    f.* = .{ .section = f.section };
}
/// Files with notes or timed words. Many that end in .xml are neither.
fn hasNotes(name: []const u8) bool {
    for ([_][]const u8{ ".mid", ".midi", ".musicxml", ".lrc" }) |x| if (std.ascii.endsWithIgnoreCase(name, x)) return true;
    return false;
}
fn memory(f: *Files, alloc: std.mem.Allocator) std.mem.Allocator {
    if (f.arena == null) f.arena = .init(alloc);
    return f.arena.?.allocator();
}
/// One more place to look at. Does nothing if it is there already.
pub fn add(f: *Files, alloc: std.mem.Allocator, path: []const u8) !void {
    for (f.places.items) |p| if (std.mem.eql(u8, p.path, path)) return;
    const a = f.memory(alloc);
    const folder = try a.create(Folder);
    const own = try a.dupe(u8, path);
    folder.* = .{ .path = own, .name = try legible(a, std.fs.path.basename(own)), .section = f.section };
    try f.places.append(a, folder);
    f.whole = false;
}
pub fn remove(f: *Files, folder: *const Folder) void {
    for (f.places.items, 0..) |p, i| if (p == folder) {
        _ = f.places.orderedRemove(i);
        return;
    };
}
/// macOS writes an umlaut as a letter and a mark that follows. Our lettering
/// has none of these marks.
fn legible(a: std.mem.Allocator, name: []const u8) ![]const u8 {
    if (!std.unicode.utf8ValidateSlice(name)) return a.dupe(u8, name);
    var out: std.ArrayList(u8) = .empty;
    var it = std.unicode.Utf8View.initUnchecked(name).iterator();
    while (it.nextCodepointSlice()) |c| {
        const code = std.unicode.utf8Decode(c) catch unreachable;
        if (code < 0x300 or code > 0x36f) try out.appendSlice(a, c);
    }
    return out.items;
}
/// An unplugged disk remains in the list and can be opened again later.
pub fn read(f: *Files, alloc: std.mem.Allocator, io: std.Io, folder: *Folder) !void {
    if (folder.known and !folder.unavailable) return;
    const a = f.memory(alloc);
    folder.known = true;
    if (folder.song) return f.open(alloc, a, io, folder);
    var dir = std.Io.Dir.cwd().openDir(io, folder.path, .{ .iterate = true }) catch {
        folder.unavailable = true;
        return;
    };
    defer dir.close(io);
    // What is below a disk that is back has not been looked through.
    if (folder.unavailable) f.whole = false;
    folder.unavailable = false;
    var folders: std.ArrayList(*Folder) = .empty;
    var files: std.ArrayList(*File) = .empty;
    var it = dir.iterate();
    while (it.next(io) catch null) |e| {
        if (e.name.len == 0 or e.name[0] == '.') continue;
        if (e.kind == .directory) {
            // A program or a library looks like one file in the Finder.
            const ext = std.fs.path.extension(e.name);
            if (std.ascii.eqlIgnoreCase(ext, ".app") or std.ascii.endsWithIgnoreCase(ext, "library")) continue;
            const x = try a.create(Folder);
            x.* = .{ .path = try std.fs.path.join(a, &.{ folder.path, e.name }), .name = try legible(a, e.name), .section = f.section };
            try folders.append(a, x);
        } else if (f.section == .songs) {
            if (!std.ascii.endsWithIgnoreCase(e.name, "." ++ Project.extension)) continue;
            const x = try a.create(Folder);
            x.* = .{ .path = try std.fs.path.join(a, &.{ folder.path, e.name }), .name = try legible(a, std.fs.path.stem(e.name)), .section = f.section, .song = true };
            try folders.append(a, x);
        } else if (Sound.isSound(e.name) or (f.section == .sounds and (hasNotes(e.name) or @import("../instruments.zig").isInstrument(e.name)))) {
            const x = try a.create(File);
            x.* = .{ .path = try std.fs.path.join(a, &.{ folder.path, e.name }), .name = try legible(a, e.name), .drum_sample = f.section == .samples };
            try files.append(a, x);
        }
    }
    const by = struct {
        fn name(_: void, x: anytype, y: @TypeOf(x)) bool {
            return std.ascii.lessThanIgnoreCase(x.name, y.name);
        }
        fn two(c: void, x: *Folder, y: *Folder) bool {
            return name(c, x, y);
        }
        fn both(c: void, x: *File, y: *File) bool {
            return name(c, x, y);
        }
    };
    std.mem.sort(*Folder, folders.items, {}, by.two);
    std.mem.sort(*File, files.items, {}, by.both);
    folder.folders = folders.items;
    folder.files = files.items;
}
/// The tracks of a song. One that cannot be read has none.
fn open(_: *Files, alloc: std.mem.Allocator, a: std.mem.Allocator, io: std.Io, folder: *Folder) !void {
    folder.files = &.{};
    const text = Project.readText(io, alloc, folder.path) catch |e| return if (e == error.OutOfMemory) error.OutOfMemory;
    defer alloc.free(text);
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const all = Luggage.list(arena.allocator(), text) catch |e| return if (e == error.OutOfMemory) error.OutOfMemory;
    const files = try a.alloc(*File, all.len);
    for (files, all) |*y, *t| {
        const x = try a.create(File);
        const n = t.clips + t.blocks;
        x.* = .{ .path = folder.path, .name = try legible(a, t.name), .track = t.index, .what = if (t.sort == .group) "group" else try std.fmt.allocPrint(a, "{d} clip{s}", .{ n, if (n == 1) "" else "s" }) };
        y.* = x;
    }
    folder.files = files;
}
/// Reads everything below the places, so that a search finds it. Songs only go by their
/// own names, for all of them together can be large.
pub fn index(f: *Files, alloc: std.mem.Allocator, io: std.Io) !void {
    try f.search(alloc);
    try f.go(alloc, io, std.math.maxInt(u64));
}
/// The same, bit by bit: `go` does it, and is called until `todo` is empty.
pub fn search(f: *Files, alloc: std.mem.Allocator) !void {
    if (f.whole) return;
    f.todo.clearRetainingCapacity();
    f.left = most;
    try f.push(f.memory(alloc), f.places.items, 0);
    f.whole = true;
}
fn push(f: *Files, a: std.mem.Allocator, folders: []const *Folder, depth: usize) !void {
    try f.todo.ensureUnusedCapacity(a, folders.len);
    var i = folders.len;
    while (i > 0) {
        i -= 1;
        f.todo.appendAssumeCapacity(.{ .folder = folders[i], .depth = depth });
    }
}
/// For so many nanoseconds, but at least one folder. There can be thousands of them, and
/// the interface waits meanwhile.
pub fn go(f: *Files, alloc: std.mem.Allocator, io: std.Io, long: u64) !void {
    errdefer {
        f.todo.clearRetainingCapacity();
        f.whole = false;
    }
    const until = clock_gettime_nsec_np(8) +| long;
    while (f.todo.pop()) |x| {
        if (x.depth > deepest or f.left == 0 or x.folder.song) continue;
        try f.read(alloc, io, x.folder);
        f.left -|= x.folder.files.len + 1;
        try f.push(f.memory(alloc), x.folder.folders, x.depth + 1);
        if (clock_gettime_nsec_np(8) >= until) return;
    }
}

test "folders are read once, sorted, without what is no sound" {
    const alloc = std.testing.allocator;
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io, "Kits/Old");
    try tmp.dir.createDirPath(io, "Some.app");
    for ([_][]const u8{ "b.wav", "A.aif", "notes.txt", ".hidden.wav", "Kits/Ka\xcc\x88se.WAV", "Kits/Old/x.brr", "Some.app/y.wav" }) |name| try tmp.dir.writeFile(io, .{ .sub_path = name, .data = "" });
    const path = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}", .{tmp.sub_path});
    defer alloc.free(path);
    var f = Files{};
    defer f.deinit();
    try f.add(alloc, path);
    try f.add(alloc, path);
    try f.add(alloc, "/not/there");
    try std.testing.expectEqual(2, f.places.items.len);
    const top = f.places.items[0];
    try f.read(alloc, io, top);
    try std.testing.expectEqual(2, top.files.len);
    try std.testing.expectEqualStrings("A.aif", top.files[0].name);
    try std.testing.expectEqualStrings("b.wav", top.files[1].name);
    try std.testing.expectEqual(1, top.folders.len);
    const kits = top.folders[0];
    try std.testing.expect(!kits.known);
    try f.index(alloc, io);
    try std.testing.expectEqualStrings("Kase.WAV", kits.files[0].name);
    try std.testing.expect(std.mem.endsWith(u8, kits.files[0].path, "Ka\xcc\x88se.WAV"));
    try std.testing.expectEqualStrings("x.brr", kits.folders[0].files[0].name);
    try std.testing.expectEqual(0, f.places.items[1].files.len);
    f.remove(f.places.items[1]);
    try std.testing.expectEqual(1, f.places.items.len);
}

test "drum sample folders retry disconnected drives and exclude non-audio files" {
    const io = std.testing.io;
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const path = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}/Kits", .{tmp.sub_path});
    defer alloc.free(path);
    var f = Files{ .section = .samples };
    defer f.deinit();
    try f.add(alloc, path);
    const kits = f.places.items[0];
    try f.read(alloc, io, kits);
    try std.testing.expect(kits.unavailable);
    try tmp.dir.createDirPath(io, "Kits");
    for ([_][]const u8{ "Kits/groove.mid", "Kits/words.lrc", "Kits/.hidden.wav", "Kits/kick.aiff" }) |name| {
        try tmp.dir.writeFile(io, .{ .sub_path = name, .data = "" });
    }
    try f.read(alloc, io, kits);
    try std.testing.expect(!kits.unavailable);
    try std.testing.expectEqual(1, kits.files.len);
    try std.testing.expect(kits.files[0].drum_sample);
    try std.testing.expectEqualStrings("kick.aiff", kits.files[0].name);
}

test "drum samples include ordinary library folders and skip Finder packages" {
    const io = std.testing.io;
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try tmp.dir.realPathFileAlloc(io, ".", alloc);
    defer alloc.free(root);
    for ([_][]const u8{ "sample library", "Photos.photoslibrary", "Music.MUSICLIBRARY", "Sampler.APP" }) |name|
        try tmp.dir.createDir(io, name, .default_dir);
    try tmp.dir.writeFile(io, .{ .sub_path = "sample library/kick.wav", .data = "" });
    var f = Files{ .section = .samples };
    defer f.deinit();
    try f.add(alloc, root);
    try f.index(alloc, io);
    try std.testing.expectEqual(1, f.places.items[0].folders.len);
    const samples = f.places.items[0].folders[0].files;
    try std.testing.expectEqual(1, samples.len);
    try std.testing.expectEqualStrings("kick.wav", samples[0].name);
    try std.testing.expect(samples[0].drum_sample);
}

test "a search that looks bit by bit finds the same as one that waits for everything" {
    const io = std.testing.io;
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try tmp.dir.realPathFileAlloc(io, ".", alloc);
    defer alloc.free(root);
    for ([_][]const u8{ "a/b/c", "a/d", "e" }) |path| {
        try tmp.dir.createDirPath(io, path);
        const file = try std.fs.path.join(alloc, &.{ path, "kick.wav" });
        defer alloc.free(file);
        try tmp.dir.writeFile(io, .{ .sub_path = file, .data = "" });
    }
    var f = Files{ .section = .samples };
    defer f.deinit();
    try f.add(alloc, root);
    try f.search(alloc);
    // The root, a, b, c, d and e: one folder each time, whatever the clock says.
    var n: usize = 0;
    while (f.todo.items.len > 0) : (n += 1) try f.go(alloc, io, 0);
    try std.testing.expectEqual(6, n);
    const top = f.places.items[0];
    try std.testing.expectEqualStrings("kick.wav", top.folders[0].folders[0].folders[0].files[0].name);
    try std.testing.expectEqualStrings("kick.wav", top.folders[0].folders[1].files[0].name);
    try std.testing.expectEqualStrings("kick.wav", top.folders[1].files[0].name);
    // Nothing is read a second time, but one more place is looked through.
    try f.search(alloc);
    try std.testing.expectEqual(0, f.todo.items.len);
    try f.add(alloc, "/not/there");
    try f.search(alloc);
    try std.testing.expectEqual(2, f.todo.items.len);
}
