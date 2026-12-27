//! Writes down what was recorded on the MIDI tracks: notes, and how the wheels
//! moved. Each goes into the clip that played at that time.
const std = @import("std");
const Track = @import("../rack/track.zig");
const Session = @import("session.zig");
const Timeline = @import("timeline.zig");
const Trail = @import("trail.zig");
const Curves = Track.Curves;
const Scribe = @This();

/// One for each wheel that somebody moves right now.
pens: std.ArrayList(Curves.Pen) = .empty,
/// News for the window: a clip was full, something came in after the end of the
/// recording, and which wheel of the open clip has moved for the first time.
brimful: bool = false,
belated: bool = false,
began: ?Curves.Wheel = null,

pub fn deinit(x: *Scribe, alloc: std.mem.Allocator) void {
    for (x.pens.items) |*p| p.deinit(alloc);
    x.pens.deinit(alloc);
}
/// Files what was recorded since the last call. True if there was anything.
pub fn collect(s: *Session) bool {
    return file(s, false);
}
/// The same, but nothing waits any longer.
pub fn settle(s: *Session) void {
    _ = file(s, true);
}
/// Something is still held back, or has come in since.
pub fn waits(s: *const Session) bool {
    return for (s.strips.items) |*x| {
        if (x.sort() == .midi and !x.module.state.track.takes.empty()) break true;
    } else false;
}
fn file(s: *Session, all: bool) bool {
    var any = false;
    for (0..s.strips.items.len) |i| if (s.strips.items[i].sort() == .midi) {
        // Most of what comes in is for one and the same clip.
        var last: ?u32 = null;
        const takes = &s.strips.items[i].module.state.track.takes;
        while (takes.first()) |take| {
            if (!all and take.* == .note and soon(s, &take.note)) break;
            defer _ = takes.pop();
            const id = switch (take.*) {
                .press => |x| {
                    if (Trail.goal(s, i, 0, x.home, x.at, std.math.inf(f64))) |at| any = Trail.reach(s, i, at) != null or any;
                    continue;
                },
                .note => |*n| if (n.home != null) place(s, i, n) else note(s, i, n),
                .turn => |*t| turn(s, i, t),
                .over => |*o| over(s, i, o),
            } orelse continue;
            if (last) |k| if (k != id) s.changed(k);
            last = id;
            any = true;
        }
        if (last) |k| s.changed(k);
    };
    // Somebody has deleted a clip in which a wheel was on its way.
    var n = s.scribe.pens.items.len;
    while (n > 0) {
        n -= 1;
        const p = &s.scribe.pens.items[n];
        if (s.trackBy(p.clip) == null) lift(s, p.clip, p.wheel);
    }
    if (any and !s.capture and !s.trail.on()) s.scribe.belated = true;
    return any;
}
/// A note moves to a place that the song has not reached yet, for somebody was a little
/// too early. It has to wait until then, or else it would be heard twice.
fn soon(s: *const Session, n: *const Track.Take.Note) bool {
    if (!s.snap) return false;
    const now = if (n.clip != Track.nothing.id) s.passed(n.clip) orelse return false else (s.engine.place() orelse return false) - fl(n.home orelse return false);
    const ahead = @round(n.start / step) * step - now;
    return ahead > 0 and ahead <= step / 2;
}
const step: f64 = Track.ticks_per_step;
fn fl(v: anytype) f64 {
    return @floatFromInt(v);
}
/// On the timeline every note has a place, and that decides which clip it goes into. It
/// lasts no longer than that.
fn place(s: *Session, i: usize, n: *const Track.Take.Note) ?u32 {
    const long = n.end - n.start;
    const at = Trail.goal(s, i, n.clip, n.home.?, n.start, long) orelse return null;
    var id = Trail.reach(s, i, at) orelse return null;
    for (0..2) |_| {
        if (lay(s, id, at, n, &n.expression) orelse return null) return id;
        id = Trail.part(s, id, at) orelse break;
    }
    // There may still be room for the note without its gestures.
    s.scribe.brimful = true;
    _ = lay(s, id, at, n, &.{ .member = n.expression.member, .release = n.expression.release }) orelse return null;
    return id;
}
fn lay(s: *Session, id: u32, at: i64, n: *const Track.Take.Note, moves: *const Track.Mpe.Gesture) ?bool {
    const long = n.end - n.start;
    const b = Timeline.at(s, Timeline.find(s, id).?).*;
    const c = clipBy(s, id) orelse return null;
    const most = @min(c.length(), b.end() - at);
    const length = std.math.clamp(@round(long), fl(@min(30, most)), fl(most));
    return c.addGesture(.{
        .start = @intCast(@mod(at - b.origin(), c.length())),
        .length = @intFromFloat(length),
        .lane = n.lane,
        .pitch = n.pitch,
        .velocity = n.velocity,
    }, &moves.over(long, length));
}
/// All of these tell which clip has changed.
fn note(s: *Session, i: usize, n: *const Track.Take.Note) ?u32 {
    const id = if (s.trackBy(n.clip) != null) n.clip else early(s, i, n) orelse return null;
    const c = clipBy(s, id) orelse return null;
    const length: f64 = @floatFromInt(c.length());
    const start = if (s.snap) @round(n.start / step) * step else @round(n.start);
    const long = std.math.clamp(@round(n.end - n.start), 30, length);
    const y = Track.Clip.Played{
        .start = @intFromFloat(@mod(start, length)),
        .length = @intFromFloat(long),
        .lane = n.lane,
        .pitch = n.pitch,
        .velocity = n.velocity,
    };
    if (!c.addGesture(y, &n.expression.over(n.end - n.start, long))) {
        // There may still be room for the note without its gestures.
        s.scribe.brimful = true;
        _ = c.addGesture(y, &.{ .member = n.expression.member, .release = n.expression.release });
    }
    return id;
}
fn clipBy(s: *Session, id: u32) ?*Track.Clip {
    const c = s.benchBy(id) orelse return null;
    return if (c.body == .notes) &c.body.notes.clip else null;
}
/// Where a note goes that was played while the track had no clip. A track with
/// a device of its own gets one now. On the open one a clip waits for its bar
/// already, and whoever is only a little too early meant its beginning.
fn early(s: *Session, i: usize, n: *const Track.Take.Note) ?u32 {
    if (n.clip != Track.nothing.id) return null;
    const x = &s.strips.items[i];
    if (x.launched) |scene| {
        const ahead = @as(f64, @floatFromInt(s.time.meters.at(@intFromFloat(@floor(n.start))).end)) - n.start;
        return if (Session.Ears.own(s, i) or ahead <= Track.ticks_per_step) x.clips[scene].?.id() else null;
    }
    if (!Session.Ears.own(s, i)) return null;
    const scene = for (0..Session.scenes) |k| {
        if (x.clips[(s.open.scene + k) % Session.scenes] == null) break (s.open.scene + k) % Session.scenes;
    } else return null;
    const spot = Session.Spot{ .strip = i, .scene = scene };
    s.blankClip(spot) catch return null;
    s.launch(spot);
    return s.at(spot).?.id();
}

fn penOf(s: *Session, clip: u32, wheel: Curves.Wheel) ?usize {
    for (s.scribe.pens.items, 0..) |*p, k| if (p.clip == clip and p.wheel == wheel) return k;
    return null;
}
/// The clip in which somebody moves a wheel of a track, whichever that is.
fn strayed(s: *const Session, i: usize, wheel: Curves.Wheel) ?u32 {
    return for (s.scribe.pens.items) |*p| {
        if (p.wheel == wheel and s.trackBy(p.clip) == i) break p.clip;
    } else null;
}
/// The movement is over.
fn lift(s: *Session, clip: u32, wheel: Curves.Wheel) void {
    const k = penOf(s, clip, wheel) orelse return;
    s.scribe.pens.items[k].deinit(s.engine.alloc);
    _ = s.scribe.pens.swapRemove(k);
}
/// A wheel has moved. Only a clip that plays can keep that, or on the timeline one that
/// somebody gets because they play where nothing lies.
fn turn(s: *Session, i: usize, given: *const Track.Take.Turn) ?u32 {
    var own = given.*;
    const t = &own;
    if (t.home) |home| {
        if (t.clip == Track.nothing.id) {
            t.clip = Trail.reach(s, i, home + @as(i64, @intFromFloat(@floor(@max(0, t.at))))) orelse return null;
            t.at += fl(home - Timeline.at(s, Timeline.find(s, t.clip).?).origin());
        }
        // Who plays along hears all of it a little later than it is played.
        if (Timeline.find(s, t.clip)) |r| t.at = @max(t.at, fl(Timeline.at(s, r).from));
    }
    // It has begun in another clip.
    if (!t.first and penOf(s, t.clip, t.wheel) == null) if (strayed(s, i, t.wheel)) |clip| {
        lift(s, clip, t.wheel);
        t.first = true;
    };
    // It stays where it is for as long as the clip grows.
    if (s.trail.grows(t.clip) or t.clip != given.clip) t.until = fl((clipBy(s, t.clip) orelse return null).length());
    // Where it rests, nobody holds it any more.
    defer if (t.value == 0 and Curves.springs(t.wheel.number())) lift(s, t.clip, t.wheel);
    if (t.first) lift(s, t.clip, t.wheel);
    if (s.trackBy(t.clip) == null) {
        lift(s, t.clip, t.wheel);
        return null;
    }
    const c = clipBy(s, t.clip) orelse return null;
    write(s, c, t) catch {
        // Without room or memory the movement ends here.
        lift(s, t.clip, t.wheel);
        s.scribe.brimful = true;
        return t.clip;
    };
    const open = if (s.opened()) |x| x.id() == t.clip else false;
    if (t.first and open and s.scribe.fresh(t)) s.scribe.began = t.wheel;
    return t.clip;
}
fn fresh(x: *const Scribe, t: *const Track.Take.Turn) bool {
    for (x.pens.items) |*p| if (p.clip == t.clip and p.wheel == t.wheel) return p.old.items.len == 0;
    return false;
}
fn write(s: *Session, c: *Track.Clip, t: *const Track.Take.Turn) !void {
    const alloc = s.engine.alloc;
    const springs = Curves.springs(t.wheel.number());
    const value = Curves.valueOf(t.value);
    if (t.first) {
        const rest: i16 = if (springs) 0 else if (std.math.isNan(t.before)) value else Curves.valueOf(t.before);
        var p = try Curves.Pen.init(alloc, t.clip, t.wheel, rest, &c.curves);
        errdefer p.deinit(alloc);
        try s.scribe.pens.append(alloc, p);
    }
    // One without a beginning was already given up.
    const p = &s.scribe.pens.items[penOf(s, t.clip, t.wheel) orelse return];
    const tick: i64 = @intFromFloat(@round(t.at));
    // Devices send at least this often while something moves.
    const pause = 0.03 * s.engine.speed() / 60 * 960;
    try p.to(alloc, tick, value, @intFromFloat(pause));
    // As the clip starts over, it is the clip's turn again.
    p.until = if (springs) tick else @as(i64, @intFromFloat(@round(t.until))) - 1;
    if (!try p.write(alloc, &c.curves, c.length(), p.until)) return error.NoRoom;
}
/// The recording has ended in the middle of a movement. What lies behind it is
/// as it was before.
fn over(s: *Session, i: usize, x: *const Track.Take.Over) ?u32 {
    var clip = x.clip;
    var tick = x.at;
    if (penOf(s, clip, x.wheel) == null) {
        // It is in the one that was made for it, or that came before.
        clip = strayed(s, i, x.wheel) orelse return null;
        const home = x.home orelse 0;
        if (Timeline.find(s, clip)) |r| tick += fl(home - Timeline.at(s, r).origin());
    }
    const k = penOf(s, clip, x.wheel) orelse return null;
    defer lift(s, clip, x.wheel);
    const springs = Curves.springs(x.wheel.number());
    // Behind a clip that grows there is nothing to go back to.
    if (!springs and s.trail.grows(clip)) return clip;
    const c = clipBy(s, clip) orelse return null;
    const p = &s.scribe.pens.items[k];
    const at: i64 = @intFromFloat(@round(tick));
    const fits = p.write(s.engine.alloc, &c.curves, c.length(), if (springs) at else @min(p.until, at)) catch false;
    if (!fits) s.scribe.brimful = true;
    return clip;
}
