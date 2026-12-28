//! A note about what is open, beside the settings. Whoever ends properly empties
//! it. So if there is something in it at the start, the program or the computer
//! has stopped in the middle of somebody's work, and it says which song that was.
//! A second Symbiosis at the same time leaves the note alone. Main thread only.
const std = @import("std");
const Recorder = @import("recorder.zig");
const Session = @import("session.zig");
const Marker = @This();

io: std.Io = undefined,
alloc: std.mem.Allocator = undefined,
/// Nobody else can write into it as long as it is open.
file: ?std.Io.File = null,
/// What the one before has left behind. It stays in the file until somebody has said
/// what should become of it, for that can come to a sudden end as well.
left: ?Left = null,
/// Whose strings those are.
arena: ?std.heap.ArenaAllocator = null,
/// What the note says now.
project: []u8 = &.{},
since: i64 = 0,
opening: bool = false,
takes: u64 = 0,

/// Without a name it is a song that had no file yet. Everything from `since` on,
/// in seconds since 1970, is part of it.
pub const Left = struct {
    project: []const u8 = "",
    since: i64,
    /// It had only just been opened, or not even that.
    opening: bool = false,
    /// What the audio tracks were recording.
    takes: []const Recorder.Note = &.{},
};

/// Without a note everything else still works.
pub fn open(io: std.Io, alloc: std.mem.Allocator, path: []const u8) Marker {
    var m = Marker{ .io = io, .alloc = alloc };
    const dir = std.Io.Dir.cwd();
    if (std.fs.path.dirname(path)) |folder| dir.createDirPath(io, folder) catch {};
    m.file = dir.createFile(io, path, .{ .read = true, .truncate = false, .lock = .exclusive, .lock_nonblocking = true }) catch return m;
    const buf = alloc.alloc(u8, 1 << 20) catch return m;
    defer alloc.free(buf);
    const n = m.file.?.readPositionalAll(io, buf, 0) catch 0;
    // Behind the first line there can be the rest of a longer one.
    const line = buf[0 .. std.mem.findScalar(u8, buf[0..n], '\n') orelse n];
    var arena = std.heap.ArenaAllocator.init(alloc);
    m.left = std.json.parseFromSliceLeaky(Left, arena.allocator(), line, .{ .ignore_unknown_fields = true, .allocate = .alloc_always }) catch {
        arena.deinit();
        return m;
    };
    m.arena = arena;
    return m;
}
/// Another song is open, and this is its file, if it has one. As long as nobody has
/// said what becomes of the last one, that stays in the note.
pub fn note(m: *Marker, project: []const u8, since: i64, opening: bool) void {
    if (m.left != null) return;
    const own = m.alloc.dupe(u8, project) catch return;
    m.alloc.free(m.project);
    m.project = own;
    m.since = since;
    m.opening = opening;
    m.write(&.{});
}
/// What was left behind is on its way back. That says the same as before, but for the
/// sudden end that may come of it.
pub fn again(m: *Marker, x: Left) void {
    const own = m.alloc.dupe(u8, x.project) catch return;
    m.alloc.free(m.project);
    m.project = own;
    m.since = x.since;
    m.opening = true;
    m.takes = 0;
    m.write(x.takes);
}
/// The song has been open for a while, and nothing has happened.
pub fn calm(m: *Marker) void {
    m.opening = false;
    // What is recorded comes with the next look.
    m.takes = 0;
    m.write(&.{});
}
/// What is recorded now, if that is not what the note says.
pub fn record(m: *Marker, s: *const Session) void {
    if (m.file == null or m.left != null) return;
    const now = s.recorder.sum();
    if (now == m.takes) return;
    var arena = std.heap.ArenaAllocator.init(m.alloc);
    defer arena.deinit();
    m.write(Recorder.notes(s, arena.allocator()) catch return);
    m.takes = now;
}
fn write(m: *Marker, takes: []const Recorder.Note) void {
    const f = m.file orelse return;
    var out: std.Io.Writer.Allocating = .init(m.alloc);
    defer out.deinit();
    std.json.Stringify.value(Left{ .project = m.project, .since = m.since, .opening = m.opening, .takes = takes }, .{}, &out.writer) catch return;
    out.writer.writeByte('\n') catch return;
    // The new line is there before the rest of the old one goes. So the note says
    // something at every moment.
    f.writePositionalAll(m.io, out.written(), 0) catch return;
    f.setLength(m.io, out.written().len) catch {};
}
/// Somebody has been told, or does not have to be.
pub fn forget(m: *Marker) void {
    if (m.arena) |*a| a.deinit();
    m.arena = null;
    m.left = null;
}
/// Everything ends as it should.
pub fn close(m: *Marker) void {
    m.forget();
    m.alloc.free(m.project);
    m.project = &.{};
    const f = m.file orelse return;
    f.setLength(m.io, 0) catch {};
    f.close(m.io);
    m.file = null;
}

const expect = std.testing.expect;
/// The program is gone, and the note stays as it is.
fn crash(m: *Marker) void {
    m.file.?.close(m.io);
    m.file = null;
    m.close();
}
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
    a.note("/Songs/Näch\"t.symbiosis", 1_800_000_000, false);
    // Another one starts while this one runs. It says nothing and writes nothing.
    var b = Marker.open(io, alloc, path);
    try expect(b.file == null and b.left == null);
    b.note("/Songs/Day.symbiosis", 5, false);
    b.close();
    // A shorter name leaves nothing of a longer one.
    a.note("/Songs/Näch\"t.symbiosis", 1_800_000_000, false);
    a.note("/S.symbiosis", 7, true);
    crash(&a);
    var c = Marker.open(io, alloc, path);
    try std.testing.expectEqualStrings("/S.symbiosis", c.left.?.project);
    try std.testing.expectEqual(7, c.left.?.since);
    try expect(c.left.?.opening);
    // It stays until somebody has said what becomes of it, whatever is open by then.
    c.note("", 8, false);
    crash(&c);
    c = Marker.open(io, alloc, path);
    try std.testing.expectEqualStrings("/S.symbiosis", c.left.?.project);
    c.forget();
    c.note("", 9, true);
    c.calm();
    crash(&c);
    c = Marker.open(io, alloc, path);
    try expect(c.left.?.project.len == 0 and c.left.?.since == 9 and !c.left.?.opening);
    c.close();
    var d = Marker.open(io, alloc, path);
    try expect(d.file != null and d.left == null);
    d.close();
    // It stopped between the new line and the end of the old one.
    try std.Io.Dir.cwd().writeFile(io, .{ .sub_path = path, .data = "{\"project\":\"/A\",\"since\":3}\nold.symbiosis\",\"since\":2}\n" });
    d = Marker.open(io, alloc, path);
    try std.testing.expectEqualStrings("/A", d.left.?.project);
    d.close();
    // Whatever else is in there says nothing.
    for ([_][]const u8{ "{\"project\":\"/Songs/N", "[]", "{\"project\":3,\"since\":\"x\"}", "\x00\xff" }) |text| {
        try std.Io.Dir.cwd().writeFile(io, .{ .sub_path = path, .data = text });
        var e = Marker.open(io, alloc, path);
        try expect(e.file != null and e.left == null);
        e.close();
    }
}
