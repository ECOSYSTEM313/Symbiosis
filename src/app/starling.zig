//! Turns the sound of a clip into notes, on a MIDI track of their own beside it. The
//! clip stays as it is.
//!
//! A thread listens. The main thread makes and frees the job, and puts the notes into
//! the song. What was heard stays with the job, so that afterwards somebody can still
//! ask for more of it or for less.
const std = @import("std");
const starling = @import("starling");
const CL1 = @import("cl1_analysis.zig");
const midi = @import("midi");
const Session = @import("session.zig");
const Recorder = @import("recorder.zig");
const Takes = @import("takes.zig");
const Beside = @import("beside.zig");
const Timeline = Session.Timeline;
const Module = @import("../rack/module.zig");
const Track = @import("../rack/track.zig");
const Curves = Track.Curves;
const Tape = Module.Tape;
const Comp = Tape.Comp;
const Ear = @This();
pub const Way = starling.Way;
pub const Method = enum { starling, cl1_pitch, cl1_voice };

/// What the new track is called.
pub const names = std.EnumArray(Way, []const u8).init(.{ .melody = "Melody", .bass = "Bass", .chords = "Chords", .hits = "Drums" });
fn laneOf(w: Way) u2 {
    return switch (w) {
        .melody => 0,
        .bass => 1,
        .chords => 2,
        .hits => Track.drum_lane,
    };
}
/// Who plays them at first.
fn player(w: Way) Session.Item {
    return .{ .kind = switch (w) {
        .melody, .bass => .sh101,
        .chords => .reef,
        .hits => .drums,
    } };
}
/// The synthesizer with one voice sounds an octave below its keys, as the old one did. Who
/// gives it notes that were heard or written wants them where they are.
pub fn pitched(m: *Module) void {
    if (m.kind == .sh101) std.debug.assert(m.setNamed("RANGE", 2));
}
/// How much of what might be a note is one, from 0 to 1.
pub const usual = 0.5;
/// So many semitones the wheel of an instrument reaches, if nobody has changed that.
const reach = 2;
/// How far, in semitones, the wheel may pass by the voice.
const near = 0.04;

alloc: std.mem.Allocator,
way: Way,
method: Method = .starling,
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
/// The new track keeps still until somebody wants to hear it, as when the sound that
/// its notes come from is heard anyway.
muted: bool = false,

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
    try j.watch.pass(0, 1);
    const rate = j.lead.sound.?.rate;
    j.found = switch (j.method) {
        .starling => try starling.listen(j.alloc, frames, rate, j.way, &j.watch),
        .cl1_pitch, .cl1_voice => try CL1.listen(j.alloc, frames, rate, j.method == .cl1_voice, &j.watch),
    };
    if (j.found.notes.len == 0) return error.NoNotes;
    if (j.method != .starling and j.found.notes.len > Track.Clip.max_played) return error.TooManyDetectedNotes;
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
    while (j.count(sense) > Track.Clip.max_played) {
        if (sense <= 0) return error.TooManyDetectedNotes;
        sense -= 0.02;
    }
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
    if (j.bends and (j.way == .melody or j.way == .bass)) try j.bend(c, up);
    c.version +%= 1;
}
/// The wheel follows the voice within each note, and rests between them.
fn bend(j: *const Ear, c: *Track.Clip, up: i32) !void {
    const w = Curves.Wheel.of(laneOf(j.way), midi.bend, null);
    var all: std.ArrayList(Curves.Point) = .empty;
    defer all.deinit(j.alloc);
    const long = c.length();
    const per = j.pace();
    // Both sets of events are ordered. Visit the points only once for
    // non-overlapping notes, including long CL1 performances.
    var next: usize = 0;
    for (c.notes()) |n| {
        const first = all.items.len;
        for (next..j.found.line.len) |i| {
            // In the order of the clip.
            const p = &j.found.line[if (j.was.reverse) j.found.line.len - 1 - i else i];
            const at = if (j.was.reverse) long - @as(i64, @intFromFloat(@round(p.at * per))) else @as(i64, @intFromFloat(@round(p.at * per)));
            if (at < n.start) {
                next = i + 1;
                continue;
            }
            if (at >= n.start + n.length) break;
            const off = p.pitch + @as(f32, @floatFromInt(up)) - @as(f32, @floatFromInt(n.pitch));
            // Where it comes from another note, that is not a bend of this one.
            const limit: f32 = if (j.method == .starling) 1.2 else reach;
            const value = Curves.valueOf(std.math.clamp(off, -limit, limit) / reach);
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
    if (j.watch.enough.load(.monotonic)) return error.Enough;
    Timeline.seal(s);
    const old = s.clipBy(j.clip) orelse return error.ClipGone;
    if (old.body != .sound) return error.ClipGone;
    const now = &old.body.sound;
    const free = now.warp == .off or now.warp == .repitch;
    if (!now.comp.alike(&j.was.comp) or now.steps != j.was.steps or now.warp != j.was.warp or now.transpose != j.was.transpose or now.cents != j.was.cents or now.reverse != j.was.reverse or free and Timeline.speedOf(s, j.clip) != j.song) return error.ClipChanged;
    j.made = try Beside.lay(s, j.clip, j);
    j.seal = sealOf(&s.clipBy(j.made).?.body.notes.clip);
}
// What `Beside` asks for.
pub fn trackName(j: *const Ear) []const u8 {
    return switch (j.method) {
        .starling => names.get(j.way),
        .cl1_pitch => "CL1 Pitch",
        .cl1_voice => "CL1 Voice",
    };
}
pub fn equip(j: *const Ear, s: *Session, track: usize) !void {
    pitched(try s.load(track, player(j.way), null));
    if (j.muted) s.strips.items[track].channel.set(2, 1);
}
pub fn write(j: *const Ear, c: *Track.Clip) !void {
    c.steps = j.was.steps;
    try j.fill(c);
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
