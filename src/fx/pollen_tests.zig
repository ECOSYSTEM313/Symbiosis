const std = @import("std");
const fx = @import("root.zig");
const d = fx.dsp;
const Pair = d.Pair;
const both = d.both;
const rig = @import("tests.zig");
const Rig = rig.Rig;
const Pollen = fx.Pollen;

const alloc = std.testing.allocator;
const expect = std.testing.expect;
const rate = 48000;

fn power(x: []const Pair) f32 {
    var sum: f32 = 0;
    for (x) |v| sum += (v[0] * v[0] + v[1] * v[1]) / 2;
    return sum / @as(f32, @floatFromInt(@max(1, x.len)));
}
/// How loud one frequency is, as the peak of a sine.
fn tone(x: []const Pair, hz: f64) f64 {
    var re: f64 = 0;
    var im: f64 = 0;
    var sum: f64 = 0;
    for (x, 0..) |v, i| {
        const t = @as(f64, @floatFromInt(i));
        const w = 0.5 - 0.5 * @cos(std.math.tau * t / @as(f64, @floatFromInt(x.len)));
        re += (v[0] + v[1]) * 0.5 * w * @cos(std.math.tau * hz * t / rate);
        im += (v[0] + v[1]) * 0.5 * w * @sin(std.math.tau * hz * t / rate);
        sum += w;
    }
    return 2 * @sqrt(re * re + im * im) / sum;
}
/// Grains that all come from the same time, at the pitch that was put in.
fn plain() !Rig {
    var r = try Rig.init(.pollen);
    r.set("MIX", 100);
    r.set("SPRAY", 0);
    r.set("FLOCK", 0);
    r.set("FEEDBACK", 0);
    r.set("TIMING", 1);
    r.set("WIDTH", 0);
    r.set("TONE HZ", 20000);
    return r;
}

test "a grain echo says it again after its time, and no sooner" {
    var r = try plain();
    defer r.deinit();
    r.set("TIME MS", 500);
    r.set("SIZE MS", 100);
    r.set("DENSITY", 40);
    var x: [48000]Pair = @splat(both(0));
    var y: [48000]Pair = undefined;
    rig.hiss(x[0..4800], 3, 0.5);
    r.run(&x, &y, .{});
    try std.testing.expectEqual(0, power(y[0..23000]));
    try expect(power(y[24000..33600]) > 0.002);
    try expect(power(y[36000..]) < 1e-9);
}

test "grains are moved by PITCH, and SCATTER keeps to the chord" {
    var r = try plain();
    defer r.deinit();
    r.set("TIME MS", 400);
    r.set("DENSITY", 50);
    r.set("PITCH", 12);
    var x: [48000]Pair = undefined;
    var y: [48000]Pair = undefined;
    for (&x, 0..) |*v, i| v.* = both(@floatCast(0.5 * @sin(std.math.tau * 300 * @as(f64, @floatFromInt(i)) / rate)));
    r.run(&x, &y, .{});
    try expect(tone(y[24000..], 600) > 20 * tone(y[24000..], 300));
    try std.testing.expectEqual(0, Pollen.quantize(1.4, 1));
    try std.testing.expectEqual(7, Pollen.quantize(5.9, 2));
    try std.testing.expectEqual(-12, Pollen.quantize(-10, 1));
    try std.testing.expectEqual(16, Pollen.quantize(15.2, 3));
    try std.testing.expectEqual(2.5, Pollen.quantize(2.5, 0));
}

test "a frozen flock goes on over what it heard, and takes in nothing new" {
    var r = try plain();
    defer r.deinit();
    r.set("TIME MS", 200);
    r.set("DENSITY", 30);
    var x: [48000]Pair = undefined;
    var y: [48000]Pair = undefined;
    for (&x, 0..) |*v, i| v.* = both(@floatCast(0.5 * @sin(std.math.tau * 500 * @as(f64, @floatFromInt(i)) / rate)));
    r.run(&x, &y, .{});
    r.set("FREEZE", 1);
    for (&x, 0..) |*v, i| v.* = both(@floatCast(0.5 * @sin(std.math.tau * 1900 * @as(f64, @floatFromInt(i)) / rate)));
    for (0..10) |_| r.run(&x, &y, .{});
    // Grains that begin at different times are out of step, and partly cancel.
    try expect(tone(y[0..], 500) > 0.005);
    try expect(tone(y[0..], 500) > 100 * tone(y[0..], 1900));
    try expect(power(&y) > 0.004);
    var quiet: [48000]Pair = @splat(both(0));
    for (0..10) |_| r.run(&quiet, &y, .{});
    try expect(power(&y) > 0.004);
}

test "whatever the settings, a flock stays within bounds" {
    var x: [24000]Pair = undefined;
    var y: [24000]Pair = undefined;
    var dice = std.Random.DefaultPrng.init(7);
    for ([_]f32{ 8000, 48000, 192000 }) |speed| {
        var r = try Rig.init(.pollen);
        fx.destroy(r.fx, alloc);
        r.fx = try fx.create(alloc, .pollen, speed);
        r.clock.rate = speed;
        defer r.deinit();
        for (0..30) |k| {
            for (fx.params(.pollen), 0..) |p, i| {
                const v = dice.random().intRangeAtMost(i32, p.min, p.max);
                r.values[i] = @floatFromInt(if (k % 3 == 0) (if (dice.random().boolean()) p.min else p.max) else v);
            }
            rig.hiss(&x, @intCast(k + 1), 1);
            r.run(&x, &y, .{ .cv = if (k % 2 == 0) 1 else -1 });
            for (y) |v| try expect(std.math.isFinite(v[0]) and d.loudest(v) < 40);
        }
        // With the most that comes back, it dies down once nothing comes in.
        for (fx.params(.pollen), 0..) |p, i| r.values[i] = @floatFromInt(p.initial);
        r.set("FEEDBACK", 100);
        r.set("TIME MS", 100);
        r.set("DENSITY", 200);
        r.set("MIX", 100);
        rig.hiss(&x, 5, 1);
        r.run(&x, &y, .{});
        for (&x) |*v| v.* = both(0);
        for (0..200) |_| r.run(&x, &y, .{});
        for (y) |v| try expect(d.loudest(v) < 1.5);
    }
}

test "the same input gives the same flock" {
    var out: [2][24000]Pair = undefined;
    var x: [24000]Pair = undefined;
    rig.hiss(&x, 11, 0.4);
    for (&out) |*y| {
        var r = try Rig.init(.pollen);
        defer r.deinit();
        r.set("SCATTER", 60);
        r.set("REVERSE", 50);
        r.set("GLIDE", 5);
        r.run(&x, y, .{});
    }
    for (out[0], out[1]) |a, b| try std.testing.expectEqual(a, b);
}
