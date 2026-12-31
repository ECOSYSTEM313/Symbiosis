//! Clips that stay the same in several places of the grid. Change one of them, and
//! the others follow. Name, notes or sound, knobs and length are shared. THEN and
//! the launch timing belong to the place.
//!
//! Whoever was changed is told by what it held the last time, so that the change
//! is never overwritten by a copy that nobody touched.
const std = @import("std");
const Session = @import("session.zig");
const Project = @import("project.zig");
const Slot = Session.Slot;
const Spot = Session.Spot;

/// Puts a copy of the open clip on the next free place below, which stays with it.
pub fn duplicate(s: *Session, io: ?std.Io) !void {
    const from = if (s.time.front) null else s.at(s.open);
    const slot = from orelse return error.NoClipToLink;
    if (slot.recording()) return error.Recording;
    const i = s.open.strip;
    const place: Spot = for (1..Session.scenes) |k| {
        const scene = (s.open.scene + k) % Session.scenes;
        if (s.strips.items[i].clips[scene] == null) break .{ .strip = i, .scene = scene };
    } else return error.TooManyClips;
    if (slot.link == 0) slot.link = number(s, io);
    try s.putClip(place, slot);
    note(s, s.at(s.open).?);
    note(s, s.at(place).?);
}
/// The open clip goes its own way again. The others stay together.
pub fn unlink(s: *Session) void {
    const slot = (if (s.time.front) null else s.at(s.open)) orelse return;
    slot.link = 0;
}
/// How many places hold the same clip as this one, itself counted.
pub fn count(s: *const Session, link: u32) usize {
    if (link == 0) return 0;
    var n: usize = 0;
    for (s.strips.items) |*x| for (x.clips) |c| {
        if (c) |slot| n += @intFromBool(slot.link == link);
    };
    return n;
}
/// Numbers come from chance, so that clips brought over from another song do not
/// fall in with those that are here.
fn number(s: *const Session, io: ?std.Io) u32 {
    var x: u32 = 0;
    while (x == 0 or count(s, x) > 0) {
        if (io) |it| it.random(std.mem.asBytes(&x)) else x +%= s.last_clip +% 1;
    }
    return x;
}
/// Takes what a clip holds now as agreed.
fn note(s: *Session, slot: *Slot) void {
    slot.synced = Project.fingerprint(s.engine.alloc, s, slot) catch 0;
}
/// After a song has been read: nothing has changed yet.
pub fn settle(s: *Session) void {
    for (s.strips.items) |*x| for (x.clips) |c| {
        if (c) |slot| if (slot.link != 0) note(s, slot);
    };
}

/// After an edit: who has changed gives what it holds to the others. The open one
/// goes first.
pub fn sync(s: *Session) void {
    if (!s.time.front) if (s.at(s.open)) |slot| if (slot.link != 0) spread(s, s.open, slot);
    for (s.strips.items, 0..) |*x, i| for (x.clips, 0..) |c, scene| {
        if (c) |slot| if (slot.link != 0) spread(s, .{ .strip = i, .scene = scene }, slot);
    };
}
fn spread(s: *Session, at: Spot, from: *Slot) void {
    if (from.recording()) return;
    const now = Project.fingerprint(s.engine.alloc, s, from) catch return;
    if (now == from.synced) return;
    from.synced = now;
    for (s.strips.items, 0..) |*x, i| for (x.clips, 0..) |c, scene| {
        const to = c orelse continue;
        if (to == from or to.link != from.link or to.recording()) continue;
        if (std.meta.activeTag(to.body) != std.meta.activeTag(from.body)) continue;
        take(s, to, from, at.strip, .{ .strip = i, .scene = scene });
        note(s, to);
    };
}
fn take(s: *Session, to: *Slot, from: *const Slot, from_strip: usize, at: Spot) void {
    to.name = from.name;
    switch (from.body) {
        .notes => |*n| {
            const id = to.body.notes.clip.id;
            to.body.notes = n.*;
            to.body.notes.clip.id = id;
        },
        .sound => |*c| {
            var new = c.*;
            new.id = to.body.sound.id;
            new.version = to.body.sound.version +% 1;
            new.comp.hold();
            to.body.sound.comp.release();
            to.body.sound = new;
        },
    }
    s.adapt(to, from_strip, at.strip);
    if (s.strips.items[at.strip].launched == at.scene) s.hand(at.strip, to);
}
