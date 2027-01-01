//! Inference for CL1 music-preview-01 Drums, adapted from CL1's
//! src/music/drum_model.zig (see LICENSE.txt). A single real-valued
//! mask per time/frequency bin preserves the stereo image.
const std = @import("std");
const model = @import("model.zig");

const Pair = @Vector(2, f32);
const hop = 512;
const Transform = @import("stft.zig").Stft(2048, hop);
const Stereo = [2][Transform.bins]Transform.C;
const bands = 32;
const slots = 33;
const features = slots * 6 + 1;
const channels = 64;
const tile = 64;
const depth = 6;
const stages = depth + 2;

// CL1 stores [time, band, input, output] kernels followed by their biases.
const Layer = extern struct {
    kernel: [3][3][channels][channels]f32,
    bias: [channels]f32,
};
const Net = extern struct {
    project: [features][channels]f32,
    offset: [channels]f32,
    layers: [depth]Layer,
    mask: [channels][slots]f32,
    bias: [slots]f32,
};

// Keep a zero column either side of the bands for frequency padding.
const Frame = [bands + 2][channels]f32;
const Workspace = struct {
    plan: Transform,
    fft: Transform.Work,
    spectrum: [tile]Stereo,
    buffers: [2][tile + 2 * depth]Frame,
};

fn bandStart(b: usize) usize {
    return Transform.bins * b / bands;
}

// Use the global frame index so the STFT and its overlap-add inverse
// see zero padding at the ends of the recording only.
fn analyze(ws: *Workspace, mix: []const Pair, frame: usize, z: *Stereo) void {
    inline for (z, 0..) |*spectrum, c| {
        for (&ws.fft, ws.plan.analysis, 0..) |*v, window, j| {
            const t = frame * hop + j;
            v.* = .{ .r = if (t >= Transform.pad and t - Transform.pad < mix.len)
                mix[t - Transform.pad][c] * window
            else
                0 };
        }
        ws.plan.fft(&ws.fft, false);
        @memcpy(spectrum, ws.fft[0..Transform.bins]);
        spectrum[0].i = 0;
        spectrum[Transform.bins - 1].i = 0;
    }
}

fn project(net: *const Net, spectrum: ?*const Stereo, dst: *Frame) !void {
    const V = @Vector(channels, f32);
    dst[0] = @splat(0);
    dst[bands + 1] = @splat(0);
    for (0..bands) |b| {
        var acc: V = @splat(0);
        // Out-of-record frames have zero *features*, including the band
        // coordinate. The learned projection bias still applies to them.
        if (spectrum) |z| {
            var row: [features]f32 = @splat(0);
            row[features - 1] = @as(f32, @floatFromInt(b)) / (bands - 1);
            for (bandStart(b)..bandStart(b + 1), 0..) |bin, k| {
                const l = z[0][bin];
                const r = z[1][bin];
                const pl = l.r * l.r + l.i * l.i;
                const pr = r.r * r.r + r.i * r.i;
                if (!std.math.isFinite(pl + pr)) return error.NonFinite;
                const a = @sqrt(pl + pr + 1e-8);
                row[k * 6 ..][0..6].* = .{
                    l.r / a,                   l.i / a,                   r.r / a, r.i / a,
                    std.math.log1p(@sqrt(pl)), std.math.log1p(@sqrt(pr)),
                };
            }
            for (row, &net.project) |v, *w| acc = @mulAdd(V, @splat(v), w.*, acc);
        }
        dst[b + 1] = @max(acc + @as(V, net.offset), @as(V, @splat(0)));
    }
}

// Compute four adjacent bands at a time, reusing each filter load. Each
// residual layer consumes one context frame on each side of its input.
fn residual(layer: *const Layer, src: *const [3]Frame, dst: *Frame) void {
    const block = 4;
    const lanes = 16;
    const V = @Vector(lanes, f32);
    dst[0] = @splat(0);
    dst[bands + 1] = @splat(0);
    var b: usize = 0;
    while (b < bands) : (b += block) {
        var offset: usize = 0;
        while (offset < channels) : (offset += lanes) {
            var sum: [block]V = @splat(@splat(0));
            for (&layer.kernel, src) |*row, *frame| {
                for (row, 0..) |*cell, j| {
                    for (cell, 0..) |*weight, i| {
                        const w: V = weight[offset..][0..lanes].*;
                        inline for (0..block) |k| {
                            sum[k] = @mulAdd(V, @splat(frame[b + j + k][i]), w, sum[k]);
                        }
                    }
                }
            }
            const bias: V = layer.bias[offset..][0..lanes].*;
            inline for (0..block) |k| {
                const x: V = src[1][b + k + 1][offset..][0..lanes].*;
                dst[b + k + 1][offset..][0..lanes].* = x + @max(sum[k] + bias, @as(V, @splat(0)));
            }
        }
    }
}

fn synthesize(ws: *Workspace, net: *const Net, hidden: *const Frame, z: *Stereo, frame: usize, target: []Pair) !void {
    const V = @Vector(slots, f32);
    for (0..bands) |b| {
        var acc: V = @splat(0);
        for (&hidden[b + 1], &net.mask) |x, *w| acc = @mulAdd(V, @splat(x), w.*, acc);
        const raw: [slots]f32 = acc;
        for (bandStart(b)..bandStart(b + 1), 0..) |bin, k| {
            const gain = 0.5 + 0.5 * std.math.tanh(0.5 * (raw[k] + net.bias[k]));
            for (z) |*spectrum| {
                spectrum[bin].r *= gain;
                spectrum[bin].i *= gain;
            }
        }
    }
    // This frame is the first to touch the next hop. Clear just those
    // samples so even clearing a long recording stays cancellable.
    const next = frame * hop;
    if (next < target.len) @memset(target[next..@min(next + hop, target.len)], @splat(0));
    inline for (z, 0..) |*spectrum, c| {
        @memcpy(ws.fft[0..Transform.bins], spectrum);
        for (1..Transform.bins - 1) |k| {
            ws.fft[ws.fft.len - k] = .{ .r = spectrum[k].r, .i = -spectrum[k].i };
        }
        ws.plan.fft(&ws.fft, true);
        for (&ws.fft, ws.plan.dual, 0..) |v, window, j| {
            const t = frame * hop + j;
            if (t < Transform.pad or t - Transform.pad >= target.len) continue;
            const i = t - Transform.pad;
            target[i][c] += v.r * window;
            if (!std.math.isFinite(target[i][c])) return error.NonFinite;
        }
    }
}

/// Offline 48 kHz stereo. Supply a disjoint target of the same length and
/// discard it on error. Scratch space is independent of recording length.
pub fn separate(alloc: std.mem.Allocator, mix: []const Pair, target: []Pair, watch: *model.Watch) !void {
    if (mix.len == 0) return error.NoData;
    if (mix.len != target.len) return error.Length;
    const src = @intFromPtr(mix.ptr);
    const dst = @intFromPtr(target.ptr);
    if (@max(src, dst) - @min(src, dst) < mix.len * @sizeOf(Pair)) return error.Alias;
    const frames = Transform.frames(mix.len);
    const total = stages * frames;
    try watch.pass(0, total);
    const params = try model.load(alloc, .drums);
    defer alloc.free(params);
    if (params.len * @sizeOf(f32) != @sizeOf(Net)) return error.CL1Checkpoint;
    const net: *const Net = @ptrCast(params.ptr);
    const ws = try alloc.create(Workspace);
    defer alloc.destroy(ws);
    ws.plan = Transform.init();
    var first: usize = 0;
    while (first < frames) : (first += tile) {
        const count: usize = @min(frames - first, tile);
        const base = first * stages;
        var len = count + 2 * depth;
        var context: Stereo = undefined;
        for (0..len) |t| {
            try watch.pass(base + @min(t, count), total);
            const m = first + t;
            const present = m >= depth and m - depth < frames;
            const spectrum = if (t >= depth and t < count + depth) &ws.spectrum[t - depth] else &context;
            if (present) analyze(ws, mix, m - depth, spectrum);
            try project(net, if (present) spectrum else null, &ws.buffers[0][t]);
        }
        for (&net.layers, 0..) |*layer, l| {
            len -= 2;
            for (0..len) |t| {
                try watch.pass(base + (l + 1) * count + @min(t, count), total);
                residual(layer, ws.buffers[l % 2][t..][0..3], &ws.buffers[(l + 1) % 2][t]);
            }
        }
        for (0..count) |t| {
            try watch.pass(base + (stages - 1) * count + t, total);
            try synthesize(ws, net, &ws.buffers[depth % 2][t], &ws.spectrum[t], first + t, target);
        }
    }
    try watch.pass(total, total);
}

const fixture_count = 66 * 512 + 37;
const probes = [_]usize{ 0, 1, 133, 511, 512, 7029, 31121, 31231, 31232, 32017, 32767, 32768, 33117, fixture_count - 1 };

fn fixture(mix: []Pair) void {
    var prng: u32 = 97;
    for (mix, 0..) |*p, i| {
        prng = prng *% 1664525 +% 1013904223;
        const noise = @as(f32, @floatFromInt(@as(i16, @bitCast(@as(u16, @truncate(prng >> 16)))))) / 32768;
        const burst = if (i % 8000 < 512 or i % 31000 < 1500) noise else noise * 0.05;
        const wave = @as(f32, @floatFromInt(i % 217)) / 512 - 0.2;
        p.* = .{ wave + burst * 0.75, -wave * 0.25 + burst * 0.4 };
    }
}

// From CL1 src/inference.zig separate(..., 48000, music-preview-01/drums.cl1m).
// Includes overlap-add before and after the second tile, plus a short tail.
test "Drums matches CL1 across the 64-frame boundary and at both ends" {
    const expected = [_]Pair{
        .{ 0.24930769, 0.23588514 },
        .{ -0.06356956, 0.0632563 },
        .{ -0.280091, -0.15196308 },
        .{ -0.5332903, -0.28300026 },
        .{ 0.61476237, 0.3300353 },
        .{ 0.0105542205, 0.0018206886 },
        .{ 0.55092436, 0.2782658 },
        .{ -0.47009957, -0.26923633 },
        .{ 0.5434684, 0.26553628 },
        .{ -0.19725432, -0.094136246 },
        .{ -0.17305876, 0.059891928 },
        .{ -0.17956442, 0.04544117 },
        .{ 0.014012145, 0.0019535748 },
        .{ 0.09591428, -0.02629759 },
    };
    const a = std.testing.allocator;
    const mix = try a.alloc(Pair, fixture_count);
    defer a.free(mix);
    fixture(mix);
    const out = try a.alloc(Pair, mix.len);
    defer a.free(out);
    var progress = std.atomic.Value(u32).init(0);
    var watch: model.Watch = .{ .share = &progress, .start = 100, .end = 900 };
    const memory = try a.alloc(u8, 4 * 1024 * 1024);
    defer a.free(memory);
    var fixed = std.heap.FixedBufferAllocator.init(memory);
    try separate(fixed.allocator(), mix, out, &watch);
    try std.testing.expectEqual(@as(u32, 900), progress.load(.monotonic));
    for (probes, expected) |i, p| inline for (0..2) |c| {
        try std.testing.expectApproxEqAbs(p[c], out[i][c], 1e-5);
    };
}

test "Drums handles a single silent sample and rejects invalid buffers" {
    const a = std.testing.allocator;
    var watch: model.Watch = .{};
    var mix = [_]Pair{ .{ 0, 0 }, .{ 0, 0 }, .{ 0, 0 } };
    var out = [_]Pair{.{ 1, 1 }};
    try separate(a, mix[0..1], &out, &watch);
    try std.testing.expectEqual(Pair{ 0, 0 }, out[0]);
    try std.testing.expectError(error.NoData, separate(a, &.{}, &.{}, &watch));
    try std.testing.expectError(error.Length, separate(a, &mix, &out, &watch));
    try std.testing.expectError(error.Alias, separate(a, mix[0..2], mix[1..3], &watch));
    mix[0][1] = std.math.nan(f32);
    try std.testing.expectError(error.NonFinite, separate(a, mix[0..1], &out, &watch));
}

test "Drums honors cancellation before loading weights or touching the destination" {
    var stop = std.atomic.Value(bool).init(true);
    var watch: model.Watch = .{ .enough = &stop };
    const mix = [_]Pair{.{ 0.3, -0.5 }};
    var out = [_]Pair{.{ 1, 1 }};
    try std.testing.expectError(error.Enough, separate(std.testing.failing_allocator, &mix, &out, &watch));
    try std.testing.expectEqual(Pair{ 1, 1 }, out[0]);
}
