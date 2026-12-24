//! A MIDI track. Its clip holds a pattern for the built-in sequencer, notes
//! that were played by hand, and a length of its own. Keys from a MIDI device
//! sound through the same jacks and can be recorded into the clip.
//! The audio thread owns everything here except where a comment says otherwise.
const std = @import("std");
const chrono = @import("clip");
const sig = @import("signal.zig");
const Pattern = chrono.Pattern;
const Stage = chrono.Stage;
const Atomic = std.atomic.Value;
const Track = @This();
pub const ticks_per_step = chrono.music.ticks_per_step;
pub const bar = 16 * ticks_per_step;
/// Ticks. Larger than any rounding, much smaller than a frame.
const epsilon = 0.000001;
pub const lanes = 4;
pub const drum_lane = 3;
/// The jacks: every note, one for each lane, and the place in the clip.
pub const all = 0;
pub const first_lane = 1;
pub const phase = first_lane + lanes;

pub const Clip = struct {
    pub const max_steps = 64 * 16;
    pub const max_played = 1024;
    pub const Played = struct {
        /// Ticks from the start of the clip.
        start: u32,
        length: u32,
        lane: u2,
        pitch: u7,
        velocity: u7,
        /// Chosen in the piano roll. It plays no different.
        marked: bool = false,
    };
    pattern: Pattern = .{},
    settings: chrono.music.Settings = .{},
    sequencer: bool = true,
    /// Lanes that the sequencer leaves out, one bit each.
    silent: u4 = 0,
    /// Sixteenths. The sequencer repeats or stops short to fit.
    steps: u16 = 16,
    /// Notes played by hand, in order of their start.
    played: [max_played]Played = undefined,
    count: usize = 0,
    id: u32 = 1,
    /// Counts the changes that make the sequencer let go of its notes.
    version: u32 = 0,

    pub fn styled(id: chrono.Flavor.Id, seed: u16) Clip {
        var c = Clip{};
        c.dress(.{ .id = id }, seed);
        c.steps = c.settings.steps();
        return c;
    }
    /// Writes a new pattern and keeps the length and what was played by hand.
    pub fn dress(c: *Clip, flavor: chrono.Flavor, seed: u16) void {
        c.pattern = .{};
        c.pattern.flavor = flavor;
        c.settings = chrono.Flavor.apply(&c.pattern, .{}, flavor.id, seed);
        c.version +%= 1;
    }
    pub fn notes(c: *const Clip) []const Played {
        return c.played[0..c.count];
    }
    pub fn add(c: *Clip, note: Played) bool {
        if (c.count == c.played.len) return false;
        var i = c.count;
        while (i > 0 and c.played[i - 1].start > note.start) : (i -= 1) c.played[i] = c.played[i - 1];
        c.played[i] = note;
        c.count += 1;
        return true;
    }
    pub fn length(c: *const Clip) i64 {
        return @as(i64, c.steps) * ticks_per_step;
    }
    /// Which step of the sequence belongs to step `k` since the clip began,
    /// and how far its ticks have to move. A clip that is not a whole number
    /// of patterns long starts the pattern again each time around.
    const Place = struct { index: i64, shift: i64, first: bool, last: bool, end: ?i64 };
    fn place(c: *const Clip, k: i64) Place {
        const steps: i64 = c.steps;
        const native: i64 = c.settings.steps();
        if (@mod(steps, native) == 0) return .{ .index = k, .shift = 0, .first = false, .last = false, .end = null };
        const pass = @divFloor(k, steps);
        const s = @mod(k, steps);
        const index = pass * (@divFloor(steps, native) + 1) * native + s;
        return .{ .index = index, .shift = (k - index) * ticks_per_step, .first = s == 0, .last = s == steps - 1, .end = (pass + 1) * steps * ticks_per_step };
    }
};
/// Plays while no clip does.
pub const nothing = Clip{ .sequencer = false, .id = 0 };
/// A finished recording on its way to the main thread. Ticks since the clip began.
pub const Take = struct { clip: u32, lane: u2, pitch: u7, velocity: u7, start: f64, end: f64 };

exchange: @import("exchange.zig").Exchange(Clip) = .{ .slots = @splat(nothing) },
takes: @import("ring.zig").Ring(Take, 256) = .{},
/// Which track this is, for its MIDI channels.
number: Atomic(u32) = .init(0),
/// Set by the main thread: the clip that `exchange` holds, the lane that the
/// keys play or `unarmed`, and whether they are recorded.
queued: Atomic(u32) = .init(nothing.id),
armed: Atomic(u32) = .init(0),
recording: Atomic(bool) = .init(false),
/// Read by the main thread: the clip that plays and the tick where it began.
current: Atomic(u32) = .init(nothing.id),
began: Atomic(i64) = .init(0),

/// Not asked yet. A track that joins a song begins at the current bar.
fresh: bool = true,
work: Stage.Workspace = undefined,
pending: Pattern.Attacks = .{},
group: Pattern.Attacks = .{},
place: Clip.Place = undefined,
cursor: usize = 0,
voices: Pattern.Voices = .{},
origin: i64 = 0,
/// The step that is due next, counted from the origin.
next: i64 = 0,
/// The pattern was replaced. Its notes end at the next step.
replaced: bool = false,
/// The next played note, the time around the clip it belongs to, and those that sound.
hand: usize = 0,
pass: i64 = 0,
held: [64]struct { lane: u2, pitch: u7, end: i64 } = undefined,
holding: usize = 0,
/// Keys that are down, and where each began while recording.
keys: [128]?Key = @splat(null),
/// How many sources hold each note. Only the last one lets go.
sounding: [lanes][128]u8 = @splat(@splat(0)),
total: usize = 0,
/// Frames so far, as this block begins, and when each note began.
now: u64 = 0,
since: [lanes][128]u64 = @splat(@splat(0)),
/// Notes that ended on the frame where they began. That takes one more block.
late: [128]struct { lane: u2, pitch: u7 } = undefined,
lates: usize = 0,
pub const unarmed = lanes;
const Key = struct { lane: u2, velocity: u7, start: ?f64 };

/// All notes that begin in one step, in order and before `place.shift`.
fn list(c: *const Clip, work: *Stage.Workspace, place: Clip.Place, opening: bool, out: *Pattern.Attacks) void {
    out.count = 0;
    if (!c.sequencer) return;
    for (0..@min(lanes, c.pattern.count)) |lane| {
        if (c.silent >> @intCast(lane) & 1 != 0) continue;
        const stage = Stage{ .p = &c.pattern, .s = c.settings, .lane = lane, .base = 0, .opening = opening or place.first, .more = !place.last, .workspace = work };
        stage.play(place.index, out);
    }
}
/// The group at `i` after the pattern's own effects, moved to where it is heard.
fn heard(c: *const Clip, place: Clip.Place, step: *Pattern.Attacks, i: *usize, out: *Pattern.Attacks) []Pattern.Attack {
    const raw = step.group(i.*);
    const first = i.*;
    i.* += raw.len;
    out.count = 0;
    for (chrono.performance.apply(&c.pattern, c.settings, 0, step.items[first..i.*])) |a| {
        var b = a;
        b.tick += place.shift;
        b.end += place.shift;
        if (place.end) |end| {
            if (b.tick >= end) continue;
            b.end = @min(b.end, end);
        }
        out.items[out.count] = b;
        out.count += 1;
    }
    return out.items[0..out.count];
}

pub fn process(t: *Track, out: []sig.Signal, ctx: *const sig.Context) void {
    for (out[0..phase]) |*o| o.notes.count = 0;
    defer t.now += ctx.frames;
    const late = t.lates;
    t.lates = 0;
    for (t.late[0..late]) |k| t.lift(out, 0, k.lane, k.pitch);
    if (!ctx.playing) {
        t.finish(ctx.position);
        t.receive();
        t.silence(out, 0);
        for (ctx.live) |l| t.key(out, ctx, l);
        return;
    }
    if (ctx.jump or t.fresh) {
        t.fresh = false;
        t.receive();
        t.silence(out, 0);
        t.begin(@intFromFloat(@floor((ctx.position + epsilon) / bar) * bar), ctx.position);
    }
    var from: usize = 0;
    if (t.exchange.waiting()) {
        if (t.queued.load(.acquire) == t.exchange.current().id) {
            const version = t.exchange.current().version;
            t.receive();
            if (t.exchange.current().version != version) t.replaced = true;
            // Notes that were due before this block have been played.
            t.seek(ctx.position - ctx.increment * (1 - epsilon));
        } else {
            // Another clip takes over at the next bar.
            const start = @ceil((ctx.position - epsilon) / bar) * bar;
            const frame = @max(0, @ceil((start - ctx.position) / ctx.increment - epsilon));
            if (frame < fl(ctx.frames)) {
                from = @intFromFloat(frame);
                t.run(out, ctx, 0, from);
                t.finish(ctx.position + frame * ctx.increment);
                t.receive();
                t.silence(out, @intCast(from));
                t.begin(@intFromFloat(start), start);
            }
        }
    }
    t.run(out, ctx, from, ctx.frames);
}
fn receive(t: *Track) void {
    _ = t.exchange.take();
    t.current.store(t.exchange.current().id, .release);
}
/// While stopped, a new clip takes over at once.
pub fn idle(t: *Track) void {
    if (t.exchange.waiting()) t.receive();
}
fn begin(t: *Track, origin: i64, position: f64) void {
    t.origin = origin;
    t.began.store(origin, .release);
    t.next = @intFromFloat(@floor((position - fl(origin) + epsilon) / ticks_per_step));
    if (t.due(t.next) + epsilon < position) t.next += 1;
    t.replaced = false;
    t.seek(position - epsilon);
}
/// The tick of step `k` with its swing.
fn due(t: *const Track, k: i64) f64 {
    const c = t.exchange.current();
    const at = c.place(k);
    return fl(c.settings.tick(at.index) + at.shift + t.origin);
}
/// Points `hand` at the first played note later than `position`.
fn seek(t: *Track, position: f64) void {
    const c = t.exchange.current();
    const local = position - fl(t.origin);
    t.pass = @intFromFloat(@floor(local / fl(c.length())));
    t.hand = 0;
    while (t.handDue()) |at| {
        if (at > position) break;
        t.advance();
    }
}
fn handDue(t: *const Track) ?f64 {
    const c = t.exchange.current();
    if (c.count == 0 or c.played[0].start >= c.length()) return null;
    return fl(t.origin + t.pass * c.length() + c.played[t.hand].start);
}
fn advance(t: *Track) void {
    const c = t.exchange.current();
    t.hand += 1;
    // What lies past the end waits until the clip is longer.
    if (t.hand < c.count and c.played[t.hand].start < c.length()) return;
    t.hand = 0;
    t.pass += 1;
}

fn run(t: *Track, out: []sig.Signal, ctx: *const sig.Context, from: usize, to: usize) void {
    const c = t.exchange.current();
    const length = fl(c.length());
    for (out[phase].cv.data[0][from..to], from..) |*v, i| {
        v.* = @floatCast(@mod(ctx.position + fl(i) * ctx.increment - fl(t.origin), length) / length);
    }
    if (!t.recording.load(.acquire)) t.finish(ctx.position + fl(from) * ctx.increment);
    var opening = ctx.jump and from == 0;
    var frame = from;
    var live: usize = 0;
    while (live < ctx.live.len and ctx.live[live].frame < from) live += 1;
    while (true) {
        var at = t.due(t.next);
        if (t.cursor < t.pending.count) at = @min(at, fl(t.pending.items[t.cursor].tick + t.place.shift));
        if (t.voices.count > 0) at = @min(at, fl(t.voices.due));
        if (t.handDue()) |h| at = @min(at, h);
        for (t.held[0..t.holding]) |h| at = @min(at, fl(h.end));
        var wait = @ceil((at - ctx.position) / ctx.increment - epsilon);
        if (live < ctx.live.len) wait = @min(wait, fl(ctx.live[live].frame));
        if (wait >= fl(to)) return;
        frame = @max(frame, @as(usize, @intFromFloat(@max(0, wait))));
        if (frame >= to) return;
        const f: u16 = @intCast(frame);
        const now = ctx.position + fl(frame) * ctx.increment + epsilon;
        if (t.due(t.next) <= now) {
            if (t.replaced) t.voices.cut(0xffff, @intFromFloat(t.due(t.next)));
            t.replaced = false;
            t.place = c.place(t.next);
            list(c, &t.work, t.place, opening, &t.pending);
            // From here on, song time instead of clip time.
            t.place.shift += t.origin;
            if (t.place.end) |*end| end.* += t.origin;
            t.cursor = 0;
            t.next += 1;
            opening = false;
        }
        t.expire(out, f, now);
        while (t.cursor < t.pending.count and fl(t.pending.items[t.cursor].tick + t.place.shift) <= now) {
            const group = heard(c, t.place, &t.pending, &t.cursor, &t.group);
            t.voices.cutGroup(group);
            t.expire(out, f, now);
            for (group) |a| {
                // Lanes keep their own channel here, so the channel names the jack.
                if (a.note.channel >= lanes or t.voices.count == t.voices.items.len) continue;
                if (t.press(out, f, @intCast(a.note.channel), a.note.pitch, a.note.velocity)) t.voices.add(a);
            }
        }
        while (t.handDue()) |h| {
            if (h > now) break;
            const n = c.played[t.hand];
            const end = t.origin + (t.pass + 1) * c.length();
            if (t.holding < t.held.len and t.press(out, f, n.lane, n.pitch, n.velocity)) {
                t.held[t.holding] = .{ .lane = n.lane, .pitch = n.pitch, .end = @min(end, @as(i64, @intFromFloat(h)) + n.length) };
                t.holding += 1;
            }
            t.advance();
        }
        while (live < ctx.live.len and ctx.live[live].frame <= frame) : (live += 1) t.key(out, ctx, ctx.live[live]);
    }
}
fn fl(v: anytype) f64 {
    return @floatFromInt(v);
}
/// Ends what the clip plays. Keys that are down stay down.
fn silence(t: *Track, out: []sig.Signal, frame: u16) void {
    t.pending.count = 0;
    t.cursor = 0;
    t.voices.cutAll();
    for (t.held[0..t.holding]) |*h| h.end = std.math.minInt(i64);
    t.expire(out, frame, 0);
}
fn expire(t: *Track, out: []sig.Signal, frame: u16, now: f64) void {
    while (t.voices.ended(now)) |i| {
        const n = t.voices.items[i].note;
        t.lift(out, frame, @intCast(n.channel), n.pitch);
        t.voices.remove(i);
    }
    var i: usize = 0;
    while (i < t.holding) {
        const h = t.held[i];
        if (fl(h.end) > now) {
            i += 1;
            continue;
        }
        t.lift(out, frame, h.lane, h.pitch);
        t.holding -= 1;
        t.held[i] = t.held[t.holding];
    }
}
/// A note on, or false when there is no room for it. There is always room
/// left to end every note that sounds, so none can hang.
fn press(t: *Track, out: []sig.Signal, frame: u16, lane: u2, pitch: u7, velocity: u7) bool {
    const n = &t.sounding[lane][pitch];
    const since = &t.since[lane][pitch];
    if (out[all].notes.count + t.total + 3 > out[all].notes.items.len or n.* == 255) return false;
    if (n.* == 0 or since.* != t.now + frame) {
        if (n.* > 0) send(out, frame, lane, pitch, 0) else t.total += 1;
        send(out, frame, lane, pitch, @max(1, velocity));
        since.* = t.now + frame;
    }
    n.* += 1;
    return true;
}
fn lift(t: *Track, out: []sig.Signal, frame: u16, lane: u2, pitch: u7) void {
    const n = &t.sounding[lane][pitch];
    // Whoever listens takes the ends on a frame before the beginnings.
    if (n.* == 1 and t.since[lane][pitch] == t.now + frame and t.lates < t.late.len) {
        t.late[t.lates] = .{ .lane = lane, .pitch = pitch };
        t.lates += 1;
        return;
    }
    n.* -= 1;
    if (n.* > 0) return;
    t.total -= 1;
    send(out, frame, lane, pitch, 0);
}
fn send(out: []sig.Signal, frame: u16, lane: u2, pitch: u7, velocity: u7) void {
    for ([_]usize{ all, first_lane + @as(usize, lane) }) |jack| {
        _ = out[jack].notes.push(.{ .frame = frame, .on = velocity > 0, .lane = lane, .pitch = pitch, .velocity = velocity, .drum = lane == drum_lane });
    }
}
fn key(t: *Track, out: []sig.Signal, ctx: *const sig.Context, l: sig.Live) void {
    const k = &t.keys[l.pitch];
    const frame: u16 = @intCast(l.frame);
    // What the player heard at that moment, not what plays by now.
    const at = ctx.position - fl(t.origin) + (fl(l.frame) - l.late) * ctx.increment;
    if (l.on) {
        // A second press without a release is an echo of our own output.
        if (k.* != null) return;
        const armed = t.armed.load(.monotonic);
        if (armed >= lanes) return;
        const lane: u2 = @intCast(armed);
        if (!t.press(out, frame, lane, l.pitch, l.velocity)) return;
        k.* = .{ .lane = lane, .velocity = l.velocity, .start = if (!l.trial and ctx.playing and t.recording.load(.acquire)) at else null };
    } else if (k.*) |down| {
        t.lift(out, frame, down.lane, l.pitch);
        t.store(l.pitch, down, at);
        k.* = null;
    }
}
fn store(t: *Track, pitch: u7, k: Key, end: f64) void {
    const start = k.start orelse return;
    _ = t.takes.push(.{ .clip = t.exchange.current().id, .lane = k.lane, .pitch = pitch, .velocity = k.velocity, .start = start, .end = @max(start, end) });
}
/// Recording ends. Keys that are still down are stored as far as they got.
fn finish(t: *Track, position: f64) void {
    for (&t.keys, 0..) |*k, pitch| if (k.*) |*down| {
        t.store(@intCast(pitch), down.*, position - fl(t.origin));
        down.start = null;
    };
}

/// Main thread: the notes of one time around the clip, for drawing.
pub const Lister = struct {
    const Known = struct { pass: i64, id: u32, version: u32, steps: u16, sequencer: bool };
    work: Stage.Workspace = undefined,
    step: Pattern.Attacks = .{},
    group: Pattern.Attacks = .{},
    notes: [8192]Drawn = undefined,
    count: usize = 0,
    known: ?Known = null,
    pub const Drawn = struct { lane: usize, pitch: u7, velocity: u7, tick: i64, end: i64 };
    /// Ticks since the clip's first bar.
    pub fn sequence(l: *Lister, c: *const Clip, index: i64) []const Drawn {
        const want = Known{ .pass = index, .id = c.id, .version = c.version, .steps = c.steps, .sequencer = c.sequencer };
        if (l.known) |k| if (std.meta.eql(k, want)) return l.notes[0..l.count];
        l.known = want;
        l.count = 0;
        const steps: i64 = c.steps;
        var k = index * steps;
        while (k < (index + 1) * steps) : (k += 1) {
            const at = c.place(k);
            list(c, &l.work, at, k == 0, &l.step);
            var i: usize = 0;
            while (i < l.step.count) for (heard(c, at, &l.step, &i, &l.group)) |a| {
                if (l.count == l.notes.len) return &l.notes;
                l.notes[l.count] = .{ .lane = a.lane, .pitch = a.note.pitch, .velocity = a.note.velocity, .tick = a.tick, .end = a.end };
                l.count += 1;
            };
        }
        return l.notes[0..l.count];
    }
};
