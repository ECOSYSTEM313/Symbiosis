//! A deterministic Standard MIDI File writer: format 0, one channel, one
//! voice. At coincident ticks the old note ends first, then the bend is set,
//! then the new note starts.
const std = @import("std");
const clock = @import("clock.zig");
const A = std.mem.Allocator;

pub const centre = 8192;

/// `start` inclusive and `end` exclusive, in source samples.
pub const Note = struct { start: u64, end: u64, pitch: u7, velocity: u7 };
pub const Bend = struct { sample: u64, value: u14 };

/// The 14-bit bend for an offset from the note, and whether it was clipped.
/// `range` is the receiving instrument's bend range in semitones.
pub fn bend(offset: f32, range: u7) struct { value: u14, clipped: bool } {
    const raw = @round(@as(f32, centre) + centre * offset / @as(f32, @floatFromInt(range)));
    const held = std.math.clamp(raw, 0, 16383);
    return .{ .value = @intFromFloat(held), .clipped = held != raw };
}

const Event = struct {
    tick: u64,
    /// Order within a tick.
    rank: u8,
    seq: u32,
    len: u8,
    bytes: [6]u8,

    fn before(_: void, a: Event, b: Event) bool {
        if (a.tick != b.tick) return a.tick < b.tick;
        if (a.rank != b.rank) return a.rank < b.rank;
        return a.seq < b.seq;
    }
};

fn variable(out: *std.ArrayList(u8), gpa: A, value: u64) !void {
    if (value > 0x0fffffff) return error.TooLong;
    var shift: u6 = 21;
    while (shift > 0) : (shift -= 7) if (value >> shift != 0) try out.append(gpa, @intCast(0x80 | ((value >> shift) & 0x7f)));
    try out.append(gpa, @intCast(value & 0x7f));
}

pub const Song = struct {
    rate: u32,
    tempo: []const clock.Tempo,
    notes: []const Note,
    /// Ascending by sample. Empty leaves bend messages out altogether.
    bends: []const Bend = &.{},
    range: u7 = 2,
};

/// The file's bytes; the caller frees them.
pub fn write(gpa: A, song: Song) ![]u8 {
    try clock.check(song.tempo);
    if (song.rate == 0 or song.range == 0) return error.Song;
    var events: std.ArrayList(Event) = .empty;
    defer events.deinit(gpa);
    const add = struct {
        fn f(list: *std.ArrayList(Event), a: A, tick: u64, rank: u8, bytes: []const u8) !void {
            var e = Event{ .tick = tick, .rank = rank, .seq = @intCast(list.items.len), .len = @intCast(bytes.len), .bytes = undefined };
            @memcpy(e.bytes[0..bytes.len], bytes);
            try list.append(a, e);
        }
    }.f;
    for (song.tempo) |t| {
        try add(&events, gpa, clock.tick(song.tempo, song.rate, t.sample), 0, &.{ 0xff, 0x51, 3, @truncate(t.beat >> 16), @truncate(t.beat >> 8), @truncate(t.beat) });
    }
    // The bend range, so the receiver need not be set by hand.
    if (song.bends.len > 0) for ([_][2]u8{ .{ 101, 0 }, .{ 100, 0 }, .{ 6, song.range }, .{ 38, 0 } }) |cc| {
        try add(&events, gpa, 0, 1, &.{ 0xb0, cc[0], cc[1] });
    };
    var last_end: u64 = 0;
    for (song.notes) |n| {
        if (n.end <= n.start or n.start < last_end or n.velocity == 0) return error.Song;
        last_end = n.end;
        const on = clock.tick(song.tempo, song.rate, n.start);
        // A note shorter than a tick still sounds for one.
        const off = @max(on + 1, clock.tick(song.tempo, song.rate, n.end));
        try add(&events, gpa, on, 4, &.{ 0x90, n.pitch, n.velocity });
        try add(&events, gpa, off, 2, &.{ 0x80, n.pitch, 0 });
    }
    var last_bend: u64 = 0;
    for (song.bends) |b| {
        if (b.sample < last_bend) return error.Song;
        last_bend = b.sample;
        try add(&events, gpa, clock.tick(song.tempo, song.rate, b.sample), 3, &.{ 0xe0, @intCast(b.value & 0x7f), @intCast(b.value >> 7) });
    }
    std.mem.sort(Event, events.items, {}, Event.before);

    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    try out.appendSlice(gpa, &.{ 'M', 'T', 'h', 'd', 0, 0, 0, 6, 0, 0, 0, 1, clock.ticks_per_beat >> 8, clock.ticks_per_beat & 0xff, 'M', 'T', 'r', 'k', 0, 0, 0, 0 });
    const start = out.items.len;
    var at: u64 = 0;
    for (events.items) |e| {
        try variable(&out, gpa, e.tick - at);
        at = e.tick;
        try out.appendSlice(gpa, e.bytes[0..e.len]);
    }
    try out.appendSlice(gpa, &.{ 0, 0xff, 0x2f, 0 });
    std.mem.writeInt(u32, out.items[start - 4 ..][0..4], @intCast(out.items.len - start), .big);
    return out.toOwnedSlice(gpa);
}

const T = std.testing;

test "one note, byte for byte" {
    const bytes = try write(T.allocator, .{
        .rate = 48000,
        .tempo = &.{try .bpm(0, 120)},
        .notes = &.{.{ .start = 0, .end = 24000, .pitch = 60, .velocity = 100 }},
    });
    defer T.allocator.free(bytes);
    try T.expectEqualSlices(u8, &.{
        'M',  'T', 'h',  'd', 0,   0,    0,    6,    0,  0,    0,    1,    0x03, 0xc0,
        'M',  'T', 'r',  'k', 0,   0,    0,    20,   0,  0xff, 0x51, 3,    0x07, 0xa1,
        0x20, 0,   0x90, 60,  100, 0x87, 0x40, 0x80, 60, 0,    0,    0xff, 0x2f, 0,
    }, bytes);
}

test "coincident events end the old note, set the bend, then start" {
    const bytes = try write(T.allocator, .{
        .rate = 48000,
        .tempo = &.{try .bpm(0, 120)},
        .notes = &.{ .{ .start = 0, .end = 24000, .pitch = 60, .velocity = 90 }, .{ .start = 24000, .end = 48000, .pitch = 62, .velocity = 90 } },
        .bends = &.{ .{ .sample = 0, .value = centre }, .{ .sample = 24000, .value = 9000 } },
    });
    defer T.allocator.free(bytes);
    const change = [_]u8{ 0x80, 60, 0, 0, 0xe0, 9000 & 0x7f, 9000 >> 7, 0, 0x90, 62, 90 };
    try T.expect(std.mem.indexOf(u8, bytes, &change) != null);
    try T.expectError(error.Song, write(T.allocator, .{
        .rate = 48000,
        .tempo = &.{try .bpm(0, 120)},
        .notes = &.{ .{ .start = 0, .end = 10, .pitch = 1, .velocity = 1 }, .{ .start = 9, .end = 20, .pitch = 1, .velocity = 1 } },
    }));
}

test "bend values and clipping" {
    try T.expectEqual(@as(u14, centre), bend(0, 2).value);
    try T.expectEqual(@as(u14, 12288), bend(1, 2).value);
    try T.expect(!bend(-2, 2).clipped and bend(-2, 2).value == 0);
    try T.expect(bend(2, 2).clipped and bend(2, 2).value == 16383);
}
