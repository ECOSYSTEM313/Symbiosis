//! Takes the sound of a clip apart into the voice, the drums, the bass and the
//! rest. They come onto tracks of their own, which go through the old one, so that
//! its effects still work on all of them. The old clip only falls silent.
//!
//! A thread does the work. The main thread makes and frees the job, and puts what
//! came out of it into the song. That goes into files, like a recording, and is
//! found again if somebody wants the same once more.
const std = @import("std");
const Watershed = @import("watershed");
const CL1 = @import("cl1_analysis.zig");
const Session = @import("session.zig");
const Recorder = @import("recorder.zig");
const Bounce = @import("bounce.zig");
const Writer = @import("writer.zig");
const Takes = @import("takes.zig");
const Groups = Session.Groups;
const Timeline = Session.Timeline;
const read = @import("sound.zig");
const Module = @import("../rack/module.zig");
const Track = @import("../rack/track.zig");
const Pair = @import("../rack/signal.zig").Pair;
const Tape = Module.Tape;
const Comp = Tape.Comp;
const Pins = Tape.Pins;
const Sound = Tape.Sound;
const Stream = Sound.Stream;
const Set = Watershed.Set;
const Dir = std.Io.Dir;
const Apart = @This();
const count = Watershed.count;

comptime {
    for (std.enums.values(Stream), std.enums.values(Watershed.Stream)) |a, b| std.debug.assert(std.mem.eql(u8, @tagName(a), @tagName(b)));
}

/// What somebody wants to have by itself.
pub const Want = enum {
    all,
    voice,
    drums,
    fn streams(w: Want) Set {
        return switch (w) {
            .all => .full,
            .voice => .init(.{ .voice = true, .rest = true }),
            .drums => .init(.{ .drums = true, .rest = true }),
        };
    }
};
/// In this order they stand side by side, and this is what their tracks are called.
pub const order = [count]Stream{ .voice, .drums, .bass, .rest };
pub const names = std.EnumArray(Stream, []const u8).init(.{ .voice = "Voice", .bass = "Bass", .drums = "Drums", .rest = "Rest" });

/// Who does the work: the network in a folder. Tests have something of their own.
pub const Network = struct {
    folder: []const u8,
    /// Whether it is there.
    here: *const fn (io: std.Io, folder: []const u8) anyerror!bool = complete,
    /// Tells it from all others.
    look: *const fn (io: std.Io, alloc: std.mem.Allocator, folder: []const u8) anyerror![32]u8 = known,
    run: *const fn (io: std.Io, alloc: std.mem.Allocator, folder: []const u8, sound: Part, to: *const [count][]Pair, wanted: Set, watch: *Watershed.Watch) anyerror!Set = through,

    fn complete(io: std.Io, folder: []const u8) anyerror!bool {
        return if (Watershed.suits()) Watershed.holds(io, folder) else error.OldSystem;
    }
    fn known(io: std.Io, alloc: std.mem.Allocator, folder: []const u8) anyerror![32]u8 {
        return Watershed.look(io, alloc, folder);
    }
    fn through(io: std.Io, alloc: std.mem.Allocator, folder: []const u8, sound: Part, to: *const [count][]Pair, wanted: Set, watch: *Watershed.Watch) anyerror!Set {
        var w = try Watershed.open(io, alloc, folder);
        defer w.close();
        return w.run(sound.whole, sound.rate, sound.from, to, wanted, watch);
    }
};
/// The frames of a sound from one on. How many of them is what they go to.
pub const Part = struct { whole: []const Pair, rate: f32, from: usize };
/// Counted up whenever the same network comes to something else.
const edition = "Watershed 1";

io: std.Io,
alloc: std.mem.Allocator,
arena: std.heap.ArenaAllocator,
network: Network,
want: Want,
/// The number of the clip, and what of it sounded when this began. Its sounds stay
/// for as long as this.
clip: u32,
was: Tape.Clip,
/// The speed of the song then.
song: f64,
/// The only take that is heard, or null if there are several. Then they become one
/// sound first.
take: ?u8,
/// The sound that is taken apart, and which frames of it. Until the work is done,
/// there is none if it has to be made of several takes.
whole: ?*Sound,
from: usize = 0,
to: usize = 0,
/// Where the files go, if there is a place for them, and what they are called.
folder: []const u8,
title: []const u8,
thread: ?std.Thread = null,
watch: Watershed.Watch = .{},
finished: std.atomic.Value(bool) = .init(false),
/// What came out. What is not there is only a shadow of the others.
parts: std.EnumArray(Stream, ?*Sound) = .initFill(null),
/// Why it has failed. Null as well if nobody wanted it any more.
trouble: ?anyerror = null,
/// The only stream that is in there. Then there is nothing to take apart.
lone: Stream = .rest,
/// It was here before.
known: bool = false,
/// The numbers of the new clips, once they are in the song.
made: std.EnumArray(Stream, ?u32) = .initFill(null),

/// Main thread. The clip can be in the grid or on the timeline. `start` begins with
/// the work.
pub fn create(io: std.Io, s: *Session, clip: ?u32, want: Want, network: Network) !*Apart {
    const alloc = s.engine.alloc;
    const id = clip orelse return error.NoSoundClip;
    const slot = s.clipBy(id) orelse return error.NoSoundClip;
    if (slot.body != .sound) return error.NoSoundClip;
    if (slot.recording() or Recorder.runOf(s, id) != null) return error.Recording;
    if (s.strips.items.len + missing(s, .of(s, id), want) > Session.max_strips) return error.NeedsTracks;
    const j = try alloc.create(Apart);
    errdefer alloc.destroy(j);
    j.* = .{ .io = io, .alloc = alloc, .arena = .init(alloc), .network = network, .want = want, .clip = id, .was = try plain(&slot.body.sound), .song = Timeline.speedOf(s, id), .take = undefined, .whole = null, .folder = "", .title = "" };
    errdefer j.arena.deinit();
    const a = j.arena.allocator();
    j.take = only(&j.was);
    if (j.take) |t| {
        const x = &j.was.comp.takes[t];
        const slow = Timeline.slowestOf(s, id);
        j.from, j.to = if (want == .drums) heard(&j.was, x, slow) else around(&j.was, x, slow);
        if (j.to <= heard(&j.was, x, slow)[0]) return error.NothingHeard;
    }
    j.network.folder = try a.dupe(u8, network.folder);
    if (s.recorder.io != null) j.folder = try a.dupe(u8, s.recorder.folder);
    const first = j.was.comp.first() orelse Takes.leadOf(&j.was).?.sound.?;
    j.title = try Bounce.clean(a, if (slot.name.len > 0) slot.name.text() else first.name.text(), 80);
    // Nothing can fail from here on.
    j.was.comp.hold();
    if (j.take) |t| {
        j.whole = j.was.comp.takes[t].sound;
        j.whole.?.refs += 1;
    }
    return j;
}
/// Main thread. Ends the work first, whatever is left of it.
pub fn destroy(j: *Apart) void {
    j.stop();
    if (j.thread) |t| t.join();
    for (j.parts.values) |x| if (x) |y| y.release();
    if (j.whole) |x| x.release();
    j.was.comp.release();
    j.arena.deinit();
    j.alloc.destroy(j);
}
pub fn start(j: *Apart) !void {
    j.thread = try std.Thread.spawn(.{}, work, .{j});
}
/// It ends soon.
pub fn stop(j: *Apart) void {
    j.watch.enough.store(true, .monotonic);
}
pub fn stopped(j: *const Apart) bool {
    return j.watch.enough.load(.monotonic);
}
/// Whether the thread is through with it, and the rest can be read.
pub fn over(j: *const Apart) bool {
    return j.finished.load(.acquire);
}
/// Thousandths of the work.
pub fn share(j: *const Apart) u32 {
    return j.watch.share.load(.monotonic);
}

/// What of a clip sounds. If all of it is muted, that does not count, for so it is
/// after it was taken apart.
fn plain(c: *const Tape.Clip) !Tape.Clip {
    var x = c.*;
    x.curves = .{};
    if (Takes.leadOf(&x) != null) return x;
    for (x.comp.takes[0..x.comp.count]) |*t| t.muted = false;
    return if (Takes.leadOf(&x) != null) x else error.NothingHeard;
}
/// The take that is heard, if there is only one.
fn only(c: *const Tape.Clip) ?u8 {
    var found: ?u8 = null;
    for (0..c.sections()) |k| {
        const take = c.comp.parts[c.section(k).part].take;
        if (take >= c.comp.count or c.comp.takes[take].muted or !c.comp.takes[take].here()) continue;
        if (found != null and found != take) return null;
        found = take;
    }
    return found;
}
/// The frames of a take that a clip plays.
fn heard(c: *const Tape.Clip, t: *const Comp.Take, song: f64) [2]usize {
    const n: f64 = @floatFromInt(t.sound.?.frames.len);
    const from = std.math.clamp(@floor(c.frameAt(t, song, 0)), 0, n);
    return .{ @intFromFloat(from), @intFromFloat(std.math.clamp(@ceil(c.frameAt(t, song, @floatFromInt(c.length()))), from, n)) };
}
/// Those that are taken apart. They are a few more, in case that the clip gets a
/// little longer or the song slower. They begin and end where something new begins,
/// if that is near, because so do the pieces that a clip is played in.
fn around(c: *const Tape.Clip, t: *const Comp.Take, song: f64) [2]usize {
    const s = t.sound.?;
    const second: usize = @intFromFloat(s.rate);
    const from, const to = heard(c, t, if (c.warp == .off) song * 0.8 else song);
    var lo = from -| 2 * second;
    var hi = @min(s.frames.len, to + 2 * second);
    if (lo < 8 * second) lo = 0;
    if (s.frames.len - hi < 8 * second) hi = s.frames.len;
    var before: usize = 0;
    var after = s.frames.len;
    for (s.onsets) |o| {
        if (o <= lo) before = o;
        if (o >= hi) after = @min(after, o);
    }
    return .{ if (lo - before < 8 * second) before else lo, if (after - hi < 8 * second) after else hi };
}

fn work(j: *Apart) void {
    j.make() catch |e| if (e != error.Enough) {
        j.trouble = e;
    };
    j.finished.store(true, .release);
}
fn make(j: *Apart) !void {
    var mixed: ?[]Pair = null;
    errdefer if (mixed) |x| j.alloc.free(x);
    const lead = Takes.leadOf(&j.was).?;
    const rate = lead.sound.?.rate;
    if (j.whole == null) {
        mixed = try Takes.render(j.alloc, &j.was, lead, j.song);
        j.to = mixed.?.len;
    }
    const sound = Part{ .whole = mixed orelse j.whole.?.frames, .rate = rate, .from = j.from };
    const digest = if (j.want == .drums) CL1.drumsDigest() else try j.network.look(j.io, j.alloc, j.network.folder);
    const home = if (j.folder.len > 0) try j.homeOf(&sound, &digest) else null;
    if (home) |h| for (1..100) |i| {
        const path = try j.numbered(h, i);
        if (!try j.fetch(path, &sound, mixed != null)) {
            if (Dir.cwd().access(j.io, path, .{})) |_| continue else |_| break;
        }
        if (mixed) |x| {
            mixed = null;
            j.whole = try .init(j.alloc, try j.fileOf(path, null), rate, x);
        }
        j.known = true;
        return;
    };
    var to: [count][]Pair = @splat(&.{});
    defer for (to) |x| j.alloc.free(x);
    const wanted = j.want.streams();
    for (&to, std.enums.values(Watershed.Stream)) |*x, stream| {
        if (j.want == .drums and !wanted.contains(stream)) continue;
        x.* = try j.alloc.alloc(Pair, j.to - j.from);
    }
    const got = if (j.want == .drums) blk: {
        try CL1.split(j.alloc, sound.whole[j.from..j.to], rate, to[@backingInt(Watershed.Stream.drums)], to[@backingInt(Watershed.Stream.rest)], &j.watch);
        break :blk wanted;
    } else try j.network.run(j.io, j.alloc, j.network.folder, sound, &to, wanted, &j.watch);
    if (got.count() == 0) return error.NothingHeard;
    if (got.count() == 1) {
        var it = got.iterator();
        j.lone = @fromBackingInt(@backingInt(it.next().?));
        return error.OneStream;
    }
    for (&to, std.enums.values(Watershed.Stream)) |*x, stream| if (!got.contains(stream)) {
        j.alloc.free(x.*);
        x.* = &.{};
    };
    const place = if (home) |h| try j.save(h, &to, rate, mixed) else "";
    if (mixed) |x| {
        mixed = null;
        j.whole = try .init(j.alloc, try j.fileOf(place, null), rate, x);
    }
    for (&to, std.enums.values(Stream)) |*x, stream| if (x.len > 0) {
        const frames = x.*;
        x.* = &.{};
        j.parts.set(stream, try .init(j.alloc, try j.fileOf(place, stream), rate, frames));
    };
}
/// The folder of what comes out of the same frames in the same way.
fn homeOf(j: *Apart, sound: *const Part, digest: *const [32]u8) ![]const u8 {
    var hash = std.crypto.hash.sha2.Sha256.init(.{});
    hash.update(if (j.want == .drums) "CL1 Drums 1" else edition);
    hash.update(digest);
    hash.update(@tagName(j.want));
    for ([_]u64{ @intFromFloat(sound.rate), sound.from, j.to, sound.whole.len }) |x| hash.update(std.mem.asBytes(&x));
    hash.update(std.mem.sliceAsBytes(sound.whole));
    const key = hash.finalResult();
    return std.fmt.allocPrint(j.arena.allocator(), "{s}/{s} {x}", .{ j.folder, j.title, key[0..5] });
}
fn numbered(j: *Apart, name: []const u8, i: usize) ![]const u8 {
    return if (i == 1) name else std.fmt.allocPrint(j.arena.allocator(), "{s} {d}", .{ name, i });
}
/// The file of a stream, or of the whole.
fn fileOf(j: *Apart, folder: []const u8, stream: ?Stream) ![]const u8 {
    const slash = if (folder.len > 0) "/" else "";
    return if (stream) |x| std.fmt.allocPrint(j.arena.allocator(), "{s}{s}{s} {s}.wav", .{ folder, slash, j.title, names.get(x) }) else std.fmt.allocPrint(j.arena.allocator(), "{s}{s}{s}.wav", .{ folder, slash, j.title });
}
/// Takes what is in a folder. Its files have to add up to the sound, or something
/// has happened to them, and they do not count.
fn fetch(j: *Apart, folder: []const u8, sound: *const Part, mixed: bool) !bool {
    Dir.cwd().access(j.io, folder, .{}) catch return false;
    var good = false;
    defer if (!good) for (&j.parts.values) |*x| if (x.*) |y| {
        y.release();
        x.* = null;
    };
    for (std.enums.values(Stream)) |stream| {
        const x = (try j.open(try j.fileOf(folder, stream))) orelse continue;
        j.parts.set(stream, x);
        if (x.rate != sound.rate or x.frames.len != j.to - j.from) return false;
    }
    if (j.want == .drums) {
        for (std.enums.values(Stream)) |stream| {
            if ((j.parts.get(stream) != null) != (stream == .drums or stream == .rest)) return false;
        }
    }
    if (mixed) {
        const x = (try j.open(try j.fileOf(folder, null))) orelse return false;
        defer x.release();
        if (x.rate != sound.rate or !std.mem.eql(u8, std.mem.sliceAsBytes(x.frames), std.mem.sliceAsBytes(sound.whole))) return false;
    }
    var all: f64 = 0;
    var off: f64 = 0;
    for (sound.whole[j.from..j.to], 0..) |x, i| {
        var left = x;
        for (j.parts.values) |part| if (part) |y| {
            left -= y.frames[i];
        };
        all += @reduce(.Add, x * x);
        off += @reduce(.Add, left * left);
    }
    good = off < all * 1e-6;
    return good;
}
fn open(j: *Apart, path: []const u8) !?*Sound {
    Dir.cwd().access(j.io, path, .{}) catch return null;
    return read.open(j.alloc, path) catch |e| if (e == error.OutOfMemory) e else null;
}
/// Writes the files into a new folder, which gets its name only when they are all
/// there. Tells what it is called.
fn save(j: *Apart, home: []const u8, to: *const [count][]Pair, rate: f32, mixed: ?[]const Pair) ![]const u8 {
    const dir = Dir.cwd();
    const a = j.arena.allocator();
    try dir.createDirPath(j.io, j.folder);
    const unfinished = try std.fmt.allocPrint(a, "{s} (unfinished)", .{home});
    const desk = for (1..100) |i| {
        const path = try j.numbered(unfinished, i);
        dir.createDir(j.io, path, .default_dir) catch |e| if (e == error.PathAlreadyExists) continue else return e;
        break path;
    } else return error.NoSpaceLeft;
    errdefer dir.deleteDir(j.io, desk) catch {};
    var files: std.ArrayList([]const u8) = .empty;
    errdefer for (files.items) |path| dir.deleteFile(j.io, path) catch {};
    for (to, std.enums.values(Stream)) |x, stream| if (x.len > 0) {
        if (j.watch.enough.load(.monotonic)) return error.Enough;
        const path = try j.fileOf(desk, stream);
        try Recorder.writeAll(j.io, path, rate, x);
        try files.append(a, path);
    };
    if (mixed) |x| {
        const path = try j.fileOf(desk, null);
        try Recorder.writeAll(j.io, path, rate, x);
        try files.append(a, path);
    }
    for (1..100) |i| {
        const path = try j.numbered(home, i);
        Writer.settle(j.io, desk, path) catch |e| if (e == error.PathAlreadyExists) continue else return e;
        return path;
    }
    return error.NoSpaceLeft;
}

/// The track that a stream of a clip goes to, if there is one already: it goes
/// through that of the clip, is there for this stream or has more of it, and has room
/// for it in this row. What was taken out of the clip before makes room.
fn homeFor(s: *const Session, p: Place, stream: Stream) ?*Module {
    const me = p.strip();
    for (s.strips.items, 0..) |*x, k| {
        if (k == me or x.sort() != .audio or s.leads(k) != Session.bit(me) or !p.free(s, x, stream)) continue;
        if (x.stem == stream) return x.module;
        for (x.clips) |entry| if (holds(s, entry orelse continue, stream)) return x.module;
        for (x.line.items) |*b| if (holds(s, &b.leaf.slot, stream)) return x.module;
    }
    return null;
}
/// Where a clip is: in the grid, or on the timeline.
const Place = union(enum) {
    grid: Session.Spot,
    line: Timeline.Ref,

    /// It has to be somewhere.
    fn of(s: *const Session, clip: u32) Place {
        return if (s.spotOf(clip)) |spot| .{ .grid = spot } else .{ .line = Timeline.find(s, clip).? };
    }
    fn strip(p: Place) usize {
        return switch (p) {
            inline else => |x| x.strip,
        };
    }
    /// Whether nothing on another track is in the way of a part, but what it would
    /// replace.
    fn free(p: Place, s: *const Session, x: *const Session.Strip, stream: Stream) bool {
        switch (p) {
            .grid => |spot| return if (x.clips[spot.scene]) |c| holds(s, c, stream) else true,
            .line => |r| {
                const b = Timeline.at(s, r);
                for (x.line.items) |*o| if (o.at < b.end() and o.end() > b.at and !holds(s, &o.leaf.slot, stream)) return false;
                return true;
            },
        }
    }
};
fn holds(s: *const Session, x: *const Session.Slot, stream: Stream) bool {
    if (x.body != .sound or x.recording() or Recorder.runOf(s, x.id()) != null) return false;
    const y = x.body.sound.comp.first() orelse return false;
    return if (y.origin) |o| o.stream == stream else false;
}
/// What a part of a sound, from this frame on, belongs to. If that sound is a part
/// itself, they are all cut where the first one is.
fn rootOf(whole: *Sound, from: usize, stream: Stream) Sound.Origin {
    const at: u32 = @intCast(from);
    if (whole.origin) |o| if (whole.lead().frames.ptr != whole.frames.ptr) return .{ .sound = o.sound, .from = o.from + at, .stream = stream };
    return .{ .sound = whole, .from = at, .stream = stream };
}
/// The same sound may be there twice, if the song is another version of itself.
fn same(a: *const Sound, b: *const Sound) bool {
    return a == b or a.frames.ptr == b.frames.ptr or a.frames.len == b.frames.len and std.mem.eql(u8, a.path, b.path);
}
/// How many tracks are still needed for a clip.
fn missing(s: *const Session, p: Place, want: Want) usize {
    var n: usize = 0;
    for (order) |stream| if (want.streams().contains(@fromBackingInt(@backingInt(stream)))) {
        n += @intFromBool(homeFor(s, p, stream) == null);
    };
    return n;
}

/// Main thread, once the work is over: the parts come into the song, and the clip
/// falls silent. All of that is one thing to take back.
pub fn insert(j: *Apart, s: *Session) !void {
    if (j.stopped()) return error.Enough;
    const alloc = s.engine.alloc;
    Timeline.seal(s);
    const slot = s.clipBy(j.clip) orelse return error.ClipGone;
    if (slot.body != .sound) return error.ClipGone;
    if (slot.recording() or Recorder.runOf(s, j.clip) != null) return error.Recording;
    const now = try plain(&slot.body.sound);
    // It can have changed meanwhile.
    const whole = if (j.take) |_| blk: {
        const t = only(&now) orelse return error.ClipChanged;
        const x = &now.comp.takes[t];
        const from, const to = heard(&now, x, Timeline.slowestOf(s, j.clip));
        if (!same(x.sound.?, j.whole.?) or from < j.from or to > j.to) return error.ClipChanged;
        break :blk x.sound.?;
    } else blk: {
        const free = now.warp == .off;
        if (!now.comp.alike(&j.was.comp) or now.steps != j.was.steps or now.warp != j.was.warp or free and (now.transpose != j.was.transpose or now.cents != j.was.cents or Timeline.speedOf(s, j.clip) != j.song)) return error.ClipChanged;
        break :blk j.whole.?;
    };
    const place = Place.of(s, j.clip);
    var needed: usize = 0;
    for (order) |stream| if (j.parts.get(stream) != null and homeFor(s, place, stream) == null) {
        needed += 1;
    };
    if (s.strips.items.len + needed > Session.max_strips) return error.NeedsTracks;

    var clips = std.EnumArray(Stream, ?*Session.Slot).initFill(null);
    errdefer for (clips.values) |x| if (x) |y| s.discard(y);
    for (order) |stream| if (j.parts.get(stream)) |part| {
        if (part.origin == null) try part.belong(rootOf(whole, j.from, stream));
        const comp = if (only(&now)) |t| try like(&now.comp, if (j.take == null) null else t, part, j.from) else Comp.one(.{ .sound = part, .tempo = Takes.leadOf(&now).?.tempo });
        const x = s.twin(slot) catch |e| {
            if (comp.takes[0].pins) |p| p.release();
            return e;
        };
        const c = &x.body.sound;
        // Its track says which stream it is.
        if (x.name.len == 0) x.name = c.comp.first().?.name;
        c.comp.release();
        c.curves = .{};
        c.comp = comp;
        part.refs += 1;
        clips.set(stream, x);
    };
    // On the timeline they lie where the clip does.
    var leaves = std.EnumArray(Stream, ?*Timeline.Leaf).initFill(null);
    errdefer for (leaves.values) |x| if (x) |y| y.release();
    if (place == .line) for (order) |stream| if (clips.get(stream)) |x| leaves.set(stream, try .create(alloc, x));
    try s.history.mark(s);
    const old = s.strips.items[place.strip()].module;
    // What somebody looks at stays open.
    const looks = Look{ .track = s.strip().module, .scene = s.open.scene, .front = s.time.front, .block = s.time.open };
    errdefer looks.back(s);
    var fresh: [count]?*Module = @splat(null);
    errdefer for (fresh) |m| if (m) |x| s.removeStrip(indexOf(s, x)) catch {};
    var homes = std.EnumArray(Stream, *Module).initUndefined();
    var beside = old;
    for (order, &fresh) |stream, *mine| if (clips.get(stream) != null) {
        const m = homeFor(s, .of(s, j.clip), stream) orelse blk: {
            const i = try s.addTrack(.audio);
            const x = &s.strips.items[i];
            mine.* = x.module;
            x.name = .from(names.get(stream));
            try s.pour(i, indexOf(s, old));
            // Whoever leads the old track leads them all, and otherwise that does.
            const lead = Groups.over(s, indexOf(s, old)) orelse indexOf(s, old);
            const end = Groups.end(s, lead);
            const k = indexOf(s, beside);
            _ = try Groups.move(s, i, .{ .before = if (k >= lead and k < end) k + 1 else end, .into = s.strips.items[lead].module.id });
            s.strips.items[lead].folded = false;
            break :blk mine.*.?;
        };
        homes.set(stream, m);
        beside = m;
        if (place == .line) try s.strips.items[indexOf(s, m)].line.ensureUnusedCapacity(alloc, 3);
    };
    const me = indexOf(s, old);
    const mute = s.benchBy(j.clip) orelse return error.OutOfMemory;
    // Nothing can fail from here on.
    const x = &s.strips.items[me];
    const t = old.state.tape;
    const plays = switch (place) {
        .grid => |spot| x.launched == spot.scene,
        .line => s.follows(me),
    };
    // They go on in the middle of it, as if they had been there all the time.
    const now_on = plays and t.current.load(.acquire) == j.clip and s.engine.where() != null;
    for (order) |stream| if (clips.get(stream)) |c| {
        clips.set(stream, null);
        const i = indexOf(s, homes.get(stream));
        const y = &s.strips.items[i];
        if (y.stem == null) y.stem = stream;
        const to = y.module.state.tape;
        switch (place) {
            .grid => |spot| {
                if (y.clips[spot.scene]) |before| s.discard(before);
                y.clips[spot.scene] = c;
                j.made.set(stream, c.id());
                if (!plays and y.launched != spot.scene) continue;
                if (now_on) {
                    to.gently.store(true, .release);
                    to.former.store(t.began.load(.acquire), .release);
                }
                y.launched = spot.scene;
                s.hand(i, c);
            },
            .line => {
                s.discard(c);
                var b = Timeline.at(s, Timeline.find(s, j.clip).?).*;
                b.id = Timeline.number(s);
                j.made.set(stream, b.id);
                b.leaf = leaves.get(stream).?;
                leaves.set(stream, null);
                // As long as the grid has the old one, the new ones are silent.
                if (y.line.items.len == 0 and y.launched == null) y.away = !plays;
                Timeline.lay(alloc, &y.line, b, s) catch unreachable;
                if (now_on and s.follows(i) and !s.led(i)) {
                    to.gently.store(true, .release);
                    to.former.store(t.began.load(.acquire), .release);
                }
                Timeline.settle(s, i);
            },
        }
    };
    const c = &mute.body.sound.comp;
    for (c.takes[0..c.count]) |*y| y.muted = true;
    if (t.only.load(.monotonic) >> 32 == j.clip) t.only.store(0, .monotonic);
    s.changed(j.clip);
    s.balance();
    looks.back(s);
    // If there is no room for this now, the next gesture keeps it.
    s.history.mark(s) catch {};
}
/// What somebody looks at.
const Look = struct {
    track: *Module,
    scene: usize,
    front: bool,
    block: ?u32,
    fn back(x: *const Look, s: *Session) void {
        if (x.block) |id| if (Timeline.show(s, id)) |_| return else |_| {};
        const i = indexOf(s, x.track);
        if (x.front) Timeline.choose(s, i) else s.show(.{ .strip = i, .scene = x.scene });
    }
};
/// What the clip of a part plays: its sound wherever that of the clip was heard,
/// from the same place on.
fn like(comp: *const Comp, take: ?u8, part: *Sound, from: usize) !Comp {
    const t = &comp.takes[take orelse return .one(.{ .sound = part, .tempo = comp.takes[0].tempo })];
    // Its pins are the same, and those outside of the part still count.
    const first: i64 = @intCast(from);
    const place: i64 = @intFromFloat(@floor(Pins.placeOf(t.list(), @floatFromInt(first))));
    var x = Comp.one(.{ .sound = part, .from = @intCast(t.from - place), .tempo = t.tempo });
    if (t.pins) |old| {
        const own = try old.alloc.dupe(Pins.Pin, old.items);
        defer old.alloc.free(own);
        for (own) |*p| p.* = .{ .frame = p.frame - first, .at = p.at - @as(f64, @floatFromInt(place)) };
        x.takes[0].pins = try .create(old.alloc, own);
    }
    x.fade = comp.fade;
    x.cuts = comp.cuts;
    for (x.parts[0..x.cuts], comp.parts[0..x.cuts]) |*p, q| p.* = .{ .at = q.at, .take = if (q.take == take) 0 else Comp.silence };
    return x;
}
fn indexOf(s: *const Session, m: *const Module) usize {
    return for (s.strips.items, 0..) |*x, i| {
        if (x.module == m) break i;
    } else unreachable;
}
