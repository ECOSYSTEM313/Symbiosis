//! Hush: takes steady noise out of a recording: the hiss of a tape or a preamp, a fan,
//! and with **WHAT** at **Hum too** also mains hum. In each of a thousand narrow bands the
//! quietest moment of the last seconds is taken for the noise, after Rainer Martin (2001),
//! for no music fills every band all the time. How far a band stands out from its noise
//! decides how much of it passes, after Yariv Ephraim and David Malah (1984): a band that
//! was let through is let through a little longer, so that what is left of the noise does
//! not twitter.
const std = @import("std");
const d = @import("dsp.zig");
const spectrum = @import("spectrum.zig");
const Pair = d.Pair;
const both = d.both;
const Clock = d.Clock;
const Reader = d.Reader;
const Hush = @This();
const bins = spectrum.bins;

pub const info = d.Info{ .name = "Denoiser", .what = "Noise reduction", .words = "denoise noise reduction hiss hum fan restoration clean tape rx", .cv = "Amount", .whole = true, .mix = 100, .params = &.{
    d.range("REDUCE DB", 0, 40, 15),
    d.tenths("SENSE DB", -120, 120, 0),
    d.choice("WHAT", &.{ "Hiss", "Hum too" }, 0),
    d.knob("CALM", 60),
    d.fine("MEMORY S", 5, 100, 30),
    d.toggle("HOLD", false),
    d.choice("HEAR", &.{ "Cleaned", "Taken away" }, 0),
    d.tenths("OUT DB", -240, 240, 0),
} };

/// The seconds that are remembered, in so many pieces.
const pieces = 8;
/// How much of its last value the power of a band keeps from one spectrum to the next.
const inert = 0.85;
/// So many spectra after a silence the power is known.
const settled = 12;
const Row = [bins]Pair;

stream: *spectrum.Stream,
own: *Own,
floor: f32 = 1,
over: f32 = 1,
hum: bool = false,
calm: f32 = 0,
hold: bool = false,
removed: bool = false,
out: f32 = 1,
long: usize = 1,
rate: f32 = 48000,
extra: f32 = 0,
reduce: f32 = 0,

const Own = struct {
    /// The power of each band, smoothed.
    power: Row = @splat(both(0)),
    /// Its least in each piece of the time that is remembered. The last one is the one
    /// under way.
    least: [pieces]Row = @splat(@splat(both(std.math.inf(f32)))),
    at: usize = 0,
    count: usize = 0,
    /// Spectra that were heard, and those since the last silence.
    seen: usize = 0,
    warm: usize = 0,
    noise: Row = @splat(both(0)),
    /// What a band kept the last time, over its noise.
    kept: Row = @splat(both(0)),
    gain: [bins]f32 = @splat(1),
};

pub fn init(alloc: std.mem.Allocator, rate: f32) !Hush {
    const own = try alloc.create(Own);
    errdefer alloc.destroy(own);
    own.* = .{};
    return .{ .stream = try .create(alloc), .own = own, .rate = rate };
}
pub fn deinit(s: *Hush, alloc: std.mem.Allocator) void {
    alloc.destroy(s.stream);
    alloc.destroy(s.own);
}
pub fn begin(s: *Hush, p: Reader(info.params), c: *const Clock) void {
    s.reduce = p.get("REDUCE DB");
    s.over = p.gain("SENSE DB") * p.gain("SENSE DB");
    s.hum = p.pick("WHAT") == 1;
    s.calm = 0.8 + 0.19 * p.part("CALM");
    s.long = @intFromFloat(@max(1, @round(p.get("MEMORY S") * c.rate / spectrum.hop / pieces)));
    s.hold = p.on("HOLD");
    s.removed = p.pick("HEAR") == 1;
    s.out = p.gain("OUT DB");
    s.rate = c.rate;
}
/// The quietest moment is quieter than the noise on the whole, the more so the longer one
/// looks for it. Measured with noise, for `inert` and windows that overlap by three quarters.
fn bias(spectra: f32) f32 {
    return 1.7 + 0.27 * @log2(@max(1, spectra / 8));
}
fn listen(s: *Hush, b: *const spectrum.Bins) void {
    const o = s.own;
    var loud: Pair = both(0);
    for (&o.power, &o.least[o.at], b.re, b.im) |*p, *l, re, im| {
        const now = re * re + im * im;
        loud += now;
        p.* = if (o.warm == 0) now else p.* * both(inert) + now * both(1 - inert);
        // A single spectrum has holes everywhere. It takes some to know how loud a band is.
        if (o.warm >= settled) l.* = @min(l.*, p.*);
    }
    // Digital silence says nothing about the noise of what follows.
    if (@reduce(.Max, loud) < 1e-4) {
        o.warm = 0;
        return;
    }
    o.warm += 1;
    if (o.warm <= settled) return;
    o.seen += 1;
    o.count += 1;
    if (o.count >= s.long) {
        o.count = 0;
        o.at = (o.at + 1) % pieces;
        // The piece that begins knows nothing yet, so it starts with what is there.
        o.least[o.at] = o.power;
    }
    const by = both(bias(@floatFromInt(@min(o.seen, s.long * pieces))));
    for (&o.noise, 0..) |*n, k| {
        var least = both(std.math.inf(f32));
        for (&o.least) |*row| least = @min(least, row[k]);
        n.* = least * by;
    }
    if (!s.hum) smooth(&o.noise);
}
/// Hiss has no tones. What stands out from its neighbours is music that lasts, and even
/// where most of them have music in them, the low ones among them tell how loud the hiss is.
fn smooth(noise: *Row) void {
    const step = 8;
    const looks = 16;
    var low: [bins / step + 2]Pair = undefined;
    for (&low, 0..) |*l, i| {
        const k = @min(bins - 1, i * step);
        const reach = @max(12, k / 5);
        const from = k -| reach;
        const to = @min(bins - 1, k + reach);
        var sorted: [2][looks]f32 = undefined;
        for (0..looks) |j| {
            const v: [2]f32 = noise[from + (to - from) * j / (looks - 1)];
            for (&sorted, v) |*all, x| all[j] = x;
        }
        for (&sorted) |*all| std.mem.sort(f32, all, {}, std.sort.asc(f32));
        l.* = .{ sorted[0][looks / 4], sorted[1][looks / 4] };
    }
    for (noise, 0..) |*n, k| {
        const x: f32 = @floatFromInt(k % step);
        const near = low[k / step] + (low[k / step + 1] - low[k / step]) * both(x / step);
        n.* = @min(n.*, near * both(1.5));
    }
}
fn change(s: *Hush, b: *spectrum.Bins, _: *const spectrum.Bins) void {
    const o = s.own;
    if (!s.hold) s.listen(b);
    // Until something is known, nothing is taken.
    const known = std.math.clamp((@as(f32, @floatFromInt(o.seen)) * spectrum.hop / s.rate - 0.1) / 0.4, 0, 1);
    const floor = std.math.pow(f32, 10, -std.math.clamp(s.reduce + s.extra * 40, 0, 60) * known / 20);
    var gains: [bins]f32 = undefined;
    for (&gains, &o.kept, o.noise, b.re, b.im) |*g, *kept, noise, re, im| {
        const over = (re * re + im * im) / (noise * both(s.over) + both(1e-20));
        const stands = kept.* * both(s.calm) + @max(both(0), over - both(1)) * both(1 - s.calm);
        const pass = stands / (stands + both(1));
        kept.* = @min(both(1e6), pass * pass * over);
        // One gain for both sides, so that nothing moves in the picture.
        g.* = @max(floor, @reduce(.Max, pass));
    }
    for (0..bins) |k| {
        // Neighbours of a tone belong to it.
        const g = @max(gains[k], 0.5 * @max(gains[k -| 1], gains[@min(bins - 1, k + 1)]));
        const now = both(if (s.removed) 1 - g else g);
        b.re[k] *= now;
        b.im[k] *= now;
    }
}
pub fn tick(s: *Hush, x: Pair, _: Pair, cv: f32) Pair {
    s.extra = cv;
    return s.stream.tick(x, both(0), false, s, change) * both(s.out);
}
pub fn dry(s: *const Hush, _: Pair) Pair {
    return s.stream.dry();
}
pub fn behind(_: Reader(info.params), _: f32) u32 {
    return spectrum.delay;
}
