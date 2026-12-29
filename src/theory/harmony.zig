//! The chords of a song and its key. They go round: after the last bar comes the first
//! one again, in the grid and on the timeline. This is a plain value, so that a thread
//! can have a copy of its own.
const std = @import("std");
const Key = @import("key.zig").Key;
const Chord = @import("chord.zig");
const At = @import("write.zig").At;
const Harmony = @This();

pub const most = 256;
pub const bar = 3840;
/// No song is longer, in ticks.
pub const longest = 4096 * bar;

/// Null is whichever key the chords are in.
key: ?Key = null,
/// That key, or the one that was found.
home: Key = .{},
/// How this progression is played, written into clips and engraved.
voicing: @import("voices.zig").Style = .{},
/// So many ticks they last. Without any there are none.
long: u32 = 0,
count: u16 = 0,
/// In the order of time, each up to the next one. Before the first one there is none.
steps: [most]At = @splat(.{ .at = 0, .chord = .{} }),
/// Another one with every change, for whoever remembers something about them.
serial: u32 = 0,

pub fn list(h: *const Harmony) []const At {
    return h.steps[0..h.count];
}
/// Whether there is anything to follow.
pub fn on(h: *const Harmony) bool {
    return h.count > 0 and h.long > 0;
}
/// The same chords in the same key.
pub fn same(a: *const Harmony, b: *const Harmony) bool {
    if (!std.meta.eql(a.key, b.key) or !std.meta.eql(a.voicing, b.voicing) or a.long != b.long or a.count != b.count) return false;
    for (a.list(), b.list()) |x, y| if (x.at != y.at or !std.meta.eql(x.chord, y.chord)) return false;
    return true;
}
/// A place of the song as one of the round.
pub fn within(h: *const Harmony, place: f64) f64 {
    return if (h.long == 0) 0 else @mod(place, @as(f64, @floatFromInt(h.long)));
}
/// The number of the chord at a place of the song.
pub fn find(h: *const Harmony, place: f64) ?usize {
    if (!h.on()) return null;
    const at = h.within(place + 0.000001);
    var i: usize = h.count;
    while (i > 0) {
        i -= 1;
        if (@as(f64, @floatFromInt(h.steps[i].at)) <= at) return i;
    }
    return null;
}
pub fn chordAt(h: *const Harmony, place: f64) ?Chord {
    return h.steps[h.find(place) orelse return null].chord;
}
/// Where the chord with this number ends, in the round.
pub fn end(h: *const Harmony, i: usize) u32 {
    return if (i + 1 < h.count) h.steps[i + 1].at else h.long;
}
/// The next place of the song after this one where something else begins: a chord,
/// or the round. Null if there are none.
pub fn after(h: *const Harmony, place: f64) ?f64 {
    if (!h.on()) return null;
    const at = h.within(place + 0.000001);
    const long: f64 = @floatFromInt(h.long);
    const start = @floor((place + 0.000001) / long) * long;
    for (h.list()) |x| if (@as(f64, @floatFromInt(x.at)) > at) return start + @as(f64, @floatFromInt(x.at));
    return start + long;
}

/// The chords from a place of the song on for so many ticks, counted from there. The
/// first one can have begun before.
pub fn over(h: *const Harmony, from: f64, long: u32, out: []At) []At {
    var n: usize = 0;
    var place = from;
    while (n < out.len) {
        if (h.chordAt(place)) |chord| {
            const at: u32 = @intFromFloat(@round(@max(0, place - from)));
            // Identical adjacent symbols are deliberate repeated attacks.
            if (at < long) {
                out[n] = .{ .at = at, .chord = chord };
                n += 1;
            }
        }
        place = h.after(place) orelse break;
        if (place >= from + @as(f64, @floatFromInt(long))) break;
    }
    return out[0..n];
}

/// Everything that changes them ends here.
pub fn touched(h: *Harmony) void {
    h.serial +%= 1;
    h.home = h.key orelse h.guess();
}
/// The key that the chords are in. Chords of its scale speak for it, but most of all its
/// tonic and the seventh that leads there.
fn guess(h: *const Harmony) Key {
    var best = Key{};
    var top: f32 = 0;
    for ([_]u6{ Key.major, Key.minor }) |scale| for (0..12) |tonic| {
        const k = Key{ .tonic = @intCast(tonic), .scale = scale };
        var sum: f32 = 0;
        for (h.list(), 0..) |x, i| {
            const c = x.chord;
            const long: f32 = @floatFromInt(@min(bar, h.end(i) -| x.at));
            const leads = c.leads() and Chord.up(c.root, 5) == tonic;
            const home = c.root == tonic and c.dark() == k.dark() and !c.leads();
            var own: f32 = if (c.diatonic(k) or c.root == Chord.up(k.tonic, 7) and !c.dark() and leads) 1 else 0;
            if (home) own += 0.6;
            if (leads) own += 0.7;
            if (home and (i == 0 or i + 1 == h.count)) own += 0.25;
            sum += own * long;
        }
        if (sum > top) {
            top = sum;
            best = k;
        }
    };
    return best;
}
pub fn clear(h: *Harmony) void {
    h.count = 0;
    h.touched();
}
/// From here on this chord, up to where the next one begins. False without room.
pub fn put(h: *Harmony, at: u32, chord: Chord) bool {
    if (at >= longest) return false;
    var i: usize = 0;
    while (i < h.count and h.steps[i].at < at) i += 1;
    if (i == h.count or h.steps[i].at != at) {
        if (h.count == most) return false;
        std.mem.copyBackwards(At, h.steps[i + 1 .. h.count + 1], h.steps[i..h.count]);
        h.count += 1;
    }
    h.steps[i] = .{ .at = at, .chord = chord };
    if (at >= h.long) h.long = (at / bar + 1) * bar;
    h.touched();
    return true;
}
/// The one before it lasts until the next one then.
pub fn remove(h: *Harmony, i: usize) void {
    if (i >= h.count) return;
    std.mem.copyForwards(At, h.steps[i .. h.count - 1], h.steps[i + 1 .. h.count]);
    h.count -= 1;
    h.touched();
}
pub fn set(h: *Harmony, i: usize, chord: Chord) void {
    if (i >= h.count) return;
    h.steps[i].chord = chord;
    h.touched();
}
/// Insert the same duration again. Preserve every later chord and its timing
/// relative to its neighbours, even if the insertion falls between beats.
pub fn duplicate(h: *Harmony, i: usize) bool {
    if (i >= h.count or h.count == most) return false;
    const duration = h.end(i) - h.steps[i].at;
    if (duration > longest - h.long) return false;
    std.mem.copyBackwards(At, h.steps[i + 1 .. h.count + 1], h.steps[i..h.count]);
    h.count += 1;
    for (h.steps[i + 1 .. h.count]) |*x| x.at += duration;
    h.long += duration;
    h.touched();
    return true;
}
/// A boundary is shared with the next chord. The final handle sets the exact
/// loop length instead. Never erase a nearby short or off-grid chord.
pub fn resizeEnd(h: *Harmony, i: usize, to: i64) void {
    if (i >= h.count) return;
    if (i + 1 < h.count) return h.shift(i + 1, to, 1);
    h.resize(@intCast(std.math.clamp(to, @as(i64, h.steps[i].at) + 1, longest)));
}
/// The beginning of a chord goes elsewhere, but not over the ones beside it.
pub fn shift(h: *Harmony, i: usize, to: i64, by: u32) void {
    if (i >= h.count) return;
    const low: i64 = if (i > 0) @as(i64, h.steps[i - 1].at) + by else 0;
    const high = @as(i64, h.end(i)) - by;
    if (low > high) return;
    h.steps[i].at = @intCast(std.math.clamp(to, low, high));
    h.touched();
}
/// Shorter, chords behind the end are gone.
pub fn resize(h: *Harmony, long: u32) void {
    h.long = @min(long, longest);
    while (h.count > 0 and h.steps[h.count - 1].at >= h.long) h.count -= 1;
    h.touched();
}
/// All of them once more, right behind the last one.
pub fn double(h: *Harmony) bool {
    if (2 * @as(usize, h.count) > most or 2 * @as(u64, h.long) > longest) return false;
    for (h.steps[0..h.count], h.steps[h.count..][0..h.count]) |x, *y| y.* = .{ .at = x.at + h.long, .chord = x.chord };
    h.count *= 2;
    h.long *= 2;
    h.touched();
    return true;
}
/// All of them, and a key that was chosen, by so many semitones.
pub fn transpose(h: *Harmony, by: i32) void {
    for (h.steps[0..h.count]) |*x| x.chord = x.chord.moved(by);
    if (h.key) |*k| k.tonic = Chord.up(k.tonic, by);
    h.touched();
}
/// What a file or somebody else says, in any order. What cannot be is left out.
pub fn take(h: *Harmony, long: u32, steps: []const At) void {
    h.count = 0;
    h.long = 0;
    for (steps) |x| if (x.at < long) {
        _ = h.put(x.at, x.chord);
    };
    h.resize(long);
}

const expect = std.testing.expect;
const equal = std.testing.expectEqual;
test "chords go round, and each lasts until the next one" {
    var h = Harmony{};
    try expect(!h.on() and h.chordAt(0) == null and h.after(0) == null);
    const c = Chord.read("C").?;
    const g = Chord.read("G7").?;
    const a = Chord.read("Am").?;
    try expect(h.put(2 * bar, a) and h.put(0, c) and h.put(bar, g));
    h.resize(4 * bar);
    try equal(4 * bar, h.long);
    try equal(c, h.chordAt(0).?);
    try equal(c, h.chordAt(bar - 1).?);
    try equal(g, h.chordAt(bar).?);
    try equal(a, h.chordAt(3.5 * bar).?);
    try equal(c, h.chordAt(4 * bar).?);
    try equal(g, h.chordAt(9 * bar + 5).?);
    try equal(bar, h.after(0).?);
    try equal(4 * bar, h.after(2 * bar).?);
    try equal(9 * bar, h.after(8 * bar + 1).?);
    var room: [8]At = undefined;
    const all = h.over(1.5 * bar, 3 * bar, &room);
    try equal(3, all.len);
    try equal(At{ .at = 0, .chord = g }, all[0]);
    try equal(At{ .at = bar / 2, .chord = a }, all[1]);
    try equal(At{ .at = 5 * bar / 2, .chord = c }, all[2]);
    // Found from the chords, until somebody says otherwise.
    try equal(0, h.home.tonic);
    h.key = .{ .tonic = 9, .scale = Key.minor };
    h.transpose(3);
    try equal(0, h.home.tonic);
    try equal(Chord.read("Eb").?, h.chordAt(0).?);
    // The beginning of one stops at those beside it.
    h.shift(1, 100 * bar, 960);
    try equal(2 * bar - 960, h.steps[1].at);
    h.shift(1, -5, 960);
    try equal(960, h.steps[1].at);
    try expect(h.double());
    try equal(6, h.count);
    h.resize(bar);
    try equal(2, h.count);
    h.remove(0);
    try expect(h.chordAt(0) == null);
    try equal(960, h.after(0).?);
    h.remove(0);
    try expect(!h.on());
}
test "a round that is full takes no more, and anything can be done with it in any order" {
    var random = std.Random.DefaultPrng.init(3);
    const r = random.random();
    var h = Harmony{};
    for (0..20000) |_| {
        const chord = Chord{ .root = r.uintLessThan(u4, 12), .kind = r.enumValue(Chord.Kind) };
        switch (r.uintLessThan(u32, 9)) {
            0...3 => _ = h.put(r.uintLessThan(u32, 400) * 960, chord),
            4 => h.remove(r.uintAtMost(usize, h.count)),
            5 => h.shift(r.uintAtMost(usize, h.count), r.intRangeAtMost(i64, -5000, 900000), 240),
            6 => if (r.uintLessThan(u32, 8) == 0) h.resize(r.uintLessThan(u32, 100) * bar),
            7 => _ = r.uintLessThan(u32, 8) == 0 and h.double(),
            else => h.transpose(r.intRangeAtMost(i32, -12, 12)),
        }
        var last: ?u32 = null;
        for (h.list()) |x| {
            try expect((last == null or x.at > last.?) and x.at < h.long);
            last = x.at;
        }
        const place = r.float(f64) * 1e6;
        if (h.after(place)) |next| {
            try expect(next > place);
            const here = h.find(place);
            try expect(here == h.find((place + next) / 2));
        }
    }
}
