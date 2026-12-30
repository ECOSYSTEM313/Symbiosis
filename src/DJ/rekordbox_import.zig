//! Takes over a Rekordbox stick on a thread of its own: the tracks with their names,
//! beats and cues, and the playlists. Nothing on the stick is written.
const std = @import("std");
const Allocator = std.mem.Allocator;
const Dir = std.Io.Dir;
const rekordbox = @import("rekordbox.zig");
const Pins = @import("../rack/pins.zig");
const Sound = @import("../rack/recording.zig");
const Key = @import("key.zig");
const Lead = @import("lead.zig");
const Import = @This();

/// A track as the library takes it.
pub const Track = struct {
    number: u32,
    path: []const u8,
    name: []const u8,
    artist: []const u8,
    key: []const u8,
    seconds: f64 = 0,
    bpm: f64 = 0,
    anchor: f64 = 0,
    pins: []const Pins.Pin = &.{},
    cues: [8]?f64 = @splat(null),
    rating: u8 = 0,
};
/// How far a pin may be left out: a beat that lies this close to the line between its
/// neighbours needs none.
const close = 0.006;

arena: std.heap.ArenaAllocator,
io: std.Io,
/// The top of the stick.
root: []const u8,
/// Its name, which its playlists begin with.
name: []const u8,
thread: ?std.Thread = null,
tracks: []const Track = &.{},
lists: []const rekordbox.List = &.{},
read: std.atomic.Value(u32) = .init(0),
all: std.atomic.Value(u32) = .init(0),
stop: std.atomic.Value(bool) = .init(false),
done: std.atomic.Value(bool) = .init(false),
trouble: ?anyerror = null,

/// The top of the stick that a dropped folder or file belongs to, if it is one.
pub fn rootOf(io: std.Io, path: []const u8) ?[]const u8 {
    var at = path;
    for (0..4) |_| {
        var buf: [std.fs.max_path_bytes]u8 = undefined;
        const full = std.fmt.bufPrint(&buf, "{s}/PIONEER/rekordbox/export.pdb", .{std.mem.trimEnd(u8, at, "/")}) catch return null;
        if (Dir.cwd().access(io, full, .{})) |_| return at else |_| {}
        at = std.fs.path.dirname(at) orelse return null;
    }
    return null;
}

pub fn start(alloc: Allocator, io: std.Io, root: []const u8) !*Import {
    const x = try alloc.create(Import);
    errdefer alloc.destroy(x);
    x.* = .{ .arena = .init(alloc), .io = io, .root = "", .name = "" };
    errdefer x.arena.deinit();
    x.root = try x.arena.allocator().dupe(u8, std.mem.trimEnd(u8, root, "/"));
    x.name = std.fs.path.basename(x.root);
    if (x.name.len == 0) x.name = "Stick";
    x.thread = try std.Thread.spawn(.{}, work, .{x});
    return x;
}
pub fn destroy(x: *Import) void {
    x.stop.store(true, .release);
    if (x.thread) |t| t.join();
    const alloc = x.arena.child_allocator;
    x.arena.deinit();
    alloc.destroy(x);
}
fn work(x: *Import) void {
    defer x.done.store(true, .release);
    x.run() catch |e| {
        x.trouble = e;
    };
}
fn run(x: *Import) !void {
    const a = x.arena.allocator();
    const top = try std.fmt.allocPrint(a, "{s}/PIONEER/rekordbox/export.pdb", .{x.root});
    const found = try rekordbox.read(a, try Dir.cwd().readFileAlloc(x.io, top, a, .limited(512 << 20)));
    x.all.store(@intCast(found.tracks.len), .release);
    var out: std.ArrayList(Track) = .empty;
    var scratch = std.heap.ArenaAllocator.init(x.arena.child_allocator);
    defer scratch.deinit();
    for (found.tracks) |t| {
        if (x.stop.load(.acquire)) return error.Canceled;
        defer _ = x.read.fetchAdd(1, .release);
        defer _ = scratch.reset(.retain_capacity);
        if (t.path.len == 0 or !plain(t.path)) continue;
        const s = scratch.allocator();
        var known: rekordbox.Analysis = .{};
        if (t.analysis.len > 4 and plain(t.analysis)) for ([_][]const u8{ "DAT", "EXT" }) |end| {
            const path = try std.fmt.allocPrint(s, "{s}{s}{s}", .{ x.root, t.analysis[0 .. t.analysis.len - 3], end });
            const data = Dir.cwd().readFileAlloc(x.io, path, s, .limited(64 << 20)) catch continue;
            // What is damaged is left out. The track still comes.
            rekordbox.analysis(s, &known, data) catch {};
        };
        const path = try std.fmt.allocPrint(a, "{s}{s}", .{ x.root, t.path });
        var new = try prepare(a, s, t, known, late(x.io, s, path, @floatFromInt(t.rate)));
        new.path = path;
        try out.append(a, new);
    }
    x.tracks = out.items;
    x.lists = found.lists;
}
/// How much later Rekordbox counts this file than we hear it. Nothing for a file
/// that cannot be read, which will not play either.
fn late(io: std.Io, scratch: Allocator, path: []const u8, rate: f64) f64 {
    const end = std.fs.path.extension(path);
    for ([_][]const u8{ ".m4a", ".mp4", ".aac" }) |name| if (std.ascii.eqlIgnoreCase(end, name)) return Lead.mp4(rate);
    if (!std.ascii.eqlIgnoreCase(end, ".mp3")) return 0;
    const file = Dir.cwd().openFile(io, path, .{}) catch return 0;
    defer file.close(io);
    var head: [10]u8 = undefined;
    const got = file.readPositionalAll(io, &head, 0) catch return 0;
    const skip = Lead.id3(head[0..got]);
    // Pictures come in the tag too. The note of iTunes is well before four million.
    const tag = scratch.alloc(u8, @min(skip, 4 << 20)) catch return 0;
    const tagged = file.readPositionalAll(io, tag, 0) catch return 0;
    var sound: [8192]u8 = undefined;
    const heard = file.readPositionalAll(io, &sound, skip) catch return 0;
    return Lead.mp3(tag[0..tagged], sound[0..heard]);
}
/// A path of the database stays on the stick.
fn plain(path: []const u8) bool {
    if (path.len == 0 or path[0] != '/') return false;
    var parts = std.mem.splitScalar(u8, path, '/');
    while (parts.next()) |p| if (std.mem.eql(u8, p, "..")) return false;
    return true;
}
/// Rekordbox writes some keys with a flat where the library has a sharp, and the
/// other way around.
fn keyName(name: []const u8) []const u8 {
    for ([_][2][]const u8{ .{ "Db", "C#" }, .{ "D#", "Eb" }, .{ "Gb", "F#" }, .{ "G#", "Ab" }, .{ "A#", "Bb" } }) |pair| {
        inline for (.{ "", "m" }) |minor| {
            if (name.len == 2 + minor.len and std.mem.startsWith(u8, name, pair[0]) and std.mem.endsWith(u8, name, minor)) {
                for (Key.all()) |label| if (label.name.len == 2 + minor.len and std.mem.startsWith(u8, label.name, pair[1]) and std.mem.endsWith(u8, label.name, minor)) return label.name;
            }
        }
    }
    if (Key.lookup(name)) |label| return label.name;
    for (Key.all()) |label| if (std.ascii.eqlIgnoreCase(label.code, name)) return label.name;
    return "";
}

/// `shift` is how much later the database counts than the sound.
fn prepare(a: Allocator, scratch: Allocator, t: rekordbox.Track, known: rekordbox.Analysis, shift: f64) !Track {
    var out = Track{ .number = t.id, .path = "", .name = t.title, .artist = t.artist, .key = keyName(t.key), .rating = t.rating };
    // The database counts whole seconds.
    const long: f64 = @floatFromInt(t.seconds);
    if (long > Sound.seconds) return out;
    out.seconds = @min(Sound.seconds + 1, long + 1);

    var hot: [8]?f64 = @splat(null);
    var memory: std.ArrayList(f64) = .empty;
    for (known.cues) |c| {
        if (!(c.seconds >= 0 and c.seconds <= out.seconds)) continue;
        // One inside what was taken away is at the start.
        const at = @max(0, c.seconds - shift);
        if (c.hot == 0) try memory.append(scratch, at) else if (c.hot <= hot.len) {
            hot[c.hot - 1] = at;
        }
    }
    // Hot cues keep their letters. Memory cues take the pads that are free, in time.
    std.mem.sort(f64, memory.items, {}, std.sort.asc(f64));
    var next: usize = 0;
    for (&hot) |*pad| {
        if (pad.* != null) continue;
        while (next < memory.items.len) {
            const at = memory.items[next];
            next += 1;
            for (hot) |other| {
                if (other != null and @abs(other.? - at) < 0.05) break;
            } else {
                pad.* = at;
                break;
            }
        }
    }
    out.cues = hot;

    const moved = try scratch.dupe(rekordbox.Beat, known.beats);
    for (moved) |*b| b.seconds -= shift;
    var beats: []const rekordbox.Beat = moved;
    while (beats.len > 0 and beats[0].seconds < 0) beats = beats[1..];
    // Beats beyond the end, or ones that do not go forward, say nothing.
    for (beats, 0..) |b, i| if (b.seconds > out.seconds or (i > 0 and b.seconds <= beats[i - 1].seconds)) {
        beats = beats[0..i];
        break;
    };
    if (beats.len < 2) {
        if (t.bpm >= 20 and t.bpm <= 400) out.bpm = t.bpm;
        return out;
    }
    const first = for (beats, 0..) |b, i| {
        if (b.number == 1) break i;
    } else 0;
    // The straight line through all of them.
    var sum = [_]f64{ 0, 0, 0, 0 };
    for (beats, 0..) |b, i| {
        const n: f64 = @floatFromInt(i);
        sum = .{ sum[0] + n, sum[1] + b.seconds, sum[2] + n * b.seconds, sum[3] + n * n };
    }
    const n: f64 = @floatFromInt(beats.len);
    const each = (n * sum[2] - sum[0] * sum[1]) / (n * sum[3] - sum[0] * sum[0]);
    const base = (sum[1] - each * sum[0]) / n;
    var worst: f64 = 0;
    for (beats, 0..) |b, i| worst = @max(worst, @abs(b.seconds - base - each * @as(f64, @floatFromInt(i))));
    if (worst <= close) {
        out.bpm = 60 / each;
        out.anchor = std.math.clamp(base + each * @as(f64, @floatFromInt(first)), 0, out.seconds);
    } else {
        const even = (beats[beats.len - 1].seconds - beats[0].seconds) / (n - 1);
        out.bpm = 60 / even;
        out.anchor = beats[first].seconds;
        out.pins = try pinsOf(a, scratch, beats, @floatFromInt(t.rate), even);
    }
    if (!(out.bpm >= 20 and out.bpm <= 400)) {
        out.bpm = 0;
        out.anchor = 0;
        out.pins = &.{};
    }
    return out;
}
/// Pins where the beats bend, and no more than it takes to stay close to all of them.
fn pinsOf(a: Allocator, scratch: Allocator, beats: []const rekordbox.Beat, rate: f64, even: f64) ![]const Pins.Pin {
    const keep = try scratch.alloc(bool, beats.len);
    @memset(keep, false);
    keep[0] = true;
    keep[beats.len - 1] = true;
    var spans: std.ArrayList([2]usize) = .empty;
    try spans.append(scratch, .{ 0, beats.len - 1 });
    while (spans.pop()) |span| {
        const from = span[0];
        const to = span[1];
        var far: f64 = close;
        var at: ?usize = null;
        const slope = (beats[to].seconds - beats[from].seconds) / @as(f64, @floatFromInt(to - from));
        for (from + 1..to) |i| {
            const off = @abs(beats[i].seconds - beats[from].seconds - slope * @as(f64, @floatFromInt(i - from)));
            if (off > far) {
                far = off;
                at = i;
            }
        }
        const i = at orelse continue;
        keep[i] = true;
        try spans.append(scratch, .{ from, i });
        try spans.append(scratch, .{ i, to });
    }
    var out: std.ArrayList(Pins.Pin) = .empty;
    const start_at = beats[0].seconds * rate;
    for (beats, keep, 0..) |b, used, i| {
        if (!used or out.items.len == Pins.most) continue;
        const pin = Pins.Pin{ .frame = @intFromFloat(@round(b.seconds * rate)), .at = Pins.clean(start_at + @as(f64, @floatFromInt(i)) * even * rate) };
        if (out.items.len > 0 and !Pins.near(out.items[out.items.len - 1], pin)) continue;
        try out.append(a, pin);
    }
    return if (out.items.len < 2) &.{} else out.items;
}

/// For tests.
pub const made = prepare;
