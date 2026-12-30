//! The plug-ins of this computer.
//!
//! The system knows all Audio Units. A CLAP or VST3 bundle has to run before
//! anybody can say what is in it, so a process of its own does that for each of
//! them, and one that crashes or hangs takes nothing else down. What was found
//! is written down, and only bundles that changed are looked at again.
const std = @import("std");
const Plugin = @import("../rack/plugin.zig");
const Project = @import("project.zig");
const Entry = Plugin.Entry;
const Atomic = std.atomic.Value;
const Catalogue = @This();
/// Shared with the threads that wait for the processes.
const heap = std.heap.smp_allocator;
extern fn clock_gettime_nsec_np(clock: c_int) u64;

pub const Setup = struct {
    io: std.Io,
    /// Folders to look through.
    places: []const []const u8,
    /// Where it is written down what is in them.
    file: []const u8,
    /// The program that looks at a bundle, whose path comes behind.
    program: []const []const u8,
    /// Seconds that it may take.
    patience: f32 = 30,
};
/// Before what the program found. Plug-ins may print other things.
pub const marker = "\nSymbiosis found: ";
/// As a file and the output of the program say it.
const Said = struct { id: []const u8, name: []const u8, maker: []const u8, sort: Entry.Sort };
const Kept = struct { path: []const u8, stamp: i64, broken: bool = false, plugins: []const Said = &.{} };
const File = struct { version: u32 = 1, bundles: []const Kept };

/// Without it, only the Audio Units are listed.
setup: ?Setup = null,
/// User choices follow the standard locations, in preference order.
folders: ?std.heap.ArenaAllocator = null,
custom: []const []const u8 = &.{},
/// Discovery scratch is discarded on every new scan. Entries given to
/// the browser live longer, including while an item is being dragged.
arena: ?std.heap.ArenaAllocator = null,
published: ?std.heap.ArenaAllocator = null,
entries: std.HashMapUnmanaged(*const Entry, void, Identity, 80) = .empty,
/// By maker and name. An entry stays where it is as long as the program runs.
all: std.ArrayList(*const Entry) = .empty,
kept: std.ArrayList(Kept) = .empty,
known: bool = false,
work: ?*Work = null,
listing: ?*Listing = null,
cache: std.StringHashMapUnmanaged(Kept) = .empty,
probes: std.ArrayList(Job) = .empty,
/// Chosen folders that could not be opened, such as those of a drive that is
/// not connected. What is known about them is kept for when it returns.
lost: []const []const u8 = &.{},
retry: bool = false,

const Identity = struct {
    pub fn hash(_: Identity, e: *const Entry) u64 {
        var h = std.hash.Wyhash.init(0);
        std.hash.autoHash(&h, e.id);
        h.update(e.path);
        return h.final();
    }
    pub fn eql(_: Identity, a: *const Entry, b: *const Entry) bool {
        return a.id.same(&b.id) and std.mem.eql(u8, a.path, b.path) and a.sort == b.sort and
            std.meta.eql(a.name, b.name) and std.meta.eql(a.maker, b.maker);
    }
};
fn entry(c: *Catalogue, e: *const Entry) !*const Entry {
    if (c.entries.getKey(e)) |known| return known;
    const a = c.published.?.allocator();
    const copy = try a.create(Entry);
    copy.* = e.*;
    copy.path = try a.dupe(u8, e.path);
    try c.entries.put(a, copy, {});
    return copy;
}
/// Keep startup lazy. A user-requested scan also retries previously failed
/// bundles. A change to an open catalogue immediately rebuilds the listing.
pub fn setFolders(c: *Catalogue, alloc: std.mem.Allocator, paths: []const []const u8, rescan: bool) !void {
    var folders = std.heap.ArenaAllocator.init(alloc);
    const extra = blk: {
        errdefer folders.deinit();
        const a = folders.allocator();
        const list = try a.alloc([]const u8, paths.len);
        for (list, paths) |*p, path| p.* = try a.dupe(u8, std.mem.trimEnd(u8, path, "/"));
        break :blk list;
    };
    const refresh = rescan or c.known;
    if (c.work != null) {
        // Save any completed probes, but never let a late reply add an
        // entry from a folder that has since been removed.
        _ = c.tick();
        if (c.work != null and c.kept.items.len > 0) c.write() catch {};
    }
    c.stop();
    if (c.folders) |old| old.deinit();
    c.folders = folders;
    c.custom = extra;
    if (refresh) try c.scan(alloc, rescan);
}
/// Main thread. Takes over what is known, and begins to look at the rest.
pub fn find(c: *Catalogue, alloc: std.mem.Allocator) !void {
    if (c.known) return;
    try c.scan(alloc, false);
}
fn scan(c: *Catalogue, alloc: std.mem.Allocator, retry: bool) !void {
    errdefer c.stop();
    c.known = true;
    c.arena = .init(alloc);
    if (c.published == null) c.published = .init(alloc);
    const a = c.arena.?.allocator();
    var units: std.ArrayList(Entry) = .empty;
    try Plugin.Unit.list(a, &units);
    if (Plugin.Pd.possible) try Plugin.Pd.list(a, &units);
    for (units.items) |*e| try c.all.append(a, try c.entry(e));
    c.sort();
    const setup = c.setup orelse return;
    c.retry = retry;
    if (std.Io.Dir.cwd().readFileAlloc(setup.io, setup.file, a, .limited(16 << 20)) catch null) |text| {
        if (std.json.parseFromSliceLeaky(File, a, text, .{ .ignore_unknown_fields = true }) catch null) |f| {
            for (f.bundles) |b| try c.cache.put(a, b.path, b);
        }
    }
    var bundles = Bundles{ .a = a, .io = setup.io };
    for (setup.places) |p| try bundles.walk(p, 0, null);
    for (bundles.paths.items) |p| try c.accept(.{ .path = p, .stamp = stampOf(setup.io, p, null) });
    c.sort();
    // A chosen folder may lie on a drive that does not answer. The standard
    // ones do not wait for it.
    if (c.custom.len > 0) c.listing = try Listing.start(c.custom, &bundles.seen);
    try c.probe();
}
fn accept(c: *Catalogue, job: Job) !void {
    if (c.cache.get(job.path)) |b| if (b.stamp == job.stamp and !(c.retry and b.broken)) {
        return c.take(b);
    };
    const a = c.arena.?.allocator();
    try c.probes.append(a, .{ .path = try a.dupe(u8, job.path), .stamp = job.stamp });
}
/// Looks at the bundles that are waiting, once the ones before are done.
fn probe(c: *Catalogue) !void {
    if (c.work != null) return;
    const a = c.arena.?.allocator();
    if (c.probes.items.len > 0) {
        c.work = try Work.start(c.setup.?, try c.probes.toOwnedSlice(a));
    } else if (c.listing == null and c.cache.count() != (try c.whole(a)).len) c.write() catch {};
}
/// What belongs in the file: all that was seen, and what was known about
/// folders that nobody could look into yet.
fn whole(c: *const Catalogue, a: std.mem.Allocator) ![]const Kept {
    var out: std.ArrayList(Kept) = .empty;
    try out.appendSlice(a, c.kept.items);
    var seen: std.StringHashMapUnmanaged(void) = .empty;
    defer seen.deinit(a);
    for (c.kept.items) |b| try seen.put(a, b.path, {});
    var it = c.cache.valueIterator();
    while (it.next()) |b| {
        if (seen.contains(b.path) or among(b.path, c.setup.?.places)) continue;
        if (among(b.path, if (c.listing != null) c.custom else c.lost)) try out.append(a, b.*);
    }
    return out.items;
}
fn among(path: []const u8, roots: []const []const u8) bool {
    for (roots) |root| if (under(path, root)) return true;
    return false;
}
fn merge(c: *Catalogue, l: *Listing) !bool {
    if (!l.done.load(.acquire)) {
        const n = l.completed.load(.monotonic);
        defer l.shown = n;
        return n != l.shown;
    }
    if (l.failed) return error.OutOfMemory;
    // Include cached entries only after the background timestamp check.
    const end = @min(l.at + 64, l.jobs.items.len);
    const before = c.kept.items.len;
    for (l.jobs.items[l.at..end]) |job| try c.accept(job);
    if (c.kept.items.len != before) c.sort();
    l.at = end;
    if (end == l.jobs.items.len) {
        const a = c.arena.?.allocator();
        const lost = try a.alloc([]const u8, l.lost.items.len);
        for (lost, l.lost.items) |*to, path| to.* = try a.dupe(u8, path);
        c.lost = lost;
        c.listing = null;
        l.release();
        try c.probe();
    }
    return true;
}
/// Main thread, again and again. True if there is something new to see.
pub fn tick(c: *Catalogue) bool {
    const listed = if (c.listing) |l| c.merge(l) catch {
        c.stop();
        return true;
    } else false;
    const w = c.work orelse return listed;
    const a = c.arena.?.allocator();
    // The threads are asked first, so that nothing is missed.
    const over = w.left.load(.acquire) == 0;
    var next = w.done.swap(null, .acquire);
    const any = next != null;
    while (next) |f| {
        next = f.next;
        c.take(.{ .path = f.job.path, .stamp = f.job.stamp, .broken = f.text == null, .plugins = heard(a, f.text orelse "") }) catch {};
        if (f.text) |t| heap.free(t);
        heap.destroy(f);
    }
    if (any) c.sort();
    if (over) {
        w.end();
        c.work = null;
        c.write() catch {};
        // The listing may have found more in the meantime.
        c.probe() catch {
            c.stop();
        };
    }
    return any or over or listed;
}
/// Completed and total custom folders during discovery, then bundles.
pub fn progress(c: *const Catalogue) ?[2]usize {
    if (c.listing) |l| return .{ l.completed.load(.monotonic), l.roots.len };
    const w = c.work orelse return null;
    return .{ w.jobs.len - w.left.load(.monotonic), w.jobs.len };
}
fn stop(c: *Catalogue) void {
    if (c.listing) |l| {
        l.cancelled.store(true, .release);
        l.release();
        c.listing = null;
    }
    c.cache = .empty;
    c.probes = .empty;
    c.lost = &.{};
    if (c.work) |w| {
        w.stop.store(true, .release);
        w.end();
    }
    if (c.arena) |a| a.deinit();
    c.arena = null;
    c.work = null;
    c.known = false;
    c.all = .empty;
    c.kept = .empty;
}
pub fn deinit(c: *Catalogue) void {
    c.stop();
    if (c.folders) |a| a.deinit();
    if (c.published) |a| a.deinit();
    c.* = .{};
}
fn sort(c: *Catalogue) void {
    std.mem.sort(*const Entry, c.all.items, {}, Entry.before);
}
fn heard(a: std.mem.Allocator, text: []const u8) []const Said {
    const from = std.mem.findLast(u8, text, marker) orelse return &.{};
    const line = std.mem.sliceTo(text[from + marker.len ..], '\n');
    return std.json.parseFromSliceLeaky([]const Said, a, line, .{ .allocate = .alloc_always }) catch &.{};
}
fn take(c: *Catalogue, b: Kept) !void {
    const a = c.arena.?.allocator();
    try c.kept.append(a, b);
    const format = Plugin.Format.of(b.path) orelse return;
    each: for (b.plugins) |x| {
        const e = Entry{ .id = Plugin.Id.parse(format, x.id) orelse continue, .maker = .from(x.maker), .name = .from(x.name), .sort = x.sort, .path = b.path };
        // Many folders have a patch of the same name in them, and each is another one.
        for (c.all.items) |*y| if (y.*.id.same(&e.id) and (format != .pd or std.mem.eql(u8, y.*.path, e.path))) {
            // Whoever holds the old one can keep it.
            if (c.ahead(e.path, y.*.path)) y.* = try c.entry(&e);
            continue :each;
        };
        try c.all.append(a, try c.entry(&e));
    }
}
/// The same plug-in may be there twice. The earlier folder counts, whichever
/// of them was looked at first.
fn ahead(c: *const Catalogue, x: []const u8, y: []const u8) bool {
    roots: for ([_][]const []const u8{ c.setup.?.places, c.custom }) |group| for (group) |p| {
        const mine = under(x, p);
        const theirs = under(y, p);
        if (mine != theirs) return mine;
        if (mine) break :roots;
    };
    return std.mem.order(u8, x, y) == .lt;
}
fn write(c: *Catalogue) !void {
    const setup = c.setup.?;
    const text = try std.json.Stringify.valueAlloc(heap, File{ .bundles = try c.whole(c.arena.?.allocator()) }, .{ .whitespace = .indent_1 });
    defer heap.free(text);
    if (std.fs.path.dirname(setup.file)) |folder| try std.Io.Dir.cwd().createDirPath(setup.io, folder);
    try Project.save(setup.io, heap, setup.file, text);
}
/// What a bundle holds, for the process that looked at it.
pub fn tell(alloc: std.mem.Allocator, all: []const Entry, w: *std.Io.Writer) !void {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const out = try a.alloc(Said, all.len);
    for (out, all) |*x, *e| x.* = .{ .id = try e.id.text(a), .name = e.name.text(), .maker = e.maker.text(), .sort = e.sort };
    try w.writeAll(marker);
    try std.json.Stringify.value(out, .{}, w);
    try w.writeAll("\n");
}
fn under(path: []const u8, parent: []const u8) bool {
    return path.len > parent.len and path[parent.len] == '/' and std.mem.startsWith(u8, path, parent);
}
/// The UI and the walker each own one reference. Cancellation drops the UI
/// reference immediately, even while an external drive is blocking in the OS.
/// The walker never borrows the window's allocator, I/O instance or paths.
const Listing = struct {
    arena: std.heap.ArenaAllocator = .init(heap),
    roots: []const []const u8 = &.{},
    seen: std.StringHashMapUnmanaged(void) = .empty,
    jobs: std.ArrayList(Job) = .empty,
    lost: std.ArrayList([]const u8) = .empty,
    references: Atomic(u8) = .init(2),
    cancelled: Atomic(bool) = .init(false),
    completed: Atomic(usize) = .init(0),
    done: Atomic(bool) = .init(false),
    failed: bool = false,
    shown: usize = 0,
    at: usize = 0,

    fn start(roots: []const []const u8, seen: *const std.StringHashMapUnmanaged(void)) !*Listing {
        const l = try heap.create(Listing);
        errdefer heap.destroy(l);
        l.* = .{};
        errdefer l.arena.deinit();
        const a = l.arena.allocator();
        const paths = try a.alloc([]const u8, roots.len);
        for (paths, roots) |*to, path| to.* = try a.dupe(u8, path);
        l.roots = paths;
        var it = seen.keyIterator();
        while (it.next()) |path| try l.seen.put(a, try a.dupe(u8, path.*), {});
        const thread = try std.Thread.spawn(.{}, run, .{l});
        thread.detach();
        return l;
    }
    fn release(l: *Listing) void {
        if (l.references.fetchSub(1, .acq_rel) == 1) {
            l.arena.deinit();
            heap.destroy(l);
        }
    }
    fn run(l: *Listing) void {
        defer l.release();
        defer l.done.store(true, .release);
        l.discover() catch {
            l.failed = true;
        };
    }
    fn discover(l: *Listing) !void {
        var threaded: std.Io.Threaded = .init_single_threaded;
        const io = threaded.io();
        const a = l.arena.allocator();
        var b = Bundles{ .a = a, .io = io, .seen = l.seen, .cancelled = &l.cancelled };
        for (l.roots, 0..) |path, i| {
            if (l.cancelled.load(.acquire)) return;
            defer l.completed.store(i + 1, .monotonic);
            const root = std.Io.Dir.cwd().realPathFileAlloc(io, path, a) catch {
                try l.lost.append(a, path);
                continue;
            };
            const first = b.paths.items.len;
            try b.walk(path, 0, root);
            for (b.paths.items[first..]) |p| {
                if (l.cancelled.load(.acquire)) return;
                try l.jobs.append(a, .{ .path = p, .stamp = stampOf(io, p, &l.cancelled) });
            }
        }
    }
};
const Bundles = struct {
    a: std.mem.Allocator,
    io: std.Io,
    paths: std.ArrayList([]const u8) = .empty,
    cancelled: ?*const Atomic(bool) = null,
    seen: std.StringHashMapUnmanaged(void) = .empty,

    fn walk(b: *Bundles, path: []const u8, depth: usize, root: ?[]const u8) !void {
        if (depth > 32 or stopped(b.cancelled)) return;
        var dir = std.Io.Dir.cwd().openDir(b.io, path, .{ .iterate = true }) catch return;
        defer dir.close(b.io);
        var it = dir.iterate();
        while (it.next(b.io) catch null) |e| {
            if (stopped(b.cancelled)) return;
            if (e.name.len == 0 or e.name[0] == '.') continue;
            if (Plugin.Format.of(e.name) != null) {
                // A vendor subdirectory and its parent may both be selected.
                // Keep the spelling of the first path for project recall.
                const real = dir.realPathFileAlloc(b.io, e.name, b.a) catch continue;
                if (root) |folder| if (!under(real, folder)) continue;
                if ((try b.seen.getOrPut(b.a, real)).found_existing) continue;
                try b.paths.append(b.a, try std.fs.path.join(b.a, &.{ path, e.name }));
            } else if (e.kind == .directory) {
                if (std.ascii.endsWithIgnoreCase(e.name, ".app") or std.ascii.endsWithIgnoreCase(e.name, ".component")) continue;
                try b.walk(try std.fs.path.join(b.a, &.{ path, e.name }), depth + 1, root);
            }
        }
    }
};
fn stopped(flag: ?*const Atomic(bool)) bool {
    return if (flag) |f| f.load(.acquire) else false;
}
/// Changes whenever a bundle is replaced, as a whole or from inside.
fn stampOf(io: std.Io, path: []const u8, cancel: ?*const Atomic(bool)) i64 {
    var last: i96 = 0;
    var buf: [std.fs.max_path_bytes]u8 = undefined;
    for ([_][]const u8{ "", "/Contents/Info.plist" }) |end| {
        const p = std.fmt.bufPrint(&buf, "{s}{s}", .{ path, end }) catch continue;
        const s = std.Io.Dir.cwd().statFile(io, p, .{}) catch continue;
        last = @max(last, s.mtime.nanoseconds);
    }
    // Updating an executable in place need not change its parent directory.
    if (std.fmt.bufPrint(&buf, "{s}/Contents/MacOS", .{path}) catch null) |p| {
        if (std.Io.Dir.cwd().openDir(io, p, .{ .iterate = true }) catch null) |dir| {
            defer dir.close(io);
            if (dir.stat(io) catch null) |s| last = @max(last, s.mtime.nanoseconds);
            var it = dir.iterate();
            while (it.next(io) catch null) |e| {
                if (stopped(cancel)) break;
                const s = dir.statFile(io, e.name, .{}) catch continue;
                last = @max(last, s.mtime.nanoseconds);
            }
        }
    }
    return @truncate(@divTrunc(last, std.time.ns_per_ms));
}

const Job = struct { path: []const u8, stamp: i64 };
const Found = struct { next: ?*Found = null, job: Job, text: ?[]u8 };
/// Threads that take one bundle after the other.
const Work = struct {
    setup: Setup,
    /// In the catalogue's arena, like all that they point at.
    jobs: []const Job,
    next: Atomic(usize) = .init(0),
    left: Atomic(usize),
    done: Atomic(?*Found) = .init(null),
    stop: Atomic(bool) = .init(false),
    threads: [4]?std.Thread = @splat(null),

    fn start(setup: Setup, jobs: []const Job) !*Work {
        const w = try heap.create(Work);
        w.* = .{ .setup = setup, .jobs = jobs, .left = .init(jobs.len) };
        for (&w.threads, 0..) |*t, i| if (i < jobs.len) {
            t.* = std.Thread.spawn(.{}, run, .{w}) catch break;
        };
        if (w.threads[0] == null) {
            heap.destroy(w);
            return error.OutOfMemory;
        }
        return w;
    }
    fn end(w: *Work) void {
        for (w.threads) |t| if (t) |x| x.join();
        var next = w.done.load(.acquire);
        while (next) |f| {
            next = f.next;
            if (f.text) |t| heap.free(t);
            heap.destroy(f);
        }
        heap.destroy(w);
    }
    fn run(w: *Work) void {
        while (!w.stop.load(.acquire)) {
            const i = w.next.fetchAdd(1, .monotonic);
            if (i >= w.jobs.len) return;
            defer _ = w.left.fetchSub(1, .release);
            const f = heap.create(Found) catch continue;
            f.* = .{ .job = w.jobs[i], .text = (if (Plugin.Format.of(w.jobs[i].path) == .pd) read(w.jobs[i].path) else w.ask(w.jobs[i].path)) catch null };
            f.next = w.done.load(.monotonic);
            while (w.done.cmpxchgWeak(f.next, f, .release, .monotonic)) |now| f.next = now;
        }
    }
    /// A patch is text, which can be read without running anything.
    fn read(path: []const u8) !?[]u8 {
        var arena = std.heap.ArenaAllocator.init(heap);
        defer arena.deinit();
        var all: std.ArrayList(Entry) = .empty;
        try Plugin.Pd.look(arena.allocator(), path, &all);
        var out: std.Io.Writer.Allocating = .init(arena.allocator());
        try tell(arena.allocator(), all.items, &out.writer);
        return try heap.dupe(u8, out.written());
    }
    /// Runs the program, and returns what it said if it had something to say.
    fn ask(w: *Work, path: []const u8) !?[]u8 {
        const io = w.setup.io;
        var argv: [8][]const u8 = undefined;
        const n = w.setup.program.len;
        @memcpy(argv[0..n], w.setup.program);
        argv[n] = path;
        var child = try std.process.spawn(io, .{ .argv = argv[0 .. n + 1], .stdin = .ignore, .stdout = .pipe, .stderr = .ignore });
        // Does nothing once it has ended.
        defer child.kill(io);
        var room: std.Io.File.MultiReader.Buffer(1) = undefined;
        var reader: std.Io.File.MultiReader = undefined;
        reader.init(heap, io, room.toStreams(), &.{child.stdout.?});
        defer reader.deinit();
        const until = clock_gettime_nsec_np(8) + @as(u64, @intFromFloat(w.setup.patience * 1e9));
        while (true) {
            if (w.stop.load(.acquire) or clock_gettime_nsec_np(8) > until) return null;
            reader.fill(4096, .{ .duration = .{ .raw = .fromMilliseconds(100), .clock = .awake } }) catch |e| switch (e) {
                error.EndOfStream => break,
                error.Timeout => continue,
                else => return e,
            };
            if (reader.reader(0).buffered().len > 4 << 20) return null;
        }
        // A bundle may close stdout before it hangs during cleanup. Read
        // the answer and let the deferred kill reap it without waiting.
        const said = reader.reader(0).buffered();
        return if (std.mem.find(u8, said, marker) == null) null else try heap.dupe(u8, said);
    }
};

const expect = std.testing.expect;
const equal = std.testing.expectEqual;
test "bundles are looked at by another process, and only once until they change" {
    const alloc = std.testing.allocator;
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    const base = try std.fmt.allocPrint(alloc, ".zig-cache/tmp/{s}", .{tmp.sub_path});
    defer alloc.free(base);
    for ([_][]const u8{ "one/Good.vst3", "one/Maker/Two.clap", "one/Crash.vst3", "one/Slow.vst3", "one/Mute.clap", "one/Late.vst3", "one/Twin.vst3", "two/Good.vst3", "two/Twin.vst3", "two/no plug-in" }) |x| try tmp.dir.createDirPath(io, x);
    // Stands for the program. It counts how often it runs.
    try tmp.dir.writeFile(io, .{ .sub_path = "look.sh", .data =
        \\echo "$2" >> "$1/log"
        \\case "$2" in
        \\*one/Good*) sleep 0.2; echo "hello from the plug-in"; printf '\nSymbiosis found: [{"id":"000102030405060708090a0b0c0d0e0f","name":"Good","maker":"Zebra","sort":"instrument"}]\n';;
        \\*two/Twin*) sleep 0.2; printf '\nSymbiosis found: [{"id":"aa0102030405060708090a0b0c0d0e0f","name":"Twin","maker":"Zebra","sort":"effect"}]\n';;
        \\*Twin*) printf '\nSymbiosis found: [{"id":"aa0102030405060708090a0b0c0d0e0f","name":"Twin","maker":"Zebra","sort":"effect"}]\n';;
        \\*Good*) echo "hello from the plug-in"; printf '\nSymbiosis found: [{"id":"000102030405060708090a0b0c0d0e0f","name":"Good","maker":"Zebra","sort":"instrument"}]\n';;
        \\*Two*) printf '\nSymbiosis found: [{"id":"org.two.a","name":"B side","maker":"ant","sort":"effect"},{"id":"org.two.b","name":"A side","maker":"Ant","sort":"player"}]\n';;
        \\*Crash*) kill -9 $$;;
        \\*Slow*) sleep 60;;
        \\*Mute*) echo "nothing here";;
        \\*Late*) printf '\nSymbiosis found: [{"id":"ff0102030405060708090a0b0c0d0e0f","name":"Late","maker":"Zebra","sort":"effect"}]\n'; kill -9 $$;;
        \\esac
    });
    var names: [4][]u8 = undefined;
    for (&names, [_][]const u8{ "one", "two", "kept/here.json", "look.sh" }) |*n, x| n.* = try std.fmt.allocPrint(alloc, "{s}/{s}", .{ base, x });
    defer for (names) |n| alloc.free(n);
    const setup = Setup{ .io = io, .places = names[0..2], .file = names[2], .program = &.{ "/bin/sh", names[3], base }, .patience = 1.5 };
    const count = struct {
        fn runs(t: *std.testing.TmpDir) !usize {
            const text = try t.dir.readFileAlloc(io, "log", alloc, .unlimited);
            defer alloc.free(text);
            return std.mem.countScalar(u8, text, '\n');
        }
        fn here(c: *const Catalogue) usize {
            var n: usize = 0;
            for (c.all.items) |e| n += @intFromBool(e.id == .clap or e.id == .vst3);
            return n;
        }
        fn wait(c: *Catalogue) !void {
            const until = clock_gettime_nsec_np(8) + 20 * std.time.ns_per_s;
            while (c.work != null) {
                _ = c.tick();
                try expect(clock_gettime_nsec_np(8) < until);
                try io.sleep(.fromMilliseconds(5), .awake);
            }
        }
    };
    {
        var c = Catalogue{ .setup = setup };
        defer c.deinit();
        try c.find(alloc);
        try equal(9, c.progress().?[1]);
        try count.wait(&c);
        try expect(c.progress() == null);
        try equal(5, count.here(&c));
        try equal(9, try count.runs(&tmp));
        // In the order of the list, whatever the makers' letters look like.
        var last: ?*const Entry = null;
        for (c.all.items) |e| {
            if (last) |l| try expect(!Entry.before({}, e, l));
            last = e;
            // Whichever of the two answers first.
            if (std.mem.eql(u8, e.name.text(), "Twin")) try expect(std.mem.endsWith(u8, e.path, "one/Twin.vst3"));
            if (std.mem.eql(u8, e.name.text(), "Good")) {
                try equal(Entry.Sort.instrument, e.sort);
                try expect(std.mem.endsWith(u8, e.path, "one/Good.vst3"));
                try expect(e.matches("zeb vst3") and !e.matches("zeb clap"));
            }
        }
    }
    // The second time, everything is known, also what does not work.
    try tmp.dir.createDirPath(io, "one/New.vst3");
    {
        var c = Catalogue{ .setup = setup };
        defer c.deinit();
        try c.find(alloc);
        try equal(5, count.here(&c));
        try equal(1, c.progress().?[1]);
        try count.wait(&c);
        try equal(10, try count.runs(&tmp));
    }
    // Quitting does not wait for a plug-in that hangs.
    try tmp.dir.deleteTree(io, "kept");
    {
        var c = Catalogue{ .setup = setup };
        c.setup.?.patience = 60;
        try c.find(alloc);
        try io.sleep(.fromMilliseconds(300), .awake);
        const began = clock_gettime_nsec_np(8);
        c.deinit();
        try expect(clock_gettime_nsec_np(8) - began < 2 * std.time.ns_per_s);
    }
}

test "custom plug-in folders preserve stock roots, deduplicate nested bundles and refresh safely during scans" {
    const io = std.testing.io;
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = std.testing.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    const base = try tmp.dir.realPathFileAlloc(io, ".", a);
    const check = struct {
        fn listed(c: *Catalogue) !void {
            const until = clock_gettime_nsec_np(8) + 10 * std.time.ns_per_s;
            while (c.listing != null) {
                _ = c.tick();
                try expect(clock_gettime_nsec_np(8) < until);
                try io.sleep(.fromMilliseconds(5), .awake);
            }
        }
        fn wait(c: *Catalogue) !void {
            try listed(c);
            const until = clock_gettime_nsec_np(8) + 10 * std.time.ns_per_s;
            while (c.work != null) {
                _ = c.tick();
                try expect(clock_gettime_nsec_np(8) < until);
                try io.sleep(.fromMilliseconds(5), .awake);
            }
        }
        fn named(c: *const Catalogue, name: []const u8) ?*const Entry {
            for (c.all.items) |e| if ((e.id == .clap or e.id == .vst3) and std.mem.eql(u8, e.name.text(), name)) return e;
            return null;
        }
    };
    for ([_][]const u8{
        "stock/Stock.clap",              "Extra FX/Shared.vst3",           "Extra FX-2/Shared.vst3",     "Extra FX/vendor/one/two/three/four/Fresh.CLAP",
        "Extra FX/Hidden.app/Skip.clap", "Extra FX/A.component/Skip.vst3", "Extra FX/.hidden/Skip.vst3", "outside.vst3",
    }) |path| try tmp.dir.createDirPath(io, path);
    try tmp.dir.symLink(io, "../outside.vst3", "Extra FX/Link.vst3", .{ .is_directory = true });
    try tmp.dir.writeFile(io, .{ .sub_path = "look.sh", .data =
        \\case "$1" in
        \\*Slow*) exec sleep 30;;
        \\*Closed*) exec 1>&-; exec sleep 30;;
        \\*Shared*) printf '\nSymbiosis found: [{"id":"aa0102030405060708090a0b0c0d0e0f","name":"Shared","maker":"Test","sort":"effect"}]\n';;
        \\*Stock*) printf '\nSymbiosis found: [{"id":"test.stock","name":"Stock","maker":"Test","sort":"effect"}]\n';;
        \\*Fresh*) printf '\nSymbiosis found: [{"id":"test.fresh","name":"Fresh","maker":"Test","sort":"instrument"}]\n';;
        \\esac
    });
    const stock = try std.fs.path.join(a, &.{ base, "stock" });
    const extra = try std.fs.path.join(a, &.{ base, "Extra FX" });
    const other = try std.fs.path.join(a, &.{ base, "Extra FX-2" });
    const vendor = try std.fs.path.join(a, &.{ extra, "vendor" });
    const setup = Setup{
        .io = io,
        .places = &.{stock},
        .file = try std.fs.path.join(a, &.{ base, "catalogue.json" }),
        .program = &.{ "/bin/sh", try std.fs.path.join(a, &.{ base, "look.sh" }) },
    };
    var c = Catalogue{ .setup = setup };
    defer c.deinit();
    const alloc = std.testing.allocator;
    const copy = try a.dupe(u8, extra);
    try c.setFolders(alloc, &.{ copy, other, vendor, stock }, false);
    @memset(copy, '?');
    try expect(!c.known and c.progress() == null);
    try c.find(alloc);
    try expect(c.listing != null and c.progress() != null);
    // The standard folders are looked at while the chosen ones are listed.
    try expect(c.work != null);
    try check.wait(&c);
    try equal(4, c.kept.items.len);
    const earlier = check.named(&c, "Shared").?;
    try expect(under(earlier.path, extra));
    try expect(check.named(&c, "Fresh") != null and check.named(&c, "Stock") != null);

    // Removing a folder changes the winner even without any new probes.
    try c.setFolders(alloc, &.{other}, true);
    try expect(c.listing != null and check.named(&c, "Stock") != null);
    try check.listed(&c);
    try expect(c.progress() == null);
    try expect(check.named(&c, "Fresh") == null and check.named(&c, "Stock") != null);
    try expect(under(check.named(&c, "Shared").?.path, other));
    try expect(under(earlier.path, extra));
    const text = try tmp.dir.readFileAlloc(io, "catalogue.json", a, .unlimited);
    try expect(std.mem.find(u8, text, "Fresh.CLAP") == null);

    const executable = "Extra FX-2/Shared.vst3/Contents/MacOS/Shared";
    try tmp.dir.createDirPath(io, std.fs.path.dirname(executable).?);
    try tmp.dir.writeFile(io, .{ .sub_path = executable, .data = "1" });
    try c.setFolders(alloc, &.{other}, true);
    try check.wait(&c);
    try io.sleep(.fromMilliseconds(10), .awake);
    try tmp.dir.writeFile(io, .{ .sub_path = executable, .data = "2" });
    try c.setFolders(alloc, &.{other}, true);
    try check.listed(&c);
    try equal(1, c.progress().?[1]);
    try check.wait(&c);

    // No late callback from a discarded scan may repopulate the catalogue.
    try tmp.dir.createDirPath(io, "Extra FX-2/Slow.clap");
    try tmp.dir.createDirPath(io, "Extra FX-2/Closed.clap");
    try c.setFolders(alloc, &.{other}, true);
    try check.listed(&c);
    try equal(2, c.progress().?[1]);
    try io.sleep(.fromMilliseconds(80), .awake);
    const began = clock_gettime_nsec_np(8);
    try c.setFolders(alloc, &.{}, true);
    try expect(clock_gettime_nsec_np(8) - began < 2 * std.time.ns_per_s);
    try expect(c.progress() == null and check.named(&c, "Shared") == null);
    try expect(check.named(&c, "Stock") != null);

    // Rapid preference changes never join the discarded directory walks.
    for (0..4) |_| {
        try c.setFolders(alloc, &.{ extra, vendor, other }, true);
        try expect(c.listing != null);
    }
    try c.setFolders(alloc, &.{}, true);
    try expect(c.progress() == null and check.named(&c, "Shared") == null);
    try c.setFolders(alloc, &.{other}, true); // deinit during a listing
}

test "plug-ins on a drive that is away stay known and are not looked at again when it returns" {
    const io = std.testing.io;
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = std.testing.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    const base = try tmp.dir.realPathFileAlloc(io, ".", a);
    for ([_][]const u8{ "stock/Stock.clap", "Drive/Far.clap", "Drive/Broken.clap" }) |path| try tmp.dir.createDirPath(io, path);
    try tmp.dir.writeFile(io, .{ .sub_path = "look.sh", .data =
        \\echo "$2" >> "$1/log"
        \\case "$2" in
        \\*Stock*) printf '\nSymbiosis found: [{"id":"test.stock","name":"Stock","maker":"Test","sort":"effect"}]\n';;
        \\*Far*) printf '\nSymbiosis found: [{"id":"test.far","name":"Far","maker":"Test","sort":"effect"}]\n';;
        \\esac
    });
    const setup = Setup{
        .io = io,
        .places = &.{try std.fs.path.join(a, &.{ base, "stock" })},
        .file = try std.fs.path.join(a, &.{ base, "catalogue.json" }),
        .program = &.{ "/bin/sh", try std.fs.path.join(a, &.{ base, "look.sh" }), base },
    };
    const drive = try std.fs.path.join(a, &.{ base, "Drive" });
    // There, away, away with something new in the standard folder, and back.
    for ([_]usize{ 3, 3, 4, 4 }, [_]usize{ 2, 1, 1, 2 }, 0..) |runs, listed, round| {
        if (round == 1) try tmp.dir.rename("Drive", tmp.dir, "Away", io);
        if (round == 2) try tmp.dir.createDirPath(io, "stock/Later.clap");
        if (round == 3) try tmp.dir.rename("Away", tmp.dir, "Drive", io);
        var c = Catalogue{ .setup = setup };
        defer c.deinit();
        try c.setFolders(std.testing.allocator, &.{drive}, false);
        try c.find(std.testing.allocator);
        const until = clock_gettime_nsec_np(8) + 20 * std.time.ns_per_s;
        while (c.progress() != null) {
            _ = c.tick();
            try expect(clock_gettime_nsec_np(8) < until);
            try io.sleep(.fromMilliseconds(5), .awake);
        }
        const log = try tmp.dir.readFileAlloc(io, "log", a, .unlimited);
        try equal(runs, std.mem.countScalar(u8, log, '\n'));
        var n: usize = 0;
        for (c.all.items) |e| n += @intFromBool(e.id == .clap or e.id == .vst3);
        try equal(listed, n);
    }
}

test "patches for Pd are found without running anything, and parts of others are left out" {
    if (!Plugin.Pd.possible) return error.SkipZigTest;
    const io = std.testing.io;
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var tmp = std.testing.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    const base = try tmp.dir.realPathFileAlloc(io, ".", a);
    const head = "#N canvas 0 0 450 300 12;\n";
    for ([_][]const u8{ "one/main.pd", "two/main.pd" }) |path| {
        try tmp.dir.createDirPath(io, std.fs.path.dirname(path).?);
        try tmp.dir.writeFile(io, .{ .sub_path = path, .data = head ++ "#X obj 20 20 notein;\n#X obj 20 60 voice;\n#X obj 20 90 dac~;\n" });
    }
    try tmp.dir.writeFile(io, .{ .sub_path = "one/voice.pd", .data = head ++ "#X obj 20 20 inlet;\n#X obj 20 60 outlet~;\n" });
    try tmp.dir.writeFile(io, .{ .sub_path = "one/broken.pd", .data = "nothing of the kind" });
    var c = Catalogue{ .setup = .{ .io = io, .places = &.{base}, .file = try std.fs.path.join(a, &.{ base, "catalogue.json" }), .program = &.{"/usr/bin/false"} } };
    defer c.deinit();
    // The second time from what was written down.
    for (0..2) |round| {
        try c.setFolders(std.testing.allocator, &.{}, true);
        const until = clock_gettime_nsec_np(8) + 10 * std.time.ns_per_s;
        while (c.progress() != null) {
            _ = c.tick();
            try expect(clock_gettime_nsec_np(8) < until);
            try io.sleep(.fromMilliseconds(2), .awake);
        }
        var own: usize = 0;
        var found: usize = 0;
        for (c.all.items) |e| if (e.id == .pd) {
            if (std.mem.startsWith(u8, e.path, Plugin.Pd.own)) {
                own += 1;
                continue;
            }
            found += 1;
            try std.testing.expectEqualStrings("main", e.name.text());
            try equal(Entry.Sort.instrument, e.sort);
        };
        try equal(Plugin.Pd.starters.len, own);
        // Two of the same name are two patches.
        try equal(2, found);
        if (round == 1) try equal(4, c.cache.count());
    }
}
