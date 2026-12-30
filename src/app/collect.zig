//! Brings the sounds of a project together in a folder beside it, so that both can
//! go to another computer: every take of every clip, and what the parts of a sound
//! were taken out of. What samplers and drums play is in the project itself. Main
//! thread only.
const std = @import("std");
const Session = @import("session.zig");
const Recorder = @import("recorder.zig");
const Project = @import("project.zig");
const Tape = @import("../rack/module.zig").Tape;
const Dir = std.Io.Dir;

pub const Report = struct {
    copied: usize = 0,
    /// Neither the file nor what was in it is there.
    missing: usize = 0,
    /// How many of the copies only earlier versions need, and what those miss.
    old: usize = 0,
    gone: usize = 0,
};
/// What the folder is called for a project with this name.
pub const ending = Project.sounds;

/// The clips play the copies from now on, and the files stay where they were. What
/// is beside the project already is left alone. `path` is that of the project.
/// `earlier` are the files of its versions. They stay as they are, but what they play
/// comes along, and a list in the folder tells them where it is.
pub fn collect(io: std.Io, alloc: std.mem.Allocator, s: *Session, path: []const u8, earlier: []const []const u8) !Report {
    if (s.recorder.reels.items.len > 0) return error.Recording;
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const home = std.fs.path.dirname(path) orelse ".";
    const folder = try std.fmt.allocPrint(a, "{s}/{s}{s}", .{ home, std.fs.path.stem(path), ending });
    var report = Report{};
    // Where each file has gone, for many clips can have the same. Null if it is lost.
    var known: std.StringHashMapUnmanaged(?[]const u8) = .empty;
    for (try soundsOf(a, s)) |sound| {
        var next: ?*Tape.Sound = sound;
        while (next) |y| : (next = if (y.origin) |o| o.sound else null) {
            const there = isThere(io, y.path);
            if (there and near(home, y.path)) continue;
            const place = try known.getOrPut(a, y.path);
            if (!place.found_existing) {
                place.key_ptr.* = try a.dupe(u8, y.path);
                place.value_ptr.* = null;
                // A song may come from somebody else, and name a file that is no
                // sound. It must not end up in what is sent back.
                if (y.frames.len > 0 or there and isSound(y.path)) {
                    try Dir.cwd().createDirPath(io, folder);
                    place.value_ptr.* = try bring(io, a, folder, y.path, if (there) null else y);
                    report.copied += 1;
                } else report.missing += 1;
            }
            const to = place.value_ptr.* orelse continue;
            const own = try y.alloc.dupe(u8, to);
            y.alloc.free(y.path);
            y.path = own;
        }
    }
    // A collected song on another machine can use this list for every
    // recording in every version. Read and index it once for this pass.
    const copies = try Project.copiesIn(io, a, folder);
    var previous: std.StringHashMapUnmanaged([]const u8) = .empty;
    if (earlier.len > 0) for (copies) |m| try previous.put(a, m.from, m.to);
    for (earlier) |file| {
        // One after another, for each holds the sounds of its samplers.
        var other = std.heap.ArenaAllocator.init(alloc);
        defer other.deinit();
        for (try named(io, other.allocator(), file)) |from| {
            const there = isThere(io, from);
            if (there and near(home, from)) continue;
            const place = try known.getOrPut(a, from);
            if (place.found_existing) continue;
            place.key_ptr.* = try a.dupe(u8, from);
            place.value_ptr.* = null;
            if (previous.get(from)) |to| {
                if (isThere(io, to) and (!there or try alike(io, a, from, to))) continue;
            }
            // If the song comes from another place, its versions find there what was
            // collected before.
            const source = if (there) from else try whereIs(io, a, file, from);
            if (source) |x| if (!near(home, x) and isSound(x)) {
                try Dir.cwd().createDirPath(io, folder);
                place.value_ptr.* = try bring(io, a, folder, try a.dupe(u8, x), null);
                report.copied += 1;
                report.old += 1;
                continue;
            };
            if (source == null and !try found(io, a, home, from)) report.gone += 1;
        }
    }
    try remember(io, a, folder, &known, copies);
    return report;
}
/// Every sound that the song plays. Some of them may be there twice.
fn soundsOf(a: std.mem.Allocator, s: *Session) ![]const *Tape.Sound {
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
    return sounds.items;
}
/// Where the sounds of a song were, for whoever collects them and may have to take
/// that back: a song must not play copies that are thrown away again.
pub const Places = struct {
    arena: std.heap.ArenaAllocator,
    all: std.ArrayList(struct { sound: *Tape.Sound, path: []const u8 }) = .empty,

    pub fn of(alloc: std.mem.Allocator, s: *Session) !Places {
        var p = Places{ .arena = .init(alloc) };
        errdefer p.arena.deinit();
        const a = p.arena.allocator();
        for (try soundsOf(a, s)) |sound| {
            var next: ?*Tape.Sound = sound;
            while (next) |y| : (next = if (y.origin) |o| o.sound else null) {
                try p.all.append(a, .{ .sound = y, .path = try a.dupe(u8, y.path) });
            }
        }
        return p;
    }
    pub fn deinit(p: *Places) void {
        p.arena.deinit();
    }
    /// They are there again. One for which there is no memory stays where it is.
    pub fn restore(p: *const Places) void {
        for (p.all.items) |x| {
            if (std.mem.eql(u8, x.sound.path, x.path)) continue;
            const own = x.sound.alloc.dupe(u8, x.path) catch continue;
            x.sound.alloc.free(x.sound.path);
            x.sound.path = own;
        }
    }
};
/// The sounds that a version names. None if it cannot be read, for then nobody can
/// open it either.
fn named(io: std.Io, a: std.mem.Allocator, file: []const u8) ![]const []const u8 {
    const text = Project.readText(io, a, file) catch |e| return if (e == error.OutOfMemory) e else &.{};
    const f = std.json.parseFromSliceLeaky(Project.File, a, text, .{ .ignore_unknown_fields = true }) catch |e| return if (e == error.OutOfMemory) e else &.{};
    var all: std.StringArrayHashMapUnmanaged(void) = .empty;
    for (f.tracks) |*t| {
        if (t.deck) |d| if (d.path.len > 0) try all.put(a, d.path, {});
        for ([_][]const Project.File.Clip{ t.clips, if (t.line) |l| l.clips else &.{} }) |clips| for (clips) |*c| {
            const x = c.sound orelse continue;
            if (x.takes.len == 0 and x.path.len > 0) try all.put(a, x.path, {});
            for (x.takes) |*y| {
                if (y.path.len > 0) try all.put(a, y.path, {});
                if (y.part) |p| try all.put(a, p.of, {});
            }
        };
    }
    return all.keys();
}
/// Whether an earlier version finds it all the same, as it does when it is opened.
fn found(io: std.Io, a: std.mem.Allocator, home: []const u8, from: []const u8) !bool {
    const name = std.fs.path.basename(from);
    const inside = std.fs.path.basename(std.fs.path.dirname(from) orelse "");
    for ([_][]const u8{ "", inside }) |x| if (isThere(io, try std.fs.path.join(a, &.{ home, x, name }))) return true;
    return false;
}
/// Where a version finds a sound that is not where it says: in the list of what was
/// collected for its song, or beside that song.
fn whereIs(io: std.Io, a: std.mem.Allocator, file: []const u8, from: []const u8) !?[]const u8 {
    const x = @import("archive.zig").origin(file) orelse return null;
    const folder = try std.fmt.allocPrint(a, "{s}/{s}{s}", .{ x.folder, x.title, ending });
    for (try Project.copiesIn(io, a, folder)) |m| if (std.mem.eql(u8, m.from, from) and isThere(io, m.to)) return m.to;
    const name = std.fs.path.basename(from);
    const inside = std.fs.path.basename(std.fs.path.dirname(from) orelse "");
    for ([_][]const u8{ "", inside }) |y| {
        const to = try std.fs.path.join(a, &.{ x.folder, y, name });
        if (isThere(io, to)) return to;
    }
    return null;
}
/// Adds what was copied now to the list of the folder.
fn remember(io: std.Io, a: std.mem.Allocator, folder: []const u8, known: *const std.StringHashMapUnmanaged(?[]const u8), copies: []const Project.Moved) !void {
    var all: std.ArrayList(Project.Moved) = .empty;
    var it = known.iterator();
    while (it.next()) |x| if (x.value_ptr.*) |to| try all.append(a, .{ .from = x.key_ptr.*, .to = to });
    if (all.items.len == 0) return;
    for (copies) |m| if ((known.get(m.from) orelse null) == null) try all.append(a, m);
    try Project.noteCopies(io, a, folder, all.items);
}
/// By its name, one of the kinds of file that can be played.
pub fn isSound(path: []const u8) bool {
    const ending_of = std.fs.path.extension(path);
    if (ending_of.len == 0) return false;
    for (@import("sound.zig").kinds) |k| if (std.ascii.eqlIgnoreCase(ending_of[1..], k)) return true;
    return false;
}
fn isThere(io: std.Io, path: []const u8) bool {
    Dir.cwd().access(io, path, .{}) catch return false;
    return true;
}
/// What a song needs and this computer does not have, in one line to read right after
/// it was opened. Null if everything is there.
pub fn absent(alloc: std.mem.Allocator, s: *const Session, buf: []u8) !?[]const u8 {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const paths = try @import("lost.zig").missing(arena.allocator(), s);
    var plugins: usize = 0;
    var name: []const u8 = "";
    for (s.patch.modules.items) |m| if (m.kind == .plugin and m.state.plugin.core == null) {
        plugins += 1;
        name = m.title();
    };
    const sounds = paths.len;
    if (sounds + plugins == 0) return null;
    var one: [160]u8 = undefined;
    var two: [160]u8 = undefined;
    const files = if (sounds == 0) "" else if (sounds == 1) try std.fmt.bufPrint(&one, "the sound {s}", .{shortened(std.fs.path.basename(paths[0]))}) else try std.fmt.bufPrint(&one, "{d} sounds", .{sounds});
    const others = if (plugins == 0) "" else if (plugins == 1) try std.fmt.bufPrint(&two, "the plug-in {s}", .{shortened(name)}) else try std.fmt.bufPrint(&two, "{d} plug-ins", .{plugins});
    return try std.fmt.bufPrint(buf, "Missing here: {s}{s}{s}. {s} in the song, and nothing is lost.{s}", .{ files, if (sounds > 0 and plugins > 0) " and " else "", others, if (sounds + plugins == 1) "Its place stays" else "Their places stay", if (sounds > 0) " File, Find Missing Sounds looks for them." else "" });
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
/// file is gone, what is in `memory` is written.
fn bring(io: std.Io, a: std.mem.Allocator, folder: []const u8, path: []const u8, memory: ?*const Tape.Sound) ![]const u8 {
    const base = std.fs.path.stem(path);
    const kind = if (memory == null) std.fs.path.extension(path) else ".wav";
    for (1..100_000) |i| {
        const to = if (i == 1) try std.fmt.allocPrint(a, "{s}/{s}{s}", .{ folder, base, kind }) else try std.fmt.allocPrint(a, "{s}/{s} {d}{s}", .{ folder, base, i, kind });
        (if (memory) |y| Recorder.writeAll(io, to, y.rate, y.frames) else copy(io, a, path, to)) catch |e| {
            if (e != error.PathAlreadyExists) return e;
            // It may be the same one, from the last time.
            if (memory == null and try alike(io, a, path, to)) return to;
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
pub fn alike(io: std.Io, a: std.mem.Allocator, one: []const u8, two: []const u8) !bool {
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
    var lost_buf: [120]u8 = undefined;
    var lost_text = std.Io.Writer.fixed(&lost_buf);
    if (r.missing > 0) lost_text.print(" {d} {s} missing.", .{ r.missing, if (r.missing == 1) "file is" else "files are" }) catch {};
    if (r.gone > 0) lost_text.print(" Earlier versions miss {d} {s}.", .{ r.gone, if (r.gone == 1) "file" else "files" }) catch {};
    const lost = lost_text.buffered();
    var old_buf: [64]u8 = undefined;
    const old = if (r.old == 0) "" else std.fmt.bufPrint(&old_buf, " {d} only for earlier versions.", .{r.old}) catch "";
    const stem = std.fs.path.stem(path);
    const name = stem[0..@min(stem.len, 60)];
    if (r.copied == 0) return std.fmt.bufPrint(buf, "{s}{s}", .{ if (r.missing + r.gone == 0) "All sounds are beside the project already." else "The other sounds are beside the project already.", lost }) catch "";
    return std.fmt.bufPrint(buf, "{d} {s} now in the folder {s}{s}, beside the project.{s}{s}", .{ r.copied, if (r.copied == 1) "sound is" else "sounds are", name, ending, old, lost }) catch "";
}
