//! A sound of your own for the grains of the Granular osc, with the note that
//! it was found to play, so that the keys play it in tune. Main thread.
const std = @import("std");
const pitch = @import("pitch.zig");
const Clip = @This();

pub const seconds = 20.0;
pub const slowest = 4000;
pub const fastest = 384000;
/// What a sound without a pitch is taken to play: middle C.
pub const middle = 261.625565;

alloc: std.mem.Allocator,
title: [48]u8 = undefined,
title_len: usize = 0,
rate: u32,
/// One side only, for each grain gets its own place.
data: []i16,
/// In cycles per second.
root: f32,

pub fn name(c: *const Clip) []const u8 {
    return c.title[0..c.title_len];
}
pub fn destroy(c: *Clip) void {
    c.alloc.free(c.data);
    c.alloc.destroy(c);
}
/// What a song keeps.
pub fn bytes(c: *const Clip) []const u8 {
    return std.mem.sliceAsBytes(c.data);
}

pub fn init(alloc: std.mem.Allocator, called: []const u8, rate: u32, sound: []const f32) !*Clip {
    const most: usize = @intFromFloat(@as(f64, @floatFromInt(rate)) * seconds);
    const part = sound[0..@min(sound.len, most)];
    var top: f32 = 0;
    for (part) |v| {
        if (std.math.isFinite(v)) top = @max(top, @abs(v));
    }
    const gain: f32 = if (top > 0) 1 / top else 1;
    const made = try alloc.alloc(u8, part.len * 2);
    defer alloc.free(made);
    for (part, 0..) |v, i| std.mem.writeInt(i16, made[2 * i ..][0..2], @intFromFloat(if (std.math.isFinite(v)) std.math.clamp(v * gain, -1, 1) * 32767 else 0), .little);
    return restore(alloc, called, rate, part.len, made);
}

/// The key of the sound, counted from 60 for middle C, with its cents behind the point.
pub fn key(c: *const Clip) f32 {
    return 60 + 12 * @log2(c.root / middle);
}
/// The sound read in steps of so many of its frames, for a player with a rate of its own.
/// What would be too high for the steps is left out.
pub fn stepped(c: *const Clip, alloc: std.mem.Allocator, step: f64) ![]f32 {
    const reach = 16;
    const n: usize = @intFromFloat(@max(2, @floor(@as(f64, @floatFromInt(c.data.len)) / step)));
    const out = try alloc.alloc(f32, n);
    const wide = @max(1, step);
    const last: i64 = @intCast(c.data.len - 1);
    for (out, 0..) |*y, i| {
        const at = @as(f64, @floatFromInt(i)) * step;
        const from: i64 = @intFromFloat(@ceil(at - reach * wide));
        const to: i64 = @intFromFloat(@floor(at + reach * wide));
        var sum: f64 = 0;
        var weight: f64 = 0;
        var k = from;
        while (k <= to) : (k += 1) {
            const d = (@as(f64, @floatFromInt(k)) - at) / wide;
            const w = (if (@abs(d) < 1e-9) 1 else @sin(std.math.pi * d) / (std.math.pi * d)) * (0.5 + 0.5 * @cos(std.math.pi * d / reach));
            weight += w;
            sum += w * @as(f64, @floatFromInt(c.data[@intCast(std.math.clamp(k, 0, last))]));
        }
        y.* = @floatCast(sum / weight / 32768);
    }
    return out;
}

/// From bytes that can come from anywhere.
pub fn restore(alloc: std.mem.Allocator, called: []const u8, rate: u32, frames: usize, from: []const u8) !*Clip {
    if (rate < slowest or rate > fastest or frames < 64 or frames > @as(usize, rate) * 20 or from.len != frames * 2) return error.NotASound;
    const data = try alloc.alloc(i16, frames);
    errdefer alloc.free(data);
    for (data, 0..) |*v, i| v.* = std.mem.readInt(i16, from[2 * i ..][0..2], .little);
    const x = try alloc.alloc(f32, frames);
    defer alloc.free(x);
    for (x, data) |*to, v| to.* = @as(f32, @floatFromInt(v)) / 32768;
    const hz: f32 = @floatFromInt(rate);
    const c = try alloc.create(Clip);
    c.* = .{ .alloc = alloc, .rate = rate, .data = data, .root = if (pitch.find(x, hz)) |p| hz / p else middle };
    c.title_len = @min(called.len, c.title.len);
    while (c.title_len > 0 and c.title_len < called.len and called[c.title_len] & 0xc0 == 0x80) c.title_len -= 1;
    @memcpy(c.title[0..c.title_len], called[0..c.title_len]);
    return c;
}
