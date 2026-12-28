//! User-selected search paths. A project cannot nominate a plug-in directory.
//! The editor and the stand-alone workers read the same local document.
const std = @import("std");
const Project = @import("project.zig");
const Locations = @This();
const Allocator = std.mem.Allocator;

pub const Kind = enum { dj, plugins, drums };
pub const most = 64;
pub const filename = "folders.json";
const Document = struct {
    version: u32 = 1,
    dj: []const []const u8 = &.{},
    plugins: []const []const u8 = &.{},
    drums: []const []const u8 = &.{},
};
const Group = struct {
    names: [most][]const u8 = undefined,
    count: usize = 0,

    fn put(g: *Group, a: Allocator, path: []const u8) !void {
        if (path.len < 2 or !std.fs.path.isAbsolute(path) or path.len >= 1024 or
            std.mem.findScalar(u8, path, 0) != null or !std.unicode.utf8ValidateSlice(path)) return error.InvalidFolder;
        var it = std.mem.splitScalar(u8, path[1..], '/');
        while (it.next()) |part| {
            if (part.len == 0 or std.mem.eql(u8, part, ".") or std.mem.eql(u8, part, "..")) return error.InvalidFolder;
        }
        for (g.names[0..g.count]) |old| if (std.mem.eql(u8, path, old)) return;
        if (g.count == most) return error.TooManyFolders;
        g.names[g.count] = try a.dupe(u8, path);
        g.count += 1;
    }
    fn truncate(g: *Group, a: Allocator, n: usize) void {
        for (g.names[n..g.count]) |name| a.free(name);
        g.count = n;
    }
};

file: []const u8 = "",
groups: std.enums.EnumArray(Kind, Group) = .initFill(.{}),
protected: bool = false,

pub fn paths(l: *const Locations, kind: Kind) []const []const u8 {
    const g = l.groups.getPtrConst(kind);
    return g.names[0..g.count];
}
pub fn deinit(l: *Locations, a: Allocator) void {
    for (&l.groups.values) |*g| g.truncate(a, 0);
    l.* = .{};
}
/// Load without probing the listed drives. Disconnected folders are still
/// useful and must survive saving a change on another page.
pub fn load(l: *Locations, io: std.Io, a: Allocator, file: []const u8) !void {
    var next = Locations{ .file = file };
    errdefer {
        next.deinit(a);
        l.protected = true;
    }
    const bytes = std.Io.Dir.cwd().readFileAlloc(io, file, a, .limited(2 << 20)) catch |err| switch (err) {
        error.FileNotFound => {
            l.deinit(a);
            l.* = next;
            return;
        },
        else => return err,
    };
    defer a.free(bytes);
    const parsed = try std.json.parseFromSlice(Document, a, bytes, .{});
    defer parsed.deinit();
    if (parsed.value.version != 1) return error.NewerVersion;
    inline for (std.enums.values(Kind)) |k| {
        for (@field(parsed.value, @tagName(k))) |path| try next.groups.getPtr(k).put(a, path);
    }
    l.deinit(a);
    l.* = next;
}
fn save(l: *const Locations, io: std.Io, a: Allocator) !void {
    if (l.protected) return error.ProtectedSettings;
    if (l.file.len == 0) return;
    const text = try std.json.Stringify.valueAlloc(a, Document{
        .dj = l.paths(.dj),
        .plugins = l.paths(.plugins),
        .drums = l.paths(.drums),
    }, .{ .whitespace = .indent_1 });
    defer a.free(text);
    if (std.fs.path.dirname(l.file)) |parent| try std.Io.Dir.cwd().createDirPath(io, parent);
    try Project.save(io, a, l.file, text);
}
pub fn available(io: std.Io, path: []const u8) bool {
    var d = std.Io.Dir.cwd().openDir(io, path, .{ .iterate = true }) catch return false;
    d.close(io);
    return true;
}
/// Commit the entire selection once. Failure leaves both the file and all
/// existing paths unchanged.
pub fn add(l: *Locations, io: std.Io, a: Allocator, kind: Kind, chosen: []const []const u8) !void {
    const g = l.groups.getPtr(kind);
    const before = g.count;
    errdefer g.truncate(a, before);
    for (chosen) |path| {
        if (std.mem.findScalar(u8, path, 0) != null or !available(io, path)) return error.UnavailableFolder;
        const full = try std.Io.Dir.cwd().realPathFileAlloc(io, path, a);
        defer a.free(full);
        if (kind == .plugins) {
            const ext = std.fs.path.extension(full);
            for ([_][]const u8{ ".vst3", ".clap", ".component", ".app" }) |bundle|
                if (std.ascii.eqlIgnoreCase(ext, bundle)) return error.ChooseParent;
        }
        try g.put(a, full);
    }
    if (before == g.count) return error.AlreadyAdded;
    try l.save(io, a);
}
pub fn remove(l: *Locations, io: std.Io, a: Allocator, kind: Kind, n: usize) !void {
    const g = l.groups.getPtr(kind);
    if (n >= g.count) return error.InvalidFolder;
    const old = g.*;
    errdefer g.* = old;
    g.count -= 1;
    std.mem.copyForwards([]const u8, g.names[n..g.count], old.names[n + 1 .. old.count]);
    try l.save(io, a);
    a.free(old.names[n]);
}

test "preferences persist independent canonical folders, retain unavailable drives and remove references only" {
    const a = std.testing.allocator;
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDir(io, "Live sets", .default_dir);
    try tmp.dir.createDir(io, "Kits", .default_dir);
    try tmp.dir.writeFile(io, .{ .sub_path = "Live sets/keep.wav", .data = "unchanged" });
    var arena = std.heap.ArenaAllocator.init(a);
    defer arena.deinit();
    const t = arena.allocator();
    const root = try tmp.dir.realPathFileAlloc(io, ".", t);
    const file = try std.fs.path.join(t, &.{ root, "config", "folders.json" });
    const music = try std.fs.path.join(t, &.{ root, "Live sets" });
    const samples = try std.fs.path.join(t, &.{ root, "Kits" });
    const alias = try std.fs.path.join(t, &.{ root, "Kits", "..", "Live sets" });
    var l: Locations = .{};
    defer l.deinit(a);
    try l.load(io, a, file);
    try l.add(io, a, .dj, &.{ music, alias, samples });
    try std.testing.expectEqual(2, l.paths(.dj).len);
    try std.testing.expectError(error.AlreadyAdded, l.add(io, a, .dj, &.{alias}));
    try l.add(io, a, .drums, &.{samples});
    try l.add(io, a, .plugins, &.{music});
    try tmp.dir.deleteDir(io, "Kits");
    var next: Locations = .{};
    defer next.deinit(a);
    try next.load(io, a, file);
    try std.testing.expectEqualStrings(samples, next.paths(.drums)[0]);
    try std.testing.expect(!available(io, next.paths(.drums)[0]));
    try next.remove(io, a, .dj, 0);
    try next.remove(io, a, .plugins, 0);
    try l.load(io, a, file);
    try std.testing.expectEqualStrings(samples, l.paths(.dj)[0]);
    try std.testing.expectEqual(0, l.paths(.plugins).len);
    try std.testing.expectEqual(1, l.paths(.drums).len);
    const content = try tmp.dir.readFileAlloc(io, "Live sets/keep.wav", a, .limited(64));
    defer a.free(content);
    try std.testing.expectEqualStrings("unchanged", content);
}

test "preferences reject partial selections, insecure roots and newer documents without overwriting them" {
    const a = std.testing.allocator;
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var arena = std.heap.ArenaAllocator.init(a);
    defer arena.deinit();
    const root = try tmp.dir.realPathFileAlloc(io, ".", arena.allocator());
    const file = try std.fs.path.join(arena.allocator(), &.{ root, "folders.json" });
    var l: Locations = .{};
    defer l.deinit(a);
    try l.load(io, a, file);
    try std.testing.expectError(error.UnavailableFolder, l.add(io, a, .drums, &.{ root, file }));
    try std.testing.expectEqual(0, l.paths(.drums).len);
    try std.testing.expectError(error.InvalidFolder, l.add(io, a, .plugins, &.{"/"}));
    for ([_][]const u8{
        \\{"version": 2}
        ,
        \\{"plugins":["/music/../plugins"]}
        ,
        \\{"plugins":["relative"]}
        ,
        "garbled",
    }) |doc| {
        try tmp.dir.writeFile(io, .{ .sub_path = "folders.json", .data = doc });
        if (l.load(io, a, file)) |_| return error.UnexpectedSuccess else |_| {}
        try std.testing.expect(l.protected);
        try std.testing.expectError(error.ProtectedSettings, l.add(io, a, .dj, &.{root}));
        try std.testing.expectEqual(0, l.paths(.dj).len);
        const after = try tmp.dir.readFileAlloc(io, "folders.json", a, .limited(128));
        defer a.free(after);
        try std.testing.expectEqualStrings(doc, after);
    }
    // A save error must also leave the previous selection active.
    l.protected = false;
    l.file = "";
    try l.add(io, a, .dj, &.{root});
    l.file = try std.fs.path.join(arena.allocator(), &.{ file, "unwritable.json" });
    if (l.remove(io, a, .dj, 0)) |_| return error.UnexpectedSuccess else |_| {}
    try std.testing.expectEqualStrings(root, l.paths(.dj)[0]);
}
