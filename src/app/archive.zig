//! The folder with the earlier versions of a project. Each is a whole project
//! file, called after the project and the time that it is from. They come about
//! by themselves while somebody works, from the files that Save writes over, or
//! by hand with a name of their own. A thread adds to the folder, throws out what
//! nobody will miss and says what is there, and the main thread does not wait.
const std = @import("std");
const Project = @import("project.zig");
const Label = @import("../rack/label.zig");
const Atomic = std.atomic.Value;
const Dir = std.Io.Dir;

/// The project's own file is in the list as well.
pub const Kind = enum {
    timed,
    saved,
    kept,
    file,
    /// Those that go again by themselves.
    pub fn automatic(k: Kind) bool {
        return k == .timed or k == .saved;
    }
};
pub const Entry = struct {
    /// The name of the file, and the one that somebody gave it.
    file: []const u8,
    label: []const u8 = "",
    kind: Kind,
    stamp: Stamp,
    size: u64 = 0,
};
/// Where everything is. A song that has no file yet has no `file` either.
pub const Place = struct {
    folder: []const u8,
    title: []const u8,
    file: []const u8 = "",
    pub fn copy(p: Place, a: std.mem.Allocator) !Place {
        return .{ .folder = try a.dupe(u8, p.folder), .title = try a.dupe(u8, p.title), .file = try a.dupe(u8, p.file) };
    }
    /// The whole path. The caller frees it.
    pub fn pathOf(p: Place, a: std.mem.Allocator, e: *const Entry) ![]u8 {
        return if (e.kind == .file) a.dupe(u8, p.file) else std.fs.path.join(a, &.{ p.folder, e.file });
    }
};

/// A moment as the clock on the wall shows it.
pub const Stamp = struct {
    year: u16,
    month: u8,
    day: u8,
    hour: u8,
    minute: u8,
    second: u8,
    const pattern = "0000-00-00 00.00.00";
    pub const long = pattern.len;

    /// From the seconds since 1970, where the computer is now.
    pub fn at(seconds: i64) Stamp {
        var t: Tm = undefined;
        _ = localtime_r(&seconds, &t);
        return .{ .year = @intCast(std.math.clamp(t.year + 1900, 0, 9999)), .month = @intCast(t.month + 1), .day = @intCast(t.day), .hour = @intCast(t.hour), .minute = @intCast(t.minute), .second = @intCast(@min(t.second, 59)) };
    }
    pub fn parse(str: []const u8) ?Stamp {
        if (str.len != long) return null;
        for (str, pattern) |c, like| if (if (like == '0') !std.ascii.isDigit(c) else c != like) return null;
        const n = struct {
            fn f(digits: []const u8) u16 {
                return std.fmt.parseInt(u16, digits, 10) catch unreachable;
            }
        }.f;
        const s = Stamp{ .year = n(str[0..4]), .month = @intCast(n(str[5..7])), .day = @intCast(n(str[8..10])), .hour = @intCast(n(str[11..13])), .minute = @intCast(n(str[14..16])), .second = @intCast(n(str[17..19])) };
        // There are no such days, so nobody has written them.
        return if (s.month > 0 and s.day > 0 and std.meta.eql(s, from(s.count()))) s else null;
    }
    pub fn text(s: Stamp, buf: *[long]u8) []const u8 {
        return std.fmt.bufPrint(buf, "{d:0>4}-{d:0>2}-{d:0>2} {d:0>2}.{d:0>2}.{d:0>2}", .{ s.year, s.month, s.day, s.hour, s.minute, s.second }) catch unreachable;
    }
    /// Days since 1970.
    pub fn date(s: Stamp) i64 {
        const y = @as(i64, s.year) - @intFromBool(s.month <= 2);
        const era = @divFloor(y, 400);
        const of_era = y - era * 400;
        const of_year = @divTrunc(153 * (@as(i64, s.month) + @as(i64, if (s.month > 2) -3 else 9)) + 2, 5) + s.day - 1;
        return era * 146097 + of_era * 365 + @divTrunc(of_era, 4) - @divTrunc(of_era, 100) + of_year - 719468;
    }
    /// Seconds, as if all days had 24 hours. Only what lies between two of them
    /// means something.
    pub fn count(s: Stamp) i64 {
        return s.date() * 86400 + @as(i64, s.hour) * 3600 + @as(i64, s.minute) * 60 + s.second;
    }
    fn from(seconds: i64) Stamp {
        const z = @divFloor(seconds, 86400) + 719468;
        const rest: u32 = @intCast(@mod(seconds, 86400));
        const era = @divFloor(z, 146097);
        const of_era = z - era * 146097;
        const y = @divTrunc(of_era - @divTrunc(of_era, 1460) + @divTrunc(of_era, 36524) - @divTrunc(of_era, 146096), 365);
        const of_year = of_era - (365 * y + @divTrunc(y, 4) - @divTrunc(y, 100));
        const m = @divTrunc(5 * of_year + 2, 153);
        const month = if (m < 10) m + 3 else m - 9;
        return .{ .year = @intCast(std.math.clamp(y + era * 400 + @intFromBool(month <= 2), 0, 9999)), .month = @intCast(month), .day = @intCast(of_year - @divTrunc(153 * m + 2, 5) + 1), .hour = @intCast(rest / 3600), .minute = @intCast(rest / 60 % 60), .second = @intCast(rest % 60) };
    }
};
const Tm = extern struct { second: c_int, minute: c_int, hour: c_int, day: c_int, month: c_int, year: c_int, weekday: c_int, yearday: c_int, summer: c_int, offset: c_long, zone: ?[*:0]const u8 };
extern fn localtime_r(seconds: *const i64, to: *Tm) ?*Tm;

const saved_mark = "(saved)";
/// More than this of a project's name does not go into the names of its versions.
const longest = 120;
pub const room = longest + Stamp.long + Label.room + 16;
/// What the file of a version is called.
pub fn nameOf(buf: *[room]u8, title: []const u8, stamp: Stamp, kind: Kind, label: []const u8) []const u8 {
    var t: [Stamp.long]u8 = undefined;
    const more = switch (kind) {
        .timed, .file => "",
        .saved => saved_mark,
        .kept => label,
    };
    return std.fmt.bufPrint(buf, "{s} {s}{s}{s}.{s}", .{ head(title), stamp.text(&t), if (more.len > 0) " " else "", more, Project.extension }) catch unreachable;
}
/// As much of a name as goes into others.
fn head(title: []const u8) []const u8 {
    var n = @min(title.len, longest);
    while (n > 0 and n < title.len and title[n] & 0xc0 == 0x80) n -= 1;
    return title[0..n];
}
/// The name that the version of a song has once the song is called something else.
/// Whatever does not begin with the name of the song stays as it is.
pub fn renamed(a: std.mem.Allocator, name: []const u8, old: []const u8, new: []const u8) ![]u8 {
    const was = head(old);
    if (!std.mem.startsWith(u8, name, was) or name.len <= was.len or name[was.len] != ' ') return a.dupe(u8, name);
    return std.mem.concat(a, u8, &.{ head(new), name[was.len..] });
}
/// A name that somebody typed, as it can be part of that of a file. What looks
/// like a mark of our own does not stay.
pub fn tidy(label: Label) Label {
    var x = label;
    for (x.bytes[0..x.len]) |*c| if (c.* == '/' or c.* == ':') {
        c.* = '-';
    };
    const text = std.mem.trim(u8, x.text(), " ");
    return .from(if (std.mem.eql(u8, text, saved_mark)) "saved" else text);
}
const About = struct { kind: Kind, stamp: ?Stamp, label: []const u8 };
/// What the name of a file says. Only what looks exactly like one of ours goes
/// again by itself: somebody else may have put the others there.
fn about(name: []const u8, title: []const u8) ?About {
    if (name.len == 0 or name[0] == '.' or !std.mem.endsWith(u8, name, "." ++ Project.extension)) return null;
    const stem = name[0 .. name.len - Project.extension.len - 1];
    // The name of the project can look like a time as well.
    const own = head(title);
    var i = if (std.mem.startsWith(u8, stem, own)) own.len + 1 else 0;
    while (i + Stamp.long <= stem.len) : (i += 1) {
        if (i > 0 and stem[i - 1] != ' ') continue;
        const stamp = Stamp.parse(stem[i..][0..Stamp.long]) orelse continue;
        const rest = stem[i + Stamp.long ..];
        if (rest.len == 0) return .{ .kind = .timed, .stamp = stamp, .label = "" };
        if (rest[0] != ' ') continue;
        if (std.mem.eql(u8, rest[1..], saved_mark)) return .{ .kind = .saved, .stamp = stamp, .label = "" };
        return .{ .kind = .kept, .stamp = stamp, .label = rest[1..] };
    }
    return .{ .kind = .kept, .stamp = null, .label = stem };
}
/// The project that a file is a version of, if it is one.
pub const Origin = struct { folder: []const u8, title: []const u8 };
pub fn origin(path: []const u8) ?Origin {
    const folder = std.fs.path.dirname(path) orelse return null;
    const name = std.fs.path.basename(folder);
    if (!std.mem.endsWith(u8, name, Project.versions)) return null;
    const title = name[0 .. name.len - Project.versions.len];
    // Somebody can have put another project there, or call a folder like that.
    const x = about(std.fs.path.basename(path), title) orelse return null;
    return if (x.stamp == null) null else .{ .folder = std.fs.path.dirname(folder) orelse "", .title = title };
}
/// The next name that no file has yet. Two within one second are a second apart.
/// The caller frees the path.
pub fn free(io: std.Io, a: std.mem.Allocator, place: *const Place, stamp: Stamp, kind: Kind, label: []const u8) ![]u8 {
    var buf: [room]u8 = undefined;
    var s = stamp;
    while (true) : (s = .from(s.count() + 1)) {
        const path = try std.fs.path.join(a, &.{ place.folder, nameOf(&buf, place.title, s, kind, label) });
        Dir.cwd().access(io, path, .{}) catch |e| if (e == error.FileNotFound) return path;
        a.free(path);
        if (s.count() > stamp.count() + 1000) return error.PathAlreadyExists;
    }
}

/// From one disk to another as well. There is never half a file under the new name.
pub fn moveFile(io: std.Io, a: std.mem.Allocator, old: []const u8, new: []const u8) !void {
    const dir = Dir.cwd();
    dir.rename(old, dir, new, io) catch |e| {
        if (e != error.CrossDevice) return e;
        const beside = try std.fmt.allocPrint(a, "{s}.saving", .{new});
        defer a.free(beside);
        errdefer dir.deleteFile(io, beside) catch {};
        try dir.copyFile(old, dir, beside, io, .{});
        try dir.rename(beside, dir, new, io);
        dir.deleteFile(io, old) catch {};
    };
}

/// Which of the automatic ones goes when there are too many. The list has the
/// newest first. It is the one that leaves the smallest gap for its age, so there
/// are many of the last hour, some of today and a few of all the time before.
/// The first and the last always stay.
fn spare(all: []const Entry, now: Stamp) ?usize {
    var best: ?usize = null;
    var least: f64 = 0;
    var newer: ?usize = null;
    for (all, 0..) |*e, i| {
        if (!e.kind.automatic()) continue;
        defer newer = i;
        const before = newer orelse continue;
        const after = for (all[i + 1 ..]) |*x| {
            if (x.kind.automatic()) break x;
        } else break;
        const gap: f64 = @floatFromInt(all[before].stamp.count() - after.stamp.count());
        const age: f64 = @floatFromInt(@max(1, now.count() - e.stamp.count()));
        // Somebody wanted to save it once.
        const worth = gap / age * @as(f64, if (e.kind == .saved) 2 else 1);
        if (best != null and worth > least) continue;
        best = i;
        least = worth;
    }
    return best;
}

/// One thing that the thread does. Everything in it belongs to its arena, also
/// the list that it leaves behind.
pub const Job = struct {
    arena: std.heap.ArenaAllocator = .init(heap),
    io: std.Io,
    place: Place,
    what: What,
    /// How many automatic ones may stay, if any of them may go.
    most: ?u32 = null,
    /// The time when it is done.
    now: Stamp,
    entries: []Entry = &.{},
    /// The name of the file that was written.
    made: []const u8 = "",
    trouble: ?anyerror = null,
    over: Atomic(bool) = .init(false),
    thread: ?std.Thread = null,

    pub const What = union(enum) {
        /// Only looks what is there.
        list,
        write: Write,
        /// A song without a file has one now. Its versions were in this place until
        /// then, under these names.
        move: struct { from: Place, files: []const []const u8 },
    };
    /// The draft can be large. It is made with `heap`, and goes as soon as it is
    /// written.
    pub const Write = struct { draft: ?Project.Draft, kind: Kind, label: []const u8 = "" };
    pub const heap = std.heap.smp_allocator;
    /// The place is copied. What `what` needs belongs to the arena of the job, so
    /// that is set afterwards.
    pub fn create(io: std.Io, place: Place, now: Stamp) !*Job {
        const j = try heap.create(Job);
        errdefer heap.destroy(j);
        j.* = .{ .io = io, .place = undefined, .what = .list, .now = now };
        errdefer j.arena.deinit();
        j.place = try place.copy(j.arena.allocator());
        return j;
    }
    /// The thread has to be over.
    pub fn destroy(j: *Job) void {
        if (j.thread) |t| t.join();
        j.drop();
        j.arena.deinit();
        heap.destroy(j);
    }
    fn drop(j: *Job) void {
        if (j.what != .write) return;
        if (j.what.write.draft) |*d| d.deinit();
        j.what.write.draft = null;
    }
    pub fn start(j: *Job) void {
        // Without a thread it takes its time here.
        j.thread = std.Thread.spawn(.{}, run, .{j}) catch return j.run();
    }
    pub fn run(j: *Job) void {
        j.act() catch |e| {
            j.trouble = e;
        };
        j.list() catch |e| {
            j.trouble = j.trouble orelse e;
        };
        j.over.store(true, .release);
    }
    fn act(j: *Job) !void {
        const a = j.arena.allocator();
        const dir = Dir.cwd();
        switch (j.what) {
            .list => {},
            .write => |w| {
                const text = blk: {
                    defer j.drop();
                    break :blk try w.draft.?.text(heap);
                };
                defer heap.free(text);
                try dir.createDirPath(j.io, j.place.folder);
                const path = try free(j.io, a, &j.place, j.now, w.kind, w.label);
                try Project.save(j.io, a, path, text);
                j.made = std.fs.path.basename(path);
            },
            .move => |m| {
                try dir.createDirPath(j.io, j.place.folder);
                for (m.files) |name| {
                    const x = about(name, m.from.title) orelse continue;
                    const old = try std.fs.path.join(a, &.{ m.from.folder, name });
                    const new = try free(j.io, a, &j.place, x.stamp orelse j.now, x.kind, x.label);
                    // Somebody may have thrown it out, and the project can be on another
                    // disk.
                    moveFile(j.io, a, old, new) catch |e| if (e != error.FileNotFound) return e;
                }
                // Unless there is something else in it.
                dir.deleteDir(j.io, m.from.folder) catch {};
            },
        }
    }
    fn list(j: *Job) !void {
        const a = j.arena.allocator();
        var all: std.ArrayList(Entry) = .empty;
        const cwd = Dir.cwd();
        if (j.place.file.len > 0) if (cwd.statFile(j.io, j.place.file, .{})) |x| {
            try all.append(a, .{ .file = std.fs.path.basename(j.place.file), .kind = .file, .stamp = .at(x.mtime.toSeconds()), .size = x.size });
        } else |_| {};
        defer j.entries = all.items;
        var folder = cwd.openDir(j.io, j.place.folder, .{ .iterate = true }) catch |e| return if (e == error.FileNotFound) {} else e;
        defer folder.close(j.io);
        var it = folder.iterate();
        while (try it.next(j.io)) |f| {
            const x = about(f.name, j.place.title) orelse continue;
            const there = folder.statFile(j.io, f.name, .{}) catch continue;
            if (there.kind != .file) continue;
            const name = try a.dupe(u8, f.name);
            const label = if (std.mem.find(u8, f.name, x.label)) |i| name[i..][0..x.label.len] else "";
            try all.append(a, .{ .file = name, .label = label, .kind = x.kind, .stamp = x.stamp orelse .at(there.mtime.toSeconds()), .size = there.size });
        }
        std.mem.sort(Entry, all.items, {}, struct {
            fn newer(_: void, x: Entry, y: Entry) bool {
                const p = x.stamp.count();
                const q = y.stamp.count();
                return if (p != q) p > q else if (x.kind != y.kind) @backingInt(x.kind) > @backingInt(y.kind) else std.mem.order(u8, x.file, y.file) == .gt;
            }
        }.newer);
        const most = j.most orelse return;
        var many: usize = 0;
        for (all.items) |*e| many += @intFromBool(e.kind.automatic());
        while (many > most) : (many -= 1) {
            const i = spare(all.items, j.now) orelse break;
            folder.deleteFile(j.io, all.items[i].file) catch |e| if (e != error.FileNotFound) return e;
            _ = all.orderedRemove(i);
        }
    }
};

const testing = std.testing;
const expect = testing.expect;
const equal = testing.expectEqual;
const sames = testing.expectEqualStrings;
test "a stamp is the time on the wall, and comes back from the name of a file" {
    var buf: [Stamp.long]u8 = undefined;
    const s = Stamp{ .year = 2026, .month = 12, .day = 24, .hour = 18, .minute = 2, .second = 5 };
    try sames("2026-12-24 18.02.05", s.text(&buf));
    try equal(s, Stamp.parse("2026-12-24 18.02.05").?);
    for ([_][]const u8{ "2026-12-24 18:02:05", "2026-13-24 18.02.05", "2026-02-29 18.02.05", "2026-12-24 24.02.05", "2026-12-24 18.02", "2026-00-10 18.02.05", "" }) |no| try expect(Stamp.parse(no) == null);
    try expect(Stamp.parse("2028-02-29 00.00.00") != null);
    // Every second is one more, over all ends of months and years.
    var random = std.Random.DefaultPrng.init(3);
    for (0..2000) |_| {
        const n = random.random().intRangeAtMost(i64, 0, 4_000_000_000);
        const x = Stamp.from(n);
        try equal(n, x.count());
        try equal(x, Stamp.parse(x.text(&buf)).?);
        // The clock on the wall is at most some hours away from that.
        try expect(@abs(Stamp.at(n).count() - n) <= 15 * 3600);
    }
    try equal(0, (Stamp{ .year = 1970, .month = 1, .day = 1, .hour = 0, .minute = 0, .second = 0 }).count());
}
test "the name of a version says what it is, whatever the project is called" {
    const s = Stamp{ .year = 2026, .month = 1, .day = 2, .hour = 3, .minute = 4, .second = 5 };
    var buf: [room]u8 = undefined;
    const long: []const u8 = std.mem.asBytes(&@as([100][2]u8, @splat("ä".*)));
    for ([_][]const u8{ "Night", "Nachtstück 2", "2025-01-01 10.00.00", "A 2025-01-01 10.00.00", " x ", long }) |title| {
        for ([_]Kind{ .timed, .saved, .kept }, [_][]const u8{ "", "", "First chorus" }) |kind, label| {
            const name = nameOf(&buf, title, s, kind, label);
            try expect(name.len <= 255 and std.unicode.utf8ValidateSlice(name));
            const x = about(name, title).?;
            try equal(kind, x.kind);
            try equal(s, x.stamp.?);
            try sames(label, x.label);
        }
    }
    try sames("Night 2026-01-02 03.04.05 (saved).symbiosis", nameOf(&buf, "Night", s, .saved, ""));
    // The project was called something else before.
    try equal(.timed, about("Day 2026-01-02 03.04.05.symbiosis", "Night").?.kind);
    // What somebody else has put there never goes by itself.
    for ([_][]const u8{ "Night.symbiosis", "Night copy.symbiosis", "Night 2026-01-02 03.04.05 copy.symbiosis", "Night 2026-01-02 03.04.05x.symbiosis", "Night 2026-01-02 03.04.symbiosis" }) |name| try equal(.kept, about(name, "Night").?.kind);
    for ([_][]const u8{ "Night.wav", ".symbiosis", ".hidden.symbiosis", "Night 2026-01-02 03.04.05.symbiosis.saving", "" }) |name| try expect(about(name, "Night") == null);
    try sames("a-b-c", tidy(.from("  a/b:c ")).text());
    const from = origin("/Songs/Night Versions/Night 2026-01-02 03.04.05 First chorus.symbiosis").?;
    try sames("/Songs", from.folder);
    try sames("Night", from.title);
    try sames("", origin("Night Versions/Night 2026-01-02 03.04.05.symbiosis").?.folder);
    for ([_][]const u8{ "/Songs/Night 2026-01-02 03.04.05.symbiosis", "/Songs/Night Versions/Day.symbiosis", "/Mix Versions/Mix.symbiosis", "Night.symbiosis", "" }) |none| try expect(origin(none) == null);
    try sames("saved", tidy(.from("(saved)")).text());
}
test "there are many versions of the last hour and a few of the time before" {
    var all: std.ArrayList(Entry) = .empty;
    defer all.deinit(testing.allocator);
    const start: i64 = 1_800_000_000;
    // Somebody works for three days, eight hours each, and keeps one by hand.
    var now = start;
    for (0..3) |day| for (0..96) |k| {
        now = start + @as(i64, @intCast(day)) * 86400 + @as(i64, @intCast(k)) * 300;
        try all.insert(testing.allocator, 0, .{ .file = "", .kind = if (day == 0 and k == 5) .kept else if (k % 24 == 0) .saved else .timed, .stamp = .from(now) });
        while (true) {
            var many: usize = 0;
            for (all.items) |*e| many += @intFromBool(e.kind.automatic());
            if (many <= 20) break;
            _ = all.orderedRemove(spare(all.items, .from(now)).?);
        }
    };
    try equal(21, all.items.len);
    try equal(start, all.items[all.items.len - 1].stamp.count());
    try equal(now, all.items[0].stamp.count());
    var last_hour: usize = 0;
    var today: usize = 0;
    var kept: usize = 0;
    for (all.items, 0..) |*e, i| {
        const ago = now - e.stamp.count();
        last_hour += @intFromBool(ago <= 3600);
        today += @intFromBool(ago > 3600 and ago <= 8 * 3600);
        kept += @intFromBool(e.kind == .kept);
        if (i > 0) try expect(e.stamp.count() < all.items[i - 1].stamp.count());
    }
    try expect(last_hour >= 4 and today >= 3 and all.items.len - last_hour - today >= 4);
    try equal(1, kept);
    // Two are never too many, and none is not either.
    try expect(spare(all.items[0..1], .from(now)) == null and spare(&.{}, .from(now)) == null);
}
