//! One decoder at a time bounds background memory independent of crate size.
//! A separate directory walk reads names only. There are no file or library
//! operations on the audio thread.
const std = @import("std");
const Library = @import("library.zig");
const Reader = @import("../app/sound.zig");
const Sound = @import("../rack/recording.zig");
const Pair = @import("../rack/signal.zig").Pair;
const Beats = @import("beats.zig");
const Map = @import("../rack/beatmap.zig");
const Key = @import("key.zig");
const Allocator = std.mem.Allocator;
const Flag = std.atomic.Value(bool);
const Jobs = @This();
const analyze = Library.analyze;

pub const Result = struct {
    id: u64 = 0,
    deck: usize = analyze,
    sound: ?*Sound = null,
    trouble: ?anyerror = null,
};

active: ?*Load = null,
pending: [analyze]?u64 = @splat(null),
queue: std.ArrayList(u64) = .empty,
/// A queued manual ANALYZE must still run if a deck loads the song first.
queued: std.AutoHashMapUnmanaged(u64, bool) = .empty,
/// A failed analysis can finish before a second, overlapping root is read.
/// Only retry that path on the next source scan.
visited: std.AutoHashMapUnmanaged(u64, void) = .empty,
head: usize = 0,
scan: ?*Scan = null,
/// Walks that take long, as on a drive that does not answer. The next folder does not
/// wait for them.
aside: [most_walkers]?*Scan = @splat(null),
folders: std.ArrayList(Folder) = .empty,
const Folder = struct {
    path: []const u8,
    crates: u8,
    /// Saved sources include subdirectories. Folder drops target one crate.
    source: bool,
};

pub fn deinit(j: *Jobs, a: Allocator) void {
    if (j.active) |x| x.destroy();
    if (j.scan) |x| x.destroy();
    for (j.aside) |entry| if (entry) |x| x.destroy();
    j.queue.deinit(a);
    j.queued.deinit(a);
    j.visited.deinit(a);
    for (j.folders.items) |x| a.free(x.path);
    j.folders.deinit(a);
}

pub fn busy(j: *const Jobs) bool {
    if (j.active != null or j.scan != null or j.folders.items.len != 0 or j.head < j.queue.items.len) return true;
    for (j.pending) |p| if (p != null) return true;
    for (j.aside) |x| if (x != null) return true;
    return false;
}

pub fn cancel(j: *Jobs, deck: usize) void {
    if (deck >= analyze) return;
    j.pending[deck] = null;
    if (j.active) |x| {
        if (x.result.deck == deck) x.cancelled = true;
    }
}

fn enqueue(j: *Jobs, l: *Library, song: *const Library.Song, force: bool) !void {
    if (j.active) |x| {
        if (!x.cancelled and x.result.deck == analyze and x.result.id == song.id and std.mem.eql(u8, song.path, x.path)) return;
    }
    if (j.queued.getPtr(song.id)) |manual| {
        manual.* = manual.* or force;
        return;
    }
    try j.queue.ensureUnusedCapacity(l.alloc, 1);
    try j.queued.put(l.alloc, song.id, force);
    j.queue.appendAssumeCapacity(song.id);
}

/// Startup recovery and every saved folder in this pass share one attempt.
pub fn prepare(j: *Jobs, l: *Library, song: *const Library.Song) !void {
    if (song.signature != 0 or song.imported or (try j.visited.getOrPut(l.alloc, song.id)).found_existing) return;
    try j.enqueue(l, song, false);
}

pub fn start(j: *Jobs, l: *Library, id: u64, deck: usize) !void {
    if (deck > analyze) return error.NoDeck;
    if (deck == analyze) {
        try j.enqueue(l, l.get(id).?, true);
    } else {
        // A second load on the same deck supersedes the first, even if its
        // file has just finished decoding. The old playing deck stays intact.
        j.cancel(deck);
        j.pending[deck] = id;
    }
    if (j.active == null) {
        if (j.next(l)) |failure| return failure.trouble.?;
    }
}

/// Mark the old walk obsolete even when its results are waiting to be applied.
/// Do not join a slow external drive on the UI thread.
pub fn cancelSources(j: *Jobs, a: Allocator) void {
    j.visited.clearRetainingCapacity();
    drop(&j.scan);
    for (&j.aside) |*x| drop(x);
    var keep: usize = 0;
    for (j.folders.items) |request| {
        if (request.source) {
            a.free(request.path);
        } else {
            j.folders.items[keep] = request;
            keep += 1;
        }
    }
    j.folders.shrinkRetainingCapacity(keep);
}

fn drop(entry: *?*Scan) void {
    const s = entry.* orelse return;
    if (!s.source) return;
    s.destroy();
    entry.* = null;
}

pub fn folder(j: *Jobs, a: Allocator, path: []const u8, crates: u8, source: bool) !void {
    if (j.scan != null or walkers.load(.acquire) >= most_walkers or j.folders.items.len != 0) {
        try j.folders.ensureUnusedCapacity(a, 1);
        j.folders.appendAssumeCapacity(.{ .path = try a.dupe(u8, path), .crates = crates, .source = source });
        return;
    }
    try j.begin(.{ .path = path, .crates = crates, .source = source });
}

fn begin(j: *Jobs, request: Folder) !void {
    const scan = try heap.create(Scan);
    errdefer heap.destroy(scan);
    scan.* = .{ .crates = request.crates, .source = request.source, .since = clock_gettime_nsec_np(8) };
    errdefer scan.arena.deinit();
    scan.root = try scan.arena.allocator().dupe(u8, request.path);
    _ = walkers.fetchAdd(1, .acq_rel);
    errdefer _ = walkers.fetchSub(1, .acq_rel);
    const thread = try std.Thread.spawn(.{}, Scan.work, .{scan});
    thread.detach();
    j.scan = scan;
}

pub fn poll(j: *Jobs, l: *Library) ?Result {
    if (j.scan == null and j.folders.items.len != 0 and walkers.load(.acquire) < most_walkers) {
        const request = j.folders.orderedRemove(0);
        defer l.alloc.free(request.path);
        j.begin(request) catch |err| return .{ .trouble = err };
    }
    for (&j.aside) |*entry| if (gather(l, entry)) |failure| return failure;
    if (gather(l, &j.scan)) |failure| return failure;
    if (j.scan) |s| if (j.folders.items.len != 0 and !s.done.load(.acquire) and clock_gettime_nsec_np(8) - s.since > patience) {
        for (&j.aside) |*entry| if (entry.* == null) {
            entry.* = s;
            j.scan = null;
            break;
        };
    };
    if (j.active) |x| {
        if (!x.done.load(.acquire)) return null;
        j.active = null;
        defer x.destroy();
        if (!x.cancelled) {
            if (l.get(x.result.id)) |song| {
                if (std.mem.eql(u8, song.path, x.path)) return x.finish(l, song);
            }
        }
    }
    return j.next(l);
}

/// Integrate names in small batches. A large folder should not stall
/// the controls while results are being added to the collection.
fn gather(l: *Library, entry: *?*Scan) ?Result {
    const s = entry.* orelse return null;
    if (!s.done.load(.acquire)) return null;
    const more = s.collect(l) catch |err| {
        s.destroy();
        entry.* = null;
        return .{ .trouble = err };
    };
    if (!more) {
        s.destroy();
        entry.* = null;
    }
    return null;
}

fn next(j: *Jobs, l: *Library) ?Result {
    for (&j.pending, 0..) |*entry, deck| {
        const id = entry.* orelse continue;
        entry.* = null;
        const song = l.get(id) orelse continue;
        j.active = Load.create(l.alloc, song, deck) catch |err| return .{ .id = id, .deck = deck, .trouble = err };
        return null;
    }
    while (j.head < j.queue.items.len) {
        const id = j.queue.items[j.head];
        const manual = j.queued.fetchRemove(id).?.value;
        j.head += 1;
        if (j.head == j.queue.items.len) {
            j.queue.clearRetainingCapacity();
            j.head = 0;
        }
        const song = l.get(id) orelse continue;
        // A higher-priority deck request may have prepared this song.
        if (!manual and song.signature != 0) continue;
        j.active = Load.create(l.alloc, song, analyze) catch |err| return .{ .id = id, .trouble = err };
        return null;
    }
    return null;
}

const Load = struct {
    alloc: Allocator,
    path: []const u8,
    thread: std.Thread = undefined,
    done: Flag = .init(false),
    cancelled: bool = false, // Interface thread only.
    cached: u64,
    result: Result,
    signature: u64 = 0,
    /// By its drums, or if those say nothing, by whatever is in it.
    map: ?Map = null,
    grid: ?Beats.Grid = null,
    label: ?Key.Label = null,

    fn create(a: Allocator, song: *const Library.Song, deck: usize) !*Load {
        const x = try a.create(Load);
        errdefer a.destroy(x);
        x.* = .{
            .alloc = a,
            .path = try a.dupe(u8, song.path),
            .cached = if (deck == analyze) 0 else song.signature,
            .result = .{ .id = song.id, .deck = deck },
        };
        errdefer a.free(x.path);
        x.thread = try std.Thread.spawn(.{}, work, .{x});
        return x;
    }

    fn destroy(x: *Load) void {
        x.thread.join();
        if (x.result.sound) |s| s.release();
        if (x.map) |*m| m.deinit();
        x.alloc.free(x.path);
        x.alloc.destroy(x);
    }

    fn work(x: *Load) void {
        defer x.done.store(true, .release);
        x.read() catch |err| {
            x.result.trouble = err;
        };
    }

    fn read(x: *Load) !void {
        // One extra second detects the rack's maximum length without quietly
        // cutting off the end of a record.
        const sound = try Reader.begin(x.alloc, x.path, Sound.seconds + 1);
        errdefer sound.release();
        if (duration(sound) > Sound.seconds) return error.SongTooLong;
        x.signature = Library.signatureOf(sound);
        if (x.signature != x.cached or x.cached == 0) {
            const src = Source.init(sound);
            x.map = try Map.find(x.alloc, sound, sound.said());
            if (x.map == null) x.grid = try Beats.detectStream(x.alloc, src);
            if (Key.detectStream(src)) |k| x.label = k.label;
        }
        x.result.sound = sound;
    }

    fn duration(sound: *const Sound) f64 {
        return @as(f64, @floatFromInt(sound.frames.len)) / @as(f64, sound.rate);
    }

    fn finish(x: *Load, l: *Library, song: *Library.Song) Result {
        const result = x.result;
        const sound = result.sound orelse return result;
        // A mistaken relink must not silently clamp or discard stored cues.
        const seconds = duration(sound);
        const shorter = Result{ .id = result.id, .deck = result.deck, .trouble = error.SourceTooShort };
        if (song.manual and song.anchor > seconds) return shorter;
        for (song.cues) |cue| if (cue) |t| {
            if (t > seconds) return shorter;
        };
        if (x.signature != x.cached or x.cached == 0) {
            song.signature = x.signature;
            song.seconds = seconds;
            // What another program has heard stays.
            if (!song.imported or song.key.len == 0) {
                song.key = if (x.label) |k| k.name else "";
                song.camelot = if (x.label) |k| k.code else "";
            }
            if (!song.manual) {
                song.bpm = if (x.map) |*m| m.even() else if (x.grid) |g| g.bpm else 0;
                song.anchor = if (x.map) |*m| @min(seconds, m.anchor(sound.rate)) else if (x.grid) |g| g.anchor else 0;
                song.pin(l.alloc, if (x.map) |*m| m.bends() else &.{}) catch {};
            }
            l.changed();
        }
        x.result.sound = null;
        return result;
    }
};

/// Adapt the DAW's stereo float pairs directly. Preserve opposite-polarity
/// material by using the side signal for pitch when it carries more energy.
const Source = struct {
    data: []const Pair,
    rate: usize,
    side: bool,

    fn init(sound: *const Sound) Source {
        var correlation: f64 = 0;
        var i: usize = 0;
        while (i < sound.frames.len) : (i += 127) {
            const frame = sound.frames[i];
            correlation += @as(f64, frame[0]) * frame[1];
        }
        return .{ .data = sound.frames, .rate = @intFromFloat(@round(sound.rate)), .side = correlation < 0 };
    }

    pub fn frames(src: Source) usize {
        return src.data.len;
    }

    pub fn rms(src: Source, i: usize, n: usize) f64 {
        const V = @Vector(2, f64);
        var total: V = @splat(0);
        for (src.data[i..][0..n]) |frame| {
            const v: V = @floatCast(frame);
            total = @mulAdd(V, v, v, total);
        }
        return @sqrt(@reduce(.Add, total) / @as(f64, @floatFromInt(2 * n)));
    }

    pub fn mono(src: Source, i: usize) f64 {
        const v = src.data[i];
        return (@as(f64, v[0]) + if (src.side) -v[1] else v[1]) * 0.5;
    }
};

/// Those that still walk, also when nobody waits for them any more. Each unreachable
/// drive can hold one for as long as macOS does, so there are never many.
var walkers: std.atomic.Value(u32) = .init(0);
const most_walkers = 4;
pub fn walking() u32 {
    return walkers.load(.acquire);
}
/// Nanoseconds that others wait for a walk.
pub var patience: u64 = 2 * std.time.ns_per_s;
/// Holds up walks, as a drive does that does not answer. Only for tests.
pub var stuck: if (@import("builtin").is_test) Flag else void = if (@import("builtin").is_test) .init(false) else {};
extern fn clock_gettime_nsec_np(clock: c_int) u64;
const heap = std.heap.smp_allocator;

/// A drive that does not answer can keep the walk in the system for minutes. So the
/// library and the walk each hold one reference, and neither waits for the other.
/// Nothing in here depends on the library, a window or a project.
const Scan = struct {
    arena: std.heap.ArenaAllocator = .init(heap),
    references: std.atomic.Value(u8) = .init(2),
    root: []const u8 = "",
    crates: u8,
    source: bool,
    cancelled: Flag = .init(false),
    done: Flag = .init(false),
    trouble: ?anyerror = null,
    paths: std.ArrayList([]const u8) = .empty,
    at: usize = 0,
    since: u64 = 0,

    fn destroy(s: *Scan) void {
        s.cancelled.store(true, .release);
        s.release();
    }
    fn release(s: *Scan) void {
        if (s.references.fetchSub(1, .acq_rel) != 1) return;
        s.arena.deinit();
        heap.destroy(s);
    }

    fn work(s: *Scan) void {
        defer _ = walkers.fetchSub(1, .acq_rel);
        defer s.release();
        defer s.done.store(true, .release);
        var threaded: std.Io.Threaded = .init_single_threaded;
        s.walk(threaded.io()) catch |err| {
            s.trouble = err;
        };
    }

    fn walk(s: *Scan, io: std.Io) !void {
        var dir = try std.Io.Dir.cwd().openDir(io, s.root, .{ .iterate = true });
        defer dir.close(io);
        const a = s.arena.allocator();
        if (@import("builtin").is_test and std.mem.endsWith(u8, s.root, "Dead")) for (0..10_000) |_| {
            if (!stuck.load(.acquire)) break;
            io.sleep(.fromMilliseconds(1), .awake) catch {};
        };
        var it = try dir.walkSelectively(a);
        defer {
            // Early cancellation may leave nested directory handles open.
            while (it.stack.items.len != 0) it.leave(io);
            it.deinit();
        }
        while (!s.cancelled.load(.acquire)) {
            const e = it.next(io) catch |err| {
                if (err == error.OutOfMemory) return err;
                // SelectiveWalker has already popped the failed directory.
                s.trouble = err;
                continue;
            } orelse break;
            if (e.basename.len == 0 or e.basename[0] == '.' or !std.unicode.utf8ValidateSlice(e.basename)) continue;
            if (e.kind == .directory and s.source) {
                // Ignore app bundles and libraries managed by other programs.
                // Symlinks are separate entries and never followed here.
                const ext = std.fs.path.extension(e.basename);
                if (std.ascii.endsWithIgnoreCase(ext, "library") or std.ascii.eqlIgnoreCase(ext, ".app")) continue;
                it.enter(io, e) catch |err| {
                    if (err == error.OutOfMemory) return err;
                    s.trouble = err;
                };
                continue;
            }
            if (e.kind != .file or !Reader.isSound(e.basename) or std.ascii.eqlIgnoreCase(std.fs.path.extension(e.basename), ".brr")) continue;
            if (s.root.len + e.path.len + 1 > 4096) continue;
            if (s.paths.items.len == Library.max_songs) return error.LibraryFull;
            try s.paths.append(a, try std.fs.path.join(a, &.{ s.root, e.path }));
        }
        if (s.cancelled.load(.acquire)) return;
        std.mem.sortUnstable([]const u8, s.paths.items, {}, struct {
            fn before(_: void, x: []const u8, y: []const u8) bool {
                return std.ascii.lessThanIgnoreCase(x, y);
            }
        }.before);
    }

    fn collect(s: *Scan, l: *Library) !bool {
        if (s.cancelled.load(.acquire)) return false;
        const end = @min(s.at + 128, s.paths.items.len);
        while (s.at < end) : (s.at += 1) {
            const path = s.paths.items[s.at];
            if (s.source and l.excluded.contains(path)) continue;
            const id = try l.add(path);
            const song = l.get(id).?;
            if (song.crates & s.crates != s.crates) {
                song.crates |= s.crates;
                l.changed();
            }
            if (s.source) {
                try l.jobs.prepare(l, song);
            } else if (song.signature == 0) try l.jobs.enqueue(l, song, false);
        }
        if (s.at < s.paths.items.len) return true;
        if (s.trouble) |err| return err;
        return false;
    }
};
