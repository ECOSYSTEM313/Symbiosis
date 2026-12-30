//! Opal, whose wave is the shape of something that swings, and Ruby, whose wave walks at
//! random.
const std = @import("std");
const m = @import("math.zig");
const Scan = @import("scan.zig");
const Walk = @import("walk.zig");
const expect = std.testing.expect;
const rate = 48000;

/// How loud one frequency is, as the peak of a sine.
fn at(x: []const f32, hz: f64) f32 {
    var re: f64 = 0;
    var im: f64 = 0;
    var sum: f64 = 0;
    for (x, 0..) |v, i| {
        const t = @as(f64, @floatFromInt(i));
        const w = 0.5 - 0.5 * @cos(std.math.tau * t / @as(f64, @floatFromInt(x.len)));
        re += v * w * @cos(std.math.tau * hz * t / rate);
        im += v * w * @sin(std.math.tau * hz * t / rate);
        sum += w;
    }
    return @floatCast(2 * @sqrt(re * re + im * im) / sum);
}
fn power(x: []const f32) f32 {
    var sum: f64 = 0;
    for (x) |v| sum += v * v;
    return @floatCast(@sqrt(sum / @as(f64, @floatFromInt(x.len))));
}
fn scan(p: *const Scan.Params, hz: f32, out: []f32) !void {
    Scan.prepare();
    var v = Scan{};
    v.strike(p, 1, hz, rate);
    for (out) |*y| {
        const x = v.tick(p, hz, 0, rate);
        try expect(std.math.isFinite(x[0]) and std.math.isFinite(x[1]) and @abs(x[0]) < 1.2);
        y.* = x[0];
    }
}
test "Opal keeps its note while its sound swings at the pace that it is given" {
    var x: [rate * 4]f32 = undefined;
    // One wave on a ring stands and swings to and fro: loud, nothing, and loud again.
    const p = Scan.Params{ .body = .ring, .begin = .wave, .wide = 0, .pace = 1, .dull = 0, .ring = 1000 };
    try scan(&p, 200, &x);
    const part = rate / 20;
    const loud = at(x[rate - part / 2 ..][0..part], 200);
    const quiet = at(x[rate / 4 - part / 2 ..][0..part], 200);
    const half = at(x[rate / 2 - part / 2 ..][0..part], 200);
    errdefer std.debug.print("{d} {d} {d}\n", .{ loud, quiet, half });
    try expect(loud > 0.7 and half > 0.7 and quiet < 0.12);
    // Every weight of a string knows its pace too.
    const string = Scan.Params{ .body = .string, .begin = .wave, .wide = 0, .place = 0, .pace = 2, .dull = 0, .ring = 1000 };
    try scan(&string, 200, &x);
    try expect(power(x[0..part]) > 0.3);
}
test "no body of Opal runs away, and each one comes to rest unless the wind blows" {
    var x: [rate * 2]f32 = undefined;
    for (std.enums.values(Scan.Body)) |body| for (std.enums.values(Scan.Begin)) |begin| for ([_]f32{ 0.05, 1, 10 }) |pace| {
        errdefer std.debug.print("{t} {t} {d}\n", .{ body, begin, pace });
        try scan(&.{ .body = body, .begin = begin, .pace = pace, .ring = 0.5, .dull = 0.3, .hold = 0.5 }, 110, &x);
        // What a hammer hits is still before a slow body has moved.
        if (begin != .hammer or pace >= 1) try expect(power(x[0..rate]) > 0.003);
        try expect(power(x[x.len - 4800 ..]) < 0.0005);
        try scan(&.{ .body = body, .begin = begin, .pace = pace, .ring = 0.5, .dull = 0.1, .wind = 1 }, 110, &x);
        const kept = power(x[x.len - rate / 2 ..]);
        errdefer std.debug.print("wind {d}\n", .{kept});
        try expect(kept > 0.02 and kept < 0.8);
    };
}
test "a high note of Opal has no more overtones than fit" {
    var x: [rate]f32 = undefined;
    try scan(&.{ .begin = .rough, .pace = 0.05, .dull = 0, .ring = 1000 }, 3100, &x);
    var own: f32 = 0;
    // Short enough that its slow change does not count.
    const part = x[4800..9600];
    for (1..7) |h| own += std.math.pow(f32, at(part, 3100 * m.fl(h)), 2);
    const all = 2 * std.math.pow(f32, power(part), 2);
    errdefer std.debug.print("{d} of {d}\n", .{ own, all });
    try expect(all > 0.001 and own > 0.97 * all);
}
test "the picture of Opal holds with every setting, and shows its swing" {
    Scan.prepare();
    var x: [120]f32 = undefined;
    for (std.enums.values(Scan.Body)) |body| for ([_]f32{ 0.05, 0.6, 10 }) |pace| for ([_]f32{ 0, 1 }) |all| {
        const p = Scan.Params{ .body = body, .pace = pace, .hold = all, .dull = all, .ring = 30 };
        var v = Scan{};
        v.strike(&p, 1, 100, rate);
        v.wait(&p, 0.12 / pace);
        v.picture(&x);
        var top: f32 = 0;
        for (x) |y| top = @max(top, @abs(y));
        errdefer std.debug.print("{t} {d} {d}: {d}\n", .{ body, pace, all, top });
        try expect(top <= 1.05 and (all == 1 or top > 0.1));
        for (v.at) |y| try expect(@abs(y) < 3);
    };
}
test "a push moves Opal, and nonsense at the jack does not break it" {
    Scan.prepare();
    const p = Scan.Params{ .ring = 1 };
    var v = Scan{};
    v.strike(&p, 0, 200, rate);
    var sum: f32 = 0;
    for (0..rate) |i| {
        const x = v.tick(&p, 200, @sin(m.fl(i) * m.tau * 0.6 / rate), rate);
        sum += @abs(x[0]);
    }
    try expect(sum / rate > 0.05);
    for (0..rate) |_| {
        const x = v.tick(&p, 200, std.math.nan(f32), rate);
        try expect(@abs(x[0]) < 1.2);
    }
}

fn walk(p: *const Walk.Params, hz: f32, out: []f32) !void {
    var v = Walk{};
    v.start(p);
    for (out) |*y| {
        const x = v.tick(p, hz, 0, rate);
        try expect(@abs(x[0]) < 1.6 and @abs(x[1]) < 1.6);
        y.* = x[0];
    }
}
/// How much of a sound comes again after some frames, from 0 to 1.
fn again(x: []const f32, period: usize) f32 {
    var ab: f64 = 0;
    var aa: f64 = 0;
    var bb: f64 = 0;
    for (x[0 .. x.len - period], x[period..]) |a, b| {
        ab += a * b;
        aa += a * a;
        bb += b * b;
    }
    return @floatCast(ab / @sqrt(aa * bb));
}
test "Ruby stands still without steps, and strays further the larger they are" {
    var x: [rate]f32 = undefined;
    var kept: [3]f32 = undefined;
    for ([_]f32{ 0, 0.05, 0.6 }, &kept) |step, *k| {
        try walk(&.{ .height = step, .width = step }, 240, &x);
        k.* = again(x[rate / 2 ..], 200 * 5);
        try expect(power(&x) > 0.05);
    }
    errdefer std.debug.print("{any}\n", .{kept});
    try expect(kept[0] > 0.999 and kept[1] > 0.6 and kept[1] < 0.995 and kept[2] < kept[1] - 0.2);
}
test "the note of Ruby stays where it is, until LOOSE lets go of it" {
    // Counts the cycles that a second has.
    const count = struct {
        fn f(loose: f32, seed: u32) !f32 {
            const p = Walk.Params{ .height = 0.2, .width = 0.8, .room = 0.9, .wild = 0, .loose = loose, .points = 5, .seed = seed };
            var v = Walk{};
            v.start(&p);
            var cycles: f32 = 0;
            for (0..rate) |_| {
                const before = v.sides[0].at;
                _ = v.tick(&p, 100, 0, rate);
                if (v.sides[0].at < before) cycles += 1;
            }
            return cycles;
        }
    }.f;
    try std.testing.expectApproxEqAbs(100, try count(0, 1), 1.01);
    var off: f32 = 0;
    for (1..9) |seed| off = @max(off, @abs(try count(1, @intCast(seed)) - 100));
    try expect(off > 1.5 and off < 60);
}
test "the seed of Ruby decides, and every kind of chance is fair" {
    var x: [4800]f32 = undefined;
    var y: [4800]f32 = undefined;
    try walk(&.{ .seed = 3 }, 110, &x);
    try walk(&.{ .seed = 3 }, 110, &y);
    try std.testing.expectEqualSlices(f32, &x, &y);
    try walk(&.{ .seed = 4 }, 110, &y);
    try expect(!std.mem.eql(f32, &x, &y));
    for (std.enums.values(Walk.Chance)) |c| for ([_]f32{ 0, 0.3, 1 }) |wild| {
        var u: f32 = 0;
        var before: f32 = -1.001;
        while (u <= 1) : (u += 1.0 / 256.0) {
            const v = Walk.draw(c, wild, u);
            errdefer std.debug.print("{t} {d} {d}: {d}\n", .{ c, wild, u, v });
            try expect(v >= before - 1e-5 and v <= 1.0001);
            try std.testing.expectApproxEqAbs(-v, Walk.draw(c, wild, 1 - u), 1e-3);
            before = v;
        }
    };
    // Mostly small steps, and a large one now and then.
    try expect(Walk.draw(.cauchy, 1, 0.75) < 0.05 and Walk.draw(.cauchy, 1, 1) > 0.99);
}
