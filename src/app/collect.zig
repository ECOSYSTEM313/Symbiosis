//! Brings the sounds of a project together in a folder beside it, so that both can
//! go to another computer: every take of every clip, and what the parts of a sound
//! were taken out of. What samplers and drums play is in the project itself. Main
//! thread only.
const std = @import("std");
const Session = @import("session.zig");
const Recorder = @import("recorder.zig");
const Tape = @import("../rack/module.zig").Tape;
const Dir = std.Io.Dir;

pub const Report = struct {
    copied: usize = 0,
    /// Neither the file nor what was in it is there.
    missing: usize = 0,
};
/// What the folder is called for a project with this name.
pub const ending = " Sounds";

/// The clips play the copies from now on, and the files stay where they were. What
/// is beside the project already is left alone. `path` is that of the project.
pub fn collect(io: std.Io, alloc: std.mem.Allocator, s: *Session, path: []const u8) !Report {
    if (s.recorder.reels.items.len > 0) return error.Recording;
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const home = std.fs.path.dirname(path) orelse ".";
    const folder = try std.fmt.allocPrint(a, "{s}/{s}{s}", .{ home, std.fs.path.stem(path), ending });
    var report = Report{};
    // Where each file has gone, for many clips can have the same. Null if it is lost.
    var known: std.StringHashMapUnmanaged(?[]const u8) = .empty;
    var sounds: std.ArrayList(*Tape.Sound) = .empty;
    for (s.strips.items) |x| if (x.module.state == .tape) {
        if (x.module.state.tape.sourceOf()) |y| try sounds.append(a, y);
    };
    var all = Session.Walk{ .s = s };
    while (all.next()) |c| {
        if (c.body != .sound) continue;
        const comp = &c.body.sound.comp;
        for (comp.takes[0..comp.count]) |*t| if (t.sound) |y| try sounds.append(a, y);
    }
    for (sounds.items) |sound| {
        var next: ?*Tape.Sound = sound;
        while (next) |y| : (next = if (y.origin) |o| o.sound else null) {
            const there = isThere(io, y.path);
            if (there and near(home, y.path)) continue;
            const place = try known.getOrPut(a, y.path);
            if (!place.found_existing) {
                place.key_ptr.* = try a.dupe(u8, y.path);
                place.value_ptr.* = null;
                if (there or y.frames.len > 0) {
                    try Dir.cwd().createDirPath(io, folder);
                    place.value_ptr.* = try bring(io, a, folder, y, there);
                    report.copied += 1;
                } else report.missing += 1;
            }
            const to = place.value_ptr.* orelse continue;
            const own = try y.alloc.dupe(u8, to);
            y.alloc.free(y.path);
            y.path = own;
        }
    }
    return report;
}
fn isThere(io: std.Io, path: []const u8) bool {
    Dir.cwd().access(io, path, .{}) catch return false;
    return true;
}
/// What a song needs and this computer does not have, in one line to read right after
/// it was opened. Null if everything is there.
pub fn absent(alloc: std.mem.Allocator, s: *const Session, buf: []u8) !?[]const u8 {
    var paths: std.StringHashMapUnmanaged(void) = .empty;
    defer paths.deinit(alloc);
    for (s.strips.items) |x| if (x.module.state == .tape) {
        if (x.module.state.tape.sourceOf()) |y| if (y.frames.len == 0) try paths.put(alloc, y.path, {});
    };
    var all = Session.Walk{ .s = s };
    while (all.next()) |c| {
        if (c.body != .sound) continue;
        const comp = &c.body.sound.comp;
        for (comp.takes[0..comp.count]) |*t| if (t.sound) |y| if (y.frames.len == 0) try paths.put(alloc, y.path, {});
    }
    var plugins: usize = 0;
    var name: []const u8 = "";
    for (s.patch.modules.items) |m| if (m.kind == .plugin and m.state.plugin.core == null) {
        plugins += 1;
        name = m.title();
    };
    const sounds = paths.count();
    if (sounds + plugins == 0) return null;
    var one: [160]u8 = undefined;
    var two: [160]u8 = undefined;
    var it = paths.keyIterator();
    const files = if (sounds == 0) "" else if (sounds == 1) try std.fmt.bufPrint(&one, "the sound {s}", .{shortened(std.fs.path.basename(it.next().?.*))}) else try std.fmt.bufPrint(&one, "{d} sounds", .{sounds});
    const others = if (plugins == 0) "" else if (plugins == 1) try std.fmt.bufPrint(&two, "the plug-in {s}", .{shortened(name)}) else try std.fmt.bufPrint(&two, "{d} plug-ins", .{plugins});
    return try std.fmt.bufPrint(buf, "Missing here: {s}{s}{s}. {s} in the song, and nothing is lost.", .{ files, if (sounds > 0 and plugins > 0) " and " else "", others, if (sounds + plugins == 1) "Its place stays" else "Their places stay" });
}
/// Not in the middle of a letter.
fn shortened(x: []const u8) []const u8 {
    if (x.len <= 100) return x;
    var n: usize = 100;
    while (n > 0 and x[n] & 0xc0 == 0x80) n -= 1;
    return x[0..n];
}
/// A project finds these again wherever it goes: right beside it, or one folder
/// further down.
fn near(home: []const u8, path: []const u8) bool {
    const dir = std.fs.path.dirname(path) orelse ".";
    return std.mem.eql(u8, dir, home) or if (std.fs.path.dirname(dir)) |up| std.mem.eql(u8, up, home) else false;
}
/// Copies a file under its own name, or with a number if another one has it. If the
/// file is gone, what is in memory is written.
fn bring(io: std.Io, a: std.mem.Allocator, folder: []const u8, y: *const Tape.Sound, there: bool) ![]const u8 {
    const base = std.fs.path.stem(y.path);
    const kind = if (there) std.fs.path.extension(y.path) else ".wav";
    for (1..100_000) |i| {
        const to = if (i == 1) try std.fmt.allocPrint(a, "{s}/{s}{s}", .{ folder, base, kind }) else try std.fmt.allocPrint(a, "{s}/{s} {d}{s}", .{ folder, base, i, kind });
        (if (there) copy(io, a, y.path, to) else Recorder.writeAll(io, to, y.rate, y.frames)) catch |e| {
            if (e != error.PathAlreadyExists) return e;
            // It may be the same one, from the last time.
            if (there and try alike(io, a, y.path, to)) return to;
            continue;
        };
        return to;
    }
    return error.NoSpaceLeft;
}
const part = 1 << 20;
/// To a place where no file is yet. This also works on disks that know no links.
fn copy(io: std.Io, a: std.mem.Allocator, from: []const u8, to: []const u8) !void {
    const cwd = Dir.cwd();
    const f = try cwd.openFile(io, from, .{});
    defer f.close(io);
    const g = try cwd.createFile(io, to, .{ .exclusive = true });
    defer g.close(io);
    errdefer cwd.deleteFile(io, to) catch {};
    const buf = try a.alloc(u8, part);
    defer a.free(buf);
    var at: u64 = 0;
    while (true) {
        const n = try f.readPositionalAll(io, buf, at);
        if (n == 0) return;
        try g.writePositionalAll(io, buf[0..n], at);
        at += n;
    }
}
fn alike(io: std.Io, a: std.mem.Allocator, one: []const u8, two: []const u8) !bool {
    const cwd = Dir.cwd();
    const f = try cwd.openFile(io, one, .{});
    defer f.close(io);
    const g = cwd.openFile(io, two, .{}) catch return false;
    defer g.close(io);
    const size = (try f.stat(io)).size;
    if (size != (try g.stat(io)).size) return false;
    const buf = try a.alloc(u8, 2 * part);
    defer a.free(buf);
    var at: u64 = 0;
    while (at < size) {
        const n = try f.readPositionalAll(io, buf[0..part], at);
        const m = try g.readPositionalAll(io, buf[part..][0..part], at);
        if (n == 0 or n != m or !std.mem.eql(u8, buf[0..n], buf[part..][0..m])) return false;
        at += n;
    }
    return true;
}
/// What to say about it, in the room of `buf`.
pub fn says(r: Report, path: []const u8, buf: []u8) []const u8 {
    var lost_buf: [64]u8 = undefined;
    const lost = if (r.missing == 0) "" else std.fmt.bufPrint(&lost_buf, " {d} {s} missing.", .{ r.missing, if (r.missing == 1) "file is" else "files are" }) catch "";
    const stem = std.fs.path.stem(path);
    const name = stem[0..@min(stem.len, 60)];
    if (r.copied == 0) return std.fmt.bufPrint(buf, "{s}{s}", .{ if (r.missing == 0) "All sounds are beside the project already." else "The other sounds are beside the project already.", lost }) catch "";
    return std.fmt.bufPrint(buf, "{d} {s} now in the folder {s}{s}, beside the project.{s}", .{ r.copied, if (r.copied == 1) "sound is" else "sounds are", name, ending, lost }) catch "";
}
