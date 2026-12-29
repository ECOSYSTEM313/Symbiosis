//! Turns the sound of a clip into notes, on a MIDI track of their own beside it. The
//! clip stays as it is.
//!
//! A thread listens. The main thread makes and frees the job, and puts the notes into
//! the song. What was heard stays with the job, so that afterwards somebody can still
//! ask for more of it or for less.
const std = @import("std");
const starling = @import("starling");
const midi = @import("midi");
const Session = @import("session.zig");
const Recorder = @import("recorder.zig");
const Takes = @import("takes.zig");
const Groups = Session.Groups;
const Timeline = Session.Timeline;
const Module = @import("../rack/module.zig");
const Track = @import("../rack/track.zig");
const Curves = Track.Curves;
const Tape = Module.Tape;
const Comp = Tape.Comp;
const Ear = @This();
pub const Way = starling.Way;

/// What the new track is called.
pub const names = std.EnumArray(Way, []const u8).init(.{ .melody = "Melody", .chords = "Chords", .hits = "Drums" });
fn laneOf(w: Way) u2 {
    return switch (w) {
        .melody => 0,
        .chords => 2,
        .hits => Track.drum_lane,
    };
}
/// Who plays them at first.
fn player(w: Way) Session.Item {
    return .{ .kind = switch (w) {
        .melody => .sh101,
        .chords => .reef,
        .hits => .drums,
    } };
}
/// How much of what might be a note is one, from 0 to 1.
pub const usual = 0.5;
/// So many semitones the wheel of an instrument reaches, if nobody has changed that.
const reach = 2;
/// How far, in semitones, the wheel may pass by the voice.
const near = 0.04;

alloc: std.mem.Allocator,
way: Way,
clip: u32,
was: Tape.Clip,
lead: Comp.Take,
song: f64,
thread: ?std.Thread = null,
watch: starling.Watch = .{},
finished: std.atomic.Value(bool) = .init(false),
trouble: ?anyerror = null,
found: starling.Found = .{},
/// The clip that has the notes, once there is one, and what was in it then.
made: u32 = 0,
seal: u64 = 0,
sense: f32 = usual,
/// The wheel goes along with the voice.
bends: bool = false,

/// Main thread. `start` begins with the work.
pub fn create(s: *Session, clip: ?u32, way: Way) !*Ear {
    const id = clip orelse return error.NoSoundToHear;
    const slot = s.clipBy(id) orelse return error.NoSoundToHear;
    if (slot.body != .sound) return error.NoSoundToHear;
    if (slot.recording() or Recorder.runOf(s, id) != null) return error.Recording;
    const c = &slot.body.sound;
    if (c.steps > Track.Clip.max_steps) return error.TooLongForNotes;
    const lead = Takes.leadOf(c) orelse return error.NothingHeard;
    if (s.strips.items.len == Session.max_strips) return error.TooManyTracks;
    const j = try s.engine.alloc.create(Ear);
    j.* = .{ .alloc = s.engine.alloc, .way = way, .clip = id, .was = c.*, .lead = lead, .song = Timeline.speedOf(s, id) };
    j.was.comp.hold();
    return j;
}
/// Main thread. Ends the work first, whatever is left of it.
pub fn destroy(j: *Ear) void {
    j.watch.enough.store(true, .monotonic);
    if (j.thread) |t| t.join();
    j.found.deinit(j.alloc);
    j.was.comp.release();
    j.alloc.destroy(j);
}
pub fn start(j: *Ear) !void {
    j.thread = try std.Thread.spawn(.{}, work, .{j});
}
/// Whether the thread is through with it, and the rest can be read.
pub fn over(j: *const Ear) bool {
    return j.finished.load(.acquire);
}
/// Thousandths of the work.
pub fn share(j: *const Ear) u32 {
    return j.watch.share.load(.monotonic);
}
fn work(j: *Ear) void {
    j.listen() catch |e| {
        j.trouble = e;
    };
    j.finished.store(true, .release);
}
fn listen(j: *Ear) !void {
    // Exactly what the clip plays, with its sections and its pins.
    const frames = try Takes.render(j.alloc, &j.was, j.lead, j.song);
    defer j.alloc.free(frames);
    j.found = try starling.listen(j.alloc, frames, j.lead.sound.?.rate, j.way, &j.watch);
    if (j.found.notes.len == 0) return error.NoNotes;
}

/// Ticks in a second of what was listened to.
fn pace(j: *const Ear) f64 {
    const pitch = if (j.was.warp == .off) @exp2(j.shift() / 12) else 1;
    const tempo = if (j.was.warp == .off) j.song / pitch else @as(f64, @floatFromInt(j.lead.tempo)) / 100;
    return tempo * 960 / 60;
}
/// Semitones that the clip is heard higher than its sound.
fn shift(j: *const Ear) f64 {
    if (j.was.warp == .repitch) return 12 * @log2(j.song * 100 / @as(f64, @floatFromInt(j.lead.tempo)));
    return @as(f64, @floatFromInt(j.was.transpose)) + @as(f64, @floatFromInt(j.was.cents)) / 100;
}
/// How many notes there are for somebody who wants to hear so much.
pub fn count(j: *const Ear, sense: f32) usize {
    var n: usize = 0;
    for (j.found.notes) |*x| n += @intFromBool(starling.counts(x, sense));
    return n;
}
/// Writes the notes into a clip, instead of all that was there.
fn fill(j: *const Ear, c: *Track.Clip) !void {
    const long = c.length();
    const per = j.pace();
    const lane = laneOf(j.way);
    const up: i32 = if (j.way == .hits) 0 else @intFromFloat(@round(j.shift() + j.found.tuning));
    // The surest ones, if there are more than fit.
    var sense = j.sense;
    while (j.count(sense) > Track.Clip.max_played) sense -= 0.02;
    c.count = 0;
    for (j.found.notes) |*n| {
        if (!starling.counts(n, sense)) continue;
        const a: i64 = @intFromFloat(@round(n.start * per));
        const b = @max(a + 30, @as(i64, @intFromFloat(@round(n.end * per))));
        // The last moments belong to the next time around. And what plays backwards
        // begins with its end.
        const from = @max(0, if (j.was.reverse) long - b else a);
        const to = @min(long, if (j.was.reverse) long - a else b);
        const pitch = @as(i32, n.pitch) + up;
        if (from >= long or to <= from or pitch < 0 or pitch > 127) continue;
        _ = c.add(.{ .start = @intCast(from), .length = @intCast(to - from), .lane = lane, .pitch = @intCast(pitch), .velocity = n.velocity });
    }
    if (c.count == 0) return error.NoNotes;
    c.curves.dropWheels();
    if (j.bends and j.way == .melody) try j.bend(c, up);
    c.version +%= 1;
}
/// The wheel follows the voice within each note, and rests between them.
fn bend(j: *const Ear, c: *Track.Clip, up: i32) !void {
    const w = Curves.Wheel.of(laneOf(j.way), midi.bend, null);
    var all: std.ArrayList(Curves.Point) = .empty;
    defer all.deinit(j.alloc);
    const long = c.length();
    const per = j.pace();
    for (c.notes()) |n| {
        const first = all.items.len;
        for (0..j.found.line.len) |i| {
            // In the order of the clip.
            const p = &j.found.line[if (j.was.reverse) j.found.line.len - 1 - i else i];
            const at = if (j.was.reverse) long - @as(i64, @intFromFloat(@round(p.at * per))) else @as(i64, @intFromFloat(@round(p.at * per)));
            if (at < n.start or at >= n.start + n.length) continue;
            const off = p.pitch + @as(f32, @floatFromInt(up)) - @as(f32, @floatFromInt(n.pitch));
            // Where it comes from another note, that is not a bend of this one.
            const value = Curves.valueOf(std.math.clamp(off, -1.2, 1.2) / reach);
            if (all.items.len > first and all.items[all.items.len - 1].at == at) continue;
            // The note begins where the voice already is.
            if (all.items.len == first and at > n.start) try all.append(j.alloc, .{ .at = n.start, .value = value, .wheel = w });
            try all.append(j.alloc, .{ .at = @intCast(at), .value = value, .wheel = w });
        }
    }
    // Two corners on one tick are none, and a line needs one before each step.
    var n: usize = 0;
    for (all.items) |p| if (n == 0 or p.at > all.items[n - 1].at) {
        all.items[n] = p;
        n += 1;
    };
    all.shrinkRetainingCapacity(n);
    // Thin them until there is room for all.
    var loose: f64 = near / @as(f64, reach) * Curves.full;
    while (loose < Curves.full) : (loose *= 2) {
        const some = try thin(j.alloc, all.items, loose);
        defer j.alloc.free(some);
        if (some.len <= Curves.most / 2 and c.curves.put(w, some)) return;
    }
}
/// Leaves out what a straight line passes by this closely: Douglas and Peucker.
fn thin(alloc: std.mem.Allocator, all: []const Curves.Point, loose: f64) ![]Curves.Point {
    if (all.len < 3) return alloc.dupe(Curves.Point, all);
    const keep = try alloc.alloc(bool, all.len);
    defer alloc.free(keep);
    @memset(keep, false);
    keep[0] = true;
    keep[all.len - 1] = true;
    var open: std.ArrayList([2]usize) = .empty;
    defer open.deinit(alloc);
    try open.append(alloc, .{ 0, all.len - 1 });
    while (open.pop()) |x| {
        const a, const b = x;
        var worst: usize = a;
        var far = loose;
        for (a + 1..b) |i| {
            const way = fl(all[i].at - all[a].at) / fl(all[b].at - all[a].at);
            const off = @abs(fl(all[i].value) - fl(all[a].value) - (fl(all[b].value) - fl(all[a].value)) * way);
            if (off > far) {
                far = off;
                worst = i;
            }
        }
        if (worst == a) continue;
        keep[worst] = true;
        try open.append(alloc, .{ a, worst });
        try open.append(alloc, .{ worst, b });
    }
    var out: std.ArrayList(Curves.Point) = .empty;
    errdefer out.deinit(alloc);
    for (all, keep) |p, k| if (k) try out.append(alloc, p);
    return out.toOwnedSlice(alloc);
}
fn fl(v: anytype) f64 {
    return @floatFromInt(v);
}
/// Tells whether somebody has changed the notes since.
fn sealOf(c: *const Track.Clip) u64 {
    var h = std.hash.Wyhash.init(c.count);
    for (c.notes()) |n| for ([_]u32{ n.start, n.length, n.lane, n.pitch, n.velocity, n.chance, n.condition, n.chance_group, n.repeats, n.offset, @intFromBool(n.backwards) }) |v| h.update(std.mem.asBytes(&v));
    for (c.curves.all()) |p| for ([_]i32{ @bitCast(p.at), p.value, p.bend }) |v| h.update(std.mem.asBytes(&v));
    return h.final();
}

/// Main thread, once the work is over: a new track with the notes, right behind that
/// of the sound. All of it is one thing to take back.
pub fn insert(j: *Ear, s: *Session) !void {
    Timeline.seal(s);
    const old = s.clipBy(j.clip) orelse return error.ClipGone;
    if (old.body != .sound) return error.ClipGone;
    const now = &old.body.sound;
    const free = now.warp == .off or now.warp == .repitch;
    if (!now.comp.alike(&j.was.comp) or now.steps != j.was.steps or now.warp != j.was.warp or now.transpose != j.was.transpose or now.cents != j.was.cents or now.reverse != j.was.reverse or free and Timeline.speedOf(s, j.clip) != j.song) return error.ClipChanged;
    const name = old.name;
    const spot = s.spotOf(j.clip);
    const me = if (spot) |x| x.strip else Timeline.find(s, j.clip).?.strip;
    try s.history.mark(s);
    const looks = .{ s.open, s.time.front, s.time.open };
    const source = s.strips.items[me].module;
    const added = try s.addTrack(.midi);
    const mine = s.strips.items[added].module;
    errdefer {
        s.removeStrip(indexOf(s, mine)) catch {};
        s.open = looks[0];
        s.time.front = looks[1];
        s.time.open = looks[2];
    }
    _ = try s.load(added, player(j.way), null);
    s.strips.items[added].name = .from(names.get(j.way));
    // It stands beside the other one, also in a group. One that leads others keeps
    // them together.
    const at = indexOf(s, source);
    const into = if (Groups.over(s, at)) |g| s.strips.items[g].module.id else 0;
    const i = Groups.move(s, added, .{ .before = Groups.end(s, at), .into = into }) catch |e| if (e == error.Nested) added else return e;
    const slot = try s.blankSlot(i);
    var kept = false;
    errdefer if (!kept) s.discard(slot);
    const c = &slot.body.notes.clip;
    c.steps = j.was.steps;
    c.silent = 0;
    slot.name = name;
    try j.fill(c);
    j.made = c.id;
    j.seal = sealOf(c);
    if (spot) |x| {
        const y = &s.strips.items[i];
        y.clips[x.scene] = slot;
        kept = true;
        // Who hears the sound hears the notes from the next bar on.
        if (s.strips.items[indexOf(s, source)].launched == x.scene and s.engine.where() != null) s.launch(.{ .strip = i, .scene = x.scene });
    } else {
        const leaf = try Timeline.Leaf.create(s.engine.alloc, slot);
        errdefer leaf.release();
        // Notes follow the timing of the take. Its fades belong to the audio alone.
        const audio = Timeline.at(s, Timeline.find(s, j.clip).?);
        const b = Timeline.Block{ .id = Timeline.number(s), .leaf = leaf, .at = audio.at, .long = audio.long, .from = audio.from };
        try Timeline.lay(s.engine.alloc, &s.strips.items[i].line, b, s);
        j.made = b.id;
        kept = true;
        s.discard(slot);
        Timeline.settle(s, i);
    }
    s.balance();
    // What somebody looks at stays open.
    if (spot) |x| s.show(.{ .strip = indexOf(s, source), .scene = x.scene }) else Timeline.show(s, j.clip) catch {};
    s.history.mark(s) catch {};
}
/// Whether the notes are still there as they were written.
pub const State = enum { gone, changed, there };
pub fn state(j: *const Ear, s: *const Session) State {
    if (j.made == 0) return .gone;
    const x = s.clipBy(j.made) orelse return .gone;
    if (x.body != .notes) return .gone;
    return if (sealOf(&x.body.notes.clip) == j.seal) .there else .changed;
}
/// Main thread: the same notes, but more of them or fewer, with the wheel or without.
pub fn again(j: *Ear, s: *Session, sense: f32, bends: bool) !void {
    switch (j.state(s)) {
        .gone => return error.NotesGone,
        .changed => return error.NotesChanged,
        .there => {},
    }
    const slot = s.benchBy(j.made) orelse return error.OutOfMemory;
    const before = .{ j.sense, j.bends };
    j.sense = std.math.clamp(sense, 0.05, 1);
    j.bends = bends;
    const c = &slot.body.notes.clip;
    const old = try s.engine.alloc.create(Track.Clip);
    defer s.engine.alloc.destroy(old);
    old.* = c.*;
    j.fill(c) catch |e| {
        c.* = old.*;
        j.sense, j.bends = before;
        return e;
    };
    j.seal = sealOf(c);
    s.changed(j.made);
}
fn indexOf(s: *const Session, m: *const Module) usize {
    return for (s.strips.items, 0..) |*x, i| {
        if (x.module == m) break i;
    } else unreachable;
}
