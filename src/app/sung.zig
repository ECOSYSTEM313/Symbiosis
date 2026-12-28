//! The words that are sung in a clip or on the timeline, one after the other with the
//! times when they come: for files that players and stages read, for the stage in the
//! window, and as a text again.
const std = @import("std");
const theory = @import("theory");
const words = @import("words");
const Session = @import("session.zig");
const Track = @import("../rack/track.zig");
const papers = @import("papers.zig");
const Song = theory.Song;
const Item = words.timed.Item;
const Sung = @This();

/// Notes that are nearer than this belong together, if the second one has no word.
const near = 240;

arena: std.heap.ArenaAllocator,
items: []Item = &.{},
/// From tick to tick, for each of them.
ticks: [][2]u32 = &.{},
/// The track that sings.
name: []const u8 = "",

pub fn deinit(s: *Sung) void {
    s.arena.deinit();
    s.* = undefined;
}
/// Of the open clip as it is played the first time, or of the whole timeline. Of several
/// tracks that sing, the one with the most words is taken. Without any words it is empty.
pub fn gather(alloc: std.mem.Allocator, s: *const Session, lister: *Track.Lister, whole: bool) !Sung {
    return gatherFrom(alloc, s, lister, if (whole) .timeline else .opened);
}
pub fn gatherFrom(alloc: std.mem.Allocator, s: *const Session, lister: *Track.Lister, source: papers.Source) !Sung {
    const whole = source == .timeline;
    var all = Sung{ .arena = .init(alloc) };
    errdefer all.arena.deinit();
    var song = papers.collectFrom(alloc, s, lister, source, .midi) catch |e| return if (e == error.NothingToWrite) all else e;
    defer song.deinit();
    const a = all.arena.allocator();
    const part = singer(&song) orelse return all;
    all.name = try a.dupe(u8, part.name);
    var items: std.ArrayList(Item) = .empty;
    var ticks: std.ArrayList([2]u32) = .empty;
    for (part.notes.items) |*n| {
        const end = n.start + n.length;
        if (!n.sung.on()) {
            // One syllable can go on over several notes.
            if (ticks.items.len > 0) {
                const last = &ticks.items[ticks.items.len - 1];
                if (n.start <= last[1] + near) last[1] = @max(last[1], end);
            }
            continue;
        }
        if (ticks.items.len > 0) {
            const last = &ticks.items[ticks.items.len - 1];
            // Two voices sing the same words at the same time.
            if (last[0] == n.start) continue;
            last[1] = @min(last[1], n.start);
        }
        try ticks.append(a, .{ n.start, end });
        try items.append(a, .{ .from = 0, .to = 0, .text = try a.dupe(u8, n.sung.text()), .more = n.sung.after == .more, .last = n.sung.after == .line });
    }
    // The stage and lyric files can use exact timeline times, even if the
    // exported MIDI file has to approximate the same ramp with tempo events.
    const course = s.engine.course();
    for (items.items, ticks.items) |*x, t| {
        x.from = if (whole) course.seconds(0, @floatFromInt(t[0])) else seconds(&song, t[0]);
        x.to = if (whole) course.seconds(0, @floatFromInt(t[1])) else seconds(&song, t[1]);
    }
    all.items = items.items;
    all.ticks = ticks.items;
    return all;
}
/// The part with the most words.
fn singer(song: *const Song) ?*const Song.Part {
    var best: ?*const Song.Part = null;
    var most: usize = 0;
    for (song.parts.items) |*p| {
        var n: usize = 0;
        for (p.notes.items) |*x| n += @intFromBool(x.sung.on());
        if (n > most) {
            most = n;
            best = p;
        }
    }
    return best;
}
fn seconds(song: *const Song, tick: u32) f64 {
    var at: u32 = 0;
    var bpm: f64 = 120;
    var sum: f64 = 0;
    for (song.speeds.items) |x| {
        if (x.at >= tick) break;
        sum += lasts(x.at - at, bpm);
        at = x.at;
        bpm = x.bpm;
    }
    return sum + lasts(tick - at, bpm);
}
fn lasts(ticks: u32, bpm: f64) f64 {
    return @as(f64, @floatFromInt(ticks)) / theory.write.beat * 60 / bpm;
}

/// The words of a melody as lines of text.
pub fn text(alloc: std.mem.Allocator, items: []const Item) ![]u8 {
    return words.timed.write(alloc, items, "", .txt);
}
/// The words that came with the notes of a file.
pub fn textOf(alloc: std.mem.Allocator, song: *const Song) !?[]u8 {
    const part = singer(song) orelse return null;
    var items: std.ArrayList(Item) = .empty;
    defer items.deinit(alloc);
    for (part.notes.items) |*n| if (n.sung.on()) try items.append(alloc, .{ .from = seconds(song, n.start), .to = seconds(song, n.start + n.length), .text = n.sung.text(), .more = n.sung.after == .more, .last = n.sung.after == .line });
    return try text(alloc, items.items);
}

test "seconds follow the tempo" {
    var song = Song.init(std.testing.allocator);
    defer song.deinit();
    const a = song.arena.allocator();
    try std.testing.expectApproxEqAbs(0.5, seconds(&song, 960), 1e-9);
    try song.speeds.append(a, .{ .at = 0, .bpm = 60 });
    try song.speeds.append(a, .{ .at = 1920, .bpm = 120 });
    for ([_]u32{ 0, 960, 1920, 2880 }, [_]f64{ 0, 1, 2, 2.5 }) |tick, s| try std.testing.expectApproxEqAbs(s, seconds(&song, tick), 1e-9);
}
