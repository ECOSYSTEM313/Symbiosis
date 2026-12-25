//! A wavetable of your own, made from a sound. A sound with a pitch is cut
//! into single cycles along its length, which are then lined up so that
//! scanning from one to the next does not cancel. A file that already is a
//! table, in cycles of 2048 frames, is taken as it is. Main thread.
const std = @import("std");
const Wavetable = @import("wavetable.zig");
const pitch = @import("pitch.zig");
const Table = @This();

/// Cycles, at most.
pub const most = 64;
pub const size = Wavetable.size;
const levels = Wavetable.levels;
const Complex = Wavetable.Complex;

alloc: std.mem.Allocator,
title: [48]u8 = undefined,
title_len: usize = 0,
/// Each cycle at its full width and with fewer and fewer harmonics.
data: [][levels][size]f32,
/// What a song keeps: the cycles, two bytes a frame.
bytes: []u8,

pub fn name(t: *const Table) []const u8 {
    return t.title[0..t.title_len];
}
pub fn destroy(t: *Table) void {
    t.alloc.free(t.data);
    t.alloc.free(t.bytes);
    t.alloc.destroy(t);
}

pub fn init(alloc: std.mem.Allocator, called: []const u8, rate: f32, sound: []const f32) !*Table {
    const x = try alloc.dupe(f32, sound);
    defer alloc.free(x);
    var sum: f64 = 0;
    var top: f32 = 0;
    for (x) |*v| {
        if (!std.math.isFinite(v.*)) v.* = 0;
        sum += v.*;
    }
    const middle: f32 = @floatCast(sum / @max(1, @as(f64, @floatFromInt(x.len))));
    for (x) |*v| {
        v.* -= middle;
        top = @max(top, @abs(v.*));
    }
    if (x.len < 8 or top < 1e-5) return error.NotASound;

    var cycles: std.ArrayList([size]f32) = .empty;
    defer cycles.deinit(alloc);
    // A ready table has an exact number of cycles. One cycle alone is short.
    if (x.len % size == 0 and x.len / size <= 256) {
        const n = x.len / size;
        const take = @min(n, most);
        for (0..take) |i| {
            const k = if (take == 1) 0 else i * (n - 1) / (take - 1);
            try cycles.append(alloc, x[k * size ..][0..size].*);
        }
    } else if (x.len <= size * 2) {
        try cycles.append(alloc, undefined);
        cut(x, 0, fl(x.len), &cycles.items[0]);
    } else {
        // Silence at the ends would be cycles of nothing.
        var from: usize = 0;
        var to = x.len;
        while (from < to and @abs(x[from]) < top * 0.003) from += 1;
        while (to > from and @abs(x[to - 1]) < top * 0.003) to -= 1;
        const part = x[from..to];
        if (part.len < 64) return error.NotASound;
        const found = pitch.find(part, rate);
        const long = found orelse @as(f32, @floatFromInt(@min(part.len, size)));
        const whole: usize = @intFromFloat(@max(1, fl(part.len) / long));
        const take = @min(most, whole);
        const room = fl(part.len) - long * 1.5;
        for (0..take) |i| {
            var at: usize = @intFromFloat(@max(0, if (take == 1) 0 else room * fl(i) / fl(take - 1)));
            const length = if (found) |p| pitch.near(part, at, p) else long;
            // Where it next rises through nothing, so that the ends meet.
            const limit = @min(part.len - 1, at + @as(usize, @intFromFloat(length)));
            var k = at + 1;
            while (k < limit) : (k += 1) if (part[k - 1] <= 0 and part[k] > 0) {
                at = k - 1;
                break;
            };
            try cycles.append(alloc, undefined);
            cut(part, fl(at), length, &cycles.items[cycles.items.len - 1]);
        }
    }

    const bytes = try alloc.alloc(u8, cycles.items.len * size * 2);
    defer alloc.free(bytes);
    for (cycles.items, 0..) |*cycle, f| {
        var bins: [size]Complex = undefined;
        for (&bins, cycle) |*b, v| b.* = .{ v, 0 };
        Wavetable.transform(&bins, -1);
        line(&bins);
        Wavetable.transform(&bins, 1);
        var peak: f32 = 0;
        for (bins) |b| peak = @max(peak, @abs(b[0] / size));
        // Each as loud as the rest, but silence stays silence.
        const gain: f32 = if (peak > top * 0.002) 1 / peak else 0;
        for (bins, 0..) |b, i| std.mem.writeInt(i16, bytes[2 * (f * size + i) ..][0..2], @intFromFloat(std.math.clamp(b[0] / size * gain, -1, 1) * 32767), .little);
    }
    return restore(alloc, called, bytes);
}

/// One cycle of `length` frames from `at`, stretched to a table's length.
fn cut(x: []const f32, at: f32, length: f32, to: *[size]f32) void {
    for (to, 0..) |*out, i| {
        const where = at + length * fl(i) / size;
        const n: usize = @intFromFloat(where);
        const t = where - fl(n);
        const x0 = x[@min(n -| 1, x.len - 1)];
        const x1 = x[@min(n, x.len - 1)];
        const x2 = x[@min(n + 1, x.len - 1)];
        const x3 = x[@min(n + 2, x.len - 1)];
        const a = -0.5 * x0 + 1.5 * x1 - 1.5 * x2 + 0.5 * x3;
        const b = x0 - 2.5 * x1 + 2 * x2 - 0.5 * x3;
        out.* = ((a * t + b) * t + 0.5 * (x2 - x0)) * t + x1;
    }
}
/// Takes away what does not move, and turns the cycle so that its fundamental
/// begins at nothing, going up.
fn line(bins: *[size]Complex) void {
    bins[0] = .{ 0, 0 };
    bins[size / 2] = .{ 0, 0 };
    var loudest: f32 = 0;
    for (bins[1 .. size / 2]) |b| loudest = @max(loudest, b[0] * b[0] + b[1] * b[1]);
    const one = bins[1];
    if (one[0] * one[0] + one[1] * one[1] < loudest * 0.0004) return;
    // A sine that starts at nothing has its bin a quarter turn back.
    const turn = std.math.atan2(@as(f64, one[1]), @as(f64, one[0])) + std.math.pi / 2.0;
    for (1..size / 2) |k| {
        const angle = -turn * @as(f64, @floatFromInt(k));
        const c: f32 = @floatCast(@cos(angle));
        const s: f32 = @floatCast(@sin(angle));
        const b = bins[k];
        bins[k] = .{ b[0] * c - b[1] * s, b[0] * s + b[1] * c };
        bins[size - k] = .{ bins[k][0], -bins[k][1] };
    }
}

/// From bytes that can come from anywhere.
pub fn restore(alloc: std.mem.Allocator, called: []const u8, bytes: []const u8) !*Table {
    const frames = bytes.len / (size * 2);
    if (frames < 1 or frames > most or bytes.len != frames * size * 2) return error.NotASound;
    const kept = try alloc.dupe(u8, bytes);
    errdefer alloc.free(kept);
    const data = try alloc.alloc([levels][size]f32, frames);
    errdefer alloc.free(data);
    for (data, 0..) |*frame, f| {
        var bins: [size]Complex = undefined;
        for (&bins, 0..) |*b, i| b.* = .{ @as(f32, @floatFromInt(std.mem.readInt(i16, bytes[2 * (f * size + i) ..][0..2], .little))) / 32767, 0 };
        Wavetable.transform(&bins, -1);
        bins[0] = .{ 0, 0 };
        for (frame, 0..) |*level, k| {
            const limit = @max(1, @as(usize, size / 2) >> @intCast(k));
            var y = bins;
            if (limit + 1 < size - limit) @memset(y[limit + 1 .. size - limit], .{ 0, 0 });
            Wavetable.transform(&y, 1);
            for (level, y) |*to, from| to.* = from[0] / size;
        }
    }
    const t = try alloc.create(Table);
    t.* = .{ .alloc = alloc, .data = data, .bytes = kept };
    t.title_len = @min(called.len, t.title.len);
    while (t.title_len > 0 and t.title_len < called.len and called[t.title_len] & 0xc0 == 0x80) t.title_len -= 1;
    @memcpy(t.title[0..t.title_len], called[0..t.title_len]);
    return t;
}
fn fl(v: usize) f32 {
    return @floatFromInt(v);
}
