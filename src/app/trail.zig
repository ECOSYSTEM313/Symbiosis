//! Records straight onto the timeline. What somebody plays goes into the clips that
//! lie there, and where nothing lies it gets a clip of its own, which grows for as
//! long as the song goes on. Sounds come to their places once they are over, and lie
//! on top of what was there. If the loop is on, each time around is a take of one and
//! the same clip. All of that is one thing to take back. Main thread only.
const std = @import("std");
const Session = @import("session.zig");
const Timeline = @import("timeline.zig");
const Recorder = @import("recorder.zig");
const Tempo = @import("../rack/tempo.zig");
const Scribe = @import("scribe.zig");
const Module = @import("../rack/module.zig");
const Track = @import("../rack/track.zig");
const Tape = Module.Tape;
const Comp = Tape.Comp;
const Sound = Tape.Sound;
const Leaf = Timeline.Leaf;
const Line = Timeline.Line;
const Trail = @This();
const bar = Track.bar;
const step = Track.ticks_per_step;

/// Records, or waits for what the tracks have still to say.
pub const State = enum { off, on, ends };
/// A clip that was made of what somebody plays, by its number. One in the loop is as
/// long as that, and the others grow with the song.
const Grown = struct { id: u32, framed: bool };
/// So often somebody listens before the tracks have to be done, and so often at least.
const patience = 60;
const haste = 3;
/// Ticks. Whoever is not earlier than this means what comes next.
const early = 60;

state: State = .off,
/// REC on the timeline has begun it, and not one in the grid.
begun: bool = false,
left: usize = 0,
/// There is a track that plays notes, and none of them has anything more to say.
notes: bool = false,
quiet: bool = false,
grown: std.ArrayList(Grown) = .empty,
/// A clip has got more than one take, until somebody has said so.
news: bool = false,

pub fn deinit(t: *Trail, alloc: std.mem.Allocator) void {
    t.grown.deinit(alloc);
}
/// Something is recorded, or not yet where it belongs.
pub fn on(t: *const Trail) bool {
    return t.state != .off or t.grown.items.len > 0;
}
/// A track goes along the timeline although nothing lies there, because something
/// will.
pub fn wants(t: *const Trail, s: *const Session, i: usize) bool {
    if (!t.begun) return false;
    const x = &s.strips.items[i];
    return switch (x.sort()) {
        .midi => i == s.open.strip or Session.Ears.own(s, i),
        .audio => Recorder.along(s, i) != null,
        .back, .group => false,
    };
}

/// REC on the timeline. What is recorded: the open MIDI track and those with a device
/// of their own, and the audio tracks that wait for it. If none does, the open one.
pub fn begin(s: *Session) !void {
    const t = &s.trail;
    if (t.on()) return error.Recording;
    var tapes: [Session.max_strips]usize = undefined;
    var n: usize = 0;
    const armed = for (s.strips.items) |*x| {
        if (x.sort() == .audio and x.armed) break true;
    } else false;
    var notes = false;
    for (s.strips.items, 0..) |*x, i| switch (x.sort()) {
        .midi => notes = notes or i == s.open.strip or Session.Ears.own(s, i),
        .audio => if (x.armed or !armed and i == s.open.strip) {
            tapes[n] = i;
            n += 1;
        },
        .back, .group => {},
    };
    if (!notes and n == 0) return error.NothingToRecord;
    const l = &s.time.loop;
    const here = if (s.engine.playing.load(.monotonic)) Timeline.place(s) else s.time.start;
    if (s.time.punch and !l.on and here >= l.to) return error.PunchIsOver;
    // This much is there before.
    if (!s.hands.writing()) try s.history.mark(s);
    try Recorder.prepare(s, tapes[0..n]);
    // Nothing can fail from here on.
    t.* = .{ .state = .on, .begun = true, .notes = notes, .grown = t.grown };
    if (Timeline.returns(s)) s.backAll();
    for (0..s.strips.items.len) |i| if (t.wants(s, i) and !s.follows(i)) s.back(i);
    s.capture = true;
    s.arm();
    follows(s);
    Recorder.go(s, here);
    Timeline.tell(s);
    Timeline.countIn(s);
    s.engine.perform(true);
}
/// REC once more. The song goes on.
pub fn end(s: *Session) void {
    const t = &s.trail;
    if (t.state != .on) return;
    t.state = .ends;
    t.left = patience;
    s.capture = false;
    s.arm();
    Recorder.enough(s);
}
/// Playback learns which tracks go along the timeline now.
pub fn follows(s: *Session) void {
    for (0..s.strips.items.len) |i| if (s.follows(i) != s.led(i)) s.lead(i);
}
/// Comes before what was recorded is filed: what a track has said until it was done is
/// there then.
pub fn listen(s: *Session) void {
    s.trail.quiet = for (s.strips.items) |*x| {
        if (x.sort() == .midi and x.module.state.track.taking.load(.acquire)) break false;
    } else true;
}
/// Goes along with playback. True if all of it is on the timeline now.
pub fn follow(s: *Session) bool {
    const t = &s.trail;
    if (!t.on()) return false;
    follows(s);
    const l = &s.time.loop;
    switch (t.state) {
        // Somebody records in the grid, and other tracks go along the timeline.
        .off => if (s.capture) return grow(s) else {
            t.state = .ends;
            t.left = patience;
        },
        .on => {
            const over = if (s.time.punch and !l.on) if (s.engine.place()) |here| here >= @as(f64, @floatFromInt(l.to)) else false else false;
            if (over or !s.engine.playing.load(.monotonic) or !t.notes and t.grown.items.len == 0 and !Recorder.trails(s)) end(s) else return grow(s);
        },
        .ends => {},
    }
    t.left -|= 1;
    if (t.left > 0 and (!t.quiet or t.left + haste > patience or Recorder.trails(s) or Scribe.waits(s))) return false;
    // Whatever has never begun.
    Recorder.forget(s);
    finish(s);
    return true;
}
/// The project is left. What was recorded until now counts.
pub fn settle(s: *Session) void {
    if (!s.trail.on()) return;
    end(s);
    Scribe.settle(s);
    Recorder.settle(s);
    finish(s);
}
/// All of it is there. The clips of what was played end with the bar of their last
/// note.
fn finish(s: *Session) void {
    const t = &s.trail;
    Timeline.seal(s);
    for (t.grown.items) |g| trim(s, g);
    t.grown.clearRetainingCapacity();
    t.state = .off;
    t.begun = false;
    Timeline.tell(s);
    Timeline.freshen(s);
    follows(s);
    if (!s.hands.writing()) s.history.mark(s) catch {};
}
fn trim(s: *Session, g: Grown) void {
    const r = Timeline.find(s, g.id) orelse return;
    const b = Timeline.at(s, r);
    const c = &b.leaf.slot.body.notes.clip;
    if (c.count == 0 and c.curves.count == 0) return Timeline.remove(s, g.id);
    if (g.framed) return;
    var tip: i64 = 0;
    for (c.notes()) |*n| tip = @max(tip, n.start + n.length);
    for (c.curves.all()) |*p| tip = @max(tip, @min(p.at, c.length() - 1) + @as(i64, 1));
    resize(s, r, s.time.meters.ceil(b.origin() + tip)) catch {};
}
/// Its clip gets as long as the block.
fn resize(s: *Session, r: Timeline.Ref, to: i64) !void {
    const b = Timeline.at(s, r);
    const line = s.strips.items[r.strip].line.items;
    const next = if (r.index + 1 < line.len) line[r.index + 1].at else Timeline.longest;
    const last = @min(to, next, b.origin() + Track.Clip.max_steps * step);
    if (last == b.end() or last - b.at < Timeline.shortest) return;
    const id = b.id;
    const c = try Timeline.bench(s, id);
    c.body.notes.clip.steps = @intCast(@divFloor(last - b.origin() + step - 1, step));
    b.long = last - b.at;
    Timeline.changed(s, id);
    Timeline.settle(s, r.strip);
}
/// What grows is always a bar ahead of the song. Nothing new for the picture in that.
fn grow(s: *Session) bool {
    const t = &s.trail;
    const here = if (s.engine.where() != null) Timeline.place(s) else return false;
    var i = t.grown.items.len;
    while (i > 0) {
        i -= 1;
        const g = t.grown.items[i];
        const r = Timeline.find(s, g.id) orelse {
            _ = t.grown.swapRemove(i);
            continue;
        };
        const b = Timeline.at(s, r);
        if (!g.framed and here >= b.at and here < b.end() and b.end() - here < s.time.meters.at(here).end - s.time.meters.at(here).start) resize(s, r, s.time.meters.at(b.end()).end) catch {};
    }
    return false;
}
/// Whether a clip still grows.
pub fn grows(t: *const Trail, id: u32) bool {
    for (t.grown.items) |g| if (g.id == id) return !g.framed;
    return false;
}

/// Where on the timeline a key belongs that went down `start` ticks after `home`, while
/// this clip played or none. Whoever is only a little too early means what comes next,
/// unless they let go before that. Null if it means what is not recorded any more.
pub fn goal(s: *const Session, i: usize, clip: u32, home: i64, start: f64, long: f64) ?i64 {
    const l = &s.time.loop;
    const punches = s.time.punch and s.trail.begun;
    // Who plays along hears all of it a little later than it is played.
    var place = fl(home) + if (Timeline.find(s, clip)) |r| @max(start, fl(Timeline.at(s, r).at - home)) else @max(0, start);
    if (punches) place = @max(place, fl(l.from));
    const was: i64 = @intFromFloat(@floor(place));
    const here = Timeline.under(s, i, was);
    if (here == null and roomy(s, i, was) != was) return roomy(s, i, was);
    const first, const last = if (here) |b| .{ b.at, roomy(s, i, b.end()) } else gap(s, i, was);
    if (s.snap) {
        const grid = fl(if (here) |b| b.origin() else home);
        place = @max(fl(first), grid + @round((place - grid) / step) * step);
    } else {
        const edge = fl(if (was < l.to) @min(last, l.to) else last);
        if (edge - place <= early and long > 2 * (edge - place)) place = edge;
    }
    var at: i64 = @intFromFloat(@round(place));
    if (was >= l.from and was < l.to and at >= l.to) {
        if (l.on) at -= l.to - l.from else if (punches) return null;
    }
    return roomy(s, i, at);
}
/// This place, unless it is in a gap that is too narrow for a clip. Then it is where the
/// next one begins.
fn roomy(s: *const Session, i: usize, place: i64) i64 {
    if (Timeline.under(s, i, place) != null) return place;
    const first, const last = gap(s, i, place);
    return if (last - first < Timeline.shortest) last else place;
}
/// From where to where nothing lies around a place.
fn gap(s: *const Session, i: usize, place: i64) [2]i64 {
    var lo: i64 = 0;
    for (s.strips.items[i].line.items) |*b| {
        if (b.at > place) return .{ lo, b.at };
        lo = @max(lo, b.end());
    }
    return .{ lo, Timeline.longest };
}
/// The clip at a place of a MIDI track. If nothing lies there, a new one does from now
/// on. Null if there is no room for it.
pub fn reach(s: *Session, i: usize, place: i64) ?u32 {
    if (Timeline.under(s, i, place)) |b| return b.id;
    return make(s, i, place) catch null;
}
fn make(s: *Session, i: usize, place: i64) !u32 {
    const alloc = s.engine.alloc;
    const t = &s.trail;
    // Nothing must be lost that is only on a bench.
    Timeline.seal(s);
    var lo, var hi = gap(s, i, place);
    // It has grown up to here, and nobody has looked after it for a moment.
    if (lo > 0 and place - lo < 2 * bar) if (Timeline.under(s, i, lo - 1)) |b| if (t.grows(b.id)) {
        const id = b.id;
        try resize(s, Timeline.find(s, id).?, s.time.meters.at(s.time.meters.at(place).end).end);
        if (Timeline.under(s, i, place)) |x| if (x.id == id) return id;
    };
    const l = &s.time.loop;
    const inside = (l.on or s.time.punch and t.begun) and place >= l.from and place < l.to and @min(hi, l.to) - @max(lo, l.from) >= Timeline.shortest;
    if (inside) {
        lo = @max(lo, l.from);
        hi = @min(hi, l.to);
    }
    const whole = Track.Clip.max_steps * step;
    const framed = inside and hi - @divFloor(lo, step) * step <= whole;
    var first = if (framed) lo else @max(lo, s.time.meters.at(place).start);
    // Too little is left of this bar.
    if (hi - first < Timeline.shortest) first = @max(lo, s.time.meters.at(first - 1).start);
    const origin = if (framed) @divFloor(first, step) * step else s.time.meters.at(first).start;
    const last = if (framed) hi else @min(hi, s.time.meters.at(s.time.meters.at(origin).end).end);
    if (last - first < Timeline.shortest) return error.TimelineFull;
    try Timeline.room(s, 1);
    try t.grown.ensureUnusedCapacity(alloc, 1);
    const c = try s.blankSlot(i);
    defer s.discard(c);
    c.body.notes.clip.meter = s.time.meters.at(origin).meter;
    c.body.notes.clip.steps = @intCast(@divFloor(last - origin + step - 1, step));
    const leaf = try Leaf.create(alloc, c);
    errdefer leaf.release();
    const id = Timeline.number(s);
    try Timeline.lay(alloc, &s.strips.items[i].line, .{ .id = id, .at = first, .long = last - first, .from = first - origin, .leaf = leaf }, s);
    t.grown.appendAssumeCapacity(.{ .id = id, .framed = framed });
    Timeline.settle(s, i);
    Timeline.freshen(s);
    // Whoever plays wants to see it.
    if (i == s.open.strip and s.time.front and s.time.open == null) Timeline.show(s, id) catch {};
    return id;
}
/// A clip that has grown until it was full goes on as another one, from the bar of this
/// place on. Null if it is none of these.
pub fn part(s: *Session, id: u32, place: i64) ?u32 {
    const t = &s.trail;
    if (!t.grows(id)) return null;
    Timeline.seal(s);
    const i = Timeline.find(s, id).?.strip;
    const cut = s.time.meters.at(place).start;
    t.grown.ensureUnusedCapacity(s.engine.alloc, 1) catch return null;
    if (!(Timeline.split(s, .{ .from = cut, .to = cut, .first = i, .last = i }) catch return null)) return null;
    const new = Timeline.under(s, i, cut).?.id;
    t.grown.appendAssumeCapacity(.{ .id = new, .framed = false });
    // Each keeps the notes that it plays.
    for ([_]u32{ id, new }) |k| {
        const b = Timeline.at(s, Timeline.find(s, k).?).*;
        const c = &(Timeline.bench(s, k) catch return null).body.notes.clip;
        var n: usize = 0;
        for (c.played[0..c.count]) |x| if (x.start >= b.from and x.start < b.from + b.long) {
            c.played[n] = x;
            n += 1;
        };
        c.count = n;
        Timeline.changed(s, k);
    }
    return new;
}

/// A part of what was recorded in which the song went on without a leap: frames of the
/// sound, and the places on the timeline where they belong.
const Stretch = struct {
    first: f64,
    last: f64,
    from: f64,
    to: f64,
    course: ?Tempo.Course = null,

    fn at(x: *const Stretch, place: f64) f64 {
        const ratio = if (x.course) |c| c.seconds(x.from, place) / c.seconds(x.from, x.to) else (place - x.from) / (x.to - x.from);
        return x.first + ratio * (x.last - x.first);
    }
};
/// Ticks. Places that are closer than that are the same.
fn near(a: f64, b: f64) bool {
    return @abs(a - b) < 1;
}
/// What was recorded on an audio track comes to its places. What was played later lies
/// on top.
pub fn lay(s: *Session, k: *const Recorder.Reel, frames: usize) !void {
    const alloc = s.engine.alloc;
    const i = for (s.strips.items, 0..) |*x, i| {
        if (x.module == k.module) break i;
    } else return;
    const live = &k.sound.live;
    const marks = live.rounds.load(.acquire);
    const course = s.engine.course();
    const local = s.engine.measured.load(.monotonic) == 0;
    var all: [live.marks.len]Stretch = undefined;
    var n: usize = 0;
    for (0..marks) |j| {
        const first = live.marks[j].load(.monotonic);
        const last = @min(frames, if (j + 1 < marks) live.marks[j + 1].load(.monotonic) else frames);
        if (last <= first) break;
        var x = Stretch{ .first = fl(first), .last = fl(last), .from = @bitCast(live.places[j].load(.monotonic)), .to = @bitCast(live.ends[j].load(.monotonic)) };
        // Nobody has said yet where it ends.
        if (j + 1 == marks and !live.over.load(.acquire)) {
            const seconds = (x.last - x.first) / k.sound.rate;
            x.to = if (local) course.later(x.from, seconds) else x.from + seconds * s.engine.speed() * Tempo.unit;
        }
        if (x.to - x.from < 1) continue;
        // The first take can include silence back to the bar or the loop.
        const start = s.time.meters.at(@intFromFloat(@floor(@max(0, x.from)))).start;
        const before = if (s.time.loop.on and x.from >= fl(s.time.loop.from)) @min(start, s.time.loop.from) else start;
        if (local and course.ramps(fl(before), x.to)) x.course = course;
        all[n] = x;
        n += 1;
    }
    if (n == 0) return;
    const sound = try k.sound.keep(frames);
    defer sound.release();
    var line = try Timeline.copied(alloc, s.strips.items[i].line.items);
    defer Timeline.free(alloc, &line);
    const from = fl(s.time.loop.from);
    const to = fl(s.time.loop.to);
    var j: usize = 0;
    while (j < n) {
        // Those that go round the loop, one right after the other.
        const first = j;
        while (j + 1 < n and near(all[j].to, to) and near(all[j + 1].from, from)) j += 1;
        j += 1;
        const run = all[first..j];
        const head = &run[0];
        const tail = &run[run.len - 1];
        const whole = for (run) |*x| {
            if (x.from < from + 1 and x.to > to - 1) break true;
        } else false;
        if (!whole or run.len == 1 and !(near(head.from, from) and near(head.to, to))) {
            for (run) |*x| try put(s, k, sound, &line, x, x.from, x.to);
            continue;
        }
        // What comes before the loop, and what goes on after somebody has switched it off.
        if (head.from < from - 1) try put(s, k, sound, &line, head, head.from, from);
        try circle(s, k, sound, &line, run);
        if (tail.to > to + 1) try put(s, k, sound, &line, tail, to, tail.to);
    }
    std.mem.swap(Line, &line, &s.strips.items[i].line);
    Timeline.settle(s, i);
    Timeline.freshen(s);
}
/// A part of it as a block, or several if it is longer than a clip can be. The clip
/// begins with the bar, and the block where the recording did.
fn put(s: *Session, k: *const Recorder.Reel, sound: *Sound, line: *Line, x: *const Stretch, a: f64, b: f64) !void {
    var at: i64 = @intFromFloat(@ceil(a - 0.001));
    const over = @min(Timeline.longest, @as(i64, @intFromFloat(@floor(b + 0.001))));
    while (over - at >= Timeline.shortest) {
        const with_bar = s.time.meters.at(at).start;
        const origin = if (x.at(fl(with_bar)) > -1) with_bar else at;
        const last = @min(over, origin + Tape.Clip.max_steps * step);
        const first = @max(0, @round(x.at(fl(origin))));
        const tempo = Recorder.tempoOf(k, @intFromFloat(@max(1, @round(x.at(fl(last)) - first))), fl(last - origin));
        sound.refs += 1;
        const c = try s.soundSlot(.one(.{ .sound = sound, .from = @intFromFloat(first), .tempo = tempo }));
        defer s.discard(c);
        try block(s, line, c, at, last - at, at - origin, last - origin);
        at = last;
    }
}
/// One clip with all rounds of the loop, each of them a take. If one lies there already
/// that was recorded in the same way, it gets them as well. The last whole round is
/// heard, unless somebody has put together what is. One that was broken off, or in which
/// somebody came late, has to be long enough to be a take.
fn circle(s: *Session, k: *const Recorder.Reel, sound: *Sound, line: *Line, run: []const Stretch) !void {
    const l = &s.time.loop;
    const from = fl(l.from);
    const to = fl(l.to);
    const long = l.to - l.from;
    var takes: [Comp.most]struct { from: u32, tempo: u32, whole: bool } = undefined;
    var n: usize = 0;
    for (run) |*x| {
        const whole = x.from < from + 1 and x.to > to - 1;
        const last = @min(x.to, to);
        const first = x.at(from);
        if (first < -1 or !whole and last - @max(from, x.from) < @min(bar, (to - from) / 2) - 1) continue;
        const frame = @max(0, @round(first));
        takes[n] = .{ .from = @intFromFloat(frame), .tempo = Recorder.tempoOf(k, @intFromFloat(@round(x.at(last) - frame)), last - from), .whole = whole };
        n += 1;
    }
    const steps = @divFloor(long + step - 1, step);
    const old: ?*const Session.Slot = for (line.items) |*b| {
        if (b.at != l.from or b.long != long or b.from != 0) continue;
        const c = &b.leaf.slot.body.sound;
        if (!c.loop and c.warp == recordedWarp(s, l.from, l.to) and !c.reverse and c.steps == steps and c.comp.count + n <= Comp.most) break &b.leaf.slot;
    } else null;
    if (old == null) sound.refs += 1;
    const c = if (old) |x| try s.twin(x) else try s.soundSlot(.one(.{ .sound = sound, .from = takes[0].from, .tempo = takes[0].tempo }));
    defer s.discard(c);
    const comp = &c.body.sound.comp;
    const alone = comp.cuts == 1;
    for (takes[0..n], 0..) |x, i| {
        const take = if (old == null and i == 0) 0 else blk: {
            const new = try comp.add(.{ .sound = sound, .from = x.from, .tempo = x.tempo });
            sound.refs += 1;
            break :blk new;
        };
        if (!x.whole) continue;
        comp.chosen = take;
        if (alone) comp.everywhere(take);
    }
    if (comp.count > 1) s.trail.news = true;
    try block(s, line, c, l.from, long, 0, long);
}
/// Keep original time for a ramped take. Warping it to one average BPM
/// would move every beat inside the take on the very first playback.
fn recordedWarp(s: *const Session, from: i64, to: i64) @FieldType(Tape.Clip, "warp") {
    return if (s.engine.measured.load(.monotonic) == 0 and s.engine.course().ramps(fl(from), fl(to))) .off else .beats;
}
fn block(s: *Session, line: *Line, c: *Session.Slot, at: i64, long: i64, from: i64, whole: i64) !void {
    const x = &c.body.sound;
    x.warp = recordedWarp(s, at - from, at + long);
    x.loop = false;
    x.steps = @intCast(@divFloor(whole + step - 1, step));
    const leaf = try Leaf.create(s.engine.alloc, c);
    errdefer leaf.release();
    try Timeline.lay(s.engine.alloc, line, .{ .id = Timeline.number(s), .at = at, .long = long, .from = from, .leaf = leaf }, s);
}
/// What is being recorded on an audio track, for the picture: from which place to which
/// one, and the frames of the sound that belong to that. The last one has number 0.
pub const Coming = struct { sound: *const Sound, from: f64, to: f64, first: usize, last: usize };
pub fn coming(s: *const Session, i: usize, before: usize) ?Coming {
    const k = Recorder.along(s, i) orelse return null;
    const live = &k.sound.live;
    const n = live.rounds.load(.acquire);
    if (n <= before) return null;
    const j = n - 1 - before;
    const over = before > 0 or live.over.load(.acquire);
    const from: f64 = @bitCast(live.places[j].load(.monotonic));
    const to: f64 = if (over) @bitCast(live.ends[j].load(.monotonic)) else s.engine.place() orelse return null;
    const last = if (before > 0) live.marks[j + 1].load(.monotonic) else live.heard.load(.monotonic);
    return if (to <= from) null else .{ .sound = k.sound, .from = from, .to = to, .first = live.marks[j].load(.monotonic), .last = last };
}
fn fl(v: anytype) f64 {
    return @floatFromInt(v);
}
