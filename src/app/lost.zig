//! Points a song to sounds that have moved. The song keeps the place of every file
//! that is gone, so a folder that holds them, or a single one of them, is enough to
//! find the others too. Nothing on the disk is changed. Main thread only.
const std = @import("std");
const Session = @import("session.zig");
const Project = @import("project.zig");
const Versions = @import("versions.zig");
const Collect = @import("collect.zig");
const Files = @import("sound.zig");
const Tape = @import("../rack/module.zig").Tape;
const Allocator = std.mem.Allocator;
const Dir = std.Io.Dir;
const path = std.fs.path;

pub const Moved = Project.Moved;
pub const Found = struct {
    moved: []const Moved,
    /// Names for which there were several different files that fit equally well.
    doubtful: usize = 0,
};

/// The files that the song names and that were not there when it was opened, each of
/// them once, also those that something was only taken out of.
pub fn missing(a: Allocator, s: *const Session) ![]const []const u8 {
    var all: std.StringArrayHashMapUnmanaged(void) = .empty;
    const note = struct {
        fn f(alloc: Allocator, list: *std.StringArrayHashMapUnmanaged(void), first: ?*const Tape.Sound) !void {
            var next = first;
            while (next) |y| : (next = if (y.origin) |o| o.sound else null) {
                if (y.frames.len == 0 and y.path.len > 0) try list.put(alloc, y.path, {});
            }
        }
    }.f;
    for (s.strips.items) |x| if (x.module.state == .tape) try note(a, &all, x.module.state.tape.sourceOf());
    var clips = Session.Walk{ .s = s };
    while (clips.next()) |c| {
        if (c.body != .sound) continue;
        const comp = &c.body.sound.comp;
        for (comp.takes[0..comp.count]) |*t| try note(a, &all, t.sound);
    }
    return all.keys();
}
pub fn any(alloc: Allocator, s: *const Session) bool {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const all = missing(arena.allocator(), s) catch return true;
    return all.len > 0;
}
/// Names a file in what the mouse can hit. None has the number 0.
pub fn number(file: []const u8) u64 {
    return @max(1, std.hash.Wyhash.hash(0, file));
}

/// Files with one name that are looked at, and how deep and how far a search goes.
const most_alike = 16;
const deepest = 12;
const most_files = 400_000;
const Search = struct {
    a: Allocator,
    io: std.Io,
    /// By the name of the file: where files with it are.
    wanted: std.StringHashMapUnmanaged(std.ArrayList([]const u8)) = .empty,
    left: usize = most_files,

    fn walk(x: *Search, folder: []const u8, depth: usize) !void {
        if (depth > deepest) return;
        var dir = Dir.cwd().openDir(x.io, folder, .{ .iterate = true }) catch return;
        defer dir.close(x.io);
        var it = dir.iterate();
        while (it.next(x.io) catch null) |e| {
            if (e.name.len == 0 or e.name[0] == '.') continue;
            if (x.left == 0) return;
            x.left -= 1;
            if (e.kind == .directory) {
                try x.walk(try path.join(x.a, &.{ folder, e.name }), depth + 1);
            } else if (x.wanted.getPtr(e.name)) |list| if (list.items.len < most_alike) {
                try list.append(x.a, try path.join(x.a, &.{ folder, e.name }));
            };
        }
    }
};
/// Looks through a folder and all that is in it for files with the same names. Of
/// several, the one counts whose folders are called as before.
pub fn search(io: std.Io, a: Allocator, folder: []const u8, gone: []const []const u8) !Found {
    var x = Search{ .a = a, .io = io };
    for (gone) |p| try x.wanted.put(a, path.basename(p), .empty);
    try x.walk(folder, 0);
    var moved: std.ArrayList(Moved) = .empty;
    var doubtful: usize = 0;
    for (gone) |p| {
        var best: []const u8 = "";
        var most: usize = 0;
        var tie = false;
        for (x.wanted.get(path.basename(p)).?.items) |q| {
            if (!Files.readable(q)) continue;
            const n = likeness(p, q);
            if (n > most) {
                best = q;
                most = n;
                tie = false;
                // A copy of the same file is as good.
            } else if (n == most and !try Collect.alike(io, a, best, q)) tie = true;
        }
        if (most == 0) continue;
        if (tie) doubtful += 1 else try moved.append(a, .{ .from = p, .to = best });
    }
    return .{ .moved = moved.items, .doubtful = doubtful };
}
/// How many names at their ends two paths have in common.
fn likeness(one: []const u8, two: []const u8) usize {
    var a = std.mem.splitBackwardsScalar(u8, one, '/');
    var b = std.mem.splitBackwardsScalar(u8, two, '/');
    var n: usize = 0;
    while (a.next()) |x| {
        if (!std.mem.eql(u8, x, b.next() orelse break)) break;
        n += 1;
    }
    return n;
}
/// Somebody has shown where one of them is, whatever it is called now. The others that
/// were near it may have gone the same way.
pub fn beside(a: Allocator, from: []const u8, to: []const u8, gone: []const []const u8) !Found {
    if (!Files.readable(to)) return error.NotASound;
    var moved: std.ArrayList(Moved) = .empty;
    try moved.append(a, .{ .from = from, .to = to });
    var old = path.dirname(from) orelse "";
    var new = path.dirname(to) orelse "";
    while (old.len > 1 and new.len > 1 and std.mem.eql(u8, path.basename(old), path.basename(new))) {
        old = path.dirname(old) orelse "";
        new = path.dirname(new) orelse "";
    }
    for (gone) |p| {
        if (std.mem.eql(u8, p, from)) continue;
        const rest = std.mem.cutPrefix(u8, p, old) orelse continue;
        if (rest.len == 0 or rest[0] != '/' and !std.mem.endsWith(u8, old, "/")) continue;
        const there = try path.join(a, &.{ new, rest });
        if (Files.readable(there)) try moved.append(a, .{ .from = p, .to = there });
    }
    return .{ .moved = moved.items };
}
/// The song is read once more with the new places, and goes on playing. That can be
/// undone. Tells how many are still missing.
pub fn point(alloc: Allocator, v: *Versions, s: *Session, moved: []const Moved) !usize {
    try v.still(s);
    const text = try Project.write(alloc, s);
    defer alloc.free(text);
    {
        const fresh = try Project.readMoved(alloc, s, text, moved);
        errdefer fresh.destroy();
        try v.replace(s, fresh);
    }
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    return (try missing(arena.allocator(), s)).len;
}
test {
    _ = @import("lost_tests.zig");
}
