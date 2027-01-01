//! Takes one voice apart into its tone and its air. The tone is a set of partials that
//! all follow the pitch, and the air is whatever is left: breath, bow, pick and room.
//! Both together are the sound as it was, exactly. Each can be changed by itself.
//!
//! The idea is that of Xavier Serra and Julius Smith, "Spectral Modeling Synthesis"
//! (1990). Here the pitch comes first, from the ear for melodies, and each partial is
//! what stays still when the sound is turned back by its share of the phase. So a
//! vibrato does not smear it.
const std = @import("std");
const root = @import("root.zig");
const tone = @import("tone.zig");
const Melody = @import("melody.zig");
const Frame = root.Frame;
const Alloc = std.mem.Allocator;
const Partials = @This();

const lanes = 8;
const V = @Vector(lanes, f32);
/// Frames from one measurement to the next.
const hop = 32 * lanes;
/// Rounds of the wave that are looked at together. No partial leaks into
/// the next one, and the more there are, the less of the air counts as tone.
const rounds = 6.0;
pub const most = 240;

alloc: Alloc,
rate: f64,
frames: usize,
/// At each measurement, in hertz. It goes on where there is no voice.
hz: []f32,
on: []bool,
/// How many partials there is room for.
many: usize,
/// Left and right, for each measurement and each partial, with their phases.
parts: [2][][2]f32,

pub const Change = struct {
    /// The tone goes up or down.
    semitones: f32 = 0,
    /// Whether the mouth or the body stays as large as it is when the pitch changes.
    body: bool = true,
    /// How loud each of the two is, where 1 is as before.
    tone: f32 = 1,
    air: f32 = 1,
};

pub fn deinit(p: *Partials) void {
    p.alloc.free(p.hz);
    p.alloc.free(p.on);
    for (p.parts) |x| p.alloc.free(x);
}
pub fn of(alloc: Alloc, sound: []const Frame, rate: f64, watch: *root.Watch) !Partials {
    const count = sound.len / hop + 2;
    const hz = try alloc.alloc(f32, count);
    errdefer alloc.free(hz);
    const on = try alloc.alloc(bool, count);
    errdefer alloc.free(on);
    try pitches(alloc, sound, rate, hz, on, watch);

    const long = sound.len;
    const work = try alloc.alloc(f32, 4 * long);
    defer alloc.free(work);
    const cos = work[0..long];
    const sin = work[long..][0..long];
    const sides = [2][]f32{ work[2 * long ..][0..long], work[3 * long ..][0..long] };
    for (sound, sides[0], sides[1]) |x, *l, *r| {
        l.* = if (std.math.isFinite(x[0])) x[0] else 0;
        r.* = if (std.math.isFinite(x[1])) x[1] else 0;
    }
    // The first partials turn a little if the pitch was not quite right.
    for (0..2) |_| {
        turn(hz, rate, 1, cos, sin);
        try correct(alloc, sides, cos, sin, hz, on, rate);
    }
    turn(hz, rate, 1, cos, sin);

    var lowest: f32 = @floatCast(rate);
    for (hz, on) |f, yes| if (yes) {
        lowest = @min(lowest, f);
    };
    const many: usize = @max(1, @min(most, @as(usize, @intFromFloat(rate * 0.46 / lowest))));
    var parts: [2][][2]f32 = undefined;
    parts[0] = try alloc.alloc([2]f32, many * count);
    errdefer alloc.free(parts[0]);
    parts[1] = try alloc.alloc([2]f32, many * count);
    errdefer alloc.free(parts[1]);
    for (0..count) |i| {
        if (i % 64 == 0) try watch.pass(i, count);
        for (sides, parts) |x, to| {
            const row = to[i * many ..][0..many];
            @memset(row, .{ 0, 0 });
            if (on[i]) look(x, cos, sin, i * hop, hz[i], rate, row[0..@min(many, room(hz[i], rate))]);
        }
    }
    return .{ .alloc = alloc, .rate = rate, .frames = sound.len, .hz = hz, .on = on, .many = many, .parts = parts };
}
/// How many partials fit below half the rate.
fn room(hz: f32, rate: f64) usize {
    return @intFromFloat(rate * 0.46 / hz);
}
fn pitches(alloc: Alloc, sound: []const Frame, rate: f64, hz: []f32, on: []bool, watch: *root.Watch) !void {
    const moments = try Melody.trail(alloc, sound, rate, watch);
    defer alloc.free(moments);
    var last: f32 = 0;
    for (hz, on, 0..) |*f, *yes, i| {
        const at = @as(f64, @floatFromInt(i * hop)) / rate / Melody.hop;
        const k: usize = @intFromFloat(at);
        const share: f32 = @floatCast(at - @floor(at));
        yes.* = k < moments.len and moments[k].pitch > 0;
        if (yes.*) {
            const a = moments[k].pitch;
            const b = if (k + 1 < moments.len and moments[k + 1].pitch > 0) moments[k + 1].pitch else a;
            // A jump is no slide.
            last = @floatCast(tone.hertzOf(if (@abs(a - b) > 1) a else a + (b - a) * share));
        }
        f.* = last;
    }
    // Before the first note the pitch of that one counts.
    var next: f32 = 110;
    var i = hz.len;
    while (i > 0) {
        i -= 1;
        if (hz[i] > 0) next = hz[i] else hz[i] = next;
    }
}
/// The phase of the pitch at every frame, as a cosine and a sine.
fn turn(hz: []const f32, rate: f64, ratio: f64, cos: []f32, sin: []f32) void {
    var phase: f64 = 0;
    for (cos, sin, 0..) |*c, *s, i| {
        c.* = @floatCast(@cos(std.math.tau * phase));
        s.* = @floatCast(@sin(std.math.tau * phase));
        const share = @as(f64, @floatFromInt(i % hop)) / hop;
        const a: f64 = hz[i / hop];
        const f = a + (hz[i / hop + 1] - a) * share;
        phase += f * ratio / rate;
        phase -= @floor(phase);
    }
}
/// The partials around a place.
fn look(x: []const f32, cos: []const f32, sin: []const f32, middle: usize, hz: f32, rate: f64, out: [][2]f32) void {
    const longest = 1024 * lanes;
    var re: [longest]f32 = undefined;
    var im: [longest]f32 = undefined;
    const half: usize = @intFromFloat(@min(longest / 2 - 1, @max(16, @round(rounds / 2 * rate / hz))));
    const from = middle -| half;
    const to = @min(x.len, middle + half);
    if (from >= to) return;
    const n = to - from;
    const full = std.mem.alignForward(usize, n, lanes);
    @memset(re[n..full], 0);
    @memset(im[0..full], 0);
    var sum: f32 = 0;
    // A step on the circle for the window.
    const step = std.math.pi / @as(f64, @floatFromInt(half));
    const by = [2]f64{ @cos(step), @sin(step) };
    const first = step * (@as(f64, @floatFromInt(from)) - @as(f64, @floatFromInt(middle)));
    var at = [2]f64{ @cos(first), @sin(first) };
    for (re[0..n], x[from..to]) |*r, v| {
        const w: f32 = @floatCast(0.5 + 0.5 * at[0]);
        r.* = v * w;
        sum += w;
        at = .{ at[0] * by[0] - at[1] * by[1], at[0] * by[1] + at[1] * by[0] };
    }
    if (sum <= 0) return;
    for (out) |*o| {
        var a: V = @splat(0);
        var b: V = @splat(0);
        var i: usize = 0;
        while (i < full) : (i += lanes) {
            const c = part(cos, from + i);
            const s = part(sin, from + i);
            const r: V = re[i..][0..lanes].*;
            const m: V = im[i..][0..lanes].*;
            const y = r * c + m * s;
            const z = m * c - r * s;
            re[i..][0..lanes].* = y;
            im[i..][0..lanes].* = z;
            a += y;
            b += z;
        }
        o.* = .{ 2 * @reduce(.Add, a) / sum, 2 * @reduce(.Add, b) / sum };
    }
}
/// Eight values, with nothing after the end.
fn part(x: []const f32, at: usize) V {
    if (at + lanes <= x.len) return x[at..][0..lanes].*;
    var a: [lanes]f32 = @splat(0);
    if (at < x.len) @memcpy(a[0 .. x.len - at], x[at..]);
    return a;
}
fn correct(alloc: Alloc, sides: [2][]f32, cos: []const f32, sin: []const f32, hz: []f32, on: []const bool, rate: f64) !void {
    const off = try alloc.alloc(f32, hz.len);
    defer alloc.free(off);
    @memset(off, 0);
    var before: [2][4][2]f32 = @splat(@splat(.{ 0, 0 }));
    for (0..hz.len) |i| {
        var now: [2][4][2]f32 = @splat(@splat(.{ 0, 0 }));
        if (on[i]) for (sides, &now) |x, *row| look(x, cos, sin, i * hop, hz[i], rate, row[0..@min(4, room(hz[i], rate))]);
        var top: f64 = 0;
        var under: f64 = 0;
        for (before, now) |was, is| for (was, is, 1..) |a, b, k| {
            const re: f64 = a[0] * b[0] + a[1] * b[1];
            const im: f64 = a[0] * b[1] - a[1] * b[0];
            const w = @sqrt(re * re + im * im);
            const h: f64 = @floatFromInt(k);
            top += w * h * std.math.atan2(im, re);
            under += w * h * h;
        };
        // The turn between two measurements belongs to both.
        if (i > 0 and on[i] and on[i - 1] and under > 1e-15) off[i] = @floatCast(top / under * rate / (std.math.tau * hop));
        before = now;
    }
    for (hz, 0..) |*f, i| {
        const after = if (i + 1 < off.len) off[i + 1] else off[i];
        const more = (off[i] + after) / 2;
        f.* += std.math.clamp(more, -0.03 * f.*, 0.03 * f.*);
    }
}

/// The tone alone, added to `out`, so many times as loud.
fn sing(p: *const Partials, cos: []const f32, sin: []const f32, change: Change, gain: f32, out: []Frame) void {
    const ratio = std.math.pow(f32, 2, change.semitones / 12);
    var i: usize = 0;
    while (i * hop < p.frames) : (i += 1) {
        const from = i * hop;
        const n = @min(hop, p.frames - from);
        if (!p.on[i] and !p.on[i + 1]) continue;
        const limit: f32 = @floatCast(p.rate * 0.46);
        var re: [hop]f32 = undefined;
        var im: [hop]f32 = undefined;
        @memcpy(re[0..n], cos[from..][0..n]);
        @memcpy(im[0..n], sin[from..][0..n]);
        @memset(re[n..], 0);
        @memset(im[n..], 0);
        const c0 = re;
        const s0 = im;
        var sums: [2][hop]f32 = @splat(@splat(0));
        var body: [2][2]f32 = @splat(.{ 0, 0 });
        if (change.body and change.semitones != 0) {
            for (p.parts, &body) |all, *weights| {
                for (weights, i..) |*w, index| w.* = envelopeWeight(all[index * p.many ..][0..p.many]);
            }
        }
        const highest = @max(p.hz[i], p.hz[i + 1]) * ratio;
        for (0..p.many) |k| {
            if (@as(f32, @floatFromInt(k + 1)) * highest > limit) break;
            for (p.parts, &sums, body) |all, *sum, weights| {
                const a = shaped(all[i * p.many ..][0..p.many], k, weights[0], ratio);
                const b = shaped(all[(i + 1) * p.many ..][0..p.many], k, weights[1], ratio);
                var share: V = std.simd.iota(f32, lanes) / @as(V, @splat(hop));
                var j: usize = 0;
                while (j < hop) : (j += lanes) {
                    const r: V = re[j..][0..lanes].*;
                    const m: V = im[j..][0..lanes].*;
                    const x = @as(V, @splat(a[0])) + @as(V, @splat(b[0] - a[0])) * share;
                    const y = @as(V, @splat(a[1])) + @as(V, @splat(b[1] - a[1])) * share;
                    sum[j..][0..lanes].* = @as(V, sum[j..][0..lanes].*) + x * r - y * m;
                    share += @splat(@as(f32, lanes) / hop);
                }
            }
            var j: usize = 0;
            while (j < hop) : (j += lanes) {
                const r: V = re[j..][0..lanes].*;
                const m: V = im[j..][0..lanes].*;
                const c: V = c0[j..][0..lanes].*;
                const s: V = s0[j..][0..lanes].*;
                re[j..][0..lanes].* = r * c - m * s;
                im[j..][0..lanes].* = r * s + m * c;
            }
        }
        for (out[from..][0..n], sums[0][0..n], sums[1][0..n]) |*o, l, r| o.* += Frame{ l, r } * @as(Frame, @splat(gain));
    }
}
/// A single sinusoid or a set of odd harmonics gives no continuous envelope
/// to interpolate. A missing neighbour would pull a shifted tone into silence.
/// Blend in the envelope as adjacent partials share more of the total power.
fn envelopeWeight(row: []const [2]f32) f32 {
    var total: f32 = 0;
    var shared: f32 = 0;
    var previous: f32 = 0;
    for (row) |x| {
        const energy = x[0] * x[0] + x[1] * x[1];
        total += energy;
        shared += @min(previous, energy);
        previous = energy;
    }
    // Use the full curve once a tenth of the energy has a neighbour.
    return @min(1, 10 * shared / @max(total, 1e-14));
}

/// A partial as it is, or as loud as the body makes it at its new pitch.
fn shaped(row: []const [2]f32, k: usize, weight: f32, ratio: f32) [2]f32 {
    const own = row[k];
    if (weight == 0) return own;
    const size = @sqrt(own[0] * own[0] + own[1] * own[1]);
    if (size < 1e-9) return .{ 0, 0 };
    const at = @max(0, @as(f32, @floatFromInt(k + 1)) * ratio - 1);
    const low: usize = @intFromFloat(at);
    if (low >= row.len) return .{ 0, 0 };
    // A curve through four of them, for a body can be narrow.
    const last = row.len - 1;
    const y = [4]f32{ levelOf(row[low -| 1]), levelOf(row[low]), levelOf(row[@min(low + 1, last)]), levelOf(row[@min(low + 2, last)]) };
    const f = at - @floor(at);
    const c1 = (y[2] - y[0]) / 2;
    const c2 = y[0] - 2.5 * y[1] + 2 * y[2] - y[3] / 2;
    const c3 = (y[3] - y[0]) / 2 + 1.5 * (y[1] - y[2]);
    const curve = y[1] + f * (c1 + f * (c2 + f * c3));
    // It does not swing far beyond its neighbours.
    const wanted = @exp(std.math.clamp(curve, @min(y[1], y[2]) - 0.35, @max(y[1], y[2]) + 0.35));
    const scale = std.math.lerp(size, wanted, weight) / size;
    return .{ own[0] * scale, own[1] * scale };
}
fn levelOf(x: [2]f32) f32 {
    return 0.5 * @log(x[0] * x[0] + x[1] * x[1] + 1e-14);
}
/// The sound again, with the change. Without one it is what it was. The caller frees it.
pub fn rebuild(p: *const Partials, sound: []const Frame, change: Change) ![]Frame {
    std.debug.assert(sound.len == p.frames);
    const out = try p.alloc.dupe(Frame, sound);
    errdefer p.alloc.free(out);
    const work = try p.alloc.alloc(f32, 2 * sound.len);
    defer p.alloc.free(work);
    const cos = work[0..sound.len];
    const sin = work[sound.len..];
    turn(p.hz, p.rate, 1, cos, sin);
    if (change.semitones == 0) {
        // What stays the same need not be taken out first.
        p.sing(cos, sin, .{}, change.tone / @max(change.air, 1e-6) - 1, out);
        for (out) |*x| x.* *= @splat(change.air);
        if (change.air < 1e-6) {
            @memset(out, @splat(0));
            p.sing(cos, sin, .{}, change.tone, out);
        }
        return out;
    }
    p.sing(cos, sin, .{}, -1, out);
    for (out) |*x| x.* *= @splat(change.air);
    turn(p.hz, p.rate, std.math.pow(f64, 2, change.semitones / 12.0), cos, sin);
    p.sing(cos, sin, change, change.tone, out);
    return out;
}
/// How much of the time there is a voice, from 0 to 1.
pub fn voiced(p: *const Partials) f64 {
    var n: usize = 0;
    for (p.on) |yes| n += @intFromBool(yes);
    return @as(f64, @floatFromInt(n)) / @as(f64, @floatFromInt(p.on.len));
}

const testing = std.testing;
const Tone = struct {
    /// A buzz with a vibrato and a body around 900 Hz.
    fn fill(out: []Frame, hz: f64, vibrato: f64) void {
        var phase: f64 = 0;
        for (out, 0..) |*y, i| {
            const s = @as(f64, @floatFromInt(i)) / 48000;
            const f = hz * @exp2(vibrato * @sin(std.math.tau * 5.5 * s) / 12);
            phase += f / 48000;
            const edge = @min(1, @min(s, @as(f64, @floatFromInt(out.len - i)) / 48000) / 0.02);
            var sum: f64 = 0;
            for (1..40) |k| {
                const h: f64 = @floatFromInt(k);
                const away = (h * hz - 900) / 700;
                sum += (0.1 + @exp(-away * away)) / (h * hz / 220) * @sin(std.math.tau * h * phase + h * h);
            }
            y.* = @splat(@floatCast(0.3 * edge * sum));
        }
    }
};
fn power(x: []const Frame) f64 {
    var sum: f64 = 0;
    for (x) |v| sum += @reduce(.Add, @as(@Vector(2, f64), v * v));
    return sum / @as(f64, @floatFromInt(x.len));
}
fn apart(a: []const Frame, b: []const Frame) f64 {
    var sum: f64 = 0;
    for (a, b) |x, y| sum += @reduce(.Add, @as(@Vector(2, f64), (x - y) * (x - y)));
    return sum / @as(f64, @floatFromInt(a.len));
}
test "a voice comes apart into its tone and its air, and together they are what it was" {
    const alloc = testing.allocator;
    const n = 48000;
    const clean = try alloc.alloc(Frame, n);
    defer alloc.free(clean);
    const mixed = try alloc.alloc(Frame, n);
    defer alloc.free(mixed);
    const air = try alloc.alloc(Frame, n);
    defer alloc.free(air);
    for ([_][2]f64{ .{ 110, 0 }, .{ 220, 0.5 }, .{ 523.25, 0.3 } }) |c| {
        Tone.fill(clean, c[0], c[1]);
        var prng = std.Random.DefaultPrng.init(5);
        const loud: f32 = @floatCast(@sqrt(power(clean) / 2) * 0.1);
        for (air, clean, mixed) |*a, x, *y| {
            a.* = .{ prng.random().floatNorm(f32) * loud, prng.random().floatNorm(f32) * loud };
            y.* = x + a.*;
        }
        var watch = root.Watch{};
        var p = try Partials.of(alloc, mixed, 48000, &watch);
        defer p.deinit();
        const same = try p.rebuild(mixed, .{});
        defer alloc.free(same);
        try testing.expect(apart(same, mixed) < 1e-12);
        const only = try p.rebuild(mixed, .{ .air = 0 });
        defer alloc.free(only);
        const rest = try p.rebuild(mixed, .{ .tone = 0 });
        defer alloc.free(rest);
        // Without the edges, where the voice begins and ends.
        const from = 4800;
        const to = n - 4800;
        const left = tone.decibels(apart(only[from..to], clean[from..to]) / power(clean[from..to]));
        const noise = tone.decibels(power(rest[from..to]) / power(air[from..to]));
        errdefer std.debug.print("{d} Hz: the tone is off by {d:.1} dB, the air is {d:.1} dB\n", .{ c[0], left, noise });
        // The noise was at -20 dB. What lies right on the partials stays with them.
        try testing.expect(left < -26);
        try testing.expect(@abs(noise) < 2.5);
    }
}
test "a voice that goes up keeps its body, and is like one that was higher" {
    const alloc = testing.allocator;
    const n = 36000;
    const low = try alloc.alloc(Frame, n);
    defer alloc.free(low);
    const high = try alloc.alloc(Frame, n);
    defer alloc.free(high);
    Tone.fill(low, 196, 0.2);
    Tone.fill(high, 196 * @exp2(4.0 / 12.0), 0.2);
    var watch = root.Watch{};
    var p = try Partials.of(alloc, low, 48000, &watch);
    defer p.deinit();
    const up = try p.rebuild(low, .{ .semitones = 4 });
    defer alloc.free(up);
    var q = try Partials.of(alloc, up, 48000, &watch);
    defer q.deinit();
    var r = try Partials.of(alloc, high, 48000, &watch);
    defer r.deinit();
    const at = q.on.len / 2;
    try testing.expect(@abs(1200 * @log2(q.hz[at] / r.hz[at])) < 3);
    for (0..12) |k| {
        const a = levelOf(q.parts[0][at * q.many + k]);
        const b = levelOf(r.parts[0][at * r.many + k]);
        const db = (a - b) * 20 / std.math.ln10;
        errdefer std.debug.print("partial {d}: {d:.2} dB\n", .{ k + 1, db });
        try testing.expect(@abs(db) < 1);
    }
}

test "shifting an isolated harmonic or an odd spectrum keeps the tone audible" {
    const alloc = testing.allocator;
    const source = try alloc.alloc(Frame, 24000);
    defer alloc.free(source);
    for (source, 0..) |*x, i| {
        const phase = std.math.tau * 180 * @as(f64, @floatFromInt(i)) / 48000;
        x.* = .{ @floatCast(0.15 * @sin(phase)), @floatCast(0.15 * @sin(phase) + 0.08 * @sin(3 * phase) + 0.045 * @sin(7 * phase)) };
    }
    var watch = root.Watch{};
    var p = try Partials.of(alloc, source, 48000, &watch);
    defer p.deinit();
    try testing.expect(p.voiced() > 0.9);
    for ([_]f32{ 4, 12 }) |shift| {
        const up = try p.rebuild(source, .{ .semitones = shift });
        defer alloc.free(up);
        inline for (0..2) |side| {
            var original: f64 = 0;
            var moved: f64 = 0;
            for (source[4800..19200], up[4800..19200]) |x, y| {
                original += x[side] * x[side];
                moved += y[side] * y[side];
            }
            const db = tone.decibels(moved / original);
            errdefer std.debug.print("{d} semitones on side {d}, level change {d:.2} dB\n", .{ shift, side, db });
            try testing.expect(@abs(db) < 1);
        }
    }
}
