//! Compares the parts of Spectre-Filter with what the original writes.
const std = @import("std");
const math = @import("math.zig");
const lfo = @import("lfo.zig");
const Color = @import("color.zig");
const Transient = @import("transient.zig");

fn near(name: []const u8, k: usize, i: usize, want: f32, got: f32, slack: f32) !void {
    if (@abs(got - want) <= slack) return;
    std.debug.print("{s} {d}: value {d} is {d}, not {d}\n", .{ name, k, i, got, want });
    return error.Different;
}
fn input(i: usize) math.Pair {
    const t: f64 = @floatFromInt(i);
    const fade = @exp(-@as(f64, @floatFromInt(i % 1500)) / 400);
    return .{ @floatCast((@sin(t * 0.031) * 0.7 + @sin(t * 0.47) * 0.2) * fade), @floatCast(@sin(t * 0.043) * 0.6 * fade) };
}
test "LFO shapes, colour and transients match Spectre-Filter" {
    var lines = std.mem.tokenizeScalar(u8, @embedFile("spectre"), '\n');
    var seen: usize = 0;
    while (lines.next()) |line| : (seen += 1) {
        var words = std.mem.tokenizeScalar(u8, line, ' ');
        const name = words.next().?;
        const k = try std.fmt.parseInt(usize, words.next().?, 10);
        if (std.mem.eql(u8, name, "lfo")) {
            // These multiply a sine by 43758. The last bits of the sine and of
            // the product, which maths libraries round differently, add up to
            // this much once the whole part is gone.
            const slack: f32 = switch (k) {
                23, 24, 33, 35 => 0.014,
                else => 0.00001,
            };
            for (0..48) |i| try near(name, k, i, try std.fmt.parseFloat(f32, words.next().?), lfo.value(k, (@as(f32, @floatFromInt(i)) + 0.37) / 48), slack);
            continue;
        }
        const v = k / 8;
        const color = Color.Setup.init(@fromBackingInt(@intCast(k % 8)), ([_]f32{ 6, 18, 30 })[v], ([_]f32{ 0, -0.8, 0.6 })[v], ([_]f32{ 0.5, 1, 0.1 })[v], ([_]f32{ 1, 0.7, 1 })[v], 48000);
        var channels: [2]Color = @splat(.{});
        const setup = Transient.Setup.init(48000);
        var transient = Transient{};
        var i: usize = 0;
        for (0..20) |n| {
            var x: [2]f32 = undefined;
            while (i <= 37 + n * 239) : (i += 1) {
                const in = input(i);
                x = if (std.mem.eql(u8, name, "color")) .{ channels[0].tick(&color, in[0]), channels[1].tick(&color, in[1]) } else transient.tick(&setup, in, ([_]f32{ -1, -0.4, 0.5, 1 })[k % 4]);
            }
            try near(name, k, n, try std.fmt.parseFloat(f32, words.next().?), x[n % 2], 0.00001);
        }
    }
    try std.testing.expectEqual(lfo.names.len + 24 + 4, seen);
}
