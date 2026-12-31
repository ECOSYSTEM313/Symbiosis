//! What a whole recording is like, in numbers that two recordings can be compared by:
//! how loud, how high its peaks go, how much it moves, how its sound is spread over
//! the frequencies and how wide it is. Any thread.
const std = @import("std");
const fx = @import("fx");
const d = fx.dsp;
const Meter = fx.Loudness.Meter;
const Pair = @Vector(2, f32);
const Profile = @This();

/// A third of an octave each, from 20 Hz to 20 kHz.
pub const tones = 31;
pub const Region = enum { sub, bass, low_mids, mids, presence, air };
pub const regions = std.enums.values(Region).len;
const edges = [regions + 1]f32{ 20, 60, 200, 500, 2000, 6000, 20000 };
/// Low, middle and high, for the width.
pub const widths = 3;
const wide_edges = [widths + 1]f32{ 20, 150, 4000, 20000 };
pub const silent = -100;
const many = 8192;
const step = many / 2;

/// In LUFS. `silent` if there is next to nothing.
integrated: f32 = silent,
/// Between the frames too, in dB.
peak: f32 = silent,
/// How far the loudness moves, in LU.
range: f32 = 0,
/// The highest sample over the usual level, in dB. Small for what is squashed.
crest: f32 = 0,
/// The power of each third of an octave against all of it, in dB.
tone: [tones]f32 = @splat(silent),
/// The same for the six regions that people have words for.
region: [regions]f32 = @splat(silent),
/// The share of the sides in the power of each of the three ranges, from 0 for mono.
width: [widths]f32 = @splat(0),
/// 1 if both sides are the same, 0 if they have nothing in common, below if they
/// work against each other.
correlation: f32 = 0,
seconds: f32 = 0,

pub fn sounds(p: *const Profile) bool {
    return p.integrated > -70;
}
pub fn hertz(band: usize) f32 {
    return 1000 * @exp2((@as(f32, @floatFromInt(band)) - 17) / 3);
}

const Spectrum = struct {
    f: fx.spectrum.Transform(many),
    re: [many]f32,
    im: [many]f32,
    /// Power of every frequency, added up over the windows: all, and the sides alone.
    all: [many / 2 + 1]f64,
    side: [many / 2 + 1]f64,

    fn add(s: *Spectrum, x: []const Pair) void {
        for (&s.re, &s.im, s.f.window, 0..) |*a, *b, w, i| {
            const y: Pair = if (i < x.len) x[i] else @splat(0);
            a.* = y[0] * w * w;
            b.* = y[1] * w * w;
        }
        s.f.run(&s.re, &s.im);
        for (0..many / 2 + 1) |k| {
            const m = (many - k) % many;
            // Both sides went through as one complex sound. This takes them apart.
            const lr = (s.re[k] + s.re[m]) / 2;
            const li = (s.im[k] - s.im[m]) / 2;
            const rr = (s.im[k] + s.im[m]) / 2;
            const ri = (s.re[m] - s.re[k]) / 2;
            const mid = (sq((lr + rr) / 2) + sq((li + ri) / 2));
            const sides = (sq((lr - rr) / 2) + sq((li - ri) / 2));
            s.all[k] += mid + sides;
            s.side[k] += sides;
        }
    }
    fn sq(x: f32) f64 {
        return @as(f64, x) * x;
    }
    /// The power from one frequency to another. A bin that lies on the border is split.
    fn between(bins: *const [many / 2 + 1]f64, rate: f32, low: f32, high: f32) f64 {
        const wide = rate / many;
        const from = low / wide;
        const to = @min(high / wide, many / 2);
        var sum: f64 = 0;
        var k: usize = @intFromFloat(@max(0, @round(from)));
        while (k <= many / 2) : (k += 1) {
            const at: f32 = @floatFromInt(k);
            if (at - 0.5 >= to) break;
            sum += bins[k] * @max(0, @min(to, at + 0.5) - @max(from, at - 0.5));
        }
        return sum;
    }
};
fn decibels(power: f64) f32 {
    return @max(silent, @as(f32, @floatCast(10 * std.math.log10(@max(power, 1e-30)))));
}

/// Both channels of the whole recording. Fails only for want of memory.
pub fn of(alloc: std.mem.Allocator, frames: []const Pair, rate: f32) !Profile {
    var p = Profile{ .seconds = @as(f32, @floatFromInt(frames.len)) / rate };
    const meter = try alloc.create(Meter);
    defer alloc.destroy(meter);
    meter.* = .init(rate);
    var highest: f32 = 0;
    var lr: [3]f64 = @splat(0);
    for (frames) |x| {
        _ = meter.next(x);
        highest = @max(highest, d.loudest(x));
        lr[0] += x[0] * x[0];
        lr[1] += x[1] * x[1];
        lr[2] += x[0] * x[1];
    }
    meter.end();
    p.integrated = meter.integrated();
    p.range = meter.range();
    p.peak = d.decibels(meter.peak);

    const s = try alloc.create(Spectrum);
    defer alloc.destroy(s);
    s.f.init();
    s.all = @splat(0);
    s.side = @splat(0);
    // Silence says nothing about how something sounds, so it is left out.
    var sounding: f64 = 0;
    var count: usize = 0;
    var at: usize = 0;
    while (at < frames.len) : (at += step) {
        const x = frames[at..@min(frames.len, at + many)];
        var power: f64 = 0;
        for (x) |y| power += @reduce(.Add, y * y);
        const mean = power / @as(f64, @floatFromInt(2 * x.len));
        if (mean < 1e-6) continue;
        sounding += mean;
        count += 1;
        s.add(x);
    }
    if (count == 0) return p;
    p.crest = d.decibels(highest) - decibels(sounding / @as(f64, @floatFromInt(count)));
    const scale = @sqrt(lr[0] * lr[1]);
    p.correlation = if (scale > 1e-9) @floatCast(lr[2] / scale) else 0;
    const whole = Spectrum.between(&s.all, rate, edges[0], edges[regions]);
    if (whole <= 0) return p;
    for (&p.tone, 0..) |*t, i| {
        const hz = hertz(i);
        t.* = decibels(Spectrum.between(&s.all, rate, hz * @exp2(-1.0 / 6.0), hz * @exp2(1.0 / 6.0)) / whole);
    }
    for (&p.region, 0..) |*r, i| r.* = decibels(Spectrum.between(&s.all, rate, edges[i], edges[i + 1]) / whole);
    for (&p.width, 0..) |*w, i| {
        const all = Spectrum.between(&s.all, rate, wide_edges[i], wide_edges[i + 1]);
        // What is hardly there has no width worth speaking of.
        w.* = if (all > whole * 1e-4) @floatCast(Spectrum.between(&s.side, rate, wide_edges[i], wide_edges[i + 1]) / all) else 0;
    }
    return p;
}

const testing = std.testing;
fn sines(alloc: std.mem.Allocator, parts: []const [3]f32, seconds: f32) ![]Pair {
    const x = try alloc.alloc(Pair, @intFromFloat(48000 * seconds));
    for (x, 0..) |*y, i| {
        y.* = @splat(0);
        // Frequency, level on the left, level on the right.
        for (parts) |p| y.* += Pair{ p[1], p[2] } * @as(Pair, @splat(@sin(std.math.tau * p[0] * @as(f32, @floatFromInt(i)) / 48000)));
    }
    return x;
}
test "a tone is found in its region, with its level and its width" {
    const a = testing.allocator;
    const x = try sines(a, &.{.{ 1000, 0.5, 0.5 }}, 5);
    defer a.free(x);
    const p = try of(a, x, 48000);
    // A sine of this level on both sides is this loud, and its wave stands 3 dB over
    // its usual level.
    try testing.expectApproxEqAbs(-6.0, p.integrated, 0.2);
    try testing.expectApproxEqAbs(-6.0, p.peak, 0.2);
    try testing.expectApproxEqAbs(3.0, p.crest, 0.2);
    try testing.expectApproxEqAbs(0, p.region[@backingInt(Region.mids)], 0.05);
    try testing.expectApproxEqAbs(0, p.tone[17], 0.05);
    for ([_]Region{ .sub, .bass, .air }) |r| try testing.expect(p.region[@backingInt(r)] < -50);
    try testing.expect(p.width[1] < 0.001 and p.correlation > 0.999);
    try testing.expectApproxEqAbs(5, p.seconds, 0.01);
}
test "two tones share the whole, and a wide one is heard as wide" {
    const a = testing.allocator;
    // The same power in the bass, in the middle, and in the air with its sides opposed.
    const x = try sines(a, &.{ .{ 100, 0.25, 0.25 }, .{ 10000, 0.25, -0.25 } }, 2);
    defer a.free(x);
    const p = try of(a, x, 48000);
    try testing.expectApproxEqAbs(-3, p.region[@backingInt(Region.bass)], 0.1);
    try testing.expectApproxEqAbs(-3, p.region[@backingInt(Region.air)], 0.1);
    try testing.expect(p.width[0] < 0.01 and p.width[2] > 0.99);
    try testing.expectApproxEqAbs(0, p.correlation, 0.01);
}
test "silence and a short click are measured without trouble" {
    const a = testing.allocator;
    const x = try a.alloc(Pair, 100);
    defer a.free(x);
    @memset(x, @splat(0));
    var p = try of(a, x, 48000);
    try testing.expect(!p.sounds() and p.tone[0] == silent);
    x[0] = @splat(1);
    p = try of(a, x, 48000);
    try testing.expect(std.math.isFinite(p.crest) and std.math.isFinite(p.integrated));
    _ = try of(a, &.{}, 44100);
}
