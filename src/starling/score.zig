//! How well notes were heard, where it is known what was played. A note is right if it
//! has the key and begins within 50 milliseconds, which is how others count as well
//! (Bay, Ehmann and Downie 2009). Each note that was played counts once at most.
const std = @import("std");
const root = @import("root.zig");
const Score = @This();

/// Seconds that a beginning may be off, and an end at least. An end may also be off by a
/// fifth of the note.
pub const near = 0.05;
pub const Want = struct { start: f64, end: f64, pitch: u7 };

played: usize = 0,
heard: usize = 0,
/// Beginnings alone, whatever the key.
begins: usize = 0,
notes: usize = 0,
/// Of these the ones that also end where they should.
whole: usize = 0,
/// Beginnings that were heard one or more octaves away.
octaves: usize = 0,
/// How many seconds they come late, all added up, and the squares of that.
late: f64 = 0,
square: f64 = 0,

/// Both in the order of time. Of what was heard only counts what `sense` lets through.
pub fn of(alloc: std.mem.Allocator, want: []const Want, got: []const root.Note, sense: f32) !Score {
    const taken = try alloc.alloc(bool, got.len);
    defer alloc.free(taken);
    var s = Score{ .played = want.len };
    for (got) |*n| s.heard += @intFromBool(root.counts(n, sense));
    // The earliest one that still fits. In the order of time nothing gets more of them.
    for ([_]enum { any, same, octave }{ .any, .same, .octave }) |rule| {
        // What has its own key is no octave of another one.
        if (rule != .octave) for (taken, got) |*t, *n| {
            t.* = !root.counts(n, sense);
        };
        for (want) |w| for (got, taken) |n, *t| {
            if (n.start > w.start + near) break;
            if (t.* or n.start < w.start - near) continue;
            const off = @as(i32, n.pitch) - w.pitch;
            switch (rule) {
                .any => s.begins += 1,
                .same => {
                    if (off != 0) continue;
                    s.notes += 1;
                    s.whole += @intFromBool(@abs(n.end - w.end) <= @max(near, (w.end - w.start) * 0.2));
                    s.late += n.start - w.start;
                    s.square += (n.start - w.start) * (n.start - w.start);
                },
                .octave => {
                    if (off == 0 or @rem(off, 12) != 0) continue;
                    s.octaves += 1;
                },
            }
            t.* = true;
            break;
        };
    }
    return s;
}
pub fn add(s: *Score, more: Score) void {
    inline for (@typeInfo(Score).@"struct".field_names) |name| @field(s, name) += @field(more, name);
}
/// Of what was heard, how much is right, and of what was played, how much was heard.
pub fn precision(s: *const Score, right: usize) f64 {
    return if (s.heard == 0) 0 else share(right, s.heard);
}
pub fn recall(s: *const Score, right: usize) f64 {
    return if (s.played == 0) 0 else share(right, s.played);
}
/// Both in one number.
pub fn both(s: *const Score, right: usize) f64 {
    return if (s.heard + s.played == 0) 1 else 2 * share(right, s.heard + s.played);
}
fn share(a: usize, b: usize) f64 {
    return @as(f64, @floatFromInt(a)) / @as(f64, @floatFromInt(b));
}
/// In seconds, on the whole, and how far they lie around that.
pub fn delay(s: *const Score) struct { f64, f64 } {
    if (s.notes == 0) return .{ 0, 0 };
    const n: f64 = @floatFromInt(s.notes);
    const mean = s.late / n;
    return .{ mean, @sqrt(@max(0, s.square / n - mean * mean)) };
}

test "right, wrong, twice, an octave off and too late are told from each other" {
    const alloc = std.testing.allocator;
    const equal = std.testing.expectEqual;
    const want = [_]Want{
        .{ .start = 1, .end = 2, .pitch = 60 },
        .{ .start = 1, .end = 2, .pitch = 64 },
        .{ .start = 2, .end = 2.1, .pitch = 60 },
        .{ .start = 3, .end = 4, .pitch = 48 },
        .{ .start = 5, .end = 6, .pitch = 50 },
    };
    const note = struct {
        fn f(start: f64, end: f64, pitch: u7) root.Note {
            return .{ .start = start, .end = end, .pitch = pitch, .velocity = 90, .sure = 0.8 };
        }
    }.f;
    var got = [_]root.Note{
        note(0.98, 1.85, 60), // right
        note(1.02, 1.5, 64), // ends too early
        note(1.03, 2, 60), // the same one twice
        note(2.04, 2.14, 60), // right
        note(3.01, 4, 60), // an octave too high
        note(5.06, 6, 50), // too late
        note(7, 8, 70), // nothing was there
    };
    got[6].sure = 0.1;
    var s = try of(alloc, &want, &got, 0.5);
    try equal(5, s.played);
    try equal(6, s.heard);
    try equal(4, s.begins);
    try equal(3, s.notes);
    try equal(2, s.whole);
    try equal(1, s.octaves);
    try std.testing.expectApproxEqAbs(0.5, s.precision(s.notes), 1e-9);
    try std.testing.expectApproxEqAbs(0.6, s.recall(s.notes), 1e-9);
    try std.testing.expectApproxEqAbs(6.0 / 11.0, s.both(s.notes), 1e-9);
    try std.testing.expectApproxEqAbs(0.04 / 3.0, s.delay()[0], 1e-9);
    s.add(s);
    try equal(6, s.notes);
    // Who wants more also gets what is not there.
    try equal(7, (try of(alloc, &want, &got, 1)).heard);
    const none = try of(alloc, &.{}, &.{}, 1);
    try equal(1, none.both(none.notes));
}
