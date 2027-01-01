//! An immutable Slice X4 clip. Creation, analysis and disposal happen off
//! the audio thread. The UI and audio thread can read the same cut list.
const std = @import("std");
const Label = @import("label.zig");
const Pulse = @import("pulse.zig");
const Source = @This();
const Pair = @Vector(2, f32);
const Allocator = std.mem.Allocator;
const native = @import("builtin").cpu.arch.endian();
pub const seconds = 32;
pub const limit = 64;

alloc: Allocator,
refs: std.atomic.Value(usize) = .init(1),
label: Label,
rate: u32,
data: []Pair,
peaks: [256]f32 = @splat(0),
hits: [limit - 1]Hit = undefined,
used: usize = 0,
const Hit = struct { at: usize, strength: f32 };
pub const Map = struct {
    count: usize = 0,
    /// Includes the exclusive end of the last slice.
    cuts: [limit + 1]usize = @splat(0),
};

pub fn name(x: *const Source) []const u8 {
    return x.label.text();
}
pub fn retain(x: *Source) *Source {
    _ = x.refs.fetchAdd(1, .monotonic);
    return x;
}
pub fn destroy(x: *Source) void {
    if (x.refs.fetchSub(1, .acq_rel) != 1) return;
    x.alloc.free(x.data);
    x.alloc.destroy(x);
}

pub fn byteSize(rate: u32, frames: usize) !usize {
    if (rate < 4000 or rate > 384000 or frames < limit) return error.NotASound;
    if (frames > @as(usize, rate) * seconds) return error.TooMuch;
    return frames * @sizeOf(Pair);
}
pub fn init(alloc: Allocator, called: []const u8, rate: u32, frames: []const Pair) !*Source {
    _ = try byteSize(rate, frames.len);
    return take(alloc, called, rate, try alloc.dupe(Pair, frames));
}
/// Take ownership of a clip render, including on failure.
pub fn take(alloc: Allocator, called: []const u8, rate: u32, frames: []Pair) !*Source {
    errdefer alloc.free(frames);
    _ = try byteSize(rate, frames.len);
    const x = try alloc.create(Source);
    errdefer alloc.destroy(x);
    x.* = .{ .alloc = alloc, .label = .from(called), .rate = rate, .data = frames };
    if (x.label.len == 0) x.label = .from("Audio clip");
    try x.analyze();
    return x;
}

/// Interleaved float32 stereo. Returning the original bytes on little-endian
/// hosts lets an ordinary project sketch hash the clip without making a copy.
pub fn bytes(x: *const Source, alloc: Allocator) ![]const u8 {
    const raw = std.mem.sliceAsBytes(x.data);
    if (native == .little) return raw;
    const out = try alloc.dupe(u8, raw);
    swap(out);
    return out;
}
fn swap(raw: []u8) void {
    var i: usize = 0;
    while (i < raw.len) : (i += 4) std.mem.reverse(u8, raw[i..][0..4]);
}
pub fn restore(alloc: Allocator, called: []const u8, rate: u32, frames: usize, raw: []const u8) !*Source {
    if (raw.len != try byteSize(rate, frames)) return error.NotASound;
    const data = try alloc.alloc(Pair, frames);
    @memcpy(std.mem.sliceAsBytes(data), raw);
    if (native == .big) swap(std.mem.sliceAsBytes(data));
    return take(alloc, called, rate, data);
}

fn analyze(x: *Source) !void {
    var top: f32 = 0;
    for (x.data, 0..) |frame, i| {
        if (!std.math.isFinite(frame[0]) or !std.math.isFinite(frame[1])) return error.NotASound;
        const pk = @reduce(.Max, @abs(frame));
        if (pk > 64) return error.NotASound;
        const bin = i * x.peaks.len / x.data.len;
        x.peaks[bin] = @max(x.peaks[bin], pk);
        top = @max(top, pk);
    }
    if (top < 1e-8) return;
    for (&x.peaks) |*v| v.* /= top;

    // Use the same multiband onset detector as the drum rack. Weigh each
    // attack by its local peak on either side, including hard-panned hits.
    const attacks = try Pulse.strikes(x.alloc, @floatFromInt(x.rate), x.data);
    defer x.alloc.free(attacks);
    const gap = x.rate / 50;
    var count: usize = 0;
    var last: usize = 0;
    for (attacks) |h| {
        const at: usize = h.frame;
        if (at < last + gap or at + gap > x.data.len) continue;
        var peak: f32 = 0;
        for (x.data[at -| x.rate / 1000 .. at + gap]) |v| peak = @max(peak, @reduce(.Max, @abs(v)));
        if (peak < 0.01 * top) continue;
        attacks[count] = .{ .frame = h.frame, .kind = h.kind, .force = @sqrt(h.force * peak / top) };
        count += 1;
        last = at;
    }
    // In a dense loop keep a strong attack from each group in temporal
    // order. Stopping at the first 63 would turn the entire tail into one pad.
    x.used = @min(count, x.hits.len);
    for (x.hits[0..x.used], 0..) |*dest, k| {
        const group = attacks[k * count / x.used .. (k + 1) * count / x.used];
        var strongest = group[0];
        for (group[1..]) |h| if (h.force > strongest.force) {
            strongest = h;
        };
        dest.* = .{ .at = strongest.frame, .strength = strongest.force };
    }
}

/// These two routines are bounded by 64 slices and do no audio analysis.
pub fn grid(frames: usize, divisions: usize) Map {
    if (frames == 0) return .{};
    var out = Map{ .count = std.math.clamp(divisions, 1, @min(frames, limit)) };
    for (0..out.count + 1) |i| out.cuts[i] = i * frames / out.count;
    return out;
}
pub fn map(x: *const Source, transient: bool, sensitivity: usize, divisions: usize) Map {
    if (!transient) return grid(x.data.len, divisions);
    var out = Map{ .count = 1 };
    const threshold = 0.05 + 0.0035 * @as(f32, @floatFromInt(100 - @min(sensitivity, 100)));
    for (x.hits[0..x.used]) |h| if (h.strength >= threshold) {
        out.cuts[out.count] = h.at;
        out.count += 1;
    };
    out.cuts[out.count] = x.data.len;
    return out;
}

test "Slice X4 grid spans the clip exactly and stereo project samples round-trip" {
    const alloc = std.testing.allocator;
    var frames: [513]Pair = @splat(@splat(0));
    frames[181] = .{ 0.25, -0.75 };
    const x = try init(alloc, "Rack\nKit", 44100, &frames);
    const alias = x.retain();
    x.destroy();
    defer alias.destroy();
    try std.testing.expectEqualStrings("RackKit", alias.name());
    try std.testing.expectEqual(1, alias.peaks[181 * 256 / frames.len]);
    const cuts = alias.map(false, 0, 16);
    try std.testing.expectEqual(16, cuts.count);
    try std.testing.expectEqual(0, cuts.cuts[0]);
    try std.testing.expectEqual(513, cuts.cuts[16]);
    try std.testing.expectEqual(64, grid(512, 200).count);
    try std.testing.expectEqual(2, grid(2, 16).count);
    try std.testing.expectEqual(1, grid(512, 0).count);
    try std.testing.expectEqual(0, grid(0, 8).count);

    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const raw = try alias.bytes(arena.allocator());
    const copy = try restore(alloc, alias.name(), alias.rate, frames.len, raw);
    defer copy.destroy();
    try std.testing.expectEqualSlices(u8, std.mem.sliceAsBytes(&frames), std.mem.sliceAsBytes(copy.data));
    try std.testing.expectError(error.NotASound, restore(alloc, "bad", 44100, frames.len - 1, raw));
    try std.testing.expectError(error.NotASound, restore(alloc, "bad", 0, frames.len, raw));
    try std.testing.expectError(error.TooMuch, restore(alloc, "bad", 4000, seconds * 4000 + 1, raw));
    frames[3][0] = std.math.nan(f32);
    try std.testing.expectError(error.NotASound, init(alloc, "bad", 44100, &frames));
}

test "Slice X4 detects stereo transients and sensitivity brings in soft hits" {
    const alloc = std.testing.allocator;
    const rate = 44100;
    const frames = try alloc.alloc(Pair, 4 * rate);
    defer alloc.free(frames);
    @memset(frames, @splat(0));
    const period = frames.len / 19;
    for (0..19) |h| {
        const amp: f32 = if (h == 7) 0.1 else 0.9;
        for (0..period) |j| {
            const t = @as(f32, @floatFromInt(j)) / rate;
            const v = amp * @exp(-t * 28) * @sin(2 * std.math.pi * 110 * t);
            frames[h * period + j] = if (h % 2 == 0) .{ v, 0 } else .{ 0, v };
        }
    }
    const x = try init(alloc, "Nineteen", rate, frames);
    defer x.destroy();
    const a = x.map(true, 92, 16);
    try std.testing.expectEqual(19, a.count);
    try std.testing.expectEqual(frames.len, a.cuts[a.count]);
    for (a.cuts[0..a.count], 0..) |v, i| try std.testing.expect(@abs(@as(i64, @intCast(v)) - @as(i64, @intCast(i * period))) < 100);
    try std.testing.expect(x.map(true, 0, 16).count < a.count);
}

test "Slice X4 silence and dense attacks preserve both ends and the slice limit" {
    const alloc = std.testing.allocator;
    const frames = try alloc.alloc(Pair, 10 * 16000);
    defer alloc.free(frames);
    @memset(frames, @splat(0));
    const silent = try init(alloc, "Silence", 16000, frames);
    defer silent.destroy();
    try std.testing.expectEqual(1, silent.map(true, 100, 64).count);
    for (0..100) |i| frames[i * 1600] = .{ 0, 0.8 };
    const dense = try init(alloc, "Pulses", 16000, frames);
    defer dense.destroy();
    const d = dense.map(true, 100, 16);
    try std.testing.expectEqual(64, d.count);
    try std.testing.expect(d.cuts[d.count - 1] > frames.len * 9 / 10);
    try std.testing.expectEqual(frames.len, d.cuts[d.count]);
    for (1..d.count + 1) |i| try std.testing.expect(d.cuts[i] > d.cuts[i - 1]);
}
