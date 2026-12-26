//! All control surfaces that can be chosen: the built-in ones, and those that somebody
//! has made, each in a file of its own.
const std = @import("std");
const Model = @import("model.zig");
const makers = @import("makers.zig");
const Label = @import("../../rack/label.zig");
const Shelf = @This();

pub const Entry = struct {
    model: Model,
    hint: []const u8 = "",
    own: bool = false,
    /// The name of its file, once it has one.
    file: Label = .{},
};
pub const ending = ".surface.json";
/// So many own ones are read, and so long may their files be.
const most = 200;
const longest = 1 << 18;

/// The built-in ones come first. Nobody moves while the program runs.
all: std.ArrayList(*Entry) = .empty,
/// Where the own ones are. Without it they are gone when the program ends.
folder: []const u8 = "",
known: bool = false,

pub fn deinit(x: *Shelf, alloc: std.mem.Allocator) void {
    for (x.all.items) |e| alloc.destroy(e);
    x.all.deinit(alloc);
    x.* = .{ .folder = x.folder };
}
pub fn read(x: *Shelf, alloc: std.mem.Allocator, io: ?std.Io) !void {
    if (x.known) return;
    errdefer x.deinit(alloc);
    for (&makers.all) |*made| {
        const e = try x.fresh(alloc);
        makers.build(made, &e.model);
        e.hint = made.hint;
    }
    if (io) |i| if (x.folder.len > 0) try x.scan(alloc, i);
    x.known = true;
}
fn fresh(x: *Shelf, alloc: std.mem.Allocator) !*Entry {
    try x.all.ensureUnusedCapacity(alloc, 1);
    const e = try alloc.create(Entry);
    e.* = .{ .model = .{} };
    x.all.appendAssumeCapacity(e);
    return e;
}
fn scan(x: *Shelf, alloc: std.mem.Allocator, io: std.Io) !void {
    const built = x.all.items.len;
    var dir = std.Io.Dir.cwd().openDir(io, x.folder, .{ .iterate = true }) catch return;
    defer dir.close(io);
    var it = dir.iterate();
    var n: usize = 0;
    while (it.next(io) catch null) |f| {
        if (f.kind == .directory or f.name.len == 0 or f.name[0] == '.' or !std.mem.endsWith(u8, f.name, ending) or f.name.len > Label.room) continue;
        n += 1;
        if (n > most) break;
        const said = dir.readFileAlloc(io, f.name, alloc, .limited(longest)) catch |err| if (err == error.OutOfMemory) return error.OutOfMemory else continue;
        defer alloc.free(said);
        const e = try x.fresh(alloc);
        e.model.read(alloc, said) catch |err| {
            alloc.destroy(x.all.pop().?);
            if (err == error.OutOfMemory) return error.OutOfMemory;
            continue;
        };
        e.own = true;
        e.file = .from(f.name);
        // Two with the same name could not be told apart.
        e.model.name = x.free(e.model.name.text(), e);
    }
    std.mem.sort(*Entry, x.all.items[built..], {}, struct {
        fn before(_: void, a: *Entry, b: *Entry) bool {
            return std.ascii.lessThanIgnoreCase(a.model.name.text(), b.model.name.text());
        }
    }.before);
}
pub fn find(x: *const Shelf, name: []const u8) ?*Entry {
    return for (x.all.items) |e| {
        if (std.mem.eql(u8, e.model.name.text(), name)) break e;
    } else null;
}
/// The one that a port belongs to by its name. Own ones come first.
pub fn known_by(x: *const Shelf, port: []const u8) ?*Entry {
    for ([_]bool{ true, false }) |own| for (x.all.items) |e| if (e.own == own and Model.fits(e.model.hears.text(), port)) return e;
    return null;
}
/// A name that nobody else has.
pub fn free(x: *const Shelf, name: []const u8, but: ?*const Entry) Label {
    var l = Label.from(std.mem.trim(u8, name, " "));
    if (l.len == 0 or std.mem.eql(u8, l.text(), "-")) l = .from("My surface");
    const base = l;
    var k: usize = 2;
    while (true) : (k += 1) {
        const taken = x.find(l.text()) orelse return l;
        if (taken == but) {
            // There can be another one behind it.
            const other = for (x.all.items) |e| {
                if (e != taken and std.mem.eql(u8, e.model.name.text(), l.text())) break true;
            } else false;
            if (!other) return l;
        }
        var buf: [Label.room + 24]u8 = undefined;
        l = .from(std.fmt.bufPrint(&buf, "{s} {d}", .{ base.text()[0..@min(base.len, Label.room - 8)], k }) catch return base);
    }
}
/// A new one, empty or as a copy.
pub fn make(x: *Shelf, alloc: std.mem.Allocator, from: ?*const Model, name: []const u8) !*Entry {
    const l = x.free(name, null);
    const e = try x.fresh(alloc);
    if (from) |m| e.model = m.*;
    e.model.name = l;
    e.own = true;
    return e;
}
/// Writes an own one into its file.
pub fn keep(x: *Shelf, alloc: std.mem.Allocator, io: ?std.Io, e: *Entry) !void {
    if (!e.own or x.folder.len == 0) return;
    const i = io orelse return;
    const said = try e.model.write(alloc);
    defer alloc.free(said);
    const dir = std.Io.Dir.cwd();
    try dir.createDirPath(i, x.folder);
    // Its file keeps its name, so that nothing is left behind.
    if (e.file.len == 0) e.file = try x.nameFor(alloc, i, e);
    const path = try std.fs.path.join(alloc, &.{ x.folder, e.file.text() });
    defer alloc.free(path);
    const half = try std.mem.concat(alloc, u8, &.{ path, ".part" });
    defer alloc.free(half);
    errdefer dir.deleteFile(i, half) catch {};
    try dir.writeFile(i, .{ .sub_path = half, .data = said });
    try dir.rename(half, dir, path, i);
}
/// A name for a file that is not there yet.
fn nameFor(x: *const Shelf, alloc: std.mem.Allocator, io: std.Io, e: *const Entry) !Label {
    var base: [Label.room - 24]u8 = undefined;
    var n: usize = 0;
    // Whole letters only, and none that a file cannot have.
    var it = std.unicode.Utf8View.initUnchecked(e.model.name.text()).iterator();
    while (it.nextCodepointSlice()) |c| {
        if (n + c.len > base.len) break;
        if (c.len == 1 and (c[0] == '/' or c[0] == ':' or c[0] == '.' and n == 0)) base[n] = '-' else @memcpy(base[n..][0..c.len], c);
        n += c.len;
    }
    var k: usize = 1;
    while (true) : (k += 1) {
        var buf: [Label.room + 32]u8 = undefined;
        const name = if (k == 1) try std.fmt.bufPrint(&buf, "{s}{s}", .{ base[0..n], ending }) else try std.fmt.bufPrint(&buf, "{s} {d}{s}", .{ base[0..n], k, ending });
        const path = try std.fs.path.join(alloc, &.{ x.folder, name });
        defer alloc.free(path);
        std.Io.Dir.cwd().access(io, path, .{}) catch |err| if (err == error.FileNotFound) return .from(name) else return err;
    }
}
/// Takes an own one away, with its file.
pub fn remove(x: *Shelf, alloc: std.mem.Allocator, io: ?std.Io, e: *Entry) void {
    if (!e.own) return;
    const at = std.mem.findScalar(*Entry, x.all.items, e) orelse return;
    if (io) |i| if (e.file.len > 0 and x.folder.len > 0) if (std.fs.path.join(alloc, &.{ x.folder, e.file.text() })) |path| {
        defer alloc.free(path);
        std.Io.Dir.cwd().deleteFile(i, path) catch {};
    } else |_| {};
    _ = x.all.orderedRemove(at);
    alloc.destroy(e);
}

test "own surfaces are kept in files and found again" {
    const alloc = std.testing.allocator;
    const io = std.testing.io;
    const expect = std.testing.expect;
    const same = std.testing.expectEqualStrings;
    var tmp = std.testing.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    const folder = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}/Surfaces", .{tmp.sub_path});
    defer alloc.free(folder);
    var x = Shelf{ .folder = folder };
    defer x.deinit(alloc);
    try x.read(alloc, io);
    const n = makers.all.len;
    try std.testing.expectEqual(n, x.all.items.len);
    // A copy of a built-in one gets a name of its own and goes first.
    const from = x.find("Launchpad X").?;
    try expect(x.known_by("Launchpad X LPX MIDI Out").? == from and x.known_by("Piano") == null);
    const e = try x.make(alloc, &from.model, "Launchpad X");
    try same("Launchpad X 2", e.model.name.text());
    try expect(x.known_by("Launchpad X LPX MIDI Out").? == e);
    try x.keep(alloc, io, e);
    const odd = try x.make(alloc, null, "../a:b/ä");
    try x.keep(alloc, io, odd);
    try expect(std.mem.startsWith(u8, odd.file.text(), "-.-a-b-ä") and std.mem.findScalar(u8, odd.file.text(), '/') == null);
    // Another name leaves the file where it is, and the name is free again.
    odd.model.name = x.free("Launchpad X 2", odd);
    try same("Launchpad X 2 2", odd.model.name.text());
    try x.keep(alloc, io, odd);
    // A built-in one never goes.
    try x.keep(alloc, io, from);
    x.remove(alloc, io, from);
    try std.testing.expectEqual(n + 2, x.all.items.len);
    // Nonsense is passed over, and a name that is there twice is told apart.
    try tmp.dir.writeFile(io, .{ .sub_path = "Surfaces/bad.surface.json", .data = "{" });
    try tmp.dir.writeFile(io, .{ .sub_path = "Surfaces/none.txt", .data = "x" });
    try tmp.dir.writeFile(io, .{ .sub_path = "Surfaces/twin.surface.json", .data = "{\"name\":\"Push\"}" });
    x.deinit(alloc);
    try x.read(alloc, io);
    try std.testing.expectEqual(n + 3, x.all.items.len);
    try expect(x.find("Push 2").? != x.find("Push").? and x.find("Launchpad X 2").?.model.count == from_count);
    try expect(x.find("Push 2 2") == null or x.find("Push 2 2").?.own);
    const back = x.find("Launchpad X 2").?;
    try expect(back.own);
    x.remove(alloc, io, back);
    x.deinit(alloc);
    try x.read(alloc, io);
    try expect(x.find("Launchpad X 2") == null and x.find("Launchpad X 2 2") != null);
}
const from_count = 64 + 8 + 8;
