//! What a file with notes holds, whether it is a MIDI file or MusicXML: its parts with
//! their notes, the tempo, the meter, the key and the chords. All times are ticks of
//! 1/960 beat. Everything lives in the arena.
const std = @import("std");
const Key = @import("key.zig").Key;
const engraver = @import("write.zig");
const Song = @This();

pub const Part = struct {
    name: []const u8 = "",
    drums: bool = false,
    /// The lane of the track that it is from.
    lane: u8 = 0,
    notes: std.ArrayList(engraver.Note) = .empty,
    /// In the order of time.
    moves: std.ArrayList(Move) = .empty,
    pub fn end(p: *const Part) u32 {
        var x: u32 = 0;
        for (p.notes.items) |n| x = @max(x, n.start + n.length);
        return x;
    }
};
/// A wheel, a pedal or a key that is pressed further. Up to 127 the numbers are those of
/// MIDI's controllers.
pub const Move = struct {
    at: u32,
    number: u8,
    /// Only this key.
    key: ?u7 = null,
    /// From 0 to 1, and for the bend from -1 to 1.
    value: f32,
    pub const pressure = 128;
    pub const bend = 129;
};
pub const Signature = struct { at: u32, meter: u3 };
pub const Speed = struct {
    at: u32,
    bpm: f64,
    /// The notation for a gradual change belongs at its start. The steps
    /// between its endpoints are only there to drive playback.
    mark: enum { normal, faster, slower, hidden } = .normal,
};
/// Files come from anywhere, so all of this has a limit.
pub const most_parts = 256;
pub const most_notes = 200_000;
pub const most_moves = 1_000_000;
pub const latest = 1 << 26;
arena: std.heap.ArenaAllocator,
title: []const u8 = "",
parts: std.ArrayList(Part) = .empty,
signatures: std.ArrayList(Signature) = .empty,
speeds: std.ArrayList(Speed) = .empty,
chords: std.ArrayList(engraver.At) = .empty,
meter: ?engraver.Meter = null,
key: ?Key = null,

pub fn init(alloc: std.mem.Allocator) Song {
    return .{ .arena = .init(alloc) };
}
pub fn deinit(s: *Song) void {
    s.arena.deinit();
    s.* = undefined;
}
pub fn end(s: *const Song) u32 {
    var x: u32 = 0;
    for (s.parts.items) |*p| x = @max(x, p.end());
    return x;
}
/// The notes in the order of their start, and no part without any.
pub fn settle(s: *Song) void {
    var n: usize = 0;
    for (s.parts.items) |p| if (p.notes.items.len > 0) {
        std.mem.sort(engraver.Note, p.notes.items, {}, struct {
            fn before(_: void, a: engraver.Note, b: engraver.Note) bool {
                return if (a.start != b.start) a.start < b.start else a.pitch < b.pitch;
            }
        }.before);
        s.parts.items[n] = p;
        n += 1;
    };
    s.parts.items.len = n;
}
/// The key that has this signature.
pub fn keyOf(signature: i32, minor: bool) Key {
    return .{ .tonic = @intCast(@mod(signature * 7 + @as(i32, if (minor) 9 else 0), 12)), .scale = if (minor) Key.minor else Key.major };
}
