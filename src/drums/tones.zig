//! Many tones that die away, each a number that turns in the plane. What hits them
//! is added to the one part, and what is heard is the other. Turning keeps their
//! length, so nothing can grow by itself, however fast the pitches move.
const std = @import("std");

pub fn Tones(comptime n: usize) type {
    return struct {
        const Self = @This();
        pub const V = @Vector(n, f32);
        re: V = @splat(0),
        im: V = @splat(0),
        turn_re: V = @splat(0),
        turn_im: V = @splat(0),
        /// What a hit gives to each, and how loud each is on the left and right.
        hit: V = @splat(0),
        left: V = @splat(0),
        right: V = @splat(0),
        /// Turns per frame in radians, and what is left after a frame.
        speed: [n]f32 = @splat(0),
        keep: [n]f32 = @splat(0),

        /// Sets the pitches, all of them higher by the same factor.
        pub fn bend(t: *Self, by: f32) void {
            var re: [n]f32 = undefined;
            var im: [n]f32 = undefined;
            for (&re, &im, t.speed, t.keep) |*x, *y, w, k| {
                const a = @min(w * by, 3);
                x.* = k * @cos(a);
                y.* = k * @sin(a);
            }
            t.turn_re = re;
            t.turn_im = im;
        }
        pub fn tick(t: *Self, push: f32) void {
            const re = t.re * t.turn_re - t.im * t.turn_im + t.hit * @as(V, @splat(push));
            t.im = t.re * t.turn_im + t.im * t.turn_re;
            t.re = re;
        }
        pub fn heard(t: *const Self) [2]f32 {
            return .{ @reduce(.Add, t.im * t.left), @reduce(.Add, t.im * t.right) };
        }
        pub fn energy(t: *const Self) f32 {
            return @reduce(.Add, t.re * t.re + t.im * t.im);
        }
        pub fn quiet(t: *Self) void {
            t.re = @splat(0);
            t.im = @splat(0);
        }
        /// Turns pairs of tones that are `far` apart into each other, by an angle
        /// for each. What the two have together stays the same.
        pub fn mix(t: *Self, comptime far: usize, half: V) void {
            const other = comptime blk: {
                @setEvalBranchQuota(10000);
                var x: [n]i32 = undefined;
                for (&x, 0..) |*y, i| y.* = @intCast(i ^ far);
                break :blk x;
            };
            const sign = comptime blk: {
                @setEvalBranchQuota(10000);
                var x: [n]f32 = undefined;
                for (&x, 0..) |*y, i| y.* = if (i & far == 0) 1 else -1;
                break :blk x;
            };
            const lower = comptime blk: {
                @setEvalBranchQuota(10000);
                var x: [n]i32 = undefined;
                for (&x, 0..) |*y, i| y.* = @intCast(i & ~far);
                break :blk x;
            };
            const one: V = @splat(1);
            const h = @shuffle(f32, half, undefined, lower);
            const under = one / (one + h * h);
            const c = (one - h * h) * under;
            const s = @as(V, @splat(2)) * h * under * @as(V, sign);
            const re = t.re * c + @shuffle(f32, t.re, undefined, other) * s;
            const im = t.im * c + @shuffle(f32, t.im, undefined, other) * s;
            t.re = re;
            t.im = im;
        }
    };
}
/// The push of a beater: up and down again within so many frames, and all of it
/// together is `strength`.
pub const Push = struct {
    at: f32 = 0,
    long: f32 = 0,
    strength: f32 = 0,

    pub fn start(p: *Push, frames: f32, strength: f32) void {
        p.* = .{ .long = @max(2, frames), .strength = strength };
    }
    pub fn next(p: *Push) f32 {
        if (p.at >= p.long) return 0;
        p.at += 1;
        return p.strength / p.long * (1 - @cos(std.math.tau * (p.at - 0.5) / p.long));
    }
    pub fn over(p: *const Push) bool {
        return p.at >= p.long;
    }
};
/// Noise without a state of its own beyond the seed.
pub fn noise(seed: *u32) f32 {
    return 2 * chance(seed) - 1;
}
/// From 0 up to 1.
pub fn chance(seed: *u32) f32 {
    seed.* = seed.* *% 1664525 +% 1013904223;
    return @as(f32, @floatFromInt(seed.* >> 8)) / (1 << 24);
}
/// The same for the same number, from 0 to 1.
pub fn fixed(i: usize) f32 {
    var x: u32 = @truncate(i *% 2654435761 +% 12345);
    x ^= x >> 15;
    x *%= 0x85ebca6b;
    x ^= x >> 13;
    return @as(f32, @floatFromInt(x >> 8)) / (1 << 24);
}
/// Lets one band of a sound through.
pub const Band = struct {
    a: f32 = 0,
    b: f32 = 0,
    g: f32 = 0,
    k: f32 = 1,
    d: f32 = 0,

    pub fn set(f: *Band, hz: f32, q: f32, rate: f32) void {
        f.g = @tan(std.math.pi * @min(hz, 0.45 * rate) / rate);
        f.k = 1 / q;
        f.d = 1 / (1 + f.g * (f.g + f.k));
    }
    /// The middle of the band comes out as loud as it goes in.
    pub fn next(f: *Band, x: f32) f32 {
        const v3 = x - f.b;
        const v1 = f.d * (f.a + f.g * v3);
        const v2 = f.b + f.g * v1;
        f.a = 2 * v1 - f.a;
        f.b = 2 * v2 - f.b;
        return f.k * v1;
    }
};
/// What is left after a frame if a thousandth is left after so many seconds.
pub fn left(seconds: f32, rate: f32) f32 {
    return @exp(-6.9078 / (@max(0.0005, seconds) * rate));
}
