//! Writes down what was recorded on the MIDI tracks: notes, and how the wheels
//! moved. Each goes into the clip that played at that time.
const std = @import("std");
const Track = @import("../rack/track.zig");
const Session = @import("session.zig");
const Curves = Track.Curves;
const Spot = Session.Spot;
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
    var any = false;
    for (s.strips.items, 0..) |*x, i| if (x.sort() == .midi) {
        var changed = std.StaticBitSet(Session.scenes).empty;
        while (x.module.state.track.takes.pop()) |take| {
            const spot = switch (take) {
                .note => |*n| note(s, i, n),
                .turn => |*t| turn(s, t),
                .over => |*o| over(s, o.clip, o.wheel, o.at),
            } orelse continue;
            if (spot.strip == i) changed.set(spot.scene);
            any = true;
        }
        if (x.launched) |scene| if (changed.isSet(scene)) s.hand(i, x.clips[scene]);
    };
    if (any and !s.capture) s.scribe.belated = true;
    return any;
}
fn note(s: *Session, i: usize, n: *const Track.Take.Note) ?Spot {
    const spot = s.spotOf(n.clip) orelse early(s, i, n) orelse return null;
    const c = clipAt(s, spot) orelse return null;
    const step: f64 = Track.ticks_per_step;
    const length: f64 = @floatFromInt(c.length());
    const start = if (s.snap) @round(n.start / step) * step else @round(n.start);
    if (!c.add(.{
        .start = @intFromFloat(@mod(start, length)),
        .length = @intFromFloat(std.math.clamp(@round(n.end - n.start), 30, length)),
        .lane = n.lane,
        .pitch = n.pitch,
        .velocity = n.velocity,
    })) s.scribe.brimful = true;
    return spot;
}
fn clipAt(s: *const Session, spot: Spot) ?*Track.Clip {
    const c = s.at(spot) orelse return null;
    return if (c.body == .notes) &c.body.notes.clip else null;
}
/// Where a note goes that was played while the track had no clip. A track with
/// a device of its own gets one now. On the open one a clip waits for its bar
/// already, and whoever is only a little too early meant its beginning.
fn early(s: *Session, i: usize, n: *const Track.Take.Note) ?Spot {
    if (n.clip != Track.nothing.id) return null;
    const x = &s.strips.items[i];
    if (x.launched) |scene| {
        const ahead = Track.bar - @mod(n.start, Track.bar);
        return if (x.source.from != .open or ahead <= Track.ticks_per_step) .{ .strip = i, .scene = scene } else null;
    }
    if (x.source.from == .open) return null;
    const scene = for (0..Session.scenes) |k| {
        if (x.clips[(s.open.scene + k) % Session.scenes] == null) break (s.open.scene + k) % Session.scenes;
    } else return null;
    const spot = Spot{ .strip = i, .scene = scene };
    s.blankClip(spot) catch return null;
    s.launch(spot);
    return spot;
}

fn penOf(s: *Session, clip: u32, wheel: Curves.Wheel) ?usize {
    for (s.scribe.pens.items, 0..) |*p, k| if (p.clip == clip and p.wheel == wheel) return k;
    return null;
}
/// The movement is over.
fn lift(s: *Session, clip: u32, wheel: Curves.Wheel) void {
    const k = penOf(s, clip, wheel) orelse return;
    s.scribe.pens.items[k].deinit(s.engine.alloc);
    _ = s.scribe.pens.swapRemove(k);
}
/// A wheel has moved. Only a clip that plays can keep that.
fn turn(s: *Session, t: *const Track.Take.Turn) ?Spot {
    // Where it rests, nobody holds it any more.
    defer if (t.value == 0 and Curves.springs(t.wheel.number())) lift(s, t.clip, t.wheel);
    if (t.first) lift(s, t.clip, t.wheel);
    const spot = s.spotOf(t.clip) orelse {
        lift(s, t.clip, t.wheel);
        return null;
    };
    const c = clipAt(s, spot) orelse return null;
    write(s, c, t) catch {
        // Without room or memory the movement ends here.
        lift(s, t.clip, t.wheel);
        s.scribe.brimful = true;
        return spot;
    };
    if (t.first and std.meta.eql(spot, s.open) and s.scribe.fresh(t)) s.scribe.began = t.wheel;
    return spot;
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
fn over(s: *Session, clip: u32, wheel: Curves.Wheel, tick: f64) ?Spot {
    const k = penOf(s, clip, wheel) orelse return null;
    defer lift(s, clip, wheel);
    const spot = s.spotOf(clip) orelse return null;
    const c = clipAt(s, spot) orelse return null;
    const p = &s.scribe.pens.items[k];
    const at: i64 = @intFromFloat(@round(tick));
    const fits = p.write(s.engine.alloc, &c.curves, c.length(), if (Curves.springs(wheel.number())) at else @min(p.until, at)) catch false;
    if (!fits) s.scribe.brimful = true;
    return spot;
}
