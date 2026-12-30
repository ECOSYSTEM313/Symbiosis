//! Proteins to begin with: those that come with Symbiosis, and those that somebody has
//! kept in a folder. Each of them is a text, and one from a file is only taken if it
//! begins like one.
const std = @import("std");
const protein = @import("protein");
const Program = protein.Program;
const Alloc = std.mem.Allocator;
const Shapes = @This();

pub const Shape = struct { sort: protein.Sort, name: []const u8, what: []const u8, text: []const u8, own: bool = false };
pub const ending = ".protein";
/// No more files than these are read.
const most = 400;

arena: ?std.heap.ArenaAllocator = null,
/// The built-in ones come first.
all: []const Shape = &.{},
/// Where the own ones are. Without it there are none.
folder: []const u8 = "",
known: bool = false,

pub fn deinit(x: *Shapes) void {
    if (x.arena) |*a| a.deinit();
    x.* = .{ .folder = x.folder };
}
/// Reads the folder, unless it is known already.
pub fn read(x: *Shapes, alloc: Alloc, io: ?std.Io) !void {
    if (x.known) return;
    x.deinit();
    x.arena = .init(alloc);
    errdefer x.deinit();
    const a = x.arena.?.allocator();
    var list: std.ArrayList(Shape) = .empty;
    for (&protein.library.all) |*e| {
        const head = Program.head(e.text).?;
        try list.append(a, .{ .sort = head[0], .name = head[1], .what = e.what, .text = e.text });
    }
    const built = list.items.len;
    if (io) |i| if (x.folder.len > 0) try x.scan(a, i, &list);
    std.mem.sort(Shape, list.items[built..], {}, struct {
        fn before(_: void, p: Shape, q: Shape) bool {
            return std.ascii.lessThanIgnoreCase(p.name, q.name);
        }
    }.before);
    x.all = list.items;
    x.known = true;
}
fn scan(x: *const Shapes, a: Alloc, io: std.Io, list: *std.ArrayList(Shape)) !void {
    var dir = std.Io.Dir.cwd().openDir(io, x.folder, .{ .iterate = true }) catch return;
    defer dir.close(io);
    var it = dir.iterate();
    var n: usize = 0;
    while (it.next(io) catch null) |e| {
        if (e.kind == .directory or e.name.len == 0 or e.name[0] == '.' or !std.mem.endsWith(u8, e.name, ending)) continue;
        n += 1;
        if (n > most) return;
        const text = dir.readFileAlloc(io, e.name, a, .limited(Program.most_text)) catch |err| if (err == error.OutOfMemory) return error.OutOfMemory else continue;
        if (!std.unicode.utf8ValidateSlice(text)) continue;
        const head = Program.head(text) orelse continue;
        try list.append(a, .{ .sort = head[0], .name = if (head[1].len > 0) head[1] else try a.dupe(u8, std.fs.path.stem(e.name)), .what = "Your own", .text = text, .own = true });
    }
}
pub const Kept = enum { new, same, replaced, there };
/// Writes one into the folder, under its name. If there is another one of that name, it
/// only goes if `over` says so.
pub fn save(x: *Shapes, alloc: Alloc, io: std.Io, text: []const u8, over: bool) !Kept {
    var room: [Program.longest_name + 80]u8 = undefined;
    const kept = try store(alloc, io, x.folder, fileName(protein.library.nameOf(text), ending, &room), text, 4 * Program.most_text, over);
    if (kept == .new or kept == .replaced) x.known = false;
    return kept;
}
/// The same for any file of a folder. One that is longer than `limit` is not ours.
pub fn store(alloc: Alloc, io: std.Io, folder: []const u8, name: []const u8, text: []const u8, limit: usize, over: bool) !Kept {
    if (folder.len == 0) return error.NoPlace;
    const dir = std.Io.Dir.cwd();
    try dir.createDirPath(io, folder);
    const path = try std.fs.path.join(alloc, &.{ folder, name });
    defer alloc.free(path);
    var kept: Kept = .new;
    if (dir.readFileAlloc(io, path, alloc, .limited(limit))) |old| {
        defer alloc.free(old);
        if (std.mem.eql(u8, old, text)) return .same;
        if (!over) return .there;
        kept = .replaced;
    } else |e| switch (e) {
        error.FileNotFound => {},
        error.OutOfMemory => return e,
        // Whatever this is, it is not ours.
        else => if (!over) return .there,
    }
    // A file is there as a whole or not at all.
    const half = try std.mem.concat(alloc, u8, &.{ path, ".part" });
    defer alloc.free(half);
    errdefer dir.deleteFile(io, half) catch {};
    try dir.writeFile(io, .{ .sub_path = half, .data = text });
    try dir.rename(half, dir, path, io);
    return kept;
}
/// Without what a file cannot be called.
pub fn fileName(name: []const u8, end: []const u8, buf: []u8) []const u8 {
    var n: usize = 0;
    for (name) |c| {
        if (n + end.len == buf.len) break;
        buf[n] = if (c == '/' or c == ':' or c < ' ' or c == '.' and n == 0) '-' else c;
        n += 1;
    }
    @memcpy(buf[n..][0..end.len], end);
    return buf[0 .. n + end.len];
}

test "own ones are kept, found again and not replaced by accident" {
    const alloc = std.testing.allocator;
    const io = std.testing.io;
    const equal = std.testing.expectEqual;
    var tmp = std.testing.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    const folder = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}/Proteins", .{tmp.sub_path});
    defer alloc.free(folder);
    var x = Shapes{ .folder = folder };
    defer x.deinit();
    const n = protein.library.all.len;
    try x.read(alloc, io);
    try equal(n, x.all.len);
    const text = "protein osc A/B: c\nout = 0\n";
    try equal(Kept.new, try x.save(alloc, io, text, false));
    try equal(Kept.same, try x.save(alloc, io, text, false));
    try equal(Kept.there, try x.save(alloc, io, "protein osc A/B: c\nout = 1\n", false));
    try equal(Kept.replaced, try x.save(alloc, io, "protein osc A/B: c\nout = 1\n", true));
    // What is no Protein is left out.
    try tmp.dir.writeFile(io, .{ .sub_path = "Proteins/none.protein", .data = "hello" });
    try tmp.dir.writeFile(io, .{ .sub_path = "Proteins/bad.protein", .data = "protein osc \xff\n" });
    try tmp.dir.writeFile(io, .{ .sub_path = "Proteins/long.protein", .data = &@as([Program.most_text + 1]u8, @splat('#')) });
    try x.read(alloc, io);
    try equal(n + 1, x.all.len);
    try std.testing.expectEqualStrings("A/B: c", x.all[n].name);
    try std.testing.expectEqualStrings("protein osc A/B: c\nout = 1\n", x.all[n].text);
    try std.testing.expect(x.all[n].own);
    x.folder = "";
    try std.testing.expectError(error.NoPlace, x.save(alloc, io, text, false));
}
