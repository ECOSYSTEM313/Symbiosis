const std = @import("std");
const wav = @import("wav.zig");
const beats = @import("beats.zig");
const key = @import("key.zig");
const stretch = @import("stretch.zig");
const a = std.testing.allocator;
const expect = std.testing.expect;
fn f(i: usize) f64 {
    return @floatFromInt(i);
}
test {
    _ = @import("controls.zig");
}
test "click grids with phase offset" {
    const rate = 44100;
    const data = try a.alloc(i16, rate * 18);
    defer a.free(data);
    for ([_]f64{ 83, 120, 127.5, 155 }) |tempo| {
        @memset(data, 0);
        var k: usize = 0;
        while (true) : (k += 1) {
            const j: usize = @intFromFloat((0.137 + 60 * f(k) / tempo) * rate);
            if (j + 200 >= data.len) break;
            @memset(data[j .. j + 200], 18000);
        }
        const grid = (try beats.detect(a, .{ .rate = rate, .channels = 1, .data = data })).?;
        std.debug.print(" {d} -> {d:.3}, offset {d:.4}s\n", .{ tempo, grid.bpm, grid.anchor });
        try expect(@abs(grid.bpm - tempo) < 0.12);
        try expect(@abs(grid.time(k - 1) - (0.137 + 60 * f(k - 1) / tempo)) < 0.012);
    }
}
test "isolated major and minor chord spectra" {
    const data = try a.alloc(i16, 48000);
    defer a.free(data);
    for ([_][3]f64{ .{ 261.626, 329.628, 391.995 }, .{ 220, 261.626, 329.628 } }, 0..) |freqs, k| {
        for (data, 0..) |*x, i| {
            var sum: f64 = 0;
            for (freqs) |hz| sum += @sin(2 * std.math.pi * hz * f(i) / 48000);
            x.* = @intFromFloat(sum * 5000);
        }
        const result = key.detect(.{ .data = data, .rate = 48000, .channels = 1 }).?;
        try expect(result.camelot == 8 and result.letter[0] == if (k == 0) @as(u8, 'B') else 'A');
    }
}
test "silence and truncated data" {
    const samples = [_]i16{0} ** 8000;
    const s = wav.Audio{ .rate = 8000, .channels = 1, .data = &samples };
    try expect(key.detect(s) == null and try beats.detect(a, s) == null);
    try std.testing.expectError(error.BadWave, wav.parse("junk"));
}
test "stereo WSOLA length pitch and phase" {
    const rate = 48000;
    const data = try a.alloc(i16, rate * 2);
    defer a.free(data);
    for (0..rate) |i| {
        data[i * 2] = @intFromFloat(15000 * @sin(2 * std.math.pi * 440 * f(i) / rate));
        data[i * 2 + 1] = -data[i * 2];
    }
    const s = wav.Audio{ .data = data, .channels = 2, .rate = rate };
    for ([_]f64{ 0.8, 1, 1.25 }) |ratio| {
        const y = try stretch.render(a, s, ratio);
        defer a.free(y);
        try expect(f(y.len) == f(data.len) * ratio);
        var n: usize = 0;
        for (1..y.len / 2) |j| {
            if (y[j * 2] >= 0 and y[j * 2 - 2] < 0) n += 1;
            try expect(y[j * 2] == -y[j * 2 + 1]);
        }
        std.debug.print(" duration {d}x -> {d:.2} Hz\n", .{ ratio, f(n) / ratio });
        try expect(@abs(f(n) / ratio - 440) < 3);
    }
}
