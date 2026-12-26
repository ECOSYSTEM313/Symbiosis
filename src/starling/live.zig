//! Follows one voice while it sounds, or somebody who beats on whatever is there. It
//! only knows what has been, so a low note takes longer than a high one: two rounds of
//! its wave have to be there before anybody can tell how high it is.
const std = @import("std");
const tone = @import("tone.zig");
const root = @import("root.zig");
const Live = @This();

/// What it listens for, which decides how low and how high it looks.
pub const Ear = enum {
    anything,
    voice,
    guitar,
    bass,
    whistle,
    /// Kick, snare and hat, from a mouth, a table or a kit.
    beats,
    fn low(e: Ear) f64 {
        return switch (e) {
            .anything, .beats => 40,
            .voice => 75,
            .guitar => 75,
            .bass => 30,
            .whistle => 400,
        };
    }
    fn high(e: Ear) f64 {
        return switch (e) {
            .anything, .beats => 2000,
            .voice => 1100,
            .guitar => 1400,
            .bass => 420,
            .whistle => 3800,
        };
    }
};
pub const Settings = struct {
    ear: Ear = .anything,
    /// Quieter than this is nothing, in decibels below full level.
    floor: f32 = -45,
    /// Seconds that a new pitch has to last before it counts.
    steady: f32 = usual,
};
const usual = 0.018;
/// Of the keys, only one is down at a time.
pub const Event = struct {
    on: bool,
    pitch: u7,
    velocity: u7 = 0,
    drum: bool = false,
    /// So many frames ago that really was.
    late: u32 = 0,
};
/// Rounds of so many frames of the slower sound are looked at.
const room = 1536;
/// From one look to the next, and how much is compared at least, in seconds.
const hop = 0.0027;
const least = 0.008;
const longest = 700;
/// How much a sound has to be like itself to have a pitch, and to keep it.
const clear = 0.86;
const clouded = 0.7;
/// Of the best answer, so much is good enough for a shorter one.
const near_best = 0.82;
/// Semitones from the key that is down until another one is meant.
const hold = 0.62;
/// Levels that are remembered, one for each look.
const past = 12;

rate: f64,
set: Settings = .{},
lower: tone.Lower,
/// The newest frames, twice, so that they always lie in a row.
wide: [2 * tone.Lower.longest]f32 = @splat(0),
wide_at: usize = 0,
wait: usize = 0,
slow: [2 * room]f32 = @splat(0),
slow_at: usize = 0,
left: usize = 0,
/// Takes out what is lower than any voice.
rest: [2]f32 = @splat(0),
/// Of the sound now. The pitch belongs to the key, and is kept when it is let go of.
pitch: f32 = 60,
heard: bool = false,
level: f32 = 0,
bright: f32 = 0,
/// The key that is down.
key: ?u7 = null,
/// Looks since it went down, and those without a pitch since the last one with it.
age: usize = 0,
gone: usize = 0,
/// Another key that may be meant, and for how many looks already.
other: u7 = 0,
times: usize = 0,
levels: [past]f32 = @splat(0),
/// Looks since the sound came up, and since something was hit.
up: usize = 0,
calm: usize = 1000,
/// Something was hit, and in so many looks it is clear what.
hit: usize = 0,
peak: f32 = 0,
/// What is as low as a kick, and how much of all that was.
deep: [2]f32 = @splat(0),
depth: f32 = 0,
whole: f32 = 0,
/// The power of what was hit, before anything was taken away.
raw: f32 = 0,
/// Of a drum that sounds.
drum: ?u7 = null,
out: [3]Event = undefined,

pub fn init(rate: f64) Live {
    return .{ .rate = rate, .lower = .init(tone.factorOf(rate, 11500)) };
}
fn pace(l: *const Live) f64 {
    return l.rate / @as(f64, @floatFromInt(l.lower.factor));
}
/// Frames of the sound from one look to the next.
fn gap(l: *const Live) usize {
    return @max(1, @as(usize, @intFromFloat(@round(l.pace() * hop))));
}
fn looks(l: *const Live, seconds: f32) usize {
    return @intFromFloat(@round(seconds * l.pace() / @as(f64, @floatFromInt(l.gap()))));
}
/// The next frame. What it changes is there until the frame after it.
pub fn push(l: *Live, x: f32) []const Event {
    const y = if (std.math.isFinite(x)) std.math.clamp(x, -16, 16) else 0;
    l.raw += y * y;
    const n = l.lower.length();
    l.wide[l.wide_at] = y;
    l.wide[l.wide_at + n] = y;
    l.wide_at = (l.wide_at + 1) % n;
    l.wait += 1;
    if (l.wait < l.lower.factor) return &.{};
    l.wait = 0;
    var z = l.lower.at(l.wide[l.wide_at..][0..n]);
    const a: f32 = @floatCast(1 - @exp(-2 * std.math.pi * 20 / l.pace()));
    for (&l.rest) |*r| {
        r.* += (z - r.*) * a;
        z -= r.*;
    }
    var low = z;
    const b: f32 = @floatCast(1 - @exp(-2 * std.math.pi * 160 / l.pace()));
    for (&l.deep) |*r| {
        r.* += (low - r.*) * b;
        low = r.*;
    }
    l.depth += low * low;
    l.whole += z * z;
    l.slow[l.slow_at] = z;
    l.slow[l.slow_at + room] = z;
    l.slow_at = (l.slow_at + 1) % room;
    l.left += 1;
    if (l.left < l.gap()) return &.{};
    l.left = 0;
    return l.look();
}
/// Lets go of everything.
pub fn quiet(l: *Live) []const Event {
    var n: usize = 0;
    l.free(&n, 0);
    l.heard = false;
    l.times = 0;
    return l.out[0..n];
}
fn free(l: *Live, n: *usize, late: u32) void {
    for ([_]*?u7{ &l.key, &l.drum }, [_]bool{ false, true }) |k, drum| if (k.*) |p| {
        l.out[n.*] = .{ .on = false, .pitch = p, .drum = drum, .late = late };
        n.* += 1;
        k.* = null;
    };
}
fn press(l: *Live, n: *usize, key: u7, pitch: f32, late: u32) void {
    var most: f32 = 0;
    for (l.levels[past - 4 ..]) |v| most = @max(most, v);
    l.out[n.*] = .{ .on = true, .pitch = key, .velocity = loudness(most), .late = late };
    n.* += 1;
    l.pitch = pitch;
    l.key = key;
    l.age = 0;
    l.gone = 0;
    l.times = 0;
}
/// A voice that fills a quarter of the range is as loud as a key hit with 110.
fn loudness(level: f32) u7 {
    return tone.velocityOf(20 * @log10(@max(1e-6, level) / 0.18));
}
fn framesOf(l: *const Live, slow: f64) u32 {
    return @intFromFloat(@max(0, slow * @as(f64, @floatFromInt(l.lower.factor))) + @as(f64, @floatFromInt(l.lower.reach)));
}
fn look(l: *Live) []const Event {
    const x = l.slow[l.slow_at..][0..room];
    // How loud and how bright it is now.
    // Less than one round of the wave would go up and down with it.
    const round = if (l.heard) 1.05 / tone.hertzOf(l.pitch) else 0;
    const short: usize = @intFromFloat(l.pace() * std.math.clamp(round, 0.006, 0.035));
    const now = x[room - short ..];
    const energy = tone.dot(now, now);
    var steps: f32 = 0;
    for (now, x[room - short - 1 ..][0..short]) |p, q| steps += (p - q) * (p - q);
    l.level = @sqrt(energy / @as(f32, @floatFromInt(short)));
    const center = @sqrt(steps / @max(energy, 1e-12)) * @as(f32, @floatCast(l.pace() / (2 * std.math.pi)));
    const loud = l.level > std.math.pow(f32, 10, l.set.floor / 20);
    if (loud) l.bright += (std.math.clamp(@log2(@max(1, center) / 100) / 5.5, 0, 1) - l.bright) * 0.3;
    std.mem.copyForwards(f32, l.levels[0 .. past - 1], l.levels[1..]);
    l.levels[past - 1] = l.level;
    if (loud) l.up +|= 1 else l.up = 0;
    l.age +|= 1;
    l.calm +|= 1;
    if (l.set.ear == .beats) return l.beat(loud);
    var n: usize = 0;
    if (l.drum != null) l.free(&n, 0);
    const like, const lag = if (loud) l.compare(x) else .{ 0, 0 };
    l.heard = like >= @as(f32, if (l.key == null) clear else clouded);
    if (!l.heard) {
        l.times = 0;
        l.gone += 1;
        // A short gap is a consonant or a finger on its way.
        const over = if (loud) l.looks(0.04) else l.looks(0.012);
        if (l.key != null and l.gone > over) l.free(&n, l.framesOf(@floatFromInt(l.gone * l.gap())));
        return l.out[0..n];
    }
    l.gone = 0;
    const pitch: f32 = @floatCast(tone.pitchOf(l.pace() / lag));
    const near: u7 = @intFromFloat(std.math.clamp(@round(pitch), 0, 127));
    l.times = if (near == l.other) l.times + 1 else 1;
    l.other = near;
    const window = @max(lag, l.pace() * least) + lag;
    const wants = l.looks(l.set.steady);
    if (l.key) |k| {
        const off = pitch - @as(f32, @floatFromInt(k));
        if (@abs(off) <= 1) l.pitch = pitch;
        // An octave is more often a mistake than a leap.
        const long = if (near % 12 == k % 12) 2 * wants + 2 else wants + 1;
        if (near != k and @abs(off) > hold and l.times >= long) {
            const late = l.framesOf(0.8 * window + @as(f64, @floatFromInt((l.times - 1) * l.gap())));
            l.free(&n, late);
            l.press(&n, near, pitch, late);
        } else if (near == k and l.struck()) {
            const late = l.framesOf(@floatFromInt(2 * l.gap()));
            l.free(&n, late);
            l.press(&n, near, pitch, late);
        }
        return l.out[0..n];
    }
    if (l.times < @max(2, wants)) return l.out[0..n];
    // It began when the sound came up, unless there was some without a pitch before.
    const since = @as(f64, @floatFromInt(l.up * l.gap()));
    l.press(&n, near, pitch, l.framesOf(@min(since, window + @as(f64, @floatFromInt(l.times * l.gap())))));
    return l.out[0..n];
}
/// Whether the same key was struck again: the sound was going down and has jumped up.
fn struck(l: *const Live) bool {
    if (l.age < l.looks(0.07)) return false;
    var before = std.math.inf(f32);
    for (l.levels[past - 6 .. past - 2]) |v| before = @min(before, v);
    return l.level > 1.9 * before and l.level >= l.levels[past - 2] * 0.98;
}
/// How much the newest sound is like what was shortly before it, and the frames in
/// between: the shortest way that is nearly as good as the best.
fn compare(l: *const Live, x: *const [room]f32) struct { f32, f64 } {
    const speed = l.pace();
    const base: usize = @intFromFloat(speed * least);
    const first: usize = @max(2, @as(usize, @intFromFloat(@floor(speed / l.set.ear.high()))));
    const last: usize = @min(longest, @as(usize, @intFromFloat(@ceil(speed / l.set.ear.low()))));
    var sums: [2 * longest + 8]f32 = undefined;
    // Powers from the end backwards.
    sums[0] = 0;
    const most = 2 * (last + 1) + 1;
    for (sums[1..most], 0..) |*s, i| s.* = sums[i] + x[room - 1 - i] * x[room - 1 - i];
    var likes: [longest + 2]f32 = undefined;
    var best: f32 = 0;
    for (first - 1..last + 2) |lag| {
        const wide = @min(@max(base, lag), most - 1 - lag);
        const a = x[room - wide ..];
        const b = x[room - wide - lag ..][0..wide];
        const both = sums[wide] + sums[wide + lag] - sums[lag];
        likes[lag] = if (both < 1e-9) 0 else 2 * tone.dot(a, b) / both;
        if (lag >= first and lag <= last) best = @max(best, likes[lag]);
    }
    if (best < clouded) return .{ 0, 0 };
    // A short wave has its tops between two frames.
    for (first..last + 1) |lag| if (likes[lag] >= likes[lag - 1] and likes[lag] > likes[lag + 1]) {
        best = @max(best, tone.top(likes[lag - 1], likes[lag], likes[lag + 1])[1]);
    };
    for (first..last + 1) |lag| {
        if (likes[lag] < likes[lag - 1] or likes[lag] <= likes[lag + 1]) continue;
        const at, const high = tone.top(likes[lag - 1], likes[lag], likes[lag + 1]);
        if (high < best * near_best) continue;
        var way = @as(f64, @floatFromInt(lag)) + at;
        // A short way is measured over several of them, one more each time.
        var k: usize = 2;
        while (k <= 6 and @as(f64, @floatFromInt(k)) * way + 2 < @as(f64, @floatFromInt(last))) : (k += 1) {
            const goal: usize = @intFromFloat(@round(@as(f64, @floatFromInt(k)) * way));
            var g = goal;
            for (goal - 1..goal + 2) |c| if (likes[c] > likes[g]) {
                g = c;
            };
            if (likes[g] < best * 0.85 or likes[g] < likes[g - 1] or likes[g] < likes[g + 1]) break;
            const more, _ = tone.top(likes[g - 1], likes[g], likes[g + 1]);
            way = (@as(f64, @floatFromInt(g)) + more) / @as(f64, @floatFromInt(k));
        }
        return .{ @min(1, high), way };
    }
    return .{ 0, 0 };
}
/// What was hit is told by how high its sound is while it is loudest.
fn beat(l: *Live, loud: bool) []const Event {
    var n: usize = 0;
    if (l.key != null or l.drum != null and l.calm > l.looks(0.06)) l.free(&n, 0);
    l.heard = l.hit > 0 or l.drum != null;
    if (l.hit > 0) {
        l.hit -= 1;
        l.peak = @max(l.peak, l.level);
        if (l.hit > 0) return l.out[0..n];
        // A snare has a body, however bright it is. A hat has none.
        const body = l.whole * @as(f32, @floatFromInt(l.lower.factor)) / @max(1e-12, l.raw);
        const key: u7 = if (l.depth > 0.25 * l.whole) root.kick else if (body > 0.33) root.snare else root.closed_hat;
        if (l.drum != null) l.free(&n, 0);
        l.out[n] = .{ .on = true, .pitch = key, .velocity = loudness(l.peak), .drum = true, .late = l.framesOf(@floatFromInt(5 * l.gap())) };
        n += 1;
        l.drum = key;
        l.calm = 0;
        return l.out[0..n];
    }
    var before = std.math.inf(f32);
    for (l.levels[past - 5 .. past - 1]) |v| before = @min(before, v);
    // A drum that rings goes up and down too.
    const again = l.calm > l.looks(0.05) and (l.calm > l.looks(0.12) or l.level > 0.6 * l.peak);
    if (loud and again and l.level > 2 * before) {
        l.hit = 4;
        l.depth = 0;
        l.whole = 0;
        l.peak = l.level;
        l.raw = 0;
    }
    return l.out[0..n];
}
