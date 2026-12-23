//! What travels through a cable.
const std = @import("std");
/// The rack works in blocks of at most this many frames.
pub const block = 64;
/// Audio and CV cables carry up to this many voices side by side.
pub const voices = 8;
pub const Pair = @Vector(2, f32);
pub fn both(v: f32) Pair {
    return @splat(v);
}
pub const Type = enum {
    /// Stereo, around -1 to 1.
    audio,
    /// Pitch is one unit per octave, with 0 at middle C. Gates and envelopes
    /// run from 0 to 1.
    cv,
    notes,
    /// Audio and CV convert to each other. Notes only go to notes.
    pub fn feeds(from: Type, to: Type) bool {
        return (from == .notes) == (to == .notes);
    }
};
pub const Note = struct {
    frame: u16,
    on: bool,
    lane: u4,
    pitch: u7,
    velocity: u7,
    drum: bool,
};
/// One block of notes in the order they happen.
pub const Notes = struct {
    items: [256]Note = undefined,
    count: usize = 0,
    pub fn push(n: *Notes, note: Note) bool {
        if (n.count == n.items.len) return false;
        n.items[n.count] = note;
        n.count += 1;
        return true;
    }
    pub fn slice(n: *const Notes) []const Note {
        return n.items[0..n.count];
    }
};
pub fn Poly(comptime T: type) type {
    return struct { voices: usize = 1, data: [voices][block]T };
}
pub const Signal = union(Type) {
    audio: Poly(Pair),
    cv: Poly(f32),
    notes: Notes,
    pub fn silent(t: Type) Signal {
        return switch (t) {
            .audio => .{ .audio = .{ .data = @splat(@splat(both(0))) } },
            .cv => .{ .cv = .{ .data = @splat(@splat(0)) } },
            .notes => .{ .notes = .{} },
        };
    }
    pub fn count(s: *const Signal) usize {
        return switch (s.*) {
            .audio => |*a| a.voices,
            .cv => |*c| c.voices,
            .notes => 0,
        };
    }
    /// One frame as audio, which is also how CV is carried between modules.
    pub fn at(s: *const Signal, voice: usize, i: usize) Pair {
        return switch (s.*) {
            .audio => |*a| a.data[voice][i],
            .cv => |*v| both(v.data[voice][i]),
            .notes => both(0),
        };
    }
};
/// A key played on a MIDI device.
pub const Live = struct {
    frame: u32,
    on: bool,
    pitch: u7,
    velocity: u7,
    /// Frames from the moment it was played to the moment it is heard.
    late: f32 = 0,
};
/// Where the song is during one block.
pub const Context = struct {
    rate: f64,
    tempo: f64,
    playing: bool,
    /// The song started or moved, so nothing carries over from the last block.
    jump: bool,
    /// Song position of the first frame, in ticks of 1/960 beat.
    position: f64,
    /// Ticks per frame.
    increment: f64,
    frames: usize,
    live: []const Live = &.{},
};
