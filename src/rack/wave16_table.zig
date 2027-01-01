//! Immutable Wave 16 oscillator data. Only create/destroy need an allocator.
//! Spectra use Fourier-series coefficients, so rebuilding a shorter cycle
//! needs neither a gain correction nor a new normalization pass.
const std = @import("std");
const Table = @This();

pub const size = 2048;
pub const most = 256;
pub const Frame = [size]f32;
pub const Warp = enum { none, stretch, shift, comb, disperse };
pub const Norm = enum { none, peak, rms };
pub const levels = 11;
const half = size / 2;
const Bin = std.math.Complex(f32);
const Wide = std.math.Complex(f64);
const zero = Bin.init(0, 0);
const octaves = blk: {
    var items: [levels]struct { start: usize, bits: u4, harmonics: usize } = undefined;
    var start: usize = 0;
    for (&items, 0..) |*o, i| {
        o.bits = @intCast(std.math.clamp(13 - i, 7, 11));
        o.start = start;
        o.harmonics = @min(half - 1, @as(usize, half) >> @intCast(i));
        start += @as(usize, 1) << o.bits;
    }
    break :blk items;
};

const Cycle = struct {
    data: [octaves[levels - 1].start + 128]f32,
    bins: [half]Bin,
};
/// Shared serially by the oscillator pairs. A UI preview needs its own scratch.
pub const Scratch = struct {
    work: [half]Bin = undefined,
};

allocator: std.mem.Allocator,
cycles: []Cycle,

pub fn count(t: *const Table) usize {
    return t.cycles.len;
}

pub fn create(a: std.mem.Allocator, input: []const f32, norm: Norm) !*Table {
    if (input.len == 0 or input.len % size != 0 or input.len > size * most) return error.InvalidFrameCount;
    const t = try a.create(Table);
    errdefer a.destroy(t);
    const cycles = try a.alloc(Cycle, input.len / size);
    errdefer a.free(cycles);
    var scratch: Scratch = undefined;
    for (cycles, 0..) |*c, i| {
        try prepare(c, input[i * size ..][0..size], norm);
        for (octaves[1..]) |o| {
            @memset(&scratch.work, zero);
            @memcpy(scratch.work[1 .. o.harmonics + 1], c.bins[1 .. o.harmonics + 1]);
            inverse(c.data[o.start..], &scratch, o.bits);
        }
    }
    t.* = .{ .allocator = a, .cycles = cycles };
    return t;
}

pub fn destroy(t: *Table) void {
    const a = t.allocator;
    a.free(t.cycles);
    a.destroy(t);
}

fn f(i: anytype) f32 {
    return @floatFromInt(i);
}

const roots = blk: {
    @setEvalBranchQuota(50000);
    var w: [half]Wide = undefined;
    for (&w, 0..) |*r, i| {
        const angle = std.math.tau * @as(f64, @floatFromInt(i)) / size;
        r.* = Wide.init(@cos(angle), @sin(angle));
    }
    break :blk w;
};
/// Unit-circle roots packed consecutively per butterfly stage, also used
/// by the real-output packing step.
const phases = blk: {
    @setEvalBranchQuota(50000);
    var w: [size]Bin = undefined;
    w[0] = Bin.init(1, 0);
    var stride: usize = 1;
    while (stride < size) : (stride *= 2) {
        for (0..stride) |k| {
            const z = roots[k * half / stride];
            w[stride + k] = Bin.init(@floatCast(z.re), @floatCast(z.im));
        }
    }
    break :blk w;
};

fn prepare(c: *Cycle, input: *const Frame, norm: Norm) !void {
    // Removing the mean of even and odd samples separately is the projection
    // that removes both bin 0 (DC) and bin N/2 (alternating polarity).
    var mean = [2]f64{ 0, 0 };
    for (input, 0..) |v, i| {
        if (!std.math.isFinite(v) or @abs(v) > 1e10) return error.InvalidSample;
        mean[i & 1] += v;
    }
    mean[0] /= half;
    mean[1] /= half;
    var peak: f64 = 0;
    var power: f64 = 0;
    for (input, 0..) |v, i| {
        const x = v - mean[i & 1];
        peak = @max(peak, @abs(x));
        power += x * x;
    }
    const rms = @sqrt(power / size);
    const gain: f64 = switch (norm) {
        .none => 1,
        .peak => if (peak < 1e-6) 1 else 1 / peak,
        .rms => if (rms < 1e-6) 1 else 0.5 / rms,
    };
    var spectrum: [size]Wide = undefined;
    for (input, 0..) |v, i| {
        const x = (v - mean[i & 1]) * gain;
        c.data[i] = @floatCast(x);
        spectrum[@bitReverse(@as(u11, @intCast(i)))] = Wide.init(x / size, 0);
    }
    var step: usize = 1;
    while (step < size) : (step *= 2) {
        var start: usize = 0;
        while (start < size) : (start += step * 2) {
            for (0..step) |k| {
                const a = spectrum[start + k];
                const b = spectrum[start + k + step].mul(roots[k * half / step].conjugate());
                spectrum[start + k] = a.add(b);
                spectrum[start + k + step] = a.sub(b);
            }
        }
    }
    c.bins[0] = zero;
    for (c.bins[1..], spectrum[1..half]) |*dst, z| dst.* = Bin.init(@floatCast(z.re), @floatCast(z.im));
}

/// Pack the even samples into the real part and odd samples into the
/// imaginary part. One half-width complex inverse yields the whole cycle.
/// DC and Nyquist are always absent. The middle pair is self-conjugate.
fn inverse(dst: []f32, scratch: *Scratch, bits: u4) void {
    @setFloatMode(.optimized);
    const n = @as(usize, 1) << (bits - 1);
    const work = scratch.work[0..n];
    work[0] = zero;
    for (1..n / 2 + 1) |k| {
        const a = work[k];
        const b = work[n - k].conjugate();
        const even = a.add(b);
        const odd = a.sub(b).mul(phases[n + k]);
        work[k] = Bin.init(even.re - odd.im, even.im + odd.re);
        work[n - k] = Bin.init(even.re + odd.im, odd.re - even.im);
    }
    // Decimation in frequency. The final unshuffle doubles as unpacking.
    var step = n / 2;
    while (step != 0) : (step /= 2) {
        var start: usize = 0;
        while (start < n) : (start += step * 2) {
            const a = work[start..][0..step];
            const b = work[start + step ..][0..step];
            for (a, b, phases[step .. step * 2]) |*x, *y, z| {
                const sum = x.add(y.*);
                y.* = x.sub(y.*).mul(z);
                x.* = sum;
            }
        }
    }
    for (work, 0..) |v, i| {
        const j = @as(usize, @bitReverse(@as(u10, @intCast(i))) >> @intCast(11 - bits)) * 2;
        dst[j] = v.re;
        dst[j + 1] = v.im;
    }
}

/// Start the transition one octave before a level's highest harmonic can
/// reach Nyquist. The last level keeps just the fundamental up to 0.45 fs.
pub fn mip(hz: f32, rate: f32) f32 {
    if (!std.math.isFinite(hz) or !std.math.isFinite(rate) or rate <= 0) return levels;
    const x = @abs(hz) / rate;
    if (x >= 0.5) return levels;
    if (x >= 0.25) return 10 + @max(0, (x - 0.45) * 20);
    if (x <= 1.0 / 4096.0) return 0;
    return @log2(x * 4096);
}

inline fn mix(a: f32, b: f32, t: f32) f32 {
    return a + (b - a) * t;
}

inline fn lookup(data: [*]const f32, bits: u4, phase: u32) f32 {
    const shift: u5 = @intCast(32 - @as(u6, bits));
    const k = phase >> shift;
    const j = (phase +% (@as(u32, 1) << shift)) >> shift;
    const frac = f(phase << bits) * (1.0 / 4294967296.0);
    return mix(data[k], data[j], frac);
}

pub inline fn read(frame: *const Frame, phase: u32) f32 {
    return lookup(frame, 11, phase);
}

/// Use exactly the bit count returned by warpShort for this frame.
pub inline fn readShort(frame: *const Frame, bits: u4, phase: u32) f32 {
    return lookup(frame, bits, phase);
}

const Morph = struct {
    a: *const Cycle,
    b: *const Cycle,
    t: f32,

    fn init(table: *const Table, pos: f32) Morph {
        const last = table.count() - 1;
        const at = @min(@max(pos, 0), 1) * f(last);
        const i: usize = @intFromFloat(at);
        return .{ .a = &table.cycles[i], .b = &table.cycles[@min(i + 1, last)], .t = at - f(i) };
    }

    inline fn atLevel(m: Morph, level: usize, phase: u32) f32 {
        const o = octaves[level];
        const a = lookup(m.a.data[o.start..].ptr, o.bits, phase);
        if (m.t == 0) return a;
        return mix(a, lookup(m.b.data[o.start..].ptr, o.bits, phase), m.t);
    }

    inline fn bin(m: Morph, i: usize) Bin {
        if (i >= half) return zero;
        return interpolate(m.a.bins[i], m.b.bins[i], m.t);
    }

    inline fn between(m: Morph, k: f32) Bin {
        if (k <= 0 or k >= half) return zero;
        const i: usize = @intFromFloat(k);
        return interpolate(m.bin(i), m.bin(i + 1), k - f(i));
    }
};

inline fn interpolate(a: Bin, b: Bin, t: f32) Bin {
    return Bin.init(mix(a.re, b.re, t), mix(a.im, b.im, t));
}

/// Linear interpolation over phase, adjacent source frames and mip levels.
pub fn sample(t: *const Table, pos: f32, level: f32, phase: u32) f32 {
    const morph = Morph.init(t, pos);
    const l = @max(level, 0);
    if (l >= levels) return 0;
    const i: usize = @intFromFloat(l);
    const x = morph.atLevel(i, phase);
    if (l == f(i)) return x;
    return mix(x, if (i + 1 == levels) 0 else morph.atLevel(i + 1, phase), l - f(i));
}

/// Live inverse. The scratch storage may be uninitialized on entry.
/// For high notes the shorter form saves most of the butterfly work.
pub fn warpShort(t: *const Table, dst: *Frame, scratch: *Scratch, pos: f32, mode: Warp, amount: f32, hz: f32, rate: f32) u4 {
    const level = mip(hz, rate);
    const bits = octaves[@intFromFloat(@min(level, levels - 1))].bits;
    t.synthesize(dst, scratch, pos, mode, amount, level, bits);
    return bits;
}

pub fn warp(t: *const Table, dst: *Frame, scratch: *Scratch, pos: f32, mode: Warp, amount: f32, hz: f32, rate: f32) void {
    t.synthesize(dst, scratch, pos, mode, amount, mip(hz, rate), 11);
}

fn synthesize(t: *const Table, dst: *Frame, scratch: *Scratch, pos: f32, mode: Warp, amount: f32, level: f32, bits: u4) void {
    const morph = Morph.init(t, pos);
    const l: usize = @intFromFloat(@min(level, levels - 1));
    const high = octaves[l].harmonics;
    const low = if (l + 1 < levels) octaves[l + 1].harmonics else 0;
    const fade = 1 - (level - f(l));
    const a = @min(@max(amount, -1), 1);
    const ratio = if (mode == .stretch) @exp2(-a) else 1;
    const work = scratch.work[0 .. @as(usize, 1) << (bits - 1)];
    @memset(work[high + 1 ..], zero);
    for (1..high + 1) |k| {
        const v = f(k);
        const b = switch (mode) {
            .none => morph.bin(k),
            .stretch => morph.between(v * ratio),
            .shift => morph.between(v - a * 32),
            .comb => blk: {
                const x = morph.bin(k);
                const g = 0.5 + 0.5 * @cos(1.5 * a * v);
                break :blk Bin.init(x.re * g, x.im * g);
            },
            .disperse => blk: {
                const angle = 0.02 * a * v * v;
                break :blk morph.bin(k).mul(Bin.init(@cos(angle), @sin(angle)));
            },
        };
        work[k] = if (k <= low) b else Bin.init(b.re * fade, b.im * fade);
    }
    inverse(dst, scratch, bits);
}

test "Wave 16 tables remove DC and Nyquist before normalizing each frame once" {
    const a = std.testing.allocator;
    var input: [size * 3]f32 = @splat(0);
    for (0..size) |i| {
        const angle = f(i) * std.math.tau / size;
        input[i] = 0.4 + 0.25 * @cos(angle) + 0.75 * @cos(8 * angle) + (if (i % 2 == 0) @as(f32, 1) else -1);
        input[size + i] = -0.1 * @cos(angle);
        input[2 * size + i] = 1e-8 * @cos(angle);
    }
    const t = try create(a, &input, .peak);
    defer t.destroy();
    try std.testing.expectEqual(3, t.count());
    try std.testing.expectApproxEqAbs(@as(f32, 1), t.sample(-1, 0, 0), 1e-5);
    try std.testing.expectApproxEqAbs(@as(f32, 0.25), t.sample(0, 10, 0), 1e-5);
    try std.testing.expectApproxEqAbs(@as(f32, 0), t.sample(0.25, 0, 0), 1e-5);
    try std.testing.expectApproxEqAbs(@as(f32, -1), t.sample(0.5, 0, 0xffffffff), 1e-5);
    try std.testing.expect(@abs(t.sample(2, 0, 0)) < 1e-6);
    const rms = try create(a, input[size .. size * 2], .rms);
    defer rms.destroy();
    try std.testing.expectApproxEqAbs(@as(f32, -0.7071068), rms.sample(1, 0, 0), 1e-5);
    try std.testing.expectError(error.InvalidFrameCount, create(a, input[1..], .none));
    input[0] = std.math.inf(f32);
    try std.testing.expectError(error.InvalidSample, create(a, &input, .none));
}

test "Wave 16 real inverse matches fractional dry mip and removes aliases at high pitches" {
    var input: Frame = undefined;
    for (&input, 0..) |*v, i| v.* = 1 - f(i) * (2.0 / 2048.0);
    const t = try create(std.testing.allocator, &input, .none);
    defer t.destroy();
    var scratch: Scratch = undefined;
    var dst: Frame = undefined;
    for ([_]f32{ 1, 16, 44, -110, 220, 440, 880, 1760, 4000, 11000, 21000, 23000, 24000 }) |hz| {
        const level = mip(hz, 48000);
        const bits = t.warpShort(&dst, &scratch, 0, .comb, 0, hz, 48000);
        for (0..128) |i| {
            const phase = @as(u32, @intCast(i)) << 25;
            try std.testing.expectApproxEqAbs(t.sample(0, level, phase), readShort(&dst, bits, phase), 1e-5);
        }
    }
    t.warp(&dst, &scratch, 0, .none, 0, 1, 48000);
    for (0..size) |i| {
        const phase = @as(u32, @intCast(i)) << 21;
        try std.testing.expectApproxEqAbs(t.sample(0, 0, phase), read(&dst, phase), 1e-5);
    }
    try std.testing.expectApproxEqAbs(@as(f32, 0), t.sample(1, mip(25000, 48000), 0), 1e-5);
    try std.testing.expectApproxEqAbs(t.sample(0, mip(374.99, 48000), 0), t.sample(0, mip(375.01, 48000), 0), 0.001);
}

test "Wave 16 spectral operators move partials without allocating in the audio path" {
    const room = try std.testing.allocator.alloc(u8, 2 * @sizeOf(Cycle) + 256);
    defer std.testing.allocator.free(room);
    var heap = std.heap.FixedBufferAllocator.init(room);
    var input: [2 * size]f32 = undefined;
    for (0..size) |i| {
        const x = f(i) * std.math.tau / size;
        input[i] = @sin(x);
        input[i + size] = @sin(3 * x);
    }
    const t = try create(heap.allocator(), &input, .none);
    defer t.destroy();
    const free = room.len - heap.end_index;
    _ = try heap.allocator().alloc(u8, free);
    var dst: Frame = undefined;
    var scratch: Scratch = undefined;
    // Move the fundamental up exactly one bin, then shift it above cutoff.
    t.warp(&dst, &scratch, 0, .shift, 1.0 / 32.0, 440, 48000);
    try std.testing.expectApproxEqAbs(@as(f32, 1), read(&dst, 0x20000000), 1e-5);
    t.warp(&dst, &scratch, 0, .shift, 1.0 / 32.0, 16000, 48000);
    for (&dst) |v| try std.testing.expect(@abs(v) < 1e-5);
    // Linear spectral interpolation redistributes a stretched sine over
    // the new fundamental and its two immediate neighbors.
    t.warp(&dst, &scratch, 0, .stretch, 1, 440, 48000);
    try std.testing.expectApproxEqAbs(@as(f32, 1 + std.math.sqrt1_2), read(&dst, 0x20000000), 1e-5);
    t.warp(&dst, &scratch, 0, .comb, 1, 440, 48000);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5 + 0.5 * @cos(1.5)), read(&dst, 0x40000000), 1e-5);
    t.warp(&dst, &scratch, 0.5, .disperse, 1, 440, 48000);
    try std.testing.expectApproxEqAbs(@as(f32, 0.5 * (@sin(0.02) + @sin(0.18))), read(&dst, 0), 1e-5);
    try std.testing.expectEqual(room.len, heap.end_index);
}

test "Wave 16 dirty warp benchmark" {
    if (@import("builtin").mode != .fast) return;
    var src: [2 * size]f32 = undefined;
    for (&src, 0..) |*v, i| v.* = @sin(f(i) * 0.1234);
    const t = try create(std.testing.allocator, &src, .peak);
    defer t.destroy();
    var dst: Frame = undefined;
    var scratch: Scratch = undefined;
    const io = std.testing.io;
    const n = 4096;
    var sum: f32 = 0;
    for ([_]f32{ 38, 110, 220, 440, 880 }) |hz| {
        const begin = std.Io.Clock.awake.now(io).nanoseconds;
        for (0..n) |i| {
            const p = f(i) / n;
            const mode = ([_]Warp{ .shift, .stretch, .comb, .disperse })[i % 4];
            const bits = t.warpShort(&dst, &scratch, p, mode, p, hz, 48000);
            sum += readShort(&dst, bits, @as(u32, @intCast(i)) << 20);
        }
        const elapsed = std.Io.Clock.awake.now(io).nanoseconds - begin;
        std.debug.print("\nWave 16 {d} Hz: {d} ns/dirty frame\n", .{ hz, @divTrunc(elapsed, n) });
    }
    try std.testing.expect(std.math.isFinite(sum) and @abs(sum) > 0.001);
}
