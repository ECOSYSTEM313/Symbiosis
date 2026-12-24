//! Compares the parts of Z1 with what the original writes.
const std = @import("std");
const Chip = @import("chip.zig");
const Arcade = @import("arcade.zig");
const Filter = @import("z1_filter.zig");

fn part(k: usize, i: usize) f32 {
    const x = @as(f64, @floatFromInt(k * 17 + i * 7 + 1)) * 0.6180339887498949;
    return @floatCast(x - @floor(x));
}
fn input(i: usize) f32 {
    const t: f64 = @floatFromInt(i);
    return @floatCast((@sin(t * 0.031) * 0.7 + @sin(t * 0.47) * 0.2) * @exp(-@as(f64, @floatFromInt(i % 1500)) / 400));
}
fn whole(x: usize) f32 {
    return @floatFromInt(x);
}
/// The largest difference in one line.
fn compare(line: []const u8) !f32 {
    var words = std.mem.tokenizeScalar(u8, line, ' ');
    const name = words.next().?;
    const k = try std.fmt.parseInt(usize, words.next().?, 10);
    const on: f32 = if (k % 2 == 1) 0 else 1;
    var chip = Chip{};
    const chip_setup = Chip.Setup{ .model = @fromBackingInt(@intCast(k % 9)), .wave = @fromBackingInt(@intCast(k / 9 % 8)), .duty = @intCast(k / 5 % 4), .color = part(k, 1), .fold = on * part(k, 2), .heat = on * (part(k, 3) * 2 - 1), .age = on * part(k, 4), .morph = on * part(k, 5), .clock = if (k % 3 == 0) 22000 else 6000 + part(k, 7) * 80000 };
    var arcade = Arcade{};
    arcade.on();
    var p = Arcade.Params{ .model = k % 9, .algorithm = k / 9 % 8, .feedback = part(k, 2), .color = part(k, 3), .spread = part(k, 4) * 2 - 1 };
    for (&p.ops, 0..) |*o, i| o.* = .{ .ratio = @max(0.5, @floor(part(k, 10 + i) * 6)), .level = 0.4 + 0.6 * part(k, 20 + i), .rates = .{ 99, 90 + 9 * part(k, 30 + i), 99, 97 }, .levels = .{ 1, part(k, 40 + i), part(k, 40 + i), 0 } };
    const arcade_setup = Arcade.Setup.init(p, 48000);
    const note = whole(36 + k * 5 % 60);
    var filter = Filter{};
    const filter_setup = Filter.Setup.init(.{ .model = @fromBackingInt(@intCast(k % 20)), .mode = @fromBackingInt(@intCast(k / 20 % 7)), .resonance = part(k, 2), .drive = part(k, 3), .mix = if (k % 5 == 4) part(k, 4) else 1 }, 48000);
    const cutoff = 80 * @exp2(part(k, 1) * 6);
    var worst: f32 = 0;
    var i: usize = 0;
    var n: usize = 0;
    while (words.next()) |word| : (n += 1) {
        var x: f32 = 0;
        while (i <= 37 + n * 239) : (i += 1) x = switch (name[0]) {
            'c' => chip.sound(&chip_setup, 110 * whole(1 + k % 7), if (k % 4 == 3) part(k, 0) else 1),
            'a' => blk: {
                if (i == 2000) arcade.off();
                break :blk arcade.tick(&arcade_setup, @floatCast(440 * std.math.pow(f64, 2, (@as(f64, note) - 69) / 12)), note, part(k, 1) * 8, 48000);
            },
            else => filter.tick(&filter_setup, input(i), cutoff * @exp2(if (i < 1500) 0 else whole(i % 700) / 700)),
        };
        const want = try std.fmt.parseFloat(f32, word);
        worst = @max(worst, if (std.math.isFinite(x)) @abs(x - want) else 9);
    }
    return worst;
}
test "chips, arcade FM and filters match Z1" {
    var lines = std.mem.tokenizeScalar(u8, @embedFile("z1"), '\n');
    var seen: usize = 0;
    var bad: usize = 0;
    while (lines.next()) |line| : (seen += 1) {
        const worst = try compare(line);
        // One step of the coarsest converter, or what a filter's own feedback
        // makes of different rounding.
        if (worst <= if (line[0] == 'a') @as(f32, 0.004) else 0.001) continue;
        bad += 1;
        std.debug.print("{s}: off by {d}\n", .{ line[0..std.mem.findScalarPos(u8, line, 9, ' ').?], worst });
    }
    try std.testing.expectEqual(144 + 72 + 140, seen);
    try std.testing.expectEqual(0, bad);
}
