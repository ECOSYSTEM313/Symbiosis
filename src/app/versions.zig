//! The versions of the open song: when one is kept, and what somebody does with
//! them. An earlier one can stand in the place of the song for a while, which
//! waits meanwhile and comes back as it was. Or it takes that place for good,
//! which is one step of the undo history. Main thread only.
const std = @import("std");
const Session = @import("session.zig");
const Project = @import("project.zig");
const Archive = @import("archive.zig");
const Label = @import("../rack/label.zig");
const Lifeline = @import("lifeline.zig");
const Remote = @import("remote.zig");
const Entry = Archive.Entry;
const Job = Archive.Job;
const Place = Archive.Place;
const Stamp = Archive.Stamp;
const Dir = std.Io.Dir;
const Versions = @This();

/// Minutes of work after which one is kept. 0 is never.
pub const intervals = [_]u32{ 0, 1, 2, 5, 10, 15, 30, 60 };
/// How many of those that come by themselves may stay. With 0 none do, not even
/// what Save writes over.
pub const amounts = [_]u32{ 0, 5, 10, 20, 50, 100, 200 };
/// What the folder is called for songs without a file.
const nameless = "Untitled";
/// What can be done with the chosen version, or in the case of `keep` with what
/// is on the screen.
pub const Deed = enum { keep, look, restore, older, newer };

/// Without it, and without a folder, nothing is kept.
io: ?std.Io = null,
alloc: std.mem.Allocator = undefined,
/// Where the settings are, and the folder for songs that have no file yet.
settings: []const u8 = "",
home: []const u8 = "",
every: u32 = 5,
most: u32 = 20,
/// The file of the song, and the folder of its versions.
place: Place = .{ .folder = "", .title = nameless },
/// The last list, and what the thread does next.
shelf: ?*Job = null,
job: ?*Job = null,
queue: std.ArrayList(*Job) = .empty,
/// Those that this song has without having a file. They go along with it.
own: std.ArrayList([]u8) = .empty,
/// The song as it is in its file, and in what was kept last: two numbers that
/// are the same if nothing has changed.
saved: u64 = 0,
known: u64 = 0,
/// When the file was written. If that is no longer true, somebody else was there.
written: ?i128 = null,
/// When the song changed for the first time after that, in seconds.
since: ?i64 = null,
/// How often the song had changed when somebody last looked after that.
seen: u64 = 0,
/// Why something was not kept, until somebody has said so.
trouble: ?anyerror = null,
/// The file of the one that is chosen in the list. Without it, it is the newest.
choice: []u8 = &.{},
/// The song, while an earlier version stands in its place, and the file of that.
waiting: ?*Session = null,
shown: []u8 = &.{},
/// How often that had changed when it was kept last, and whether that was
/// necessary with the one before.
safe: u64 = 0,
rescued: bool = false,
/// The last state of the song, seconds behind what somebody does.
lifeline: Lifeline = .{},
/// Seconds since 1970, if not those of the computer.
clock: ?i64 = null,

/// So many seconds somebody may hold something or type, and then a version comes anyway.
const patience = 60;

const File = struct { symbiosis: u32 = 1, every: u32 = 5, keep: u32 = 20 };
/// From now on versions are kept.
pub fn setup(v: *Versions, io: std.Io, alloc: std.mem.Allocator, home: []const u8, settings: []const u8) void {
    v.io = io;
    v.alloc = alloc;
    v.home = home;
    v.settings = settings;
    const text = Dir.cwd().readFileAlloc(io, settings, alloc, .limited(1 << 16)) catch return;
    defer alloc.free(text);
    const parsed = std.json.parseFromSlice(File, alloc, text, .{ .ignore_unknown_fields = true }) catch return;
    defer parsed.deinit();
    v.every = nearest(&intervals, parsed.value.every);
    v.most = nearest(&amounts, parsed.value.keep);
}
fn nearest(all: []const u32, want: u32) u32 {
    var best = all[0];
    for (all) |x| if (@max(x, want) - @min(x, want) < @max(best, want) - @min(best, want)) {
        best = x;
    };
    return best;
}
/// Another value for one of the settings, which is remembered. Nothing goes at
/// once: that waits until the next version comes.
pub fn turn(v: *Versions, what: enum { every, most }, by: i32) void {
    const all: []const u32, const at = switch (what) {
        .every => .{ &intervals, &v.every },
        .most => .{ &amounts, &v.most },
    };
    const now: i32 = @intCast(std.mem.findScalar(u32, all, at.*).?);
    at.* = all[@intCast(std.math.clamp(now + by, 0, @as(i32, @intCast(all.len)) - 1))];
    v.note() catch {};
}
fn note(v: *const Versions) !void {
    const io = v.io orelse return;
    if (v.settings.len == 0) return;
    var arena = std.heap.ArenaAllocator.init(v.alloc);
    defer arena.deinit();
    const a = arena.allocator();
    if (std.fs.path.dirname(v.settings)) |folder| try Dir.cwd().createDirPath(io, folder);
    try Project.save(io, a, v.settings, try std.json.Stringify.valueAlloc(a, File{ .every = v.every, .keep = v.most }, .{ .whitespace = .indent_1 }));
}
/// The session has to be there still.
pub fn deinit(v: *Versions) void {
    if (v.io == null) return;
    v.finish();
    v.lifeline.drop();
    if (v.shelf) |x| x.destroy();
    v.queue.deinit(v.alloc);
    v.disown();
    v.own.deinit(v.alloc);
    if (v.waiting) |x| x.destroy();
    v.alloc.free(v.shown);
    v.alloc.free(v.choice);
    v.clear();
    v.* = .{};
}
fn disown(v: *Versions) void {
    for (v.own.items) |x| v.alloc.free(x);
    v.own.clearRetainingCapacity();
}
fn clear(v: *Versions) void {
    if (v.place.folder.len == 0) return;
    v.alloc.free(v.place.folder);
    v.alloc.free(v.place.title);
    v.alloc.free(v.place.file);
    v.place = .{ .folder = "", .title = nameless };
}
/// Where the versions of a file are, or those of a song that has none.
fn placeOf(v: *const Versions, file: []const u8) !Place {
    if (file.len == 0 and v.home.len == 0) return error.NoPlace;
    const title = if (file.len > 0) std.fs.path.stem(file) else nameless;
    const folder = try std.fmt.allocPrint(v.alloc, "{s}/{s}{s}", .{ if (file.len > 0) std.fs.path.dirname(file) orelse "." else v.home, title, Project.versions });
    errdefer v.alloc.free(folder);
    const name = try v.alloc.dupe(u8, title);
    errdefer v.alloc.free(name);
    return .{ .folder = folder, .title = name, .file = try v.alloc.dupe(u8, file) };
}
pub fn seconds(v: *const Versions) i64 {
    return v.clock orelse std.Io.Timestamp.now(v.io orelse return 0, .real).toSeconds();
}

/// Another song is open, and this is its file, if it has one.
pub fn begin(v: *Versions, s: *const Session, file: []const u8) !void {
    std.debug.assert(v.waiting == null);
    // What is still written belongs to the one before.
    v.finish();
    v.lifeline.drop();
    v.known = try Project.essence(s.engine.alloc, s);
    v.saved = v.known;
    v.since = null;
    v.seen = s.history.count;
    if (v.io == null) return;
    v.choose(null) catch unreachable;
    v.disown();
    v.clear();
    v.place = v.placeOf(file) catch |e| return if (e == error.NoPlace) {} else e;
    v.written = v.timeOf(v.place.file);
    if (v.shelf) |x| x.destroy();
    v.shelf = null;
    try v.refresh();
}
fn timeOf(v: *const Versions, file: []const u8) ?i128 {
    if (file.len == 0) return null;
    return (Dir.cwd().statFile(v.io.?, file, .{}) catch return null).mtime.nanoseconds;
}
/// The newest version, if it is newer than the file. After a sudden end it has to
/// be from after some moment as well, and then those that were kept by hand count
/// like the others.
fn ahead(all: []const Entry, after: ?i64) ?*const Entry {
    for (all) |*e| switch (e.kind) {
        .file, .saved => return null,
        .kept => if (after != null) return if (isSince(e, after.?)) e else null,
        .timed => return if (after == null or isSince(e, after.?)) e else null,
    };
    return null;
}
fn isSince(e: *const Entry, moment: i64) bool {
    return e.stamp.count() >= Stamp.at(moment).count();
}
/// What somebody has not saved, if the open song has a version of that.
pub fn unsaved(v: *const Versions) ?*const Entry {
    return ahead(v.entries(), null);
}
/// The same for a song that is not open, and that nobody could save any more from
/// this moment on.
pub fn lost(v: *const Versions, file: []const u8, moment: i64) !?Stamp {
    if (v.io == null) return null;
    const place = try v.placeOf(file);
    defer {
        v.alloc.free(place.folder);
        v.alloc.free(place.title);
        v.alloc.free(place.file);
    }
    const j = try v.prepare(place);
    defer j.destroy();
    j.run();
    return (ahead(j.entries, moment) orelse return null).stamp;
}
/// What the last start has left behind of a song becomes a version, unless the song was
/// saved after that. `astray` if the folder of the song is gone, and it lies with those
/// that have no name.
pub fn adopt(v: *Versions, file: []const u8, moment: i64) !enum { none, kept, astray } {
    const io = v.io orelse return .none;
    const from = v.lifeline.path;
    if (from.len == 0) return .none;
    const dir = Dir.cwd();
    const last = (dir.statFile(io, from, .{}) catch return .none).mtime;
    const saved = if (file.len > 0) v.timeOf(file) else null;
    if (last.toSeconds() < moment or saved != null and saved.? >= last.nanoseconds) {
        dir.deleteFile(io, from) catch {};
        return .none;
    }
    // A disk that is not there must not get a folder where it would be.
    const home = file.len == 0 or if (std.fs.path.dirname(file)) |folder| if (dir.access(io, folder, .{})) |_| true else |_| false else true;
    if (home) if (v.shelve(from, file, last.toSeconds())) |_| return .kept else |e| if (file.len == 0) return e;
    try v.shelve(from, "", last.toSeconds());
    return .astray;
}
fn shelve(v: *const Versions, from: []const u8, file: []const u8, moment: i64) !void {
    const io = v.io.?;
    const dir = Dir.cwd();
    const place = try v.placeOf(file);
    defer {
        v.alloc.free(place.folder);
        v.alloc.free(place.title);
        v.alloc.free(place.file);
    }
    try dir.createDirPath(io, place.folder);
    const to = try Archive.free(io, v.alloc, &place, .at(moment), .timed, "");
    defer v.alloc.free(to);
    try Archive.moveFile(io, v.alloc, from, to);
}
/// Goes on with it. The song has to be open.
pub fn recover(v: *Versions, s: *Session, moment: i64) !void {
    v.finish();
    const e = ahead(v.entries(), moment) orelse return error.NoVersion;
    // They are all from this song, and go where it goes.
    if (v.place.file.len == 0) for (v.entries()) |*x| if (isSince(x, moment)) {
        const name = try v.alloc.dupe(u8, x.file);
        errdefer v.alloc.free(name);
        try v.own.append(v.alloc, name);
    };
    try v.look(s, e);
    try v.restore(s);
}
/// Whether there is anything in the song that its file does not have.
pub fn dirty(v: *const Versions, s: *const Session) !bool {
    return try Project.essence(s.engine.alloc, s) != v.saved;
}
/// Writes the song to a file, which is its own from now on. What was in there
/// before becomes a version, unless it is the same.
pub fn save(v: *Versions, s: *const Session, file: []const u8) !void {
    std.debug.assert(v.waiting == null);
    const io = v.io orelse return error.NoPlace;
    const alloc = s.engine.alloc;
    var draft = try Project.Draft.init(alloc, s);
    defer draft.deinit();
    const text = try draft.text(alloc);
    defer alloc.free(text);
    const now = try draft.essence(alloc);
    const place = try v.placeOf(file);
    var taken = false;
    defer if (!taken) {
        v.alloc.free(place.folder);
        v.alloc.free(place.title);
        v.alloc.free(place.file);
    };
    var old = Project.Old{ .to = "" };
    defer v.alloc.free(old.to);
    if (v.most > 0) if (Dir.cwd().statFile(io, file, .{})) |x| {
        const same = now == v.saved and x.mtime.nanoseconds == v.written and std.mem.eql(u8, file, v.place.file);
        // The song is saved even if this goes wrong.
        if (!same) {
            Dir.cwd().createDirPath(io, place.folder) catch |e| {
                v.trouble = e;
            };
            old.to = Archive.free(io, v.alloc, &place, .at(x.mtime.toSeconds()), .saved, "") catch "";
        }
    } else |_| {};
    try Project.replace(io, alloc, file, text, if (old.to.len > 0) &old else null);
    if (old.trouble) |e| v.trouble = e;
    v.saved = now;
    v.known = now;
    v.since = null;
    v.seen = s.history.count;
    v.lifeline.drop();
    // Its versions go where the song goes, if they were nowhere until now.
    if (v.place.file.len == 0 and v.place.folder.len > 0) {
        v.finish();
        if (v.own.items.len > 0) {
            const j = try v.prepare(place);
            errdefer j.destroy();
            const a = j.arena.allocator();
            const files = try a.alloc([]const u8, v.own.items.len);
            for (files, v.own.items) |*to, x| to.* = try a.dupe(u8, x);
            j.what = .{ .move = .{ .from = try v.place.copy(a), .files = files } };
            try v.add(j);
        }
    }
    v.disown();
    v.clear();
    v.place = place;
    taken = true;
    v.written = v.timeOf(file);
    const j = try v.prepare(place);
    // Who wants none any more keeps those that are there.
    if (v.most > 0) j.most = v.most;
    errdefer j.destroy();
    try v.add(j);
}

/// Somebody has changed the song.
pub fn touch(v: *Versions) void {
    if (v.waiting != null) return;
    if (v.since == null) v.since = v.seconds();
    v.lifeline.touch(v.seconds());
}
/// A take is over, and nobody can play it again.
pub fn hurry(v: *Versions) void {
    if (v.waiting == null) v.lifeline.hurry(v.seconds());
}
/// Called again and again. `busy` while somebody holds something or types, for
/// that is a bad time, but not for long. True if there is something new to see.
pub fn tick(v: *Versions, s: *Session, busy: bool) bool {
    if (v.io == null) return false;
    var news = false;
    if (v.job) |j| if (j.over.load(.acquire)) {
        v.take(j);
        news = true;
    };
    v.next();
    // Every gesture that changes something counts one up.
    if (v.waiting == null and s.history.count != v.seen) {
        v.seen = s.history.count;
        v.touch();
    }
    const now = v.seconds();
    // Notes that are played grow into clips, and count only once they are over.
    if (v.waiting == null and records(s)) v.lifeline.touch(now);
    if (!busy) v.lifeline.tick(v.waiting orelse s, v.saved, now, s.engine.playing.load(.monotonic));
    // Somebody has set the clock back.
    if (v.since) |x| if (x > now) {
        v.since = now;
    };
    const since = v.since orelse return news;
    const late = now - since - 60 * v.every;
    if (v.every == 0 or late < 0 or busy and late < patience) return news;
    v.snapshot(v.waiting orelse s) catch |e| {
        v.trouble = e;
        v.again();
    };
    return news;
}
/// It did not work, and is tried once more in a minute, however long the others wait.
fn again(v: *Versions) void {
    v.since = v.seconds() - 60 * (@as(i64, @max(1, v.every)) - 1);
}
/// The seconds until the next one comes, if one is to come.
pub fn soon(v: *const Versions) ?i64 {
    if (v.every == 0 or v.most == 0) return null;
    return @max(0, (v.since orelse return null) + 60 * v.every - v.seconds());
}
/// Keeps a song as it is now, unless that was done already.
pub fn snapshot(v: *Versions, s: *const Session) !void {
    v.since = null;
    if (v.most == 0 or v.place.folder.len == 0) return;
    var draft = try Project.Draft.init(Job.heap, s);
    const now = draft.essence(Job.heap) catch |e| {
        draft.deinit();
        return e;
    };
    if (now == v.known) return draft.deinit();
    try v.write(draft, .timed, "");
    v.known = now;
}
/// Keeps what is on the screen under a name. Without one it gets a number.
pub fn keep(v: *Versions, s: *const Session, name: Label) !void {
    if (v.place.folder.len == 0) return error.NoPlace;
    var label = Archive.tidy(name);
    if (label.len == 0) {
        var n: u32 = 1;
        for (v.entries()) |*e| if (std.mem.startsWith(u8, e.label, numbered)) {
            n = @max(n, 1 +| (std.fmt.parseInt(u32, e.label[numbered.len..], 10) catch 0));
        };
        var buf: [32]u8 = undefined;
        label = .from(std.fmt.bufPrint(&buf, "{s}{d}", .{ numbered, n }) catch unreachable);
    }
    const now = try Project.essence(s.engine.alloc, s);
    try v.write(try .init(Job.heap, s), .kept, label.text());
    if (v.waiting != null) {
        v.safe = s.history.count;
        return;
    }
    v.known = now;
    v.since = null;
    v.seen = s.history.count;
}
const numbered = "Version ";
/// The draft is gone afterwards in any case.
fn write(v: *Versions, draft: Project.Draft, kind: Archive.Kind, label: []const u8) !void {
    var d = draft;
    const j = v.prepare(v.place) catch |e| {
        d.deinit();
        return e;
    };
    j.what = .{ .write = .{ .draft = d, .kind = kind } };
    errdefer j.destroy();
    j.what.write.label = try j.arena.allocator().dupe(u8, label);
    if (kind.automatic()) j.most = v.most;
    try v.add(j);
}
fn prepare(v: *const Versions, place: Place) !*Job {
    return Job.create(v.io.?, place, .at(v.seconds()));
}
fn add(v: *Versions, j: *Job) !void {
    try v.queue.append(v.alloc, j);
    v.next();
}
/// Looks what is in the folder now.
pub fn refresh(v: *Versions) !void {
    if (v.io == null or v.place.folder.len == 0) return;
    const j = try v.prepare(v.place);
    errdefer j.destroy();
    try v.add(j);
}
fn next(v: *Versions) void {
    if (v.job != null or v.queue.items.len == 0) return;
    v.job = v.queue.orderedRemove(0);
    v.job.?.start();
}
/// Takes over what the thread has done.
fn take(v: *Versions, j: *Job) void {
    v.job = null;
    if (j.trouble) |e| {
        v.trouble = e;
        // It is not there, so the next one has to come even if nothing changes.
        if (j.what == .write) {
            v.known = 0;
            v.again();
        }
    }
    if (!std.mem.eql(u8, j.place.folder, v.place.folder)) return j.destroy();
    if (j.made.len > 0 and v.place.file.len == 0) {
        if (v.alloc.dupe(u8, j.made)) |x| v.own.append(v.alloc, x) catch v.alloc.free(x) else |_| {}
    }
    // Where the chosen one was, if it is gone now.
    const at = for (v.entries(), 0..) |*e, i| {
        if (std.mem.eql(u8, e.file, v.choice)) break i;
    } else null;
    if (v.shelf) |x| x.destroy();
    v.shelf = j;
    if (v.choice.len == 0 or v.find(v.choice) != null) return;
    v.choose(if (at != null and at.? < j.entries.len) &j.entries[at.?] else null) catch {};
}
/// Waits until everything is done.
pub fn finish(v: *Versions) void {
    while (true) {
        const j = v.job orelse return;
        if (j.thread) |t| t.join();
        j.thread = null;
        v.take(j);
        v.next();
    }
}
/// The newest one comes first.
pub fn entries(v: *const Versions) []const Entry {
    return if (v.shelf) |x| x.entries else &.{};
}

/// Where all of them are, for whoever wants to know what is in them.
pub fn paths(v: *Versions, a: std.mem.Allocator) ![]const []const u8 {
    v.finish();
    const all = try a.alloc([]const u8, v.entries().len);
    for (all, v.entries()) |*x, *e| x.* = try v.place.pathOf(a, e);
    return all;
}
/// The files of the versions that belong to this song. One without a file shares its
/// folder with others that have none, and only its own are named here.
pub fn mine(v: *Versions, a: std.mem.Allocator) ![]const []const u8 {
    v.finish();
    var all: std.ArrayList([]const u8) = .empty;
    if (v.place.file.len == 0) {
        for (v.own.items) |x| try all.append(a, try std.fs.path.join(a, &.{ v.place.folder, x }));
    } else for (v.entries()) |*e| if (e.kind != .file) try all.append(a, try v.place.pathOf(a, e));
    return all.items;
}
fn find(v: *const Versions, file: []const u8) ?usize {
    for (v.entries(), 0..) |*e, i| if (std.mem.eql(u8, e.file, file)) return i;
    return null;
}
/// Its place in the list, if there is anything in it.
pub fn index(v: *const Versions) ?usize {
    return v.find(v.choice) orelse if (v.entries().len > 0) 0 else null;
}
pub fn chosen(v: *const Versions) ?*const Entry {
    return &v.entries()[v.index() orelse return null];
}
pub fn choose(v: *Versions, e: ?*const Entry) !void {
    if (e) |x| return v.swap(&v.choice, x.file);
    v.alloc.free(v.choice);
    v.choice = &.{};
}
/// Whether this one is on the screen.
pub fn shows(v: *const Versions, e: *const Entry) bool {
    return v.waiting != null and std.mem.eql(u8, v.shown, e.file);
}
/// Whoever looks at one goes straight on to the next one.
pub fn act(v: *Versions, s: *Session, deed: Deed) !void {
    if (deed == .keep) return v.keep(s, .{});
    const i = v.index() orelse return error.NoVersion;
    const e = &v.entries()[i];
    switch (deed) {
        .keep => unreachable,
        .look => try if (v.shows(e)) v.back(s) else v.look(s, e),
        .restore => {
            if (!v.shows(e)) try v.look(s, e);
            try v.restore(s);
        },
        .older, .newer => {
            if (if (deed == .older) i + 1 == v.entries().len else i == 0) return;
            const next_one = &v.entries()[if (deed == .older) i + 1 else i - 1];
            if (v.waiting != null) try v.look(s, next_one);
            try v.choose(next_one);
        },
    }
}

/// Puts an earlier version in the place of the song, which waits. It goes on with
/// the same scenes at the same beat, so that one hears what is different.
pub fn look(v: *Versions, s: *Session, e: *const Entry) !void {
    if (records(s)) return error.Recording;
    const alloc = s.engine.alloc;
    const path = try v.place.pathOf(v.alloc, e);
    defer v.alloc.free(path);
    const name = try v.alloc.dupe(u8, e.file);
    errdefer v.alloc.free(name);
    try calm(s);
    const other = try Project.loadNear(v.io.?, alloc, s.engine.rate, path, v.waiting orelse s);
    errdefer other.destroy();
    _ = try carry(s, other);
    try v.rescue(s);
    try s.stand(other, false);
    if (v.waiting == null) v.waiting = other else other.destroy();
    v.alloc.free(v.shown);
    v.shown = name;
    s.looking = true;
    s.history.mark(s) catch {};
    v.safe = s.history.count;
}
/// The controls of devices that choose between versions do so in all of them.
/// True if there is one more.
fn carry(from: *const Session, to: *Session) !bool {
    var any = false;
    for (from.remote.links.items) |*l| if (l.to == .version and to.remote.find(l.to) == null and to.remote.links.items.len < Remote.most) {
        try to.remote.links.append(to.engine.alloc, l.fresh());
        any = true;
    };
    return any;
}
fn records(s: *const Session) bool {
    // What has come to its end only waits until playback has let go of it.
    return s.capture or s.chronicle.on() or s.trail.on() or for (s.recorder.reels.items) |*k| {
        if (!k.left) break true;
    } else false;
}
/// Before another version takes the place of this one, nobody holds a knob, and
/// the history has everything.
fn calm(s: *Session) !void {
    Session.Hands.end(s);
    _ = s.collect();
    try s.history.mark(s);
}
/// What somebody has changed in an earlier version is kept as one more.
fn rescue(v: *Versions, s: *const Session) !void {
    v.rescued = v.waiting != null and s.history.now > 0 and s.history.count != v.safe and v.most > 0;
    if (v.rescued) try v.write(try .init(Job.heap, s), .timed, "");
}
/// Before the song is replaced. An earlier version stays as it is, and what is being
/// recorded has to come to its end first.
pub fn still(v: *const Versions, s: *Session) !void {
    if (v.waiting != null) return error.EarlierVersion;
    if (records(s)) return error.Recording;
    try calm(s);
}
/// The same song, read anew, takes the place of this one, which `still` has made ready.
/// That can be undone. The other one is gone afterwards.
pub fn replace(v: *Versions, s: *Session, other: *Session) !void {
    std.debug.assert(v.waiting == null);
    _ = try carry(s, other);
    try s.stand(other, false);
    // What was the song waits in there, with all that can be undone.
    std.mem.swap(@FieldType(Session, "history"), &s.history, &other.history);
    s.history.mark(s) catch {};
    s.patch.last_id = @max(s.patch.last_id, other.patch.last_id);
    s.last_clip = @max(s.last_clip, other.last_clip);
    other.destroy();
}
/// The song comes back as it was.
pub fn back(v: *Versions, s: *Session) !void {
    const song = v.waiting orelse return;
    if (records(s)) return error.Recording;
    try calm(s);
    try v.rescue(s);
    const more = try carry(s, song);
    try s.stand(song, true);
    song.destroy();
    v.over(s);
    if (more) try s.history.mark(s);
}
/// The project is left. The song comes back even if something is recorded into the
/// version, as far as it is.
pub fn leave(v: *Versions, s: *Session) !void {
    if (v.waiting == null) return;
    if (s.capture) {
        s.capture = false;
        s.arm();
    }
    try v.back(s);
}
fn over(v: *Versions, s: *Session) void {
    s.looking = false;
    v.waiting = null;
    v.alloc.free(v.shown);
    v.shown = &.{};
}
/// The version on the screen is the song from now on. That can be undone.
pub fn restore(v: *Versions, s: *Session) !void {
    const song = v.waiting orelse return;
    if (records(s)) return error.Recording;
    try calm(s);
    // The history ends with the program, and this does not.
    v.snapshot(song) catch |e| {
        v.trouble = e;
    };
    std.mem.swap(@FieldType(Session, "history"), &s.history, &song.history);
    s.history.mark(s) catch |e| {
        std.mem.swap(@FieldType(Session, "history"), &s.history, &song.history);
        return e;
    };
    // New things must not have the numbers of those that can come back.
    s.patch.last_id = @max(s.patch.last_id, song.patch.last_id);
    s.last_clip = @max(s.last_clip, song.last_clip);
    song.destroy();
    v.over(s);
    // It is in the folder already, but the newest one there should be what the song
    // is now.
    v.touch();
}
/// Gives a version a name, and with that it stays for good.
pub fn rename(v: *Versions, e: *const Entry, name: Label) !void {
    if (e.kind == .file) return error.OwnFile;
    const label = Archive.tidy(name);
    if (label.len == 0 or std.mem.eql(u8, label.text(), e.label)) return;
    const io = v.io.?;
    const old = try v.place.pathOf(v.alloc, e);
    defer v.alloc.free(old);
    const new = try Archive.free(io, v.alloc, &v.place, e.stamp, .kept, label.text());
    defer v.alloc.free(new);
    try Dir.cwd().rename(old, Dir.cwd(), new, io);
    const file = std.fs.path.basename(new);
    for ([_]*[]u8{ &v.shown, &v.choice }) |x| if (std.mem.eql(u8, x.*, e.file)) try v.swap(x, file);
    for (v.own.items) |*x| if (std.mem.eql(u8, x.*, e.file)) try v.swap(x, file);
    try v.refresh();
}
fn swap(v: *const Versions, text: *[]u8, for_this: []const u8) !void {
    const new = try v.alloc.dupe(u8, for_this);
    v.alloc.free(text.*);
    text.* = new;
}
