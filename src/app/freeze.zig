//! Freezes a track: an audio track plays its sound instead, from clips that stand where
//! its own stood, and all of its devices rest. It keeps its fader, its sends and what
//! moves those, because the sound is taken right before them. The old track stays in the
//! song, below the new one, and comes back at any time as it was. Whoever commits it
//! keeps only the sound.
//!
//! A copy of the song plays every clip by itself, and then the timeline, faster than
//! anybody could listen. Loops are taken once they have gone round for a while, so that
//! their echoes are in their beginning. All else goes on until it is quiet.
//!
//! The main thread makes and frees the job and calls `tend` again and again. The work
//! is done by other threads, and nothing waits for them.
const std = @import("std");
const Session = @import("session.zig");
const Project = @import("project.zig");
const Bounce = @import("bounce.zig");
const Recorder = @import("recorder.zig");
const History = @import("history.zig");
const Chain = @import("chain.zig");
const read = @import("sound.zig");
const Module = @import("../rack/module.zig");
const Patch = @import("../rack/patch.zig");
const Curves = @import("../rack/curves.zig");
const Track = @import("../rack/track.zig");
const Label = @import("../rack/label.zig");
const Tape = Module.Tape;
const Sound = Tape.Sound;
const Groups = Session.Groups;
const Timeline = Session.Timeline;
const Freeze = @This();
const step = Track.ticks_per_step;
/// Below this there is nothing to hear.
const silence = 1e-5;

pub const Way = enum { freeze, commit };
/// One sound: that of a clip in the grid, or of all that lies on the timeline.
const Task = struct { scene: ?usize, ticks: i64, loops: bool, sound: ?*Sound = null };

io: std.Io,
alloc: std.mem.Allocator,
arena: std.heap.ArenaAllocator,
way: Way,
/// The number of what plays the clips of the track.
track: u32,
/// The song as it was, for nobody but this, and where the track is in there.
song: *Session,
strip: usize,
speed: f64,
folder: []const u8,
title: []const u8,
tasks: []Task,
at: usize = 0,
bounce: ?*Bounce = null,
/// Reads the file that the last bounce has made.
thread: ?std.Thread = null,
path: []const u8 = "",
finished: std.atomic.Value(bool) = .init(false),
missed: ?anyerror = null,
files: std.ArrayList([]const u8) = .empty,
/// What the track was when this began.
was: Was,
stopped: bool = false,
done: bool = false,
/// Why it has failed.
trouble: ?anyerror = null,

/// Everything about a track that its sound comes from.
const Was = struct {
    const Knob = struct { module: u32, index: u16, value: i32 };
    knobs: []const Knob,
    cables: []const Patch.Cable,
    clips: [Session.scenes]?*Session.Slot,
    line: []const Timeline.Block,

    fn take(a: std.mem.Allocator, s: *const Session, i: usize) !Was {
        const x = &s.strips.items[i];
        var knobs: std.ArrayList(Knob) = .empty;
        for (s.patch.modules.items) |m| {
            if (m == x.channel or s.homeOf(m) != i) continue;
            for (0..m.params.len) |k| try knobs.append(a, .{ .module = m.id, .index = @intCast(k), .value = m.get(k) });
        }
        var cables: std.ArrayList(Patch.Cable) = .empty;
        for (s.patch.cables.items) |c| if (c.from != x.channel.id and (s.stripOf(c.from) == i or s.stripOf(c.to) == i)) try cables.append(a, c);
        var w = Was{ .knobs = knobs.items, .cables = cables.items, .clips = @splat(null), .line = try a.dupe(Timeline.Block, x.line.items) };
        for (&w.clips, x.clips) |*y, entry| if (entry) |slot| if (!slot.recording()) {
            // They are too large for the stack.
            y.* = try a.create(Session.Slot);
            y.*.?.* = slot.*;
        };
        // Nothing can fail from here on.
        for (w.clips) |y| if (y) |slot| if (slot.body == .sound) slot.body.sound.comp.hold();
        for (w.line) |b| _ = b.leaf.hold();
        return w;
    }
    fn release(w: *Was) void {
        for (w.clips) |y| if (y) |slot| if (slot.body == .sound) slot.body.sound.comp.release();
        for (w.line) |b| b.leaf.release();
    }
    /// Whether it still sounds like that.
    fn holds(w: *const Was, a: std.mem.Allocator, s: *const Session, i: usize) !bool {
        var now = try take(a, s, i);
        defer now.release();
        if (now.knobs.len != w.knobs.len or now.cables.len != w.cables.len or now.line.len != w.line.len) return false;
        for (now.knobs, w.knobs) |x, y| if (!std.meta.eql(x, y)) return false;
        for (now.cables, w.cables) |x, y| if (!std.meta.eql(x, y)) return false;
        for (now.clips, w.clips) |x, y| {
            if ((x == null) != (y == null)) return false;
            if (x) |slot| if (!History.alike(slot, y.?, true)) return false;
        }
        for (now.line, w.line) |*x, *y| {
            if (x.at != y.at or x.long != y.long or x.from != y.from or !std.meta.eql(x.edges, y.edges)) return false;
            if (x.leaf != y.leaf and !Timeline.same(&x.leaf.slot, &y.leaf.slot)) return false;
        }
        return true;
    }
};

/// Why a track cannot be frozen, if it cannot.
pub fn check(s: *const Session, i: usize) !void {
    const x = &s.strips.items[i];
    if (!x.sort().plays()) return error.NoFreeze;
    if (x.under != 0 or Groups.below(s, i) != null) return error.Frozen;
    if (x.module.state == .tape and x.module.state.tape.deck_number != null) return error.FreezeDeck;
    if (Groups.holds(s, i)) return error.FreezeLeader;
    for (s.patch.cables.items) |c| if (!c.muted and Chain.feeds(s, c, i)) return error.FreezeLeader;
    if (s.strips.items.len == Session.max_strips) return error.TooManyTracks;
    for (x.clips) |c| if (c) |slot| if (slot.recording() or Recorder.runOf(s, slot.id()) != null) return error.Recording;
    for (x.line.items) |*b| if (Recorder.runOf(s, b.id) != null) return error.Recording;
    for (s.patch.modules.items) |m| if ((m.kind == .pigeon or m.kind == .courier) and s.homeOf(m) == i) return error.FreezeOutside;
    // What it plays must not be needed anywhere else.
    var seen = std.StaticBitSet(Patch.max_modules).empty;
    seen.set(s.patch.indexOf(x.module.id).?);
    var grows = true;
    while (grows) {
        grows = false;
        for (s.patch.cables.items) |c| {
            if (c.muted) continue;
            const from = s.patch.indexOf(c.from).?;
            const to = s.patch.indexOf(c.to).?;
            if (c.from == x.channel.id or !seen.isSet(from) or seen.isSet(to)) continue;
            if (c.to != x.channel.id and s.stripOf(c.to) != i) return error.FreezeShared;
            seen.set(to);
            grows = true;
        }
    }
}

/// Main thread. `tend` does the rest.
pub fn create(io: std.Io, s: *Session, i: usize, way: Way) !*Freeze {
    const alloc = s.engine.alloc;
    try check(s, i);
    if (s.recorder.io == null or s.recorder.folder.len == 0) return error.NoFolder;
    Timeline.seal(s);
    const x = &s.strips.items[i];
    const j = try alloc.create(Freeze);
    errdefer alloc.destroy(j);
    var arena = std.heap.ArenaAllocator.init(alloc);
    errdefer arena.deinit();
    const a = arena.allocator();
    var tasks: std.ArrayList(Task) = .empty;
    for (x.clips, 0..) |entry, scene| if (entry) |c| try tasks.append(a, .{ .scene = scene, .ticks = c.length(), .loops = Timeline.goesRound(c) });
    if (x.line.items.len > 0) {
        const end = x.line.items[x.line.items.len - 1].end();
        if (s.engine.course().seconds(0, @floatFromInt(end)) > Sound.seconds - 21) return error.FreezeTooLong;
        for (x.line.items) |*b| if (b.long > (Tape.Clip.max_steps - 512) * step) return error.FreezeTooLong;
        // The lanes of the fader have to fit into a clip without a loop.
        const front = try frontOf(a, s, i);
        const scratch = try a.create(Curves);
        for (x.line.items) |*b| if (!unroll(b, front, b.long, 0, scratch)) return error.FreezeLanes;
        try tasks.append(a, .{ .scene = null, .ticks = end, .loops = false });
    }
    if (tasks.items.len == 0) return error.NothingToFreeze;
    var room: [Label.room + 8]u8 = undefined;
    const title = try Bounce.clean(a, s.called(i, &room), 80);
    const folder = try std.fmt.allocPrint(a, "{s}/Frozen", .{s.recorder.folder});
    const speed = s.engine.speed();
    const song = try Project.fork(alloc, s, s.engine.rate);
    errdefer song.destroy();
    const strip = try single(song, i);
    var was = try Was.take(a, s, i);
    errdefer was.release();
    j.* = .{ .io = io, .alloc = alloc, .arena = undefined, .way = way, .track = x.module.id, .song = song, .strip = strip, .speed = speed, .folder = folder, .title = title, .tasks = tasks.items, .was = was };
    j.arena = arena;
    return j;
}
/// Takes all other tracks out of the copy, unless this one hears them, or they move its
/// knobs. Tells where the track is then.
fn single(s: *Session, i: usize) !usize {
    const me = s.strips.items[i].module.id;
    for (s.patch.cables.items) |c| if (!c.muted and s.stripOf(c.to) == i and s.stripOf(c.from) != i) return i;
    for (s.patch.reins.items) |r| if (s.homeOf(s.patch.find(r.to).?) == i and s.homeOf(s.patch.find(r.from).?) != i) return i;
    for (s.patch.modules.items) |m| if (s.homeOf(m) == i) for (s.strips.items, 0..) |*x, t| if (t != i) {
        for (x.clips) |c| if (c) |slot| if (slot.lanes().turnsIn(m.id)) return i;
        for (x.line.items) |*b| if (b.leaf.slot.lanes().turnsIn(m.id)) return i;
    };
    var k = s.strips.items.len;
    while (k > 0) {
        k = @min(k, s.strips.items.len);
        k -= 1;
        if (s.strips.items[k].module.id != me) try s.erase(k);
    }
    return for (s.strips.items, 0..) |*x, at| {
        if (x.module.id == me) break at;
    } else unreachable;
}
/// Main thread. Ends the work first, whatever is left of it. The files stay only if
/// something has come of it.
pub fn destroy(j: *Freeze) void {
    if (j.bounce) |b| b.destroy();
    if (j.thread) |t| t.join();
    for (j.tasks) |*t| if (t.sound) |x| x.release();
    for (j.files.items) |path| std.Io.Dir.cwd().deleteFile(j.io, path) catch {};
    j.was.release();
    j.song.destroy();
    j.arena.deinit();
    j.alloc.destroy(j);
}
/// It ends soon.
pub fn stop(j: *Freeze) void {
    j.stopped = true;
    if (j.bounce) |b| b.stop();
}
pub fn over(j: *const Freeze) bool {
    return j.done;
}
/// Thousandths of the work.
pub fn share(j: *const Freeze) u32 {
    const now = if (j.bounce) |b| b.share.load(.monotonic) else 0;
    return @intCast(@min(1000, (j.at * 1000 + now) / j.tasks.len));
}

/// Main thread, several times a second, until it is over.
pub fn tend(j: *Freeze) void {
    if (j.done) return;
    j.next() catch |e| {
        if (e != error.Cancelled) j.trouble = e;
        j.done = true;
    };
}
fn next(j: *Freeze) !void {
    if (j.thread) |t| {
        if (!j.finished.load(.acquire)) return;
        t.join();
        j.thread = null;
        if (j.missed) |e| return e;
        j.at += 1;
    }
    if (j.bounce) |b| {
        b.tend();
        if (!b.over()) return;
        defer {
            b.destroy();
            j.bounce = null;
        }
        switch (b.state.load(.acquire)) {
            .done => {
                j.path = try j.arena.allocator().dupe(u8, b.made.items[0].path);
                try j.files.append(j.arena.allocator(), j.path);
                j.finished.store(false, .monotonic);
                j.thread = try std.Thread.spawn(.{}, open, .{ j, &j.tasks[j.at] });
                return;
            },
            .cancelled => return error.Cancelled,
            // A clip without a sound becomes none.
            else => if (b.trouble.? != error.Silent) return b.trouble.? else {
                j.at += 1;
            },
        }
    }
    if (j.stopped) return error.Cancelled;
    if (j.at < j.tasks.len) return j.begin(&j.tasks[j.at]);
    if (for (j.tasks) |*t| {
        if (t.sound != null) break false;
    } else true) return error.NothingToFreeze;
    j.done = true;
}
fn begin(j: *Freeze, t: *const Task) !void {
    const s = j.song;
    s.open = .{ .strip = j.strip, .scene = t.scene orelse 0 };
    s.time.front = false;
    s.bounce = .{};
    const o = &s.bounce;
    const rate: i32 = @intFromFloat(@min(96000, @round(s.engine.rate)));
    // What the device runs at, if a file can have it.
    for ([_]Bounce.Options.Id{ .what, .tail, .bits, .level, .dither, .tags }, [_]i32{ @backingInt(@as(Bounce.Options.What, if (t.scene != null) .clip else .loop)), if (t.loops) Bounce.Options.loop else Bounce.Options.quiet, 32, Bounce.Options.same_level, 0, 0 }) |id, v| std.debug.assert(o.set(id, v));
    if (!o.set(.rate, rate)) std.debug.assert(o.set(.rate, 48000));
    var buf: [120]u8 = undefined;
    const name = if (t.scene) |scene| std.fmt.bufPrint(&buf, "{s} {d}", .{ j.title, scene + 1 }) catch j.title else j.title;
    const b = try Bounce.create(j.io, j.alloc, s, .{ .folder = j.folder, .name = name, .only = .{ .strip = j.strip, .speed = j.speed, .part = if (t.scene != null) .{ .scene = t.scene, .ticks = t.ticks } else .{ .from = 0, .ticks = t.ticks } } });
    errdefer b.destroy();
    try b.start();
    j.bounce = b;
}
fn open(j: *Freeze, t: *Task) void {
    if (read.open(j.alloc, j.path)) |x| t.sound = x else |e| j.missed = e;
    j.finished.store(true, .release);
}

/// The modules from the channel of a track on that belong to it. What moves their knobs
/// goes on doing so.
fn frontOf(a: std.mem.Allocator, s: *const Session, i: usize) ![]const u32 {
    var all: std.ArrayList(u32) = .empty;
    try all.append(a, s.strips.items[i].channel.id);
    var k: usize = 0;
    while (k < all.items.len) : (k += 1) for (s.patch.cables.items) |c| {
        if (c.from != all.items[k] or s.stripOf(c.to) != i or std.mem.findScalar(u32, all.items, c.to) != null) continue;
        try all.append(a, c.to);
    };
    return all.items;
}
/// The lanes of these modules, and nothing else.
fn sift(from: *const Curves, ids: []const u32, to: *Curves) void {
    to.* = .{};
    var i = from.firstKnob();
    while (from.from(i)) |curve| : (i += curve.len) {
        const knob = from.knobOf(curve[0].wheel);
        if (std.mem.findScalar(u32, ids, knob.id) != null) _ = to.put(to.place(knob, curve[0].wheel.holds).?, curve);
    }
}
/// The same for a block of the timeline, from its beginning on and as often as its clip
/// goes round in there. `before` is what the new clip has before that. False without room for all of that.
fn unroll(b: *const Timeline.Block, ids: []const u32, long: i64, before: i64, to: *Curves) bool {
    to.* = .{};
    const from = b.leaf.slot.lanes();
    const whole = b.leaf.slot.length();
    const round = Timeline.goesRound(&b.leaf.slot);
    var i = from.firstKnob();
    while (from.from(i)) |curve| : (i += curve.len) {
        const knob = from.knobOf(curve[0].wheel);
        if (std.mem.findScalar(u32, ids, knob.id) == null) continue;
        const w = to.place(knob, curve[0].wheel.holds) orelse return false;
        var list: [Curves.most]Curves.Point = undefined;
        var n: usize = 0;
        var t: i64 = 0;
        while (t < long) {
            const at = if (round) @mod(b.from + t, whole) else b.from + t;
            const span = if (round) @min(whole - at, long - t) else long - t;
            var part: [Curves.most]Curves.Point = undefined;
            const some = Curves.section(curve, @intCast(at), @intCast(at + span - 1), &part) orelse return false;
            if (n + some.len > list.len) return false;
            for (some) |p| {
                list[n] = p;
                list[n].at += @intCast(before + t);
                n += 1;
            }
            t += span;
        }
        if (!to.put(w, list[0..n])) return false;
    }
    return true;
}

/// Main thread, once the work is over. All of it is one thing to take back.
pub fn insert(j: *Freeze, s: *Session) !void {
    const alloc = s.engine.alloc;
    const a = j.arena.allocator();
    Timeline.seal(s);
    var o = indexOf(s, j.track) orelse return error.FreezeChanged;
    try check(s, o);
    if (!try j.was.holds(a, s, o)) return error.FreezeChanged;
    const front = try frontOf(a, s, o);
    var clips: [Session.scenes]?*Session.Slot = @splat(null);
    errdefer for (clips) |c| if (c) |x| s.discard(x);
    var line: Timeline.Line = .empty;
    errdefer Timeline.free(alloc, &line);
    for (j.tasks) |*t| if (t.sound) |sound| if (t.scene) |scene| {
        const old = s.strips.items[o].clips[scene].?;
        const c = try j.wrap(s, sound, 0, old);
        clips[scene] = c;
        const x = &c.body.sound;
        x.loop = t.loops;
        x.warp = if (t.loops) .beats else .off;
        x.steps = steps(if (t.loops) t.ticks else j.ticksOf(sound, 0));
        sift(old.lanes(), front, &x.curves);
    } else try j.lay(s, &line, sound, front);
    try s.history.mark(s);
    const looked = s.time.front;
    const scene = s.open.scene;
    var f = try s.addTrack(.audio);
    o = indexOf(s, j.track).?;
    const x = &s.strips.items[o];
    const y = &s.strips.items[f];
    // Nothing can fail from here on.
    trade(s, x, y, front);
    y.name = x.name;
    y.mode = x.mode;
    y.stem = x.stem;
    y.leader = x.leader;
    x.leader = 0;
    x.under = y.module.id;
    y.clips = clips;
    clips = @splat(null);
    y.line = line;
    line = .empty;
    follow(y, x);
    std.mem.swap(Session.Strip, x, y);
    std.mem.swap(usize, &f, &o);
    j.files.clearRetainingCapacity();
    if (j.way == .commit) try commit(s, f) else try settle(s, f);
    if (looked) Timeline.choose(s, indexOf(s, s.strips.items[f].module.id).?) else s.show(.{ .strip = f, .scene = scene });
    s.history.mark(s) catch {};
}
/// A clip for a sound from one of its frames on. It plays as it is, and is called like
/// the one that it stands for.
fn wrap(j: *const Freeze, s: *Session, sound: *Sound, from: usize, old: *const Session.Slot) !*Session.Slot {
    sound.refs += 1;
    const c = try s.soundSlot(.one(.{ .sound = sound, .from = @intCast(from), .tempo = @intFromFloat(@round(@min(j.speed, 999) * 100)) }));
    var room: [32]u8 = undefined;
    c.name = .from(Session.clipName(old, &room));
    return c;
}
/// So many ticks a sound lasts from there on, if the song keeps its tempo.
fn ticksOf(j: *const Freeze, sound: *const Sound, from: usize) i64 {
    return @intFromFloat(@ceil(@as(f64, @floatFromInt(sound.frames.len - from)) / sound.rate * j.speed / 60 * 960));
}
/// The same on the timeline, from its beginning on.
fn ticksWhole(j: *const Freeze, sound: *const Sound) i64 {
    return @intFromFloat(@ceil(j.song.engine.course().later(0, @as(f64, @floatFromInt(sound.frames.len)) / sound.rate)));
}
fn steps(ticks: i64) u16 {
    return @intCast(std.math.clamp(@divFloor(ticks + step - 1, step), 1, Tape.Clip.max_steps));
}
/// Every block of the old track gets one with its sound. It lasts until the next one
/// begins, or until it is quiet. All of them begin with the song and leave out what is
/// before them, so that nobody hears where one takes over from the other.
fn lay(j: *Freeze, s: *Session, line: *Timeline.Line, sound: *Sound, front: []const u32) !void {
    const alloc = s.engine.alloc;
    const course = j.song.engine.course();
    const old = j.was.line;
    const frameAt = struct {
        fn f(c: anytype, x: *const Sound, tick: i64) usize {
            return @min(x.frames.len, @as(usize, @intFromFloat(@round(c.seconds(0, @floatFromInt(tick)) * x.rate))));
        }
    }.f;
    const all = j.ticksWhole(sound);
    const whole = @max(all, old[old.len - 1].end());
    const fits = whole <= Tape.Clip.max_steps * step;
    for (old, 0..) |*b, k| {
        const most = if (k + 1 < old.len) old[k + 1].at else Timeline.longest;
        const from = frameAt(course, sound, b.at);
        const to = if (k + 1 < old.len) frameAt(course, sound, most) else sound.frames.len;
        const body = frameAt(course, sound, b.end());
        var last = to;
        while (last > from and @reduce(.Max, @abs(sound.frames[last - 1])) < silence) last -= 1;
        // Nothing of this one can be heard.
        if (last == from) continue;
        var end = b.end();
        if (last > body) end = @min(most, @as(i64, @intFromFloat(@ceil(course.later(0, @as(f64, @floatFromInt(last)) / sound.rate) / step))) * step);
        const long = @max(b.long, end - b.at);
        const before: i64 = if (fits) b.at else 0;
        const c = try j.wrap(s, sound, if (fits) 0 else from, &b.leaf.slot);
        defer s.discard(c);
        const x = &c.body.sound;
        x.loop = false;
        x.warp = .off;
        x.steps = steps(if (fits) whole else long);
        if (!unroll(b, front, b.long, before, &x.curves)) return error.FreezeLanes;
        try line.ensureUnusedCapacity(alloc, 1);
        line.appendAssumeCapacity(.{ .id = Timeline.number(s), .at = b.at, .long = @min(long, c.length() - before), .from = before, .leaf = try .create(alloc, c) });
    }
}

/// The new track goes on where the old one was, and the old one rests.
fn follow(to: *Session.Strip, from: *Session.Strip) void {
    to.away = from.away;
    to.launched = if (from.launched) |l| if (to.clips[l] != null) l else null else null;
    if (to.launched == null and from.launched != null) to.away = true;
    const clip, const began = from.current();
    if (clip != 0) switch (to.module.state) {
        .tape => |t| {
            t.gently.store(true, .release);
            t.former.store(began, .release);
        },
        .track => |t| t.former.store(began, .release),
        else => {},
    };
    from.launched = null;
    from.away = false;
}
/// Two tracks change their channels, with all that comes after those, and their places in
/// the rack. What came into a channel before comes into the other one now.
fn trade(s: *Session, x: *Session.Strip, y: *Session.Strip, front: []const u32) void {
    const a = x.channel;
    const b = y.channel;
    // Swap the sound feeding the channel. CV still belongs to the same fader.
    for (s.patch.cables.items) |*c| {
        if (c.input != 0) continue;
        if (c.to == a.id) c.to = b.id else if (c.to == b.id) c.to = a.id;
    }
    // The fresh one leads nowhere.
    var i = s.patch.cables.items.len;
    while (i > 0) {
        i -= 1;
        if (s.patch.cables.items[i].from == b.id) _ = s.patch.cables.orderedRemove(i);
    }
    var row: ?*u8 = null;
    for (s.places.items) |*p| {
        if (std.mem.findScalar(u32, front, p.id) != null) p.owner = y.module.id;
        if (p.id == a.id or p.id == b.id) if (row) |other| std.mem.swap(u8, other, &p.row) else {
            row = &p.row;
        };
        if (p.id == b.id) p.owner = x.module.id;
    }
    x.channel = b;
    y.channel = a;
    std.mem.swap(u8, &x.number, &y.number);
    for ([_]*Session.Strip{ x, y }) |z| if (z.module.state == .track) z.module.state.track.number.store(z.number, .monotonic);
}
fn settle(s: *Session, near: usize) !void {
    const id = s.strips.items[near].module.id;
    for (0..s.strips.items.len) |i| {
        Timeline.settle(s, i);
        s.lead(i);
    }
    Timeline.freshen(s);
    s.open.strip = Groups.shown(s, indexOf(s, id).?);
    s.chill();
    s.balance();
    s.attend();
    try s.engine.publish(&s.patch);
}

/// The old track comes back as it was, and the sound goes. Tells where it is.
pub fn thaw(s: *Session, i: usize) !usize {
    const o = Groups.below(s, i) orelse return error.NotFrozen;
    const x = &s.strips.items[o];
    const y = &s.strips.items[i];
    for (y.clips) |c| if (c) |slot| if (slot.recording() or Recorder.runOf(s, slot.id()) != null) return error.Recording;
    var arena = std.heap.ArenaAllocator.init(s.engine.alloc);
    defer arena.deinit();
    const front = try frontOf(arena.allocator(), s, i);
    Timeline.seal(s);
    try s.history.mark(s);
    const own = y.channel;
    // Whatever has been led through it meanwhile goes through the old one.
    var led: std.ArrayList(usize) = .empty;
    for (s.patch.cables.items, 0..) |c, n| if (Chain.feeds(s, c, i)) try led.append(arena.allocator(), n);
    for (led.items) |n| s.patch.cables.items[n].to = x.channel.id;
    var k = s.patch.cables.items.len;
    while (k > 0) {
        k -= 1;
        const c = s.patch.cables.items[k];
        if (c.to == own.id and c.input == 0 and s.stripOf(c.from) == i and c.from != own.id) _ = s.patch.cables.orderedRemove(k);
    }
    trade(s, y, x, front);
    x.name = y.name;
    x.mode = y.mode;
    x.stem = y.stem;
    x.leader = y.leader;
    x.under = 0;
    y.leader = 0;
    for (s.strips.items) |*z| if (z.leader == y.module.id) {
        z.leader = x.module.id;
    };
    x.folded = y.folded;
    follow(x, y);
    const id = x.module.id;
    std.mem.swap(Session.Strip, x, y);
    s.chill();
    try s.erase(o);
    try settle(s, indexOf(s, id).?);
    s.history.mark(s) catch {};
    return indexOf(s, id).?;
}
/// Only the sound stays.
pub fn commit(s: *Session, i: usize) !void {
    const o = Groups.below(s, i) orelse return error.NotFrozen;
    const x = &s.strips.items[i];
    const id = x.module.id;
    var room: [Label.room + 8]u8 = undefined;
    if (x.name.len == 0) x.name = .from(s.called(o, &room));
    try s.erase(o);
    try settle(s, indexOf(s, id).?);
}
fn indexOf(s: *const Session, id: u32) ?usize {
    return for (s.strips.items, 0..) |*x, i| {
        if (x.module.id == id) break i;
    } else null;
}
