//! A note about what is open, beside the settings. Whoever ends properly empties
//! it. So if there is something in it at the start, the program or the computer
//! has stopped in the middle of somebody's work, and it says which song that was.
//! A second Symbiosis at the same time leaves the note alone. Main thread only.
const std = @import("std");
const Marker = @This();

io: std.Io = undefined,
alloc: std.mem.Allocator = undefined,
/// Nobody else can write into it as long as it is open.
file: ?std.Io.File = null,
/// What the one before has left behind.
left: ?Left = null,

/// Without a name it is a song that had no file yet. Everything from `since` on,
/// in seconds since 1970, is part of it.
pub const Left = struct { project: []const u8 = "", since: i64 };

/// Without a note everything else still works.
pub fn open(io: std.Io, alloc: std.mem.Allocator, path: []const u8) Marker {
    var m = Marker{ .io = io, .alloc = alloc };
    const dir = std.Io.Dir.cwd();
    if (std.fs.path.dirname(path)) |folder| dir.createDirPath(io, folder) catch {};
    m.file = dir.createFile(io, path, .{ .read = true, .truncate = false, .lock = .exclusive, .lock_nonblocking = true }) catch return m;
    var buf: [1 << 14]u8 = undefined;
    const n = m.file.?.readPositionalAll(io, &buf, 0) catch 0;
    const parsed = std.json.parseFromSlice(Left, alloc, buf[0..n], .{ .ignore_unknown_fields = true }) catch return m;
    defer parsed.deinit();
    m.left = .{ .project = alloc.dupe(u8, parsed.value.project) catch return m, .since = parsed.value.since };
    return m;
}
/// Another song is open, and this is its file, if it has one.
pub fn note(m: *Marker, project: []const u8, since: i64) void {
    const f = m.file orelse return;
    const text = std.json.Stringify.valueAlloc(m.alloc, Left{ .project = project, .since = since }, .{}) catch return;
    defer m.alloc.free(text);
    // What is half written says nothing.
    f.setLength(m.io, 0) catch return;
    f.writePositionalAll(m.io, text, 0) catch {};
}
/// Somebody has been told, or does not have to be.
pub fn forget(m: *Marker) void {
    if (m.left) |x| m.alloc.free(x.project);
    m.left = null;
}
/// Everything ends as it should.
pub fn close(m: *Marker) void {
    m.forget();
    const f = m.file orelse return;
    f.setLength(m.io, 0) catch {};
    f.close(m.io);
    m.file = null;
}

const expect = std.testing.expect;
test "only who stops in the middle leaves a note behind" {
    const io = std.testing.io;
    const alloc = std.testing.allocator;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var buf: [std.Io.Dir.max_path_bytes]u8 = undefined;
    const folder = buf[0..try tmp.dir.realPath(io, &buf)];
    const path = try std.fs.path.join(alloc, &.{ folder, "Settings", "open.json" });
    defer alloc.free(path);
    var a = Marker.open(io, alloc, path);
    try expect(a.file != null and a.left == null);
    a.note("/Songs/Näch\"t.symbiosis", 1_800_000_000);
    // Another one starts while this one runs. It says nothing and writes nothing.
    var b = Marker.open(io, alloc, path);
    try expect(b.file == null and b.left == null);
    b.note("/Songs/Day.symbiosis", 5);
    b.close();
    // A shorter name leaves nothing of a longer one.
    a.note("/Songs/Näch\"t.symbiosis", 1_800_000_000);
    a.note("/S.symbiosis", 7);
    a.file.?.close(io);
    var c = Marker.open(io, alloc, path);
    try std.testing.expectEqualStrings("/S.symbiosis", c.left.?.project);
    try std.testing.expectEqual(7, c.left.?.since);
    // It stays until the next song is open, whatever happens before that.
    c.file.?.close(io);
    c.forget();
    c = Marker.open(io, alloc, path);
    try expect(c.left != null);
    c.note("", 9);
    c.file.?.close(io);
    c.forget();
    c = Marker.open(io, alloc, path);
    try expect(c.left.?.project.len == 0 and c.left.?.since == 9);
    c.close();
    var d = Marker.open(io, alloc, path);
    try expect(d.file != null and d.left == null);
    d.close();
    // Whatever else is in there says nothing.
    for ([_][]const u8{ "{\"project\":\"/Songs/N", "[]", "{\"project\":3,\"since\":\"x\"}", "\x00\xff" }) |text| {
        try std.Io.Dir.cwd().writeFile(io, .{ .sub_path = path, .data = text });
        var e = Marker.open(io, alloc, path);
        try expect(e.file != null and e.left == null);
        e.close();
    }
}
