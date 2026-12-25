//! Pins the beats of a recorded sound to those of the song, by hand or all at once. The
//! list itself, and what it means, is in `rack/pins.zig`. Main thread only.
const std = @import("std");
const Module = @import("../rack/module.zig");
const Track = @import("../rack/track.zig");
const Session = @import("session.zig");
const Tape = Module.Tape;
const Take = Tape.Comp.Take;
const List = Tape.Pins;
pub const Pin = List.Pin;
const grid = Track.ticks_per_step;

/// Even frames of a take that belong to a tick of the song, once it follows that.
pub fn pace(x: *const Take) f64 {
    return if (x.sound) |y| y.rate * 60 / (fl(x.tempo) / 100 * 960) else 1;
}
/// The tick of a pin in the clip, forwards.
pub fn tickOf(x: *const Take, p: Pin) f64 {
    return (p.at - fl(x.from)) / pace(x);
}
/// The take of the clip has these from now on.
fn give(s: *Session, c: *Tape.Clip, x: *Take, items: []const Pin) !void {
    const new = try List.create(s.engine.alloc, items);
    if (x.pins) |old| old.release();
    x.pins = new;
    c.version +%= 1;
    s.commit();
}
/// Without warping, a sound does not listen to any beat.
fn ready(c: *Tape.Clip, x: *const Take) !void {
    if (!x.here()) return error.NothingToPin;
    if (c.warp == .off) c.warp = .beats;
}
/// Where the clip begins, as the first of them.
fn begin(x: *const Take) Pin {
    return .{ .frame = @intFromFloat(@round(List.frameOf(x.list(), fl(x.from)))), .at = fl(x.from) };
}
/// Where a clip that is played backwards begins. If that were not held as well, all of it
/// would move as soon as one of its beats does.
fn end(c: *const Tape.Clip, x: *const Take) ?Pin {
    const y = x.sound orelse return null;
    const old = x.list();
    const at = fl(x.from) + fl(c.length()) * pace(x);
    const last = @min(fl(y.frames.len), List.frameOf(old, at));
    const frame: i64 = @intFromFloat(@round(last));
    return .{ .frame = frame, .at = List.clean(List.placeOf(old, fl(frame))) };
}
/// Pins a frame to where it is now, so nothing changes yet. The first time, the
/// beginning of the clip is pinned as well, for that is where it should stay.
pub fn add(s: *Session, c: *Tape.Clip, take: u8, frame: i64) !usize {
    const x = &c.comp.takes[take];
    if (!x.here()) return error.NothingToPin;
    const old = x.list();
    if (find(x, frame)) |n| return n;
    var room = try s.engine.alloc.alloc(Pin, old.len + 3);
    defer s.engine.alloc.free(room);
    const new = Pin{ .frame = frame, .at = List.clean(List.placeOf(old, fl(frame))) };
    @memcpy(room[0..old.len], old);
    var n = old.len;
    if (n == 0) {
        room[0] = begin(x);
        n = 1;
        if (c.reverse) if (end(c, x)) |p| if (p.frame > frame and List.near(room[0], p)) {
            room[1] = p;
            n = 2;
        };
    }
    const k = for (room[0..n], 0..) |p, i| {
        if (p.frame > frame) break i;
    } else n;
    std.mem.copyBackwards(Pin, room[k + 1 .. n + 1], room[k..n]);
    room[k] = new;
    n += 1;
    if (n > List.most) return error.TooManyPins;
    if (!List.fits(room[0..n])) return error.PinTooNear;
    try ready(c, x);
    try give(s, c, x, room[0..n]);
    return k;
}
pub fn find(x: *const Take, frame: i64) ?usize {
    return for (x.list(), 0..) |p, i| {
        if (p.frame == frame) break i;
    } else null;
}
/// Its frame belongs at another tick of the clip, forwards. It goes as far as its
/// neighbors let it.
pub fn move(s: *Session, c: *Tape.Clip, take: u8, n: usize, tick: f64) !void {
    const x = &c.comp.takes[take];
    const old = x.list();
    if (n >= old.len) return;
    const p = old[n];
    if (c.reverse and n + 1 == old.len and old.len < List.most) if (end(c, x)) |q| if (q.frame > p.frame and List.near(p, q)) {
        const more = try s.engine.alloc.alloc(Pin, old.len + 1);
        defer s.engine.alloc.free(more);
        @memcpy(more[0..old.len], old);
        more[old.len] = q;
        try give(s, c, x, more);
        return move(s, c, take, n, tick);
    };
    // A little less than the most that is possible, because places are rounded.
    const reach = List.reach * 0.99;
    var lo = -std.math.inf(f64);
    var hi = std.math.inf(f64);
    if (n > 0) {
        const far = fl(p.frame - old[n - 1].frame);
        lo = old[n - 1].at + far / reach;
        hi = old[n - 1].at + far * reach;
    }
    if (n + 1 < old.len) {
        const far = fl(old[n + 1].frame - p.frame);
        hi = @min(hi, old[n + 1].at - far / reach);
        lo = @max(lo, old[n + 1].at - far * reach);
    }
    const at = List.clean(@min(hi, @max(lo, fl(x.from) + tick * pace(x))));
    if (at == p.at or lo > hi) return;
    const room = try s.engine.alloc.dupe(Pin, old);
    defer s.engine.alloc.free(room);
    room[n].at = at;
    try give(s, c, x, room);
}
/// The sound goes evenly past it again. One alone would hold nothing, so it goes along.
pub fn drop(s: *Session, c: *Tape.Clip, take: u8, n: usize) !void {
    const x = &c.comp.takes[take];
    const old = x.list();
    if (n >= old.len) return;
    if (old.len == 2) return clear(s, c, take);
    const room = try s.engine.alloc.alloc(Pin, old.len - 1);
    defer s.engine.alloc.free(room);
    @memcpy(room[0..n], old[0..n]);
    @memcpy(room[n..], old[n + 1 ..]);
    // Its neighbors were each near enough to it, so together they are as well.
    try give(s, c, x, room);
}
/// The sound keeps its own time again. The clip begins with the same frame.
pub fn clear(s: *Session, c: *Tape.Clip, take: u8) !void {
    const x = &c.comp.takes[take];
    if (x.pins == null) return;
    const last = if (x.sound) |y| y.frames.len -| 1 else std.math.maxInt(u32);
    const from: u32 = @intFromFloat(std.math.clamp(@round(List.frameOf(x.list(), fl(x.from))), 0, fl(last)));
    try give(s, c, x, &.{});
    x.from = from;
    s.commit();
}
/// Everything that begins to sound within the clip goes to the nearest sixteenth. Each one
/// is looked for from where the one before has gone, so that a sound can drift away from
/// its tempo little by little. Tells how many there are.
pub fn fit(s: *Session, c: *Tape.Clip, take: u8) !usize {
    const x = &c.comp.takes[take];
    if (!x.here()) return error.NothingToPin;
    const old = x.list();
    const y = x.sound.?;
    const each = pace(x);
    const start = begin(x);
    const stop = List.frameOf(old, fl(x.from) + fl(c.length()) * each);
    var all: std.ArrayList(Pin) = .empty;
    defer all.deinit(s.engine.alloc);
    try all.append(s.engine.alloc, start);
    // The tick of the last one, as it was and as it should be.
    var was: f64 = 0;
    var now: f64 = 0;
    for (y.onsets) |o| {
        if (@as(i64, o) <= start.frame) continue;
        if (fl(o) >= stop) break;
        const tick = (List.placeOf(old, fl(o)) - fl(x.from)) / each;
        const by = @round((tick - was) / grid) * grid;
        // The first one has it, and the rest of a roll goes along.
        if (by == 0) continue;
        const p = Pin{ .frame = o, .at = List.clean(fl(x.from) + (now + by) * each) };
        if (!List.near(all.items[all.items.len - 1], p)) continue;
        if (all.items.len == List.most) return error.TooManyPins;
        try all.append(s.engine.alloc, p);
        was = tick;
        now += by;
    }
    const n = all.items.len - 1;
    if (n == 0) return error.NothingToPin;
    // Behind the last one it goes on at its own tempo.
    const last = all.items[n];
    const far = @max(2 * List.least, @as(i64, @intFromFloat(@round(grid * each))));
    if (n < List.most - 1) try all.append(s.engine.alloc, .{ .frame = last.frame + far, .at = last.at + fl(far) });
    try ready(c, x);
    try give(s, c, x, all.items);
    return n;
}
fn fl(v: anytype) f64 {
    return @floatFromInt(v);
}
