//! The network does not hear the sound itself. It gets two seconds of it at a
//! time, taken apart into 128 narrow bands, and each band into short spectra. For
//! each part of the music it answers with a mask, which says how much of all this
//! belongs to it. Here is the way there and the way back.
//!
//! The filters come with the network, and are long. So both ways lead through one
//! large spectrum of the whole piece, in which every band only takes a few steps.
const std = @import("std");
const Bank = @This();

/// Frames of a piece at `rate`, and of what a band has instead.
pub const rate = 48000;
pub const length = 96000;
const factor = 60;
const slow = length / factor;
pub const bands = 128;
/// The large spectrum, and the one of a single band.
const long = 122880;
const short = long / factor;
/// The short spectra of a band.
const size = 32;
const hop = 8;
pub const moments = slow / hop + 1;
/// Left and right, and the two halves of every complex number.
pub const lines = 2 * size * 2;
pub const streams = 4;
/// Numbers that go into the network, and into one mask.
pub const inputs = lines * moments * bands;
/// How far a band reaches from its middle on the way back, in steps of the large
/// spectrum.
const reach = 1088;
/// What is weaker than this in a filter is left out.
const floor = 1e-3;
const wide = 16;
const V = @Vector(wide, f32);

extern fn vDSP_DFT_zop_CreateSetup(previous: ?*anyopaque, n: c_ulong, direction: c_int) ?*anyopaque;
extern fn vDSP_DFT_DestroySetup(setup: *anyopaque) void;
extern fn vDSP_DFT_Execute(setup: *anyopaque, re: [*]const f32, im: [*]const f32, to_re: [*]f32, to_im: [*]f32) void;
extern fn dispatch_apply_f(n: usize, queue: ?*anyopaque, ctx: ?*anyopaque, work: *const fn (?*anyopaque, usize) callconv(.c) void) void;
/// Does something so many times, on all cores at once, and waits for it.
pub fn each(n: usize, ctx: anytype, comptime f: fn (@TypeOf(ctx), usize) void) void {
    const Work = struct {
        fn go(p: ?*anyopaque, i: usize) callconv(.c) void {
            f(@as(*const @TypeOf(ctx), @ptrCast(@alignCast(p))).*, i);
        }
    };
    dispatch_apply_f(n, null, @ptrCast(@constCast(&ctx)), Work.go);
}

/// Complex numbers.
const Wave = struct {
    re: []f32,
    im: []f32,
    fn of(room: []f32) Wave {
        return .{ .re = room[0 .. room.len / 2], .im = room[room.len / 2 ..] };
    }
    fn clear(x: Wave) void {
        @memset(x.re, 0);
        @memset(x.im, 0);
    }
};
const Transform = struct {
    setup: *anyopaque,
    fn init(n: usize, back: bool) !Transform {
        return .{ .setup = vDSP_DFT_zop_CreateSetup(null, n, if (back) -1 else 1) orelse return error.OutOfMemory };
    }
    fn deinit(t: Transform) void {
        vDSP_DFT_DestroySetup(t.setup);
    }
    fn run(t: Transform, from: Wave, to: Wave) void {
        vDSP_DFT_Execute(t.setup, from.re.ptr, from.im.ptr, to.re.ptr, to.im.ptr);
    }
};

/// As they come with the network: what each band lets through and what makes up for
/// the steps between its values on the way back, both around their middle, and the
/// frequency that the band is about.
pub const Filters = struct {
    pub const long_in = 48000;
    pub const long_out = 12000;
    in: []const f32,
    out: []const f32,
    middle: []const f32,
};
/// One of the steps of the large spectrum that a band takes, and how much of it.
const Way = struct { from: usize, gains: []f32 };

arena: std.heap.ArenaAllocator,
there: Transform,
back: Transform,
short_there: Transform,
short_back: Transform,
in: [bands]Way,
/// The same for the way back, around the middle of the band.
out: [bands][]f32,
middle: [bands]isize,
/// Brings the middle of a band down to zero, and up again by the part of it that
/// is no whole step.
down: [bands]Wave,
up: [bands]Wave,
window: [size]f32,
/// Makes up for the windows that overlap.
even: [slow]f32,
/// Room for both sides on their way in, and for all parts on their way back.
desk_in: [2][]f32,
desk_out: [2 * streams][]f32,

pub fn init(alloc: std.mem.Allocator, filters: Filters) !*Bank {
    std.debug.assert(filters.in.len == bands * Filters.long_in and filters.out.len == Filters.long_out and filters.middle.len == bands);
    const b = try alloc.create(Bank);
    errdefer alloc.destroy(b);
    b.arena = .init(alloc);
    errdefer b.arena.deinit();
    const a = b.arena.allocator();
    b.there = try .init(long, false);
    errdefer b.there.deinit();
    b.back = try .init(long, true);
    errdefer b.back.deinit();
    b.short_there = try .init(short, false);
    errdefer b.short_there.deinit();
    b.short_back = try .init(short, true);
    errdefer b.short_back.deinit();
    for (&b.window, 0..) |*x, i| x.* = @floatCast((0.5 - 0.5 * @cos(2 * std.math.pi * fl(i) / size)) / @sqrt(fl(size)));
    var sums: [slow + size]f32 = @splat(0);
    for (0..moments) |t| for (&b.window, 0..) |g, i| {
        sums[t * hop + i] += g * g * size;
    };
    for (&b.even, sums[size / 2 ..][0..slow]) |*x, s| x.* = 1 / s;
    for (&b.in, &b.out, &b.down, &b.up) |*in, *out, *down, *up| {
        // The first band can reach over all of it.
        in.* = .{ .from = 0, .gains = try a.alloc(f32, long / 2 + 1) };
        out.* = try a.alloc(f32, 2 * reach);
        down.* = .of(try a.alloc(f32, 2 * slow));
        up.* = .of(try a.alloc(f32, 2 * slow));
    }
    for (&b.desk_in) |*x| x.* = try a.alloc(f32, 4 * long + 2 * slow * bands);
    for (&b.desk_out) |*x| x.* = try a.alloc(f32, 4 * long + 2 * (slow + size) * bands);
    // The bands share the desks, four of them at one.
    each(2 * streams, .{ b, filters }, struct {
        fn f(c: struct { *Bank, Filters }, desk: usize) void {
            var k = desk;
            while (k < bands) : (k += 2 * streams) c[0].prepare(c[1], k, c[0].desk_out[desk]);
        }
    }.f);
    return b;
}
pub fn deinit(b: *Bank) void {
    for ([_]Transform{ b.there, b.back, b.short_there, b.short_back }) |t| t.deinit();
    const alloc = b.arena.child_allocator;
    b.arena.deinit();
    alloc.destroy(b);
}
fn prepare(b: *Bank, filters: Filters, k: usize, desk: []f32) void {
    const x = Wave.of(desk[0 .. 2 * long]);
    const y = Wave.of(desk[2 * long .. 4 * long]);
    x.clear();
    // The middle of the filter is no delay.
    const middle = Filters.long_in / 2;
    for (filters.in[k * Filters.long_in ..][0..Filters.long_in], 0..) |v, i| x.re[(i + long - middle) % long] = v;
    b.there.run(x, y);
    const half = long / 2;
    var top: f32 = 0;
    for (y.re[0 .. half + 1]) |v| top = @max(top, @abs(v));
    var first: usize = 0;
    while (first < half and @abs(y.re[first]) < top * floor) first += 1;
    var last: usize = half;
    while (last > first and @abs(y.re[last]) < top * floor) last -= 1;
    const in = &b.in[k];
    in.from = first;
    in.gains = in.gains[0 .. last + 1 - first];
    // Twice as much, because the negative frequencies are left out.
    for (in.gains, y.re[first .. last + 1], first..) |*to, v, q| to.* = v / long * @as(f32, if (q == 0 or q == half) 1 else 2);

    const hertz: f64 = filters.middle[k];
    const steps = hertz * long / rate;
    const rest = steps - @round(steps);
    b.middle[k] = @intFromFloat(@round(steps));
    for (0..slow) |m| {
        const down = @mod(hertz * fl(m) * factor / rate, 1.0) * 2 * std.math.pi;
        b.down[k].re[m] = @floatCast(@cos(down));
        b.down[k].im[m] = @floatCast(-@sin(down));
        const up = rest * fl(m) / short * 2 * std.math.pi;
        b.up[k].re[m] = @floatCast(@cos(up));
        b.up[k].im[m] = @floatCast(@sin(up));
    }
    x.clear();
    for (filters.out, 0..) |v, i| {
        const d = @as(isize, @intCast(i)) - Filters.long_out / 2;
        const turn = rest * @as(f64, @floatFromInt(d)) / long * 2 * std.math.pi;
        const at: usize = @intCast(@mod(d, long));
        x.re[at] = v * @as(f32, @floatCast(@cos(turn))) * factor / long;
        x.im[at] = v * @as(f32, @floatCast(@sin(turn))) * factor / long;
    }
    b.there.run(x, y);
    for (b.out[k], 0..) |*to, i| to.* = y.re[(i + long - reach) % long];
}

/// A piece of the sound, left and right, becomes what the network hears: lines by
/// moments by bands.
pub fn split(b: *const Bank, sound: [2][]const f32, features: []f32) void {
    each(2, .{ b, sound, features }, struct {
        fn f(c: struct { *const Bank, [2][]const f32, []f32 }, side: usize) void {
            c[0].splitOne(c[1][side], c[2][side * inputs / 2 ..][0 .. inputs / 2], c[0].desk_in[side]);
        }
    }.f);
}
fn splitOne(b: *const Bank, sound: []const f32, features: []f32, desk: []f32) void {
    const x = Wave.of(desk[0 .. 2 * long]);
    const y = Wave.of(desk[2 * long .. 4 * long]);
    const s = Wave.of(desk[4 * long ..]);
    x.clear();
    @memcpy(x.re[0..length], sound);
    b.there.run(x, y);
    each(bands, .{ b, y, s }, struct {
        fn f(c: struct { *const Bank, Wave, Wave }, k: usize) void {
            c[0].take(c[1], c[2], k);
        }
    }.f);
    for (0..moments) |t| {
        var re: Rows = undefined;
        var im: Rows = undefined;
        for (0..size) |i| {
            // At both ends the sound is mirrored.
            const at = @abs(@as(isize, @intCast(t * hop + i)) - size / 2);
            const row = (if (at < slow) at else 2 * (slow - 1) - at) * bands;
            const g = b.window[i];
            for (&re[turned[i]], &im[turned[i]], s.re[row..][0..bands], s.im[row..][0..bands]) |*r, *j, p, q| {
                r.* = p * g;
                j.* = q * g;
            }
        }
        small(&re, &im, false);
        for (0..size) |f| {
            features[(2 * f * moments + t) * bands ..][0..bands].* = re[f];
            features[((2 * f + 1) * moments + t) * bands ..][0..bands].* = im[f];
        }
    }
}
/// What one band has of the large spectrum, as slow values around zero.
fn take(b: *const Bank, spectrum: Wave, to: Wave, k: usize) void {
    var folded: [2][short]f32 = @splat(@splat(0));
    const w = &b.in[k];
    var i: usize = 0;
    while (i < w.gains.len) {
        const q = w.from + i;
        const at = q % short;
        const n = @min(w.gains.len - i, short - at);
        for (folded[0][at..][0..n], folded[1][at..][0..n], spectrum.re[q..][0..n], spectrum.im[q..][0..n], w.gains[i..][0..n]) |*r, *j, p, m, g| {
            r.* += p * g;
            j.* += m * g;
        }
        i += n;
    }
    var e: [2][short]f32 = undefined;
    b.short_back.run(.{ .re = &folded[0], .im = &folded[1] }, .{ .re = &e[0], .im = &e[1] });
    const down = b.down[k];
    for (0..slow) |m| {
        to.re[m * bands + k] = e[0][m] * down.re[m] - e[1][m] * down.im[m];
        to.im[m * bands + k] = e[0][m] * down.im[m] + e[1][m] * down.re[m];
    }
}
/// What the network has heard, and its masks, one after the other, become the left
/// and the right side of every part.
pub fn join(b: *const Bank, features: []const f32, masks: []const f32, to: *const [2 * streams][]f32) void {
    each(2 * streams, .{ b, features, masks, to }, struct {
        fn f(c: struct { *const Bank, []const f32, []const f32, *const [2 * streams][]f32 }, i: usize) void {
            const n = inputs / 2;
            c[0].joinOne(c[1][i % 2 * n ..][0..n], c[2][i * n ..][0..n], c[3][i], c[0].desk_out[i]);
        }
    }.f);
}
fn joinOne(b: *const Bank, features: []const f32, mask: []const f32, to: []f32, desk: []f32) void {
    const x = Wave.of(desk[0 .. 2 * long]);
    const y = Wave.of(desk[2 * long .. 4 * long]);
    const all = Wave.of(desk[4 * long ..]);
    all.clear();
    for (0..moments) |t| {
        var re: Rows = undefined;
        var im: Rows = undefined;
        for (0..size) |f| {
            const r = (2 * f * moments + t) * bands;
            const j = r + moments * bands;
            for (&re[turned[f]], &im[turned[f]], features[r..][0..bands], features[j..][0..bands], mask[r..][0..bands], mask[j..][0..bands]) |*pr, *pj, a, d, g, h| {
                pr.* = a * g - d * h;
                pj.* = a * h + d * g;
            }
        }
        small(&re, &im, true);
        for (0..size) |i| {
            const row = (t * hop + i) * bands;
            const g = b.window[i];
            for (all.re[row..][0..bands], all.im[row..][0..bands], &re[i], &im[i]) |*r, *j, a, d| {
                r.* += a * g;
                j.* += d * g;
            }
        }
    }
    x.clear();
    for (0..bands) |k| {
        var e: [2][short]f32 = @splat(@splat(0));
        const up = b.up[k];
        for (0..slow) |m| {
            const g = b.even[m];
            const r = all.re[(m + size / 2) * bands + k] * g;
            const j = all.im[(m + size / 2) * bands + k] * g;
            e[0][m] = r * up.re[m] - j * up.im[m];
            e[1][m] = r * up.im[m] + j * up.re[m];
        }
        var z: [2][short]f32 = undefined;
        b.short_there.run(.{ .re = &e[0], .im = &e[1] }, .{ .re = &z[0], .im = &z[1] });
        for (b.out[k], 0..) |g, i| {
            const q = (i + short - reach) % short;
            const at: usize = @intCast(@mod(b.middle[k] + @as(isize, @intCast(i)) - reach, long));
            x.re[at] += z[0][q] * g;
            x.im[at] += z[1][q] * g;
        }
    }
    b.back.run(x, y);
    @memcpy(to, y.re[0..length]);
}

const Rows = [size][bands]f32;
const turned = blk: {
    var t: [size]u8 = undefined;
    for (&t, 0..) |*x, i| x.* = @bitReverse(@as(u5, i));
    break :blk t;
};
const angles = blk: {
    var t: [size / 2][2]f32 = undefined;
    for (&t, 0..) |*x, i| {
        const a: f64 = std.math.pi * @as(f64, i) / (size / 2);
        x.* = .{ @floatCast(@cos(a)), @floatCast(@sin(a)) };
    }
    break :blk t;
};
/// A short spectrum of all bands at once, or the way back from it. The rows come in
/// turned order and leave in their own.
fn small(re: *Rows, im: *Rows, comptime back: bool) void {
    comptime var half: usize = 1;
    inline while (half < size) : (half *= 2) {
        var at: usize = 0;
        while (at < size) : (at += 2 * half) for (0..half) |j| {
            const angle = angles[j * (size / 2 / half)];
            const c: V = @splat(angle[0]);
            const s: V = @splat(if (back) angle[1] else -angle[1]);
            const a = at + j;
            const b = a + half;
            var k: usize = 0;
            while (k < bands) : (k += wide) {
                const xr: V = re[b][k..][0..wide].*;
                const xi: V = im[b][k..][0..wide].*;
                const yr = xr * c - xi * s;
                const yi = xr * s + xi * c;
                const ar: V = re[a][k..][0..wide].*;
                const ai: V = im[a][k..][0..wide].*;
                re[a][k..][0..wide].* = ar + yr;
                im[a][k..][0..wide].* = ai + yi;
                re[b][k..][0..wide].* = ar - yr;
                im[b][k..][0..wide].* = ai - yi;
            }
        };
    }
}
fn fl(v: usize) f64 {
    return @floatFromInt(v);
}
