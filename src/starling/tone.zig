//! What all of Starling needs: pitches, one channel at a lower rate, how much a sound
//! is like itself a moment later, and its spectrum.
const std = @import("std");
const Frame = @Vector(2, f32);
const lanes = 8;
const V = @Vector(lanes, f32);

/// A key, and what lies between two keys, from hertz.
pub fn pitchOf(hertz: f64) f64 {
    return 69 + 12 * @log2(hertz / 440);
}
pub fn hertzOf(pitch: f64) f64 {
    return 440 * @exp2((pitch - 69) / 12);
}
pub fn decibels(power: f64) f64 {
    return 10 * @log10(@max(power, 1e-14));
}
/// How hard a key was played, if its sound is so many decibels louder than one that
/// was played with 110. Instruments grow with the square of that.
pub fn velocityOf(louder: f64) u7 {
    return @intFromFloat(std.math.clamp(@round(110 * std.math.pow(f64, 10, louder / 40)), 1, 127));
}

/// How many frames become one, so that at least `goal` of them are left in a second.
pub fn factorOf(rate: f64, goal: f64) usize {
    return @max(1, @as(usize, @intFromFloat(@floor(rate / goal))));
}
/// The filter in front of that. Its middle is at `reach`.
pub const Lower = struct {
    pub const most = 16;
    const width = 8;
    pub const longest = 2 * width * most + 1;
    factor: usize,
    reach: usize,
    taps: [longest]f32,
    pub fn init(factor: usize) Lower {
        const f: usize = @min(factor, most);
        var x = Lower{ .factor = f, .reach = if (f == 1) 0 else width * f, .taps = @splat(0) };
        const n = 2 * x.reach + 1;
        var sum: f64 = 0;
        for (x.taps[0..n], 0..) |*t, i| {
            const off = @as(f64, @floatFromInt(i)) - @as(f64, @floatFromInt(x.reach));
            const w = std.math.pi * 0.84 / @as(f64, @floatFromInt(f));
            const wave = if (off == 0) 1 else @sin(w * off) / (w * off);
            const window = if (x.reach == 0) 1 else 0.5 + 0.5 * @cos(std.math.pi * off / @as(f64, @floatFromInt(x.reach + 1)));
            t.* = @floatCast(wave * window);
            sum += wave * window;
        }
        for (x.taps[0..n]) |*t| t.* /= @floatCast(sum);
        return x;
    }
    pub fn length(x: *const Lower) usize {
        return 2 * x.reach + 1;
    }
    pub fn at(x: *const Lower, past: []const f32) f32 {
        return dot(past[0..x.length()], x.taps[0..x.length()]);
    }
};
/// Both channels as one, at a lower rate. If they cancel each other out, it is the
/// louder one.
pub fn single(alloc: std.mem.Allocator, sound: []const Frame, factor: usize) ![]f32 {
    const lower = Lower.init(factor);
    const wide = try alloc.alloc(f32, sound.len + 2 * lower.reach);
    defer alloc.free(wide);
    @memset(wide, 0);
    var each: @Vector(2, f64) = @splat(0);
    var sum: f64 = 0;
    for (sound) |x| {
        const y: @Vector(2, f64) = .{ x[0], x[1] };
        each += y * y;
        const m = (y[0] + y[1]) / 2;
        sum += m * m;
    }
    const loud = @max(each[0], each[1]);
    const mixes = sum > loud * 0.1;
    for (sound, wide[lower.reach..][0..sound.len]) |x, *y| {
        const v = if (mixes) (x[0] + x[1]) / 2 else if (each[0] >= each[1]) x[0] else x[1];
        y.* = if (std.math.isFinite(v)) v else 0;
    }
    const out = try alloc.alloc(f32, sound.len / lower.factor);
    for (out, 0..) |*y, i| y.* = lower.at(wide[i * lower.factor ..]);
    return out;
}

pub fn dot(a: []const f32, b: []const f32) f32 {
    std.debug.assert(a.len == b.len);
    var sum: V = @splat(0);
    var i: usize = 0;
    while (i + lanes <= a.len) : (i += lanes) sum += @as(V, a[i..][0..lanes].*) * @as(V, b[i..][0..lanes].*);
    var rest = @reduce(.Add, sum);
    while (i < a.len) : (i += 1) rest += a[i] * b[i];
    return rest;
}
/// Half a parabola through three values: where its top is, from -0.5 to 0.5, and how
/// high.
pub fn top(left: f32, middle: f32, right: f32) struct { f32, f32 } {
    const bow = left - 2 * middle + right;
    if (bow > -1e-9) return .{ 0, middle };
    const at = std.math.clamp((left - right) / (2 * bow), -0.5, 0.5);
    return .{ at, middle - (left - right) * at / 4 };
}

/// The transform of `size` complex numbers, with what it needs worked out once.
pub fn Fourier(comptime size: usize) type {
    const Index = @Int(.unsigned, std.math.log2_int(usize, size));
    return struct {
        cos: [size]f32,
        sin: [size]f32,
        const Self = @This();
        pub fn init(f: *Self) void {
            var span: usize = 1;
            while (span < size) : (span *= 2) for (0..span) |k| {
                const a = -std.math.pi * @as(f64, @floatFromInt(k)) / @as(f64, @floatFromInt(span));
                f.cos[span + k] = @floatCast(@cos(a));
                f.sin[span + k] = @floatCast(@sin(a));
            };
        }
        pub fn run(f: *const Self, re: *[size]f32, im: *[size]f32) void {
            for (0..size) |i| {
                const j = @bitReverse(@as(Index, @intCast(i)));
                if (j > i) {
                    std.mem.swap(f32, &re[i], &re[j]);
                    std.mem.swap(f32, &im[i], &im[j]);
                }
            }
            var span: usize = 1;
            while (span < size) : (span *= 2) {
                var from: usize = 0;
                while (from < size) : (from += 2 * span) {
                    if (span < lanes) {
                        for (0..span) |k| turn(f32, f, re, im, from + k, span, k);
                    } else {
                        var k: usize = 0;
                        while (k < span) : (k += lanes) turn(V, f, re, im, from + k, span, k);
                    }
                }
            }
        }
        inline fn load(comptime T: type, x: []const f32, i: usize) T {
            return if (T == f32) x[i] else x[i..][0..lanes].*;
        }
        inline fn turn(comptime T: type, f: *const Self, re: *[size]f32, im: *[size]f32, a: usize, span: usize, k: usize) void {
            const c = load(T, &f.cos, span + k);
            const s = load(T, &f.sin, span + k);
            const br = load(T, re, a + span);
            const bi = load(T, im, a + span);
            const x = br * c - bi * s;
            const y = br * s + bi * c;
            const ar = load(T, re, a);
            const ai = load(T, im, a);
            if (T == f32) {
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
/// Spectra of a sound through a window of `size` frames around any place, as
/// magnitudes from 0 Hz to half the rate. A sine at full level has about 1.
pub fn Spectra(comptime size: usize) type {
    return struct {
        pub const bins = size / 2 + 1;
        fourier: Fourier(size),
        window: [size]f32,
        re: [size]f32,
        im: [size]f32,
        const Self = @This();
        pub fn init(s: *Self) void {
            s.fourier.init();
            for (&s.window, 0..) |*w, i| w.* = @floatCast((0.5 - 0.5 * @cos(2 * std.math.pi * @as(f64, @floatFromInt(i)) / size)) * 4 / size);
        }
        pub fn at(s: *Self, x: []const f32, middle: usize, out: *[bins]f32) void {
            const from = @as(isize, @intCast(middle)) - size / 2;
            for (&s.re, &s.window, 0..) |*re, w, i| {
                const k = from + @as(isize, @intCast(i));
                re.* = if (k >= 0 and k < x.len) x[@intCast(k)] * w else 0;
            }
            s.im = @splat(0);
            s.fourier.run(&s.re, &s.im);
            for (out, s.re[0..bins], s.im[0..bins]) |*y, a, b| y.* = @sqrt(a * a + b * b);
        }
    };
}
