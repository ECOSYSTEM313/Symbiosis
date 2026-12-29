//! A sound as a row of spectra: every 512 frames the last 2048 are taken apart
//! into frequencies, handed to whoever wants to change them, and put together
//! again. What nobody changes comes out as it went in, 2048 frames later. Both
//! sides go through one transform, the left one as its real part and the right
//! one as its imaginary part.
const std = @import("std");
const d = @import("dsp.zig");
const Pair = d.Pair;
const both = d.both;

pub const size = 2048;
pub const hop = size / 4;
/// From 0 Hz to half the rate.
pub const bins = size / 2 + 1;
pub const delay = size;
/// A sine at full level has this magnitude in its bin.
pub const full = 652.0;

/// One spectrum, left and right in each number.
pub const Bins = struct {
    re: [bins]Pair = @splat(both(0)),
    im: [bins]Pair = @splat(both(0)),
};

pub const Fourier = Transform(size);
/// The transform of `n` complex numbers, with what it needs worked out once.
pub fn Transform(comptime n: usize) type {
    return struct {
        const Self = @This();
        /// For each stage its turns in a row.
        cos: [n]f32,
        sin: [n]f32,
        window: [n]f32,
        pub fn init(f: *Self) void {
            var span: usize = 1;
            while (span < n) : (span *= 2) for (0..span) |k| {
                const a = -std.math.pi * @as(f64, @floatFromInt(k)) / @as(f64, @floatFromInt(span));
                f.cos[span + k] = @floatCast(@cos(a));
                f.sin[span + k] = @floatCast(@sin(a));
            };
            // The root of a raised cosine, once on the way in and once on the way out.
            for (&f.window, 0..) |*w, i| w.* = @floatCast(@sin(std.math.pi * @as(f64, @floatFromInt(i)) / n));
        }
        pub fn run(f: *const Self, re: *[n]f32, im: *[n]f32) void {
            for (0..n) |i| {
                const j = @bitReverse(@as(std.math.IntFittingRange(0, n - 1), @intCast(i)));
                if (j > i) {
                    std.mem.swap(f32, &re[i], &re[j]);
                    std.mem.swap(f32, &im[i], &im[j]);
                }
            }
            var span: usize = 1;
            while (span < n) : (span *= 2) {
                var from: usize = 0;
                while (from < n) : (from += 2 * span) {
                    if (span < 8) {
                        for (0..span) |k| turn(f32, f, re, im, from + k, span, k);
                    } else {
                        var k: usize = 0;
                        while (k < span) : (k += 8) turn(@Vector(8, f32), f, re, im, from + k, span, k);
                    }
                }
            }
        }
        inline fn turn(comptime V: type, f: *const Self, re: *[n]f32, im: *[n]f32, a: usize, span: usize, k: usize) void {
            const lanes = @sizeOf(V) / 4;
            const load = struct {
                inline fn at(x: []const f32, i: usize) V {
                    return if (lanes == 1) x[i] else x[i..][0..lanes].*;
                }
            }.at;
            const c = load(&f.cos, span + k);
            const s = load(&f.sin, span + k);
            const br = load(re, a + span);
            const bi = load(im, a + span);
            const x = br * c - bi * s;
            const y = br * s + bi * c;
            const ar = load(re, a);
            const ai = load(im, a);
            if (lanes == 1) {
                re[a] = ar + x;
                im[a] = ai + y;
                re[a + span] = ar - x;
                im[a + span] = ai - y;
            } else {
                re[a..][0..lanes].* = ar + x;
                im[a..][0..lanes].* = ai + y;
                re[a + span ..][0..lanes].* = ar - x;
                im[a + span ..][0..lanes].* = ai - y;
            }
        }
    };
}

/// The past and the future of one sound, and of a second one that is only looked
/// at.
pub const Stream = struct {
    fourier: Fourier,
    past: [2][size]Pair,
    out: [size]Pair,
    spectra: [2]Bins,
    re: [size]f32,
    im: [size]f32,
    at: usize,
    /// What went in a turn ago.
    late: Pair,

    pub fn create(alloc: std.mem.Allocator) !*Stream {
        const s = try alloc.create(Stream);
        s.fourier.init();
        s.past = @splat(@splat(both(0)));
        s.out = @splat(both(0));
        s.spectra = @splat(.{});
        s.at = 0;
        s.late = both(0);
        return s;
    }
    /// The sound as it went in, as late as it comes out.
    pub fn dry(s: *const Stream) Pair {
        return s.late;
    }

    /// `change` gets the spectra of the sound and, with `sided`, of the other one.
    pub fn tick(s: *Stream, x: Pair, side: Pair, sided: bool, ctx: anytype, comptime change: fn (@TypeOf(ctx), *Bins, *const Bins) void) Pair {
        s.late = s.past[0][s.at];
        const y = s.out[s.at];
        s.out[s.at] = both(0);
        s.past[0][s.at] = x;
        s.past[1][s.at] = side;
        s.at = (s.at + 1) % size;
        if (s.at % hop == 0) {
            s.apart(0);
            if (sided) s.apart(1);
            change(ctx, &s.spectra[0], &s.spectra[1]);
            s.together();
        }
        return y;
    }
    fn apart(s: *Stream, which: usize) void {
        for (&s.re, &s.im, 0..) |*re, *im, i| {
            const x = s.past[which][(s.at + i) % size] * both(s.fourier.window[i]);
            re.* = x[0];
            im.* = x[1];
        }
        s.fourier.run(&s.re, &s.im);
        const b = &s.spectra[which];
        for (0..bins) |k| {
            const m = (size - k) % size;
            b.re[k] = .{ (s.re[k] + s.re[m]) * 0.5, (s.im[k] + s.im[m]) * 0.5 };
            b.im[k] = .{ (s.im[k] - s.im[m]) * 0.5, (s.re[m] - s.re[k]) * 0.5 };
        }
    }
    fn together(s: *Stream) void {
        const b = &s.spectra[0];
        // Conjugated, so that the transform that goes forward also goes back.
        for (0..bins) |k| {
            s.re[k] = b.re[k][0] - b.im[k][1];
            s.im[k] = -(b.im[k][0] + b.re[k][1]);
        }
        for (bins..size) |k| {
            const m = size - k;
            s.re[k] = b.re[m][0] + b.im[m][1];
            s.im[k] = -(b.re[m][1] - b.im[m][0]);
        }
        s.fourier.run(&s.re, &s.im);
        // Four windows lie over each other, and their squares add up to 2.
        for (s.re, s.im, s.fourier.window, 0..) |re, im, w, i| {
            s.out[(s.at + i) % size] += Pair{ re, -im } * both(w / (2.0 * size));
        }
    }
};

pub fn magnitude(b: *const Bins, k: usize) Pair {
    return @sqrt(b.re[k] * b.re[k] + b.im[k] * b.im[k]);
}
/// The frequency of a bin, and the bin of a frequency.
pub fn hertz(k: usize, rate: f32) f32 {
    return @as(f32, @floatFromInt(k)) * rate / size;
}
pub fn binOf(hz: f32, rate: f32) usize {
    return @intFromFloat(std.math.clamp(@round(hz * size / rate), 0, bins - 1));
}
/// The average of each value and its neighbours up to `reach` times lower and
/// higher, so that it is as wide in octaves everywhere.
pub fn around(values: *const [bins]f32, reach: f32, out: *[bins]f32) void {
    var sums: [bins + 1]f64 = undefined;
    sums[0] = 0;
    for (values, 0..) |v, i| sums[i + 1] = sums[i] + v;
    for (out, 0..) |*y, k| {
        const f: f32 = @floatFromInt(k);
        const low: usize = @intFromFloat(@max(0, @min(f - 1, @floor(f / reach))));
        const high: usize = @min(bins - 1, @as(usize, @intFromFloat(@max(f + 1, @ceil(f * reach)))));
        y.* = @floatCast((sums[high + 1] - sums[low]) / @as(f64, @floatFromInt(high + 1 - low)));
    }
}
