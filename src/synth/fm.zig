//! The FM engine of GLIESE_710: ten operators and forty ways to wire them.
//! Operators run from the last to the first. A cable that points backwards
//! carries the sample before, which is how feedback and cross-modulation work.
const std = @import("std");
const m = @import("math.zig");
const Fm = @This();
pub const operators = 10;
pub const algorithms = table.len;
pub const Wave = enum { sine, triangle, saw, square, pulse, noise, all_wide, all_narrow, odd_wide, odd_narrow, res_wide, res_narrow };
pub const Params = struct {
    algorithm: usize = 0,
    /// Towards the next algorithm.
    morph: f32 = 0,
    wave: Wave = .sine,
    skirt: f32 = 0.35,
    peak: f32 = 0.25,
    /// How much every modulator is heard by what it modulates.
    index: f32 = 1,
    feedback: [operators]f32 = @splat(0),
    ratio: [operators]f32 = @splat(1),
    level: [operators]f32 = @splat(1),
};
const Algorithm = struct { u10, [operators]u10 };
fn alg(comptime carriers: u10, comptime links: []const [2]u10) Algorithm {
    var a = Algorithm{ carriers, @splat(0) };
    for (links) |l| a[1][l[0]] = l[1];
    return a;
}
/// The operators that are heard, then for each operator what modulates it.
const table = [_]Algorithm{
    alg(0x001, &.{ .{ 0, 0x002 }, .{ 1, 0x004 }, .{ 2, 0x008 }, .{ 3, 0x010 }, .{ 4, 0x020 }, .{ 5, 0x040 }, .{ 6, 0x080 }, .{ 7, 0x100 }, .{ 8, 0x200 } }),
    alg(0x021, &.{ .{ 0, 0x002 }, .{ 1, 0x004 }, .{ 2, 0x008 }, .{ 3, 0x010 }, .{ 5, 0x040 }, .{ 6, 0x080 }, .{ 7, 0x100 }, .{ 8, 0x200 } }),
    alg(0x049, &.{ .{ 0, 0x002 }, .{ 1, 0x004 }, .{ 3, 0x010 }, .{ 4, 0x020 }, .{ 6, 0x080 }, .{ 7, 0x100 }, .{ 8, 0x200 } }),
    alg(0x155, &.{ .{ 0, 0x002 }, .{ 2, 0x008 }, .{ 4, 0x020 }, .{ 6, 0x080 }, .{ 8, 0x200 } }),
    alg(0x001, &.{.{ 0, 0x3fe }}),
    alg(0x3ff, &.{}),
    alg(0x003, &.{ .{ 1, 0x004 }, .{ 2, 0x008 }, .{ 3, 0x010 }, .{ 4, 0x020 }, .{ 5, 0x040 }, .{ 6, 0x080 }, .{ 7, 0x100 }, .{ 8, 0x200 } }),
    alg(0x0a9, &.{ .{ 0, 0x002 }, .{ 2, 0x002 }, .{ 4, 0x002 } }),
    alg(0x006, &.{ .{ 0, 0x001 }, .{ 1, 0x001 }, .{ 2, 0x001 } }),
    alg(0x003, &.{ .{ 0, 0x002 }, .{ 1, 0x001 } }),
    alg(0x081, &.{ .{ 0, 0x00e }, .{ 4, 0x070 } }),
    alg(0x3f1, &.{ .{ 0, 0x002 }, .{ 1, 0x00c } }),
    alg(0x3f9, &.{ .{ 1, 0x002 }, .{ 2, 0x004 } }),
    alg(0x3f9, &.{.{ 0, 0x006 }}),
    alg(0x3f1, &.{ .{ 0, 0x00a }, .{ 2, 0x002 } }),
    alg(0x3df, &.{.{ 5, 0x040 }}),
    alg(0x3fd, &.{.{ 0, 0x002 }}),
    alg(0x3f9, &.{ .{ 0, 0x004 }, .{ 1, 0x004 } }),
    alg(0x3f7, &.{ .{ 0, 0x008 }, .{ 1, 0x008 }, .{ 2, 0x008 } }),
    alg(0x003, &.{}),
    alg(0x3f9, &.{ .{ 0, 0x002 }, .{ 1, 0x004 } }),
    alg(0x3fb, &.{.{ 1, 0x008 }}),
    alg(0x3f1, &.{.{ 0, 0x00e }}),
    alg(0x001, &.{.{ 0, 0x0aa }}),
    alg(0x015, &.{ .{ 0, 0x002 }, .{ 2, 0x002 }, .{ 4, 0x002 } }),
    alg(0x031, &.{ .{ 0, 0x00e }, .{ 5, 0x060 } }),
    alg(0x3c1, &.{.{ 3, 0x070 }}),
    alg(0x001, &.{.{ 0, 0x07e }}),
    alg(0x3e1, &.{ .{ 0, 0x002 }, .{ 1, 0x00c }, .{ 4, 0x010 } }),
    alg(0x3e1, &.{ .{ 0, 0x002 }, .{ 1, 0x004 }, .{ 2, 0x008 }, .{ 3, 0x010 } }),
    alg(0x3f1, &.{.{ 1, 0x00e }}),
    alg(0x031, &.{ .{ 0, 0x00e }, .{ 4, 0x060 } }),
    alg(0x049, &.{ .{ 0, 0x002 }, .{ 1, 0x00c }, .{ 3, 0x070 } }),
    alg(0x001, &.{ .{ 0, 0x3fe }, .{ 1, 0x3fd }, .{ 2, 0x3fb }, .{ 3, 0x3f7 }, .{ 4, 0x3ef }, .{ 5, 0x3df }, .{ 6, 0x3bf }, .{ 7, 0x37f }, .{ 8, 0x2ff }, .{ 9, 0x1ff } }),
    alg(0x1ff, &.{ .{ 0, 0x200 }, .{ 1, 0x200 }, .{ 2, 0x200 }, .{ 3, 0x200 }, .{ 4, 0x200 }, .{ 5, 0x200 }, .{ 6, 0x200 }, .{ 7, 0x200 }, .{ 8, 0x200 } }),
    alg(0x001, &.{ .{ 0, 0x002 }, .{ 1, 0x004 }, .{ 2, 0x008 }, .{ 3, 0x010 }, .{ 4, 0x020 }, .{ 5, 0x040 }, .{ 6, 0x080 }, .{ 7, 0x100 }, .{ 8, 0x001 } }),
    alg(0x3f3, &.{ .{ 0, 0x002 }, .{ 1, 0x001 }, .{ 2, 0x008 }, .{ 3, 0x004 } }),
    alg(0x091, &.{ .{ 0, 0x006 }, .{ 1, 0x004 }, .{ 3, 0x030 }, .{ 4, 0x020 }, .{ 6, 0x300 }, .{ 7, 0x200 } }),
    alg(0x001, &.{ .{ 0, 0x00e }, .{ 1, 0x010 }, .{ 2, 0x020 }, .{ 3, 0x040 }, .{ 5, 0x080 }, .{ 7, 0x100 }, .{ 9, 0x200 } }),
    alg(0x3ff, &.{}),
};
/// The settings, and one cycle of the operators' wave when it takes many partials.
pub const Setup = struct {
    const size = 2048;
    p: Params = .{},
    a: Algorithm = table[0],
    b: Algorithm = table[1],
    /// Operators that no other modulates in this algorithm. Feedback belongs to them.
    tops: u10 = 0,
    cycle: [size + 1]f32 = undefined,
    known: ?struct { Wave, f32, f32 } = null,
    pub fn set(s: *Setup, p: Params) void {
        s.p = p;
        s.p.algorithm = @min(p.algorithm, table.len - 1);
        s.a = table[s.p.algorithm];
        s.b = table[(s.p.algorithm + 1) % table.len];
        s.tops = 0;
        for (s.a[1], 0..) |from, i| if (from == 0) {
            s.tops |= @as(u10, 1) << @intCast(i);
        };
        if (@backingInt(p.wave) < @backingInt(Wave.all_wide)) return;
        if (s.known) |k| if (k[0] == p.wave and k[1] == p.skirt and k[2] == p.peak) return;
        s.known = .{ p.wave, p.skirt, p.peak };
        s.build();
    }
    fn build(s: *Setup) void {
        const p = &s.p;
        const narrow = p.wave == .all_narrow or p.wave == .odd_narrow or p.wave == .res_narrow;
        const odd = p.wave == .odd_wide or p.wave == .odd_narrow;
        const resonant = p.wave == .res_wide or p.wave == .res_narrow;
        const last: usize = if (narrow) 12 else 24;
        const centre = 1 + p.peak * m.fl(last - 1);
        const width: f32 = if (narrow) 1.35 else 2.25;
        var norm: f32 = 0;
        @memset(&s.cycle, 0);
        for (1..last + 1) |h| {
            if (odd and h % 2 == 0) continue;
            var gain = 1 / std.math.pow(f32, m.fl(h), 0.25 + p.skirt * 2.75);
            if (resonant) {
                const d = (m.fl(h) - centre) / width;
                gain *= 0.25 + 1.75 * @exp(-0.5 * d * d);
            }
            norm += gain;
            for (&s.cycle, 0..) |*x, i| x.* += gain * sines[i * h % size];
        }
        for (&s.cycle) |*x| x.* = m.clamp(x.* / norm * 2.2, -1, 1);
    }
    const sines = blk: {
        @setEvalBranchQuota(size * 4);
        var a: [size]f32 = undefined;
        for (&a, 0..) |*x, i| x.* = @sin(@as(f32, i) * std.math.tau / size);
        break :blk a;
    };
};

phase: [operators]f32 = @splat(0),
last: [operators]f32 = @splat(0),
raw: [operators]f32 = @splat(0),
seed: u32 = 0x6d2b79f5,

pub fn restart(v: *Fm) void {
    v.phase = @splat(0);
    v.last = @splat(0);
    v.raw = @splat(0);
}
fn wave(v: *Fm, s: *const Setup, p: f32) f32 {
    return switch (s.p.wave) {
        .sine => @sin(p * m.tau),
        .triangle => 1 - 4 * @abs(p - 0.5),
        .saw => 2 * p - 1,
        .square => if (p < 0.5) 1 else -1,
        .pulse => if (p < 0.25) 1 else -1,
        .noise => m.bipolar(&v.seed),
        else => {
            const at = p * Setup.size;
            const i: usize = @min(Setup.size - 1, @as(usize, @intFromFloat(at)));
            return m.lerp(s.cycle[i], s.cycle[i + 1], at - m.fl(i));
        },
    };
}
fn sum(mask: u10, x: *const [operators]f32) f32 {
    var bits = mask;
    var total: f32 = 0;
    while (bits != 0) : (bits &= bits - 1) total += x[@ctz(bits)];
    return total;
}
/// `index` scales the modulation for this frame, on top of the setting.
pub fn tick(v: *Fm, s: *const Setup, hz: f32, index: f32, rate: f32) f32 {
    const p = &s.p;
    const depth = p.index * index * m.pi;
    var i: usize = operators;
    while (i > 0) {
        i -= 1;
        var into = sum(s.a[1][i], &v.last);
        if (p.morph > 0) into = m.lerp(into, sum(s.b[1][i], &v.last), p.morph);
        const x = v.wave(s, m.wrap(v.phase[i] + (into * depth + p.feedback[i] * m.pi * v.raw[i]) / m.tau));
        v.phase[i] = m.wrap(v.phase[i] + hz * p.ratio[i] / rate);
        v.raw[i] = x;
        v.last[i] = x * p.level[i];
    }
    const out = sum(s.a[0], &v.last) / m.fl(@popCount(s.a[0]));
    return if (p.morph > 0) m.lerp(out, sum(s.b[0], &v.last) / m.fl(@popCount(s.b[0])), p.morph) else out;
}
