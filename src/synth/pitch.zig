//! Finds the note of a sound, for one that somebody drops on an oscillator.
//! It looks for the delay after which the sound comes back to itself, after
//! de Cheveigné and Kawahara's YIN.
const std = @import("std");

/// What it looks between, in cycles per second.
pub const lowest = 30;
pub const highest = 2000;

/// How unlike itself a sound is, `lag` frames later.
fn apart(x: []const f32, lag: usize, width: usize) f64 {
    var sum: f64 = 0;
    for (x[0..width], x[lag..][0..width]) |a, b| sum += @as(f64, a - b) * @as(f64, a - b);
    return sum;
}

/// Between three neighbours, where the lowest point of a curve through them is.
fn between(before: f64, here: f64, after: f64) f64 {
    const bend = before - 2 * here + after;
    return if (bend > 1e-12) std.math.clamp(0.5 * (before - after) / bend, -0.5, 0.5) else 0;
}

/// The length of one cycle in frames from `x` on, or null if there is no pitch.
fn first(x: []const f32, rate: f32) ?f32 {
    const short: usize = @max(2, @as(usize, @intFromFloat(rate / highest)));
    var long: usize = @intFromFloat(rate / lowest);
    // A short sound can only have a short cycle.
    long = @min(long, x.len / 2);
    if (long <= short + 2) return null;
    const width = @min(x.len - long - 1, @max(long, 1024));
    var energy: f64 = 0;
    for (x[0..width]) |v| energy += @as(f64, v) * v;
    if (energy < 1e-7 * @as(f64, @floatFromInt(width))) return null;
    var total: f64 = 0;
    var lag: usize = 1;
    var found: ?usize = null;
    var best: f64 = 0;
    var last: f64 = 0;
    while (lag <= long) : (lag += 1) {
        const here = apart(x, lag, width);
        total += here;
        // Against the mean of all the shorter ones, so that a lag of nothing does not win.
        const share = if (total > 0) here * @as(f64, @floatFromInt(lag)) / total else 1;
        if (found) |at| {
            if (share >= best) return @floatCast(@as(f64, @floatFromInt(at)) + between(last, apart(x, at, width), apart(x, at + 1, width)));
            found = lag;
            last = apart(x, lag - 1, width);
            best = share;
        } else if (lag >= short and share < 0.15) {
            found = lag;
            last = apart(x, lag - 1, width);
            best = share;
        }
    }
    return null;
}

/// The same near a cycle of `about` frames, which takes much less work.
pub fn near(x: []const f32, at: usize, about: f32) f32 {
    const low: usize = @max(2, @as(usize, @intFromFloat(about * 0.82)));
    const high: usize = @max(low + 1, @as(usize, @intFromFloat(@ceil(about * 1.22))));
    if (at >= x.len or x.len - at < high * 2 + 2) return about;
    const part = x[at..];
    const width = @min(part.len - high - 1, @max(high, 512));
    var best = low;
    var least = std.math.inf(f64);
    for (low..high + 1) |lag| {
        const here = apart(part, lag, width);
        if (here < least) {
            least = here;
            best = lag;
        }
    }
    if (best <= low or best >= high) return @floatFromInt(best);
    return @floatCast(@as(f64, @floatFromInt(best)) + between(apart(part, best - 1, width), least, apart(part, best + 1, width)));
}

/// The cycle of a whole sound in frames: what most of a few places in it say.
pub fn find(x: []const f32, rate: f32) ?f32 {
    var loud: usize = 0;
    for (x, 0..) |v, i| {
        if (@abs(v) > @abs(x[loud])) loud = i;
    }
    // Enough for two of the longest cycles and the window between them.
    const room = @min(x.len, @as(usize, @intFromFloat(rate / lowest)) * 3);
    var found: [4]f32 = undefined;
    var n: usize = 0;
    for ([_]usize{ loud, x.len / 4, x.len / 2, 0 }) |place| {
        const at = @min(place, x.len - room);
        if (first(x[at..][0..room], rate)) |p| {
            found[n] = p;
            n += 1;
        }
    }
    if (n == 0) return null;
    std.mem.sort(f32, found[0..n], {}, std.sort.asc(f32));
    return found[n / 2];
}
