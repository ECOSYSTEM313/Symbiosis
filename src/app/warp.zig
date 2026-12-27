//! An audition is a private copy. Anchors that were present when it opened
//! and both edges of the chosen take are fixed throughout the edit.
const std = @import("std");
const Session = @import("session.zig");
const Track = @import("../rack/track.zig");
const Tape = @import("../rack/tape.zig");
const List = Tape.Pins;
const Pin = List.Pin;
const Recall = @import("recall.zig");
const Edit = @This();

pub const Hit = struct {
    frame: i64,
    before: f64,
    after: f64,
    locked: bool = false,
    fixed: bool = false,
};
original: Tape.Clip,
trial: Tape.Clip,
track: u32,
tempo: f64,
mode: Tape.Warp,
timing: Recall.Options = .{ .grid = 3, .strength = 50 },
natural: bool = false,
hits: [List.most]Hit = undefined,
count: usize = 0,
selected: usize = 0,
listening: bool = false,
started: bool = false,
audition: u32 = 0,
valid: bool = false,
changed: usize = 0,

fn fl(v: anytype) f64 {
    return @floatFromInt(v);
}
pub fn create(s: *Session, tempo: f64) !*Edit {
    const c = s.sound() orelse return error.NoSoundClip;
    if (c.record or s.recording() or s.hands.writing()) return error.Recording;
    const x = c.comp.open();
    if (!x.here()) return error.NothingToPin;
    const w = try s.engine.alloc.create(Edit);
    errdefer s.engine.alloc.destroy(w);
    w.* = .{ .original = c.*, .trial = c.*, .track = s.strip().module.id, .tempo = tempo, .mode = if (c.warp == .off) .beats else c.warp };
    w.original.comp.hold();
    w.trial.comp.hold();
    errdefer w.original.comp.release();
    errdefer w.trial.comp.release();
    w.trial.warp = w.mode;
    const end = w.limit(&w.trial);
    for (x.sound.?.onsets) |frame| {
        const tick = w.trial.tickAt(x, tempo, fl(frame));
        if (tick <= 0 or tick >= end) continue;
        if (w.count == List.most) return error.TooManyPins;
        const before = if (c.reverse) end - tick else tick;
        w.hits[w.count] = .{ .frame = frame, .before = before, .after = before };
        w.count += 1;
    }
    if (c.reverse and w.count > 0) w.selected = w.count - 1;
    try w.refresh(s);
    return w;
}
pub fn destroy(w: *Edit, s: *Session) void {
    w.restore(s);
    w.original.comp.release();
    w.trial.comp.release();
    s.engine.alloc.destroy(w);
}
fn limit(w: *const Edit, c: *const Tape.Clip) f64 {
    const x = c.comp.open();
    const long = fl(c.length());
    return if (c.sections() == 1) @min(long, c.tickAt(x, w.tempo, fl(x.sound.?.frames.len))) else long;
}
pub fn display(w: *const Edit, c: *const Tape.Clip, frame: i64) f64 {
    const tick = c.tickAt(c.comp.open(), w.tempo, fl(frame));
    return if (c.reverse) w.limit(c) - tick else tick;
}
fn insert(pins: *[List.most]Pin, n: *usize, p: Pin) !bool {
    var i = n.*;
    while (i > 0 and pins[i - 1].frame > p.frame) i -= 1;
    if (i > 0 and !List.near(pins[i - 1], p)) return false;
    if (i < n.* and !List.near(p, pins[i])) return false;
    if (n.* == List.most) return error.TooManyPins;
    std.mem.copyBackwards(Pin, pins[i + 1 .. n.* + 1], pins[i..n.*]);
    pins[i] = p;
    n.* += 1;
    return true;
}
/// Rebuild from the unedited map on every change, including a reduction in
/// strength. A rejected correction cannot put a later attack before this one.
pub fn refresh(w: *Edit, s: *Session) !void {
    w.valid = false;
    const x = w.original.comp.open();
    const t = &w.trial.comp.takes[w.trial.comp.chosen];
    const old = x.list();
    const rate = Session.Pins.pace(x);
    const raw = fl(x.from);
    const end = raw + fl(w.original.length()) * rate;
    const limit_tick = if (w.original.sections() == 1) @min(fl(w.original.length()), (List.placeOf(old, fl(x.sound.?.frames.len)) - raw) / rate) else fl(w.original.length());
    var pins: [List.most]Pin = undefined;
    var n = old.len;
    @memcpy(pins[0..n], old);
    const first: i64 = @intFromFloat(@round(List.frameOf(old, raw)));
    const last: i64 = @intFromFloat(@round(@min(fl(x.sound.?.frames.len), List.frameOf(old, end))));
    for ([_]i64{ first, last }) |frame| {
        _ = try insert(&pins, &n, .{ .frame = frame, .at = List.clean(List.placeOf(old, fl(frame))) });
    }
    // Hold the original hit locations first, so a correction can never
    // steal a neighbouring onset. Near-duplicate hits ride with that anchor.
    var proposed: [List.most]Pin = undefined;
    var len: usize = 0;
    var next: usize = 0;
    for (w.hits[0..w.count]) |*h| {
        h.fixed = true;
        while (next < n and pins[next].frame <= h.frame) : (next += 1) {
            if (len == List.most) return error.TooManyPins;
            proposed[len] = pins[next];
            len += 1;
        }
        const p = Pin{ .frame = h.frame, .at = List.clean(List.placeOf(old, fl(h.frame))) };
        if (len == 0 or next == n or !List.near(proposed[len - 1], p) or !List.near(p, pins[next])) continue;
        if (len == List.most) return error.TooManyPins;
        proposed[len] = p;
        len += 1;
        h.fixed = false;
    }
    if (len + n - next > List.most) return error.TooManyPins;
    @memcpy(proposed[len .. len + n - next], pins[next..n]);
    len += n - next;
    var index: usize = 0;
    w.changed = 0;
    for (w.hits[0..w.count]) |*h| {
        if (h.fixed or h.locked or w.timing.strength == 0) continue;
        while (index < len and proposed[index].frame < h.frame) index += 1;
        if (index == 0 or index + 1 >= len) continue;
        const target = fl(w.timing.snap(@intFromFloat(@round(h.before)), 16));
        var p = proposed[index];
        const tick = if (w.original.reverse) limit_tick - target else target;
        p.at = List.clean(raw + tick * rate);
        if (!List.near(proposed[index - 1], p) or !List.near(p, proposed[index + 1])) continue;
        if (p.at != proposed[index].at) w.changed += 1;
        proposed[index] = p;
    }
    const result = if (w.changed == 0) old else proposed[0..len];
    if (!List.fits(result)) return error.PinTooNear;
    const fresh = try List.create(s.engine.alloc, result);
    if (t.pins) |p| p.release();
    t.pins = fresh;
    w.trial.warp = w.mode;
    w.trial.transpose = if (w.natural) 0 else w.original.transpose;
    w.trial.cents = if (w.natural) 0 else w.original.cents;
    w.trial.version +%= 1;
    for (w.hits[0..w.count]) |*h| h.after = w.display(&w.trial, h.frame);
    w.valid = true;
    if (w.listening) try w.hear(s);
}
fn current(w: *Edit, s: *Session) !*Tape.Clip {
    if (s.recording() or s.hands.writing()) return error.Recording;
    const c = s.sound() orelse return error.ChangedTrack;
    if (s.strip().module.id != w.track or c.id != w.original.id or c.version != w.original.version or c.comp.chosen != w.original.comp.chosen or !c.alike(&w.original)) return error.ChangedTrack;
    if (!w.valid) return error.PinTooNear;
    return c;
}
pub fn hear(w: *Edit, s: *Session) !void {
    const c = try w.current(s);
    const tape = s.strip().module.state.tape;
    if (w.listening and tape.queued.load(.acquire) != w.audition) return error.ChangedTrack;
    if (!w.listening) {
        w.started = !s.engine.playing.load(.acquire);
        w.audition = if (!s.time.front and s.strip().launched == s.open.scene) c.id else Track.along.id - 2;
    }
    w.trial.id = w.audition;
    tape.give(&w.trial);
    w.trial.id = c.id;
    s.engine.playing.store(true, .release);
    w.listening = true;
}
pub fn restore(w: *Edit, s: *Session) void {
    if (!w.listening) return;
    w.listening = false;
    for (s.strips.items, 0..) |*x, i| {
        if (x.module.id != w.track or x.sort() != .audio) continue;
        if (x.module.state.tape.queued.load(.acquire) != w.audition) return;
        if (w.started and !s.recording()) s.engine.playing.store(false, .release);
        s.lead(i);
        break;
    }
}
pub fn apply(w: *Edit, s: *Session) !void {
    const c = try w.current(s);
    w.restore(s);
    const x = &c.comp.takes[c.comp.chosen];
    const fresh = w.trial.comp.open().pins;
    if (fresh) |p| p.refs += 1;
    if (x.pins) |p| p.release();
    x.pins = fresh;
    c.warp = w.trial.warp;
    c.transpose = w.trial.transpose;
    c.cents = w.trial.cents;
    c.version +%= 1;
    s.commit();
}
