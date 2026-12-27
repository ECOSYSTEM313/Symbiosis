//! Notes that follow the chords of the song. Whatever is played lands on a note of the
//! chord that sounds at that time, or one key plays all of it. What is held can go
//! along when the chord changes. Without chords every note goes straight through.
const std = @import("std");
const theory = @import("theory");
const flow = @import("flow.zig");
const Chord = theory.Chord;
const Flow = flow.Flow;
const Key = flow.Key;
const Clock = flow.Clock;
const Flyway = @This();

pub const name = "Flyway";
pub const what = "Follows the chords";
pub const words = "chord track harmony follow scale voicing";
pub const Mode = enum(u3) { nearest, scale, bass, whole, along };
const Change = enum(u2) { hold, move, again };
pub const params = [_]flow.Param{
    flow.choice("PLAYS", &.{ "Chord note", "Scale note", "Bass", "Whole chord", "Moved along" }, 0),
    flow.choice("CHANGE", &.{ "Hold", "Move", "Again" }, 1),
    flow.choice("WAY", &.{ "Nearest", "Down", "Up" }, 0),
    flow.knob("VOICES", 1, 7, 4),
    flow.knob("DEEP BASS", 0, 1, 0),
    flow.choice("EARLY", &.{ "Off", "1/64", "1/32", "1/16", "1/8" }, 1),
    flow.knob("SHIFT", -36, 36, 0),
};
const earlies = [_]f64{ 0, 60, 120, 240, 480 };
/// Seven notes of a chord and its bass.
const most = 8;
const Set = struct { count: u8 = 0, down: bool = false, drum: bool = false, velocity: u7 = 0, pitch: [most]u7 = undefined };

sets: [flow.lanes][128]Set = @splat(@splat(.{})),
/// What the notes that sound were made from, and up to which place of the song that is
/// so.
chord: ?Chord = null,
serial: u32 = 0,
until: f64 = -std.math.inf(f64),
from: f64 = 0,

pub fn clear(d: *Flyway) void {
    d.* = .{};
}
fn here(f: *const Flow, clock: *const Clock) f64 {
    return clock.place + if (clock.playing) @as(f64, @floatFromInt(f.frame)) * clock.step else 0;
}
/// Which chord counts for a key that goes down now. Somebody who is a little early means
/// the one that comes.
fn chordFor(h: *const theory.Harmony, place: f64, early: f64) ?Chord {
    if (early > 0) if (h.after(place)) |next| if (next - place <= early) return h.chordAt(next);
    return h.chordAt(place);
}
pub fn note(d: *Flyway, f: *Flow, v: anytype, clock: *const Clock, key: Key, on: bool, velocity: u7) void {
    if (key.drum) return if (on) f.press(key, velocity) else f.lift(key);
    const s = &d.sets[key.lane][key.pitch];
    for (s.pitch[0..s.count]) |p| f.lift(.{ .lane = key.lane, .pitch = p });
    s.* = .{ .down = on, .velocity = velocity };
    if (!on) return;
    const h = clock.chords orelse &theory.Harmony{};
    const chord = chordFor(h, here(f, clock), if (clock.playing) earlies[@intCast(v.get("EARLY"))] else 0);
    fit(s, v, h, chord, key.pitch);
    for (s.pitch[0..s.count]) |p| f.press(.{ .lane = key.lane, .pitch = p }, velocity);
}
/// Once for every frame: what is held goes along where another chord begins.
pub fn tick(d: *Flyway, f: *Flow, v: anytype, clock: *const Clock) void {
    const h = clock.chords orelse return;
    const place = here(f, clock);
    if (h.serial == d.serial and place >= d.from and place + 0.000001 < d.until) return;
    d.serial = h.serial;
    d.from = place;
    d.until = h.after(place) orelse std.math.inf(f64);
    const chord = h.chordAt(place);
    if (std.meta.eql(chord, d.chord)) return;
    d.chord = chord;
    const change: Change = @fromBackingInt(@intCast(v.get("CHANGE")));
    if (change == .hold) return;
    for (&d.sets, 0..) |*lane, i| for (lane, 0..) |*s, pitch| {
        if (!s.down) continue;
        var new = s.*;
        fit(&new, v, h, chord, @intCast(pitch));
        const old = s.*;
        s.* = new;
        // The new notes belong to the key that is held, and with them its pressure.
        f.source = @intCast(pitch);
        for (old.pitch[0..old.count]) |p| if (change == .again or std.mem.findScalar(u7, new.pitch[0..new.count], p) == null) f.lift(.{ .lane = @intCast(i), .pitch = p });
        for (new.pitch[0..new.count]) |p| if (change == .again or std.mem.findScalar(u7, old.pitch[0..old.count], p) == null) f.press(.{ .lane = @intCast(i), .pitch = p }, s.velocity);
    };
}
/// The keys that one key plays with this chord.
fn fit(s: *Set, v: anytype, h: *const theory.Harmony, chord: ?Chord, pitch: u7) void {
    s.count = 0;
    const by = v.get("SHIFT");
    const c = chord orelse return add(s, pitch + by);
    const way = v.get("WAY");
    const mode: Mode = @fromBackingInt(@intCast(v.get("PLAYS")));
    switch (mode) {
        .nearest => add(s, nearest(pitch, c.mask(), way) + by),
        .scale => add(s, nearest(pitch, h.home.mask(), way) + by),
        .bass => add(s, nearest(pitch, bit(c.lowest()), way) + by),
        .along => {
            // As far as the root is from the tonic, and then onto a note that fits.
            const far: i32 = @mod(@as(i32, c.root) - h.home.tonic, 12);
            const step = switch (way) {
                1 => if (far == 0) 0 else far - 12,
                2 => far,
                else => if (far > 6) far - 12 else far,
            };
            add(s, nearest(pitch + step, h.home.mask() | c.mask(), 0) + by);
        },
        .whole => {
            // All voices in the octave around the key, so that each goes a short way to
            // the next chord.
            var left = v.get("VOICES");
            for (0..6) |rank| for (c.tones()) |t| {
                if (left == 0 or rankOf(t) != rank) continue;
                left -= 1;
                add(s, nearest(pitch, bit(Chord.up(c.root, t[0])), 0) + by);
            };
        },
    }
    if (v.get("DEEP BASS") == 1 and mode != .bass) add(s, nearest(pitch - 18, bit(c.lowest()), 0) + by);
}
/// What makes a chord what it is comes first, and a plain fifth last.
fn rankOf(t: Chord.Tone) usize {
    return switch (t[1]) {
        1, 2, 3 => 0,
        5, 6 => 1,
        0 => 2,
        4 => if (t[0] == 7) 5 else 1,
        else => 3,
    };
}
fn add(s: *Set, pitch: i32) void {
    if (pitch < 0 or pitch > 127 or s.count == most) return;
    const p: u7 = @intCast(pitch);
    if (std.mem.findScalar(u7, s.pitch[0..s.count], p) != null) return;
    s.pitch[s.count] = p;
    s.count += 1;
}
fn bit(class: u4) u12 {
    return @as(u12, 1) << class;
}
fn nearest(pitch: i32, mask: u12, way: i32) i32 {
    for (0..12) |i| {
        const by: i32 = @intCast(i);
        if (way != 2 and mask >> @intCast(@mod(pitch - by, 12)) & 1 != 0) return pitch - by;
        if (way != 1 and mask >> @intCast(@mod(pitch + by, 12)) & 1 != 0) return pitch + by;
    }
    return pitch;
}
