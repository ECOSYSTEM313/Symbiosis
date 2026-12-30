//! A whole song in one file: the project, every sound that it plays and its earlier
//! versions. The file is a plain ZIP without compression, so other tools and a
//! server can read it. While the song is open it lies unpacked in a working folder
//! of the app, and every Save writes the file anew. Main thread only.
const std = @import("std");
const Project = @import("project.zig");
const Session = @import("session.zig");
const Versions = @import("versions.zig");
const Archive = @import("archive.zig");
const Collect = @import("collect.zig");
const Portable = @import("portable.zig");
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
    /// What lay in the folder when it and the file last had the same. Whatever is
    /// there besides, or is newer, is work that the file does not have: a version
    /// that was kept since, or a song that was never saved.
    files: u64 = 0,
    bytes: u64 = 0,
    newest: i64 = 0,
};
pub const Summary = struct {
    files: usize = 0,
    bytes: u64 = 0,
    /// Somebody else had written the file since. Theirs has this name now, which
    /// the caller frees.
    moved: ?[]u8 = null,
};
/// What fits into the short fields of a ZIP. Tests ask for less.
const narrow = std.math.maxInt(u32);
const part = 1 << 20;
const deepest = 8;
/// More files than this are not a song, and nobody unpacks them.
const most_files = 100_000;

const Item = struct { name: []const u8, at: u64, size: u64, crc: u32, big: bool };

/// Everything in `folder` goes into the file `to`, which is whole or not there.
pub fn pack(io: Io, alloc: Allocator, folder: []const u8, to: []const u8) !Summary {
    return packWith(io, alloc, folder, to, narrow);
}
/// `limit` is where the long fields begin: a size or a place in the file from there
/// on. Zero has them everywhere.
fn packWith(io: Io, alloc: Allocator, folder: []const u8, to: []const u8, limit: u64) !Summary {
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
        try items.append(a, try member(io, out, &at, manifest_name, .{ .bytes = about }, buf, limit));
        // Where the sounds were that have been collected.
        var copies: std.ArrayList(Project.Moved) = .empty;
        for (names.items) |name| if (isList(name)) try copies.appendSlice(a, try Project.copiesIn(io, a, try std.fs.path.join(a, &.{ folder, std.fs.path.dirname(name).? })));
        const places = Portable.Places{ .folder = folder, .home = homeDir(), .copies = copies.items };
        for (names.items) |name| {
            const from = try std.fs.path.join(a, &.{ folder, name });
            if (!namesPaths(name)) {
                try items.append(a, try member(io, out, &at, name, .{ .file = from }, buf, limit));
                continue;
            }
            const text = try Project.readText(io, alloc, from);
            defer alloc.free(text);
            const said = try Portable.out(alloc, text, places);
            defer alloc.free(said);
            try items.append(a, try member(io, out, &at, name, .{ .bytes = said }, buf, limit));
        }
        const start = at;
        for (items.items) |x| {
            // As its own head says: whoever reads the file holds the two against each other.
            const big = x.big;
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
        const big = many >= std.math.maxInt(u16) or size >= limit or start >= limit;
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
fn member(io: Io, out: Io.File, at: *u64, name: []const u8, from: union(enum) { bytes: []const u8, file: []const u8 }, buf: []u8, limit: u64) !Item {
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
    // Decided once, for its own head and for the list at the end: its size, and also
    // its place, which only the list has to tell.
    const big = expected >= limit or first >= limit;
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
    if (!big and size >= @min(limit, narrow)) return error.FileTooBig;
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
    return .{ .name = name, .at = first, .size = size, .crc = sum, .big = big };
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

fn isList(name: []const u8) bool {
    return std.mem.endsWith(u8, name, "/Collected.json");
}
/// Whether the file says where other files are.
fn namesPaths(name: []const u8) bool {
    return isList(name) or std.ascii.endsWithIgnoreCase(name, "." ++ Project.extension);
}
fn homeDir() []const u8 {
    return std.mem.sliceTo(std.c.getenv("HOME") orelse return "", 0);
}
/// What has just been unpacked into `here` gets the paths of the folder `as`, where
/// it is going to lie.
fn settlePaths(io: Io, alloc: Allocator, here: []const u8, as: []const u8) !void {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    var names: std.ArrayList([]const u8) = .empty;
    try list(io, a, here, "", &names, 0);
    for (names.items) |name| if (namesPaths(name)) {
        const at = try std.fs.path.join(a, &.{ here, name });
        const text = try Project.readText(io, alloc, at);
        defer alloc.free(text);
        const said = try Portable.in(alloc, text, .{ .folder = as, .home = homeDir() });
        defer alloc.free(said);
        if (!std.mem.eql(u8, text, said)) try Dir.cwd().writeFile(io, .{ .sub_path = at, .data = said });
    };
}
/// Into a folder that is new or empty. Names in the file never lead out of it, and
/// no more comes out than is in it.
pub fn unpack(io: Io, from: []const u8, folder: []const u8) !void {
    const cwd = Dir.cwd();
    try cwd.createDirPath(io, folder);
    var dir = try cwd.openDir(io, folder, .{});
    defer dir.close(io);
    const f = try cwd.openFile(io, from, .{});
    defer f.close(io);
    const whole = (try f.stat(io)).size;
    var buf: [1 << 16]u8 = undefined;
    var r = f.reader(io, &buf);
    var it = try zip.Iterator.init(&r);
    var name_room: [1024]u8 = undefined;
    var count: usize = 0;
    var bytes: u64 = 0;
    while (try it.next()) |e| {
        count += 1;
        // Ours are never squeezed, so a file holds no more than it is long. One that
        // says otherwise is not ours, and could fill the disk.
        if (count > most_files or e.compression_method != .store or e.compressed_size != e.uncompressed_size) return error.NotAPack;
        bytes = std.math.add(u64, bytes, e.uncompressed_size) catch return error.NotAPack;
        if (bytes > whole) return error.NotAPack;
        if (e.filename_len == 0 or e.filename_len > name_room.len) return error.BadPathName;
        // Read as it stands there. A backslash is a letter like any other in the
        // name of a sound, and not the end of a folder.
        const name = name_room[0..e.filename_len];
        try r.seekTo(e.header_zip_offset + @sizeOf(zip.CentralDirectoryFileHeader));
        try r.interface.readSliceAll(name);
        if (!stays(name)) return error.BadPathName;
        if (name[name.len - 1] == '/') {
            try dir.createDirPath(io, name[0 .. name.len - 1]);
            continue;
        }
        if (std.mem.lastIndexOfScalar(u8, name, '/')) |at| try dir.createDirPath(io, name[0..at]);
        const out = try dir.createFile(io, name, .{ .exclusive = true });
        defer out.close(io);
        var room: [1 << 14]u8 = undefined;
        var w = out.writer(io, &room);
        var counting: [1 << 12]u8 = undefined;
        var summed = w.interface.hashed(Crc.init(), &counting);
        e.extractTo(&r, &summed.writer) catch |err| switch (err) {
            error.WriteFailed => return w.err orelse err,
            else => return err,
        };
        summed.writer.flush() catch |err| return w.err orelse err;
        try w.end();
        // A file that lost something on its way is told now, and not when a sound is missing.
        if (summed.hasher.final() != e.crc32) return error.Damaged;
    }
}
/// Whether a name from a file stays in the folder: every part of it is a name.
fn stays(name: []const u8) bool {
    if (name[0] == '/' or !std.unicode.utf8ValidateSlice(name) or std.mem.indexOfScalar(u8, name, 0) != null) return false;
    var parts = std.mem.splitScalar(u8, name, '/');
    var depth: usize = 0;
    while (parts.next()) |x| {
        depth += 1;
        // Only at the very end may nothing follow a stroke: that is a folder.
        if (x.len == 0) return parts.peek() == null and depth > 1;
        if (std.mem.eql(u8, x, ".") or std.mem.eql(u8, x, "..")) return false;
    }
    return depth <= deepest + 2;
}

/// The working folder for the file at this place, under `root`.
pub fn folderFor(a: Allocator, root: []const u8, file: []const u8) ![]u8 {
    const stem = std.fs.path.stem(file);
    // Not in the middle of a letter.
    var n = @min(stem.len, 80);
    while (n > 0 and n < stem.len and stem[n] & 0xc0 == 0x80) n -= 1;
    return std.fmt.allocPrint(a, "{s}/{s} {x:0>8}", .{ std.mem.trimEnd(u8, root, "/"), stem[0..n], @as(u32, @truncate(std.hash.Wyhash.hash(0, file))) });
}
pub const Opened = struct {
    /// The project in the working folder.
    project: []u8,
    /// Where work went that the file never got, if it was written by somebody else since.
    kept: ?[]u8 = null,
    /// The folder had newer work than the file, and it is what opens.
    newer: bool = false,
};
const Stamp = struct { files: u64 = 0, bytes: u64 = 0, newest: i64 = 0 };
/// What lies in a folder, as far as it would go into the file.
fn stampOf(io: Io, alloc: Allocator, folder: []const u8) !Stamp {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    var names: std.ArrayList([]const u8) = .empty;
    list(io, a, folder, "", &names, 0) catch |e| return if (e == error.FileNotFound) .{} else e;
    var all = Stamp{ .files = names.items.len };
    for (names.items) |name| {
        const there = try Dir.cwd().statFile(io, try std.fs.path.join(a, &.{ folder, name }), .{});
        all.bytes += there.size;
        all.newest = @max(all.newest, there.mtime.toMicroseconds());
    }
    return all;
}
/// Whether the folder has work that its file never got. One without a note is
/// somebody's as well, as long as anything is in it.
fn unsaved(io: Io, a: Allocator, folder: []const u8, note: ?Note) !bool {
    const now = try stampOf(io, a, folder);
    if (now.files == 0) return false;
    const n = note orelse return true;
    if (n.changed) return true;
    // A note from before these numbers were written says nothing about them.
    if (n.files == 0 and n.newest == 0) return false;
    return now.files != n.files or now.bytes != n.bytes or now.newest != n.newest;
}
/// The folder and the file have the same from now on.
fn settle(io: Io, a: Allocator, folder: []const u8, home: []const u8) !void {
    const there = try Dir.cwd().statFile(io, home, .{});
    const now = try stampOf(io, a, folder);
    try writeNote(io, a, folder, .{ .home = home, .size = there.size, .seconds = there.mtime.toSeconds(), .files = now.files, .bytes = now.bytes, .newest = now.newest });
}
fn exists(io: Io, path: []const u8) bool {
    return if (Dir.cwd().access(io, path, .{})) |_| true else |_| false;
}
/// Unpacks the file, or goes on with its folder if that is still what the file has.
/// A folder with work that the file never got is not thrown away: it opens, or it is
/// kept under another name. What comes back belongs to `a`.
pub fn open(io: Io, a: Allocator, root: []const u8, file: []const u8) !Opened {
    const cwd = Dir.cwd();
    const there = try cwd.statFile(io, file, .{});
    const folder = try folderFor(a, root, file);
    var result = Opened{ .project = &.{} };
    const old = exists(io, folder);
    const note = if (old) try noteIn(io, a, folder) else null;
    defer if (note) |n| a.free(n.home);
    const more = old and try unsaved(io, a, folder, note);
    const untouched = if (note) |n| n.size == there.size and n.seconds == there.mtime.toSeconds() and std.mem.eql(u8, n.home, file) else false;
    if (untouched) {
        result.newer = more;
        // Says when it was last opened.
        try writeNote(io, a, folder, note.?);
    } else {
        // Beside the folder first. Only a file that came out whole takes its place,
        // so one that is damaged leaves everything as it was.
        const fresh = try std.fmt.allocPrint(a, "{s}.opening", .{folder});
        defer a.free(fresh);
        cwd.deleteTree(io, fresh) catch {};
        errdefer cwd.deleteTree(io, fresh) catch {};
        try unpack(io, file, fresh);
        a.free(try projectIn(io, a, fresh));
        try settlePaths(io, a, fresh, folder);
        if (more) result.kept = try aside(io, a, folder) else if (old) try cwd.deleteTree(io, folder);
        try cwd.rename(fresh, cwd, folder, io);
        try settle(io, a, folder, file);
    }
    result.project = try projectIn(io, a, folder);
    return result;
}
/// An empty working folder for a file that is about to be written for the first time.
pub fn begin(io: Io, a: Allocator, root: []const u8, file: []const u8) ![]u8 {
    const cwd = Dir.cwd();
    const folder = try folderFor(a, root, file);
    errdefer a.free(folder);
    if (exists(io, folder)) {
        const note = try noteIn(io, a, folder);
        defer if (note) |n| a.free(n.home);
        if (try unsaved(io, a, folder, note)) a.free(try aside(io, a, folder)) else try cwd.deleteTree(io, folder);
    }
    try cwd.createDirPath(io, folder);
    try writeNote(io, a, folder, .{ .home = file, .changed = true });
    return folder;
}
/// Takes back what `begin` made, after nothing came of it.
pub fn abandon(io: Io, folder: []const u8) void {
    Dir.cwd().deleteTree(io, folder) catch {};
}
/// Writes the file from the working folder of this project. If somebody else has
/// written the file since, theirs gets another name first and is not lost.
pub fn store(io: Io, a: Allocator, root: []const u8, project: []const u8) !Summary {
    const folder = std.fs.path.dirname(project) orelse return error.NotAProject;
    var note = (try noteIn(io, a, folder)) orelse return error.NotAProject;
    defer a.free(note.home);
    if (!owns(a, root, folder, note.home)) return error.NotAProject;
    const first = note.size == 0 and note.seconds == 0;
    note.changed = true;
    try writeNote(io, a, folder, note);
    var moved: ?[]u8 = null;
    errdefer if (moved) |m| a.free(m);
    if (!first) {
        if (Dir.cwd().statFile(io, note.home, .{})) |now| {
            if (now.size != note.size or now.mtime.toSeconds() != note.seconds) moved = try elsewhere(io, a, note.home);
        } else |_| {}
    }
    var done = try pack(io, a, folder, note.home);
    try settle(io, a, folder, note.home);
    done.moved = moved;
    return done;
}
pub const Gathered = struct {
    /// The project in the working folder, which the caller frees.
    project: [:0]u8,
    report: Collect.Report,
    done: Summary,
};
/// The song, what it plays and its versions go into a file for the first time. The
/// song itself is as it was if that goes wrong, and no folder stays behind. If it goes
/// well, the caller has to say that the song is in its new place from now on.
pub fn gather(io: Io, alloc: Allocator, s: *Session, v: *Versions, root: []const u8, to: []const u8) !Gathered {
    if (s.recorder.reels.items.len > 0) return error.Recording;
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const title = std.fs.path.stem(to);
    const older = if (v.io == null) &.{} else try v.mine(a);
    const folder = try begin(io, a, root, to);
    errdefer abandon(io, folder);
    if (older.len > 0) {
        const place = try std.fmt.allocPrint(a, "{s}/{s}{s}", .{ folder, title, Project.versions });
        try Dir.cwd().createDirPath(io, place);
        for (older) |from| {
            const name = try Archive.renamed(a, std.fs.path.basename(from), v.place.title, title);
            // With its time, which says when it was made if its name does not.
            const there = Dir.cwd().statFile(io, from, .{}) catch continue;
            const into = try std.fs.path.join(a, &.{ place, name });
            try Dir.cwd().copyFile(from, Dir.cwd(), into, io, .{});
            const f = try Dir.cwd().openFile(io, into, .{ .mode = .read_write });
            defer f.close(io);
            f.setTimestamps(io, .{ .modify_timestamp = .{ .new = there.mtime } }) catch {};
        }
    }
    var places = try Collect.Places.of(alloc, s);
    defer places.deinit();
    errdefer places.restore();
    const inner = try std.fmt.allocPrintSentinel(alloc, "{s}/{s}." ++ Project.extension, .{ folder, title }, 0);
    errdefer alloc.free(inner);
    const report = try Collect.collect(io, alloc, s, inner, older);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    try Project.save(io, alloc, inner, text);
    const done = try store(io, alloc, root, inner);
    return .{ .project = inner, .report = report, .done = done };
}
/// How long a working folder is kept that nobody opens.
pub const idle = 30 * 24 * 60 * 60;
/// Clears away working folders that hold nothing which their file does not have, and
/// that nobody has opened or saved for a month: the file makes them again. A folder
/// whose file is not where it was stays, for it may be all that is left. `keep` is
/// the one in use, and `now` is in seconds. Returns how many went.
pub fn tidy(io: Io, alloc: Allocator, root: []const u8, now: i64, keep: []const u8) !usize {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    var dir = Dir.cwd().openDir(io, root, .{ .iterate = true }) catch |e| return if (e == error.FileNotFound) 0 else e;
    defer dir.close(io);
    var old: std.ArrayList([]const u8) = .empty;
    var it = dir.iterate();
    while (try it.next(io)) |e| {
        if (e.kind != .directory) continue;
        const folder = try std.fmt.allocPrint(a, "{s}/{s}", .{ std.mem.trimEnd(u8, root, "/"), e.name });
        if (std.mem.eql(u8, folder, keep)) continue;
        const note = (try noteIn(io, a, folder)) orelse continue;
        if (!owns(a, root, folder, note.home)) continue;
        const there = Dir.cwd().statFile(io, note.home, .{}) catch continue;
        if (there.size != note.size or there.mtime.toSeconds() != note.seconds) continue;
        const used = Dir.cwd().statFile(io, try std.fs.path.join(a, &.{ folder, note_name }), .{}) catch continue;
        if (now - used.mtime.toSeconds() < idle) continue;
        if (try unsaved(io, a, folder, note) or try hides(io, a, folder, 0)) continue;
        try old.append(a, folder);
    }
    var gone: usize = 0;
    for (old.items) |folder| {
        Dir.cwd().deleteTree(io, folder) catch continue;
        gone += 1;
    }
    return gone;
}
/// Whether something lies in the folder that would not go into the file, and that
/// somebody may miss.
fn hides(io: Io, a: Allocator, folder: []const u8, depth: usize) !bool {
    if (depth > deepest) return true;
    var dir = try Dir.cwd().openDir(io, folder, .{ .iterate = true });
    defer dir.close(io);
    var it = dir.iterate();
    while (try it.next(io)) |e| {
        if (std.mem.eql(u8, e.name, ".DS_Store")) continue;
        if (e.name[0] == '.' or std.mem.endsWith(u8, e.name, ".saving")) return true;
        if (e.kind == .directory and try hides(io, a, try std.fs.path.join(a, &.{ folder, e.name }), depth + 1)) return true;
    }
    return false;
}
/// Whether this folder is the working folder of that file: under the app's own
/// place, and with the name that the file's place gives it. A note alone proves
/// nothing, for it comes along with any folder that somebody copies or sends.
fn owns(a: Allocator, root: []const u8, folder: []const u8, home: []const u8) bool {
    if (!std.ascii.endsWithIgnoreCase(home, "." ++ extension)) return false;
    const mine = folderFor(a, root, home) catch return false;
    defer a.free(mine);
    return std.mem.eql(u8, mine, folder);
}
/// The file that this project is unpacked from, if it is. The caller frees it.
pub fn homeOf(io: Io, a: Allocator, root: []const u8, project: []const u8) ?[]u8 {
    const folder = std.fs.path.dirname(project) orelse return null;
    const note = (noteIn(io, a, folder) catch return null) orelse return null;
    if (!owns(a, root, folder, note.home)) {
        a.free(note.home);
        return null;
    }
    return @constCast(note.home);
}
/// Whether a path lies in the place where the working folders are.
pub fn within(root: []const u8, path: []const u8) bool {
    const r = std.mem.trimEnd(u8, root, "/");
    return std.mem.startsWith(u8, path, r) and (path.len == r.len or path[r.len] == '/');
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
/// Another name that nothing has, made of this one and a few words.
fn spare(io: Io, a: Allocator, path: []const u8, words: []const u8) ![]u8 {
    const end = std.fs.path.extension(path);
    const front = path[0 .. path.len - end.len];
    for (1..10_000) |i| {
        const to = try std.fmt.allocPrint(a, "{s} {s} {d}{s}", .{ front, words, i, end });
        if (!exists(io, to)) return to;
        a.free(to);
    }
    return error.NoSpaceLeft;
}
/// The folder gets another name that nothing has, and keeps what is in it. Under
/// that name it is a song like any other, and no longer belongs to the file.
fn aside(io: Io, a: Allocator, folder: []const u8) ![]u8 {
    const to = try spare(io, a, folder, "kept");
    errdefer a.free(to);
    try Dir.cwd().rename(folder, Dir.cwd(), to, io);
    return to;
}
/// The same for a file that somebody else wrote where ours is about to go.
fn elsewhere(io: Io, a: Allocator, file: []const u8) ![]u8 {
    const to = try spare(io, a, file, "from elsewhere");
    errdefer a.free(to);
    try Dir.cwd().rename(file, Dir.cwd(), to, io);
    return to;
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
/// What went wrong with a file of this kind, in words, where those of a project do not fit.
pub fn explain(e: anyerror) ?[:0]const u8 {
    const torn = "This file is not a song in one file, or only a part of one.";
    return switch (e) {
        error.NotAPack, error.EndOfStream, error.UnsupportedCompressionMethod => torn,
        error.Damaged => "This file was damaged on its way: something in it is not what was put there. Nothing was changed.",
        error.BadPathName => "A file in this song has a name that cannot go into one file, or come out of it.",
        error.FileTooBig => "A sound grew while it was read. Try again when nothing records.",
        error.NotAProject => "There is no song in this file, or more than one.",
        error.PathAlreadyExists => "This file has the same name twice.",
        else => if (std.mem.startsWith(u8, @errorName(e), "Zip")) torn else null,
    };
}
/// What to say after the file was written.
pub fn says(done: Summary, file: []const u8, buf: []u8) []const u8 {
    const name = std.fs.path.basename(file);
    const mb = @as(f64, @floatFromInt(done.bytes)) / (1 << 20);
    if (done.moved) |m| {
        const other = std.fs.path.basename(m);
        return std.fmt.bufPrint(buf, "Saved in one file: {s}. Somebody else had written that file since you opened it. Theirs is now called {s}, beside it.", .{ name[0..@min(name.len, 80)], other[0..@min(other.len, 120)] }) catch "";
    }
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
    // The short fields everywhere, the long ones everywhere, and the long ones only
    // for what lies past a place in the file, as in one of more than 4 GB.
    for ([_]u64{ narrow, 0, 3000 }, [_][]const u8{ "Night", "wide", "mixed" }) |limit, called| {
        const folder = try std.fs.path.join(a, &.{ root, "in" });
        defer a.free(folder);
        const file = try std.fmt.allocPrint(a, "{s}/{s}.symbiosispack", .{ root, called });
        defer a.free(file);
        const out = try std.fmt.allocPrint(a, "{s}/out {s}", .{ root, called });
        defer a.free(out);
        const done = try packWith(io, a, folder, file, limit);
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
/// A place to try all of this in, with names that are made when they are needed.
const Bench = struct {
    tmp: testing.TmpDir,
    arena: std.heap.ArenaAllocator,
    root: []const u8 = "",
    packs: []const u8 = "",

    fn init(b: *Bench) !void {
        b.* = .{ .tmp = testing.tmpDir(.{}), .arena = .init(testing.allocator) };
        b.root = try std.fmt.allocPrint(b.arena.allocator(), ".zig-cache/tmp/{s}", .{b.tmp.sub_path});
        b.packs = b.at("Packs");
    }
    fn deinit(b: *Bench) void {
        b.tmp.cleanup();
        b.arena.deinit();
    }
    fn at(b: *Bench, name: []const u8) []u8 {
        return std.fs.path.join(b.arena.allocator(), &.{ b.root, name }) catch unreachable;
    }
    fn in(b: *Bench, folder: []const u8, name: []const u8) []u8 {
        return std.fs.path.join(b.arena.allocator(), &.{ folder, name }) catch unreachable;
    }
};
test "a pack opens into its folder, and Save writes it anew" {
    const io = testing.io;
    var b: Bench = undefined;
    try b.init();
    defer b.deinit();
    const a = b.arena.allocator();
    const dir = Dir.cwd();
    const file = b.at("Night.symbiosispack");
    // A song is collected into a file for the first time.
    const folder = try begin(io, a, b.packs, file);
    const song = b.in(folder, "Night.symbiosis");
    try testing.expectEqualStrings(file, homeOf(io, a, b.packs, song).?);
    try testing.expect(homeOf(io, a, b.packs, file) == null);
    try write(dir, song, "one");
    try write(dir, b.in(folder, "Night Sounds/Bass.wav"), "bass");
    try testing.expectEqual(2, (try store(io, a, b.packs, song)).files);
    // The folder is still what the file has, so it is not unpacked again.
    var o = try open(io, a, b.packs, file);
    try testing.expectEqualStrings(song, o.project);
    try testing.expect(!o.newer and o.kept == null);
    // Somebody else wrote the file: the folder follows it.
    try write(b.tmp.dir, "other/Night.symbiosis", "from elsewhere, and longer");
    _ = try pack(io, a, b.at("other"), file);
    o = try open(io, a, b.packs, file);
    try testing.expect(o.kept == null and !o.newer);
    try holds(dir, song, "from elsewhere, and longer");
    try testing.expectError(error.FileNotFound, dir.access(io, b.in(folder, "Night Sounds/Bass.wav"), .{}));
}
test "work that a pack never got is opened, or kept when somebody else wrote the pack" {
    const io = testing.io;
    var b: Bench = undefined;
    try b.init();
    defer b.deinit();
    const a = b.arena.allocator();
    const dir = Dir.cwd();
    const file = b.at("Night.symbiosispack");
    const folder = try begin(io, a, b.packs, file);
    const song = b.in(folder, "Night.symbiosis");
    try write(dir, song, "one");
    _ = try store(io, a, b.packs, song);
    // A version that was kept since, without any Save.
    try write(dir, b.in(folder, "Night Versions/a.symbiosis"), "kept");
    var o = try open(io, a, b.packs, file);
    try testing.expect(o.newer and o.kept == null);
    // The same, and then somebody else writes the file.
    try write(b.tmp.dir, "other/Night.symbiosis", "from elsewhere, and longer");
    _ = try pack(io, a, b.at("other"), file);
    o = try open(io, a, b.packs, file);
    try holds(dir, b.in(o.kept.?, "Night Versions/a.symbiosis"), "kept");
    try holds(dir, song, "from elsewhere, and longer");
    // What was kept is a song of its own, and does not write the file any more.
    try testing.expect(homeOf(io, a, b.packs, b.in(o.kept.?, "Night.symbiosis")) == null);
    // A folder that has lost its note is not thrown away either.
    try dir.deleteFile(io, b.in(folder, note_name));
    o = try open(io, a, b.packs, file);
    try testing.expect(o.kept != null);
    try testing.expectEqualStrings(folder, try begin(io, a, b.packs, file));
}
test "a file that is torn or not ours changes nothing, and takes nobody's folder" {
    const io = testing.io;
    var b: Bench = undefined;
    try b.init();
    defer b.deinit();
    const a = b.arena.allocator();
    const dir = Dir.cwd();
    const file = b.at("Night.symbiosispack");
    const folder = try begin(io, a, b.packs, file);
    const song = b.in(folder, "Night.symbiosis");
    try write(dir, song, "the only copy of a song");
    _ = try store(io, a, b.packs, song);
    const whole = try dir.readFileAlloc(io, file, a, .limited(1 << 20));
    // One letter of the song is another one.
    const bad = try a.dupe(u8, whole);
    bad[std.mem.indexOf(u8, bad, "only copy").?] = 'O';
    try write(dir, file, try std.mem.concat(a, u8, &.{ bad, "" }));
    const note = (try noteIn(io, a, folder)).?;
    // Its time is the same second, so the folder is asked to look again.
    try writeNote(io, a, folder, .{ .home = file, .size = note.size + 1, .files = note.files, .bytes = note.bytes, .newest = note.newest });
    try testing.expectError(error.Damaged, open(io, a, b.packs, file));
    try holds(dir, song, "the only copy of a song");
    // The first half of it.
    try write(dir, file, whole[0 .. whole.len / 2]);
    if (open(io, a, b.packs, file)) |_| return error.Opened else |e| try testing.expect(explain(e) != null);
    try holds(dir, song, "the only copy of a song");
    try testing.expect(!exists(io, try std.fmt.allocPrint(a, "{s}.opening", .{folder})));
    // Names that would lead out of the folder.
    for ([_][]const u8{ "/etc/x", "../x", "a/../../x", "a//b", "./x", "/", "\xff" }) |name| try testing.expect(!stays(name));
    for ([_][]const u8{ "x", "a/b", "a/b/", "back\\slash.wav", "..x", "a/..b" }) |name| try testing.expect(stays(name));
}
test "a sound with a stroke the wrong way in its name goes into a pack and comes out" {
    const io = testing.io;
    var b: Bench = undefined;
    try b.init();
    defer b.deinit();
    const a = b.arena.allocator();
    try write(b.tmp.dir, "in/AC\\DC.symbiosis", "song");
    try write(b.tmp.dir, "in/AC\\DC Sounds/Take \\ 1.wav", "take");
    _ = try pack(io, a, b.at("in"), b.at("x.symbiosispack"));
    try unpack(io, b.at("x.symbiosispack"), b.at("out"));
    try holds(b.tmp.dir, "out/AC\\DC.symbiosis", "song");
    try holds(b.tmp.dir, "out/AC\\DC Sounds/Take \\ 1.wav", "take");
    // A long name of letters that take two bytes is cut between two of them.
    const long = try folderFor(a, "/r/", "/x/" ++ "a" ++ @as([100]u8, @bitCast(@as([50][2]u8, @splat("é".*)))) ++ ".symbiosispack");
    try testing.expect(std.unicode.utf8ValidateSlice(long) and std.mem.startsWith(u8, long, "/r/a"));
}
test "a note that came along with a folder does not make its project a pack" {
    const io = testing.io;
    var b: Bench = undefined;
    try b.init();
    defer b.deinit();
    const a = b.arena.allocator();
    const theirs = b.at("thesis.symbiosispack");
    try write(Dir.cwd(), theirs, "not to be written over");
    try write(b.tmp.dir, "Remix/Remix.symbiosis", "{}");
    try writeNote(io, a, b.at("Remix"), .{ .home = theirs, .changed = true });
    const song = b.at("Remix/Remix.symbiosis");
    try testing.expect(homeOf(io, a, b.packs, song) == null);
    try testing.expectError(error.NotAProject, store(io, a, b.packs, song));
    try holds(Dir.cwd(), theirs, "not to be written over");
    try testing.expect(within(b.packs, b.in(b.packs, "Night 1/x")) and !within(b.packs, b.at("Packs too/x")));
}
test "a pack that somebody else wrote while the song was open is not written over" {
    const io = testing.io;
    var b: Bench = undefined;
    try b.init();
    defer b.deinit();
    const a = b.arena.allocator();
    const dir = Dir.cwd();
    const file = b.at("Night.symbiosispack");
    const folder = try begin(io, a, b.packs, file);
    const song = b.in(folder, "Night.symbiosis");
    try write(dir, song, "one");
    _ = try store(io, a, b.packs, song);
    try write(b.tmp.dir, "other/Night.symbiosis", "from elsewhere, and longer");
    _ = try pack(io, a, b.at("other"), file);
    try write(dir, song, "mine");
    const done = try store(io, a, b.packs, song);
    try unpack(io, done.moved.?, b.at("theirs"));
    try holds(b.tmp.dir, "theirs/Night.symbiosis", "from elsewhere, and longer");
    try unpack(io, file, b.at("ours"));
    try holds(b.tmp.dir, "ours/Night.symbiosis", "mine");
    // The next Save finds its own file there again.
    try testing.expect((try store(io, a, b.packs, song)).moved == null);
}
test "a pack names no folder of this computer, and opens with those of the next one" {
    const io = testing.io;
    var b: Bench = undefined;
    try b.init();
    defer b.deinit();
    const a = b.arena.allocator();
    const file = b.at("Night.symbiosispack");
    const folder = try begin(io, a, b.packs, file);
    const song = b.in(folder, "Night.symbiosis");
    const said = "{{\"path\":\"{s}/Night Sounds/Bass.wav\"}}";
    const list_of = "{{\"symbiosis\":1,\"places\":[{{\"from\":\"{s}/elsewhere/Bass.wav\",\"to\":\"Bass.wav\"}}]}}";
    try write(Dir.cwd(), song, try std.fmt.allocPrint(a, said, .{folder}));
    try write(Dir.cwd(), b.in(folder, "Night Sounds/Bass.wav"), "bass");
    try write(Dir.cwd(), b.in(folder, "Night Sounds/Collected.json"), try std.fmt.allocPrint(a, list_of, .{folder}));
    _ = try store(io, a, b.packs, song);
    try unpack(io, file, b.at("as it is"));
    try holds(b.tmp.dir, "as it is/Night.symbiosis", "{\"path\":\"pack:/Night Sounds/Bass.wav\"}");
    try holds(b.tmp.dir, "as it is/Night Sounds/Collected.json", "{\"symbiosis\":1,\"places\":[{\"from\":\"pack:/elsewhere/Bass.wav\",\"to\":\"Bass.wav\"}]}");
    // Somewhere else, the paths lead into the folder that it gets there.
    const o = try open(io, a, b.at("Other"), file);
    const its = std.fs.path.dirname(o.project).?;
    const got = try Dir.cwd().readFileAlloc(io, o.project, a, .limited(1 << 20));
    try testing.expectEqualStrings(try std.fmt.allocPrint(a, said, .{its}), got);
    // And nothing counts as changed by that.
    const again = try open(io, a, b.at("Other"), file);
    try testing.expect(!again.newer and again.kept == null);
}
test "old working folders go only when their file has all that is in them" {
    const io = testing.io;
    var b: Bench = undefined;
    try b.init();
    defer b.deinit();
    const a = b.arena.allocator();
    const dir = Dir.cwd();
    const Kind = enum { plain, changed, gone, hidden, open };
    var folders: [5][]const u8 = undefined;
    for (std.enums.values(Kind), &folders) |kind, *folder| {
        const file = b.at(try std.fmt.allocPrint(a, "{t}.symbiosispack", .{kind}));
        folder.* = try begin(io, a, b.packs, file);
        const song = b.in(folder.*, "S.symbiosis");
        try write(dir, song, "one");
        _ = try store(io, a, b.packs, song);
        switch (kind) {
            .changed => try write(dir, song, "one and more"),
            .gone => try dir.deleteFile(io, file),
            .hidden => try write(dir, b.in(folder.*, ".notes"), "mine"),
            .plain, .open => {},
        }
    }
    const now = std.Io.Clock.real.now(io).toSeconds();
    try testing.expectEqual(0, try tidy(io, a, b.packs, now, ""));
    try testing.expectEqual(1, try tidy(io, a, b.packs, now + idle + 60, folders[@intFromEnum(Kind.open)]));
    for (std.enums.values(Kind), folders) |kind, folder| try testing.expectEqual(kind != .plain, exists(io, folder));
}
