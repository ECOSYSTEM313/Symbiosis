//! What an audio clip plays: one or more takes of the same thing, and which one
//! is heard from where on. The takes stay as they are, whatever is chosen.
const std = @import("std");
const Sound = @import("recording.zig");
pub const Pins = @import("pins.zig");
const Comp = @This();

pub const most = 64;
pub const most_parts = 256;
/// In place of a take: nothing is heard.
pub const silence = 0xff;
/// Ticks. No section is shorter.
pub const least = 60;
/// Of a crossfade, in milliseconds.
pub const longest = 500;

pub const Take = struct {
    sound: ?*Sound = null,
    /// Where the clip begins in it, in frames. It goes on as far as there is sound.
    /// With pins, that is the even place of the first frame.
    from: u32 = 0,
    /// Of the sound itself, in hundredths of a beat per minute.
    tempo: u32 = 12000,
    /// They are counted as they come in, and keep their number.
    number: u16 = 1,
    muted: bool = false,
    /// It stays when the others are tidied up.
    liked: bool = false,
    /// Where its beats lie, if it does not keep that tempo by itself.
    pins: ?*Pins = null,

    pub fn list(t: *const Take) []const Pins.Pin {
        return Pins.listOf(t.pins);
    }
    /// It uses its sound and its pins, until it lets go of them.
    pub fn hold(t: *const Take) void {
        if (t.sound) |s| s.refs += 1;
        if (t.pins) |p| p.refs += 1;
    }
    pub fn release(t: *const Take) void {
        if (t.sound) |s| s.release();
        if (t.pins) |p| p.release();
    }
    pub fn alike(a: *const Take, b: *const Take) bool {
        var x = a.*;
        x.pins = b.pins;
        return std.meta.eql(x, b.*) and Pins.alike(a.pins, b.pins);
    }
    pub fn here(t: *const Take) bool {
        return if (t.sound) |s| s.frames.len > 0 else false;
    }
};
/// From this tick on this take is heard, up to the next section.
pub const Part = struct { at: u32 = 0, take: u8 = 0 };
/// A section as it is heard, in ticks from the beginning of the clip, and which
/// one of `parts` it is.
pub const Section = struct { from: i64, to: i64, part: usize };

/// In the order of their numbers.
takes: [most]Take = @splat(.{}),
count: u8 = 0,
/// The highest number that one ever had.
last: u16 = 0,
/// The first one begins with the clip. What lies behind its end is kept for when
/// it grows again.
parts: [most_parts]Part = @splat(.{}),
cuts: u16 = 1,
/// How long two takes sound together where one takes over from the other.
fade: u16 = 10,
/// The take that the editor is about, and a tick in the section that it is about.
/// They only count for the screen.
chosen: u8 = 0,
at: u32 = 0,

/// A clip with a single take, as most of them are.
pub fn one(t: Take) Comp {
    var x = Comp{ .count = 1, .last = t.number };
    x.takes[0] = t;
    return x;
}
pub fn hold(x: *const Comp) void {
    for (x.takes[0..x.count]) |*t| t.hold();
}
pub fn release(x: *const Comp) void {
    for (x.takes[0..x.count]) |*t| t.release();
}
/// The sound that gives the clip its name.
pub fn first(x: *const Comp) ?*Sound {
    return x.takes[0].sound;
}
/// The take that the editor is about.
pub fn open(x: *const Comp) *const Take {
    return &x.takes[x.chosen];
}
/// Something can be heard at all.
pub fn sounds(x: *const Comp) bool {
    for (x.takes[0..x.count]) |*t| if (t.here()) return true;
    return false;
}
/// Which one has this number.
pub fn find(x: *const Comp, number: u32) ?u8 {
    for (x.takes[0..x.count], 0..) |*t, i| if (t.number == number) return @intCast(i);
    return null;
}
pub fn uses(x: *const Comp, take: u8) bool {
    for (x.parts[0..x.cuts]) |p| if (p.take == take) return true;
    return false;
}
/// All but what only counts for the screen.
pub fn alike(a: *const Comp, b: *const Comp) bool {
    if (a.count != b.count or a.last != b.last or a.cuts != b.cuts or a.fade != b.fade) return false;
    for (a.takes[0..a.count], b.takes[0..b.count]) |*s, *t| if (!s.alike(t)) return false;
    for (a.parts[0..a.cuts], b.parts[0..b.cuts]) |p, q| if (!std.meta.eql(p, q)) return false;
    return true;
}

/// The one of `parts` that a tick belongs to.
pub fn partAt(x: *const Comp, tick: i64) usize {
    var lo: usize = 1;
    var hi: usize = x.cuts;
    while (lo < hi) {
        const mid = (lo + hi) / 2;
        if (x.parts[mid].at <= tick) lo = mid + 1 else hi = mid;
    }
    return lo - 1;
}
/// How many sections a clip of this length has.
pub fn sections(x: *const Comp, length: i64) usize {
    return x.partAt(length - 1) + 1;
}
/// Counted as they are heard. Backwards, the last one comes first.
pub fn section(x: *const Comp, k: usize, length: i64, back: bool) Section {
    const n = x.sections(length);
    const i = if (back) n - 1 - k else k;
    const from: i64 = x.parts[i].at;
    const to: i64 = if (i + 1 < n) x.parts[i + 1].at else length;
    return if (back) .{ .from = length - to, .to = length - from, .part = i } else .{ .from = from, .to = to, .part = i };
}

/// Another take gets the next number. Nothing plays it yet.
pub fn add(x: *Comp, t: Take) error{TooManyTakes}!u8 {
    if (x.count == most) return error.TooManyTakes;
    x.last +|= 1;
    x.takes[x.count] = t;
    x.takes[x.count].number = x.last;
    x.count += 1;
    return x.count - 1;
}
/// This take from one tick to another, or to the end if there is none. What would
/// be left of a section but is too short goes along.
pub fn put(x: *Comp, from: u32, to: ?u32, take: u8) error{TooManySections}!void {
    const never = std.math.maxInt(u32);
    const i = x.partAt(from);
    const start = if (from - x.parts[i].at < least) x.parts[i].at else from;
    const want = if (to) |t| @max(t, start + least) else never;
    const j = x.partAt(want);
    const next: u32 = if (j + 1 < x.cuts) x.parts[j + 1].at else never;
    const end = if (next - want < least) next else want;
    var out: [most_parts + 2]Part = undefined;
    var n: usize = 0;
    for (x.parts[0..x.cuts]) |p| if (p.at < start) {
        out[n] = p;
        n += 1;
    };
    // The same take on both sides is one section.
    if (n == 0 or out[n - 1].take != take) {
        out[n] = .{ .at = start, .take = take };
        n += 1;
    }
    if (end < never) {
        const k = x.partAt(end);
        for (x.parts[k..x.cuts], k..) |p, q| {
            const at = @max(p.at, end);
            if (q == k and p.take == take) continue;
            if (n == most_parts) return error.TooManySections;
            out[n] = .{ .at = at, .take = p.take };
            n += 1;
        }
    }
    if (n > most_parts) return error.TooManySections;
    @memcpy(x.parts[0..n], out[0..n]);
    x.cuts = @intCast(n);
}
/// One section becomes two with the same take. False if one would be too short.
pub fn split(x: *Comp, tick: u32, length: i64) error{TooManySections}!bool {
    const i = x.partAt(tick);
    const next: i64 = if (i + 1 < x.cuts) x.parts[i + 1].at else std.math.maxInt(i64);
    if (tick - x.parts[i].at < least or @min(next, length) - tick < least) return false;
    if (x.cuts == most_parts) return error.TooManySections;
    std.mem.copyBackwards(Part, x.parts[i + 2 .. x.cuts + 1], x.parts[i + 1 .. x.cuts]);
    x.parts[i + 1] = .{ .at = tick, .take = x.parts[i].take };
    x.cuts += 1;
    return true;
}
/// The section before goes on instead of this one.
pub fn join(x: *Comp, i: usize) void {
    if (i == 0 or i >= x.cuts) return;
    std.mem.copyForwards(Part, x.parts[i .. x.cuts - 1], x.parts[i + 1 .. x.cuts]);
    x.cuts -= 1;
}
/// A section begins elsewhere, as far as its neighbors let it.
pub fn shift(x: *Comp, i: usize, tick: i64, length: i64) void {
    if (i == 0 or i >= x.cuts) return;
    const lo: i64 = @as(i64, x.parts[i - 1].at) + least;
    const hi = @min(length, if (i + 1 < x.cuts) x.parts[i + 1].at else std.math.maxInt(u32)) - least;
    if (lo <= hi) x.parts[i].at = @intCast(std.math.clamp(tick, lo, hi));
}
/// One take from the beginning to the end.
pub fn everywhere(x: *Comp, take: u8) void {
    x.parts[0] = .{ .take = take };
    x.cuts = 1;
}
/// Its sections go to the take that is heard before them, or else after them. The
/// caller lets go of it.
pub fn remove(x: *Comp, k: u8) error{LastTake}!Take {
    if (x.count == 1) return error.LastTake;
    const gone = x.takes[k];
    var out: [most_parts]Part = undefined;
    var n: usize = 0;
    // The last one that is there was one of its sections.
    var fallen = false;
    var heir: u8 = silence;
    for (x.parts[0..x.cuts], 0..) |p, i| {
        var take = p.take;
        if (take == k) {
            take = heir;
            if (take == silence) for (x.parts[i..x.cuts]) |q| {
                if (q.take == k or q.take == silence) continue;
                take = q.take;
                break;
            };
            if (take == silence) take = if (k > 0) k - 1 else 1;
        }
        const same = n > 0 and out[n - 1].take == take;
        if (!(same and (fallen or p.take == k))) {
            out[n] = .{ .at = p.at, .take = take };
            n += 1;
        }
        fallen = p.take == k;
        if (take != silence) heir = take;
    }
    for (out[0..n]) |*p| if (p.take != silence and p.take > k) {
        p.take -= 1;
    };
    @memcpy(x.parts[0..n], out[0..n]);
    x.cuts = @intCast(n);
    std.mem.copyForwards(Take, x.takes[k .. x.count - 1], x.takes[k + 1 .. x.count]);
    x.count -= 1;
    x.takes[x.count] = .{};
    if (x.chosen > k or x.chosen == x.count) x.chosen -= 1;
    return gone;
}

const testing = std.testing;
/// Whatever happens to it, this holds.
fn whole(x: *const Comp) !void {
    try testing.expect(x.cuts > 0 and x.parts[0].at == 0 and x.count > 0 and x.chosen < x.count);
    for (x.parts[0..x.cuts], 0..) |p, i| {
        try testing.expect(p.take == silence or p.take < x.count);
        if (i > 0) try testing.expect(p.at >= x.parts[i - 1].at + least);
    }
    for (x.takes[1..x.count], x.takes[0 .. x.count - 1]) |a, b| try testing.expect(a.number > b.number and a.number <= x.last);
}
fn heard(x: *const Comp, tick: i64) u8 {
    return x.parts[x.partAt(tick)].take;
}
fn of(count: usize) Comp {
    var x = one(.{});
    for (1..count) |_| _ = x.add(.{}) catch unreachable;
    return x;
}
test "a take is painted over a part of the others" {
    var x = of(3);
    try x.put(960, 1920, 1);
    try testing.expectEqualSlices(Part, &.{ .{}, .{ .at = 960, .take = 1 }, .{ .at = 1920 } }, x.parts[0..x.cuts]);
    // The same one beside it makes one section, and takes away what lies between.
    try x.put(1920, 2880, 1);
    try x.put(1200, 1300, 1);
    try testing.expectEqualSlices(Part, &.{ .{}, .{ .at = 960, .take = 1 }, .{ .at = 2880 } }, x.parts[0..x.cuts]);
    try x.put(2000, null, 2);
    try testing.expectEqualSlices(Part, &.{ .{}, .{ .at = 960, .take = 1 }, .{ .at = 2000, .take = 2 } }, x.parts[0..x.cuts]);
    // Nothing too short is left over on either side.
    try x.put(1000, 1950, 0);
    try testing.expectEqualSlices(Part, &.{ .{}, .{ .at = 2000, .take = 2 } }, x.parts[0..x.cuts]);
    try x.put(3000, 3001, silence);
    try testing.expectEqualSlices(Part, &.{ .{}, .{ .at = 2000, .take = 2 }, .{ .at = 3000, .take = silence }, .{ .at = 3060, .take = 2 } }, x.parts[0..x.cuts]);
    x.everywhere(2);
    try testing.expectEqualSlices(Part, &.{.{ .take = 2 }}, x.parts[0..x.cuts]);
}
test "sections are split, joined and moved" {
    var x = of(2);
    try testing.expect(try x.split(960, 3840));
    try testing.expect(!try x.split(970, 3840) and !try x.split(3800, 3840) and !try x.split(30, 3840));
    x.parts[1].take = 1;
    try testing.expect(heard(&x, 959) == 0 and heard(&x, 960) == 1);
    x.shift(1, -500, 3840);
    try testing.expectEqual(least, x.parts[1].at);
    x.shift(1, 99999, 3840);
    try testing.expectEqual(3840 - least, x.parts[1].at);
    x.shift(0, 500, 3840);
    try testing.expectEqual(0, x.parts[0].at);
    x.join(0);
    x.join(1);
    x.join(1);
    try testing.expectEqualSlices(Part, &.{.{}}, x.parts[0..x.cuts]);
    // Backwards they come the other way round.
    try x.put(960, null, 1);
    try testing.expectEqual(Section{ .from = 0, .to = 2880, .part = 1 }, x.section(0, 3840, true));
    try testing.expectEqual(Section{ .from = 2880, .to = 3840, .part = 0 }, x.section(1, 3840, true));
    try testing.expectEqual(Section{ .from = 960, .to = 1200, .part = 1 }, x.section(1, 1200, false));
    // One that begins with the end or later is not heard.
    try testing.expectEqual(1, x.sections(960));
    try testing.expectEqual(2, x.sections(961));
}
test "a take that goes leaves its sections to its neighbors" {
    var x = of(4);
    try x.put(1000, 2000, 1);
    try x.put(2000, 3000, 2);
    try x.put(3000, null, 1);
    x.chosen = 3;
    // Before: 0 1 2 1.
    try testing.expectEqual(2, (try x.remove(1)).number);
    try testing.expectEqualSlices(Part, &.{ .{}, .{ .at = 2000, .take = 1 } }, x.parts[0..x.cuts]);
    try testing.expectEqual(2, x.chosen);
    _ = try x.remove(0);
    try testing.expectEqualSlices(Part, &.{.{}}, x.parts[0..x.cuts]);
    // The numbers stay, and the next one is new.
    try testing.expectEqual(3, x.takes[0].number);
    try testing.expectEqual(5, x.takes[try x.add(.{})].number);
    try x.put(1000, null, silence);
    _ = try x.remove(0);
    try testing.expectEqualSlices(Part, &.{ .{}, .{ .at = 1000, .take = silence } }, x.parts[0..x.cuts]);
    _ = try x.remove(1);
    try testing.expectError(error.LastTake, x.remove(0));
    try whole(&x);
}
test "whatever is done to the sections, they stay in order and each tick has the take that it was given" {
    var prng = std.Random.DefaultPrng.init(9);
    const r = prng.random();
    const length = 960;
    for (0..40) |_| {
        var x = of(1 + r.uintLessThan(usize, 6));
        // What should be heard at each tick.
        var want: [2 * length]u8 = @splat(0);
        for (0..120) |_| {
            const a = r.uintLessThan(u32, length);
            const take: u8 = if (r.uintLessThan(usize, 6) == 0) silence else r.uintLessThan(u8, x.count);
            switch (r.uintLessThan(usize, 8)) {
                0...3 => {
                    const b = if (r.uintLessThan(usize, 5) == 0) null else a + 1 + r.uintLessThan(u32, 400);
                    try x.put(a, b, take);
                    // Its ends move a little where something too short would be left.
                    for (want[a..@min(b orelse want.len, want.len)]) |*w| w.* = take;
                    for (&want, 0..) |*w, i| if (heard(&x, @intCast(i)) != w.*) {
                        const near = @min(@abs(@as(i64, @intCast(i)) - a), if (b) |q| @abs(@as(i64, @intCast(i)) - q) else 9999);
                        try testing.expect(near < 2 * least);
                        w.* = heard(&x, @intCast(i));
                    };
                },
                4 => _ = try x.split(a, length),
                5 => {
                    x.join(r.uintLessThan(usize, x.cuts + 1));
                    for (&want, 0..) |*w, i| w.* = heard(&x, @intCast(i));
                },
                6 => {
                    x.shift(r.uintLessThan(usize, x.cuts + 1), a, length);
                    for (&want, 0..) |*w, i| w.* = heard(&x, @intCast(i));
                },
                else => {
                    const k = r.uintLessThan(u8, x.count);
                    if (x.count == 1) {
                        for (0..3) |_| _ = try x.add(.{});
                        continue;
                    }
                    _ = try x.remove(k);
                    for (&want, 0..) |*w, i| {
                        const now = heard(&x, @intCast(i));
                        // The others are heard where they were.
                        if (w.* == silence) try testing.expectEqual(silence, now) else if (w.* != k) try testing.expectEqual(w.* - @intFromBool(w.* > k), now) else try testing.expect(now != silence);
                        w.* = now;
                    }
                },
            }
            try whole(&x);
            for (want, 0..) |w, i| try testing.expectEqual(w, heard(&x, @intCast(i)));
            // All sections together are the clip, either way.
            for ([_]bool{ false, true }) |back| {
                var at: i64 = 0;
                for (0..x.sections(length)) |k| {
                    const s = x.section(k, length, back);
                    try testing.expectEqual(at, s.from);
                    try testing.expectEqual(x.parts[s.part].take, heard(&x, if (back) length - 1 - s.from else s.from));
                    at = s.to;
                }
                try testing.expectEqual(length, at);
            }
        }
    }
    // There is room for so many, and no more.
    var x = of(2);
    const far = 200 * most_parts;
    for (1..most_parts) |i| try testing.expect(try x.split(@intCast(i * 200), far));
    try testing.expectError(error.TooManySections, x.split(100, far));
    try testing.expectError(error.TooManySections, x.put(far - 100, null, 1));
    try x.put(200, 400, 1);
    try testing.expectEqual(most_parts, x.cuts);
    try whole(&x);
}
