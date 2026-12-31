//! A recorded sound, for the audio tracks. The main thread makes it and counts
//! who uses it. Nobody changes it after that, except that a track writes to one
//! while it records.
const std = @import("std");
const Wide = @import("wide").Value;
const sig = @import("signal.zig");
const Label = @import("label.zig");
const Pair = sig.Pair;
const Sound = @This();

pub const slowest = 4000;
pub const fastest = 384_000;
/// Frames behind one column of the outline.
pub const fold = 128;
/// Longer files are cut off, because everything is kept in memory.
pub const seconds = 12 * 60;

alloc: std.mem.Allocator,
refs: usize = 1,
/// Where it was read from.
path: []u8,
name: Label,
rate: f32,
/// Empty if the file is gone.
frames: []Pair,
/// The lowest and the highest value of every `fold` frames, from -127 to 127.
outline: [][2]i8,
/// Where something begins to sound, in order. The first one is 0.
onsets: []u32,
/// The tempo it seems to have.
tempo: f32,
/// Whose frames these are, if they are borrowed.
lender: ?*Sound = null,
/// What this was taken out of, if it is only a part of that.
origin: ?Origin = null,
/// The frames came from the system, as whole pages.
pages: bool = false,
live: Live = .{},

/// What can be heard in a song by itself, once somebody has taken it apart.
pub const Stream = enum { voice, bass, drums, rest };
/// The sound that a part comes from, the frame of it where the part begins, and
/// which part that is.
pub const Origin = struct { sound: *Sound, from: u32 = 0, stream: Stream };

/// What the threads tell each other while a track records into this.
pub const Live = struct {
    /// Audio thread: the frames that are there.
    heard: std.atomic.Value(usize) = .init(0),
    /// It is not written any more, and its clip has so many sixteenths. None if
    /// it only ended for want of room.
    over: std.atomic.Value(bool) = .init(false),
    steps: std.atomic.Value(u32) = .init(0),
    /// How many ticks of the song it took, or the last round of it, as float bits.
    /// None if nobody knows.
    ticks: Wide(u64) = .init(0),
    /// If it goes round after round: how many of them are over, and with which
    /// frame each one was.
    rounds: std.atomic.Value(u32) = .init(0),
    marks: [64]std.atomic.Value(u32) = @splat(.init(0)),
    /// If it goes along the timeline, a round lasts for as long as nothing there is left
    /// out: the places where each one began and ended, in ticks as float bits.
    places: [64]Wide(u64) = @splat(.init(0)),
    ends: [64]Wide(u64) = @splat(.init(0)),
    /// Main thread: it ends with the bar, or at once if it goes round or along the
    /// timeline.
    enough: std.atomic.Value(bool) = .init(false),
    /// Main thread: how many times it was given to a track that has seen it or
    /// still can.
    given: usize = 0,
};

/// Takes the frames over, even if it fails.
pub fn init(alloc: std.mem.Allocator, path: []const u8, rate: f32, frames: []Pair) !*Sound {
    errdefer alloc.free(frames);
    return study(alloc, path, rate, frames);
}
/// A part of another sound. Takes the frames over, even if it fails.
pub fn part(alloc: std.mem.Allocator, path: []const u8, rate: f32, frames: []Pair, origin: Origin) !*Sound {
    const s = try init(alloc, path, rate, frames);
    errdefer s.release();
    try s.belong(origin);
    return s;
}
/// Makes a sound that nobody plays yet a part of another one, which stays as long
/// as this. All parts have to be cut at the same places and have the same tempo,
/// or they would come apart. So both are those of the whole, unless that is gone.
pub fn belong(s: *Sound, origin: Origin) !void {
    std.debug.assert(s.origin == null);
    var cuts: std.ArrayList(u32) = .empty;
    errdefer cuts.deinit(s.alloc);
    try cuts.append(s.alloc, 0);
    for (origin.sound.onsets) |o| if (o > origin.from and o - origin.from < s.frames.len) try cuts.append(s.alloc, o - origin.from);
    const own = try cuts.toOwnedSlice(s.alloc);
    s.origin = origin;
    origin.sound.refs += 1;
    if (!s.follows()) return s.alloc.free(own);
    s.alloc.free(s.onsets);
    s.onsets = own;
    s.tempo = origin.sound.tempo;
}
/// It is a part, and what it comes from is there and is still the same.
fn follows(s: *const Sound) bool {
    const o = s.origin orelse return false;
    return o.sound.rate == s.rate and o.sound.frames.len >= @as(usize, o.from) + s.frames.len;
}
/// What decides how the sound is taken into grains: it itself, or for a part the
/// whole, and where in that it begins.
pub fn lead(s: *const Sound) struct { frames: []const Pair, from: u32 } {
    return if (s.follows()) .{ .frames = s.origin.?.sound.frames, .from = s.origin.?.from } else .{ .frames = s.frames, .from = 0 };
}
/// Silence for a track to record into. Its frames take up memory only once they
/// are written.
pub fn blank(alloc: std.mem.Allocator, path: []const u8, rate: f32, most: usize) !*Sound {
    const s = try alloc.create(Sound);
    errdefer alloc.destroy(s);
    const own = try alloc.dupe(u8, path);
    errdefer alloc.free(own);
    const outline = try alloc.alloc([2]i8, (most + fold - 1) / fold);
    errdefer alloc.free(outline);
    @memset(outline, .{ 0, 0 });
    const onsets = try alloc.dupe(u32, &.{0});
    errdefer alloc.free(onsets);
    const bytes = std.heap.PageAllocator.map(most * @sizeOf(Pair), .of(Pair)) orelse return error.OutOfMemory;
    const frames = @as([*]Pair, @ptrCast(@alignCast(bytes)))[0..most];
    s.* = .{ .alloc = alloc, .path = own, .name = .from(std.fs.path.stem(path)), .rate = rate, .frames = frames, .outline = outline, .onsets = onsets, .tempo = 120, .pages = true };
    return s;
}
/// Gives the frames up to here memory, so that the audio thread does not have
/// to wait for it. What is there stays, even if that thread writes just now.
pub fn ready(s: *Sound, from: usize, to: usize) void {
    const page = std.heap.page_size_min;
    var at = std.mem.alignBackward(usize, from * @sizeOf(Pair), page);
    const bytes = std.mem.sliceAsBytes(s.frames);
    while (at < @min(to * @sizeOf(Pair), bytes.len)) : (at += page) _ = @atomicRmw(u8, &bytes[at], .Or, 0, .monotonic);
}
/// Draws the outline of frames that were recorded since the last time.
pub fn trace(s: *Sound, from: usize, to: usize) void {
    for (from / fold..(to + fold - 1) / fold) |i| s.outline[i] = edge(s.frames[i * fold .. @min(to, (i + 1) * fold)]);
}
/// The first frames of a sound that was recorded, as a sound of its own. The
/// other one stays as long as this.
pub fn keep(from: *Sound, frames: usize) !*Sound {
    const s = try study(from.alloc, from.path, from.rate, from.frames[0..frames]);
    s.lender = from;
    from.refs += 1;
    return s;
}
/// The same sound once more, for a rack that another thread plays. Nothing is
/// read or worked out again.
pub fn lend(from: *Sound) !*Sound {
    const alloc = from.alloc;
    const s = try alloc.create(Sound);
    errdefer alloc.destroy(s);
    const own = try alloc.dupe(u8, from.path);
    errdefer alloc.free(own);
    const outline = try alloc.dupe([2]i8, from.outline);
    errdefer alloc.free(outline);
    const onsets = try alloc.dupe(u32, from.onsets);
    s.* = .{ .alloc = alloc, .path = own, .name = from.name, .rate = from.rate, .frames = from.frames, .outline = outline, .onsets = onsets, .tempo = from.tempo, .lender = from, .origin = from.origin };
    from.refs += 1;
    if (from.origin) |o| o.sound.refs += 1;
    return s;
}
fn edge(frames: []const Pair) [2]i8 {
    var lo: f32 = 0;
    var hi: f32 = 0;
    for (frames) |x| {
        lo = @min(lo, @reduce(.Min, x));
        hi = @max(hi, @reduce(.Max, x));
    }
    return .{ @intFromFloat(@round(@max(-1, lo) * 127)), @intFromFloat(@round(@min(1, hi) * 127)) };
}
fn study(alloc: std.mem.Allocator, path: []const u8, rate: f32, frames: []Pair) !*Sound {
    const s = try alloc.create(Sound);
    errdefer alloc.destroy(s);
    const own = try alloc.dupe(u8, path);
    errdefer alloc.free(own);
    const outline = try alloc.alloc([2]i8, (frames.len + fold - 1) / fold);
    errdefer alloc.free(outline);
    for (outline, 0..) |*o, i| o.* = edge(frames[i * fold .. @min(frames.len, (i + 1) * fold)]);
    const onsets = try listen(alloc, rate, frames);
    errdefer alloc.free(onsets);
    const name = Label.from(std.fs.path.stem(path));
    s.* = .{ .alloc = alloc, .path = own, .name = name, .rate = rate, .frames = frames, .outline = outline, .onsets = onsets, .tempo = guess(name.text(), @as(f32, @floatFromInt(frames.len)) / rate, rate, onsets) };
    return s;
}
/// Holds the place of a file that is not there.
pub fn missing(alloc: std.mem.Allocator, path: []const u8) !*Sound {
    return init(alloc, path, 48000, try alloc.alloc(Pair, 0));
}
pub fn release(s: *Sound) void {
    s.refs -= 1;
    if (s.refs > 0) return;
    s.alloc.free(s.path);
    if (s.origin) |o| o.sound.release();
    if (s.lender) |x| x.release() else if (s.pages) std.heap.PageAllocator.unmap(@alignCast(std.mem.sliceAsBytes(s.frames))) else s.alloc.free(s.frames);
    s.alloc.free(s.outline);
    s.alloc.free(s.onsets);
    s.alloc.destroy(s);
}
pub fn time(s: *const Sound) f32 {
    return @as(f32, @floatFromInt(s.frames.len)) / s.rate;
}
/// The lowest and highest value of a part, as shares of full scale.
pub fn peaks(s: *const Sound, from: i64, to: i64) [2]f32 {
    const n: i64 = @intCast(s.frames.len);
    const a = std.math.clamp(from, 0, n);
    const b = std.math.clamp(@max(from + 1, to), 0, n);
    var lo: f32 = 0;
    var hi: f32 = 0;
    if (b - a < 2 * fold) {
        for (s.frames[@intCast(a)..@intCast(@max(a, b))]) |x| {
            lo = @min(lo, @reduce(.Min, x));
            hi = @max(hi, @reduce(.Max, x));
        }
        return .{ @max(-1, lo), @min(1, hi) };
    }
    for (s.outline[@intCast(@divFloor(a, fold))..@intCast(@divFloor(b - 1, fold) + 1)]) |o| {
        lo = @min(lo, @as(f32, @floatFromInt(o[0])) / 127);
        hi = @max(hi, @as(f32, @floatFromInt(o[1])) / 127);
    }
    return .{ lo, hi };
}

/// The highest sample of a part, on either side and in either direction. Unlike
/// `peaks`, it reads every frame.
pub fn loudest(s: *const Sound, from: usize, to: usize) f32 {
    var high: Pair = @splat(0);
    for (s.frames[from..to]) |x| high = @max(high, @abs(x));
    return @reduce(.Max, high);
}

/// Finds the places where the sound gets louder than it has just been.
fn listen(alloc: std.mem.Allocator, rate: f32, frames: []const Pair) ![]u32 {
    var out: std.ArrayList(u32) = .empty;
    errdefer out.deinit(alloc);
    try out.append(alloc, 0);
    const hop: usize = @intFromFloat(@max(8, rate / 750));
    const apart: usize = @intFromFloat(rate * 0.04);
    const count = frames.len / hop;
    // High sounds count for more, for a hat has little power.
    const power = try alloc.alloc(f32, count);
    defer alloc.free(power);
    var last = sig.both(0);
    var top: f32 = 0;
    for (power, 0..) |*p, k| {
        var sum = sig.both(0);
        for (frames[k * hop ..][0..hop]) |x| {
            sum += x * x + sig.both(8) * (x - last) * (x - last);
            last = x;
        }
        p.* = @reduce(.Add, sum) / @as(f32, @floatFromInt(hop));
        top = @max(top, p.*);
    }
    const fall = @exp(-@as(f32, @floatFromInt(hop)) / (0.05 * rate));
    var level: f32 = 0;
    for (power, 0..) |p, k| {
        defer level = @max(p, level * fall);
        if (p < 4 * level or p < top * 0.0003 or top < 1e-9) continue;
        // To the frame where it leaves the noise, a little early.
        const from = (k -| 1) * hop;
        const to = @min(frames.len, (k + 6) * hop);
        var peak: f32 = 0;
        for (frames[from..to]) |x| peak = @max(peak, @reduce(.Max, @abs(x)));
        const first = for (frames[from..to], from..) |x, i| {
            if (@reduce(.Max, @abs(x)) > peak * 0.15) break i;
        } else k * hop;
        const at: u32 = @intCast(first -| @as(usize, @intFromFloat(rate * 0.0005)));
        if (at < out.items[out.items.len - 1] + apart) continue;
        try out.append(alloc, at);
    }
    return out.toOwnedSlice(alloc);
}

/// The tempo that the name says outright, as in "Break 174 bpm".
pub fn said(s: *const Sound) ?f64 {
    return stated(s.name.text()) orelse return null;
}
fn stated(name: []const u8) ?f32 {
    var i: usize = 0;
    while (i < name.len) {
        const first = i;
        while (i < name.len and (std.ascii.isDigit(name[i]) or name[i] == '.' and i > first)) i += 1;
        if (i == first) {
            i += 1;
            continue;
        }
        const bpm = std.fmt.parseFloat(f32, std.mem.trimEnd(u8, name[first..i], ".")) catch continue;
        if (bpm < 50 or bpm > 220) continue;
        const after = std.mem.trimStart(u8, name[i..], " _-");
        const before = std.mem.trimEnd(u8, name[0..first], " _-");
        if (std.ascii.startsWithIgnoreCase(after, "bpm") or std.ascii.endsWithIgnoreCase(before, "bpm")) return bpm;
    }
    return null;
}

/// What the name says, or else what makes whole bars of a loop, or else what
/// most of the onsets agree on.
fn guess(name: []const u8, long: f32, rate: f32, onsets: []const u32) f32 {
    if (stated(name)) |bpm| return bpm;
    var i: usize = 0;
    while (i < name.len) {
        if (!std.ascii.isDigit(name[i])) {
            i += 1;
            continue;
        }
        const first = i;
        while (i < name.len and std.ascii.isDigit(name[i])) i += 1;
        if (i + 1 < name.len and name[i] == '.' and std.ascii.isDigit(name[i + 1])) {
            i += 1;
            while (i < name.len and std.ascii.isDigit(name[i])) i += 1;
        }
        const bpm = std.fmt.parseFloat(f32, name[first..i]) catch continue;
        if (bpm < 50 or bpm > 220) continue;
        // A number alone has to agree with the length.
        const beats = long * bpm / 60;
        if (beats > 1.9 and @abs(beats - @round(beats)) < 0.02) return bpm;
    }
    if (long < 0.4) return 120;
    var loop = 60 / long;
    while (loop < 80) loop *= 2;
    if (onsets.len < 8) return loop;
    // A cut loop has a tempo without many digits.
    if (@abs(loop - @round(loop)) < 0.012) loop = @round(loop);
    var best = loop;
    // First coarsely on the first minute, then finely on everything.
    const heard = for (onsets, 0..) |o, k| {
        if (@as(f32, @floatFromInt(o)) > 60 * rate) break k;
    } else onsets.len;
    for ([_][]const u32{ onsets[0..heard], onsets }, [_]f32{ 0.2, 0.01 }, [_]f32{ 39.9, 0.4 }, 0..) |some, step, wide, round| {
        const middle: f32 = if (round == 0) 120 else best;
        // What the length says only has to be nearly as good.
        var most: f32 = agree(some, rate, loop) / 0.9;
        if (round == 0) best = loop else if (best == loop) break;
        var bpm = middle - wide;
        while (bpm < middle + wide) : (bpm += step) {
            const v = agree(some, rate, bpm);
            if (v > most) {
                most = v;
                best = bpm;
            }
        }
    }
    return if (@abs(best - @round(best)) < 0.03) @round(best) else best;
}
/// How well the onsets lie on the beats of a tempo and on their parts.
fn agree(onsets: []const u32, rate: f32, bpm: f32) f32 {
    var sum: f32 = 0;
    for ([_]f32{ 1, 2, 4 }, [_]f32{ 0.5, 0.8, 1 }) |parts, weight| {
        var x: f32 = 0;
        var y: f32 = 0;
        for (onsets) |o| {
            const turns = @as(f64, @floatFromInt(o)) / rate * bpm / 60 * parts;
            const angle: f32 = @floatCast((turns - @floor(turns)) * 2 * std.math.pi);
            x += @cos(angle);
            y += @sin(angle);
        }
        sum += weight * @sqrt(x * x + y * y);
    }
    return sum;
}

fn clicks(alloc: std.mem.Allocator, rate: f32, bpm: f32, long: f32) ![]Pair {
    const frames = try alloc.alloc(Pair, @intFromFloat(@round(rate * long)));
    @memset(frames, sig.both(0));
    var k: usize = 0;
    while (true) : (k += 1) {
        const at: usize = @intFromFloat(@round(@as(f32, @floatFromInt(k)) * 30 / bpm * rate));
        if (at + 2000 > frames.len) return frames;
        for (frames[at..][0..2000], 0..) |*x, i| {
            const n: f32 = @floatFromInt(i);
            x.* = sig.both(@sin(n * 0.3) * @exp(-n / 300) * 0.7);
        }
    }
}
test "onsets and the tempo are found" {
    const alloc = std.testing.allocator;
    const Case = struct { name: []const u8, bpm: f32, long: f32, want: f32 };
    for ([_]Case{
        .{ .name = "/x/loop.wav", .bpm = 125, .long = 4 * 60.0 / 125.0, .want = 125 },
        .{ .name = "Beat_90bpm.wav", .bpm = 90, .long = 3.1, .want = 90 },
        .{ .name = "BPM 141.5 lead.aif", .bpm = 141.5, .long = 3.1, .want = 141.5 },
        .{ .name = "808 break 97.wav", .bpm = 97, .long = 8 * 60.0 / 97.0, .want = 97 },
        .{ .name = "A long take 100.wav", .bpm = 123.4, .long = 63.7, .want = 123.4 },
    }) |c| {
        const s = try init(alloc, c.name, 44100, try clicks(alloc, 44100, c.bpm, c.long));
        defer s.release();
        try std.testing.expectApproxEqAbs(c.want, s.tempo, 0.06);
        for (s.onsets, 0..) |o, k| {
            const at = @as(f32, @floatFromInt(k)) * 30 / c.bpm * 44100;
            // Never late, and at most a millisecond early.
            try std.testing.expect(@as(f32, @floatFromInt(o)) <= at + 3 and @as(f32, @floatFromInt(o)) > at - 45);
        }
        try std.testing.expect(s.onsets.len >= @as(usize, @intFromFloat(c.long * c.bpm / 30 - 1)));
    }
}
test "the outline follows the sound, and silence has none" {
    const alloc = std.testing.allocator;
    const frames = try alloc.alloc(Pair, 1000);
    @memset(frames, sig.both(0));
    frames[700] = .{ 0.5, -1 };
    const s = try init(alloc, "/a/b/One.wav", 8000, frames);
    defer s.release();
    try std.testing.expectEqualStrings("One", s.name.text());
    try std.testing.expectEqual(.{ 0, 0 }, s.peaks(-500, 600));
    for ([_][2]i64{ .{ 700, 701 }, .{ 650, 750 }, .{ 0, 1000 }, .{ -100, 5000 } }) |x| {
        const p = s.peaks(x[0], x[1]);
        try std.testing.expectApproxEqAbs(-1, p[0], 0.01);
        try std.testing.expectApproxEqAbs(0.5, p[1], 0.01);
    }
    // While it is recorded, the outline grows with it.
    const blanks = try blank(alloc, "/a/Two.wav", 8000, 1 << 20);
    blanks.ready(0, 5000);
    for ([_]usize{ 100, 700, 1000 }, [_]usize{ 0, 100, 700 }) |to, from| {
        @memcpy(blanks.frames[from..to], frames[from..to]);
        blanks.trace(from, to);
        try std.testing.expectEqualSlices([2]i8, s.outline[0 .. to / fold], blanks.outline[0 .. to / fold]);
    }
    try std.testing.expectEqualSlices([2]i8, s.outline, blanks.outline[0..s.outline.len]);
    // What was recorded can stay without the rest.
    const some = try blanks.keep(900);
    blanks.release();
    defer some.release();
    try std.testing.expectEqualStrings("Two", some.name.text());
    try std.testing.expect(some.frames.len == 900 and some.frames[700][1] == -1);
    const gone = try missing(alloc, "/not/There.wav");
    defer gone.release();
    try std.testing.expectEqual(.{ 0, 0 }, gone.peaks(0, 100));
    try std.testing.expectEqual(0, gone.time());
}
test "a part of a sound is cut where the whole is, and holds on to it" {
    const alloc = std.testing.allocator;
    const whole = try init(alloc, "/a/Song 124.wav", 48000, try clicks(alloc, 48000, 124, 6));
    // This one begins to sound in the middle of everything else.
    const frames = try alloc.alloc(Pair, 100_000);
    for (frames, 0..) |*x, i| x.* = sig.both(if (i < 30_000) 0 else @sin(@as(f32, @floatFromInt(i)) * 0.02));
    const bass = try part(alloc, "/a/Song 124 Bass.wav", 48000, frames, .{ .sound = whole, .from = 50_000, .stream = .bass });
    defer bass.release();
    try std.testing.expectEqual(whole.tempo, bass.tempo);
    try std.testing.expect(bass.onsets[0] == 0 and bass.onsets.len > 5);
    for (bass.onsets[1..]) |o| try std.testing.expect(std.mem.findScalar(u32, whole.onsets, o + 50_000) != null);
    for (whole.onsets) |o| if (o > 50_000 and o < 150_000) try std.testing.expect(std.mem.findScalar(u32, bass.onsets, o - 50_000) != null);
    try std.testing.expect(bass.lead().frames.ptr == whole.frames.ptr and bass.lead().from == 50_000);
    // A copy for another rack follows it as well.
    const lent = try bass.lend();
    whole.release();
    try std.testing.expect(lent.origin.?.sound == whole and lent.origin.?.stream == .bass);
    try std.testing.expectEqualSlices(u32, bass.onsets, lent.onsets);
    lent.release();
    try std.testing.expectEqual(1, whole.refs);

    // If the whole is gone, or another file has its name, the part goes its own way.
    const gone = try missing(alloc, "/a/Gone.wav");
    defer gone.release();
    for ([_]Origin{ .{ .sound = gone, .from = 7, .stream = .voice }, .{ .sound = whole, .from = 200_000, .stream = .voice } }) |origin| {
        const own = try alloc.alloc(Pair, 100_000);
        @memcpy(own, frames);
        const alone = try part(alloc, "/a/Voice.wav", 48000, own, origin);
        defer alone.release();
        try std.testing.expect(alone.lead().frames.ptr == alone.frames.ptr and alone.lead().from == 0);
        try std.testing.expect(alone.onsets.len == 2 and alone.origin.?.sound == origin.sound);
    }
}
