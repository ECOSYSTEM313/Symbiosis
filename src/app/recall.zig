//! A frozen view of recent playing. The raw events never change while trying
//! timing corrections. Only Apply writes to a clip, in a single transaction.
const std = @import("std");
const Session = @import("session.zig");
const Track = @import("../rack/track.zig");
const Performance = @import("../rack/performance.zig");
const Curves = Track.Curves;
const Clip = Track.Clip;
const Recall = @This();
const Meter = Session.Timeline.Meter;
pub const Mode = enum { new, merge, replace, duplicate };
pub const windows = [_]u32{ 1, 2, 4, 8, 16 };
pub const grids = [_]u32{ 0, 480, 320, 240, 160, 120, 80 };
pub const labels = [_][]const u8{ "As played", "1/8", "1/8 T", "1/16", "1/16 T", "1/32", "1/32 T" };
/// Mean displacement from each sixteenth in one bar. Unplayed subdivisions
/// are deliberately left alone. Only onset offsets ever leave the source clip.
pub const Groove = struct {
    offsets: [24]?i32 = @splat(null),
    pub fn from(r: *const Recall) Groove {
        var sums: [24]i32 = @splat(0);
        var counts: [24]i32 = @splat(0);
        for (r.original[0..r.count]) |time| {
            const b = r.meters.at(r.base + time);
            const at: u32 = @intCast(r.base + time - b.start);
            const beat = (at + 120) / 240;
            const i = beat % (Meter.choices[b.meter].bar() / 240);
            sums[i] += @as(i32, @intCast(at)) - @as(i32, @intCast(beat * 240));
            counts[i] += 1;
        }
        var result = Groove{};
        for (&result.offsets, sums, counts) |*d, sum, count| {
            if (count != 0) d.* = @divTrunc(sum, count);
        }
        return result;
    }
};
pub const Options = struct {
    window: usize = 2,
    grid: usize = 0,
    strength: u32 = 100,
    swing: u32 = 0,
    groove: ?Groove = null,
    mode: Mode = .new,
    /// Swing delays the offbeat while leaving each pair the same length.
    pub fn snap(o: Options, at: u32, steps: u32) u32 {
        if (o.groove) |g| {
            const beat = (at + 120) / 240;
            const d = g.offsets[beat % steps] orelse return at;
            const target: u32 = @intCast(@max(0, @as(i32, @intCast(beat * 240)) + d));
            return (at * (100 - o.strength) + target * o.strength + 50) / 100;
        }
        const step = grids[o.grid];
        if (step == 0) return at;
        const pair = step * 2;
        const base = at / pair * pair;
        const off = step + step * o.swing / 200;
        const within = at - base;
        const closest = base + if (within * 2 < off) @as(u32, 0) else if (within * 2 < off + pair) off else pair;
        return (at * (100 - o.strength) + closest * o.strength + 50) / 100;
    }
};

meters: Meter = .{},
base: i64 = 0,
raw: Performance.Snapshot = .{},
track: u32 = 0,
target: ?u32 = null,
options: Options = .{},
listening: bool = false,
started: bool = false,
audition_id: u32 = 0,
revision: u32 = 0,
editing: bool = false,
selection: bool = false,
version: u32 = 0,
indices: [Clip.max_played]usize = undefined,
original: [Clip.max_played]u32 = undefined,
notes: [Clip.max_played]Clip.Played = undefined,
expression: Track.Mpe.Bank = .{},
count: usize = 0,
turns: [Curves.most]Curves.Point = undefined,
moves: usize = 0,
duration: u32 = 0,
full: bool = false,
/// True when the current preview contains a note still held when opened.
held: bool = false,

pub fn read(r: *Recall, s: *const Session) !void {
    if (s.strip().sort() != .midi) return error.NeedsMidi;
    const m = s.strip().module;
    try r.raw.read(&m.state.track.performance, s.engine.heard_ticks.load(.acquire));
    if (r.raw.positions[r.raw.count - 1] == Performance.free) {
        r.meters = .{};
        try r.meters.set(0, s.time.meters.at(s.time.start).meter);
    } else r.meters = s.time.meters;
    r.track = m.id;
    r.target = if (s.opened()) |slot| slot.id() else null;
    r.preview();
}
pub fn readClip(r: *Recall, s: *const Session) !void {
    const clip = &(s.slot() orelse return error.SelectClip).clip;
    r.track = s.strip().module.id;
    r.target = s.opened().?.id();
    try r.meters.set(0, clip.meter);
    r.version = clip.version;
    r.expression = clip.gestures;
    r.editing = true;
    r.options.mode = .merge;
    r.duration = @intCast(clip.length());
    for (clip.notes()) |note| {
        if (note.lane == s.lane() and note.marked) r.selection = true;
    }
    for (clip.notes(), 0..) |note, i| {
        if (note.lane != s.lane() or (r.selection and !note.marked) or note.start >= r.duration) continue;
        r.indices[r.count] = i;
        r.notes[r.count] = note;
        r.original[r.count] = note.start;
        r.count += 1;
    }
    if (r.count == 0) return error.NoPlayedNotes;
}
fn snap(r: *const Recall, at: u32) u32 {
    const b = r.meters.at(r.base + at);
    const local: u32 = @intCast(r.base + at - b.start);
    const moved = r.options.snap(local, Meter.choices[b.meter].bar() / 240);
    return @intCast(@max(0, b.start - r.base + moved));
}
pub fn preview(r: *Recall) void {
    if (r.editing) {
        for (r.notes[0..r.count], r.original[0..r.count]) |*n, at| {
            n.start = @min(r.duration - 1, r.snap(at));
        }
        return;
    }
    r.count = 0;
    r.moves = 0;
    r.expression.used = 0;
    r.duration = 0;
    r.full = false;
    r.held = false;
    const items = r.raw.items[0..r.raw.count];
    if (items.len == 0) return;
    const last = items[items.len - 1].tick;
    const bars = windows[r.options.window];
    const song = r.raw.positions[items.len - 1];
    // A completed phrase remains available after a long pause. Align the
    // first downbeat to the transport when there was one.
    var first: ?u32 = null;
    var phase: u32 = 0;
    var gestures: [Performance.Snapshot.keys - 128]Track.Mpe.Capture = undefined;
    var active: [4][Performance.Snapshot.keys]?usize = @splat(@splat(null));
    var down: [4][Performance.Snapshot.keys]bool = @splat(@splat(false));
    var held: usize = 0;
    for (items, 0..) |e, i| if (e.kind != .wheel) {
        const d = &down[e.lane][r.raw.key(i)];
        if (e.kind == .down and !d.*) held += 1;
        if (e.kind == .up and d.*) held -= 1;
        d.* = e.kind == .down;
    };
    const gap = r.raw.now -% last;
    const tail = if (held == 0 or gap > std.math.maxInt(i32)) 0 else gap;
    const finish: i64 = if (song == Performance.free) 0 else @as(i64, song) + tail;
    const edge = r.meters.at(@max(0, finish - 1)).end;
    const span: u32 = @intCast(edge - r.meters.earlier(edge, bars));
    const end = last +% tail;
    // Bring held keys across the left edge. A pedal or bend already in
    // effect at the first attack needs its value at tick zero.
    const cutoff = end -% span;
    var carried: [4][Performance.Snapshot.keys]?usize = @splat(@splat(null));
    for (items, 0..) |e, i| {
        const age = end -% e.tick;
        if (age > span) {
            if (e.kind != .wheel) carried[e.lane][r.raw.key(i)] = if (e.kind == .down) i else null;
        } else if (e.kind == .down and first == null) {
            first = e.tick;
            const pos = r.raw.positions[i];
            // What was played before the song began gets the place that it would have had.
            if (song != Performance.free) {
                const at: i64 = if (pos != Performance.free) pos else finish - age;
                phase = @min(@as(u32, @intCast(at - r.meters.at(at).start)), span - age);
            }
        }
    }
    var origin = if (first) |a| a -% phase else end -% @min(span, end -% items[0].tick);
    for (&carried) |*lane| for (lane) |key| {
        if (key != null) origin = cutoff;
    };
    r.base = if (song == Performance.free) 0 else @max(0, finish - @as(i64, end -% origin));
    var prior: [4][Curves.codes]?usize = @splat(@splat(null));
    for (items, 0..) |e, i| {
        if (r.raw.members[i].id == 0 and e.kind == .wheel and e.tick -% origin > span) prior[e.lane][e.number] = i;
    }
    var latest: u32 = 0;
    for (items, 0..) |e, index| {
        const member = r.raw.members[index];
        const key = r.raw.key(index);
        var at = e.tick -% origin;
        if (at > span) {
            if (e.kind == .wheel and member.id != 0) {
                if (carried[e.lane][key] == null) continue;
            } else if (e.kind == .wheel) {
                if (prior[e.lane][e.number] != index) continue;
                if (end -% e.tick > span and (e.value() == 0 or !Curves.springs((Curves.Wheel{ .code = e.number, .lane = e.lane }).number()))) continue;
            } else if (carried[e.lane][key] != index) continue;
            at = 0;
        }
        switch (e.kind) {
            .down => {
                at = @min(at, span - 1);
                if (r.count >= r.notes.len) {
                    r.full = true;
                    continue;
                }
                const start = r.snap(at);
                const n = &active[e.lane][key];
                if (n.*) |old| r.notes[old].length = @max(1, at -| r.original[old]);
                n.* = r.count;
                r.original[r.count] = at;
                r.notes[r.count] = .{ .lane = e.lane, .pitch = @intCast(e.number), .velocity = @truncate(e.data), .start = start, .length = 1 };
                if (member.id != 0) {
                    r.notes[r.count].expression.member = member;
                    gestures[key - 128].count = 0;
                }
                r.count += 1;
            },
            .up => {
                const n = &active[e.lane][key];
                if (n.*) |i| {
                    const note = &r.notes[i];
                    // Correct attacks without flattening articulation.
                    note.length = @max(1, at -| r.original[i]);
                    if (member.id != 0 and !r.expression.put(r.notes[0..r.count], &note.expression, &gestures[key - 128].finish(member, @floatFromInt(note.length), @truncate(e.data)))) r.full = true;
                    n.* = null;
                }
            },
            .wheel => {
                if (member.id != 0) {
                    const i = active[e.lane][key] orelse continue;
                    if (r.notes[i].expression.member != member) continue;
                    const axis = Track.Mpe.Axis.of(@intCast(e.number)) orelse continue;
                    gestures[key - 128].add(@floatFromInt(at -| r.original[i]), axis, Curves.shareOf(@floatFromInt(e.value())));
                    continue;
                }
                if (r.moves >= r.turns.len) {
                    r.full = true;
                    continue;
                }
                r.turns[r.moves] = .{ .wheel = .{ .lane = e.lane, .code = e.number }, .at = @min(at, span - 1), .value = e.value() };
                r.moves += 1;
                latest = @max(latest, at + 1);
            },
        }
    }
    for (&active) |*keys| for (keys, 0..) |key, k| if (key) |i| {
        r.held = true;
        r.notes[i].length = @max(1, (end -% origin) -| r.original[i]);
        if (k >= 128 and !r.expression.put(r.notes[0..r.count], &r.notes[i].expression, &gestures[k - 128].finish(r.notes[i].expression.member, @floatFromInt(r.notes[i].length), 0))) r.full = true;
    };
    for (r.notes[0..r.count]) |*n| {
        n.length = @min(n.length, span);
        n.start = @min(span - n.length, n.start);
        latest = @max(latest, n.start + n.length);
    }
    const length = r.meters.ceil(r.base + latest) - r.base;
    r.duration = @min(span, @as(u32, @intCast(@divFloor(length + 239, 240) * 240)));
}

fn compose(r: *const Recall, s: *Session) !*Clip {
    if (s.recording() or s.hands.writing()) return error.Recording;
    if (s.strip().module.id != r.track or s.strip().sort() != .midi) return error.ChangedTrack;
    if (r.full) return error.PassageFull;
    if (r.count == 0 and r.moves == 0) return error.NoPerformance;
    const mode = r.options.mode;
    const old = if (mode == .new) null else s.opened() orelse return error.SelectClip;
    if (old) |slot| if (slot.body != .notes or slot.id() != r.target) return error.ChangedTrack;
    // Work on a private copy. Exhaustion must never partly replace a take.
    const work = try s.engine.alloc.create(Clip);
    errdefer s.engine.alloc.destroy(work);
    if (old) |slot| work.* = slot.body.notes.clip else work.* = .{ .steps = 0, .sequencer = false };
    if (old == null) work.meter = r.meters.at(r.base).meter;
    if (r.editing) {
        if (old == null or work.version != r.version) return error.ChangedTrack;
        for (r.indices[0..r.count], r.original[0..r.count], r.notes[0..r.count]) |i, at, n| {
            if (i >= work.count) return error.ChangedTrack;
            var before = n;
            before.start = at;
            if (!std.meta.eql(before, work.played[i]) or !std.mem.eql(Track.Mpe.Point, before.expression.points(&r.expression), work.played[i].expression.points(&work.gestures))) return error.ChangedTrack;
            work.played[i].start = n.start;
        }
        std.mem.sort(Clip.Played, work.played[0..work.count], {}, struct {
            fn earlier(_: void, a: Clip.Played, b: Clip.Played) bool {
                return a.start < b.start;
            }
        }.earlier);
    } else {
        if (mode == .replace) {
            work.count = 0;
            work.sequencer = false;
            work.curves.dropWheels();
        }
        work.steps = @max(work.steps, @as(u16, @intCast(r.duration / Track.ticks_per_step)));
        for (r.notes[0..r.count]) |note| if (!work.addGesture(note, &note.expression.read(&r.expression))) return error.PassageFull;
        for (r.turns[0..r.moves]) |point| {
            // Curves extend their first value back to the loop start. A
            // mid-note bend or pressure gesture must not sound on attack.
            if (point.at > 0 and point.value != 0 and !point.wheel.steps() and
                point.wheel.rest() != null and work.curves.of(point.wheel).len == 0)
            {
                _ = work.curves.set(point.wheel, 0, point.at - 1, 0) orelse return error.PassageFull;
            }
            _ = work.curves.set(point.wheel, 0, point.at, point.value) orelse return error.PassageFull;
        }
    }
    work.version +%= 1;
    return work;
}

/// Use the normal playback exchange. No slot, clip ID or launch assignment
/// is created in the project. Give other launches priority over the preview.
pub fn hear(r: *Recall, s: *Session) !void {
    const t = if (s.strip().sort() == .midi) s.strip().module.state.track else return error.ChangedTrack;
    if (r.listening and t.queued.load(.acquire) != r.audition_id) return error.ChangedTrack;
    const work = try r.compose(s);
    defer s.engine.alloc.destroy(work);
    if (!r.listening) {
        r.audition_id = if (r.options.mode != .new and !s.time.front and s.strip().launched == s.open.scene) work.id else Track.along.id - 1;
        r.started = !s.engine.playing.load(.acquire);
    }
    work.id = r.audition_id;
    if (r.options.mode == .new) work.silent = s.unheard(s.open.strip);
    r.revision +%= 1;
    work.version +%= r.revision;
    t.queued.store(work.id, .release);
    t.exchange.publish(work);
    s.engine.playing.store(true, .release);
    r.listening = true;
}
pub fn restore(r: *Recall, s: *Session) void {
    if (!r.listening) return;
    r.listening = false;
    for (s.strips.items, 0..) |x, i| {
        if (x.module.id != r.track or x.sort() != .midi) continue;
        if (x.module.state.track.queued.load(.acquire) != r.audition_id) return;
        if (r.started and !s.recording()) s.engine.playing.store(false, .release);
        s.lead(i);
        return;
    }
}
pub fn apply(r: *Recall, s: *Session) !void {
    const work = try r.compose(s);
    defer s.engine.alloc.destroy(work);
    const mode = r.options.mode;
    const copy = mode == .new or mode == .duplicate;
    const old = if (mode == .new) null else s.opened();
    const dest: Session.Spot = if (copy) blk: {
        for (0..Session.scenes) |i| {
            const spot = Session.Spot{ .strip = s.open.strip, .scene = (s.open.scene + i) % Session.scenes };
            if (s.at(spot) == null) break :blk spot;
        }
        return error.TooManyClips;
    } else s.open;
    r.restore(s);
    if (copy) {
        const slot = if (old) |x| try s.twin(x) else try s.blankSlot(dest.strip);
        const clip = &slot.body.notes.clip;
        if (old == null) {
            work.settings = clip.settings;
            work.pattern = clip.pattern;
            work.silent = clip.silent;
        }
        work.id = clip.id;
        clip.* = work.*;
        s.strips.items[dest.strip].clips[dest.scene] = slot;
        s.show(dest);
    } else {
        old.?.body.notes.clip = work.*;
        s.commit();
    }
}
