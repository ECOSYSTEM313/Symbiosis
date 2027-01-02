//! Optional C laboratory. The shipping rack has no dependency on this test.
const std = @import("std");
const fx = @import("ECOFX4/ecofx.zig");
const c = @import("edge");

test "independent C converter pair agrees with the Zig Plus rack across sample rates and loads" {
    const t = std.testing;
    const rack = try t.allocator.create(fx.Rack);
    defer t.allocator.destroy(rack);
    const frames = 4096;
    const input = try t.allocator.alloc([2]f64, frames);
    defer t.allocator.free(input);
    const result = try t.allocator.alloc([2]f64, frames);
    defer t.allocator.free(result);
    for ([_]f64{ 32000, 44100, 48000, 96000, 192000 }) |rate| {
        for (input, 0..) |*p, i| {
            const time = @as(f64, @floatFromInt(i)) / rate;
            p.* = .{ 1.38 * @sin(2 * std.math.pi * 763 * time) + 0.05, 0.36 * @sin(2 * std.math.pi * 4133 * time) };
        }
        input[0] = .{ 0.5, 0 };
        input[1900] = .{ std.math.nan(f64), std.math.inf(f64) };
        for ([_]f64{ 0, 600, 10000 }, [_]f64{ 0, 100000, 10000 }) |source, load| {
            const config = fx.Config{ .source_ohms = source, .load_ohms = load };
            try fx.validate(rate, config);
            rack.init(rate, config);
            var r: c.EdgePair = undefined;
            c.edge_init(&r, rate, source, load);
            var start: usize = 0;
            const sizes = [_]usize{ 1, 17, 64, 127 };
            var block: usize = 0;
            while (start < frames) : (block += 1) {
                const n = @min(frames - start, sizes[block % sizes.len]);
                const ptr = &result[start][0];
                if (block % 2 == 0) {
                    @memcpy(result[start..][0..n], input[start..][0..n]);
                    c.edge_run(&r, ptr, ptr, n);
                } else c.edge_run(&r, &input[start][0], ptr, n);
                start += n;
            }
            var max_error: f64 = 0;
            var energy: f64 = 0;
            for (input, result) |x, y| {
                const z = rack.tick(.{ x[0], x[1], 0, 0 });
                for (0..2) |i| {
                    try t.expect(std.math.isFinite(y[i]) and std.math.isFinite(z[i]));
                    const delta = @abs(y[i] - z[i]);
                    max_error = @max(max_error, delta);
                    energy += delta * delta;
                }
            }
            // A quantizer tie may differ by one code. Require low RMS too.
            try t.expect(max_error <= 1.01 / 32768.0);
            try t.expect(@sqrt(energy / (frames * 2)) < 1e-6);
        }
    }
}
