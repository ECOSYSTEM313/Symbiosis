//! One voice in a whole sound. Every five milliseconds the sound is compared with
//! itself a little later. Where it is most alike, one round of the wave has passed.
//! Several answers are possible each time, and the way through them that jumps the
//! least wins. The same idea then puts the line on the keys.
//!
//! The first half follows Paul Boersma, "Accurate short-term analysis of the
//! fundamental frequency" (1993), with the measure of likeness from Philip McLeod and
//! Geoff Wyvill, "A smarter way to find pitch" (2005).
const std = @import("std");
const root = @import("root.zig");
const tone = @import("tone.zig");
const Note = root.Note;
const Point = root.Point;
const alloc_t = std.mem.Allocator;

/// Seconds between two looks.
pub const hop = 0.005;
/// What is listened for.
const Range = struct {
    /// The pitches that it can have, in hertz.
    lowest: f64,
    highest: f64,
    /// At least so many seconds are compared.
    least: f64,
    /// What it costs to be an octave lower.
    octave: f32,
    /// So many times the power within fifteen milliseconds is another strike. In a room a
    /// melody beats against its own echo, and a bass hardly does.
    strike: f32,
};
const voice = Range{ .lowest = 30, .highest = 2200, .least = 0.010, .octave = 0.047, .strike = 3 };
/// A bass goes deeper and never high, and its waves are long, so more of it is
/// compared.
const deep = Range{ .lowest = 27, .highest = 500, .least = 0.020, .octave = 0.02, .strike = 2 };
const choices = 9;
/// What it costs to find nothing, to jump by an octave, and to begin or to end.
const nothing = 0.56;
const jump = 0.7;
const change = 0.3;

const Choice = struct {
    pitch: f32 = 0,
    like: f32 = 0,
    /// Two rounds of a wave are as alike as one, so the shorter way has to win.
    fn worth(c: Choice, octave: f32) f32 {
        return c.like - octave * (100 - c.pitch) / 12;
    }
};
/// What there is at one moment. Without a pitch it is zero.
pub const Moment = struct { pitch: f32 = 0, like: f32 = 0, power: f32 = 0 };

pub fn hear(alloc: alloc_t, sound: []const root.Frame, rate: f64, watch: *root.Watch) !root.Found {
    return listen(alloc, sound, rate, voice, watch);
}
/// The same for a bass line. Where one note slides into the next, the first lasts
/// into it, so that an instrument with one voice slides as well.
pub fn hearBass(alloc: alloc_t, sound: []const root.Frame, rate: f64, watch: *root.Watch) !root.Found {
    const found = try listen(alloc, sound, rate, deep, watch);
    if (found.notes.len > 1) for (found.notes[0 .. found.notes.len - 1], found.notes[1..]) |*a, b| {
        if (a.pitch != b.pitch and slides(found.line, a.*, b)) a.end = b.start + overlap;
    };
    return found;
}
/// So long one note of a slide lasts into the next one.
const overlap = 0.03;
/// Whether the voice was between the two keys for a while, and did not only step.
fn slides(line: []const Point, a: Note, b: Note) bool {
    if (b.start - a.end > 0.012) return false;
    const low: f32 = @floatFromInt(@min(a.pitch, b.pitch));
    const high: f32 = @floatFromInt(@max(a.pitch, b.pitch));
    var between: usize = 0;
    for (line) |p| {
        if (p.at < b.start - 0.04 or p.at > b.start + 0.04) continue;
        between += @intFromBool(p.pitch > low + 0.3 and p.pitch < high - 0.3);
    }
    return between >= 4;
}
/// The pitch every `hop` seconds, for whoever wants the voice itself and not its notes.
pub fn trail(alloc: alloc_t, sound: []const root.Frame, rate: f64, watch: *root.Watch) ![]Moment {
    const factor = tone.factorOf(rate, 11000);
    const x = try tone.single(alloc, sound, factor);
    defer alloc.free(x);
    const slow = rate / @as(f64, @floatFromInt(factor));
    steady(x, slow);
    return follow(alloc, x, slow, voice, watch);
}
fn listen(alloc: alloc_t, sound: []const root.Frame, rate: f64, range: Range, watch: *root.Watch) !root.Found {
    const factor = tone.factorOf(rate, 11000);
    const x = try tone.single(alloc, sound, factor);
    defer alloc.free(x);
    const slow = rate / @as(f64, @floatFromInt(factor));
    steady(x, slow);
    const moments = try follow(alloc, x, slow, range, watch);
    defer alloc.free(moments);
    return segment(alloc, moments, x, slow, range.strike);
}
/// Takes out what is slower than any voice.
fn steady(x: []f32, rate: f64) void {
    const a: f32 = @floatCast(@exp(-2 * std.math.pi * 25 / rate));
    var low: f32 = if (x.len > 0) x[0] else 0;
    for (0..2) |_| for (x) |*y| {
        low = y.* + (low - y.*) * a;
        y.* -= low;
    };
}

/// The pitch at every moment.
fn follow(alloc: alloc_t, x: []const f32, rate: f64, range: Range, watch: *root.Watch) ![]Moment {
    const count: usize = @intFromFloat(@as(f64, @floatFromInt(x.len)) / (rate * hop));
    const out = try alloc.alloc(Moment, count);
    errdefer alloc.free(out);
    @memset(out, .{});
    // Powers added up, so that any part of the sound costs nothing.
    const sums = try alloc.alloc(f64, x.len + 1);
    defer alloc.free(sums);
    sums[0] = 0;
    for (x, sums[1..], sums[0..x.len]) |v, *s, b| s.* = b + @as(f64, v) * v;
    const found = try alloc.alloc([choices]Choice, count);
    defer alloc.free(found);
    const base: usize = @intFromFloat(rate * range.least);
    const first: usize = @intFromFloat(@floor(rate / range.highest));
    const last: usize = @intFromFloat(@ceil(rate / range.lowest));
    const like = try alloc.alloc(f32, last + 2);
    defer alloc.free(like);
    var loudest: f64 = 0;
    for (out, 0..) |*m, i| {
        const c = middle(i, rate);
        const half: usize = base;
        const from = c -| half;
        const to = @min(x.len, c + half);
        m.power = @floatCast((sums[to] - sums[from]) / @as(f64, @floatFromInt(@max(1, to - from))));
        loudest = @max(loudest, m.power);
    }
    for (found, 0..) |*f, i| {
        if (i % 64 == 0) try watch.pass(i, count);
        f.* = @splat(.{});
        if (out[i].power < loudest * 1e-6 or out[i].power < 1e-9) continue;
        look(x, sums, middle(i, rate), first, last, base, like);
        choose(like, first, last, rate, range.octave, f);
    }
    // The best way through all of it.
    const none = choices;
    const back = try alloc.alloc([choices + 1]u8, count);
    defer alloc.free(back);
    var score: [choices + 1]f32 = @splat(0);
    for (found, out, back, 0..) |*f, *m, *b, i| {
        var new: [choices + 1]f32 = undefined;
        const quiet: f32 = @floatCast(std.math.clamp((-tone.decibels(m.power / @max(loudest, 1e-14)) - 32) / 12, 0, 1));
        for (&new, 0..) |*n, k| {
            const own: f32 = if (k == none) nothing + quiet * 0.4 else if (f[k].pitch == 0) -1000 else f[k].worth(range.octave);
            var best: f32 = -std.math.inf(f32);
            for (score, 0..) |s, j| {
                const cost: f32 = if (i == 0 or k == none and j == none) 0 else if (k == none or j == none) change else jump * @abs(f[k].pitch - found[i - 1][j].pitch) / 12;
                if (s - cost > best) {
                    best = s - cost;
                    b[k] = @intCast(j);
                }
            }
            n.* = best + own;
        }
        score = new;
    }
    var k: usize = std.mem.findMax(f32, &score);
    var i = count;
    while (i > 0) {
        i -= 1;
        if (k != none) {
            out[i].pitch = found[i][k].pitch;
            out[i].like = found[i][k].like;
        }
        k = back[i][k];
    }
    return out;
}
fn middle(i: usize, rate: f64) usize {
    return @intFromFloat(@as(f64, @floatFromInt(i)) * hop * rate);
}
/// How much the sound around a place is like itself so many frames later, from -1 to
/// 1. The longer the way, the more of it is compared.
fn look(x: []const f32, sums: []const f64, c: usize, first: usize, last: usize, base: usize, out: []f32) void {
    for (first - 1..last + 2) |lag| {
        const wide = @max(base, lag);
        const all = wide + lag;
        if (c < all / 2 or c - all / 2 + all > x.len) {
            out[lag] = 0;
            continue;
        }
        const a = c - all / 2;
        const both = sums[a + wide] - sums[a] + sums[a + lag + wide] - sums[a + lag];
        out[lag] = if (both < 1e-9) 0 else @floatCast(2 * tone.dot(x[a..][0..wide], x[a + lag ..][0..wide]) / both);
    }
}
/// The tops of that.
fn choose(like: []const f32, first: usize, last: usize, rate: f64, octave: f32, out: *[choices]Choice) void {
    var n: usize = 0;
    var best: f32 = 0;
    for (first..last + 1) |k| best = @max(best, like[k]);
    for (first..last + 1) |k| {
        if (like[k] < 0.35 or like[k] < best * 0.6 or like[k] < like[k - 1] or like[k] <= like[k + 1]) continue;
        var at, const high = tone.top(like[k - 1], like[k], like[k + 1]);
        at += @floatFromInt(k);
        // A short way is measured over several of them.
        const times = @min(last / k, 80 / k);
        if (times > 1) {
            var goal: usize = @intFromFloat(@round(at * @as(f32, @floatFromInt(times))));
            if (goal + 1 <= last) {
                while (goal + 1 < last and like[goal + 1] > like[goal]) goal += 1;
                while (goal > first and like[goal - 1] > like[goal]) goal -= 1;
                const more, _ = tone.top(like[goal - 1], like[goal], like[goal + 1]);
                const y = (@as(f32, @floatFromInt(goal)) + more) / @as(f32, @floatFromInt(times));
                if (@abs(y - at) < 0.5) at = y;
            }
        }
        const c = Choice{ .pitch = @floatCast(tone.pitchOf(rate / at)), .like = @min(1, high) };
        if (n < choices) {
            out[n] = c;
            n += 1;
            continue;
        }
        var worst: usize = 0;
        for (out, 0..) |y, i| if (y.worth(octave) < out[worst].worth(octave)) {
            worst = i;
        };
        if (c.worth(octave) > out[worst].worth(octave)) out[worst] = c;
    }
}

/// How far the voice is above or below the keys, on the whole.
fn tuningOf(moments: []const Moment) f32 {
    var x: f64 = 0;
    var y: f64 = 0;
    for (moments) |m| if (m.pitch > 0) {
        const a = 2 * std.math.pi * @as(f64, m.pitch);
        const w = @sqrt(@as(f64, m.power)) * m.like;
        x += w * @cos(a);
        y += w * @sin(a);
    };
    return if (x == 0 and y == 0) 0 else @floatCast(std.math.atan2(y, x) / (2 * std.math.pi));
}
/// What it costs to go to another key, in semitones times moments.
const step = 7.0;
const keys = 128;
fn segment(alloc: alloc_t, moments: []const Moment, x: []const f32, rate: f64, strike: f32) !root.Found {
    const tuning = tuningOf(moments);
    var notes: std.ArrayList(Note) = .empty;
    errdefer notes.deinit(alloc);
    var line: std.ArrayList(Point) = .empty;
    errdefer line.deinit(alloc);
    const on = try alloc.alloc(u8, moments.len);
    defer alloc.free(on);
    const back = try alloc.alloc([keys]u8, moments.len);
    defer alloc.free(back);
    var loudest: f64 = 0;
    for (moments) |m| if (m.pitch > 0) {
        loudest = @max(loudest, m.power);
    };
    var i: usize = 0;
    while (i < moments.len) {
        if (moments[i].pitch == 0) {
            i += 1;
            continue;
        }
        // As long as nothing is missing for more than a moment.
        var end = i;
        var k = i;
        while (k < moments.len and k < end + 3) : (k += 1) if (moments[k].pitch > 0) {
            end = k + 1;
        };
        try press(alloc, moments, i, end, tuning, on, back);
        try cut(alloc, moments, i, end, on, x, rate, loudest, strike, &notes);
        for (moments[i..end], i..) |m, j| if (m.pitch > 0) {
            try line.append(alloc, .{ .at = @as(f64, @floatFromInt(j)) * hop, .pitch = m.pitch - tuning });
        };
        i = end;
    }
    const own = try notes.toOwnedSlice(alloc);
    errdefer alloc.free(own);
    return .{ .notes = own, .line = try line.toOwnedSlice(alloc), .tuning = tuning };
}
/// Which key is down at each moment, so that few of them change and none is far from
/// the line.
fn press(alloc: alloc_t, moments: []const Moment, from: usize, to: usize, tuning: f32, on: []u8, back: [][keys]u8) !void {
    _ = alloc;
    var cost: [keys]f32 = @splat(0);
    for (from..to) |i| {
        const cheapest: u8 = @intCast(std.mem.findMin(f32, &cost));
        const other = cost[cheapest] + if (i == from) @as(f32, 0) else step;
        const p = moments[i].pitch - tuning;
        for (&cost, &back[i], 0..) |*c, *b, key| {
            b.* = @intCast(key);
            if (other < c.*) {
                c.* = other;
                b.* = cheapest;
            }
            if (moments[i].pitch > 0) c.* += @min(1.5, @abs(p - @as(f32, @floatFromInt(key))));
        }
    }
    var key: u8 = @intCast(std.mem.findMin(f32, &cost));
    var i = to;
    while (i > from) {
        i -= 1;
        on[i] = key;
        key = back[i][key];
    }
}
/// The notes of one run. The same key can be struck again while it sounds.
fn cut(alloc: alloc_t, moments: []const Moment, from: usize, to: usize, on: []const u8, x: []const f32, rate: f64, loudest: f64, strike: f32, notes: *std.ArrayList(Note)) !void {
    var a = from;
    while (a < to) {
        var b = a + 1;
        while (b < to and on[b] == on[a] and !struck(moments, a, b, strike)) b += 1;
        defer a = b;
        var power: f64 = 0;
        var like: f64 = 0;
        var n: f64 = 0;
        for (moments[a..b], 0..) |m, k| {
            if (k < 20) power = @max(power, m.power);
            if (m.pitch == 0) continue;
            like += m.like;
            n += 1;
        }
        const long = @as(f64, @floatFromInt(b - a)) * hop;
        if (n == 0 or long < 0.03) continue;
        like /= n;
        const under = -tone.decibels(power / loudest);
        const sure = std.math.clamp((like - 0.55) / 0.4, 0, 1) * std.math.clamp(long / 0.09, 0, 1) * std.math.clamp((48 - under) / 24, 0, 1);
        const begins = if (a == from) rise(x, rate, @as(f64, @floatFromInt(a)) * hop) else @as(f64, @floatFromInt(a)) * hop;
        try notes.append(alloc, .{ .start = begins, .end = @as(f64, @floatFromInt(b)) * hop, .pitch = @intCast(on[a]), .velocity = tone.velocityOf(-under), .sure = @floatCast(sure) });
    }
}
/// Whether the sound jumps up here, and not only as voices do that beat against each
/// other.
fn struck(moments: []const Moment, a: usize, i: usize, strike: f32) bool {
    if (i < a + 10 or i + 3 >= moments.len) return false;
    var before: f32 = std.math.inf(f32);
    for (moments[i - 4 .. i + 1]) |m| before = @min(before, m.power);
    const now = moments[i + 3].power;
    return now > before * strike and moments[i + 1].power > moments[i].power * 1.15;
}
/// Of the way up to its loudest moment, where a note begins.
const begun = 0.1;
/// Where the sound begins to grow around a time. One round of the wave has to be there
/// before it has a pitch, so the note began a little earlier.
fn rise(x: []const f32, rate: f64, at: f64) f64 {
    const part: usize = @intFromFloat(rate * 0.006);
    const from: usize = @intFromFloat(@max(0, (at - 0.06) * rate));
    const to = @min(x.len, @as(usize, @intFromFloat((at + 0.03) * rate)));
    if (from + 3 * part >= to) return at;
    var levels: [64]f32 = undefined;
    var n: usize = 0;
    const hop_of = (to - from - part) / (levels.len - 1);
    while (n < levels.len) : (n += 1) {
        const y = x[from + n * hop_of ..][0..part];
        levels[n] = @sqrt(tone.dot(y, y));
    }
    // What is before may be the end of another note, so only what grows into this one
    // counts.
    const now = @min(levels.len - 1, (@as(usize, @intFromFloat(at * rate)) -| from) / hop_of);
    const high = now + std.mem.findMax(f32, levels[now..]);
    const low = std.mem.findMin(f32, levels[0 .. high + 1]);
    const line = levels[low] + (levels[high] - levels[low]) * begun;
    var k = high;
    while (k > low and levels[k - 1] > line) k -= 1;
    return @as(f64, @floatFromInt(from + k * hop_of + part / 2)) / rate;
}
