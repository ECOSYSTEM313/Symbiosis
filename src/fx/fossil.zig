//! Fossil: convolution with the impulse response of a space, which is the print
//! that the space leaves on a click. Some spaces are worked out from a formula,
//! and any sound file can be loaded as one.
//!
//! Nothing comes late. The first 128 frames of the response are convolved
//! directly, and the rest in blocks of 128 by way of a Fourier transform, with
//! the work of each block spread over the frames before it is needed. A change
//! of the settings works out the response again, a block at a time.
const std = @import("std");
const d = @import("dsp.zig");
const Pair = d.Pair;
const Info = d.Info;
const Clock = d.Clock;
const Reader = d.Reader;
const both = d.both;
const Fossil = @This();

/// The frames of one block, and of its transform.
pub const block = 128;
const size = 2 * block;
/// A spectrum of a real signal has one bin more than a block. It is kept as
/// seventeen vectors of eight.
const bins = block + 1;
const groups = 17;
const V = @Vector(8, f32);
const Half = struct { re: [groups]V, im: [groups]V };
/// Both channels of one block.
const Spectrum = [2]Half;
/// The longest response, in seconds, and in blocks whatever the rate.
pub const seconds = 6.0;
const longest = 4500;

/// The Fourier transform of 256 complex numbers, in place.
pub const Fourier = struct {
    const turns = blk: {
        @setEvalBranchQuota(20000);
        var cos: [size / 2]f32 = undefined;
        var sin: [size / 2]f32 = undefined;
        for (0..size / 2) |i| {
            const a: f64 = -std.math.tau * @as(f64, @floatFromInt(i)) / size;
            cos[i] = @floatCast(@cos(a));
            sin[i] = @floatCast(@sin(a));
        }
        break :blk .{ cos, sin };
    };
    const order = blk: {
        @setEvalBranchQuota(20000);
        var a: [size]u8 = undefined;
        for (&a, 0..) |*x, i| x.* = @bitReverse(@as(u8, i));
        break :blk a;
    };
    pub fn run(re: *[size]f32, im: *[size]f32) void {
        for (order, 0..) |j, i| if (j > i) {
            std.mem.swap(f32, &re[i], &re[j]);
            std.mem.swap(f32, &im[i], &im[j]);
        };
        var span: usize = 1;
        while (span < size) : (span *= 2) {
            const stride = size / 2 / span;
            var from: usize = 0;
            while (from < size) : (from += 2 * span) {
                for (0..span) |k| {
                    const c = turns[0][k * stride];
                    const s = turns[1][k * stride];
                    const a = from + k;
                    const b = a + span;
                    const x = re[b] * c - im[b] * s;
                    const y = re[b] * s + im[b] * c;
                    re[b] = re[a] - x;
                    im[b] = im[a] - y;
                    re[a] += x;
                    im[a] += y;
                }
            }
        }
    }
    /// The spectra of two real signals from one transform: the left one goes in
    /// as the real part, the right one as the imaginary part.
    fn apart(re: *const [size]f32, im: *const [size]f32, out: *Spectrum) void {
        var parts: [2][2][groups * 8]f32 = @splat(@splat(@splat(0)));
        for (0..bins) |k| {
            const m = (size - k) % size;
            parts[0][0][k] = (re[k] + re[m]) * 0.5;
            parts[0][1][k] = (im[k] - im[m]) * 0.5;
            parts[1][0][k] = (im[k] + im[m]) * 0.5;
            parts[1][1][k] = (re[m] - re[k]) * 0.5;
        }
        for (out, &parts) |*half, *from| {
            for (&half.re, &half.im, 0..) |*r, *i, g| {
                r.* = from[0][g * 8 ..][0..8].*;
                i.* = from[1][g * 8 ..][0..8].*;
            }
        }
    }
    /// And back: the two signals whose spectra these are.
    fn together(in: *const Spectrum, re: *[size]f32, im: *[size]f32) void {
        const lr: *const [groups * 8]f32 = @ptrCast(&in[0].re);
        const li: *const [groups * 8]f32 = @ptrCast(&in[0].im);
        const rr: *const [groups * 8]f32 = @ptrCast(&in[1].re);
        const ri: *const [groups * 8]f32 = @ptrCast(&in[1].im);
        // Conjugated, so that the transform that goes forward also goes back.
        for (0..bins) |k| {
            re[k] = lr[k] - ri[k];
            im[k] = -(li[k] + rr[k]);
        }
        for (bins..size) |k| {
            const m = size - k;
            re[k] = lr[m] + ri[m];
            im[k] = -(rr[m] - li[m]);
        }
        run(re, im);
        for (re, im) |*x, *y| {
            x.* /= size;
            y.* /= -@as(f32, size);
        }
    }
};

/// A space of one's own: a stereo sound of sixteen bits. The main thread makes
/// it, and nothing changes it after that.
pub const Impulse = struct {
    alloc: std.mem.Allocator,
    title: [48]u8 = undefined,
    title_len: usize = 0,
    rate: u32,
    frames: usize,
    /// Left and right in turn, two bytes each.
    pcm: []u8,
    /// What makes its energy that of the built-in spaces.
    scale: f32,
    pub const slowest = 4000;
    pub const fastest = 384000;
    pub fn name(x: *const Impulse) []const u8 {
        return x.title[0..x.title_len];
    }
    pub fn init(alloc: std.mem.Allocator, called: []const u8, rate: u32, sound: []const Pair) !*Impulse {
        const most: usize = @intFromFloat(@as(f32, @floatFromInt(rate)) * seconds);
        const part = sound[0..@min(sound.len, most)];
        var top: f32 = 0;
        for (part) |x| top = @max(top, d.loudest(x));
        const gain: f32 = if (top > 0 and std.math.isFinite(top)) 1 / top else 1;
        const pcm = try alloc.alloc(u8, part.len * 4);
        defer alloc.free(pcm);
        for (part, 0..) |x, i| {
            const sides: [2]f32 = x * both(gain);
            for (sides, 0..) |v, side| std.mem.writeInt(i16, pcm[4 * i + 2 * side ..][0..2], @intFromFloat(std.math.clamp(v, -1, 1) * 32767), .little);
        }
        return restore(alloc, called, rate, part.len, pcm);
    }
    /// From bytes that can come from anywhere.
    pub fn restore(alloc: std.mem.Allocator, called: []const u8, rate: u32, frames: usize, pcm: []const u8) !*Impulse {
        if (rate < slowest or rate > fastest or frames < 8 or frames > @as(usize, rate) * 6 or pcm.len != frames * 4) return error.NotASound;
        const kept = try alloc.dupe(u8, pcm);
        errdefer alloc.free(kept);
        var energy: f64 = 0;
        for (0..frames * 2) |i| {
            const v = @as(f64, @floatFromInt(std.mem.readInt(i16, pcm[2 * i ..][0..2], .little))) / 32768;
            energy += v * v;
        }
        const x = try alloc.create(Impulse);
        x.* = .{ .alloc = alloc, .rate = rate, .frames = frames, .pcm = kept, .scale = if (energy > 0) @floatCast(1 / @sqrt(energy / 2)) else 1 };
        x.title_len = @min(called.len, x.title.len);
        while (x.title_len > 0 and x.title_len < called.len and called[x.title_len] & 0xc0 == 0x80) x.title_len -= 1;
        @memcpy(x.title[0..x.title_len], called[0..x.title_len]);
        return x;
    }
    pub fn destroy(x: *Impulse) void {
        x.alloc.free(x.pcm);
        x.alloc.destroy(x);
    }
    fn at(x: *const Impulse, i: usize) Pair {
        if (i >= x.frames) return both(0);
        const l: f32 = @floatFromInt(std.mem.readInt(i16, x.pcm[4 * i ..][0..2], .little));
        const r: f32 = @floatFromInt(std.mem.readInt(i16, x.pcm[4 * i + 2 ..][0..2], .little));
        return Pair{ l, r } * both(1.0 / 32768.0);
    }
};

/// The built-in spaces, each worked out from a few numbers.
const Space = struct {
    name: []const u8,
    seconds: f32,
    /// How long the treble lasts beside the rest.
    bright: f32,
    /// Seconds until the tail is all there.
    onset: f32 = 0.005,
    /// Seconds between the passes of a flutter echo, or none.
    flutter: f32 = 0,
    /// The share of the frames that carry anything.
    density: f32 = 1,
    rises: bool = false,
    /// The first echoes: milliseconds and level, for the left and the right.
    first: []const [3]f32 = &.{},
};
pub const spaces = [_]Space{
    .{ .name = "Small room", .seconds = 0.45, .bright = 0.5, .first = &.{ .{ 3.1, 0.7, 0.2 }, .{ 5.3, 0.2, 0.6 }, .{ 7.9, 0.45, 0.35 }, .{ 11.2, -0.3, 0.3 } } },
    .{ .name = "Wood studio", .seconds = 0.9, .bright = 0.45, .onset = 0.012, .first = &.{ .{ 6.7, 0.6, 0.25 }, .{ 9.8, 0.25, 0.55 }, .{ 14.1, 0.4, -0.35 }, .{ 19.6, 0.2, 0.3 } } },
    .{ .name = "Stone hall", .seconds = 3.2, .bright = 0.4, .onset = 0.045, .first = &.{ .{ 17, 0.45, 0.15 }, .{ 23, 0.1, 0.45 }, .{ 31, 0.3, 0.25 }, .{ 43, 0.2, -0.3 } } },
    .{ .name = "Cathedral", .seconds = 5.8, .bright = 0.3, .onset = 0.09, .first = &.{ .{ 29, 0.3, 0.1 }, .{ 41, 0.1, 0.3 }, .{ 67, 0.2, 0.2 } } },
    .{ .name = "Tunnel", .seconds = 2.6, .bright = 0.55, .flutter = 0.0231 },
    .{ .name = "Tin plate", .seconds = 1.8, .bright = 0.95, .onset = 0.001 },
    .{ .name = "Forest", .seconds = 1.3, .bright = 0.35, .onset = 0.02, .density = 0.03 },
    .{ .name = "Backwards", .seconds = 1.4, .bright = 0.7, .rises = true },
};
pub const own = spaces.len;
pub const space_names = blk: {
    var a: [spaces.len + 1][]const u8 = undefined;
    for (a[0..spaces.len], spaces) |*x, s| x.* = s.name;
    a[own] = "Own file";
    break :blk a;
};

/// Everything that decides what the response is.
pub const Shape = struct {
    space: usize = 2,
    /// Percent.
    length: f32 = 100,
    fade: f32 = 0,
    stretch: f32 = 100,
    reverse: bool = false,
    /// Which file of one's own.
    file: u32 = 0,

    /// The frames at `rate` of the response, and of what it is cut from.
    pub fn frames(s: Shape, mine: ?*const Impulse, rate: f32) [2]usize {
        const whole: f32 = if (s.space < own)
            spaces[s.space].seconds * rate * s.stretch / 100
        else if (mine) |x|
            @as(f32, @floatFromInt(x.frames)) * rate / @as(f32, @floatFromInt(x.rate)) * s.stretch / 100
        else
            0;
        const all: usize = @intFromFloat(@min(whole, rate * seconds));
        return .{ all * @as(usize, @intFromFloat(std.math.clamp(s.length, 1, 100))) / 100, all };
    }
    fn chance(i: usize, side: usize) f32 {
        var x: u32 = @as(u32, @truncate(i)) *% 0x9e3779b9 +% @as(u32, @intCast(side)) *% 0x7f4a7c15 +% 0x2545f491;
        x = (x ^ x >> 16) *% 0x85ebca6b;
        x = (x ^ x >> 13) *% 0xc2b2ae35;
        x ^= x >> 16;
        return @as(f32, @floatFromInt(x >> 8)) / 8388608 - 1;
    }
    /// One side of a built-in space at frame `i`, before LENGTH and FADE.
    fn built(s: *const Space, i: usize, side: usize, rate: f32) f32 {
        const t = @as(f32, @floatFromInt(i)) / rate;
        var tail: f32 = 0;
        if (s.density >= 1 or chance(i, side + 2) < s.density * 2 - 1) {
            // Noise split into a dull part, which lasts, and a bright one.
            var dull: f32 = 0;
            for (0..6) |k| dull += chance(i +% k, side);
            dull /= 6;
            const bright = chance(i +% 3, side) - dull;
            const fall = -3 * std.math.ln10 / s.seconds;
            tail = dull * 2.2 * @exp(fall * t) + bright * 0.8 * @exp(fall * t / s.bright);
            tail *= @min(1, t / s.onset) / @sqrt(s.density);
        }
        if (s.rises) {
            // The other way round, and it stops short.
            const left = @max(0, s.seconds - t);
            tail = chance(i, side) * @exp(-3 * std.math.ln10 / (s.seconds * 0.8) * left) * @min(1, left / 0.004);
        }
        if (s.flutter > 0) {
            const pass = t / s.flutter + @as(f32, @floatFromInt(side)) * 0.11;
            const near = @abs(pass - @round(pass));
            tail *= 0.15 + 2.5 * @max(0, 1 - near * 14);
        }
        return tail;
    }
    /// The energy of a built-in space, about, which its level is measured by.
    fn level(s: *const Space, rate: f32) f32 {
        // What the noise above has on the whole, times what the decay sums to.
        const power: f32 = 0.42;
        const energy = power * s.seconds * rate / 13.8 * @as(f32, if (s.flutter > 0) 0.3 else 1) * @as(f32, if (s.rises) 0.8 else 1);
        return 1 / @sqrt(@max(1, energy));
    }
    /// The response at frame `i`.
    pub fn at(s: Shape, mine: ?*const Impulse, i: usize, rate: f32) Pair {
        const len, const all = s.frames(mine, rate);
        if (i >= len or all == 0) return both(0);
        const j = if (s.reverse) len - 1 - i else i;
        const share = @as(f32, @floatFromInt(j)) / @as(f32, @floatFromInt(len));
        // The end is taken off gently.
        const envelope = @exp(-s.fade * 0.06 * share) * @min(1, (1 - share) * 20);
        const where = @as(f32, @floatFromInt(j)) * 100 / s.stretch;
        const gain = envelope / @sqrt(s.stretch / 100);
        if (s.space < own) {
            const space = &spaces[s.space];
            const n: usize = @intFromFloat(where);
            var y = Pair{ built(space, n, 0, rate), built(space, n, 1, rate) };
            const k = level(space, rate);
            y *= both(k);
            for (space.first) |f| if (@as(usize, @intFromFloat(f[0] * rate / 1000)) == n) {
                y += Pair{ f[1], f[2] } * both(0.35);
            };
            return y * both(gain);
        }
        const x = mine orelse return both(0);
        const there = where * @as(f32, @floatFromInt(x.rate)) / rate;
        const whole: usize = @intFromFloat(there);
        const a = x.at(whole);
        const y = a + (x.at(whole + 1) - a) * both(there - @floor(there));
        // A response of another rate has as much energy at this one.
        return y * both(gain * x.scale * @sqrt(@as(f32, @floatFromInt(x.rate)) / rate));
    }
};

/// A response, ready to convolve with.
const Kernel = struct {
    /// The first block, newest frame last, for the direct part.
    head: [2][block]f32,
    /// The spectra of the blocks after it.
    tail: []Spectrum,
    shape: Shape,
    /// Blocks of the whole response, and how many are worked out.
    blocks: usize = 0,
    built: usize = 0,
    fn done(k: *const Kernel) bool {
        return k.built >= k.blocks;
    }
};

pub const info = Info{ .name = "Fossil", .what = "Convolution", .words = "reverb impulse response ir space file", .mix = 30, .params = &.{
    d.choice("SPACE", &space_names, 2),
    d.range("LENGTH", 1, 100, 100),
    d.knob("FADE", 0),
    d.curved("STRETCH", 50, 200, 100),
    d.toggle("REVERSE", false),
    d.range("PRE MS", 0, 250, 0),
    d.curved("LOW CUT", 20, 1000, 40),
    d.curved("HIGH CUT", 1000, 20000, 20000),
    d.range("WIDTH", 0, 200, 100),
} };

rate: f32,
kernels: [2]Kernel,
active: usize = 0,
/// The spectra of the input that has gone by.
past: []Spectrum,
newest: usize = 0,
sum: Spectrum = std.mem.zeroes(Spectrum),
/// The part of the block that is heard now which came by way of the transform.
out: [2][block]f32 = @splat(@splat(0)),
/// The last two blocks of input, and the last block twice for the direct part.
in: [2][size]f32 = @splat(@splat(0)),
near: [2][size]f32 = @splat(@splat(0)),
at: usize = 0,
/// Blocks that this block adds up.
use: usize = 0,
next: usize = 2,
wet: f32 = 0,
before: d.Line,
late: f32 = 0,
width: f32 = 1,
low: d.Svf = .{},
high: d.Svf = .{},
low_setup: d.Svf.Setup = .{},
high_setup: d.Svf.Setup = .{},
/// The file of one's own. The audio thread takes a new one at a block and
/// gives the old one back, because it never frees memory.
mine: ?*Impulse = null,
files: u32 = 0,
incoming: std.atomic.Value(?*Impulse) = .init(null),
outgoing: std.atomic.Value(?*Impulse) = .init(null),
/// Main thread: the one that was loaded last. It lives until the next one.
latest: ?*Impulse = null,

pub fn init(alloc: std.mem.Allocator, rate: f32) !Fossil {
    const blocks: usize = @min(longest, @as(usize, @intFromFloat(rate * seconds / block)) + 1);
    var kernels: [2]Kernel = undefined;
    var got: usize = 0;
    errdefer for (kernels[0..got]) |k| alloc.free(k.tail);
    for (&kernels) |*k| {
        k.* = .{ .head = @splat(@splat(0)), .tail = try alloc.alloc(Spectrum, blocks), .shape = .{} };
        got += 1;
    }
    const past = try alloc.alloc(Spectrum, blocks);
    errdefer alloc.free(past);
    @memset(std.mem.sliceAsBytes(past), 0);
    return .{ .rate = rate, .kernels = kernels, .past = past, .before = try .init(alloc, rate * 0.26) };
}
pub fn deinit(s: *Fossil, alloc: std.mem.Allocator) void {
    for (s.kernels) |k| alloc.free(k.tail);
    alloc.free(s.past);
    s.before.deinit(alloc);
    for ([_]?*Impulse{ s.mine, s.incoming.raw, s.outgoing.raw }) |x| if (x) |one| one.destroy();
}
/// Main thread. It belongs to this from here on.
pub fn load(s: *Fossil, one: *Impulse) void {
    if (s.outgoing.swap(null, .acquire)) |old| old.destroy();
    // Nobody took the last one.
    if (s.incoming.swap(one, .acq_rel)) |old| old.destroy();
    s.latest = one;
}
fn take(s: *Fossil) void {
    if (s.outgoing.load(.acquire) != null) return;
    const one = s.incoming.swap(null, .acquire) orelse return;
    s.outgoing.store(s.mine, .release);
    s.mine = one;
    s.files +%= 1;
}
pub fn begin(s: *Fossil, p: Reader(info.params), c: *const Clock) void {
    s.take();
    const shape = Shape{
        .space = p.pick("SPACE"),
        .length = @round(p.get("LENGTH")),
        .fade = @round(p.get("FADE")),
        .stretch = @round(p.get("STRETCH")),
        .reverse = p.on("REVERSE"),
        .file = s.files,
    };
    s.set(shape);
    s.late = p.get("PRE MS") * c.rate / 1000;
    s.width = p.part("WIDTH");
    s.low_setup = .init(.high, p.get("LOW CUT"), std.math.sqrt1_2, 0, c.rate);
    s.high_setup = if (d.open(p.get("HIGH CUT"))) .{} else .init(.low, p.get("HIGH CUT"), std.math.sqrt1_2, 0, c.rate);
}
/// Asks for this response. It is there a little later.
fn set(s: *Fossil, shape: Shape) void {
    const now = &s.kernels[s.active];
    if (now.blocks == 0) return s.start(s.active, shape);
    if (std.meta.eql(now.shape, shape)) {
        // Back to what plays: what was being worked out is no longer wanted.
        s.kernels[1 - s.active].blocks = 0;
        return;
    }
    // Until the first one is whole, it is simply begun again.
    if (!now.done()) return s.start(s.active, shape);
    const other = &s.kernels[1 - s.active];
    if (!std.meta.eql(other.shape, shape) or other.blocks == 0) s.start(1 - s.active, shape);
}
fn start(s: *Fossil, which: usize, shape: Shape) void {
    const k = &s.kernels[which];
    k.shape = shape;
    const len = shape.frames(s.mine, s.rate)[0];
    k.blocks = @min(k.tail.len, @max(1, std.math.divCeil(usize, len, block) catch 1));
    k.built = 0;
    // The first echoes are needed at once.
    for (0..@min(k.blocks, 3)) |_| s.build(k);
}
/// One more block of a response.
fn build(s: *Fossil, k: *Kernel) void {
    if (k.done()) return;
    const from = k.built * block;
    var re: [size]f32 = @splat(0);
    var im: [size]f32 = @splat(0);
    for (0..block) |i| {
        const y = k.shape.at(s.mine, from + i, s.rate);
        re[i] = y[0];
        im[i] = y[1];
    }
    if (k.built == 0) {
        for (0..block) |i| {
            k.head[0][block - 1 - i] = re[i];
            k.head[1][block - 1 - i] = im[i];
        }
    } else {
        Fourier.run(&re, &im);
        Fourier.apart(&re, &im, &k.tail[k.built]);
    }
    k.built += 1;
}
/// Adds what the input of so long ago makes of one block of the response.
fn add(s: *Fossil, k: *const Kernel, j: usize, slot: usize) void {
    for (&s.sum, &k.tail[j], &s.past[slot]) |*y, *h, *x| {
        inline for (0..groups) |g| {
            y.re[g] += x.re[g] * h.re[g] - x.im[g] * h.im[g];
            y.im[g] += x.re[g] * h.im[g] + x.im[g] * h.re[g];
        }
    }
}
/// A block of input is full.
fn turn(s: *Fossil) void {
    var k = &s.kernels[s.active];
    var re = s.in[0];
    var im = s.in[1];
    Fourier.run(&re, &im);
    Fourier.apart(&re, &im, &s.past[s.newest]);
    // The second block of the response meets the input that just came.
    if (k.blocks > 1 and k.built > 1) s.add(k, 1, s.newest);
    Fourier.together(&s.sum, &re, &im);
    s.out = .{ re[block..].*, im[block..].* };
    s.sum = std.mem.zeroes(Spectrum);
    s.newest = (s.newest + 1) % s.past.len;
    for (&s.in) |*side| side[0..block].* = side[block..].*;
    // Another response takes over between two blocks, with a short dip.
    const other = &s.kernels[1 - s.active];
    if (other.blocks > 0 and other.done() and !std.meta.eql(other.shape, k.shape) and k.done()) {
        s.active = 1 - s.active;
        k.blocks = 0;
        k = &s.kernels[s.active];
        s.wet = 0;
    }
    s.use = @min(k.blocks, k.built);
    s.next = 2;
}
pub fn tick(s: *Fossil, input: Pair, _: Pair, _: f32) Pair {
    s.before.push(s.high.tick(&s.high_setup, s.low.tick(&s.low_setup, input)));
    const x = s.before.read(s.late);
    const i = s.at;
    var y: Pair = .{ s.out[0][i], s.out[1][i] };
    const k = &s.kernels[s.active];
    inline for (0..2) |side| {
        s.in[side][block + i] = x[side];
        s.near[side][i] = x[side];
        s.near[side][block + i] = x[side];
        const last: *const [block]f32 = s.near[side][i + 1 ..][0..block];
        var direct: V = @splat(0);
        var g: usize = 0;
        while (g < block) : (g += 8) direct += @as(V, last[g..][0..8].*) * @as(V, k.head[side][g..][0..8].*);
        y[side] += @reduce(.Add, direct);
    }
    // A share of the blocks that the next round needs.
    if (s.use > 2) {
        const share = (s.use - 2 + block - 1) / block;
        var n: usize = 0;
        while (n < share and s.next < s.use) : (n += 1) {
            s.add(k, s.next, (s.newest + s.past.len + 1 - s.next) % s.past.len);
            s.next += 1;
        }
    }
    // Every few frames, one more block of a response that is being worked out.
    // That is eight times faster than the song comes to need them.
    if (i % 16 == 0) {
        const other = &s.kernels[1 - s.active];
        if (!k.done()) s.build(k) else if (other.blocks > 0 and !other.done()) s.build(other);
    }
    s.at += 1;
    if (s.at == block) {
        s.at = 0;
        s.turn();
    }
    s.wet = @min(1, s.wet + 1.0 / 256.0);
    return d.widen(y, s.width) * both(s.wet);
}
/// The loudest point of each of so many stretches of the response, for a picture
/// of it. Main thread: `mine` is what was loaded last.
pub fn outline(shape: Shape, mine: ?*const Impulse, rate: f32, out: []f32) void {
    const all = shape.frames(mine, rate)[1];
    for (out, 0..) |*y, i| {
        y.* = 0;
        if (all == 0) continue;
        const from = i * all / out.len;
        const to = (i + 1) * all / out.len;
        const step = @max(1, (to - from) / 24);
        var at = from;
        while (at < to) : (at += step) y.* = @max(y.*, d.loudest(shape.at(mine, at, rate)));
    }
    var top: f32 = 1e-9;
    for (out) |v| top = @max(top, v);
    for (out) |*v| v.* = @min(1, v.* / top);
}
