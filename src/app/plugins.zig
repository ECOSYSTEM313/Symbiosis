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
arena: ?std.heap.ArenaAllocator = null,
/// By maker and name. An entry stays where it is as long as the program runs.
all: std.ArrayList(*const Entry) = .empty,
kept: std.ArrayList(Kept) = .empty,
known: bool = false,
work: ?*Work = null,

/// Main thread. Takes over what is known, and begins to look at the rest.
pub fn find(c: *Catalogue, alloc: std.mem.Allocator) !void {
    if (c.known) return;
    c.known = true;
    if (c.arena == null) c.arena = .init(alloc);
    const a = c.arena.?.allocator();
    var units: std.ArrayList(Entry) = .empty;
    try Plugin.Unit.list(a, &units);
    for (units.items) |*e| try c.all.append(a, e);
    c.sort();
    const setup = c.setup orelse return;
    var old: std.StringHashMapUnmanaged(Kept) = .empty;
    if (std.Io.Dir.cwd().readFileAlloc(setup.io, setup.file, a, .limited(16 << 20)) catch null) |text| {
        if (std.json.parseFromSliceLeaky(File, a, text, .{ .ignore_unknown_fields = true }) catch null) |f| {
            for (f.bundles) |b| try old.put(a, b.path, b);
        }
    }
    var paths: std.ArrayList([]const u8) = .empty;
    for (setup.places) |p| try walk(a, setup.io, p, 0, &paths);
    var new: std.ArrayList(Job) = .empty;
    for (paths.items) |p| {
        const stamp = stampOf(setup.io, p);
        if (old.get(p)) |b| if (b.stamp == stamp) {
            try c.take(b);
            continue;
        };
        try new.append(a, .{ .path = p, .stamp = stamp });
    }
    c.sort();
    if (new.items.len > 0) c.work = try Work.start(setup, new.items);
}
/// Main thread, again and again. True if there is something new to see.
pub fn tick(c: *Catalogue) bool {
    const w = c.work orelse return false;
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
    }
    return any or over;
}
/// How many bundles were looked at, and how many there are to look at.
pub fn progress(c: *const Catalogue) ?[2]usize {
    const w = c.work orelse return null;
    return .{ w.jobs.len - w.left.load(.monotonic), w.jobs.len };
}
pub fn deinit(c: *Catalogue) void {
    if (c.work) |w| {
        w.stop.store(true, .release);
        w.end();
    }
    if (c.arena) |a| a.deinit();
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
        const e = try a.create(Entry);
        e.* = .{ .id = Plugin.Id.parse(format, x.id) orelse continue, .maker = .from(x.maker), .name = .from(x.name), .sort = x.sort, .path = b.path };
        for (c.all.items) |*y| if (y.*.id.same(&e.id)) {
            // Whoever holds the old one can keep it.
            if (c.ahead(e.path, y.*.path)) y.* = e;
            continue :each;
        };
        try c.all.append(a, e);
    }
}
/// The same plug-in may be there twice. The earlier folder counts, whichever
/// of them was looked at first.
fn ahead(c: *const Catalogue, x: []const u8, y: []const u8) bool {
    for (c.setup.?.places) |p| {
        const mine = std.mem.startsWith(u8, x, p);
        if (mine != std.mem.startsWith(u8, y, p)) return mine;
    }
    return std.mem.order(u8, x, y) == .lt;
}
fn write(c: *Catalogue) !void {
    const setup = c.setup.?;
    const text = try std.json.Stringify.valueAlloc(heap, File{ .bundles = c.kept.items }, .{ .whitespace = .indent_1 });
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
fn walk(a: std.mem.Allocator, io: std.Io, path: []const u8, depth: usize, out: *std.ArrayList([]const u8)) !void {
    if (depth > 4) return;
    var dir = std.Io.Dir.cwd().openDir(io, path, .{ .iterate = true }) catch return;
    defer dir.close(io);
    var it = dir.iterate();
    while (it.next(io) catch null) |e| {
        if (e.name.len == 0 or e.name[0] == '.') continue;
        const whole = try std.fs.path.join(a, &.{ path, e.name });
        // Some are links to where a developer builds them.
        if (Plugin.Format.of(e.name) != null) try out.append(a, whole) else if (e.kind == .directory) try walk(a, io, whole, depth + 1, out);
    }
}
/// Changes whenever a bundle is replaced, as a whole or from inside.
fn stampOf(io: std.Io, path: []const u8) i64 {
    var last: i96 = 0;
    var buf: [std.fs.max_path_bytes]u8 = undefined;
    for ([_][]const u8{ "", "/Contents/Info.plist", "/Contents/MacOS" }) |end| {
        const p = std.fmt.bufPrint(&buf, "{s}{s}", .{ path, end }) catch continue;
        const s = std.Io.Dir.cwd().statFile(io, p, .{}) catch continue;
        last = @max(last, s.mtime.nanoseconds);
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
            t.* = std.Thread.spawn(.{}, run, .{w}) catch null;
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
            f.* = .{ .job = w.jobs[i], .text = w.ask(w.jobs[i].path) catch null };
            f.next = w.done.load(.monotonic);
            while (w.done.cmpxchgWeak(f.next, f, .release, .monotonic)) |now| f.next = now;
        }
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
            reader.fill(4096, .{ .duration = .{ .raw = .fromMilliseconds(100), .clock = .awake } }) catch |e| switch (e) {
                error.EndOfStream => break,
                error.Timeout => if (w.stop.load(.acquire) or clock_gettime_nsec_np(8) > until) return null,
                else => return e,
            };
            if (reader.reader(0).buffered().len > 4 << 20) return null;
        }
        _ = child.wait(io) catch {};
        // It may have crashed while it cleaned up, after it had said everything.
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
            for (c.all.items) |e| n += @intFromBool(e.id != .unit);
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
