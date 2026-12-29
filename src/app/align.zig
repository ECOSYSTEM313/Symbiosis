//! Warps a sound to the song by itself: its drums tell where the beats are. A steady
//! sound gets its tempo and no more than two pins. One that drifts gets a pin for every
//! bar, and for the beats that a straight line would miss. All of them can be moved by
//! hand afterwards. How that is done is in `rack/beatmap.zig`. Main thread only.
const std = @import("std");
const Module = @import("../rack/module.zig");
pub const Map = @import("../rack/beatmap.zig");
const Session = @import("session.zig");
const Hand = @import("pins.zig");
const Tape = Module.Tape;
const Take = Tape.Comp.Take;
const List = Tape.Pins;
const Pin = List.Pin;

/// Shorter sounds are loops or hits, and their length says more than their drums.
pub const shortest = 8;
/// Seconds from which on a sound is a song. It is stretched as a whole mix.
const song = 30;
/// A clip that has just come from a file. False if it stays as it was.
pub fn greet(s: *Session, c: *Tape.Clip) !bool {
    const x = &c.comp.takes[0];
    const y = x.sound orelse return false;
    if (y.time() < shortest or c.warp == .off) return false;
    var m = try Map.find(s.engine.alloc, y, y.said()) orelse return false;
    defer m.deinit();
    try take(s, x, &m, m.from);
    if (y.time() >= song and c.warp == .beats) c.warp = .mix;
    const long = c.whole(x, s.engine.speed());
    // What goes round does so after whole bars.
    const steps = if (c.loop) @max(16, @floor(long / 16 + 0.02) * 16) else @ceil(long);
    c.steps = @intFromFloat(std.math.clamp(steps, 1, Tape.Clip.max_steps));
    return true;
}
fn take(s: *Session, x: *Take, m: *const Map, from: u32) !void {
    const new = try List.create(s.engine.alloc, m.pins);
    if (x.pins) |old| old.release();
    x.pins = new;
    x.tempo = m.tempo;
    x.from = from;
}
/// Finds the beats of a take anew. A clip that begins somewhere within its sound still
/// does, at the beat next to there. Otherwise it begins with the first bar.
pub fn again(s: *Session, c: *Tape.Clip, n: u8) !Map {
    const x = &c.comp.takes[n];
    if (!x.here()) return error.NothingToPin;
    const y = x.sound.?;
    var m = try Map.find(s.engine.alloc, y, y.said()) orelse return error.NoBeat;
    errdefer m.deinit();
    const was = List.frameOf(x.list(), fl(x.from));
    const each = m.each(y.rate);
    const far = @round((List.placeOf(m.pins, was) - fl(m.from)) / each);
    const from = if (was < 1 or far <= 1) fl(m.from) else fl(m.from) + far * each;
    try take(s, x, &m, @intFromFloat(@round(from)));
    done(s, c);
    return m;
}
fn done(s: *Session, c: *Tape.Clip) void {
    if (c.warp == .off) c.warp = if (c.comp.open().sound.?.time() >= song) .mix else .beats;
    c.version +%= 1;
    s.commit();
}
/// Finds only the beats behind a pin anew. This one is a beat, whatever is before it.
pub fn onward(s: *Session, c: *Tape.Clip, n: u8, pin: usize) !usize {
    const x = &c.comp.takes[n];
    const old = x.list();
    if (!x.here() or pin >= old.len) return error.NothingToPin;
    const alloc = s.engine.alloc;
    const more = try Map.onward(alloc, x.sound.?, old[pin], Hand.pace(x) * 960);
    defer alloc.free(more);
    var all: std.ArrayList(Pin) = .empty;
    defer all.deinit(alloc);
    try all.appendSlice(alloc, old[0..pin]);
    try all.appendSlice(alloc, more);
    if (all.items.len > List.most) return error.TooManyPins;
    if (!List.fits(all.items)) return error.PinTooNear;
    try Hand.give(s, c, x, all.items, true);
    return all.items.len - pin - 1;
}
/// From a pin to the last one the sound goes evenly.
pub fn straight(s: *Session, c: *Tape.Clip, n: u8, pin: usize) !void {
    const x = &c.comp.takes[n];
    const old = x.list();
    if (pin + 1 >= old.len) return error.LastPin;
    if (pin + 2 == old.len) return;
    const all = try s.engine.alloc.alloc(Pin, pin + 2);
    defer s.engine.alloc.free(all);
    @memcpy(all[0 .. pin + 1], old[0 .. pin + 1]);
    all[pin + 1] = old[old.len - 1];
    try Hand.give(s, c, x, all, false);
}
/// The clip begins with this pin.
pub fn first(s: *Session, c: *Tape.Clip, n: u8, pin: usize) void {
    const x = &c.comp.takes[n];
    const old = x.list();
    if (pin >= old.len) return;
    x.from = @intFromFloat(@round(std.math.clamp(old[pin].at, 0, fl(std.math.maxInt(u32)))));
    c.version +%= 1;
    s.commit();
}
fn fl(v: anytype) f64 {
    return @floatFromInt(v);
}
test {
    _ = @import("align_tests.zig");
    _ = @import("../rack/pulse.zig");
}
