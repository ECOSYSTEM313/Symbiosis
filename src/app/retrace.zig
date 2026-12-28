//! Brings back what an audio track or the master has just played, although nobody
//! pressed REC. `tend` looks after the memory for it. A `Retrace` is a frozen copy of
//! that in which somebody chooses a part. Only `keep` writes a file and makes a clip.
//! Main thread only.
const std = @import("std");
const Session = @import("session.zig");
const Recorder = @import("recorder.zig");
const Trail = @import("trail.zig");
const Module = @import("../rack/module.zig");
const Track = @import("../rack/track.zig");
const Label = @import("../rack/label.zig");
const Tempo = @import("../rack/tempo.zig");
const Retro = @import("../rack/retro.zig");
const Pair = @import("../rack/signal.zig").Pair;
const Tape = Module.Tape;
const Sound = Tape.Sound;
const Retrace = @This();

/// So much memory the tracks and the master take together. A minute at 48 kHz is 23 MB.
pub const budget = 256 << 20;
/// What an audio track has heard, for as long as the track is in the rack.
pub const Kept = struct { module: *Module, ring: *Retro, used: u64 };

/// Gives the master, and every audio track that listens, memory for its last seconds.
/// It never makes a track listen, and never opens an input. What a track has heard
/// stays when it stops listening, until the memory is needed elsewhere.
pub fn tend(s: *Session) void {
    const r = &s.recorder;
    const alloc = s.engine.alloc;
    if (r.keeps <= 0) return;
    r.round += 1;
    var k = r.kept.items.len;
    while (k > 0) {
        k -= 1;
        const x = &r.kept.items[k];
        if (s.patch.find(x.module.id) != x.module or x.ring.rate != s.engine.rate) drop(s, k);
    }
    // Without memory, it is tried again with the next round.
    s.engine.keepMix(r.keeps) catch {};
    // Those that have some come first, so that none of them loses it to a new one.
    var waiting: usize = 0;
    for (s.strips.items, 0..) |*x, i| if (x.sort() == .audio and listens(s, i)) {
        if (of(s, x.module)) |old| old.used = r.round else waiting += 1;
    };
    if (waiting == 0) return;
    for (s.strips.items, 0..) |*x, i| {
        if (x.sort() != .audio or !listens(s, i) or of(s, x.module) != null) continue;
        const size = Retro.bytesFor(s.engine.rate, r.keeps);
        while ((r.kept.items.len + 2) * size > budget) {
            var oldest: ?usize = null;
            for (r.kept.items, 0..) |*y, n| {
                if (y.used < r.round and (oldest == null or y.used < r.kept.items[oldest.?].used)) oldest = n;
            }
            drop(s, oldest orelse return);
        }
        r.kept.ensureUnusedCapacity(alloc, 1) catch return;
        const ring = Retro.init(alloc, s.engine.rate, r.keeps) catch return;
        x.module.refs += 1;
        r.kept.appendAssumeCapacity(.{ .module = x.module, .ring = ring, .used = r.round });
        x.module.state.tape.retro.lend(ring);
    }
}
/// It has something to listen to, and waits to record or lets it through.
pub fn listens(s: *const Session, i: usize) bool {
    const x = &s.strips.items[i];
    return (x.armed or x.module.get(0) == @backingInt(Tape.Monitor.on)) and Recorder.source(s, i) != .none;
}
fn of(s: *Session, m: *const Module) ?*Kept {
    for (s.recorder.kept.items) |*x| if (x.module == m) return x;
    return null;
}
fn drop(s: *Session, k: usize) void {
    const x = s.recorder.kept.swapRemove(k);
    x.module.state.tape.retro.withdraw(x.ring);
    x.ring.deinit();
    x.module.release();
}
/// Playback has stopped for good.
pub fn end(s: *Session) void {
    while (s.recorder.kept.items.len > 0) drop(s, s.recorder.kept.items.len - 1);
    s.recorder.kept.deinit(s.engine.alloc);
}

/// Frames behind one step of the picture and of what is loud.
const fold = 128;
/// Shorter ones are nothing.
const least = 64;
pub const windows = [_]usize{ 1, 2, 4, 8, 16 };
pub const Bar = struct { first: usize, last: usize, tick: i64, ticks: u32 };
pub const Part = struct {
    first: usize,
    last: usize,
    fn long(p: Part) usize {
        return p.last - p.first;
    }
};
/// Where it goes: into the grid, or to the place on the timeline where it was played.
pub const Way = enum { clip, line };

alloc: std.mem.Allocator,
/// The module of the track, or none for the master.
track: ?u32,
past: Retro.Past,
outline: [][2]f32,
/// All whole bars of the song in it, in order. There can be holes between them.
bars: []Bar,
/// What was played with silence before and after it.
passages: []Part,
loudest: f32 = 0,
/// Goes from bar line to bar line, or wherever somebody wants to.
snap: bool = false,
window: usize = 2,
/// The last bar of the window, and the part without bars.
bar: usize = 0,
free: Part = .{ .first = 0, .last = 0 },
way: Way = .clip,
/// The frames that were played by all when this began to sound.
heard: ?u64 = null,

/// Takes a copy of what there is now.
pub fn open(s: *Session, track: ?u32) !*Retrace {
    const alloc = s.engine.alloc;
    const ring = try ringOf(s, track);
    var past = try ring.read(alloc);
    errdefer past.deinit();
    const outline = try alloc.alloc([2]f32, (past.frames.len + fold - 1) / fold);
    errdefer alloc.free(outline);
    var top: f32 = 0;
    for (outline, 0..) |*o, i| {
        o.* = edges(past.frames[i * fold .. @min(past.frames.len, (i + 1) * fold)]);
        top = @max(top, @max(-o[0], o[1]));
    }
    if (top < 0.0001) return error.JustSilence;
    const bars = try measure(alloc, &past);
    errdefer alloc.free(bars);
    const passages = try split(alloc, &past, outline, top);
    errdefer alloc.free(passages);
    const r = try alloc.create(Retrace);
    r.* = .{ .alloc = alloc, .track = track, .past = past, .outline = outline, .bars = bars, .passages = passages, .loudest = top };
    r.begin();
    if (r.snap and s.time.front and track != null) r.way = .line;
    return r;
}
fn ringOf(s: *Session, track: ?u32) !*Retro {
    const id = track orelse return s.engine.kept orelse error.NothingKept;
    const m = s.patch.find(id) orelse return error.ChangedTrack;
    return (of(s, m) orelse return error.NothingKept).ring;
}
pub fn close(r: *Retrace, s: *Session) void {
    r.quiet(s);
    r.past.deinit();
    r.alloc.free(r.outline);
    r.alloc.free(r.bars);
    r.alloc.free(r.passages);
    r.alloc.destroy(r);
}
fn edges(frames: []const Pair) [2]f32 {
    var lo: f32 = 0;
    var hi: f32 = 0;
    for (frames) |x| {
        lo = @min(lo, @reduce(.Min, x));
        hi = @max(hi, @reduce(.Max, x));
    }
    return .{ lo, hi };
}
/// The bars of which every frame is there.
fn measure(alloc: std.mem.Allocator, p: *const Retro.Past) ![]Bar {
    var all: std.ArrayList(Bar) = .empty;
    errdefer all.deinit(alloc);
    var begun: ?*const Retro.Mark = null;
    for (p.marks) |*m| {
        if (begun) |b| {
            const last = m.frame - p.first;
            if (m.kind != .gap and @abs(m.was - b.tick - @as(f64, @floatFromInt(b.bar))) < 1 and m.frame > b.frame and last <= p.frames.len)
                try all.append(alloc, .{ .first = @intCast(b.frame - p.first), .last = @intCast(last), .tick = @intFromFloat(b.tick), .ticks = b.bar });
        }
        begun = if (m.bar > 0 and (m.kind == .bar or m.kind == .move)) m else null;
    }
    return all.toOwnedSlice(alloc);
}
/// Whatever is much softer than the loudest is silence, and a pause parts two passages.
fn split(alloc: std.mem.Allocator, p: *const Retro.Past, outline: []const [2]f32, top: f32) ![]Part {
    var all: std.ArrayList(Part) = .empty;
    errdefer all.deinit(alloc);
    const loud = top * 0.01;
    const pause: usize = @intFromFloat(p.rate * 1.5);
    const early: usize = @intFromFloat(p.rate * 0.005);
    const tail: usize = @intFromFloat(p.rate * 2);
    var floor: usize = 0;
    var gap: usize = 0;
    var now: ?Part = null;
    for (outline, 0..) |o, i| {
        const at = i * fold;
        // What was missing here lay between two of them.
        while (gap < p.marks.len and p.marks[gap].frame - p.first < at + fold) : (gap += 1) if (p.marks[gap].kind == .gap) {
            if (now) |x| try all.append(alloc, x);
            now = null;
            floor = @min(p.frames.len, @as(usize, @intCast(p.marks[gap].frame - p.first)));
        };
        const peak = @max(-o[0], o[1]);
        if (now) |*x| {
            if (peak >= loud) {
                x.last = @min(p.frames.len, at + fold);
                continue;
            }
            if (at < x.last + pause) continue;
            try all.append(alloc, x.*);
            floor = x.last;
            now = null;
        } else if (peak >= loud) {
            const frame = for (p.frames[at..@min(p.frames.len, at + fold)], at..) |y, n| {
                if (@reduce(.Max, @abs(y)) >= loud) break n;
            } else at;
            now = .{ .first = @max(@min(frame, floor), frame -| early), .last = @min(p.frames.len, at + fold) };
        }
    }
    if (now) |x| try all.append(alloc, x);
    // They fade away.
    for (all.items, 0..) |*x, n| {
        var limit = if (n + 1 < all.items.len) all.items[n + 1].first else p.frames.len;
        for (p.marks) |*m| if (m.kind == .gap and m.frame - p.first >= x.last) {
            limit = @min(limit, @as(usize, @intCast(m.frame - p.first)));
        };
        limit = @min(limit, x.last + tail);
        while (x.last < limit) {
            const o = outline[x.last / fold];
            if (@max(-o[0], o[1]) < loud * 0.1) break;
            x.last = @min(limit, (x.last / fold + 1) * fold);
        }
    }
    return all.toOwnedSlice(alloc);
}
/// The first proposal: the last bars in which something sounds, or the last passage if
/// that was played while the song stood still.
fn begin(r: *Retrace) void {
    r.free = if (r.passages.len > 0) r.passages[r.passages.len - 1] else .{ .first = 0, .last = r.past.frames.len };
    if (r.bars.len == 0) return;
    var i = r.bars.len;
    while (i > 0) {
        i -= 1;
        const p = r.peaks(r.bars[i].first, r.bars[i].last);
        if (@max(-p[0], p[1]) >= r.loudest * 0.01) break;
    } else i = r.bars.len - 1;
    r.bar = i;
    // What began after the last whole bar was not played to the song, unless that goes on.
    r.snap = r.free.first < r.bars[r.bars.len - 1].last or r.running();
}
/// The song had not stopped by the end.
fn running(r: *const Retrace) bool {
    var i = r.past.marks.len;
    while (i > 0) {
        i -= 1;
        switch (r.past.marks[i].kind) {
            .bar, .move => return true,
            .stop, .gap => return false,
        }
    }
    return false;
}
/// The lowest and the highest value of some frames.
pub fn peaks(r: *const Retrace, a: usize, b: usize) [2]f32 {
    const last = @min(b, r.past.frames.len);
    if (last <= a) return .{ 0, 0 };
    if (last - a < 2 * fold) return edges(r.past.frames[a..last]);
    var out = [2]f32{ 0, 0 };
    for (r.outline[a / fold .. (last - 1) / fold + 1]) |o| out = .{ @min(out[0], o[0]), @max(out[1], o[1]) };
    return out;
}
/// The bars of the window. They follow one upon the other, so there may be fewer.
pub fn chosen(r: *const Retrace) []const Bar {
    if (!r.snap) return &.{};
    var from = r.bar;
    while (from > 0 and r.bar - from + 1 < windows[r.window] and r.bars[from - 1].last == r.bars[from].first) from -= 1;
    return r.bars[from .. r.bar + 1];
}
pub fn part(r: *const Retrace) Part {
    const list = r.chosen();
    return if (list.len > 0) .{ .first = list[0].first, .last = list[list.len - 1].last } else r.free;
}
/// What the window is in ticks.
pub fn ticks(r: *const Retrace) i64 {
    var sum: i64 = 0;
    for (r.chosen()) |b| sum += b.ticks;
    return sum;
}
/// To the next bar or passage, or back. False if there is none.
pub fn step(r: *Retrace, by: i32) bool {
    if (r.snap) {
        const to = @as(i64, @intCast(r.bar)) + by;
        if (to < 0 or to >= r.bars.len) return false;
        r.bar = @intCast(to);
        return true;
    }
    if (by > 0) {
        for (r.passages) |p| if (p.first > r.free.first) {
            r.free = p;
            return true;
        };
        return false;
    }
    var k = r.passages.len;
    while (k > 0) {
        k -= 1;
        if (r.passages[k].first < r.free.first) {
            r.free = r.passages[k];
            return true;
        }
    }
    return false;
}
/// Between bars and passages, near to where it is now.
pub fn turn(r: *Retrace) !void {
    const now = r.part();
    if (r.snap) {
        r.free = now;
        r.snap = false;
        if (r.way == .line) r.way = .clip;
        return;
    }
    if (r.bars.len == 0) return error.NoBars;
    r.snap = true;
    r.reach(now.last - 1);
}
/// The window ends with the bar at this frame, or with the nearest one.
pub fn reach(r: *Retrace, frame: usize) void {
    var best: usize = std.math.maxInt(usize);
    for (r.bars, 0..) |b, i| {
        const far = if (frame < b.first) b.first - frame else if (frame >= b.last) frame - b.last + 1 else 0;
        if (far < best) {
            best = far;
            r.bar = i;
        }
    }
}
/// Any two frames, in any order. Nothing that is missing may lie between them.
pub fn span(r: *Retrace, a: usize, b: usize) void {
    var first = @min(a, b, r.past.frames.len);
    var last = @min(@max(a, b), r.past.frames.len);
    for (r.past.marks) |*m| if (m.kind == .gap) {
        const at: usize = @intCast(m.frame - r.past.first);
        if (at <= first or at >= last) continue;
        // The side where it began counts.
        if (a < b) last = at else first = at;
    };
    if (last - first >= least) r.free = .{ .first = first, .last = last };
}
/// The same place in a newer copy, or its newest bar if this was at the end.
pub fn again(r: *Retrace, s: *Session) !*Retrace {
    const new = try open(s, r.track);
    const end_ = r.past.first + r.part().last;
    new.window = r.window;
    new.way = r.way;
    if (r.snap and new.bars.len > 0) {
        new.snap = true;
        for (new.bars, 0..) |b, i| {
            new.bar = i;
            if (b.last + new.past.first > end_) break;
        }
    } else new.snap = false;
    if (!new.snap) {
        if (new.way == .line) new.way = .clip;
        for (new.passages) |p| {
            new.free = p;
            if (p.first + new.past.first > r.free.first + r.past.first) break;
        }
    }
    return new;
}

/// The tempo at which the window has its bars, or that of the song without bars.
pub fn tempo(r: *const Retrace, s: *const Session) u32 {
    const song = s.engine.speed();
    if (!r.snap) return hundredths(song);
    const p = r.part();
    const own = @as(f64, @floatFromInt(r.ticks())) / 960 * 60 * r.past.rate / @as(f64, @floatFromInt(p.long()));
    // Each line lies on a whole frame, which makes less of a difference than that.
    return hundredths(if (@abs(own - song) < 0.02) song else own);
}
fn hundredths(bpm: f64) u32 {
    return @intFromFloat(std.math.clamp(@round(bpm * 100), 2000, 40000));
}
/// The window as a sound that only plays here.
pub fn hear(r: *Retrace, s: *Session) !void {
    const p = r.part();
    const frames = try r.alloc.dupe(Pair, r.past.frames[p.first..p.last]);
    s.engine.preview.give(try Sound.init(r.alloc, "Recall", @floatCast(r.past.rate), frames));
    r.heard = s.engine.frames.load(.monotonic);
}
pub fn quiet(r: *Retrace, s: *Session) void {
    if (r.heard == null) return;
    r.heard = null;
    s.engine.preview.give(null);
}
/// The frame that sounds now. None once it is over.
pub fn sounding(r: *Retrace, s: *const Session) ?usize {
    const from = r.heard orelse return null;
    const p = r.part();
    const at = p.first + @as(usize, @intCast(s.engine.frames.load(.monotonic) -% from));
    if (at < p.last) return at;
    r.heard = null;
    return null;
}

/// Forgets what this track or the master has played. Clips stay.
pub fn forget(r: *const Retrace, s: *Session) void {
    (ringOf(s, r.track) catch return).forget();
}
/// Writes the window to a file and makes a clip of it, where it is told to go. Tells
/// where that is in the grid.
pub fn keep(r: *Retrace, s: *Session) !?Session.Spot {
    if (s.recording()) return error.Recording;
    const alloc = r.alloc;
    const p = r.part();
    if (p.long() < least) return error.JustSilence;
    const on: ?usize = if (r.track) |id| for (s.strips.items, 0..) |*x, i| {
        if (x.module.id == id and x.sort() == .audio) break i;
    } else return error.ChangedTrack else null;
    if (r.way == .line and (on == null or !r.snap)) return error.NoBars;
    const scene = if (on) |i| for (0..Session.scenes) |n| {
        const k = (s.open.scene + n) % Session.scenes;
        if (s.strips.items[i].clips[k] == null) break k;
    } else if (r.way == .clip) return error.TooManyClips else 0 else blk: {
        if (s.strips.items.len >= Session.max_strips) return error.TooManyTracks;
        break :blk s.open.scene;
    };
    var name: [Label.room + 8]u8 = undefined;
    const frames = try alloc.dupe(Pair, r.past.frames[p.first..p.last]);
    const sound = try s.recorder.store(alloc, if (on) |i| s.title(i, &name) else "Master", "recall", @floatCast(r.past.rate), frames);
    if (r.way == .line) {
        defer sound.release();
        try r.lay(s, on.?, sound);
        return null;
    }
    const slot = try s.soundSlot(.one(.{ .sound = sound, .tempo = r.tempo(s) }));
    defer s.discard(slot);
    slot.name = .from("Recall");
    const c = &slot.body.sound;
    const most: f64 = Tape.Clip.max_steps;
    if (r.snap) {
        c.warp = .beats;
        c.steps = @intFromFloat(@min(most, @ceil(@as(f64, @floatFromInt(r.ticks())) / Track.ticks_per_step)));
    } else {
        // It has its own time, and falls silent at its end.
        c.loop = false;
        c.steps = @intFromFloat(std.math.clamp(@ceil(c.whole(c.comp.open(), s.engine.speed()) / 16) * 16, 16, most));
    }
    const i = on orelse blk: {
        const i = try s.addTrack(.audio);
        s.strips.items[i].name = .from("Recall");
        break :blk i;
    };
    errdefer if (on == null) s.removeStrip(i) catch {};
    const spot = Session.Spot{ .strip = i, .scene = scene };
    try s.putClip(spot, slot);
    s.show(spot);
    return spot;
}
/// Whole bars go to where the song was when they were played. Rounds of a loop become
/// takes, as if it had been recorded there.
fn lay(r: *const Retrace, s: *Session, i: usize, sound: *Sound) !void {
    const live = &sound.live;
    const list = r.chosen();
    var n: u32 = 0;
    for (list, 0..) |b, k| {
        if (k == 0 or b.tick != list[k - 1].tick + list[k - 1].ticks) {
            live.marks[n].store(@intCast(b.first - list[0].first), .monotonic);
            live.places[n].store(@bitCast(@as(f64, @floatFromInt(b.tick))), .monotonic);
            n += 1;
        }
        live.ends[n - 1].store(@bitCast(@as(f64, @floatFromInt(b.tick + b.ticks))), .monotonic);
    }
    live.rounds.store(n, .monotonic);
    live.over.store(true, .monotonic);
    try Trail.lay(s, &.{ .module = s.strips.items[i].module, .id = 0, .trails = true, .sound = sound, .file = null, .tempo = r.tempo(s) }, sound.frames.len);
}
