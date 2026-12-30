//! A whole song in one file: the project, every sound that it plays and its earlier
//! versions. The file is a plain ZIP without compression, so other tools and a
//! server can read it. While the song is open it lies unpacked in a working folder
//! of the app, and every Save writes the file anew. Main thread only.
const std = @import("std");
const Project = @import("project.zig");
const zip = std.zip;
const Io = std.Io;
const Dir = Io.Dir;
const Crc = std.hash.Crc32;
const Allocator = std.mem.Allocator;

pub const extension = "symbiosispack";
/// Says in the file what it is, for those who look into it.
pub const manifest_name = "Manifest.json";
pub const Manifest = struct { symbiosis_pack: u32 = 1, project: []const u8 = "" };
/// Lies in the working folder and never in the file.
const note_name = "Pack.json";
const Note = struct {
    /// The file that the folder belongs to.
    home: []const u8 = "",
    size: u64 = 0,
    seconds: i64 = 0,
    /// The folder has something that the file does not have yet.
    changed: bool = false,
};
pub const Summary = struct { files: usize = 0, bytes: u64 = 0 };
const narrow = std.math.maxInt(u32);
const part = 1 << 20;
const deepest = 8;

const Item = struct { name: []const u8, at: u64, size: u64, crc: u32 };

/// Everything in `folder` goes into the file `to`, which is whole or not there.
pub fn pack(io: Io, alloc: Allocator, folder: []const u8, to: []const u8) !Summary {
    return packWith(io, alloc, folder, to, false);
}
fn packWith(io: Io, alloc: Allocator, folder: []const u8, to: []const u8, wide: bool) !Summary {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    var names: std.ArrayList([]const u8) = .empty;
    try list(io, a, folder, "", &names, 0);
    std.mem.sort([]const u8, names.items, {}, struct {
        fn f(_: void, x: []const u8, y: []const u8) bool {
            return std.mem.lessThan(u8, x, y);
        }
    }.f);
    const project = top(names.items) orelse return error.NotAProject;
    const cwd = Dir.cwd();
    const beside = try std.fmt.allocPrint(a, "{s}.saving", .{to});
    errdefer cwd.deleteFile(io, beside) catch {};
    var items: std.ArrayList(Item) = .empty;
    var at: u64 = 0;
    {
        const out = try cwd.createFile(io, beside, .{});
        defer out.close(io);
        const buf = try a.alloc(u8, part);
        const about = try std.json.Stringify.valueAlloc(a, Manifest{ .project = project }, .{});
        try items.append(a, try member(io, out, &at, manifest_name, .{ .bytes = about }, buf, wide));
        for (names.items) |name| {
            const from = try std.fs.path.join(a, &.{ folder, name });
            try items.append(a, try member(io, out, &at, name, .{ .file = from }, buf, wide));
        }
        const start = at;
        for (items.items) |x| {
            const big = wide or x.size >= narrow or x.at >= narrow;
            var room: [128]u8 = undefined;
            var w = Io.Writer.fixed(&room);
            try w.writeStruct(zip.CentralDirectoryFileHeader{
                .signature = zip.central_file_header_sig,
                .version_made_by = 45,
                .version_needed_to_extract = if (big) 45 else 20,
                .flags = @bitCast(utf8),
                .compression_method = .store,
                .last_modification_time = 0,
                .last_modification_date = date,
                .crc32 = x.crc,
                .compressed_size = if (big) narrow else @intCast(x.size),
                .uncompressed_size = if (big) narrow else @intCast(x.size),
                .filename_len = @intCast(x.name.len),
                .extra_len = if (big) 28 else 0,
                .comment_len = 0,
                .disk_number = 0,
                .internal_file_attributes = 0,
                .external_file_attributes = 0,
                .local_file_header_offset = if (big) narrow else @intCast(x.at),
            }, .little);
            try put(io, out, &at, w.buffered());
            try put(io, out, &at, x.name);
            if (big) {
                w = Io.Writer.fixed(&room);
                try w.writeInt(u16, 1, .little);
                try w.writeInt(u16, 24, .little);
                for ([_]u64{ x.size, x.size, x.at }) |n| try w.writeInt(u64, n, .little);
                try put(io, out, &at, w.buffered());
            }
        }
        const size = at - start;
        const many = items.items.len;
        const big = wide or many >= std.math.maxInt(u16) or size >= narrow or start >= narrow;
        var room: [128]u8 = undefined;
        var w = Io.Writer.fixed(&room);
        if (big) {
            try w.writeStruct(zip.EndRecord64{
                .signature = zip.end_record64_sig,
                .end_record_size = @sizeOf(zip.EndRecord64) - 12,
                .version_made_by = 45,
                .version_needed_to_extract = 45,
                .disk_number = 0,
                .central_directory_disk_number = 0,
                .record_count_disk = many,
                .record_count_total = many,
                .central_directory_size = size,
                .central_directory_offset = start,
            }, .little);
            try w.writeStruct(zip.EndLocator64{ .signature = zip.end_locator64_sig, .zip64_disk_count = 0, .record_file_offset = at, .total_disk_count = 1 }, .little);
        }
        try w.writeStruct(zip.EndRecord{
            .signature = zip.end_record_sig,
            .disk_number = 0,
            .central_directory_disk_number = 0,
            .record_count_disk = if (big) std.math.maxInt(u16) else @intCast(many),
            .record_count_total = if (big) std.math.maxInt(u16) else @intCast(many),
            .central_directory_size = if (big) narrow else @intCast(size),
            .central_directory_offset = if (big) narrow else @intCast(start),
            .comment_len = 0,
        }, .little);
        try put(io, out, &at, w.buffered());
        try out.sync(io);
    }
    try cwd.rename(beside, cwd, to, io);
    var all = Summary{ .files = names.items.len };
    for (items.items[1..]) |x| all.bytes += x.size;
    return all;
}
const utf8: u16 = 1 << 11;
/// 1 January 1980. The same folder gives the same file.
const date = 33;

fn put(io: Io, out: Io.File, at: *u64, bytes: []const u8) !void {
    try out.writePositionalAll(io, bytes, at.*);
    at.* += bytes.len;
}
/// One member, from memory or from a file that is read once. Its head is written
/// when its sum is known.
fn member(io: Io, out: Io.File, at: *u64, name: []const u8, from: union(enum) { bytes: []const u8, file: []const u8 }, buf: []u8, wide: bool) !Item {
    if (name.len > 1024 or !std.unicode.utf8ValidateSlice(name)) return error.BadPathName;
    const first = at.*;
    var size: u64 = 0;
    var crc = Crc.init();
    var expected: u64 = 0;
    var source: ?Io.File = null;
    defer if (source) |f| f.close(io);
    switch (from) {
        .bytes => |b| expected = b.len,
        .file => |p| {
            source = try Dir.cwd().openFile(io, p, .{});
            expected = (try source.?.stat(io)).size;
        },
    }
    const big = wide or expected >= narrow;
    const head: u64 = @sizeOf(zip.LocalFileHeader) + name.len + @as(u64, if (big) 20 else 0);
    at.* += head;
    switch (from) {
        .bytes => |b| {
            crc.update(b);
            size = b.len;
            try put(io, out, at, b);
        },
        .file => while (true) {
            const n = try source.?.readPositionalAll(io, buf, size);
            if (n == 0) break;
            crc.update(buf[0..n]);
            size += n;
            try put(io, out, at, buf[0..n]);
        },
    }
    // It grew while it was read, past what its head has room for.
    if (!big and size >= narrow) return error.FileTooBig;
    var room: [64]u8 = undefined;
    var w = Io.Writer.fixed(&room);
    const sum = crc.final();
    try w.writeStruct(zip.LocalFileHeader{
        .signature = zip.local_file_header_sig,
        .version_needed_to_extract = if (big) 45 else 20,
        .flags = @bitCast(utf8),
        .compression_method = .store,
        .last_modification_time = 0,
        .last_modification_date = date,
        .crc32 = sum,
        .compressed_size = if (big) narrow else @intCast(size),
        .uncompressed_size = if (big) narrow else @intCast(size),
        .filename_len = @intCast(name.len),
        .extra_len = if (big) 20 else 0,
    }, .little);
    var spot = first;
    try put(io, out, &spot, w.buffered());
    try put(io, out, &spot, name);
    if (big) {
        w = Io.Writer.fixed(&room);
        try w.writeInt(u16, 1, .little);
        try w.writeInt(u16, 16, .little);
        try w.writeInt(u64, size, .little);
        try w.writeInt(u64, size, .little);
        try put(io, out, &spot, w.buffered());
    }
    return .{ .name = name, .at = first, .size = size, .crc = sum };
}
/// The files of a folder and of the folders in it, with `/` between the names.
/// Not what is hidden, half written or only about the folder itself.
fn list(io: Io, a: Allocator, folder: []const u8, inside: []const u8, names: *std.ArrayList([]const u8), depth: usize) !void {
    if (depth > deepest) return;
    const here = if (inside.len == 0) folder else try std.fs.path.join(a, &.{ folder, inside });
    var dir = try Dir.cwd().openDir(io, here, .{ .iterate = true });
    defer dir.close(io);
    var it = dir.iterate();
    while (try it.next(io)) |e| {
        if (e.name.len == 0 or e.name[0] == '.' or std.mem.endsWith(u8, e.name, ".saving")) continue;
        if (inside.len == 0 and (std.mem.eql(u8, e.name, note_name) or std.mem.eql(u8, e.name, manifest_name))) continue;
        const name = if (inside.len == 0) try a.dupe(u8, e.name) else try std.fmt.allocPrint(a, "{s}/{s}", .{ inside, e.name });
        switch (e.kind) {
            .file => try names.append(a, name),
            .directory => try list(io, a, folder, name, names, depth + 1),
            else => {},
        }
    }
}
/// The project among the names: the only one that lies at the top.
fn top(names: []const []const u8) ?[]const u8 {
    var found: ?[]const u8 = null;
    for (names) |n| {
        if (std.mem.indexOfScalar(u8, n, '/') != null or !std.ascii.endsWithIgnoreCase(n, "." ++ Project.extension)) continue;
        if (found != null) return null;
        found = n;
    }
    return found;
}

/// Into a folder that is new or empty. Names in the file never lead out of it.
pub fn unpack(io: Io, from: []const u8, folder: []const u8) !void {
    const cwd = Dir.cwd();
    try cwd.createDirPath(io, folder);
    var dir = try cwd.openDir(io, folder, .{});
    defer dir.close(io);
    const f = try cwd.openFile(io, from, .{});
    defer f.close(io);
    var buf: [1 << 16]u8 = undefined;
    var r = f.reader(io, &buf);
    try zip.extract(dir, &r, .{});
}

/// The working folder for the file at this place, under `root`.
pub fn folderFor(a: Allocator, root: []const u8, file: []const u8) ![]u8 {
    const stem = std.fs.path.stem(file);
    return std.fmt.allocPrint(a, "{s}/{s} {x:0>8}", .{ root, stem[0..@min(stem.len, 80)], @as(u32, @truncate(std.hash.Wyhash.hash(0, file))) });
}
pub const Opened = struct {
    /// The project in the working folder.
    project: []u8,
    /// Where work went that the file never got, if it was written by somebody else since.
    kept: ?[]u8 = null,
    /// The folder had newer work than the file, and it is what opens.
    newer: bool = false,
};
/// Unpacks the file, or goes on with its folder if that is still what the file has.
/// What comes back belongs to `a`.
pub fn open(io: Io, a: Allocator, root: []const u8, file: []const u8) !Opened {
    const cwd = Dir.cwd();
    const there = try cwd.statFile(io, file, .{});
    const folder = try folderFor(a, root, file);
    var result = Opened{ .project = &.{} };
    const still = if (try noteIn(io, a, folder)) |n| blk: {
        const untouched = n.size == there.size and n.seconds == there.mtime.toSeconds();
        if (untouched) {
            result.newer = n.changed;
            break :blk true;
        }
        if (n.changed) result.kept = try aside(io, a, folder);
        break :blk false;
    } else false;
    if (!still) {
        if (result.kept == null) try cwd.deleteTree(io, folder);
        try unpack(io, file, folder);
        try writeNote(io, a, folder, .{ .home = file, .size = there.size, .seconds = there.mtime.toSeconds() });
    }
    result.project = try projectIn(io, a, folder);
    return result;
}
/// An empty working folder for a file that is about to be written for the first time.
pub fn begin(io: Io, a: Allocator, root: []const u8, file: []const u8) ![]u8 {
    const cwd = Dir.cwd();
    const folder = try folderFor(a, root, file);
    if (try noteIn(io, a, folder)) |n| {
        if (n.changed) _ = try aside(io, a, folder);
    }
    try cwd.deleteTree(io, folder);
    try cwd.createDirPath(io, folder);
    try writeNote(io, a, folder, .{ .home = file, .changed = true });
    return folder;
}
/// Writes the file from the working folder of this project.
pub fn store(io: Io, a: Allocator, project: []const u8) !Summary {
    const folder = std.fs.path.dirname(project) orelse return error.NotAProject;
    var note = (try noteIn(io, a, folder)) orelse return error.NotAProject;
    defer a.free(note.home);
    note.changed = true;
    try writeNote(io, a, folder, note);
    const done = try pack(io, a, folder, note.home);
    const there = try Dir.cwd().statFile(io, note.home, .{});
    try writeNote(io, a, folder, .{ .home = note.home, .size = there.size, .seconds = there.mtime.toSeconds() });
    return done;
}
/// The file that this project is unpacked from, if it is. The caller frees it.
pub fn homeOf(io: Io, a: Allocator, project: []const u8) ?[]u8 {
    const folder = std.fs.path.dirname(project) orelse return null;
    const note = (noteIn(io, a, folder) catch return null) orelse return null;
    if (note.home.len == 0) {
        a.free(note.home);
        return null;
    }
    return @constCast(note.home);
}
/// The caller frees `home`.
fn noteIn(io: Io, a: Allocator, folder: []const u8) !?Note {
    const name = try std.fs.path.join(a, &.{ folder, note_name });
    defer a.free(name);
    const text = Dir.cwd().readFileAlloc(io, name, a, .limited(1 << 16)) catch |e| return if (e == error.OutOfMemory) e else null;
    defer a.free(text);
    const parsed = std.json.parseFromSlice(Note, a, text, .{ .ignore_unknown_fields = true }) catch |e| return if (e == error.OutOfMemory) e else null;
    defer parsed.deinit();
    var note = parsed.value;
    note.home = try a.dupe(u8, note.home);
    return note;
}
fn writeNote(io: Io, a: Allocator, folder: []const u8, note: Note) !void {
    const name = try std.fs.path.join(a, &.{ folder, note_name });
    defer a.free(name);
    const text = try std.json.Stringify.valueAlloc(a, note, .{});
    defer a.free(text);
    try Project.save(io, a, name, text);
}
/// The folder gets another name that nothing has, and keeps what is in it.
fn aside(io: Io, a: Allocator, folder: []const u8) ![]u8 {
    const cwd = Dir.cwd();
    for (1..10_000) |i| {
        const to = try std.fmt.allocPrint(a, "{s} kept {d}", .{ folder, i });
        if (cwd.access(io, to, .{})) |_| {
            a.free(to);
            continue;
        } else |_| {}
        try cwd.rename(folder, cwd, to, io);
        return to;
    }
    return error.NoSpaceLeft;
}
fn projectIn(io: Io, a: Allocator, folder: []const u8) ![]u8 {
    var arena = std.heap.ArenaAllocator.init(a);
    defer arena.deinit();
    var names: std.ArrayList([]const u8) = .empty;
    var dir = try Dir.cwd().openDir(io, folder, .{ .iterate = true });
    defer dir.close(io);
    var it = dir.iterate();
    while (try it.next(io)) |e| if (e.kind == .file) try names.append(arena.allocator(), try arena.allocator().dupe(u8, e.name));
    return std.fs.path.join(a, &.{ folder, top(names.items) orelse return error.NotAProject });
}
/// What to say after the file was written.
pub fn says(done: Summary, file: []const u8, buf: []u8) []const u8 {
    const name = std.fs.path.basename(file);
    const mb = @as(f64, @floatFromInt(done.bytes)) / (1 << 20);
    return std.fmt.bufPrint(buf, "Saved in one file: {s}, with {d} {s} and {d:.1} MB. The song, its sounds and its versions are all in it.", .{ name[0..@min(name.len, 80)], done.files, if (done.files == 1) "file" else "files", mb }) catch "";
}

const testing = std.testing;
const voice = "RIFF" ++ @as([3000]u8, @splat('v'));
fn write(dir: Dir, name: []const u8, data: []const u8) !void {
    if (std.fs.path.dirname(name)) |d| try dir.createDirPath(testing.io, d);
    try dir.writeFile(testing.io, .{ .sub_path = name, .data = data });
}
fn holds(dir: Dir, name: []const u8, data: []const u8) !void {
    const got = try dir.readFileAlloc(testing.io, name, testing.allocator, .limited(1 << 20));
    defer testing.allocator.free(got);
    try testing.expectEqualStrings(data, got);
}
test "a folder goes into one file and comes out the same" {
    const io = testing.io;
    const a = testing.allocator;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try std.fmt.allocPrint(a, ".zig-cache/tmp/{s}", .{tmp.sub_path});
    defer a.free(root);
    try write(tmp.dir, "in/Night.symbiosis", "{\"tracks\":[]}");
    try write(tmp.dir, "in/Night Sounds/Voice.wav", voice);
    try write(tmp.dir, "in/Night Sounds/Collected.json", "{}");
    try write(tmp.dir, "in/Night Versions/Night 2026-01-02 03.04.05.symbiosis", "{\"tracks\":[1]}");
    try write(tmp.dir, "in/.DS_Store", "x");
    try write(tmp.dir, "in/Night.symbiosis.saving", "x");
    try write(tmp.dir, "in/Pack.json", "{}");
    for ([_]bool{ false, true }) |wide| {
        const folder = try std.fs.path.join(a, &.{ root, "in" });
        defer a.free(folder);
        const file = try std.fs.path.join(a, &.{ root, if (wide) "wide.symbiosispack" else "Night.symbiosispack" });
        defer a.free(file);
        const out = try std.fs.path.join(a, &.{ root, if (wide) "out wide" else "out" });
        defer a.free(out);
        const done = try packWith(io, a, folder, file, wide);
        try testing.expectEqual(4, done.files);
        try unpack(io, file, out);
        var dir = try Dir.cwd().openDir(io, out, .{});
        defer dir.close(io);
        try holds(dir, "Night.symbiosis", "{\"tracks\":[]}");
        try holds(dir, "Night Sounds/Voice.wav", voice);
        try holds(dir, "Night Versions/Night 2026-01-02 03.04.05.symbiosis", "{\"tracks\":[1]}");
        try holds(dir, manifest_name, "{\"symbiosis_pack\":1,\"project\":\"Night.symbiosis\"}");
        for ([_][]const u8{ ".DS_Store", "Night.symbiosis.saving", "Pack.json" }) |none| try testing.expectError(error.FileNotFound, dir.access(io, none, .{}));
    }
    // Twice the same file from the same folder.
    const one = try tmp.dir.readFileAlloc(io, "Night.symbiosispack", a, .limited(1 << 20));
    defer a.free(one);
    const folder = try std.fs.path.join(a, &.{ root, "in" });
    defer a.free(folder);
    const again = try std.fs.path.join(a, &.{ root, "again.symbiosispack" });
    defer a.free(again);
    _ = try pack(io, a, folder, again);
    try holds(tmp.dir, "again.symbiosispack", one);
    // Two projects at the top are not one song.
    try write(tmp.dir, "in/Day.symbiosis", "{}");
    try testing.expectError(error.NotAProject, pack(io, a, folder, again));
    try holds(tmp.dir, "again.symbiosispack", one);
}
test "a pack opens into its folder, and Save writes it anew" {
    const io = testing.io;
    var arena = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try std.fmt.allocPrint(a, ".zig-cache/tmp/{s}", .{tmp.sub_path});
    const packs = try std.fs.path.join(a, &.{ root, "Packs" });
    const file = try std.fs.path.join(a, &.{ root, "Night.symbiosispack" });
    // A song is collected into a file for the first time.
    const folder = try begin(io, a, packs, file);
    const project = try std.fs.path.join(a, &.{ folder, "Night.symbiosis" });
    try testing.expectEqualStrings(file, homeOf(io, a, project).?);
    try testing.expect(homeOf(io, a, file) == null);
    // By its name each time, for the folder may be another one after it was opened.
    const dir = Dir.cwd();
    const song = project;
    const mark = try std.fs.path.join(a, &.{ folder, "mark" });
    try write(dir, song, "one");
    try write(dir, try std.fs.path.join(a, &.{ folder, "Night Sounds/Bass.wav" }), "bass");
    try testing.expectEqual(2, (try store(io, a, project)).files);
    // The folder is still what the file has, so it is not unpacked again.
    try write(dir, mark, "x");
    var o = try open(io, a, packs, file);
    try testing.expectEqualStrings(project, o.project);
    try testing.expect(!o.newer and o.kept == null);
    try dir.access(io, mark, .{});
    // Somebody else wrote the file: the folder follows it.
    try write(dir, song, "two");
    try write(tmp.dir, "other/Night.symbiosis", "from elsewhere, and longer");
    _ = try pack(io, a, try std.fs.path.join(a, &.{ root, "other" }), file);
    o = try open(io, a, packs, file);
    try testing.expect(o.kept == null);
    try holds(dir, song, "from elsewhere, and longer");
    try testing.expectError(error.FileNotFound, dir.access(io, mark, .{}));
    // The file could not be written, and then somebody else wrote it: the work is kept.
    try write(dir, song, "mine");
    try writeNote(io, a, folder, .{ .home = file, .size = 1, .seconds = 1, .changed = true });
    o = try open(io, a, packs, file);
    var kept = try Dir.cwd().openDir(io, o.kept.?, .{});
    defer kept.close(io);
    try holds(kept, "Night.symbiosis", "mine");
    try holds(dir, song, "from elsewhere, and longer");
}
